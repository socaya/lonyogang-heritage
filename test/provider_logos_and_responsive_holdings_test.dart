import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/attachment_store.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/forms.dart';
import 'package:lonyogang_heritage/presentation/provider_logos.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:lonyogang_heritage/presentation/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ProviderBrandCatalog resolves national banks, unit trusts, insurance, mobile money & SACCOs',
      () {
    final expectedMatches = <String, String>{
      'Stanbic Bank Uganda': 'stanbic',
      'Centenary Bank': 'centenary',
      'dfcu Bank': 'dfcu',
      'Absa Bank Uganda': 'absa',
      'Standard Chartered Uganda': 'stanchart',
      'Equity Bank Uganda': 'equity',
      'KCB Bank Uganda': 'kcb',
      'Bank of Africa Uganda': 'boa',
      'Housing Finance Bank': 'hfb',
      'PostBank Uganda': 'postbank',
      'NCBA Bank Uganda': 'ncba',
      'Diamond Trust Bank (DTB)': 'dtb',
      'I&M Bank Uganda': 'imbank',
      'Bank of Baroda Uganda': 'baroda',
      'Sanlam Investments East Africa': 'sanlam',
      'Old Mutual Investment Group (UAP)': 'oldmutual',
      'ICEA Lion Asset Management': 'icealion',
      'Britam Asset Managers': 'britam',
      'Xeno Investment Management': 'xeno',
      'SBG Securities Uganda': 'sbg',
      'Crested Capital': 'crested',
      'NSSF Uganda': 'nssf',
      'Mazima Retirement Plan': 'mazima',
      'Jubilee Insurance Uganda': 'jubilee',
      'Prudential Assurance Uganda': 'prudential',
      'Liberty Life Assurance Uganda': 'liberty',
      'APA Insurance Uganda': 'apa',
      'CIC Insurance Uganda': 'cic',
      'NIC General Insurance': 'nic',
      'AAR Health Services': 'aar',
      'GA Insurance Uganda': 'ga',
      'SWICO (Statewide Insurance)': 'swico',
      'MUA Insurance Uganda': 'mua',
      'MTN MoMo': 'mtn',
      'Airtel Money': 'airtel',
      'Bank of Uganda (Treasuries)': 'bou',
      'Uganda Securities Exchange (USE)': 'use',
      'Wazalendo SACCO': 'wazalendo',
      'Exodus SACCO': 'exodus',
      'Kigezi Farmers SACCO': 'sacco_generic',
    };

    for (final entry in expectedMatches.entries) {
      final matched = ProviderBrandCatalog.match(entry.key);
      expect(matched, isNotNull, reason: 'Expected match for ${entry.key}');
      expect(matched!.id, entry.value, reason: 'Wrong id for ${entry.key}');
    }

    // Unrecognized custom provider returns null so fallback or custom upload is used.
    expect(ProviderBrandCatalog.match('Private Family Holding Co'), isNull);
    expect(ProviderBrandCatalog.institutionNames.length, greaterThanOrEqualTo(40));
  });

  test('WealthAsset.providerLogo round-trips JSON and encrypts custom logos via PortfolioStore',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('lg_logo_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final store = PortfolioStore(
      attachments: AttachmentStore(resolveDirectory: () async => tempDir),
    );
    await store.load();

    // Minimal valid 1x1 transparent PNG bytes.
    const pngBytes = <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
      0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];

    final logoRef = await store.writeAssetProviderLogo(
      assetId: 'custom-asset-1',
      bytes: pngBytes,
      filename: 'my_sacco_icon.png',
      mimeType: 'image/png',
    );

    final asset = WealthAsset(
      id: 'custom-asset-1',
      name: 'Buganda Cooperative Savings & Shares',
      kind: AssetKind.savings,
      institution: 'Buganda Cooperative',
      accountNumber: 'BCS-2026-0091',
      valueUgx: 8500000,
      valuedAt: DateTime(2026, 11, 15),
      providerLogo: logoRef,
    );

    final jsonRoundTrip = WealthAsset.fromJson(asset.toJson());
    expect(jsonRoundTrip.providerLogo, isNotNull);
    expect(jsonRoundTrip.providerLogo!.sha256Hex, logoRef.sha256Hex);
    expect(jsonRoundTrip.providerLogo!.originalFilename, 'my_sacco_icon.png');

    final cleared = jsonRoundTrip.copyWith(clearProviderLogo: true);
    expect(cleared.providerLogo, isNull);

    await store.upsertAsset(asset);
    final readBack = await store.attachments.read(logoRef);
    expect(readBack, pngBytes);
  });

  testWidgets(
      'AssetTile shows Portfolio Number instead of valuation date, renders full unwrapped holding name, and displays provider icon logo',
      (tester) async {
    const longName =
        'Sanlam Umbrella Unit Trust Long-Term Education & Retirement Growth Fund';
    final valuedAt = DateTime(2026, 10, 14);
    final asset = WealthAsset(
      id: 'inv-sanlam-1',
      name: longName,
      kind: AssetKind.investment,
      category: 'Unit trust',
      institution: 'Sanlam Investments East Africa',
      accountNumber: 'SAN-UT-004821',
      accountHolder: 'STEPHEN OCAYA',
      accountLabel: 'Main',
      valueUgx: 42500000,
      valuedAt: valuedAt,
      interestFrequency: InterestFrequency.monthly,
      interestRateBps: 1150,
      interestRateIsAnnual: true,
    );

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: AssetTile(asset: asset, onTap: () {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Portfolio Number is displayed; valuation date is NOT displayed.
    expect(find.text('Portfolio # SAN-UT-004821'), findsOneWidget);
    expect(find.textContaining(LG.date(valuedAt)), findsNothing);

    // Full holding name is rendered without single-line ellipsis truncation.
    final titleFinder = find.text(longName);
    expect(titleFinder, findsOneWidget);
    final titleWidget = tester.widget<Text>(titleFinder);
    expect(titleWidget.maxLines, isNull);
    expect(titleWidget.overflow, isNot(TextOverflow.ellipsis));

    // National provider icon-only mark is rendered (Sanlam).
    expect(find.byType(ProviderLogoAvatar), findsOneWidget);
    expect(find.byType(ProviderBrandIcon), findsOneWidget);
    final iconWidget =
        tester.widget<ProviderBrandIcon>(find.byType(ProviderBrandIcon));
    expect(iconWidget.spec.id, 'sanlam');
  });

  testWidgets(
      'PortfolioScreen & HomeScreen adapt cleanly across compact phone (340px) and tablet (900px) widths without overflow',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');
    await store.upsertAsset(WealthAsset(
      id: 'a1',
      name: 'Stanbic Bank Fixed Deposit Premium Account',
      kind: AssetKind.savings,
      category: 'Fixed deposit',
      institution: 'Stanbic Bank Uganda',
      accountNumber: 'SBU-FD-77120',
      valueUgx: 25000000,
      valuedAt: DateTime.now(),
    ));
    await store.upsertAsset(WealthAsset(
      id: 'a2',
      name: 'Jubilee Endowment & Education Protection Policy',
      kind: AssetKind.investment,
      category: 'Unit trust',
      institution: 'Jubilee Insurance Uganda',
      accountNumber: 'JUB-POL-99210',
      valueUgx: 18000000,
      valuedAt: DateTime.now(),
    ));

    // 1. Compact phone viewport (340x740)
    tester.view.physicalSize = const Size(340, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: Scaffold(body: PortfolioScreen(store: store)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Portfolio # SBU-FD-77120'), findsOneWidget);
    expect(find.text('Portfolio # JUB-POL-99210'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Tablet / landscape viewport (900x1200) — renders 2-column ResponsiveGrid
    tester.view.physicalSize = const Size(900, 1200);
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: Scaffold(
        body: HomeScreen(store: store, onNavigate: (_) {}, onAdd: () {}),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(ResponsiveGrid), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 3. AssetForm exposes provider icon logo preview and upload button
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetForm(store: store, kind: AssetKind.investment),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Provider icon logo'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Provider icon logo'), findsOneWidget);
    expect(find.text('Upload icon logo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
