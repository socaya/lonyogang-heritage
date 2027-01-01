import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/secure_storage.dart';
import 'package:lonyogang_heritage/data/attachment_store.dart';
import 'package:lonyogang_heritage/data/credentials_store.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/vault.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OsSecureKvStore.clearFallbackMemory();
    tempDir = Directory.systemTemp.createTempSync('lonyogang-att-test-');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('AttachmentStore round-trips hyphenated asset/event/expense IDs without passphrase',
      () async {
    final store = AttachmentStore(resolveDirectory: () async => tempDir);
    for (final docId in [
      'asset-${makeId()}',
      'event-${makeId()}',
      'expense-${makeId()}',
      makeId(),
    ]) {
      final bytes = [1, 2, 3, 4, 5, 6, 7, 8, 9];
      final ref = await store.write(
        documentId: docId,
        bytes: bytes,
        filename: 'receipt.pdf',
        mimeType: 'application/pdf',
        key: null,
      );
      final read = await store.read(ref, key: null);
      expect(read, bytes, reason: 'Failed for $docId');
    }
  });

  test('AttachmentStore.sanitizeFilename blocks path traversal segments', () {
    expect(AttachmentStore.sanitizeFilename('../../etc/passwd'), 'passwd');
    expect(AttachmentStore.sanitizeFilename(r'..\..\secret.pdf'), 'secret.pdf');
    expect(AttachmentStore.sanitizeFilename('..'), 'attachment.bin');
    expect(AttachmentStore.sanitizeFilename('   '), 'attachment.bin');
  });

  test('Enabling, changing, and disabling passphrase re-encrypts ALL attachments',
      () async {
    final att = AttachmentStore(resolveDirectory: () async => tempDir);
    final vault = Vault(secureStorage: InMemorySecureKvStore());
    final store = PortfolioStore(vault: vault, attachments: att);
    await store.load();

    final asset = WealthAsset(
      id: 'a-1',
      name: 'SACCO Savings',
      kind: AssetKind.savings,
      valueUgx: 5000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    await store.upsertAsset(asset);
    final event = LedgerEvent(
      id: 'e-1',
      description: 'Deposit',
      kind: EventKind.contribution,
      amountUgx: 500000,
      occurredAt: DateTime(2026, 11, 1),
      assetId: 'a-1',
    );
    await store.postEvent(event);
    final doc = const DocumentRecord(id: 'd-1', title: 'Title Deed', category: 'Property');
    await store.upsertDocument(doc);

    final docWithFile = await store.attachFile(
      doc,
      [10, 20, 30],
      filename: 'deed.pdf',
      mimeType: 'application/pdf',
    );
    final assetAtt = await store.addAssetAttachment(
      assetId: 'a-1',
      bytes: [40, 50, 60],
      filename: 'stmt.pdf',
      mimeType: 'application/pdf',
    );
    final eventAtt = await store.addEventAttachment(
      eventId: 'e-1',
      bytes: [70, 80, 90],
      filename: 'slip.jpg',
      mimeType: 'image/jpeg',
    );
    final receipt = await store.writeExpenseReceipt(
      expenseId: 'ex-1',
      bytes: [99, 98, 97],
      filename: 'rcpt.jpg',
      mimeType: 'image/jpeg',
    );
    await store.upsertExpense(ExpenseRecord(
      id: 'ex-1',
      description: 'Fuel',
      category: 'Transport',
      amountUgx: 100000,
      occurredAt: DateTime(2026, 11, 2),
      receipt: receipt,
    ));

    // 1. Enable passphrase: all 4 attachments must still decrypt under attachmentKey.
    await store.enablePassphrase('passphrase-one');
    expect(await att.read(docWithFile.attachment!, key: store.attachmentKey), [10, 20, 30]);
    expect(await att.read(assetAtt, key: store.attachmentKey), [40, 50, 60]);
    expect(await att.read(eventAtt, key: store.attachmentKey), [70, 80, 90]);
    expect(await att.read(receipt, key: store.attachmentKey), [99, 98, 97]);

    // 2. Rotate passphrase in place: all 4 attachments must still decrypt.
    await store.changePassphrase(
      currentPassphrase: 'passphrase-one',
      newPassphrase: 'passphrase-two',
    );
    expect(await att.read(docWithFile.attachment!, key: store.attachmentKey), [10, 20, 30]);
    expect(await att.read(assetAtt, key: store.attachmentKey), [40, 50, 60]);
    expect(await att.read(eventAtt, key: store.attachmentKey), [70, 80, 90]);
    expect(await att.read(receipt, key: store.attachmentKey), [99, 98, 97]);

    // 3. Disable passphrase: all 4 attachments must decrypt with null key.
    await store.disablePassphrase();
    expect(await att.read(docWithFile.attachment!, key: null), [10, 20, 30]);
    expect(await att.read(assetAtt, key: null), [40, 50, 60]);
    expect(await att.read(eventAtt, key: null), [70, 80, 90]);
    expect(await att.read(receipt, key: null), [99, 98, 97]);
  });

  test('Vault biometric v2 wrap requires OS keystore secret (not derivable from prefs)',
      () async {
    final secure = InMemorySecureKvStore();
    final vault = Vault(secureStorage: secure);
    await vault.load();
    await vault.enablePassphrase('my-secret-pass', currentCleartext: '{"ok":true}');
    await vault.enableBiometricStash('my-secret-pass');
    expect(vault.metadata.biometricVersion, 2);

    vault.lock();
    expect(vault.isUnlocked, isFalse);

    // Same keystore unlocks cleanly.
    final unlocked = await vault.unlockWithBiometricStash();
    expect(unlocked, '{"ok":true}');

    // A separate Vault instance with an empty keystore (simulating copied SharedPrefs)
    // CANNOT unwrap the biometric stash.
    final attackerVault = Vault(secureStorage: InMemorySecureKvStore());
    await attackerVault.load();
    await expectLater(
      attackerVault.unlockWithBiometricStash(),
      throwsStateError,
    );
  });

  test('PortfolioStore.deviceId and CredentialsStore produce valid 36-char RFC 4122 v4 UUIDs',
      () async {
    final uuidRe = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    final store = PortfolioStore();
    expect(store.deviceId, matches(uuidRe));

    final creds = CredentialsStore(secureStorage: InMemorySecureKvStore());
    final id1 = await creds.getOrCreateDeviceId();
    final id2 = await creds.getOrCreateDeviceId();
    expect(id1, matches(uuidRe));
    expect(id2, id1);
  });

  test('Vault cross-device envelope export/import lets two different salts share one content key',
      () async {
    final vaultA = Vault(secureStorage: InMemorySecureKvStore());
    await vaultA.enablePassphrase('shared-pass-123', currentCleartext: '{}');
    final wrapped = await vaultA.exportSyncEnvelope('shared-pass-123');

    final vaultB = Vault(secureStorage: InMemorySecureKvStore());
    await vaultB.enablePassphrase('shared-pass-123', currentCleartext: '{}');
    expect(vaultA.metadata.salt, isNot(equals(vaultB.metadata.salt)));

    await vaultB.importSyncEnvelope(wrapped, 'shared-pass-123');
    final keyA = await vaultA.contentKey!.extractBytes();
    final keyB = await vaultB.contentKey!.extractBytes();
    expect(keyB, equals(keyA));
  });
}
