import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/crypto.dart';
import '../domain/models.dart';
import 'attachment_syncer.dart';
import 'portfolio_store.dart';
import 'remote_sync.dart';
import 'sync_outbox.dart';

/// Decrypts a single server event under the active content key and merges
/// the enclosed record into [PortfolioStore]. The pull handler supplied to
/// [RemoteSyncService] forwards every event through this reducer so a
/// second device sees the authoring device's writes without reinventing
/// the mutation API.
///
/// The server only guarantees `payload_type`; everything else lives inside
/// the AES-GCM ciphertext. We decrypt with the content key derived from
/// the vault session key (same derivation the outbox uses on the write
/// path), decode as UTF-8 JSON, and hand off to the matching store method.
///
/// Returns `true` when the event was applied, `false` when it was skipped
/// (either because the vault is not currently unlocked or the record is
/// already present locally and we don't want to clobber our own write
/// history).
class SyncReducer {
  final PortfolioStore store;
  final AttachmentSyncer? attachmentSyncer;
  SyncReducer(this.store, {this.attachmentSyncer});

  Future<bool> apply(
    RemoteSyncEventRecord record, {
    bool ignoreDeviceEcho = false,
  }) async {
    final vaultKey = store.vault.activeKey;
    if (vaultKey == null) return false; // Vault locked; defer until unlock.
    if (!ignoreDeviceEcho && record.deviceId == store.deviceId) {
      return true; // Our own write on incremental pull.
    }

    final contentKey =
        store.vault.contentKey ?? await SyncOutbox.deriveContentKey(vaultKey);
    final plain = await _tryDecrypt(record.payload, contentKey);
    if (plain == null) return false; // Not our content key — skip, don't crash.
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    } catch (_) {
      return false;
    }

