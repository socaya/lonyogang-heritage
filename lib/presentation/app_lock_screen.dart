import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/portfolio_store.dart';
import 'components.dart';
import 'security_screens.dart';
import 'wealth_screens.dart';
import 'widgets.dart';

/// Full-screen bank-grade PIN + Biometric lock screen rendered above every
/// route whenever [AppLockService.isLocked] is true.
class AppLockScreen extends StatefulWidget {
  final PortfolioStore store;
  final AppLockService appLock;
  const AppLockScreen({
    super.key,
    required this.store,
    required this.appLock,
  });

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  String _entered = '';
  bool _verifying = false;
  String? _error;
  Timer? _cooldownTimer;
  bool _bioAttempted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.appLock.biometricEnabled &&
          !_bioAttempted &&
          !widget.appLock.isInCooldown) {
        _bioAttempted = true;
        _tryBiometric();
      }
    });
    _startCooldownTicker();
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldownTicker() {
    _cooldownTimer?.cancel();
    if (!widget.appLock.isInCooldown) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (!widget.appLock.isInCooldown) {
        t.cancel();
        setState(() => _error = null);
      } else {
        setState(() {});
      }
    });
  }

  Future<void> _tryBiometric() async {
    if (_verifying) return;
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final ok = await widget.appLock.unlockWithBiometrics();
      if (ok &&
          widget.store.vault.hasPassphrase &&
          !widget.store.isUnlocked &&
          widget.store.vault.hasBiometricStash) {
        try {
          await widget.store.unlockWithBiometrics();
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _onDigit(String d) async {
    if (_verifying || widget.appLock.isInCooldown) return;
    if (_entered.length >= AppLockService.pinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _entered += d;
      _error = null;
    });
    if (_entered.length == AppLockService.pinLength) {
      await _verifyCurrentPin();
    }
  }

  void _onBackspace() {
    if (_verifying || _entered.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _entered = _entered.substring(0, _entered.length - 1);
      _error = null;
    });
  }

  Future<void> _verifyCurrentPin() async {
    final attempt = _entered;
    setState(() => _verifying = true);
    final ok = await widget.appLock.verifyPin(attempt);
    if (!mounted) return;
    if (ok) {
      HapticFeedback.mediumImpact();
      setState(() {
        _entered = '';
        _verifying = false;
      });
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _entered = '';
        _verifying = false;
        if (widget.appLock.isInCooldown) {
          _error =
              'Too many attempts. Try again in ${widget.appLock.cooldownSecondsRemaining}s.';
          _startCooldownTicker();
        } else {
          final left = AppLockService.maxAttemptsBeforeCooldown -
              widget.appLock.failedAttempts;
          _error = left > 0
              ? 'Incorrect PIN · $left ${left == 1 ? 'attempt' : 'attempts'} left'
              : 'Incorrect PIN';
        }
      });
    }
  }

  Future<void> _resetDevice() async {
    final confirmed = await confirmActionSheet(
      context,
      title: 'Forgot PIN? Reset device?',
      consequence:
          'Permanently erases your local PIN, encrypted portfolio, and cached attachments on this device so you can start fresh or restore a backup.',
      confirmLabel: 'Reset local device',
    );
    if (!confirmed || !mounted) return;
    await widget.store.resetLocal();
    await widget.appLock.resetAll();
  }

  @override
  Widget build(BuildContext context) {
    final inCooldown = widget.appLock.isInCooldown;
    return Scaffold(
      backgroundColor: LG.canvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            children: [
              const SizedBox(height: 12),
              const BrandMark(height: 36),
              const SizedBox(height: 28),
              Text(
                'Enter your PIN',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                widget.appLock.lockReasonMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: LG.muted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 26),
              _PinDots(
                length: AppLockService.pinLength,
                filled: _entered.length,
                hasError: _error != null,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 22,
                child: _verifying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: LG.navy,
                        ),
                      )
                    : Text(
                        inCooldown
                            ? 'Locked · Try again in ${widget.appLock.cooldownSecondsRemaining}s'
                            : (_error ?? ''),
                        style: const TextStyle(
                          color: LG.negative,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              const Spacer(),
              _PinKeypad(
                enabled: !_verifying && !inCooldown,
                showBiometric: widget.appLock.biometricEnabled,
                onDigit: _onDigit,
                onBackspace: _onBackspace,
                onBiometric: _tryBiometric,
              ),
              const SizedBox(height: 12),
              if (widget.appLock.biometricEnabled)
                TextButton.icon(
                  onPressed: _verifying ? null : _tryBiometric,
                  icon: const Icon(Icons.fingerprint, size: 19),
                  label: const Text('Unlock with biometrics'),
                ),
              TextButton(
                onPressed: _verifying ? null : _resetDevice,
                child: const Text(
                  'Forgot PIN? Reset device',
                  style: TextStyle(color: LG.muted, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 2-step 6-digit PIN setup (and optional biometric activation) flow.
class AppLockSetupScreen extends StatefulWidget {
  final AppLockService appLock;
  final bool requireCurrentPin;
  final bool allowSkip;
  const AppLockSetupScreen({
    super.key,
    required this.appLock,
    this.requireCurrentPin = false,
    this.allowSkip = false,
  });

  @override
  State<AppLockSetupScreen> createState() => _AppLockSetupScreenState();
}

enum _PinSetupStage { verifyCurrent, createPin, confirmPin, options }

class _AppLockSetupScreenState extends State<AppLockSetupScreen> {
  late _PinSetupStage _stage = widget.requireCurrentPin
      ? _PinSetupStage.verifyCurrent
      : _PinSetupStage.createPin;
  String _firstPin = '';
  String _entered = '';
  String? _error;
  bool _busy = false;
  bool _bioAvailable = false;
  bool _enableBio = false;
  AutoLockTimeout _timeout = AutoLockTimeout.minutes2;

  @override
  void initState() {
    super.initState();
    _timeout = widget.appLock.idleTimeout;
    widget.appLock.isBiometricHardwareAvailable().then((avail) {
      if (mounted) {
        setState(() {
          _bioAvailable = avail;
          _enableBio = avail;
        });
      }
    });
  }

  Future<void> _onDigit(String d) async {
    if (_busy || _entered.length >= AppLockService.pinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _entered += d;
      _error = null;
    });
    if (_entered.length == AppLockService.pinLength) {
      await _handleComplete();
    }
  }

  void _onBackspace() {
    if (_busy || _entered.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _entered = _entered.substring(0, _entered.length - 1);
      _error = null;
    });
  }

  Future<void> _handleComplete() async {
    final pin = _entered;
    switch (_stage) {
      case _PinSetupStage.verifyCurrent:
        setState(() => _busy = true);
        final ok = await widget.appLock.verifyPin(pin);
        if (!mounted) return;
        setState(() {
          _busy = false;
          _entered = '';
          if (ok) {
            _stage = _PinSetupStage.createPin;
          } else {
            _error = 'Current PIN did not match';
          }
        });
      case _PinSetupStage.createPin:
        if (_isWeakPin(pin)) {
          HapticFeedback.heavyImpact();
          setState(() {
            _entered = '';
            _error = 'Avoid simple sequences like 123456 or 000000';
          });
          return;
        }
        setState(() {
          _firstPin = pin;
          _entered = '';
          _stage = _PinSetupStage.confirmPin;
        });
      case _PinSetupStage.confirmPin:
        if (pin != _firstPin) {
          HapticFeedback.heavyImpact();
          setState(() {
            _firstPin = '';
            _entered = '';
            _stage = _PinSetupStage.createPin;
            _error = 'PINs did not match — try again';
          });
          return;
        }
        setState(() => _busy = true);
        try {
          await widget.appLock.setPin(pin);
          if (!mounted) return;
          if (widget.requireCurrentPin) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('6-digit PIN updated')),
            );
            Navigator.pop(context, true);
          } else {
            setState(() {
              _busy = false;
              _entered = '';
              _stage = _PinSetupStage.options;
            });
          }
        } catch (e) {
          if (mounted) {
            setState(() {
              _busy = false;
              _entered = '';
              _error = '$e';
            });
          }
        }
      case _PinSetupStage.options:
        break;
    }
  }

  static bool _isWeakPin(String pin) {
    if (pin.split('').toSet().length == 1) return true;
    return const {'123456', '654321', '012345', '543210'}.contains(pin);
  }

  Future<void> _finishOptions() async {
    setState(() => _busy = true);
    try {
      await widget.appLock.setIdleTimeout(_timeout);
      await widget.appLock.setLockOnBackground(true);
      await widget.appLock.setBiometricEnabled(_bioAvailable && _enableBio);
      if (!mounted) return;
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_stage == _PinSetupStage.options) {
      return Scaffold(
        appBar: AppBar(title: const Text('Security preferences')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              const PageHeading(
                'App lock active',
                hint:
                    'Your 6-digit PIN is stored in the device hardware keystore. Configure biometrics and idle auto-lock below.',
              ),
              SoftCard(
                child: Column(
                  children: [
                    if (_bioAvailable) ...[
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Unlock with biometrics',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Use fingerprint or face recognition to unlock faster',
                          style: TextStyle(fontSize: 12.5, color: LG.muted),
                        ),
                        value: _enableBio,
                        onChanged: (v) => setState(() => _enableBio = v),
                      ),
                      const Divider(),
                    ],
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Auto-lock on inactivity',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Automatically locks after ${_timeout.label}',
                        style: const TextStyle(fontSize: 12.5, color: LG.muted),
                      ),
                      trailing: DropdownButton<AutoLockTimeout>(
                        value: _timeout,
                        underline: const SizedBox.shrink(),
                        items: AutoLockTimeout.values
                            .where((t) => t != AutoLockTimeout.never)
                            .map((t) => DropdownMenuItem(
                                  value: t,
                                  child: Text(t.label),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _timeout = v);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              PrimaryCTA(
                label: _busy ? 'Saving…' : 'Done',
                loading: _busy,
                showArrow: false,
                onPressed: _finishOptions,
              ),
            ],
          ),
        ),
      );
    }

    final heading = switch (_stage) {
      _PinSetupStage.verifyCurrent => 'Enter current PIN',
      _PinSetupStage.createPin => 'Create a 6-digit PIN',
      _PinSetupStage.confirmPin => 'Confirm your 6-digit PIN',
      _PinSetupStage.options => '',
    };
    final sub = switch (_stage) {
      _PinSetupStage.verifyCurrent =>
        'Verify your current PIN before choosing a new one.',
      _PinSetupStage.createPin =>
        'Protects your wealth records whenever you open the app or step away.',
      _PinSetupStage.confirmPin => 'Re-enter your 6-digit PIN to confirm.',
      _PinSetupStage.options => '',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('App lock PIN'),
        actions: [
          if (widget.allowSkip)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Later', style: TextStyle(color: LG.muted)),
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Text(heading, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(
                sub,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: LG.muted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 28),
              _PinDots(
                length: AppLockService.pinLength,
                filled: _entered.length,
                hasError: _error != null,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 22,
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: LG.navy,
                        ),
                      )
                    : Text(
                        _error ?? '',
                        style: const TextStyle(
                          color: LG.negative,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              const Spacer(),
              _PinKeypad(
                enabled: !_busy,
                showBiometric: false,
                onDigit: _onDigit,
                onBackspace: _onBackspace,
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// Complete management screen for PIN lock, Biometrics, Auto-lock on idle,
/// Background locking, Auto-logout online sessions, and Vault encryption.
class AppLockSettingsScreen extends StatefulWidget {
  final PortfolioStore store;
  final AppLockService appLock;
  const AppLockSettingsScreen({
    super.key,
    required this.store,
    required this.appLock,
  });

  @override
  State<AppLockSettingsScreen> createState() => _AppLockSettingsScreenState();
}

class _AppLockSettingsScreenState extends State<AppLockSettingsScreen> {
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    widget.appLock.isBiometricHardwareAvailable().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  Future<void> _removePin() async {
    final ok = await confirmActionSheet(
      context,
      title: 'Disable App Lock PIN?',
      consequence:
          'Anyone with access to this unlocked phone will be able to open LonyoGang Heritage without entering a PIN or biometrics.',
      confirmLabel: 'Disable PIN',
    );
    if (!ok || !mounted) return;
    await widget.appLock.disablePin();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('App lock PIN disabled')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([widget.appLock, widget.store]),
        builder: (context, _) {
          final lock = widget.appLock;
          final protected = lock.isEnabled || widget.store.vault.hasPassphrase;
          return WealthPage(
            title: 'App lock & auto-logout',
            subtitle:
                'Require PIN or biometrics to open the app, and automatically lock or sign out after inactivity.',
            children: [
              // Protection status hero card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: protected ? LG.navy : LG.white,
                  borderRadius: BorderRadius.circular(LG.r),
                  border: protected
                      ? null
                      : Border.all(color: LG.negative, width: 1.2),
                ),
                child: Row(children: [
                  Icon(
                    protected
                        ? Icons.verified_user_outlined
                        : Icons.gpp_maybe_outlined,
                    color: protected ? LG.white : LG.negative,
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          protected ? 'App lock active' : 'App is unlocked',
                          style: TextStyle(
                            color: protected ? LG.white : LG.negative,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          protected
                              ? 'Auto-locks after ${lock.idleTimeout.label} of inactivity'
                              : 'Set up a 6-digit PIN and biometrics so the app never stays open.',
                          style: TextStyle(
                            color: protected ? LG.onDarkMuted : LG.muted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 18),
              const SectionTitle('Authentication'),
              SoftCard(
                child: Column(children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.dialpad_rounded,
                        color: LG.navy, size: 20),
                    title: Text(
                      lock.hasPin ? 'Change 6-digit PIN' : 'Set up 6-digit PIN',
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      lock.hasPin
                          ? 'Stored in hardware keystore (PBKDF2-SHA256)'
                          : 'Required to protect the app on launch and idle',
                      style: const TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    trailing: const Icon(Icons.chevron_right,
                        color: LG.muted, size: 18),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AppLockSetupScreen(
                          appLock: lock,
                          requireCurrentPin: lock.hasPin,
                        ),
                      ),
                    ),
                  ),
                  if (_bioAvailable) ...[
                    const Divider(),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.fingerprint,
                          color: LG.navy, size: 22),
                      title: const Text(
                        'Biometric unlock',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 14.5),
                      ),
                      subtitle: const Text(
                        'Fingerprint or face recognition',
                        style: TextStyle(fontSize: 12, color: LG.muted),
                      ),
                      value: lock.biometricEnabled,
                      onChanged: !lock.hasPin
                          ? null
                          : (v) async {
                              if (v) {
                                final ok = await lock.authenticateHardware(
                                    'Enable biometric unlock for LonyoGang Heritage');
                                if (ok) {
                                  await lock.setBiometricEnabled(true);
                                }
                              } else {
                                await lock.setBiometricEnabled(false);
                              }
                            },
                    ),
                  ],
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.enhanced_encryption_outlined,
                        color: LG.navy, size: 20),
                    title: const Text(
                      'Vault passphrase encryption',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      widget.store.vault.hasPassphrase
                          ? 'AES-GCM 256 enabled'
                          : 'Encrypt local database & attachments at rest',
                      style: const TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    trailing: const Icon(Icons.chevron_right,
                        color: LG.muted, size: 18),
                    onTap: () => openWealthPage(
                        context, EncryptionSetupScreen(store: widget.store)),
                  ),
                ]),
              ),
              const SizedBox(height: 18),
              const SectionTitle('Auto-lock & session timeout'),
              SoftCard(
                child: Column(children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.timer_outlined,
                        color: LG.navy, size: 20),
                    title: const Text(
                      'Auto-lock when idle',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    subtitle: const Text(
                      'Locks automatically with no screen activity',
                      style: TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    trailing: DropdownButton<AutoLockTimeout>(
                      value: lock.idleTimeout,
                      underline: const SizedBox.shrink(),
                      items: AutoLockTimeout.values
                          .map((t) => DropdownMenuItem(
                                value: t,
                                child: Text(t.label,
                                    style: const TextStyle(fontSize: 13)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) lock.setIdleTimeout(v);
                      },
                    ),
                  ),
                  const Divider(),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.phonelink_lock_outlined,
                        color: LG.navy, size: 20),
                    title: const Text(
                      'Lock when switching apps',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    subtitle: const Text(
                      'Re-authenticate after leaving LonyoGang Heritage',
                      style: TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    value: lock.lockOnBackground,
                    onChanged: (v) => lock.setLockOnBackground(v),
                  ),
                  if (lock.lockOnBackground) ...[
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.hourglass_bottom_outlined,
                          color: LG.navy, size: 20),
                      title: const Text(
                        'Background grace period',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 14.5),
                      ),
                      subtitle: const Text(
                        'Allows brief camera or file picker returns',
                        style: TextStyle(fontSize: 12, color: LG.muted),
                      ),
                      trailing: DropdownButton<BackgroundGrace>(
                        value: lock.backgroundGrace,
                        underline: const SizedBox.shrink(),
                        items: BackgroundGrace.values
                            .map((g) => DropdownMenuItem(
                                  value: g,
                                  child: Text(g.label,
                                      style: const TextStyle(fontSize: 13)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) lock.setBackgroundGrace(v);
                        },
                      ),
                    ),
                  ],
                  const Divider(),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.logout_rounded,
                        color: LG.navy, size: 20),
                    title: const Text(
                      'Auto-logout online session on idle',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    subtitle: const Text(
                      'Clears online sync tokens when idle timeout triggers',
                      style: TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    value: lock.autoLogoutOnIdle,
                    onChanged: (v) => lock.setAutoLogoutOnIdle(v),
                  ),
                ]),
              ),
              const SizedBox(height: 18),
              if (protected)
                ElevatedButton.icon(
                  onPressed: () async {
                    final lockNow = AppLockScope.scopeOf(context)?.onLockNow;
                    if (lockNow != null) {
                      await lockNow(reason: LockReason.manual);
                    } else {
                      lock.lock(reason: LockReason.manual);
                      await widget.store.lockVault();
                    }
                  },
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Lock app now'),
                ),
              if (lock.hasPin) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: _removePin,
                    child: const Text(
                      'Disable PIN lock',
                      style: TextStyle(color: LG.negative),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      );
}

class _PinDots extends StatelessWidget {
  final int length;
  final int filled;
  final bool hasError;
  const _PinDots({
    required this.length,
    required this.filled,
    required this.hasError,
  });

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < length; i++) ...[
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < filled
                    ? (hasError ? LG.negative : LG.gold)
                    : Colors.transparent,
                border: Border.all(
                  color: hasError
                      ? LG.negative
                      : (i < filled ? LG.gold : LG.lineStrong),
                  width: 1.5,
                ),
              ),
            ),
            if (i < length - 1) const SizedBox(width: 16),
          ],
        ],
      );
}

class _PinKeypad extends StatelessWidget {
  final bool enabled;
  final bool showBiometric;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onBiometric;

  const _PinKeypad({
    required this.enabled,
    required this.showBiometric,
    required this.onDigit,
    required this.onBackspace,
    this.onBiometric,
  });

  @override
  Widget build(BuildContext context) {
    Widget keyButton(String digit) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Material(
              color: LG.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: LG.line, width: 1),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: enabled ? () => onDigit(digit) : null,
                child: SizedBox(
                  height: 58,
                  child: Center(
                    child: Text(
                      digit,
                      style: TextStyle(
                        fontFamily: LG.displayFont,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: enabled ? LG.navy : LG.subtle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        children: [
          Row(children: [keyButton('1'), keyButton('2'), keyButton('3')]),
          Row(children: [keyButton('4'), keyButton('5'), keyButton('6')]),
          Row(children: [keyButton('7'), keyButton('8'), keyButton('9')]),
          Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: showBiometric && onBiometric != null
                    ? Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: enabled ? onBiometric : null,
                          child: const SizedBox(
                            height: 58,
                            child: Center(
                              child: Icon(Icons.fingerprint,
                                  color: LG.sage, size: 28),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox(height: 58),
              ),
            ),
            keyButton('0'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: enabled ? onBackspace : null,
                    child: const SizedBox(
                      height: 58,
                      child: Center(
                        child: Icon(Icons.backspace_outlined,
                            color: LG.navy, size: 22),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
