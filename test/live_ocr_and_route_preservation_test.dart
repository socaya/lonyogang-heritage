import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/core/secure_storage.dart';
import 'package:lonyogang_heritage/data/app_lock.dart';
import 'package:lonyogang_heritage/data/biometric.dart';
import 'package:lonyogang_heritage/data/credentials_store.dart';
import 'package:lonyogang_heritage/data/ocr_service.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/remote_sync.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/main.dart';
import 'package:lonyogang_heritage/presentation/app_lock_screen.dart';
import 'package:lonyogang_heritage/presentation/expenses_screen.dart';
import 'package:lonyogang_heritage/presentation/security_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoBio extends BiometricGateway {
  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<bool> authenticate(String reason) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OsSecureKvStore.clearFallbackMemory();
  });

  test('LiveReceiptStabilityTracker requires consistent frames before auto-capture',
      () {
    final tracker = LiveReceiptStabilityTracker(requiredConsistentFrames: 2);

    // 1. Blank frame stays searching.
    final s0 = tracker.ingest(const OcrScanResult(rawText: ''));
    expect(s0.stage, LiveScanStage.searching);
    expect(s0.shouldAutoCapture, isFalse);

    // 2. Text without total amount stays reading.
    final s1 = tracker.ingest(const OcrScanResult(
      rawText: 'CARREFOUR KAMPALA\nReceipt No: 9012',
      merchant: 'Carrefour Kampala',
      referenceNumber: '9012',
    ));
    expect(s1.stage, LiveScanStage.reading);
    expect(s1.shouldAutoCapture, isFalse);

    // 3. First frame with total + supporting details moves to stabilizing.
    final fullFrame = OcrScanResult(
      rawText: 'CARREFOUR KAMPALA\nReceipt No: 9012\nMilk 2 x 4,500 = 9,000\nTOTAL 45,000',
      amountUgx: 45000,
      merchant: 'Carrefour Kampala',
      referenceNumber: '9012',
      category: 'Food & groceries',
      items: const [
        ExpenseLineItem(name: 'Milk', quantity: 2, unit: 'pcs', unitCostUgx: 4500),
      ],
    );
    final s2 = tracker.ingest(fullFrame);
    expect(s2.stage, LiveScanStage.stabilizing);
    expect(s2.shouldAutoCapture, isFalse);

    // 4. Second consistent frame triggers auto-capture!
    final s3 = tracker.ingest(fullFrame);
    expect(s3.stage, LiveScanStage.ready);
    expect(s3.shouldAutoCapture, isTrue);
    expect(s3.bestResult?.amountUgx, 45000);
    expect(s3.bestResult?.referenceNumber, '9012');
    expect(s3.detectedFields, contains('UGX 45,000'));
    expect(s3.detectedFields, contains('#9012'));
  });

  test('OcrService.mergeResults combines high-res and live scans without losing fields',
      () {
    const highRes = OcrScanResult(
      rawText: 'TOTAL 68,500\nVAT 10,450',
      amountUgx: 68500,
      taxUgx: 10450,
    );
    const live = OcrScanResult(
      rawText: 'QUALITY SUPERMARKET\nRCT-4412\nSugar 10,000\nOil 58,500\nTOTAL 68,500',
      amountUgx: 68500,
      merchant: 'Quality Supermarket',
      referenceNumber: 'RCT-4412',
      category: 'Food & groceries',
      items: [
        ExpenseLineItem(name: 'Sugar', quantity: 1, unit: 'kg', unitCostUgx: 10000),
        ExpenseLineItem(name: 'Oil', quantity: 1, unit: 'L', unitCostUgx: 58500),
      ],
    );

    final merged = OcrService.mergeResults(highRes, live);
    expect(merged.amountUgx, 68500);
    expect(merged.taxUgx, 10450);
    expect(merged.merchant, 'Quality Supermarket');
    expect(merged.referenceNumber, 'RCT-4412');
    expect(merged.category, 'Food & groceries');
    expect(merged.items, hasLength(2));
  });

  testWidgets(
      'LonyoGangApp preserves pushed ExpenseForm across inactive/paused/resumed and AppLock unlock',
      (tester) async {
    final secure = InMemorySecureKvStore();
    final store = PortfolioStore();
    await store.loadDemo();
    final lock = AppLockService(
      secureStorage: secure,
      biometric: _NoBio(),
      kdfIterations: 1000,
    );
    await tester.runAsync(() async {
      await lock.load();
      await lock.setPin('135790');
      await lock.setLockOnBackground(true);
      await lock.setBackgroundGrace(BackgroundGrace.immediate);
    });

    await tester.pumpWidget(LonyoGangApp(store: store, appLock: lock));
    await tester.pumpAndSettle();

    // Open New Expense form via center + button -> Daily expense.
    await tester.tap(find.byIcon(Icons.add_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily expense'));
    await tester.pumpAndSettle();
    expect(find.text('New expense'), findsWidgets);

    // Simulate OS camera / app-switcher lifecycle (inactive -> hidden -> paused -> hidden -> inactive -> resumed).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    // App locked due to immediate background grace.
    expect(lock.isLocked, isTrue);
    expect(find.text('Enter your PIN'), findsOneWidget);

    // Unlock with PIN — must return directly to ExpenseForm, NOT Dashboard!
    for (final d in ['1', '3', '5', '7', '9', '0']) {
      await tester.tap(find.descendant(
        of: find.byType(AppLockScreen),
        matching: find.text(d),
      ));
      await tester.pump();
    }
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();

    expect(lock.isLocked, isFalse);
    expect(find.text('New expense'), findsWidgets);
    expect(find.text('TOTAL NET WORTH'), findsNothing);
  });

  testWidgets(
      'AppLockService.runWithExternalPicker suppresses background lock while gallery/file picker is open',
      (tester) async {
    final secure = InMemorySecureKvStore();
    final store = PortfolioStore();
    await store.loadDemo();
    final lock = AppLockService(
      secureStorage: secure,
      biometric: _NoBio(),
      kdfIterations: 1000,
    );
    await tester.runAsync(() async {
      await lock.load();
      await lock.setPin('246810');
      await lock.setLockOnBackground(true);
      await lock.setBackgroundGrace(BackgroundGrace.immediate);
    });

    await tester.pumpWidget(LonyoGangApp(store: store, appLock: lock));
    await tester.pumpAndSettle();

    await lock.runWithExternalPicker(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });

    // Returning from intentional OS picker must NOT lock the user out.
    expect(lock.isLocked, isFalse);
  });

  testWidgets('ExpenseForm applies initial OCR values including category and payment dropdowns',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    final ocr = OcrScanResult(
      rawText: 'SHELL BUGOLOBI\nReceipt No: SH-8821\nFuel 25L x 5,400 = 135,000\nPaid via MTN MoMo\nTOTAL 135,000',
      amountUgx: 135000,
      merchant: 'Shell Bugolobi',
      description: 'Fuel at Shell Bugolobi',
      category: 'Transport',
      paymentMethod: 'Mobile money',
      referenceNumber: 'SH-8821',
      date: DateTime(2026, 11, 20),
      items: const [
        ExpenseLineItem(
            name: 'Fuel', quantity: 25, unit: 'L', unitCostUgx: 5400),
      ],
    );

    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseForm(store: store, initialOcr: ocr),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Fuel at Shell Bugolobi'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget);
    expect(find.text('135000'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Shell Bugolobi'), findsOneWidget);
    expect(find.text('SH-8821'), findsOneWidget);
    expect(find.text('Mobile money'), findsOneWidget);
  });

  test('isDemoMode persists across cold reload and startFreshAccount clears demo data to UGX 0',
      () async {
    final store = PortfolioStore();
    await store.loadDemo();
    expect(store.isDemoMode, isTrue);
    expect(store.totals.netWorth, greaterThan(0));

    // Cold reload into a fresh PortfolioStore instance must still know it is demo mode.
    final reloaded = PortfolioStore();
    await reloaded.load();
    expect(reloaded.isDemoMode, isTrue);
    expect(reloaded.state.assets, isNotEmpty);

    // Switching to a fresh real account clears every demo entry and starts at UGX 0.
    await reloaded.startFreshAccount(
      ownerName: 'Stephen Heritage',
      passphrase: 'strong-passphrase-123',
    );
    expect(reloaded.isDemoMode, isFalse);
    expect(reloaded.state.ownerName, 'Stephen Heritage');
    expect(reloaded.state.onboardingDone, isTrue);
    expect(reloaded.state.assets, isEmpty);
    expect(reloaded.state.liabilities, isEmpty);
    expect(reloaded.totals.netWorth, 0);
    expect(reloaded.vault.hasPassphrase, isTrue);
  });

  testWidgets('HomeScreen demo banner lets user exit demo and create a real UGX 0 portfolio',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final store = PortfolioStore();
    await store.loadDemo();
    final lock = AppLockService(
      secureStorage: InMemorySecureKvStore(),
      biometric: _NoBio(),
      kdfIterations: 1000,
    );
    await tester.runAsync(() => lock.load());

    await tester.pumpWidget(LonyoGangApp(store: store, appLock: lock));
    await tester.pumpAndSettle();

    // Demo banner is visible directly on HomeScreen.
    expect(find.text('Exit demo & create real account'), findsOneWidget);
    await tester.tap(find.text('Exit demo & create real account'));
    await tester.pumpAndSettle();

    // Step 1: Enter real portfolio name.
    await tester.enterText(find.byType(TextFormField), 'My Real Wealth');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Step 2: Keep default tracked categories.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Step 3: Confirm & create portfolio.
    expect(find.text('UGX 0'), findsOneWidget);
    await tester.tap(find.text('Create portfolio'));
    await tester.pumpAndSettle();

    // Skip optional App Lock setup prompt during onboarding.
    if (find.text('Later').evaluate().isNotEmpty) {
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
    }

    expect(store.isDemoMode, isFalse);
    expect(store.state.ownerName, 'My Real Wealth');
    expect(store.state.assets, isEmpty);
    expect(store.totals.netWorth, 0);
    expect(find.text('Exit demo & create real account'), findsNothing);
    expect(find.text('UGX 0'), findsWidgets);
  });

  testWidgets(
      'Locked vault renders exactly one UnlockScreen with empty non-autofill field and unlocks with saved passphrase',
      (tester) async {
    final store = PortfolioStore();
    await tester.runAsync(() async {
      await store.load();
      await store.startFreshAccount(
        ownerName: 'Vault Owner',
        passphrase: 'MyVaultPass#2027',
      );
      await store.lockVault();
    });
    expect(store.isUnlocked, isFalse);

    await tester.pumpWidget(LonyoGangApp(store: store));
    await tester.pumpAndSettle();

    // Exactly ONE UnlockScreen mounted (no duplicate in AppRoot contesting IME focus).
    expect(find.byType(UnlockScreen), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, isEmpty);
    expect(field.autofocus, isFalse);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.autofillHints, isNull);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

    // Wrong passphrase shows friendly error and clears stale IME buffer cleanly.
    await tester.enterText(find.byType(TextField), 'WrongPass1234');
    await tester.tap(find.text('Unlock'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();
    expect(store.isUnlocked, isFalse);
    expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
    expect(field.controller?.text, isEmpty);
    expect(field.controller?.value.composing, TextRange.empty);

    // Typing a typo, tapping Clear (x), then entering saved passphrase unlocks cleanly.
    await tester.enterText(find.byType(TextField), 'TypoValue');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    expect(field.controller?.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'MyVaultPass#2027');
    await tester.tap(find.text('Unlock'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();

    expect(store.isUnlocked, isTrue);
    expect(find.byType(UnlockScreen), findsNothing);
    expect(find.text('TOTAL NET WORTH'), findsOneWidget);
  });

  testWidgets('More -> Reset database to 0 signs out, clears PIN/encryption, and returns to Welcome at UGX 0',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final secure = InMemorySecureKvStore();
    final creds = CredentialsStore(secureStorage: secure);
    await creds.save(const RemoteSyncCredentials(
      deviceId: 'dev-9',
      accessToken: 'tok-a',
      refreshToken: 'tok-r',
    ));

    final store = PortfolioStore();
    await store.loadDemo();
    final lock = AppLockService(
      secureStorage: secure,
      biometric: _NoBio(),
      kdfIterations: 1000,
    );
    await tester.runAsync(() async {
      await lock.load();
      await lock.setPin('123456');
    });

    await tester.pumpWidget(LonyoGangApp(
      store: store,
      credentials: creds,
      appLock: lock,
    ));
    await tester.pumpAndSettle();

    // Go to More tab and scroll down to Reset database to 0.
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    for (var i = 0; i < 6 && find.text('Reset database to 0').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
    }
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset database to 0'));
    await tester.pumpAndSettle();

    // Confirm destructive reset sheet.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Reset database to 0'));
    await tester.pumpAndSettle();

    expect(store.state.assets, isEmpty);
    expect(store.state.liabilities, isEmpty);
    expect(store.state.onboardingDone, isFalse);
    expect(store.isDemoMode, isFalse);
    expect(store.totals.netWorth, 0);
    expect(lock.hasPin, isFalse);
    expect(await creds.load(), isNull);
    expect(find.text('Create local portfolio'), findsOneWidget);
  });
}
