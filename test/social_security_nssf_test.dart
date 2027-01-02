import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/report_generator.dart';
import 'package:lonyogang_heritage/domain/finance.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/domain/social_security.dart';
import 'package:lonyogang_heritage/presentation/forms.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:lonyogang_heritage/presentation/widgets.dart';

void main() {
  final asOf = DateTime(2027, 1, 2);

  WealthAsset nssfAsset({
    int valueUgx = 100000000,
    String scheme = 'nssf_mandatory',
    DateTime? dob,
    DateTime? contributionStartDate,
    int? contributionMonths,
    int? voluntaryBalanceUgx,
    int? smartlifeFixedBalanceUgx,
    DateTime? voluntaryLockInStartDate,
    DateTime? maturityDate,
    String? parentAssetId,
    int? midtermWithdrawnUgx,
    bool hasCertifiedDisability = false,
    DateTime? outOfEmploymentSince,
    bool isPermanentlyEmigrating = false,
    bool isExemptedEmployment = false,
    bool isInvalidityCertified = false,
    bool isSurvivorsClaimActive = false,
  }) =>
      WealthAsset(
        id: 'nssf-1',
        name: 'NSSF Uganda Mandatory Savings',
        kind: AssetKind.socialSecurity,
        category: scheme == 'nssf_smartlife'
            ? 'NSSF Smartlife Flexi (Voluntary)'
            : (scheme == 'nssf_smartlife_fixed'
                ? 'NSSF Smartlife Fixed (Fixed Term)'
                : 'NSSF Uganda (Mandatory 15%)'),
        institution: 'NSSF Uganda',
        accountNumber: 'NSSF-884210',
        valueUgx: valueUgx,
        valuedAt: asOf,
        parentAssetId: parentAssetId,
        socialSecurityScheme: scheme,
        holderDateOfBirth: dob,
        contributionStartDate: contributionStartDate,
        contributionMonths: contributionMonths,
        voluntaryBalanceUgx: voluntaryBalanceUgx,
        smartlifeFixedBalanceUgx: smartlifeFixedBalanceUgx,
        voluntaryLockInStartDate: voluntaryLockInStartDate,
        maturityDate: maturityDate,
        midtermWithdrawnUgx: midtermWithdrawnUgx,
        hasCertifiedDisability: hasCertifiedDisability,
        outOfEmploymentSince: outOfEmploymentSince,
        isPermanentlyEmigrating: isPermanentlyEmigrating,
        isExemptedEmployment: isExemptedEmployment,
        isInvalidityCertified: isInvalidityCertified,
        isSurvivorsClaimActive: isSurvivorsClaimActive,
        interestFrequency: InterestFrequency.annual,
        interestRateBps: 1150,
        interestRateIsAnnual: true,
        rateDeclaredByBoard: true,
        rateDeclarationYear: 2026,
      );

  group('NSSF Uganda statutory withdrawal rules (nssfug.org)', () {
    test('under age 45 with <10 yrs contributions is 100% restricted', () {
      final a = nssfAsset(
        valueUgx: 85000000,
        dob: DateTime(1990, 5, 10), // Age 36
        contributionMonths: 96, // 8 years
      );
      final s = evaluateSocialSecurityAccess(a, asOf: asOf);
      expect(s.availableUgx, 0);
      expect(s.restrictedUgx, 85000000);
      expect(s.isFullyRestricted, isTrue);
      expect(s.terms.length, 8);
    });

    test('Midterm Access Standard: Age 45+ AND >=10 yrs (120 mos) unlocks 20%',
        () {
      // Age 45 with only 119 months -> still 0% available
      final notYet = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1981, 6, 1), // Age 45
        contributionMonths: 119,
      );
      expect(evaluateSocialSecurityAccess(notYet, asOf: asOf).availableUgx, 0);

      // Age 45 with 120 months -> 20% available, 80% restricted
      final eligible = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1981, 6, 1), // Age 45
        contributionMonths: 120,
      );
      final s = evaluateSocialSecurityAccess(eligible, asOf: asOf);
      expect(s.availableUgx, 20000000);
      expect(s.restrictedUgx, 80000000);
      expect(s.isPartiallyAccessible, isTrue);

      // Once UGX 20M is withdrawn under Midterm Access, remaining UGX 80M is 100% restricted
      final afterMidterm = nssfAsset(
        valueUgx: 80000000,
        dob: DateTime(1981, 6, 1),
        contributionMonths: 120,
        midtermWithdrawnUgx: 20000000,
      );
      final sAfter = evaluateSocialSecurityAccess(afterMidterm, asOf: asOf);
      expect(sAfter.availableUgx, 0);
      expect(sAfter.restrictedUgx, 80000000);
    });

    test(
        'Midterm Access Disability (NCPD Uganda): Age 40+ AND >=10 yrs unlocks 50%',
        () {
      // Age 39 -> still restricted
      final tooYoung = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1987, 3, 1), // Age 39
        contributionMonths: 120,
        hasCertifiedDisability: true,
      );
      expect(evaluateSocialSecurityAccess(tooYoung, asOf: asOf).availableUgx, 0);

      // Age 40 -> 50% available, 50% restricted
      final eligible = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1986, 6, 1), // Age 40
        contributionMonths: 120,
        hasCertifiedDisability: true,
      );
      final s = evaluateSocialSecurityAccess(eligible, asOf: asOf);
      expect(s.availableUgx, 50000000);
      expect(s.restrictedUgx, 50000000);
    });

    test('Withdrawal Benefit: Age 50+ AND >=12 months out of regular employment unlocks 100%',
        () {
      // Age 50 but only 11 months out of employment -> not eligible for Withdrawal Benefit
      final elevenMos = nssfAsset(
        valueUgx: 90000000,
        dob: DateTime(1976, 6, 1), // Age 50
        contributionMonths: 100, // < 120 so no midterm either
        outOfEmploymentSince: DateTime(2026, 2, 1), // 11 months
      );
      expect(evaluateSocialSecurityAccess(elevenMos, asOf: asOf).availableUgx, 0);

      // Age 50 and 12 months out of employment -> 100% available
      final twelveMos = nssfAsset(
        valueUgx: 90000000,
        dob: DateTime(1976, 6, 1), // Age 50
        contributionMonths: 100,
        outOfEmploymentSince: DateTime(2026, 1, 1), // 12 months
      );
      final s = evaluateSocialSecurityAccess(twelveMos, asOf: asOf);
      expect(s.availableUgx, 90000000);
      expect(s.restrictedUgx, 0);
      expect(s.isFullyAccessible, isTrue);
    });

    test('Age Benefit: Age 55+ unlocks 100% regardless of employment status',
        () {
      final a = nssfAsset(
        valueUgx: 120000000,
        dob: DateTime(1971, 8, 1), // Age 55
        contributionMonths: 60,
      );
      final s = evaluateSocialSecurityAccess(a, asOf: asOf);
      expect(s.availableUgx, 120000000);
      expect(s.restrictedUgx, 0);
      expect(s.isFullyAccessible, isTrue);
    });

    test('Emigration Grant requires permanent exit AND >=3 months out of work',
        () {
      final twoMos = nssfAsset(
        valueUgx: 60000000,
        dob: DateTime(1992, 1, 1),
        isPermanentlyEmigrating: true,
        outOfEmploymentSince: DateTime(2026, 11, 1), // 2 months
      );
      expect(evaluateSocialSecurityAccess(twoMos, asOf: asOf).availableUgx, 0);

      final threeMos = nssfAsset(
        valueUgx: 60000000,
        dob: DateTime(1992, 1, 1),
        isPermanentlyEmigrating: true,
        outOfEmploymentSince: DateTime(2026, 10, 1), // 3 months
      );
      expect(evaluateSocialSecurityAccess(threeMos, asOf: asOf).availableUgx,
          60000000);
    });

    test('Invalidity, Exempted Employment, and Survivors Benefits unlock 100%',
        () {
      expect(
        evaluateSocialSecurityAccess(
          nssfAsset(valueUgx: 50000000, isInvalidityCertified: true),
          asOf: asOf,
        ).availableUgx,
        50000000,
      );
      expect(
        evaluateSocialSecurityAccess(
          nssfAsset(valueUgx: 50000000, isExemptedEmployment: true),
          asOf: asOf,
        ).availableUgx,
        50000000,
      );
      expect(
        evaluateSocialSecurityAccess(
          nssfAsset(valueUgx: 50000000, isSurvivorsClaimActive: true),
          asOf: asOf,
        ).availableUgx,
        50000000,
      );
    });

    test(
        'NSSF Smartlife Flexi & Smartlife Fixed act like Unit Trusts and are withdrawable',
        () {
      // Smartlife Flexi before 12 months: withdrawable (early exit net of cost)
      final flexiEarly = nssfAsset(
        valueUgx: 15000000,
        scheme: 'nssf_smartlife',
        voluntaryLockInStartDate: DateTime(2026, 6, 1), // 7 months
      );
      final sFlexiEarly = evaluateSocialSecurityAccess(flexiEarly, asOf: asOf);
      expect(sFlexiEarly.availableUgx, 15000000);
      expect(sFlexiEarly.restrictedUgx, 0);
      expect(sFlexiEarly.isFullyAccessible, isTrue);
      expect(sFlexiEarly.terms.single.statusNote, contains('early exit'));

      // Smartlife Flexi after 12 months: withdrawable penalty-free
      final flexiPenaltyFree = nssfAsset(
        valueUgx: 15000000,
        scheme: 'nssf_smartlife',
        voluntaryLockInStartDate: DateTime(2026, 1, 1), // 12 months
      );
      final sFlexiFree =
          evaluateSocialSecurityAccess(flexiPenaltyFree, asOf: asOf);
      expect(sFlexiFree.availableUgx, 15000000);
      expect(sFlexiFree.restrictedUgx, 0);
      expect(sFlexiFree.terms.single.statusNote, contains('no exit penalty'));

      // Smartlife Fixed before maturity: withdrawable with early liquidation note
      final fixedEarly = nssfAsset(
        valueUgx: 20000000,
        scheme: 'nssf_smartlife_fixed',
        maturityDate: DateTime(2027, 6, 1),
      );
      final sFixedEarly = evaluateSocialSecurityAccess(fixedEarly, asOf: asOf);
      expect(sFixedEarly.availableUgx, 20000000);
      expect(sFixedEarly.restrictedUgx, 0);
      expect(sFixedEarly.smartlifeFixedBalanceUgx, 20000000);
      expect(sFixedEarly.terms.single.statusNote, contains('early liquidation'));

      // Smartlife Fixed at/after maturity: withdrawable penalty-free
      final fixedMatured = nssfAsset(
        valueUgx: 20000000,
        scheme: 'nssf_smartlife_fixed',
        maturityDate: DateTime(2026, 12, 1),
      );
      final sFixedMatured =
          evaluateSocialSecurityAccess(fixedMatured, asOf: asOf);
      expect(sFixedMatured.availableUgx, 20000000);
      expect(sFixedMatured.restrictedUgx, 0);
      expect(sFixedMatured.terms.single.statusNote, contains('no exit penalty'));
    });

    test(
        'Main NSSF with inline Smartlife Flexi + Fixed keeps Mandatory restricted and Smartlife withdrawable',
        () {
      final combined = nssfAsset(
        valueUgx: 100000000, // 70M mandatory + 15M Flexi + 15M Fixed
        dob: DateTime(1990, 1, 1), // Age 37 -> mandatory locked
        contributionMonths: 96,
        voluntaryBalanceUgx: 15000000,
        smartlifeFixedBalanceUgx: 15000000,
        voluntaryLockInStartDate: DateTime(2026, 6, 1),
        maturityDate: DateTime(2027, 6, 1),
      );
      final s = evaluateSocialSecurityAccess(combined, asOf: asOf);
      expect(s.mandatoryBalanceUgx, 70000000);
      expect(s.smartlifeFlexiBalanceUgx, 15000000);
      expect(s.smartlifeFixedBalanceUgx, 15000000);
      expect(s.availableUgx, 30000000);
      expect(s.restrictedUgx, 70000000);
    });

    test('UI geometry tokens enforce zero border-radius across all objects',
        () {
      expect(LG.r, 0.0);
      expect(LG.rHero, 0.0);
      expect(LG.rControl, 0.0);
      expect(LG.rTag, 0.0);
      expect(LG.heroDecoration.borderRadius, BorderRadius.zero);
    });

    test('computeTotals keeps restricted NSSF separate from available assets',
        () {
      final savings = WealthAsset(
        id: 'sav-1',
        name: 'Stanbic Savings',
        kind: AssetKind.savings,
        valueUgx: 25000000,
        valuedAt: asOf,
      );
      final nssf = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1981, 6, 1), // Age 45 -> 20M available, 80M restricted
        contributionMonths: 132,
      );
      final totals = computeTotals([savings, nssf], const [], asOf: asOf);
      expect(totals.savings, 25000000);
      expect(totals.socialSecurity, 100000000);
      expect(totals.grossAssets, 125000000);
      expect(totals.restrictedAssets, 80000000);
      expect(totals.availableAssets, 45000000); // 25M savings + 20M midterm
      expect(totals.netWorth, 125000000);
      expect(totals.accessibleNetWorth, 45000000);
    });

    test('WealthAsset JSON round-trip preserves all social security attributes',
        () {
      final original = nssfAsset(
        valueUgx: 110000000,
        dob: DateTime(1980, 4, 15),
        contributionStartDate: DateTime(2014, 1, 1),
        contributionMonths: 140,
        voluntaryBalanceUgx: 10000000,
        voluntaryLockInStartDate: DateTime(2025, 2, 1),
        midtermWithdrawnUgx: 5000000,
        hasCertifiedDisability: true,
        outOfEmploymentSince: DateTime(2026, 5, 1),
        isPermanentlyEmigrating: false,
        isExemptedEmployment: false,
      );
      final decoded = WealthAsset.fromJson(original.toJson());
      expect(decoded.kind, AssetKind.socialSecurity);
      expect(decoded.socialSecurityScheme, 'nssf_mandatory');
      expect(decoded.contributionMonths, 140);
      expect(decoded.voluntaryBalanceUgx, 10000000);
      expect(decoded.midtermWithdrawnUgx, 5000000);
      expect(decoded.hasCertifiedDisability, isTrue);
      expect(decoded.holderDateOfBirth, DateTime(1980, 4, 15));
      expect(decoded.outOfEmploymentSince, DateTime(2026, 5, 1));
    });

    test('Financial Position CSV exports Available vs Restricted social security',
        () {
      final state = PortfolioState(
        ownerName: 'Stephen Ocaya',
        assets: [
          nssfAsset(
            valueUgx: 100000000,
            dob: DateTime(1981, 6, 1),
            contributionMonths: 132,
          ),
        ],
      );
      final csv = ReportGenerator.buildCsv(
        state,
        kind: ReportKind.financialPosition,
        generatedAt: asOf,
      );
      expect(csv, contains('Social Security & Pensions,100000000'));
      expect(csv, contains('Available / Accessible Assets,20000000'));
      expect(csv, contains('Restricted Social Security / Pension Funds,80000000'));
    });
  });

  group('Social Security UI & NSSF Tracker widgets', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('AssetTile clearly separates Available vs Restricted for NSSF',
        (tester) async {
      final store = PortfolioStore();
      await store.load();
      await store.setOwner('Stephen Ocaya');
      final a = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1990, 1, 1),
        contributionMonths: 84,
      );
      await store.upsertAsset(a);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AssetTile(asset: a, store: store, onTap: () {}),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('NSSF Uganda Mandatory Savings'), findsOneWidget);
      expect(find.text('NSSF # NSSF-884210'), findsOneWidget);
      expect(find.text('Restricted access'), findsOneWidget);
      expect(find.textContaining('Available'), findsOneWidget);
      expect(find.textContaining('Restricted'), findsWidgets);
    });

    testWidgets('AssetDetails displays NSSF Uganda withdrawal terms matrix',
        (tester) async {
      final store = PortfolioStore();
      await store.load();
      await store.setOwner('Stephen Ocaya');
      final a = nssfAsset(
        valueUgx: 100000000,
        dob: DateTime(1981, 6, 1),
        contributionMonths: 132,
      );
      await store.upsertAsset(a);

      await tester.pumpWidget(MaterialApp(
        home: AssetDetails(store: store, asset: a),
      ));
      await tester.pumpAndSettle();

      expect(find.text('NSSF # NSSF-884210'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('NSSF Uganda withdrawal terms'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('NSSF access & restriction status'), findsOneWidget);
      expect(find.text('AVAILABLE NOW'), findsOneWidget);
      expect(find.text('RESTRICTED ACCESS'), findsOneWidget);
      expect(find.text('Age Benefit (Retirement)'), findsOneWidget);
      expect(find.text('Midterm Access (20% — Age 45+)'), findsNWidgets(2));
    });

    testWidgets('AssetForm(kind: AssetKind.socialSecurity) renders NSSF defaults',
        (tester) async {
      final store = PortfolioStore();
      await store.load();
      await store.setOwner('Stephen Ocaya');

      await tester.pumpWidget(MaterialApp(
        home: AssetForm(store: store, kind: AssetKind.socialSecurity),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Add social security'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Social security & withdrawal terms'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Social security & withdrawal terms'), findsOneWidget);
      expect(find.text('NSSF Uganda — Mandatory (15%)'), findsOneWidget);
    });
  });
}
