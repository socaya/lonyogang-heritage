import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/design.dart';
import 'data/app_lock.dart';
import 'data/attachment_store.dart';
import 'data/attachment_syncer.dart';
import 'data/credentials_store.dart';
import 'data/notifications.dart';
import 'data/portfolio_store.dart';
import 'data/remote_sync.dart';
import 'data/resource_hydrator.dart';
import 'data/resource_publisher.dart';
import 'data/sync.dart';
import 'data/sync_outbox.dart';
import 'data/sync_reducer.dart';
import 'presentation/app.dart';
import 'presentation/app_lock_screen.dart';
import 'presentation/onboarding_screens.dart';
import 'presentation/online_scope.dart';
import 'presentation/security_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Clean up any leftover decrypted temp previews from a previous run.
  unawaited(AttachmentStore.cleanupTempPreviews());

  final outbox = SyncOutbox();
  final NotificationScheduler scheduler =
      kIsWeb ? NoopNotificationScheduler() : LocalNotificationScheduler();
  final credentials = CredentialsStore();
  final deviceId = await credentials.getOrCreateDeviceId();
  final appLock = AppLockService();
  await appLock.load();

  final backendBase = Uri.tryParse(
    const String.fromEnvironment('LONYOGANG_BACKEND_URL', defaultValue: ''),
  );
  final hasBackend = backendBase != null && backendBase.toString().isNotEmpty;

  RemoteSyncService? remoteSync;
  AttachmentSyncer? attachmentSyncer;
  late final PortfolioStore lateStore;
  final reducerHolder = <SyncReducer>[];

  if (hasBackend) {
    remoteSync = RemoteSyncService(
      baseUri: backendBase,
      credentialsLoader: credentials.load,
      credentialsSaver: credentials.save,
      outboxLoader: outbox.snapshot,
      outboxAck: outbox.markAccepted,
      pullHandler: (record) async {
        if (reducerHolder.isNotEmpty) {
          await reducerHolder.first.apply(record);
        }
      },
    );
    attachmentSyncer = AttachmentSyncer(
      baseUri: backendBase,
      credentials: credentials,
      tokenRefresher: remoteSync.refreshAccessToken,
    );
  }

  lateStore = PortfolioStore(
    outbox: outbox,
    attachmentSyncer: attachmentSyncer,
    resourcePublisher:
        remoteSync == null ? null : ResourcePublisher(remote: remoteSync),
    deviceId: deviceId,
  );
  final reducer = SyncReducer(lateStore, attachmentSyncer: attachmentSyncer);
  reducerHolder.add(reducer);

  final SyncService sync = remoteSync ?? NoopSyncService();
  runApp(LonyoGangApp(
    store: lateStore,
    scheduler: scheduler,
    sync: sync,
    credentials: credentials,
    appLock: appLock,
  ));
}

/// Root MaterialApp. Displays [SplashScreen] while the portfolio loads on
/// first launch; thereafter renders [AppRoot], which gates on vault lock
/// state, PIN/biometric app lock, foreground idle auto-lock/auto-logout, and
/// onboarding completion.
class LonyoGangApp extends StatefulWidget {
  final PortfolioStore store;
  final NotificationScheduler? scheduler;
  final SyncService? sync;
  final CredentialsStore? credentials;
  final AppLockService? appLock;
  final Duration? splashDuration;
  const LonyoGangApp({
    super.key,
    required this.store,
    this.scheduler,
    this.sync,
    this.credentials,
    this.appLock,
    this.splashDuration,
  });
  @override
  State<LonyoGangApp> createState() => _LonyoGangAppState();
}

