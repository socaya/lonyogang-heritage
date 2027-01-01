import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/crypto.dart';
import 'remote_sync.dart';

/// Persisted outbox of mutations that still need to be pushed to the
/// online backend. Every entry carries an already-encrypted payload so the
/// server never sees plaintext — the content key is derived from the vault
/// session key (or unwrapped from `/sync/envelope` for multi-device sync).
///
/// The outbox is append-only on write; entries are removed via [markAccepted]
/// after [RemoteSyncService.sync] confirms the server accepted them, while
/// preserving [_lastAcceptedHash] so the per-device `prevHash` chain stays
/// continuous across batches.
class SyncOutbox extends ChangeNotifier {
  static const _prefsKey = 'lonyogang_sync_outbox_v1';
  static const _lastHashPrefsKey = 'lonyogang_sync_outbox_last_hash_v1';
  static const contentKeyInfo = 'content-key-v1';
  static const int maxEntries = 5000;

  final List<_OutboxEntry> _entries = [];
  Uint8List? _lastAcceptedHash;
  bool _loaded = false;

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  /// Loads the current outbox contents from persistent storage.
  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        for (final item in list) {
          _entries.add(_OutboxEntry.fromJson(item as Map<String, dynamic>));
        }
      } catch (err) {
        debugPrint('[sync_outbox] dropped corrupted cache: $err');
      }
    }
    final lastHashB64 = prefs.getString(_lastHashPrefsKey);
    if (lastHashB64 != null && lastHashB64.isNotEmpty) {
      try {
        _lastAcceptedHash = base64Decode(lastHashB64);
      } catch (_) {}
    }
    _loaded = true;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_entries.map((e) => e.toJson()).toList());
    await prefs.setString(_prefsKey, encoded);
    if (_lastAcceptedHash != null) {
      await prefs.setString(_lastHashPrefsKey, base64Encode(_lastAcceptedHash!));
    } else {
      await prefs.remove(_lastHashPrefsKey);
    }
  }

  /// Records a new mutation. If [contentKey] is provided (cross-device
  /// envelope key), it is used directly; otherwise a deterministic key is
  /// derived from [vaultKey] via HKDF.
  Future<void> record({
    required String payloadType,
    required Map<String, dynamic> payload,
    required Map<String, dynamic>? integrity,
    required SecretKey vaultKey,
    required String deviceId,
    SecretKey? contentKey,
  }) async {
    await load();
    final effectiveKey = contentKey ?? await deriveContentKey(vaultKey);
    final bytes = utf8.encode(jsonEncode(payload));
    final ciphertext = await VaultCrypto.encryptBytes(bytes, effectiveKey);
    final prevHash = _entries.isNotEmpty
        ? Uint8List.fromList((await Sha256().hash(_entries.last.ciphertext)).bytes)
        : _lastAcceptedHash;
    final entry = _OutboxEntry(
      id: _ulid(deviceId),
      payloadType: payloadType,
      ciphertext: ciphertext,
      integrity: integrity,
      createdAt: DateTime.now().toUtc(),
      deviceId: deviceId,
      prevHash: prevHash,
    );
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      final overflow = _entries.length - maxEntries;
      debugPrint('[sync_outbox] trimming $overflow stale entries (cap $maxEntries)');
      _entries.removeRange(0, overflow);
    }
    await _persist();
    notifyListeners();
  }

  /// Returns a snapshot of pending events for [RemoteSyncService]. The
  /// outbox is not yet mutated; call [markAccepted] after a successful push.
  Future<List<RemoteSyncEvent>> snapshot() async {
    await load();
    return _entries
        .map((e) => RemoteSyncEvent(
              id: e.id,
              deviceId: e.deviceId,
              payloadType: e.payloadType,
              payload: e.ciphertext,
              prevHash: e.prevHash,
              integrity: e.integrity,
              createdAt: e.createdAt,
            ))
        .toList(growable: false);
  }

  /// Drops [ids] from the outbox after the server has acknowledged them and
  /// remembers the hash of the last accepted ciphertext so the next event
  /// continues the per-device chain without resetting `prevHash` to null.
  Future<void> markAccepted(Iterable<String> ids) async {
    await load();
    if (ids.isEmpty) return;
    final set = ids.toSet();
    _OutboxEntry? lastAccepted;
    for (final e in _entries) {
      if (set.contains(e.id)) lastAccepted = e;
    }
    if (lastAccepted != null) {
      _lastAcceptedHash = Uint8List.fromList(
        (await Sha256().hash(lastAccepted.ciphertext)).bytes,
      );
    }
    _entries.removeWhere((e) => set.contains(e.id));
    await _persist();
    notifyListeners();
  }

  /// Wipes the outbox and chain pointer. Used by local reset and sign-out.
  Future<void> clear() async {
    _entries.clear();
    _lastAcceptedHash = null;
    await _persist();
    notifyListeners();
  }

  /// Derives a 32-byte content key from the vault session key using HKDF
  /// (HMAC-SHA-256) with a stable info string.
  static Future<SecretKey> deriveContentKey(SecretKey vaultKey) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    return hkdf.deriveKey(
      secretKey: vaultKey,
      info: utf8.encode(contentKeyInfo),
      nonce: Uint8List(0),
    );
  }

  static int _counter = Random.secure().nextInt(1 << 16);
  static final String _processSuffix = () {
    final rand = Random.secure();
    final buf = StringBuffer();
    for (int i = 0; i < 4; i++) {
      buf.write(rand.nextInt(36).toRadixString(36));
    }
    return buf.toString();
  }();

  static String _ulid(String deviceId) {
    _counter = (_counter + 1) & 0xffff;
    final ms = DateTime.now().millisecondsSinceEpoch;
    final devScope = deviceId.length >= 4 ? deviceId.substring(0, 4) : deviceId;
    return '${ms.toRadixString(32)}-$devScope-$_processSuffix-${_counter.toRadixString(32).padLeft(4, '0')}';
  }
}

class _OutboxEntry {
  final String id;
  final String payloadType;
  final Uint8List ciphertext;
  final Map<String, dynamic>? integrity;
  final DateTime createdAt;
  final String deviceId;
  final Uint8List? prevHash;
  const _OutboxEntry({
    required this.id,
    required this.payloadType,
    required this.ciphertext,
    required this.integrity,
    required this.createdAt,
    required this.deviceId,
    this.prevHash,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'payloadType': payloadType,
        'ciphertext': base64Encode(ciphertext),
        if (integrity != null) 'integrity': integrity,
        'createdAt': createdAt.toIso8601String(),
        'deviceId': deviceId,
        if (prevHash != null) 'prevHash': base64Encode(prevHash!),
      };

  factory _OutboxEntry.fromJson(Map<String, dynamic> j) => _OutboxEntry(
        id: j['id'] as String,
        payloadType: j['payloadType'] as String,
        ciphertext: base64Decode(j['ciphertext'] as String),
        integrity: j['integrity'] as Map<String, dynamic>?,
        createdAt: DateTime.parse(j['createdAt'] as String),
        deviceId: j['deviceId'] as String,
        prevHash: j['prevHash'] == null
            ? null
            : base64Decode(j['prevHash'] as String),
      );
}
