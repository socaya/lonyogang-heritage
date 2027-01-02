import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/core/secure_storage.dart';
import 'package:lonyogang_heritage/data/app_lock.dart';
import 'package:lonyogang_heritage/data/biometric.dart';
import 'package:lonyogang_heritage/data/credentials_store.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/remote_sync.dart';
import 'package:lonyogang_heritage/main.dart';
import 'package:lonyogang_heritage/presentation/app_lock_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBiometricGateway extends BiometricGateway {
  final bool available;
  final bool succeed;
  _FakeBiometricGateway({this.available = true, this.succeed = true});

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async => succeed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OsSecureKvStore.clearFallbackMemory();
  });

  test('AppLockService hashes PIN in keystore, locks on cold load, and enforces cooldown after 5 failures',
      () async {
    final secure = InMemorySecureKvStore();
    final lock = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: true, succeed: true),
    );
    await lock.load();
    expect(lock.isEnabled, isFalse);
    expect(lock.isLocked, isFalse);

    await lock.setPin('482910');
    expect(lock.hasPin, isTrue);
    expect(lock.isLocked, isFalse);

    // Cold launch into a new AppLockService instance must start LOCKED.
    final cold = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: true, succeed: true),
    );
    await cold.load();
    expect(cold.hasPin, isTrue);
    expect(cold.isLocked, isTrue);

    // 5 wrong attempts trigger cooldown.
    for (var i = 0; i < 5; i++) {
      expect(await cold.verifyPin('111111'), isFalse);
    }
    expect(cold.isInCooldown, isTrue);
    expect(cold.cooldownSecondsRemaining, greaterThan(0));
    // Even the right PIN is blocked during cooldown.
    expect(await cold.verifyPin('482910'), isFalse);

    // Persisted lockout survives cold restart so restarting the app cannot bypass cooldown.
    final coldAfterLockout = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: true, succeed: true),
    );
    await coldAfterLockout.load();
    expect(coldAfterLockout.isInCooldown, isTrue);
    expect(await coldAfterLockout.verifyPin('482910'), isFalse);

    // Re-setting a PIN clears lockout state and a fresh unlocked session accepts the PIN.
    final freshSecure = InMemorySecureKvStore();
    final fresh = AppLockService(
      secureStorage: freshSecure,
      biometric: _FakeBiometricGateway(available: true, succeed: true),
    );
    await fresh.load();
    await fresh.setPin('482910');
    fresh.lock(reason: LockReason.manual);
    expect(await fresh.verifyPin('482910'), isTrue);
    expect(fresh.isLocked, isFalse);
  });

  test('AppLockService supports biometric unlock when enabled', () async {
    final secure = InMemorySecureKvStore();
    final lock = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: true, succeed: true),
    );
    await lock.load();
    await lock.setPin('739152');
    await lock.setBiometricEnabled(true);
    lock.lock(reason: LockReason.manual);
    expect(lock.isLocked, isTrue);

    expect(await lock.unlockWithBiometrics(), isTrue);
    expect(lock.isLocked, isFalse);
  });

  testWidgets('AppLockScreen keypad unlocks on valid 6-digit PIN and rejects wrong PIN',
      (tester) async {
    final secure = InMemorySecureKvStore();
    final store = PortfolioStore();
    await store.loadDemo();
    final lock = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: false, succeed: false),
      kdfIterations: 1000,
    );
    await tester.runAsync(() async {
      await lock.load();
      await lock.setPin('258046');
    });
    lock.lock(reason: LockReason.manual);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AppLockScreen(store: store, appLock: lock),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Enter your PIN'), findsOneWidget);

    // Enter wrong PIN "111111"
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text('1'));
      await tester.pump();
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();
    expect(lock.isLocked, isTrue);
    expect(find.textContaining('Incorrect PIN'), findsOneWidget);

    // Enter correct PIN "258046"
    for (final digit in ['2', '5', '8', '0', '4', '6']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();
    expect(lock.isLocked, isFalse);
  });

  testWidgets('LonyoGangApp auto-locks and auto-logs out online session after foreground idle timeout',
      (tester) async {
    final secure = InMemorySecureKvStore();
    final creds = CredentialsStore(secureStorage: secure);
    await creds.save(const RemoteSyncCredentials(
      deviceId: 'dev-1',
      accessToken: 'tok-access',
      refreshToken: 'tok-refresh',
    ));

    final store = PortfolioStore();
    await store.loadDemo();

    final lock = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: false, succeed: false),
      kdfIterations: 1000,
    );
    await tester.runAsync(() async {
      await lock.load();
      await lock.setPin('369258');
      await lock.setIdleTimeout(AutoLockTimeout.seconds30);
      await lock.setAutoLogoutOnIdle(true);
    });

    await tester.pumpWidget(LonyoGangApp(
      store: store,
      credentials: creds,
      appLock: lock,
    ));
    await tester.pump();

    expect(lock.isLocked, isFalse);
    expect(find.text('Enter your PIN'), findsNothing);

    // Advance past 30s foreground inactivity timeout.
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();

    expect(lock.isLocked, isTrue);
    expect(lock.lockReason, LockReason.idle);
    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(find.textContaining('Signed out & locked'), findsOneWidget);
    // Online credentials were cleared on idle auto-logout.
    expect(await creds.load(), isNull);
  });

  testWidgets('LonyoGangApp locks immediately on background resume when grace is immediate',
      (tester) async {
    final secure = InMemorySecureKvStore();
    final store = PortfolioStore();
    await store.loadDemo();

    final lock = AppLockService(
      secureStorage: secure,
      biometric: _FakeBiometricGateway(available: false, succeed: false),
      kdfIterations: 1000,
    );
    await tester.runAsync(() async {
      await lock.load();
      await lock.setPin('947261');
      await lock.setLockOnBackground(true);
      await lock.setBackgroundGrace(BackgroundGrace.immediate);
    });

    await tester.pumpWidget(LonyoGangApp(
      store: store,
      appLock: lock,
    ));
    await tester.pump();
    expect(lock.isLocked, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(lock.isLocked, isTrue);
    expect(lock.lockReason, LockReason.background);
    expect(find.text('Enter your PIN'), findsOneWidget);
  });
}
