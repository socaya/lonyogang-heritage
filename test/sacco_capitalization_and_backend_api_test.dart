import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/backend_config.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/main.dart';
import 'package:lonyogang_heritage/presentation/account_screens.dart';
import 'package:lonyogang_heritage/presentation/components.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:lonyogang_heritage/presentation/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'SACCO worth sums Savings + Share Capital + unwithdrawn Interests (19,473,534) and handles withdrawals & reversals',
      () async {
    final store = PortfolioStore();
    await store.load();

    // Initial SACCO with Savings (16,082,687) + Share Capital (1,600,000) = 17,682,687
    final sacco = WealthAsset(
      id: 'sacco-2025',
      name: 'Staff SACCO',
      kind: AssetKind.savings,
      category: 'SACCO savings',
      institution: 'Wazalendo SACCO',
      accountNumber: 'SAC-2025-01',
      valueUgx: 17682687,
      savingsBalanceUgx: 16082687,
      shareCapitalUgx: 1600000,
      valuedAt: DateTime(2025, 12, 31),
      interestFrequency: InterestFrequency.annual,
      interestRateBps: 1100,
      interestRateIsAnnual: true,
      dividendYieldBps: 1400,
      rateDeclaredByBoard: true,
      rateDeclarationYear: 2025,
    );
    await store.upsertAsset(sacco);

    // Post 2025 Interest (1,790,847) — not withdrawn (adjustAssetBalance: true)
    final interestEvent = LedgerEvent(
      id: 'evt-int-2025',
      description: '2025 SACCO Interest Credited',
      kind: EventKind.interest,
      amountUgx: 1790847,
      occurredAt: DateTime(2026, 1, 15),
      assetId: sacco.id,
      adjustAssetBalance: true,
    );
    await store.postEvent(interestEvent);

    final afterInterest =
        store.state.assets.firstWhere((a) => a.id == sacco.id);
    expect(afterInterest.savingsBalanceUgx, 16082687);
    expect(afterInterest.shareCapitalUgx, 1600000);
    expect(afterInterest.retainedInterestUgx, 1790847);
    expect(afterInterest.saccoTotalWorthUgx, 19473534);
    expect(afterInterest.valueUgx, 19473534);
    expect(afterInterest.rateDeclaredByBoard, isTrue);
    expect(afterInterest.rateDeclarationYear, 2025);

    // JSON round-trip preserves retainedInterestUgx & board-declared rate metadata
    final roundTripped = WealthAsset.fromJson(afterInterest.toJson());
    expect(roundTripped.retainedInterestUgx, 1790847);
    expect(roundTripped.rateDeclaredByBoard, isTrue);
    expect(roundTripped.rateDeclarationYear, 2025);
    expect(roundTripped.saccoTotalWorthUgx, 19473534);

    // Withdraw 500,000 -> draws from retainedInterestUgx first
    await store.postEvent(LedgerEvent(
      id: 'evt-wd-1',
      description: 'Partial interest withdrawal',
      kind: EventKind.withdrawal,
      amountUgx: 500000,
      occurredAt: DateTime(2026, 2, 1),
      assetId: sacco.id,
      adjustAssetBalance: true,
    ));
    final afterWithdrawal =
        store.state.assets.firstWhere((a) => a.id == sacco.id);
    expect(afterWithdrawal.retainedInterestUgx, 1290847);
    expect(afterWithdrawal.valueUgx, 18973534);

    // Reversing the original interest event restores the delta cleanly
    await store.reverseEvent(interestEvent);
    final afterReversal =
        store.state.assets.firstWhere((a) => a.id == sacco.id);
    expect(afterReversal.valueUgx, 18973534 - 1790847);
  });

  test('BackendConfigStore validates URLs, persists runtime config, and probes /healthz',
      () async {
    expect(
      BackendConfigStore.normalizeAndValidate('https://api.lonyogang.com/')
          .toString(),
      'https://api.lonyogang.com',
    );
    expect(
      BackendConfigStore.normalizeAndValidate('api.lonyogang.com').toString(),
      'https://api.lonyogang.com',
    );
    expect(
      BackendConfigStore.normalizeAndValidate('http://insecure.example.com'),
      isNull,
    );
    expect(
      BackendConfigStore.normalizeAndValidate('http://10.0.2.2:8080')
          .toString(),
      'http://10.0.2.2:8080',
    );

    final cfg = BackendConfigStore();
    await cfg.save(Uri.parse('https://api.lonyogang.com'));
    expect((await cfg.load()).toString(), 'https://api.lonyogang.com');
    await cfg.save(null);
    expect(await cfg.load(), isNull);

    // Live /healthz probe against a local mock server
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      if (req.uri.path == '/healthz') {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'status': 'ok',
          'version': '0.5.6',
          'checks': {'database': {'status': 'ok', 'latencyMs': 2}},
        }));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    late final BackendHealthResult health;
    try {
      health = await BackendConfigStore.probeHealth(
        Uri.parse('http://127.0.0.1:${server.port}'),
      );
    } finally {
      HttpOverrides.global = prevOverrides;
    }
    expect(health.healthy, isTrue);
    expect(health.version, '0.5.6');
    expect(health.statusCode, 200);
  });

  testWidgets(
      'Pill & StatusChip use clean crisp white brand surfaces without pastel AI backgrounds',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: const Scaffold(
        body: Row(children: [
          Pill('Savings + Shares'),
          StatusChip(label: 'Verified', tone: StatusTone.positive),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    final containers = tester.widgetList<Container>(find.byType(Container));
    for (final c in containers) {
      final dec = c.decoration;
      if (dec is BoxDecoration) {
        expect(dec.color, LG.white);
      }
    }
  });

  testWidgets(
      'AssetDetails displays Board-declared rate & Total SACCO worth; DataSyncStatusScreen exposes Cloud API server setup',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    await store.setOwner('STEPHEN OCAYA');
    final sacco = WealthAsset(
      id: 'sacco-ui',
      name: 'Wazalendo SACCO Main',
      kind: AssetKind.savings,
      category: 'SACCO savings',
      institution: 'Wazalendo SACCO',
      accountNumber: 'WAZ-001',
      valueUgx: 19473534,
      savingsBalanceUgx: 16082687,
      shareCapitalUgx: 1600000,
      retainedInterestUgx: 1790847,
      valuedAt: DateTime(2026, 1, 15),
      interestFrequency: InterestFrequency.annual,
      interestRateBps: 1100,
      interestRateIsAnnual: true,
      dividendYieldBps: 1400,
      rateDeclaredByBoard: true,
      rateDeclarationYear: 2025,
    );
    await store.upsertAsset(sacco);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetDetails(store: store, asset: sacco),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Board-declared interest & dividends (2025)'),
        findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Total SACCO worth'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Total SACCO worth'), findsOneWidget);
    expect(find.text('Retained interest / dividends (not withdrawn)'),
        findsOneWidget);

    // DataSyncStatusScreen inside LonyoGangApp exposes Cloud API server card
    await tester.pumpWidget(LonyoGangApp(
      store: store,
      splashDuration: Duration.zero,
    ));
    await tester.pumpAndSettle();
    final navCtx = tester.element(find.byType(Scaffold).first);
    Navigator.of(navCtx).push(
      MaterialPageRoute<void>(
        builder: (_) => DataSyncStatusScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Cloud API server'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cloud API server'), findsOneWidget);
    expect(find.text('Test connection'), findsOneWidget);
    expect(find.text('Connect server'), findsOneWidget);
  });
}
