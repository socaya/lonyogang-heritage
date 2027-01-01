import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/crypto.dart';
import '../core/secure_storage.dart';

/// Persisted vault metadata: salt, KDF iterations, fingerprint, and an
/// indicator of whether a hardware-keystore-wrapped biometric stash exists.
/// A vault that has never been locked uses [LockMode.none] and the payload is
/// stored in cleartext under [legacyKey] for backward compatibility with 0.3.x.
enum LockMode { none, passphrase }

class VaultMetadata {
  final LockMode mode;
  final List<int> salt;
  final int kdfIterations;
  final String? fingerprint;
  final String? biometricWrapped; // base64 AES-GCM blob wrapping the passphrase
  final List<int>? biometricSalt;
  final int biometricVersion; // 1 = legacy salt-derived, 2 = OS keystore wrap key
  final int envelopeVersion;
  const VaultMetadata({
    required this.mode,
    required this.salt,
    this.kdfIterations = VaultCrypto.kdfIterations,
    this.fingerprint,
    this.biometricWrapped,
    this.biometricSalt,
    this.biometricVersion = 2,
    this.envelopeVersion = 1,
  });
  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'salt': base64Encode(salt),
        'kdfIterations': kdfIterations,
        if (fingerprint != null) 'fingerprint': fingerprint,
        if (biometricWrapped != null) 'biometric': biometricWrapped,
        if (biometricSalt != null) 'biometricSalt': base64Encode(biometricSalt!),
        if (biometricWrapped != null) 'biometricVersion': biometricVersion,
        'envelopeVersion': envelopeVersion,
      };
  factory VaultMetadata.fromJson(Map<String, dynamic> j) => VaultMetadata(
        mode: LockMode.values.firstWhere((x) => x.name == j['mode'],
            orElse: () => LockMode.none),
        salt: j['salt'] is String ? base64Decode(j['salt'] as String) : const [],
        kdfIterations: j['kdfIterations'] is int
            ? (j['kdfIterations'] as int)
            : VaultCrypto.kdfIterations,
        fingerprint: j['fingerprint'] as String?,
        biometricWrapped: j['biometric'] as String?,
        biometricSalt: j['biometricSalt'] is String
            ? base64Decode(j['biometricSalt'] as String)
            : null,
        biometricVersion:
            j['biometricVersion'] is int ? (j['biometricVersion'] as int) : 1,
        envelopeVersion:
            j['envelopeVersion'] is int ? (j['envelopeVersion'] as int) : 1,
      );
}

/// Owns the in-memory [SecretKey]s for the active session (both the local
/// vault key and the cross-device sync content key) and the persisted
/// metadata. The biometric wrapping key is stored exclusively inside the OS
/// keystore ([SecureKvStore]) — never derived from SharedPreferences metadata.
class Vault extends ChangeNotifier {
  Vault({SecureKvStore? secureStorage})
      : _secureStorage = secureStorage ?? OsSecureKvStore();

  static const metadataKey = 'lonyogang_vault_metadata_v1';
  static const encryptedPayloadKey = 'lonyogang_heritage_encrypted_v2';
  static const legacyKey = 'lonyogang_heritage_demo_v1';
  static const _biometricKeyStorageKey = 'lonyogang_biometric_wrap_key_v2';
  static const _wrappedContentKeyPrefsKey = 'lonyogang_wrapped_content_key_v1';

  final SecureKvStore _secureStorage;

  VaultMetadata _metadata = const VaultMetadata(mode: LockMode.none, salt: []);
  SecretKey? _activeKey;
  SecretKey? _contentKey;

  VaultMetadata get metadata => _metadata;
  bool get hasPassphrase => _metadata.mode == LockMode.passphrase;
  bool get hasBiometricStash => _metadata.biometricWrapped != null;
  bool get isUnlocked => !hasPassphrase || _activeKey != null;
  SecretKey? get activeKey => _activeKey;

  /// Content key used for cross-device E2E sync (/sync/events & /resources).
  /// When an envelope has been synced from/to `/sync/envelope`, this is the
  /// unwrapped 32-byte account content key shared across all devices; until
  /// then it falls back to HKDF(activeKey, "content-key-v1").
  SecretKey? get contentKey => _contentKey;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(metadataKey);
    if (raw == null) return;
    try {
      _metadata = VaultMetadata.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      _metadata = const VaultMetadata(mode: LockMode.none, salt: []);
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(metadataKey, jsonEncode(_metadata.toJson()));
  }

