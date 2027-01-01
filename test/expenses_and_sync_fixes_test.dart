import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/secure_storage.dart';
import 'package:lonyogang_heritage/data/credentials_store.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/remote_sync.dart';
import 'package:lonyogang_heritage/data/sync_outbox.dart';
import 'package:lonyogang_heritage/data/sync_reducer.dart';
import 'package:lonyogang_heritage/data/vault.dart';
import 'package:lonyogang_heritage/domain/finance.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/account_screens.dart';
import 'package:lonyogang_heritage/presentation/forms.dart';
import 'package:lonyogang_heritage/presentation/online_scope.dart';
import 'package:lonyogang_heritage/presentation/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PassthroughHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    HttpOverrides.global = _PassthroughHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    OsSecureKvStore.clearFallbackMemory();
  });

  test('Expenses reconcile linked asset on create/edit/delete and never double-deduct on remote replay',
      () async {
    final store = PortfolioStore(vault: Vault(secureStorage: InMemorySecureKvStore()));
    await store.load();
    await store.upsertAsset(WealthAsset(
      id: 'cash-1',
      name: 'Wallet',
      kind: AssetKind.savings,
      valueUgx: 1000000,
      valuedAt: DateTime(2026, 11, 1),
    ));

    // Create draws down by 200k → 800k.
    await store.upsertExpense(ExpenseRecord(
      id: 'exp-1',
      description: 'Groceries',
      category: 'Food & groceries',
      amountUgx: 200000,
      occurredAt: DateTime(2026, 11, 2),
      assetId: 'cash-1',
    ));
    expect(store.state.assets.single.valueUgx, 800000);

    // Edit to 250k reconciles delta (-50k) → 750k.
    await store.upsertExpense(ExpenseRecord(
      id: 'exp-1',
      description: 'Groceries',
      category: 'Food & groceries',
      amountUgx: 250000,
      occurredAt: DateTime(2026, 11, 2),
      assetId: 'cash-1',
    ));
    expect(store.state.assets.single.valueUgx, 750000);

    // Remote replay of a new expense via applyingRemote must NOT deduct again.
    await store.applyingRemote(() => store.upsertExpense(ExpenseRecord(
          id: 'exp-remote',
          description: 'Remote lunch',
          category: 'Food & groceries',
          amountUgx: 50000,
          occurredAt: DateTime(2026, 11, 3),
          assetId: 'cash-1',
        )));
    expect(store.state.assets.single.valueUgx, 750000);

    // Local delete restores 250k → 1,000,000.
    await store.removeExpense('exp-1');
    expect(store.state.assets.single.valueUgx, 1000000);
  });

  test('wealthHistory includes same-day non-midnight valuations', () {
    final asset = WealthAsset(
      id: 'a1',
      name: 'Fund',
      kind: AssetKind.investment,
      valueUgx: 15000000,
      valuedAt: DateTime(2026, 11, 10, 14, 30),
    );
    final vals = [
      ValuationRecord(
        id: 'v1',
        assetId: 'a1',
        fullValueUgx: 10000000,
        asOf: DateTime(2026, 10, 1, 9, 15),
        source: 'stmt',
      ),
      ValuationRecord(
        id: 'v2',
        assetId: 'a1',
        fullValueUgx: 15000000,
        asOf: DateTime(2026, 11, 10, 14, 30),
        source: 'stmt',
      ),
    ];
    final snaps = wealthHistory([asset], const [], vals);
    expect(snaps, hasLength(2));
    expect(snaps[0].grossAssetsUgx, 10000000);
    expect(snaps[1].grossAssetsUgx, 15000000);
  });

  test('TWR guards sub-30-day spans, XIRR converges on losses, and schedules advance calendar months',
      () {
    final shortTwr = timeWeightedReturn([
      ValuedCashflow(at: DateTime(2026, 11, 1), valueUgx: 100000),
      ValuedCashflow(at: DateTime(2026, 11, 2), valueUgx: 101000),
    ]);
    expect(shortTwr, isNotNull);
    expect(shortTwr!, closeTo(0.01, 1e-6));

    final lossIrr = xirr([
      XirrCashflow(DateTime(2025, 1, 1), -100000),
      XirrCashflow(DateTime(2026, 1, 1), 60000),
    ]);
    expect(lossIrr, isNotNull);
    expect(lossIrr!, closeTo(-0.40, 1e-2));

    final jan31 = ScheduledContribution(
      id: 's1',
      name: 'Monthly',
      amountUgx: 100000,
      frequency: ContributionFrequency.monthly,
      nextFire: DateTime(2026, 1, 31),
    );
    final feb = jan31.advance(firedAt: DateTime(2026, 1, 31));
    expect(feb.nextFire, DateTime(2026, 2, 28));
  });

  test('Liability partial ownershipBps scales computeTotals and propertyEquity', () {
    final prop = WealthAsset(
      id: 'p1',
      name: 'Joint House',
      kind: AssetKind.property,
      valueUgx: 200000000,
      ownershipBps: 5000,
      valuedAt: DateTime(2026, 11, 1),
    );
    final loan = Liability(
      id: 'l1',
      name: 'Joint Mortgage',
      outstandingUgx: 80000000,
      ownershipBps: 5000,
      propertyId: 'p1',
      asOf: DateTime(2026, 11, 1),
    );
    final totals = computeTotals([prop], [loan]);
    expect(totals.property, 100000000);
    expect(totals.liabilities, 40000000);
    expect(totals.netWorth, 60000000);
    expect(propertyEquity(prop, [loan]), 60000000);
  });

  test('RemoteSyncService drains SyncOutbox via outboxAck and keeps continuous prevHash',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var postedCount = 0;
    unawaited(server.forEach((req) async {
      if (req.method == 'POST' && req.uri.path == '/sync/events') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        postedCount += (body['events'] as List).length;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'inserted': (body['events'] as List).length}));
        await req.response.close();
        return;
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'events': const <dynamic>[]}));
      await req.response.close();
    }));

    try {
      final credsStore = CredentialsStore(secureStorage: InMemorySecureKvStore());
      final devId = await credsStore.getOrCreateDeviceId();
      await credsStore.save(RemoteSyncCredentials(
        accessToken: 'tok',
        refreshToken: 'ref',
        deviceId: devId,
      ));
      final outbox = SyncOutbox();
      final vault = Vault(secureStorage: InMemorySecureKvStore());
      await vault.enablePassphrase('sync-pass-123', currentCleartext: '{}');

      await outbox.record(
        payloadType: 'goal',
        payload: {'id': 'g1'},
        integrity: null,
        vaultKey: vault.activeKey!,
        contentKey: vault.contentKey,
        deviceId: devId,
      );
      expect(outbox.length, 1);

      final sync = RemoteSyncService(
        baseUri: Uri.parse('http://${server.address.host}:${server.port}'),
        credentialsLoader: credsStore.load,
        credentialsSaver: credsStore.save,
        outboxLoader: outbox.snapshot,
        outboxAck: outbox.markAccepted,
        pullHandler: (_) async {},
      );
      await sync.sync(force: true);
      expect(postedCount, 1);
      expect(outbox.length, 0);

      // Next event after draining must still carry a non-null prevHash!
      await outbox.record(
        payloadType: 'goal',
        payload: {'id': 'g2'},
        integrity: null,
        vaultKey: vault.activeKey!,
        contentKey: vault.contentKey,
        deviceId: devId,
      );
      final snap = await outbox.snapshot();
      expect(snap.single.prevHash, isNotNull);
      sync.close();
    } finally {
      await server.close(force: true);
    }
  });

  test('ResourceHydrator hydrates historical valuations without throwing and suppresses tombstone echo',
      () async {
    final vault = Vault(secureStorage: InMemorySecureKvStore());
    await vault.enablePassphrase('hydrate-pass', currentCleartext: '{}');
    final outbox = SyncOutbox();
    final store = PortfolioStore(vault: vault, outbox: outbox);
    await store.load();
    await store.upsertGoal(const WealthGoal(id: 'g-del', name: 'Old', targetUgx: 1000));
    await outbox.clear();

    // Seed asset with newer valuedAt, then replay an older historical valuation via reducer.
    final reducer = SyncReducer(store);
    final peerDevice = '11111111-1111-4111-8111-111111111111';
    final asset = WealthAsset(
      id: 'a-hist',
      name: 'Land',
      kind: AssetKind.property,
      valueUgx: 250000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    await store.applyingRemote(() => store.upsertAsset(asset));
    final olderVal = ValuationRecord(
      id: 'val-old',
      assetId: 'a-hist',
      fullValueUgx: 200000000,
      asOf: DateTime(2025, 1, 1),
      source: 'appraisal',
    );
    final cipher = await SyncOutbox.deriveContentKey(vault.activeKey!);
    // Encrypt using vault.contentKey (same key reducer reads).
    final box = await _encryptJson(olderVal.toJson(), vault.contentKey ?? cipher);
    final applied = await reducer.apply(RemoteSyncEventRecord(
      id: 'ev-old-val',
      deviceId: peerDevice,
      payloadType: 'valuation',
      payload: box,
      prevHash: null,
      hash: box,
      integrity: null,
      receivedAt: DateTime.now().toUtc(),
      createdAt: DateTime.now().toUtc(),
    ));
    expect(applied, isTrue);
    expect(store.state.valuations.any((v) => v.id == 'val-old'), isTrue);
    // Current asset value must NOT regress to the older historical valuation.
    expect(store.state.assets.single.valueUgx, 250000000);
    expect(outbox.length, 0);
  });

  testWidgets('AssetForm preserves attachments on edit and DataSyncStatusScreen reads OnlineScope',
      (tester) async {
    final store = PortfolioStore(vault: Vault(secureStorage: InMemorySecureKvStore()));
    await store.load();
    final ref = AttachmentRef(
      originalFilename: 'deed.pdf',
      mimeType: 'application/pdf',
      relativePath: 'asset-a1-1.bin',
      sizeBytes: 12,
      sha256Hex: '00' * 32,
      addedAt: DateTime(2026, 11, 1),
    );
    final existing = WealthAsset(
      id: 'a1',
      name: 'Plot 12',
      kind: AssetKind.property,
      valueUgx: 100000000,
      valuedAt: DateTime(2026, 11, 1),
      attachments: [ref],
    );
    await store.upsertAsset(existing);

    await tester.pumpWidget(MaterialApp(
      home: AssetForm(store: store, kind: AssetKind.property, existing: existing),
    ));
    final saveBtn = find.text('Save asset');
    await tester.scrollUntilVisible(
      saveBtn,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(store.state.assets.single.attachments, hasLength(1));

    // DataSyncStatusScreen falls back to OnlineScope.sync when sync param is omitted.
    final creds = CredentialsStore(secureStorage: InMemorySecureKvStore());
    final remote = RemoteSyncService(
      baseUri: Uri.parse('http://localhost:8080'),
      credentialsLoader: creds.load,
      credentialsSaver: creds.save,
      outboxLoader: () async => const [],
      pullHandler: (_) async {},
    );
    await tester.pumpWidget(OnlineScope(
      sync: remote,
      credentials: creds,
      child: MaterialApp(home: DataSyncStatusScreen(store: store)),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sync cross-device key envelope'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Sync cross-device key envelope'), findsOneWidget);
    remote.close();
  });

  testWidgets('InfoHint keeps descriptions off-screen until tapped', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: PageHeading(
          'Financial position',
          subtitle: 'Detailed institutional note shown only on tap.',
        ),
      ),
    ));
    expect(find.text('Financial position'), findsOneWidget);
    expect(find.text('Detailed institutional note shown only on tap.'), findsNothing);
    await tester.tap(find.byType(InfoHint));
    await tester.pumpAndSettle();
    expect(find.text('Detailed institutional note shown only on tap.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Detailed institutional note shown only on tap.'), findsNothing);
  });
}

Future<Uint8List> _encryptJson(Map<String, dynamic> data, SecretKey key) async {
  final outbox = SyncOutbox();
  await outbox.record(
    payloadType: 'tmp',
    payload: data,
    integrity: null,
    vaultKey: key,
    contentKey: key,
    deviceId: '11111111-1111-4111-8111-111111111111',
  );
  final snap = await outbox.snapshot();
  return snap.single.payload;
}
