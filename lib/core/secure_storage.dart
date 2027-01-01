import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal key-value interface backed by the OS keystore/keychain in
/// production (Android Keystore via EncryptedSharedPreferences, iOS Keychain)
/// and an in-memory map during tests where native platform channels are absent.
abstract class SecureKvStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class InMemorySecureKvStore implements SecureKvStore {
  final Map<String, String> _data = <String, String>{};
  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> delete(String key) async => _data.remove(key);
}

/// Production implementation backed by [FlutterSecureStorage]. Falls back to
/// a process-scoped in-memory map *only* when the native plugin channel is
/// unavailable (widget/unit tests on VM); never degrades to plaintext
/// SharedPreferences.
class OsSecureKvStore implements SecureKvStore {
  OsSecureKvStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;
  static final Map<String, String> _fallbackMemory = <String, String>{};
  bool _channelUnavailable = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// Clears the test-only in-memory fallback. Safe for unit test `setUp()`.
  @visibleForTesting
  static void clearFallbackMemory() => _fallbackMemory.clear();

  @override
  Future<String?> read(String key) async {
    if (_channelUnavailable) return _fallbackMemory[key];
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      _channelUnavailable = true;
      return _fallbackMemory[key];
    } on UnsupportedError {
      _channelUnavailable = true;
      return _fallbackMemory[key];
    } on PlatformException {
      if (kReleaseMode) rethrow;
      _channelUnavailable = true;
      return _fallbackMemory[key];
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (_channelUnavailable) {
      _fallbackMemory[key] = value;
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      _channelUnavailable = true;
      _fallbackMemory[key] = value;
    } on UnsupportedError {
      _channelUnavailable = true;
      _fallbackMemory[key] = value;
    } on PlatformException {
      if (kReleaseMode) rethrow;
      _channelUnavailable = true;
      _fallbackMemory[key] = value;
    }
  }

  @override
  Future<void> delete(String key) async {
    _fallbackMemory.remove(key);
    if (_channelUnavailable) return;
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      _channelUnavailable = true;
    } on UnsupportedError {
      _channelUnavailable = true;
    } on PlatformException {
      if (kReleaseMode) rethrow;
      _channelUnavailable = true;
    }
  }
}
