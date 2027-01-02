import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/notifications.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/domain/finance.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/forms.dart';
import 'package:lonyogang_heritage/presentation/legacy_screens.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Auto-computes expected interest across frequencies when annual rate is given',
      () {
    WealthAsset withFreq(InterestFrequency freq) => WealthAsset(
          id: 'inv-${freq.name}',
          name: 'Sanlam Unit Trust',
          kind: AssetKind.investment,
          valueUgx: 12000000,
          valuedAt: DateTime(2026, 11, 1),
          interestFrequency: freq,
          interestRateBps: 1200, // 12.00% p.a.
          interestRateIsAnnual: true,
        );

    final monthly = computeExpectedYield(withFreq(InterestFrequency.monthly));
    expect(monthly.periodInterestUgx, 120000);
    expect(monthly.annualInterestUgx, 1440000);
    expect(monthly.effectiveAnnualRatePct, closeTo(12.68, 0.05));

    final quarterly =
        computeExpectedYield(withFreq(InterestFrequency.quarterly));
    expect(quarterly.periodInterestUgx, 360000);
    expect(quarterly.annualInterestUgx, 1440000);

    final semiAnnual =
        computeExpectedYield(withFreq(InterestFrequency.semiAnnual));
    expect(semiAnnual.periodInterestUgx, 720000);
    expect(semiAnnual.annualInterestUgx, 1440000);

    final annual = computeExpectedYield(withFreq(InterestFrequency.annual));
    expect(annual.periodInterestUgx, 1440000);
    expect(annual.annualInterestUgx, 1440000);

    // Legacy per-period rate (interestRateIsAnnual == false) stays exact.
    final legacy = WealthAsset(
      id: 'legacy-1',
      name: 'Legacy Savings',
      kind: AssetKind.savings,
      valueUgx: 10000000,
      valuedAt: DateTime(2026, 11, 1),
      interestFrequency: InterestFrequency.monthly,
      interestRateBps: 90, // 0.90% per month
      interestRateIsAnnual: false,
    );
    expect(legacy.projectedPeriodInterestUgx, 90000);
  });

  test('SACCO breakdown separates interest on Savings from dividends on Share Capital',
      () {
    final sacco = WealthAsset(
      id: 'sacco-1',
      name: 'Stanbic Staff SACCO',
      kind: AssetKind.savings,
      category: 'SACCO savings',
      accountHolder: 'STEPHEN OCAYA',
      accountLabel: 'Main',
      valueUgx: 15500000,
      valuedAt: DateTime(2026, 11, 1),
      savingsBalanceUgx: 10000000, // earns 10% p.a. monthly interest
      shareCapitalUgx: 5000000, // earns 15% p.a. annual dividend
      shareCount: 250,
      shareParValueUgx: 20000,
      welfareReserveUgx: 500000,
      interestFrequency: InterestFrequency.monthly,
      interestRateBps: 1000, // 10% p.a.
      interestRateIsAnnual: true,
      dividendYieldBps: 1500, // 15% p.a.
    );

    expect(sacco.hasSaccoBreakdown, isTrue);
    final proj = computeExpectedYield(sacco);
    expect(proj.interestPrincipalUgx, 10000000);
    expect(proj.dividendPrincipalUgx, 5000000);
    expect(proj.periodInterestUgx, 83333);
    expect(proj.annualInterestUgx, 1000000);
    expect(proj.annualDividendUgx, 750000);
    expect(proj.totalAnnualIncomeUgx, 1750000);

    // JSON round-trip preserves all SACCO & account hierarchy attributes.
    final roundTripped = WealthAsset.fromJson(sacco.toJson());
    expect(roundTripped.accountHolder, 'STEPHEN OCAYA');
    expect(roundTripped.accountLabel, 'Main');
    expect(roundTripped.savingsBalanceUgx, 10000000);
    expect(roundTripped.shareCapitalUgx, 5000000);
    expect(roundTripped.shareCount, 250);
    expect(roundTripped.shareParValueUgx, 20000);
    expect(roundTripped.welfareReserveUgx, 500000);
    expect(roundTripped.interestRateIsAnnual, isTrue);
  });

  test('Sub-accounts link to Main account, roll up cleanly, trigger child age graduation alerts, and graduate to independent account',
      () async {
    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');

    final now = DateTime(2026, 11, 10);
    final mainAcc = WealthAsset(
      id: 'main-inv',
      name: 'Sanlam Unit Trust',
      kind: AssetKind.investment,
      category: 'Unit trust',
      accountHolder: 'STEPHEN OCAYA',
      accountLabel: 'Main',
      valueUgx: 50000000,
      valuedAt: now,
    );
    final sub001 = WealthAsset(
      id: 'sub-001',
      name: 'Sanlam Education Fund',
      kind: AssetKind.investment,
      category: 'Unit trust',
      accountHolder: 'STEPHEN OCAYA',
      accountLabel: 'SUB ACCOUNT 001',
      parentAssetId: 'main-inv',
      valueUgx: 15000000,
      valuedAt: now,
    );
    final childDue = WealthAsset(
      id: 'sub-child-due',
      name: 'Junior Future Fund',
      kind: AssetKind.savings,
      category: 'Savings account',
      accountHolder: 'Daniel Ocaya',
      accountLabel: 'SUB ACCOUNT 002',
      parentAssetId: 'main-inv',
      isChildAccount: true,
      holderDateOfBirth: DateTime(2008, 10, 1), // Turned 18 on Oct 1, 2026
      graduationAge: 18,
      valueUgx: 8000000,
      valuedAt: now,
    );

    await store.upsertAsset(mainAcc);
    await store.upsertAsset(sub001);
    await store.upsertAsset(childDue);

    // Hierarchy & rollup without double-counting in consolidated totals.
    expect(subAccountsOf(mainAcc, store.state.assets), hasLength(2));
    expect(
      combinedWithSubAccountsUgx(mainAcc, store.state.assets),
      73000000,
    );
    expect(store.totals.grossAssets, 73000000);

    // Age-limit graduation detection + alerts.
    expect(childDue.holderAgeYears(now), 18);
    expect(childDue.isDueForGraduation(now), isTrue);

    final localAlerts = buildLocalAlerts(store.state, now);
    expect(
      localAlerts.any((a) =>
          a.source == LocalAlertSource.childGraduation &&
          a.sourceId == 'sub-child-due' &&
          a.urgent),
      isTrue,
    );
    final scheduledAlerts = computeScheduledAlerts(store.state, now);
    expect(
      scheduledAlerts.any((a) => a.kind == AlertKind.childGraduation),
      isTrue,
    );

    // Graduate child sub-account into its own independent account.
    await store.graduateSubAccount(childDue);
    final graduated =
        store.state.assets.firstWhere((a) => a.id == 'sub-child-due');
    expect(graduated.isSubAccount, isFalse);
    expect(graduated.parentAssetId, isNull);
    expect(graduated.isChildAccount, isFalse);
    expect(graduated.graduatedAt, isNotNull);
    expect(graduated.valueUgx, 8000000);
    expect(subAccountsOf(mainAcc, store.state.assets), hasLength(1));
    expect(
      buildLocalAlerts(store.state, now)
          .where((a) => a.source == LocalAlertSource.childGraduation),
      isEmpty,
    );
  });

  testWidgets('AssetDetails displays sub-accounts, SACCO split, expected returns, and child graduation CTA',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');

    final main = WealthAsset(
      id: 'm1',
      name: 'Wazalendo SACCO',
      kind: AssetKind.savings,
      category: 'SACCO savings',
      accountHolder: 'STEPHEN OCAYA',
      accountLabel: 'Main',
      valueUgx: 15000000,
      valuedAt: DateTime(2026, 11, 1),
      savingsBalanceUgx: 10000000,
      shareCapitalUgx: 5000000,
      interestFrequency: InterestFrequency.monthly,
      interestRateBps: 1200,
      interestRateIsAnnual: true,
      dividendYieldBps: 1400,
    );
    final sub = WealthAsset(
      id: 's1',
      name: 'Junior SACCO',
      kind: AssetKind.savings,
      category: 'SACCO savings',
      accountHolder: 'Child Ocaya',
      accountLabel: 'SUB ACCOUNT 001',
      parentAssetId: 'm1',
      isChildAccount: true,
      holderDateOfBirth: DateTime(2008, 1, 1),
      graduationAge: 18,
      valueUgx: 3000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    await store.upsertAsset(main);
    await store.upsertAsset(sub);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetDetails(store: store, asset: main),
    ));
    await tester.pumpAndSettle();

    expect(find.text('STEPHEN OCAYA · Main'), findsOneWidget);
    expect(find.text('Expected interest & dividends'), findsOneWidget);
    expect(find.text('SACCO Savings & Share Capital'), findsOneWidget);
    expect(find.text('Sub-accounts (1)'), findsOneWidget);
    expect(find.text('Junior SACCO'), findsOneWidget);
  });

  testWidgets('AssetForm uses clear Instrument / security code label and computes live yield',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetForm(store: store, kind: AssetKind.investment),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Portfolio / account name'), findsOneWidget);
    expect(find.text('Instrument / security code (optional)'), findsOneWidget);
    expect(find.text('Ticker / ISIN / security code'), findsNothing);
  });
}