  /// Creates a passphrase-protected vault, re-encrypting the current cleartext
  /// payload. Returns the new session key so the store can continue operating.
  Future<SecretKey> enablePassphrase(
    String passphrase, {
    required String currentCleartext,
    List<int>? salt,
    SecretKey? existingContentKey,
  }) async {
    if (passphrase.length < 8) {
      throw ArgumentError('Passphrase must be at least 8 characters');
    }
    final useSalt = salt ?? VaultCrypto.newSalt();
    final iterations = VaultCrypto.kdfIterations;
    final key = await VaultCrypto.deriveKey(
      passphrase,
      useSalt,
      iterations: iterations,
    );
    final fingerprint = await VaultCrypto.keyFingerprint(key);
    final envelope = await VaultCrypto.encryptString(currentCleartext, key);
    _metadata = VaultMetadata(
      mode: LockMode.passphrase,
      salt: useSalt,
      kdfIterations: iterations,
      fingerprint: fingerprint,
      envelopeVersion: _metadata.envelopeVersion,
    );
    _activeKey = key;
    if (existingContentKey != null) {
      await setContentKey(existingContentKey, version: _metadata.envelopeVersion);
    } else {
      _contentKey = await _deriveDefaultContentKey(key);
      await _persistWrappedContentKey(_contentKey!, key);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(encryptedPayloadKey, jsonEncode(envelope));
    await prefs.remove(legacyKey);
    await _persist();
    notifyListeners();
    return key;
  }

  /// Rotates the passphrase in place without ever writing cleartext to disk.
  /// Preserves the sync [contentKey] so existing synced events remain readable.
  Future<SecretKey> changePassphrase({
    required String currentPassphrase,
    required String newPassphrase,
    required String currentCleartext,
  }) async {
    if (!hasPassphrase) {
      throw StateError('Vault does not have a passphrase enabled');
    }
    if (!await verifyPassphrase(currentPassphrase)) {
      throw ArgumentError('Current passphrase is incorrect');
    }
    if (newPassphrase.length < 8) {
      throw ArgumentError('New passphrase must be at least 8 characters');
    }
    final existingContent = _contentKey ??
        (_activeKey == null ? null : await _deriveDefaultContentKey(_activeKey!));
    final hadBiometrics = hasBiometricStash;
    final nextVersion = _metadata.envelopeVersion + 1;
    final nextSalt = VaultCrypto.newSalt();
    final nextKey = await VaultCrypto.deriveKey(
      newPassphrase,
      nextSalt,
      iterations: VaultCrypto.kdfIterations,
    );
    final fingerprint = await VaultCrypto.keyFingerprint(nextKey);
    final envelope = await VaultCrypto.encryptString(currentCleartext, nextKey);
    _metadata = VaultMetadata(
      mode: LockMode.passphrase,
      salt: nextSalt,
      kdfIterations: VaultCrypto.kdfIterations,
      fingerprint: fingerprint,
      envelopeVersion: nextVersion,
    );
    _activeKey = nextKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(encryptedPayloadKey, jsonEncode(envelope));
    await prefs.remove(legacyKey);
    if (existingContent != null) {
      _contentKey = existingContent;
      await _persistWrappedContentKey(existingContent, nextKey);
    }
    await _persist();
    if (hadBiometrics) {
      await enableBiometricStash(newPassphrase);
    }
    notifyListeners();
    return nextKey;
  }

  /// Removes the passphrase and writes the payload back as cleartext.
  Future<void> disablePassphrase({required String currentCleartext}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(legacyKey, currentCleartext);
    await prefs.remove(encryptedPayloadKey);
    await prefs.remove(_wrappedContentKeyPrefsKey);
    await _secureStorage.delete(_biometricKeyStorageKey);
    _metadata = const VaultMetadata(mode: LockMode.none, salt: []);
    _activeKey = null;
    _contentKey = null;
    await _persist();
    notifyListeners();
  }

  /// Verifies a passphrase, caches the derived key and returns the decrypted
  /// payload. Throws if the passphrase is wrong (fingerprint mismatch).
  Future<String> unlock(String passphrase) async {
    if (_metadata.mode != LockMode.passphrase) {
      throw StateError('Vault is not locked');
    }
    final key = await VaultCrypto.deriveKey(
      passphrase,
      _metadata.salt,
      iterations: _metadata.kdfIterations,
    );
    final fingerprint = await VaultCrypto.keyFingerprint(key);
    if (fingerprint != _metadata.fingerprint) {
      throw ArgumentError('Incorrect passphrase');
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(encryptedPayloadKey);
    if (raw == null) {
      throw StateError('Encrypted vault contents are missing');
    }
    final envelope = (jsonDecode(raw) as Map).cast<String, String>();
    final payload = await VaultCrypto.decryptString(envelope, key);
    _activeKey = key;
    _contentKey = await _loadOrDeriveContentKey(key);
    notifyListeners();
    return payload;
  }

  /// Rewrites the encrypted payload using the active session key.
  Future<void> writePayload(String cleartext) async {
    final prefs = await SharedPreferences.getInstance();
    if (!hasPassphrase) {
      await prefs.setString(legacyKey, cleartext);
      return;
    }
    final key = _activeKey;
    if (key == null) {
      throw StateError('Vault is locked; cannot write payload');
    }
    final envelope = await VaultCrypto.encryptString(cleartext, key);
    await prefs.setString(encryptedPayloadKey, jsonEncode(envelope));
  }

  /// Returns the currently stored cleartext payload. Must only be called when
  /// the vault is unlocked (or not configured at all).
  Future<String?> readPayload() async {
    final prefs = await SharedPreferences.getInstance();
    if (!hasPassphrase) {
      return prefs.getString(legacyKey);
    }
    final key = _activeKey;
    if (key == null) {
      throw StateError('Vault is locked; cannot read payload');
    }
    final raw = prefs.getString(encryptedPayloadKey);
    if (raw == null) return null;
    final envelope = (jsonDecode(raw) as Map).cast<String, String>();
    return VaultCrypto.decryptString(envelope, key);
  }

  void lock() {
    _activeKey = null;
    _contentKey = null;
    notifyListeners();
  }

  Future<bool> verifyPassphrase(String passphrase) async {
    if (!hasPassphrase) return false;
    final key = await VaultCrypto.deriveKey(
      passphrase,
      _metadata.salt,
      iterations: _metadata.kdfIterations,
    );
    final fingerprint = await VaultCrypto.keyFingerprint(key);
    return fingerprint == _metadata.fingerprint;
  }

  /// Wraps the user's passphrase under a random 256-bit key stored ONLY in
  /// the OS hardware keystore ([SecureKvStore]). Unlike the legacy v1 wrap,
  /// reading SharedPreferences alone cannot recover the wrapping key.
  Future<void> enableBiometricStash(String passphrase) async {
    if (!hasPassphrase) {
      throw StateError('Enable a passphrase before linking biometrics');
    }
    if (!await verifyPassphrase(passphrase)) {
      throw ArgumentError('Passphrase does not match the current vault');
    }
    final rawWrapKey = VaultCrypto.randomBytes(32);
    await _secureStorage.write(
      _biometricKeyStorageKey,
      base64Encode(rawWrapKey),
    );
    final wrapKey = SecretKey(rawWrapKey);
    final envelope = await VaultCrypto.encryptString(passphrase, wrapKey);
    _metadata = VaultMetadata(
      mode: _metadata.mode,
      salt: _metadata.salt,
      kdfIterations: _metadata.kdfIterations,
      fingerprint: _metadata.fingerprint,
      biometricWrapped: jsonEncode(envelope),
      biometricVersion: 2,
      envelopeVersion: _metadata.envelopeVersion,
    );
    await _persist();
    notifyListeners();
  }

  Future<void> clearBiometricStash() async {
    await _secureStorage.delete(_biometricKeyStorageKey);
    if (!hasBiometricStash) return;
    _metadata = VaultMetadata(
      mode: _metadata.mode,
      salt: _metadata.salt,
      kdfIterations: _metadata.kdfIterations,
      fingerprint: _metadata.fingerprint,
      envelopeVersion: _metadata.envelopeVersion,
    );
    await _persist();
    notifyListeners();
  }

  Future<String> _unwrapBiometricPassphrase() async {
    final stash = _metadata.biometricWrapped;
    if (stash == null) {
      throw StateError('No biometric stash is configured');
    }
    try {
      final envelope = (jsonDecode(stash) as Map).cast<String, String>();
      if (_metadata.biometricVersion >= 2) {
        final rawKeyB64 = await _secureStorage.read(_biometricKeyStorageKey);
        if (rawKeyB64 == null || rawKeyB64.isEmpty) {
          throw StateError('Hardware biometric key missing; re-link biometrics');
        }
        final wrapKey = SecretKey(base64Decode(rawKeyB64));
        return await VaultCrypto.decryptString(envelope, wrapKey);
      }
      // Legacy v1 migration path: unwrap once, then upgrade to v2 OS keystore.
      final salt = _metadata.biometricSalt;
      if (salt == null) throw StateError('Biometric metadata incomplete');
      final legacyKey = await VaultCrypto.deriveKey(_legacyDeviceSecret(), salt);
      final passphrase = await VaultCrypto.decryptString(envelope, legacyKey);
      await enableBiometricStash(passphrase);
      return passphrase;
    } catch (err) {
      throw StateError('Biometric stash could not be decrypted: $err');
    }
  }

  Future<String> unlockWithBiometricStash() async {
    final passphrase = await _unwrapBiometricPassphrase();
    return unlock(passphrase);
  }

  /// Legacy v1 fallback used solely to migrate existing v1 stashes to v2.
  String _legacyDeviceSecret() =>
      'lonyogang-device-${base64Encode(_metadata.salt)}';

  // ---------- Cross-device E2E sync content-key envelope ----------

  /// Serializes the active 32-byte sync [contentKey] wrapped under a
  /// passphrase-derived key with a fresh salt so `/sync/envelope` can be
  /// uploaded and unwrapped on any second device given the same passphrase.
  ///
  /// Wire format (UTF-8 JSON bytes):
  /// `{ "v": 1, "salt": "<b64>", "iter": 120000, "box": "<b64 AES-GCM blob>" }`
  Future<Uint8List> exportSyncEnvelope(String passphrase) async {
    final key = _contentKey ??
        (_activeKey == null ? null : await _deriveDefaultContentKey(_activeKey!));
    if (key == null) {
      throw StateError('Vault must be unlocked to export sync envelope');
    }
    final rawContentKey = await key.extractBytes();
    final salt = VaultCrypto.newSalt();
    final wrapKey = await VaultCrypto.deriveKey(
      passphrase,
      salt,
      iterations: VaultCrypto.kdfIterations,
    );
    final box = await VaultCrypto.encryptBytes(rawContentKey, wrapKey);
    final doc = jsonEncode({
      'v': 1,
      'salt': base64Encode(salt),
      'iter': VaultCrypto.kdfIterations,
      'box': base64Encode(box),
    });
    return Uint8List.fromList(utf8.encode(doc));
  }

  /// Unwraps a `/sync/envelope` blob fetched from the server using [passphrase]
  /// and installs the recovered 32-byte account content key on this device.
  Future<SecretKey> importSyncEnvelope(
    Uint8List wrappedBlob,
    String passphrase, {
    int version = 1,
  }) async {
    final map = jsonDecode(utf8.decode(wrappedBlob)) as Map<String, dynamic>;
    final salt = base64Decode(map['salt'] as String);
    final iter = (map['iter'] as num?)?.toInt() ?? VaultCrypto.kdfIterations;
    final box = base64Decode(map['box'] as String);
    final wrapKey = await VaultCrypto.deriveKey(passphrase, salt, iterations: iter);
    final rawContentKey = await VaultCrypto.decryptBytes(box, wrapKey);
    final content = SecretKey(rawContentKey);
    await setContentKey(content, version: version);
    return content;
  }

  /// Installs a 32-byte sync content key and persists it wrapped under
  /// [_activeKey] so subsequent unlocks reuse the exact same cross-device key.
  Future<void> setContentKey(SecretKey key, {int? version}) async {
    _contentKey = key;
    if (version != null && version != _metadata.envelopeVersion) {
      _metadata = VaultMetadata(
        mode: _metadata.mode,
        salt: _metadata.salt,
        kdfIterations: _metadata.kdfIterations,
        fingerprint: _metadata.fingerprint,
        biometricWrapped: _metadata.biometricWrapped,
        biometricSalt: _metadata.biometricSalt,
        biometricVersion: _metadata.biometricVersion,
        envelopeVersion: version,
      );
      await _persist();
    }
    if (_activeKey != null) {
      await _persistWrappedContentKey(key, _activeKey!);
    }
    notifyListeners();
  }

  Future<void> _persistWrappedContentKey(
      SecretKey contentKey, SecretKey vaultKey) async {
    final raw = await contentKey.extractBytes();
    final wrapped = await VaultCrypto.encryptBytes(raw, vaultKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_wrappedContentKeyPrefsKey, base64Encode(wrapped));
  }

  Future<SecretKey> _loadOrDeriveContentKey(SecretKey vaultKey) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_wrappedContentKeyPrefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final plain = await VaultCrypto.decryptBytes(base64Decode(raw), vaultKey);
        if (plain.length == 32) return SecretKey(plain);
      } catch (_) {
        // Corrupted local wrap — fall back to deterministic derivation.
      }
    }
    final derived = await _deriveDefaultContentKey(vaultKey);
    await _persistWrappedContentKey(derived, vaultKey);
    return derived;
  }

  static Future<SecretKey> _deriveDefaultContentKey(SecretKey vaultKey) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    return hkdf.deriveKey(
      secretKey: vaultKey,
      info: utf8.encode('content-key-v1'),
      nonce: Uint8List(0),
    );
  }
}