class _LonyoGangAppState extends State<LonyoGangApp>
    with WidgetsBindingObserver {
  late final AppLockService _appLock = widget.appLock ?? AppLockService();
  late final bool _ownsAppLock = widget.appLock == null;
  late final CredentialsStore _credentials =
      widget.credentials ?? CredentialsStore();
  bool _schedulerReady = false;
  Timer? _syncTimer;
  Timer? _syncDebounce;
  Timer? _idleTimer;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_syncScheduler);
    widget.store.addListener(_scheduleRemoteSync);
    _appLock.addListener(_onLockConfigChanged);
    if (!_appLock.isLoaded) {
      unawaited(_appLock.load().then((_) {
        if (mounted) _resetIdleTimer();
      }));
    }
    _startSyncTimer();
    _resetIdleTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_syncScheduler);
    widget.store.removeListener(_scheduleRemoteSync);
    _appLock.removeListener(_onLockConfigChanged);
    _syncTimer?.cancel();
    _syncDebounce?.cancel();
    _schedulerDebounce?.cancel();
    _idleTimer?.cancel();
    if (_ownsAppLock) _appLock.dispose();
    final sync = widget.sync;
    if (sync is RemoteSyncService) sync.close();
    widget.store.attachmentSyncer?.close();
    super.dispose();
  }

  void _onLockConfigChanged() {
    if (_appLock.isLocked) {
      _idleTimer?.cancel();
      _idleTimer = null;
    } else {
      _resetIdleTimer();
    }
  }

  bool get _hasAnyProtection =>
      _appLock.isEnabled || widget.store.vault.hasPassphrase;

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (!_hasAnyProtection || _appLock.isLocked || !widget.store.isUnlocked) {
      return;
    }
    final timeout = _appLock.idleTimeout.duration;
    if (timeout == null) return;
    _idleTimer = Timer(timeout, () {
      unawaited(_lockNow(reason: LockReason.idle));
    });
  }

  Future<void> _lockNow({LockReason reason = LockReason.manual}) async {
    _idleTimer?.cancel();
    _idleTimer = null;
    var loggedOutOnline = false;
    if (reason == LockReason.idle && _appLock.autoLogoutOnIdle) {
      try {
        final existing = await _credentials.load();
        if (existing != null) {
          await _credentials.clear();
          final sync = widget.sync;
          if (sync is RemoteSyncService) {
            await sync.wipeLocalCredentials();
          }
          loggedOutOnline = true;
        }
      } catch (_) {}
    }
    _appLock.lock(
      reason: reason,
      loggedOutOnlineSession: loggedOutOnline,
    );
    await widget.store.lockVault();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _runRemoteSync(),
    );
  }

  bool _privacyObscured = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (!_appLock.isExternalPickerActive) {
          _backgroundedAt ??= DateTime.now();
          if (_hasAnyProtection && !_privacyObscured && mounted) {
            setState(() => _privacyObscured = true);
          }
        }
        _syncTimer?.cancel();
        _syncTimer = null;
        _syncDebounce?.cancel();
        _syncDebounce = null;
        _idleTimer?.cancel();
        _idleTimer = null;
        unawaited(AttachmentStore.cleanupTempPreviews());
        if (state == AppLifecycleState.detached &&
            _hasAnyProtection &&
            !_appLock.isExternalPickerActive) {
          unawaited(_lockNow(reason: LockReason.background));
        }
        break;
      case AppLifecycleState.resumed:
        if (_privacyObscured && mounted) {
          setState(() => _privacyObscured = false);
        }
        final pausedAt = _backgroundedAt;
        _backgroundedAt = null;
        if (_appLock.isExternalPickerActive) {
          _resetIdleTimer();
        } else if (pausedAt != null && _hasAnyProtection) {
          final away = DateTime.now().difference(pausedAt);
          final idleDur = _appLock.idleTimeout.duration;
          final hitBackgroundLock =
              _appLock.lockOnBackground && away >= _appLock.backgroundGrace.duration;
          final hitIdleTimeout = idleDur != null && away >= idleDur;
          if (hitIdleTimeout) {
            unawaited(_lockNow(reason: LockReason.idle));
          } else if (hitBackgroundLock) {
            unawaited(_lockNow(reason: LockReason.background));
          } else {
            _resetIdleTimer();
          }
        } else {
          _resetIdleTimer();
        }
        unawaited(_runRemoteSync());
        _startSyncTimer();
        break;
      case AppLifecycleState.inactive:
        if (_hasAnyProtection &&
            !_privacyObscured &&
            !_appLock.isExternalPickerActive &&
            mounted) {
          setState(() => _privacyObscured = true);
        }
        break;
    }
  }

  void _scheduleRemoteSync() {
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(seconds: 2), _runRemoteSync);
  }

  Future<void> _runRemoteSync() async {
    final sync = widget.sync;
    if (sync == null) return;
    if (!widget.store.isUnlocked || widget.store.vault.activeKey == null) {
      return;
    }
    final creds = await _credentials.load();
    if (creds == null) return;
    try {
      await widget.store.retryPendingAttachments();
      await sync.sync();
    } catch (_) {
      // Transient network issues are surfaced via sync.status / lastError.
    }
  }

  Timer? _schedulerDebounce;

  Future<void> _syncScheduler() async {
    final scheduler = widget.scheduler;
    if (scheduler == null || !_schedulerReady) return;
    _schedulerDebounce?.cancel();
    _schedulerDebounce = Timer(const Duration(milliseconds: 1200), () async {
      try {
        await scheduler.syncWith(
            computeScheduledAlerts(widget.store.state, DateTime.now()));
      } catch (_) {}
    });
  }

  Future<void> _primeScheduler() async {
    final scheduler = widget.scheduler;
    if (scheduler == null) return;
    try {
      await scheduler.initialize();
      _schedulerReady = true;
      await _syncScheduler();
    } catch (e) {
      debugPrint('Notification scheduler unavailable: $e');
    }
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    final name = settings.name ?? '';
    if (name == '/' || name == '/home') {
      return MaterialPageRoute<void>(
          builder: (_) => AppRoot(store: widget.store));
    }
    if (name == '/signin') {
      return MaterialPageRoute<void>(builder: (_) => const SignInScreen());
    }
    if (name == '/recover') {
      return MaterialPageRoute<void>(
          builder: (_) => const RecoverAccountScreen());
    }
    return MaterialPageRoute<void>(
        builder: (_) => NotFoundScreen(attemptedTarget: settings.name));
  }

  @override
  Widget build(BuildContext context) {
    final syncService = widget.sync;
    final remote = syncService is RemoteSyncService ? syncService : null;
    return AppLockScope(
      service: _appLock,
      onLockNow: _lockNow,
      child: OnlineScope(
        sync: remote,
        credentials: _credentials,
        onSignInSuccess: remote == null
            ? null
            : () async {
                final s = widget.store.state;
                final looksEmpty = s.assets.isEmpty &&
                    s.liabilities.isEmpty &&
                    s.events.isEmpty &&
                    s.goals.isEmpty &&
                    s.documents.isEmpty &&
                    s.scheduled.isEmpty &&
                    s.expenses.isEmpty;
                if (widget.store.isUnlocked &&
                    widget.store.vault.activeKey != null &&
                    looksEmpty) {
                  try {
                    await ResourceHydrator(
                      remote: remote,
                      reducer: SyncReducer(widget.store,
                          attachmentSyncer: widget.store.attachmentSyncer),
                    ).hydrate();
                  } catch (_) {}
                }
                try {
                  final me = await remote.fetchMe();
                  final name = me['displayName']?.toString().trim();
                  if (name != null &&
                      name.isNotEmpty &&
                      widget.store.state.ownerName.isEmpty) {
                    await widget.store.setOwner(name);
                  }
                } catch (_) {}
                await remote.sync(force: true);
              },
        child: MaterialApp(
          title: 'LonyoGang Heritage',
          debugShowCheckedModeBanner: false,
          theme: LG.theme,
          onGenerateRoute: _onGenerateRoute,
          builder: (context, child) => Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _resetIdleTimer(),
            onPointerMove: (_) => _resetIdleTimer(),
            onPointerSignal: (_) => _resetIdleTimer(),
            child: AnimatedBuilder(
              animation: Listenable.merge([widget.store.vault, _appLock]),
              builder: (context, _) {
                final showLock = _appLock.isLocked;
                final showUnlock = !showLock &&
                    widget.store.isLoaded &&
                    !widget.store.isUnlocked;
                final showVeil = !showLock && !showUnlock && _privacyObscured;
                final covered = showLock || showUnlock || showVeil;
                // Keep `child` (the Navigator) mounted underneath overlays so
                // backgrounding, opening system pickers, or locking the app
                // never disposes active routes or unsaved forms.
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    TickerMode(
                      enabled: !covered,
                      child: IgnorePointer(
                        ignoring: covered,
                        child: ExcludeSemantics(
                          excluding: covered,
                          child: child ?? const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    if (showLock)
                      Positioned.fill(
                        child: HeroControllerScope.none(
                          child: Navigator(
                            key: const ValueKey('app-lock-overlay-nav'),
                            onGenerateRoute: (_) => MaterialPageRoute<void>(
                              builder: (_) => AppLockScreen(
                                store: widget.store,
                                appLock: _appLock,
                              ),
                            ),
                          ),
                        ),
                      )
                    else if (showUnlock)
                      Positioned.fill(
                        child: HeroControllerScope.none(
                          child: Navigator(
                            key: const ValueKey('vault-unlock-overlay-nav'),
                            onGenerateRoute: (_) => MaterialPageRoute<void>(
                              builder: (_) => UnlockScreen(store: widget.store),
                            ),
                          ),
                        ),
                      )
                    else if (showVeil)
                      const Positioned.fill(
                        child: Scaffold(
                          backgroundColor: LG.navy,
                          body: Center(
                            child: Icon(Icons.lock_outline_rounded,
                                color: LG.gold, size: 42),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          home: widget.store.isLoaded
              ? AppRoot(store: widget.store)
              : SplashScreen(
                  store: widget.store,
                  minimumVisible:
                      widget.splashDuration ?? const Duration(milliseconds: 650),
                  onReady: (context) async {
                    await _primeScheduler();
                    if (!context.mounted) return;
                    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
                        builder: (_) => AppRoot(store: widget.store)));
                  },
                ),
        ),
      ),
    );
  }
}
