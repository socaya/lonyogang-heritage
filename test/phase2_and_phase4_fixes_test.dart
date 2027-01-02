import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/crypto.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/remote_sync.dart';
import 'package:lonyogang_heritage/data/report_generator.dart';
import 'package:lonyogang_heritage/data/resource_hydrator.dart';
import 'package:lonyogang_heritage/data/sync_outbox.dart';
import 'package:lonyogang_heritage/data/sync_reducer.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('SyncReducer replaces 100% beneficiaries atomically when reallocating 60/40 to 40/60',
      () async {
    final store = PortfolioStore();
    await store.load();
    await store.setOwner('Owner');
    await store.enablePassphrase('passphrase-of-length-12');
    await store.upsertBeneficiary(const BeneficiaryRecord(
      id: 'b1',
      name: 'Spouse',
      relationship: 'Spouse',
      intendedShareBps: 6000,
    ));
    await store.upsertBeneficiary(const BeneficiaryRecord(
      id: 'b2',
      name: 'Child',
      relationship: 'Child',
      intendedShareBps: 4000,
    ));

    final contentKey = await SyncOutbox.deriveContentKey(store.vault.activeKey!);
    final updated = [
      const BeneficiaryRecord(
        id: 'b1',
        name: 'Spouse',
        relationship: 'Spouse',
        intendedShareBps: 4000,
      ),
      const BeneficiaryRecord(
        id: 'b2',
        name: 'Child',
        relationship: 'Child',
        intendedShareBps: 6000,
      ),
    ];
    final cipher = await VaultCrypto.encryptBytes(
      utf8.encode(
          jsonEncode({'beneficiaries': updated.map((b) => b.toJson()).toList()})),
      contentKey,
    );

    final reducer = SyncReducer(store);
    final applied = await reducer.apply(RemoteSyncEventRecord(
      id: 'srv-ben-1',
      deviceId: 'ffffffff-ffff-ffff-ffff-ffffffffffff',
      payloadType: 'beneficiary_batch',
      payload: cipher,
      prevHash: null,
      hash: Uint8List(0),
      integrity: const {'combined_bps': 10000},
      receivedAt: DateTime.now(),
      createdAt: DateTime.now(),
    ));

    expect(applied, isTrue);
    expect(
      store.state.beneficiaries.firstWhere((b) => b.id == 'b1').intendedShareBps,
      4000,
    );
    expect(
      store.state.beneficiaries.firstWhere((b) => b.id == 'b2').intendedShareBps,
      6000,
    );
  });

  test('SyncReducer ignores device echo during incremental pull but applies it when ignoreDeviceEcho is true',
      () async {
    final store = PortfolioStore();
    await store.load();
    await store.setOwner('Owner');
    await store.enablePassphrase('passphrase-of-length-12');
    final contentKey = await SyncOutbox.deriveContentKey(store.vault.activeKey!);

    final asset = WealthAsset(
      id: 'same-device-asset',
      name: 'Rehydrated Plot',
      kind: AssetKind.property,
      valueUgx: 50000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    final cipher = await VaultCrypto.encryptBytes(
      utf8.encode(jsonEncode(asset.toJson())),
      contentKey,
    );

    final sameDeviceEvent = RemoteSyncEventRecord(
      id: 'self-asset-1',
      deviceId: store.deviceId,
      payloadType: 'asset',
      payload: cipher,
      prevHash: null,
      hash: Uint8List(0),
      integrity: null,
      receivedAt: DateTime.now(),
      createdAt: DateTime.now(),
    );

    final reducer = SyncReducer(store);
    // Incremental pull suppresses own-device echo.
    expect(await reducer.apply(sameDeviceEvent), isTrue);
    expect(store.state.assets.any((a) => a.id == 'same-device-asset'), isFalse);

    // Hydration passes ignoreDeviceEcho: true so same-device backups restore.
    expect(
      await reducer.apply(sameDeviceEvent, ignoreDeviceEcho: true),
      isTrue,
    );
    expect(store.state.assets.any((a) => a.id == 'same-device-asset'), isTrue);
  });

  test('ResourceHydrator handles same-device records, deferred ledger reversals, and alert_dismissal tombstones',
      () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = _PassthroughHttpOverrides();
    HttpServer? server;
    try {
      final store = PortfolioStore();
      await store.load();
      await store.setOwner('Owner');
      await store.enablePassphrase('passphrase-of-length-12');
      await store.dismissAlert('alert-to-undismiss');
      expect(store.state.dismissedAlertKeys, contains('alert-to-undismiss'));

      final contentKey =
          await SyncOutbox.deriveContentKey(store.vault.activeKey!);

      final asset = WealthAsset(
        id: 'hyd-asset-1',
        name: 'Kampala Land',
        kind: AssetKind.property,
        valueUgx: 80000000,
        valuedAt: DateTime(2026, 11, 1),
      );
      final assetCipher = await VaultCrypto.encryptBytes(
        utf8.encode(jsonEncode(asset.toJson())),
        contentKey,
      );

      final originalEvent = LedgerEvent(
        id: 'ev-orig',
        description: 'Rent received',
        kind: EventKind.rent,
        amountUgx: 2000000,
        occurredAt: DateTime(2026, 11, 2),
      );
      final reversalEvent = LedgerEvent(
        id: 'ev-rev',
        description: 'Reversal of rent',
        kind: EventKind.reversal,
        amountUgx: 2000000,
        reversalOf: 'ev-orig',
        occurredAt: DateTime(2026, 11, 3),
      );
      final origCipher = await VaultCrypto.encryptBytes(
        utf8.encode(jsonEncode(originalEvent.toJson())),
        contentKey,
      );
      final revCipher = await VaultCrypto.encryptBytes(
        utf8.encode(jsonEncode(reversalEvent.toJson())),
        contentKey,
      );

      final nowIso = DateTime.now().toUtc().toIso8601String();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final match = RegExp(r'^/resources/([^/]+)$').firstMatch(req.uri.path);
        final kind = match?.group(1);
        List<Map<String, dynamic>> items = const [];
        if (kind == 'asset') {
          items = [
            {
              'kind': 'asset',
              'id': 'hyd-asset-1',
              'ciphertext': base64Encode(assetCipher),
              'deviceId': store.deviceId,
              'version': 1,
              'createdAt': nowIso,
              'updatedAt': nowIso,
              'deletedAt': null,
            }
          ];
        } else if (kind == 'ledger_event') {
          // Deliberately put the reversal BEFORE the target event to test 2-pass hydration.
          items = [
            {
              'kind': 'ledger_event',
              'id': 'ev-rev',
              'ciphertext': base64Encode(revCipher),
              'deviceId': store.deviceId,
              'version': 1,
              'createdAt': nowIso,
              'updatedAt': nowIso,
              'deletedAt': null,
            },
            {
              'kind': 'ledger_event',
              'id': 'ev-orig',
              'ciphertext': base64Encode(origCipher),
              'deviceId': store.deviceId,
              'version': 1,
              'createdAt': nowIso,
              'updatedAt': nowIso,
              'deletedAt': null,
            },
          ];
        } else if (kind == 'alert_dismissal') {
          items = [
            {
              'kind': 'alert_dismissal',
              'id': 'alert-to-undismiss',
              'ciphertext': '',
              'deviceId': store.deviceId,
              'version': 2,
              'createdAt': nowIso,
              'updatedAt': nowIso,
              'deletedAt': nowIso,
            }
          ];
        }
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'resources': items,
          'hasMore': false,
          'nextSince': null,
          'nextSinceId': null,
        }));
        await req.response.close();
      });

      final remote = RemoteSyncService(
        baseUri: Uri.parse('http://${server.address.host}:${server.port}'),
        credentialsLoader: () async => const RemoteSyncCredentials(
          accessToken: 'tok',
          refreshToken: 'ref',
          deviceId: 'dev-1',
        ),
        credentialsSaver: (_) async {},
        outboxLoader: () async => const [],
        pullHandler: (_) async => true,
      );

      final hydrator =
          ResourceHydrator(remote: remote, reducer: SyncReducer(store));
      final progress = await hydrator.hydrate();
      expect(progress.applied, greaterThanOrEqualTo(4));
      expect(store.state.assets.any((a) => a.id == 'hyd-asset-1'), isTrue);
      expect(store.state.events.any((e) => e.id == 'ev-orig'), isTrue);
      expect(store.state.events.any((e) => e.id == 'ev-rev'), isTrue);
      expect(store.state.dismissedAlertKeys,
          isNot(contains('alert-to-undismiss')));
    } finally {
      await server?.close(force: true);
      HttpOverrides.global = prevOverrides;
    }
  });

  test('RemoteSyncService does not advance pull cursor when pullHandler returns false',
      () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = _PassthroughHttpOverrides();
    HttpServer? server;
    try {
      final seenSinceIds = <String?>[];
      final nowIso = DateTime.now().toUtc().toIso8601String();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/sync/events' && req.method == 'GET') {
          seenSinceIds.add(req.uri.queryParameters['sinceId']);
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'events': [
              {
                'id': 'ev-1',
                'deviceId': 'ffffffff-ffff-ffff-ffff-ffffffffffff',
                'payloadType': 'asset',
                'payload': base64Encode([1, 2, 3]),
                'prevHash': null,
                'hash': base64Encode(List<int>.filled(32, 0)),
                'receivedAt': nowIso,
                'createdAt': nowIso,
              }
            ],
          }));
          await req.response.close();
          return;
        }
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'accepted': []}));
        await req.response.close();
      });

      var allowApply = false;
      RemoteSyncCredentials storedCreds = const RemoteSyncCredentials(
        accessToken: 'tok',
        refreshToken: 'ref',
        deviceId: 'dev-1',
      );
      final remote = RemoteSyncService(
        baseUri: Uri.parse('http://${server.address.host}:${server.port}'),
        credentialsLoader: () async => storedCreds,
        credentialsSaver: (next) async => storedCreds = next,
        outboxLoader: () async => const [],
        pullHandler: (_) async => allowApply,
      );

      // First sync while locked (pullHandler returns false) must NOT save cursor.
      await remote.sync();
      expect(seenSinceIds, [null]);
      expect(storedCreds.cursorEventId, isNull);

      // Second sync while unlocked must re-fetch from null cursor (not skipped!).
      allowApply = true;
      await remote.sync();
      expect(seenSinceIds, [null, null]);
      expect(storedCreds.cursorEventId, 'ev-1');

      // Third sync should now pass sinceId = 'ev-1'.
      await remote.sync();
      expect(seenSinceIds.last, 'ev-1');
    } finally {
      await server?.close(force: true);
      HttpOverrides.global = prevOverrides;
    }
  });

  test('ReportGenerator.buildCsv neutralizes spreadsheet formula injection', () {
    final state = PortfolioState(
      ownerName: '=HYPERLINK("http://evil","Click")',
      assets: [
        WealthAsset(
          id: 'a1',
          name: '=CMD|calc!A0',
          kind: AssetKind.investment,
          valueUgx: 1000000,
          valuedAt: DateTime(2026, 11, 1),
          institution: '+EVIL()',
        ),
      ],
    );
    final csv = ReportGenerator.buildCsv(
      state,
      kind: ReportKind.financialPosition,
      generatedAt: DateTime(2026, 11, 10),
    );
    expect(csv, contains("'=CMD|calc!A0"));
    expect(csv, contains("'+EVIL()"));
  });
}

class _PassthroughHttpOverrides extends HttpOverrides {}
