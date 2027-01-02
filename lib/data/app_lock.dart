import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/crypto.dart';
import '../core/secure_storage.dart';
import 'biometric.dart';

/// Foreground inactivity timeout before automatically locking the app (and
/// optionally logging out an online session).
enum AutoLockTimeout {
  seconds30('30 seconds', Duration(seconds: 30)),
  minutes1('1 minute', Duration(minutes: 1)),
  minutes2('2 minutes', Duration(minutes: 2)),
  minutes5('5 minutes', Duration(minutes: 5)),
  minutes15('15 minutes', Duration(minutes: 15)),
  never('Manual only', null);

  final String label;
  final Duration? duration;
  const AutoLockTimeout(this.label, this.duration);

  static AutoLockTimeout fromName(String? name) =>
      AutoLockTimeout.values.firstWhere(
        (e) => e.name == name,
        orElse: () => AutoLockTimeout.minutes2,
      );
}

/// Grace window when the app is briefly backgrounded (e.g. OS camera or file
/// picker) before requiring re-authentication on return.
enum BackgroundGrace {
  immediate('Immediately', Duration.zero),
  seconds15('15 seconds', Duration(seconds: 15)),
  seconds60('60 seconds', Duration(seconds: 60));

  final String label;
  final Duration duration;
  const BackgroundGrace(this.label, this.duration);

  static BackgroundGrace fromName(String? name) =>
      BackgroundGrace.values.firstWhere(
        (e) => e.name == name,
        orElse: () => BackgroundGrace.seconds15,
      );
}

enum LockReason {
  startup,
  manual,
  idle,
  background,
}

/// Manages local App Lock authentication (6-digit PBKDF2-hashed PIN in the OS
/// hardware keystore + Biometric unlock) and automatic idle/background locking
/// & online-session auto-logout.
class AppLockService extends ChangeNotifier {
  AppLockService({
    SecureKvStore? secureStorage,
    BiometricGateway? biometric,
    int kdfIterations = VaultCrypto.kdfIterations,
  })  : _secureStorage = secureStorage ?? OsSecureKvStore(),
        _biometric = biometric ?? BiometricGateway(),
        _kdfIterations = kdfIterations;

  static const _pinKey = 'lonyogang_app_pin_v1';
  static const _prefsKey = 'lonyogang_app_lock_prefs_v1';
  static const _lockoutKey = 'lonyogang_app_lock_lockout_v1';
  static const int pinLength = 6;
  static const int maxAttemptsBeforeCooldown = 5;

  final SecureKvStore _secureStorage;
  final BiometricGateway _biometric;
  final int _kdfIterations;

  bool _loaded = false;
  bool _hasPin = false;
  bool _biometricEnabled = false;
  AutoLockTimeout _idleTimeout = AutoLockTimeout.minutes2;
  bool _lockOnBackground = true;
  BackgroundGrace _backgroundGrace = BackgroundGrace.seconds15;
  bool _autoLogoutOnIdle = true;
  bool _isLocked = false;
  LockReason _lockReason = LockReason.startup;
  bool _sessionLoggedOutByIdle = false;
  int _failedAttempts = 0;
  DateTime? _cooldownUntil;
  int _externalPickerDepth = 0;

  bool get isLoaded => _loaded;
  bool get isExternalPickerActive => _externalPickerDepth > 0;
  bool get hasPin => _hasPin;
  bool get biometricEnabled => _biometricEnabled;
  bool get isEnabled => _hasPin || _biometricEnabled;
  AutoLockTimeout get idleTimeout => _idleTimeout;
  bool get lockOnBackground => _lockOnBackground;
  BackgroundGrace get backgroundGrace => _backgroundGrace;
  bool get autoLogoutOnIdle => _autoLogoutOnIdle;
  bool get isLocked => _isLocked && isEnabled;
  LockReason get lockReason => _lockReason;
  bool get sessionLoggedOutByIdle => _sessionLoggedOutByIdle;
  int get failedAttempts => _failedAttempts;
  DateTime? get cooldownUntil => _cooldownUntil;

  bool get isInCooldown {
    final until = _cooldownUntil;
    if (until == null) return false;
    return DateTime.now().isBefore(until);
  }

