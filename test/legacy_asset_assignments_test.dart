import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/report_generator.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/form_options.dart';
import 'package:lonyogang_heritage/presentation/legacy_screens.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'AssetAssignment & BeneficiaryRecord round-trip JSON, enforce 100% per-asset cap, and export in Legacy Continuity Packet CSV',
      () async {
    expect(kLegacyTermsCatalog.length, greaterThanOrEqualTo(20));
    expect(
      kLegacyTermsCatalog.map((t) => t.title),
      containsAll([
        'No Sale / Non-Alienation',
        'No Mortgage / No Collateral Pledge',
        'No Litigation / Mediation First',
        'Creditor & Debt Shield (Spendthrift)',
        'No-Contest Clause (No Legal Challenge)',
        'Income / Yield Only (Preserve Principal)',
      ]),
    );

    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');

    final land = WealthAsset(
      id: 'prop-land-1',
      name: 'Kyadondo Family Estate Land',
      kind: AssetKind.property,
      category: 'Land',
      titleNumber: 'KYA-BLK-244-P18',
      valueUgx: 250000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    final sacco = WealthAsset(
      id: 'sacco-1',
      name: 'Wazalendo SACCO Main',
      kind: AssetKind.savings,
      category: 'SACCO savings',
      accountNumber: 'WAZ-2026-01',
      valueUgx: 19473534,
      valuedAt: DateTime(2026, 11, 1),
    );
    await store.upsertAsset(land);
    await store.upsertAsset(sacco);

    final spouse = BeneficiaryRecord(
      id: 'ben-spouse',
      name: 'Grace Ocaya',
      relationship: 'Spouse',
      intendedShareBps: 5000,
      legacyTerms: const ['No Litigation / Mediation First'],
      assetAssignments: [
        AssetAssignment(
          assetId: land.id,
          shareBps: 6000, // 60%
          termsAndConditions: const [
            'No Sale / Non-Alienation',
            'No Mortgage / No Collateral Pledge',
          ],
          customTerms: 'Maintain family home intact',
        ),
        AssetAssignment(
          assetId: sacco.id,
          shareBps: 5000, // 50%
          termsAndConditions: const ['Income / Yield Only (Preserve Principal)'],
        ),
      ],
    );
    await store.upsertBeneficiary(spouse);

    final son = BeneficiaryRecord(
      id: 'ben-son',
      name: 'Daniel Ocaya',
      relationship: 'Son',
      intendedShareBps: 5000,
      assetAssignments: [
        AssetAssignment(
          assetId: land.id,
          shareBps: 4000, // 40% -> combined 100%
          releaseAge: 25,
          termsAndConditions: const [
            'No Sale / Non-Alienation',
            'Creditor & Debt Shield (Spendthrift)',
          ],
        ),
      ],
    );
    await store.upsertBeneficiary(son);

    expect(store.assignedBpsForAsset(land.id), 10000);
    expect(store.assignedBpsForAsset(sacco.id), 5000);

    // JSON round-trip preserves all asset assignments & protective terms
    final roundTripped = BeneficiaryRecord.fromJson(spouse.toJson());
    expect(roundTripped.legacyTerms, ['No Litigation / Mediation First']);
    expect(roundTripped.assetAssignments.length, 2);
    expect(roundTripped.assetAssignments.first.shareBps, 6000);
    expect(roundTripped.assetAssignments.first.termsAndConditions,
        contains('No Sale / Non-Alienation'));
    expect(roundTripped.assetAssignments.first.customTerms,
        'Maintain family home intact');

    // Assigning another 10% of the already 100%-allocated land must fail
    await expectLater(
      () => store.upsertBeneficiary(BeneficiaryRecord(
        id: 'ben-extra',
        name: 'Extra Relative',
        relationship: 'Sibling',
        intendedShareBps: 0,
        assetAssignments: [
          AssetAssignment(assetId: land.id, shareBps: 1000),
        ],
      )),
      throwsArgumentError,
    );

    // Legacy Continuity Packet CSV includes asset assignments and protective terms
    final csv = ReportGenerator.buildCsv(
      store.state,
      kind: ReportKind.legacyPacket,
      periodDays: 0,
    );
    expect(csv, contains('Asset Assignments & Protective Terms'));
    expect(csv, contains('Kyadondo Family Estate Land'));
    expect(csv, contains('No Sale / Non-Alienation'));
    expect(csv, contains('Creditor & Debt Shield (Spendthrift)'));
  });

  testWidgets(
      'BeneficiariesScreen & AssetDetails display linked asset assignments and protective terms cleanly',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');

    final unitTrust = WealthAsset(
      id: 'inv-sanlam',
      name: 'Sanlam Umbrella Unit Trust',
      kind: AssetKind.investment,
      category: 'Unit trust',
      institution: 'Sanlam Investments',
      accountNumber: 'SAN-9012',
      valueUgx: 50000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    await store.upsertAsset(unitTrust);
    await store.upsertBeneficiary(BeneficiaryRecord(
      id: 'ben-1',
      name: 'Sarah Ocaya',
      relationship: 'Daughter',
      intendedShareBps: 5000,
      assetAssignments: [
        AssetAssignment(
          assetId: unitTrust.id,
          shareBps: 5000,
          releaseAge: 21,
          termsAndConditions: const [
            'No Sale / Non-Alienation',
            'Education & Healthcare Priority',
          ],
        ),
      ],
    ));

    // 1. BeneficiariesScreen displays asset coverage & assignment register
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: BeneficiariesScreen(store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('1/1 assets assigned'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Portfolio asset assignments (1)'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Portfolio asset assignments (1)'), findsOneWidget);
    expect(find.textContaining('No Sale / Non-Alienation'), findsOneWidget);

    // 2. AssetDetails displays Legacy & beneficiary assignments section
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetDetails(store: store, asset: unitTrust),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Legacy & beneficiary assignments'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Legacy & beneficiary assignments'), findsOneWidget);
    expect(find.text('Sarah Ocaya (Daughter)'), findsOneWidget);
    expect(find.text('No Sale / Non-Alienation'), findsOneWidget);
    expect(find.text('Education & Healthcare Priority'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
