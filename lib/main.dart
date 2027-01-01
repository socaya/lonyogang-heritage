import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/design.dart';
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
  ));
}

/// Root MaterialApp. Displays [SplashScreen] while the portfolio loads on
/// first launch; thereafter renders [AppRoot], which gates on vault lock
/// state and onboarding completion.
class LonyoGangApp extends StatefulWidget {
  final PortfolioStore store;
  final NotificationScheduler? scheduler;
  final SyncService? sync;
  final CredentialsStore? credentials;
  final Duration? splashDuration;
  const LonyoGangApp({
    super.key,
    required this.store,
    this.scheduler,
    this.sync,
    this.credentials,
    this.splashDuration,
  });
  @override
  State<LonyoGangApp> createState() => _LonyoGangAppState();
}

class _LonyoGangAppState extends State<LonyoGangApp>
    with WidgetsBindingObserver {
  bool _schedulerReady = false;
  Timer? _syncTimer;
  Timer? _syncDebounce;
  DateTime? _backgroundedAt;

  /// Grace period before locking a passphrase-protected vault after
  /// backgrounding so brief OS pickers (camera/file picker/authenticator app)
  /// do not immediately lock the user out while returning from them.
  static const Duration _autoLockGrace = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_syncScheduler);
    widget.store.addListener(_scheduleRemoteSync);
    _startSyncTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_syncScheduler);
    widget.store.removeListener(_scheduleRemoteSync);
    _syncTimer?.cancel();
    _syncDebounce?.cancel();
    final sync = widget.sync;
    if (sync is RemoteSyncService) sync.close();
    widget.store.attachmentSyncer?.close();
    super.dispose();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _runRemoteSync(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _backgroundedAt ??= DateTime.now();
        _syncTimer?.cancel();
        _syncTimer = null;
        _syncDebounce?.cancel();
        _syncDebounce = null;
        unawaited(AttachmentStore.cleanupTempPreviews());
        if (state == AppLifecycleState.detached &&
            widget.store.vault.hasPassphrase) {
          unawaited(widget.store.lockVault());
        }
        break;
      case AppLifecycleState.resumed:
        final pausedAt = _backgroundedAt;
        _backgroundedAt = null;
        if (pausedAt != null &&
            widget.store.vault.hasPassphrase &&
            DateTime.now().difference(pausedAt) >= _autoLockGrace) {
          unawaited(widget.store.lockVault());
        }
        unawaited(_runRemoteSync());
        _startSyncTimer();
        break;
      case AppLifecycleState.inactive:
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
    try {
      await widget.store.retryPendingAttachments();
      await sync.sync();
    } catch (_) {
      // Transient network issues are surfaced via sync.status / lastError.
    }
  }

  Future<void> _syncScheduler() async {
    final scheduler = widget.scheduler;
    if (scheduler == null || !_schedulerReady) return;
    try {
      await scheduler.syncWith(
          computeScheduledAlerts(widget.store.state, DateTime.now()));
    } catch (_) {}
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
    return OnlineScope(
      sync: remote,
      credentials: widget.credentials ?? CredentialsStore(),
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
        builder: (context, child) => AnimatedBuilder(
          animation: widget.store.vault,
          builder: (context, _) {
            if (widget.store.isLoaded && !widget.store.isUnlocked) {
              return UnlockScreen(store: widget.store);
            }
            return child ?? const SizedBox.shrink();
          },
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
    );
  }
}
