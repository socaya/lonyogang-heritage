import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/crypto.dart';
import '../core/secure_storage.dart';
import 'remote_sync.dart';

/// Persists [RemoteSyncCredentials] and the installation's stable RFC 4122 v4
/// `deviceId` inside OS hardware-backed secure storage ([SecureKvStore]).
/// Transparently migrates and wipes any legacy plaintext SharedPreferences
/// credentials left by earlier alpha versions.
class CredentialsStore {
  CredentialsStore({SecureKvStore? secureStorage})
      : _secure = secureStorage ?? OsSecureKvStore();

  static const _secureCredsKey = 'lonyogang_sync_credentials_v2';
  static const _secureDeviceIdKey = 'lonyogang_device_id_v1';
  static const _legacyPrefsKey = 'lonyogang_sync_credentials_v1';

  final SecureKvStore _secure;

  Future<RemoteSyncCredentials?> load() async {
    final raw = await _secure.read(_secureCredsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        return RemoteSyncCredentials.fromJson(
            jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        return null;
      }
    }
    // One-time migration from legacy plaintext SharedPreferences storage.
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(_legacyPrefsKey);
    if (legacy == null || legacy.isEmpty) return null;
    try {
      final creds = RemoteSyncCredentials.fromJson(
          jsonDecode(legacy) as Map<String, dynamic>);
      await save(creds);
      await prefs.remove(_legacyPrefsKey);
      return creds;
    } catch (_) {
      await prefs.remove(_legacyPrefsKey);
      return null;
    }
  }

  Future<void> save(RemoteSyncCredentials credentials) async {
    await _secure.write(_secureCredsKey, jsonEncode(credentials.toJson()));
    if (_isValidUuid(credentials.deviceId)) {
      await _secure.write(_secureDeviceIdKey, credentials.deviceId);
    }
    // Ensure no plaintext copy remains in SharedPreferences.
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_legacyPrefsKey)) {
      await prefs.remove(_legacyPrefsKey);
    }
  }

  Future<void> clear() async {
    await _secure.delete(_secureCredsKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyPrefsKey);
  }

  /// Returns a persistent, valid RFC 4122 v4 UUID for this installation so
  /// sign-in, outbox, resource publishing, and echo suppression share one ID
  /// across app restarts.
  Future<String> getOrCreateDeviceId() async {
    final existing = await _secure.read(_secureDeviceIdKey);
    if (existing != null && _isValidUuid(existing)) return existing;
    final creds = await load();
    if (creds != null && _isValidUuid(creds.deviceId)) {
      await _secure.write(_secureDeviceIdKey, creds.deviceId);
      return creds.deviceId;
    }
    final fresh = VaultCrypto.newUuidV4();
    await _secure.write(_secureDeviceIdKey, fresh);
    return fresh;
  }

  static final _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool _isValidUuid(String value) => _uuidRegex.hasMatch(value);
}