  int get cooldownSecondsRemaining {
    final until = _cooldownUntil;
    if (until == null) return 0;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff + 1 : 0;
  }

  String get lockReasonMessage => switch (_lockReason) {
        LockReason.idle => _sessionLoggedOutByIdle
            ? 'Signed out & locked after ${_idleTimeout.label} of inactivity'
            : 'Locked automatically after ${_idleTimeout.label} of inactivity',
        LockReason.background => 'Locked when app moved to the background',
        LockReason.manual => 'App locked for your privacy',
        LockReason.startup => 'Authenticate to access your portfolio',
      };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final rawPrefs = prefs.getString(_prefsKey);
    if (rawPrefs != null) {
      try {
        final j = jsonDecode(rawPrefs) as Map<String, dynamic>;
        _biometricEnabled = j['biometricEnabled'] == true;
        _idleTimeout = AutoLockTimeout.fromName(j['idleTimeout'] as String?);
        _lockOnBackground = j['lockOnBackground'] != false;
        _backgroundGrace =
            BackgroundGrace.fromName(j['backgroundGrace'] as String?);
        _autoLogoutOnIdle = j['autoLogoutOnIdle'] != false;
      } catch (_) {}
    }
    final storedPin = await _secureStorage.read(_pinKey);
    _hasPin = storedPin != null && storedPin.isNotEmpty;
    final rawLockout = await _secureStorage.read(_lockoutKey);
    if (rawLockout != null && rawLockout.isNotEmpty) {
      try {
        final lj = jsonDecode(rawLockout) as Map<String, dynamic>;
        _failedAttempts = (lj['attempts'] as num?)?.toInt() ?? 0;
        final untilIso = lj['until'] as String?;
        if (untilIso != null) {
          final parsed = DateTime.tryParse(untilIso);
          if (parsed != null && DateTime.now().isBefore(parsed)) {
            _cooldownUntil = parsed;
          }
        }
      } catch (_) {}
    }
    // Always start locked on cold launch when any app lock is configured.
    _isLocked = isEnabled;
    _lockReason = LockReason.startup;
    _loaded = true;
    notifyListeners();
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({
        'biometricEnabled': _biometricEnabled,
        'idleTimeout': _idleTimeout.name,
        'lockOnBackground': _lockOnBackground,
        'backgroundGrace': _backgroundGrace.name,
        'autoLogoutOnIdle': _autoLogoutOnIdle,
      }),
    );
  }

  /// Stores a PBKDF2-HMAC-SHA256 salted hash of a 6-digit [pin] in the OS
  /// hardware keystore. Never persists plaintext PIN digits.
  Future<void> setPin(String pin) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw ArgumentError('PIN must be exactly $pinLength digits');
    }
    final salt = VaultCrypto.newSalt();
    final key =
        await VaultCrypto.deriveKey(pin, salt, iterations: _kdfIterations);
    final fp = await VaultCrypto.keyFingerprint(key);
    final record = jsonEncode({
      'v': 1,
      'salt': base64Encode(salt),
      'fp': fp,
      'iter': _kdfIterations,
    });
    await _secureStorage.write(_pinKey, record);
    _hasPin = true;
    _isLocked = false;
    _failedAttempts = 0;
    _cooldownUntil = null;
    await _savePrefs();
    notifyListeners();
  }

  /// Verifies [pin] against the hardware-keystore PBKDF2 digest. Enforces
  /// exponential cooldown after 5 consecutive failures.
  Future<bool> verifyPin(String pin) async {
    if (!_hasPin) return false;
    if (isInCooldown) return false;
    final raw = await _secureStorage.read(_pinKey);
    if (raw == null || raw.isEmpty) return false;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final salt = base64Decode(j['salt'] as String);
      final expected = j['fp'] as String;
      final iter = (j['iter'] as int?) ?? VaultCrypto.kdfIterations;
      final key = await VaultCrypto.deriveKey(pin, salt, iterations: iter);
      final actual = await VaultCrypto.keyFingerprint(key);
      if (_constantTimeEquals(actual, expected)) {
        _failedAttempts = 0;
        _cooldownUntil = null;
        await _secureStorage.delete(_lockoutKey);
        _isLocked = false;
        _sessionLoggedOutByIdle = false;
        notifyListeners();
        return true;
      }
    } catch (_) {}
    _failedAttempts += 1;
    if (_failedAttempts >= maxAttemptsBeforeCooldown) {
      final penaltySeconds = _failedAttempts >= 10
          ? 300
          : _failedAttempts >= 7
              ? 60
              : 30;
      _cooldownUntil = DateTime.now().add(Duration(seconds: penaltySeconds));
    }
    await _secureStorage.write(
      _lockoutKey,
      jsonEncode({
        'attempts': _failedAttempts,
        if (_cooldownUntil != null) 'until': _cooldownUntil!.toIso8601String(),
      }),
    );
    notifyListeners();
    return false;
  }

  Future<void> disablePin() async {
    await _secureStorage.delete(_pinKey);
    await _secureStorage.delete(_lockoutKey);
    _hasPin = false;
    _biometricEnabled = false;
    _isLocked = false;
    _failedAttempts = 0;
    _cooldownUntil = null;
    await _savePrefs();
    notifyListeners();
  }

  Future<bool> isBiometricHardwareAvailable() => _biometric.isAvailable();

  Future<bool> authenticateHardware(String reason) =>
      _biometric.authenticate(reason);

  Future<void> setBiometricEnabled(bool enabled) async {
    _biometricEnabled = enabled;
    await _savePrefs();
    notifyListeners();
  }

  Future<bool> unlockWithBiometrics() async {
    if (!_biometricEnabled) return false;
    final ok = await _biometric.authenticate('Unlock LonyoGang Heritage');
    if (ok) {
      _failedAttempts = 0;
      _cooldownUntil = null;
      _isLocked = false;
      _sessionLoggedOutByIdle = false;
      notifyListeners();
    }
    return ok;
  }

  Future<void> setIdleTimeout(AutoLockTimeout timeout) async {
    _idleTimeout = timeout;
    await _savePrefs();
    notifyListeners();
  }

  Future<void> setLockOnBackground(bool enabled) async {
    _lockOnBackground = enabled;
    await _savePrefs();
    notifyListeners();
  }

  Future<void> setBackgroundGrace(BackgroundGrace grace) async {
    _backgroundGrace = grace;
    await _savePrefs();
    notifyListeners();
  }

  Future<void> setAutoLogoutOnIdle(bool enabled) async {
    _autoLogoutOnIdle = enabled;
    await _savePrefs();
    notifyListeners();
  }

  /// Temporarily suppresses background auto-lock & privacy veil while the app
  /// hands control to an intentional OS picker (gallery, file chooser, share
  /// sheet, or fallback system camera) so returning to the app never discards
  /// or interrupts the active form.
  Future<T> runWithExternalPicker<T>(Future<T> Function() action) async {
    _externalPickerDepth += 1;
    try {
      return await action();
    } finally {
      _externalPickerDepth = (_externalPickerDepth - 1).clamp(0, 999);
    }
  }

  /// Immediately locks the app if any lock method is configured.
  void lock({
    LockReason reason = LockReason.manual,
    bool loggedOutOnlineSession = false,
  }) {
    if (!isEnabled) return;
    _isLocked = true;
    _lockReason = reason;
    _sessionLoggedOutByIdle = loggedOutOnlineSession;
    notifyListeners();
  }

  /// Resets all local app-lock state and deletes the PIN from secure storage.
  Future<void> resetAll() async {
    await _secureStorage.delete(_pinKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    _hasPin = false;
    _biometricEnabled = false;
    _idleTimeout = AutoLockTimeout.minutes2;
    _lockOnBackground = true;
    _backgroundGrace = BackgroundGrace.seconds15;
    _autoLogoutOnIdle = true;
    _isLocked = false;
    _failedAttempts = 0;
    _cooldownUntil = null;
    _sessionLoggedOutByIdle = false;
    notifyListeners();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// Exposes [AppLockService] across the widget tree so Security, Home, and
/// Onboarding screens can read lock status or trigger immediate locking.
class AppLockScope extends InheritedNotifier<AppLockService> {
  final Future<void> Function({LockReason reason})? onLockNow;
  const AppLockScope({
    super.key,
    required AppLockService service,
    this.onLockNow,
    required super.child,
  }) : super(notifier: service);

  static AppLockService? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLockScope>()?.notifier;

  static AppLockScope? scopeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLockScope>();
}