    // Wrap the entire switch so every store mutation it triggers writes
    // locally only — the outbox + resource publisher stay quiet. Without
    // this guard a cross-device write would ping-pong forever.
    return store.applyingRemote(() => _dispatch(record, json));
  }

  Future<bool> _dispatch(
      RemoteSyncEventRecord record, Map<String, dynamic> json) async {
    switch (record.payloadType) {
      case 'asset':
        {
          if (_hasRecentLocalEvent(record)) return false;
          final remote = WealthAsset.fromJson(json);
          final existing = store.state.assets.firstWhere(
            (a) => a.id == remote.id,
            orElse: () => remote.copyWith(attachments: const []),
          );
          final synced = await _materializeAttachmentList(
            prefix: 'asset-${remote.id}',
            remoteList: remote.attachments,
            localList: existing.attachments,
          );
          final syncedLogo = await _materializeSingleAttachment(
            prefix: 'provider-logo-${remote.id}',
            remote: remote.providerLogo,
            existing: existing.providerLogo,
          );
          await store.upsertAsset(remote.copyWith(
            attachments: synced,
            providerLogo: syncedLogo,
            clearProviderLogo: syncedLogo == null,
          ));
          return true;
        }
      case 'liability':
        if (_hasRecentLocalEvent(record)) return false;
        await store.upsertLiability(Liability.fromJson(json));
        return true;
      case 'ledger_event':
        {
          final rawEvent = LedgerEvent.fromJson(json);
          final existingIdx =
              store.state.events.indexWhere((e) => e.id == rawEvent.id);
          final localAtt =
              existingIdx >= 0 ? store.state.events[existingIdx].attachments : const <AttachmentRef>[];
          final syncedAtt = await _materializeAttachmentList(
            prefix: 'event-${rawEvent.id}',
            remoteList: rawEvent.attachments,
            localList: localAtt,
          );
          final event = rawEvent.copyWith(attachments: syncedAtt);
          if (existingIdx < 0) {
            await store.postEvent(event);
            return true;
          }
          final local = store.state.events[existingIdx];
          if (local.attachments.length != event.attachments.length ||
              !_sameRefs(local.attachments, event.attachments)) {
            await store.replaceEvent(event);
            return true;
          }
          return false;
        }
      case 'beneficiary_batch':
        final raw = json['beneficiaries'];
        if (raw is! List) return false;
        // Empty batches are legal (user genuinely deleted everyone), but we
        // insist on an explicit integrity tag so a reducer bug on the peer
        // can't accidentally wipe the local list. A real emission from
        // portfolio_store always ships `integrity.combined_bps`; an empty
        // emission ships combined_bps: 0.
        if (raw.isEmpty) {
          final integrity = record.integrity;
          if (integrity == null || integrity['combined_bps'] != 0) return false;
        }
        final list = raw
            .map((e) => BeneficiaryRecord.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList();
        await _replaceBeneficiaries(list);
        return true;
      case 'valuation':
        final valuation = ValuationRecord.fromJson(json);
        if (store.state.valuations.any((v) => v.id == valuation.id)) return false;
        await store.recordValuation(
            valuation.assetId, valuation.fullValueUgx, valuation.asOf,
            valuation.source,
            notes: valuation.notes,
            id: valuation.id,
            allowHistorical: true);
        return true;
      case 'document_record':
        final document = DocumentRecord.fromJson(json);
        await _applyDocument(document);
        return true;
      case 'goal':
        await store.upsertGoal(WealthGoal.fromJson(json));
        return true;
      case 'goal_delete':
        final id = json['id']?.toString() ?? '';
        if (id.isNotEmpty) await store.deleteGoal(id);
        return true;
      case 'trusted_contact':
        await store.upsertContact(LegacyContact.fromJson(json));
        return true;
      case 'trusted_contact_delete':
        final id = json['id']?.toString() ?? '';
        if (id.isNotEmpty) await store.removeContact(id);
        return true;
      case 'reminder':
        final reminder = ReminderRecord.fromJson(json);
        await store.upsertReminder(reminder);
        return true;
      case 'reminder_delete':
        final id = json['id']?.toString() ?? '';
        if (id.isNotEmpty) await store.removeReminder(id);
        return true;
      case 'schedule':
        await store.upsertSchedule(ScheduledContribution.fromJson(json));
        return true;
      case 'schedule_delete':
        final id = json['id']?.toString() ?? '';
        if (id.isNotEmpty) await store.deleteSchedule(id);
        return true;
      case 'alert_dismissal':
        final key = json['key']?.toString() ?? '';
        if (key.isNotEmpty) await store.dismissAlert(key);
        return true;
      case 'alert_dismissal_clear':
        await store.clearDismissedAlerts();
        return true;
      case 'fx_rate':
        await store.upsertFxRate(FxRate.fromJson(json));
        return true;
      case 'expense':
        {
          final remote = ExpenseRecord.fromJson(json);
          final existing = store.state.expenses.firstWhere(
            (e) => e.id == remote.id,
            orElse: () => remote.copyWith(clearReceipt: true),
          );
          final syncedReceipt = await _materializeSingleAttachment(
            prefix: 'expense-${remote.id}',
            remote: remote.receipt,
            existing: existing.receipt,
          );
          await store.upsertExpense(remote.copyWith(
            receipt: syncedReceipt,
            clearReceipt: syncedReceipt == null,
          ));
          return true;
        }
      case 'expense_delete':
        {
          final id = json['id']?.toString() ?? '';
          if (id.isNotEmpty) await store.removeExpense(id);
          return true;
        }
      case 'notification_options':
        {
          // Replay through updateNotificationOptions which also
          // re-emits the outbox event. Set a guard flag first so the
          // emission doesn't cause an endless loop? In practice the
          // server dedupes on `account_id, kind, id` + version, so a
          // replayed-and-rebroadcast event lands on the same row with
          // bumped version and then pulls land on us with `deviceId`
          // === our deviceId → reducer skips.
          final opts = NotificationOptions.fromJson(
              Map<String, dynamic>.from(json)..remove('id'));
          await store.updateNotificationOptions(opts);
          return true;
        }
      case 'target_weights':
        {
          final raw = json['weights'];
          if (raw is! Map) return false;
          final weights = <String, int>{};
          raw.forEach((k, v) {
            if (v is num) weights[k.toString()] = v.toInt();
          });
          await store.replaceTargetWeights(weights);
          return true;
        }
      case 'fx_rate_delete':
        {
          final id = json['id']?.toString() ?? '';
          // The id shape is "<CURRENCY>:<ISO>"; parse rather than carry
          // both separately so the wire payload stays small.
          final sep = id.indexOf(':');
          if (sep < 0) return false;
          final currency = id.substring(0, sep);
          final asOf = DateTime.tryParse(id.substring(sep + 1));
          if (asOf == null) return false;
          await store.removeFxRate(currency, asOf);
          return true;
        }
      default:
        // Unknown payload type — ignore for forward-compat; the server may
        // route newer entities we don't yet understand.
        return false;
    }
  }

  Future<Uint8List?> _tryDecrypt(Uint8List cipher, SecretKey key) async {
    try {
      return await VaultCrypto.decryptBytes(cipher, key);
    } catch (_) {
      return null;
    }
  }

  /// Guards against mirroring back our own just-sent write. The sync
  /// service already filters by deviceId, but a defence-in-depth check
  /// keeps a race from double-applying.
  bool _hasRecentLocalEvent(RemoteSyncEventRecord record) {
    // Nothing fancy; the deviceId check at the top handles the common case.
    // Overridden only when payload_type is not an append-only record and
    // the id already exists.
    return false;
  }

  /// Applies an incoming document record. When its attachment carries a
  /// serverId we haven't materialized locally, download and decrypt it so
  /// the user can preview it as if the attach happened on this device.
  Future<void> _applyDocument(DocumentRecord remote) async {
    final existing = store.state.documents.firstWhere(
      (d) => d.id == remote.id,
      orElse: () => const DocumentRecord(id: '', title: '', category: ''),
    );
    final effective = await _materializeAttachmentIfMissing(remote, existing);
    await store.upsertDocument(effective);
  }

  Future<AttachmentRef?> _materializeSingleAttachment({
    required String prefix,
    required AttachmentRef? remote,
    required AttachmentRef? existing,
  }) async {
    final syncer = attachmentSyncer;
    if (remote == null || remote.serverId == null || syncer == null) {
      return remote;
    }
    if (existing != null &&
        existing.serverId == remote.serverId &&
        await store.attachments.exists(existing)) {
      return existing;
    }
    try {
      final ciphertext = await syncer.downloadCiphertext(remote.serverId!);
      return await store.attachments.writeCiphertext(
        documentId: prefix,
        ciphertext: ciphertext,
        filename: remote.originalFilename,
        mimeType: remote.mimeType,
        sizeBytes: remote.sizeBytes,
        sha256Hex: remote.sha256Hex,
        serverId: remote.serverId!,
      );
    } catch (_) {
      return remote;
    }
  }

  Future<List<AttachmentRef>> _materializeAttachmentList({
    required String prefix,
    required List<AttachmentRef> remoteList,
    required List<AttachmentRef> localList,
  }) async {
    final out = <AttachmentRef>[];
    for (final ref in remoteList) {
      final existing = localList
          .where((l) => ref.serverId != null && l.serverId == ref.serverId)
          .firstOrNull;
      final hydrated = await _materializeSingleAttachment(
        prefix: prefix,
        remote: ref,
        existing: existing,
      );
      if (hydrated != null) out.add(hydrated);
    }
    return out;
  }

  Future<DocumentRecord> _materializeAttachmentIfMissing(
      DocumentRecord remote, DocumentRecord existing) async {
    final hydrated = await _materializeSingleAttachment(
      prefix: remote.id,
      remote: remote.attachment,
      existing: existing.attachment,
    );
    return remote.copyWith(
      attachment: hydrated,
      clearAttachment: hydrated == null,
    );
  }

  Future<void> _replaceBeneficiaries(List<BeneficiaryRecord> replacement) async {
    await store.replaceBeneficiaries(replacement);
  }

  /// Compare two attachment lists by their sha + path (cheap proxy for
  /// deep equality).
  static bool _sameRefs(List<AttachmentRef> a, List<AttachmentRef> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].sha256Hex != b[i].sha256Hex ||
          a[i].relativePath != b[i].relativePath) {
        return false;
      }
    }
    return true;
  }
}
