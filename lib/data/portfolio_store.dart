import 'dart:async';
import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import '../core/crypto.dart';
import '../domain/models.dart';
import '../domain/finance.dart';
import '../domain/social_security.dart';
import 'vault.dart';
import 'attachment_store.dart';
import 'attachment_syncer.dart';
import 'resource_publisher.dart';
import 'sync_outbox.dart';

/// Local, offline-first repository. In 0.3 this wrote cleartext to
/// SharedPreferences; 0.4 can transparently keep the same payload on disk, or
/// — when a passphrase is set — persist an AES-GCM envelope and mediate all
/// reads and writes through [Vault]. Nothing is pushed to a server.
class PortfolioStore extends ChangeNotifier {
  PortfolioStore({
    Vault? vault,
    AttachmentStore? attachments,
    this.outbox,
    this.attachmentSyncer,
    this.resourcePublisher,
    String? deviceId,
  })  : vault = vault ?? Vault(),
        attachments = attachments ?? AttachmentStore(),
        deviceId = deviceId ?? _newDeviceId() {
    this.vault.addListener(notifyListeners);
  }

  final Vault vault;
  final AttachmentStore attachments;
  final SyncOutbox? outbox;
  AttachmentSyncer? attachmentSyncer;
  /// Optional publisher that mirrors every outbox write to the server's
  /// REST resource layer. When null (no online scope wired, or the user
  /// has not signed in yet), every mutation still goes to the outbox and
  /// the next /sync/events push will carry it across.
  ResourcePublisher? resourcePublisher;
  final String deviceId;

  /// Re-wires online services at runtime when the user connects or disconnects
  /// a deployed backend API server from Data & Sync settings.
  void configureOnlineServices({
    AttachmentSyncer? attachmentSyncer,
    ResourcePublisher? resourcePublisher,
  }) {
    this.attachmentSyncer?.close();
    this.attachmentSyncer = attachmentSyncer;
    this.resourcePublisher = resourcePublisher;
    notifyListeners();
  }

  /// When true, _recordOutbox is a no-op. Set by the SyncReducer while
  /// replaying a pulled record so the store doesn't re-emit the same
  /// mutation back to the server — which would otherwise ping-pong
  /// between every pair of devices forever.
  bool _suppressOutbox = false;

  /// Hook for the reducer. Wraps the block in a flag so every write it
  /// performs stays local (no outbox, no REST publish).
  Future<T> applyingRemote<T>(Future<T> Function() block) async {
    final previous = _suppressOutbox;
    _suppressOutbox = true;
    try {
      return await block();
    } finally {
      _suppressOutbox = previous;
    }
  }

  static String _newDeviceId() => VaultCrypto.newUuidV4();

  Future<void> _recordOutbox({
    required String payloadType,
    required Map<String, dynamic> payload,
    Map<String, dynamic>? integrity,
  }) async {
    // Reducer-triggered mutations must not re-emit, or the server would
    // ping-pong the same event between every pair of devices. The flag
    // is scoped via applyingRemote() below.
    if (_suppressOutbox) return;
    final box = outbox;
    final key = vault.activeKey;
    if (box == null || key == null) return;
    try {
      await box.record(
        payloadType: payloadType,
        payload: payload,
        integrity: integrity,
        vaultKey: key,
        contentKey: vault.contentKey,
        deviceId: deviceId,
      );
    } catch (_) {
      // Record-on-mutation failures do not break the local write; the next
      // sync run will retry when the vault is available.
    }
    final publisher = resourcePublisher;
    if (publisher != null) {
      unawaited(publisher.publish(
        kind: payloadType,
        payload: payload,
        integrity: integrity,
        vaultKey: key,
        contentKey: vault.contentKey,
        deviceId: deviceId,
      ));
    }
  }

  PortfolioState _state = const PortfolioState();
  PortfolioState get state => _state;
  WealthTotals get totals => computeTotals(
        _state.assets,
        _state.liabilities,
        fxRates: _state.fxRates,
      );
  String? loadError;
  bool isDemo = false;
  bool get isDemoMode =>
      isDemo ||
      _state.isDemo ||
      _state.ownerName.trim().toLowerCase() == 'demo portfolio';
  bool _loaded = false;
  bool get isLoaded => _loaded;
  bool get isUnlocked => vault.isUnlocked;
  DateTime? _lastSavedAt;
  DateTime? get lastSavedAt => _lastSavedAt;

  Future<void> load() async {
    await vault.load();
    try {
      final raw = await vault.readPayload();
      if (raw != null) {
        _state = PortfolioState.fromJson(jsonDecode(raw) as Json);
        isDemo = _state.isDemo ||
            _state.ownerName.trim().toLowerCase() == 'demo portfolio';
      }
      loadError = null;
    } on StateError {
      // Vault is locked; wait for an unlock call.
    } catch (e) {
      loadError = 'Saved local data could not be loaded. Nothing was deleted.';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> unlock(String passphrase) async {
    final raw = await vault.unlock(passphrase);
    try {
      _state = PortfolioState.fromJson(jsonDecode(raw) as Json);
      isDemo = _state.isDemo ||
          _state.ownerName.trim().toLowerCase() == 'demo portfolio';
      loadError = null;
    } catch (_) {
      loadError = 'Vault unlocked, but contents could not be parsed.';
    }
    notifyListeners();
  }

  Future<void> unlockWithBiometrics() async {
    final raw = await vault.unlockWithBiometricStash();
    _state = PortfolioState.fromJson(jsonDecode(raw) as Json);
    isDemo = _state.isDemo ||
        _state.ownerName.trim().toLowerCase() == 'demo portfolio';
    notifyListeners();
  }

  Future<void> lockVault() async {
    if (vault.hasPassphrase) {
      vault.lock();
    }
    await AttachmentStore.cleanupTempPreviews();
  }

  /// Collects every on-disk [AttachmentRef] owned by documents, assets,
  /// ledger events, and daily expenses so key rotations and local resets
  /// never miss a file.
  Iterable<AttachmentRef> _allAttachments() sync* {
    for (final doc in _state.documents) {
      if (doc.attachment != null) yield doc.attachment!;
    }
    for (final asset in _state.assets) {
      if (asset.providerLogo != null) yield asset.providerLogo!;
      yield* asset.attachments;
    }
    for (final event in _state.events) {
      yield* event.attachments;
    }
    for (final exp in _state.expenses) {
      if (exp.receipt != null) yield exp.receipt!;
    }
  }

  /// Primary encryption key for attachments: prefers the cross-device sync
  /// content key so synced attachments remain decryptable on every device.
  SecretKey? get attachmentKey => vault.contentKey ?? vault.activeKey;

  Future<void> _reencryptAllAttachments({
    required SecretKey? fromKey,
    SecretKey? fromFallbackKey,
    required SecretKey? toKey,
  }) async {
    for (final ref in _allAttachments()) {
      try {
        await attachments.reencrypt(
          ref,
          fromKey: fromKey,
          fromFallbackKey: fromFallbackKey,
          toKey: toKey,
        );
      } catch (_) {
        // File may not exist locally (e.g. not yet downloaded from peer).
      }
    }
  }

  Future<void> enablePassphrase(String passphrase) async {
    final oldKey = attachmentKey;
    final oldFallback = vault.activeKey;
    final newKey = await vault.enablePassphrase(
      passphrase,
      currentCleartext: _state.encode(),
    );
    await _reencryptAllAttachments(
      fromKey: oldKey,
      fromFallbackKey: oldFallback,
      toKey: vault.contentKey ?? newKey,
    );
  }

  Future<void> changePassphrase({
    required String currentPassphrase,
    required String newPassphrase,
  }) async {
    final oldKey = attachmentKey;
    final oldFallback = vault.activeKey;
    final newKey = await vault.changePassphrase(
      currentPassphrase: currentPassphrase,
      newPassphrase: newPassphrase,
      currentCleartext: _state.encode(),
    );
    await _reencryptAllAttachments(
      fromKey: oldKey,
      fromFallbackKey: oldFallback,
      toKey: vault.contentKey ?? newKey,
    );
  }

  Future<void> disablePassphrase() async {
    final oldKey = attachmentKey;
    final oldFallback = vault.activeKey;
    await _reencryptAllAttachments(
      fromKey: oldKey,
      fromFallbackKey: oldFallback,
      toKey: null,
    );
    await vault.disablePassphrase(currentCleartext: _state.encode());
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      await vault.writePayload(_state.encode());
      _lastSavedAt = DateTime.now();
    } catch (_) {
      loadError = 'The last change may not be saved. Storage is unavailable.';
      notifyListeners();
    }
  }

  /// Destructive: clear every local portfolio record, every attachment
  /// across documents/assets/events/expenses, the sync outbox, temp previews,
  /// and vault configuration on this device.
  Future<void> resetLocal() async {
    for (final ref in _allAttachments()) {
      try {
        await attachments.delete(ref);
      } catch (_) {}
    }
    await AttachmentStore.cleanupTempPreviews();
    await outbox?.clear();
    try {
      await vault.disablePassphrase(currentCleartext: '');
    } on StateError {
      // Vault had no passphrase; nothing to tear down.
    }
    _state = const PortfolioState();
    isDemo = false;
    _lastSavedAt = null;
    await _save();
  }

  /// Leaves demo mode (or resets any prior local records) and initializes a
  /// brand-new empty real portfolio starting at UGX 0 under [ownerName],
  /// optionally enabling AES-GCM 256 vault encryption with [passphrase].
  Future<void> startFreshAccount({
    required String ownerName,
    String? passphrase,
  }) async {
    final trimmed = ownerName.trim();
    if (trimmed.length < 2) {
      throw ArgumentError('Owner name must be at least 2 characters');
    }
    if (!_loaded) await vault.load();
    _loaded = true;
    for (final ref in _allAttachments()) {
      try {
        await attachments.delete(ref);
      } catch (_) {}
    }
    await AttachmentStore.cleanupTempPreviews();
    await outbox?.clear();
    try {
      await vault.disablePassphrase(currentCleartext: '');
    } on StateError {
      // Vault had no passphrase; nothing to tear down.
    }
    isDemo = false;
    _state = PortfolioState(
      ownerName: trimmed,
      onboardingDone: true,
      isDemo: false,
    );
    _lastSavedAt = null;
    await _save();
    if (passphrase != null && passphrase.trim().length >= 10) {
      await enablePassphrase(passphrase.trim());
    }
  }

  Future<void> setOwner(String name) async {
    _state = _replace(ownerName: name.trim(), onboardingDone: true);
    await _save();
  }

  Future<void> upsertAsset(WealthAsset asset) async {
    if (asset.name.trim().isEmpty ||
        asset.valueUgx < 0 ||
        asset.ownershipBps < 0 ||
        asset.ownershipBps > 10000) {
      throw ArgumentError('Invalid asset name, value or ownership share');
    }
    final list = [..._state.assets];
    final i = list.indexWhere((x) => x.id == asset.id);
    if (i < 0) {
      list.add(asset);
    } else {
      list[i] = asset;
    }
    var history = _state.valuations;
    // Skip fabricating a fresh local ValuationRecord while replaying a remote
    // asset event — the authoring device emits its own `valuation` event.
    ValuationRecord? newValuation;
    if (!_suppressOutbox &&
        !asset.archived &&
        (i < 0 ||
            list[i].valueUgx != _state.assets[i].valueUgx ||
            list[i].valuedAt != _state.assets[i].valuedAt)) {
      newValuation = ValuationRecord(
          id: makeId(),
          assetId: asset.id,
          fullValueUgx: asset.valueUgx,
          asOf: asset.valuedAt,
          source: asset.status.name);
      history = [...history, newValuation];
    }
    // Grow the known-institutions set so a subsequent form sees this
    // name as a pickable option.
    Set<String>? nextInstitutions;
    final trimmed = asset.institution.trim();
    if (trimmed.isNotEmpty &&
        !_state.knownInstitutions.contains(trimmed)) {
      nextInstitutions = {..._state.knownInstitutions, trimmed};
    }
    _state = _replace(
        assets: list,
        valuations: history,
        knownInstitutions: nextInstitutions);
    await _save();
    await _recordOutbox(
      payloadType: 'asset',
      payload: asset.toJson(),
      integrity: {'ownership_bps': asset.ownershipBps},
    );
    if (newValuation != null) {
      await _recordOutbox(
        payloadType: 'valuation',
        payload: newValuation.toJson(),
      );
    }
  }

  void _validateAttachment(List<int> bytes, String mimeType) {
    if (bytes.isEmpty) {
      throw ArgumentError('Attachment is empty');
    }
    if (bytes.length > maxAttachmentBytes) {
      throw ArgumentError(
          'Attachment exceeds the ${maxAttachmentBytes ~/ (1024 * 1024)} MB limit');
    }
    final acceptable = allowedMimePrefixes
        .any((prefix) => mimeType == prefix || mimeType.startsWith(prefix));
    if (!acceptable) {
      throw ArgumentError('Attachment type "$mimeType" is not allowed');
    }
  }

  Future<AttachmentRef> _uploadAttachmentBestEffort(AttachmentRef ref) async {
    final syncer = attachmentSyncer;
    if (syncer == null) return ref;
    try {
      final ciphertext = await attachments.readCiphertext(ref);
      final sha = await attachments.ciphertextSha256(ref);
      final serverId = await syncer.uploadCiphertext(
        bytes: ciphertext,
        sha256: sha,
        mimeType: ref.mimeType,
      );
      return ref.withServerId(serverId);
    } catch (_) {
      return ref;
    }
  }

  Future<void> _deleteAttachmentRemoteBestEffort(AttachmentRef ref) async {
    final syncer = attachmentSyncer;
    final serverId = ref.serverId;
    if (syncer != null && serverId != null) {
      try {
        await syncer.deleteRemote(serverId);
      } catch (_) {}
    }
  }

  /// Attaches a file to an asset, enforcing size/MIME limits, encrypting at
  /// rest, and uploading to the remote relay when signed in.
  Future<AttachmentRef> addAssetAttachment({
    required String assetId,
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) async {
    _validateAttachment(bytes, mimeType);
    final asset = _state.assets.firstWhere((a) => a.id == assetId);
    final ref = await attachments.write(
      documentId: 'asset-$assetId',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      key: attachmentKey,
    );
    final effective = await _uploadAttachmentBestEffort(ref);
    await upsertAsset(
        asset.copyWith(attachments: [...asset.attachments, effective]));
    return effective;
  }

  /// Removes one attachment from an asset by index (both locally and remotely).
  Future<void> removeAssetAttachment(String assetId, int index) async {
    final asset = _state.assets.firstWhere((a) => a.id == assetId);
    if (index < 0 || index >= asset.attachments.length) return;
    final ref = asset.attachments[index];
    try {
      await attachments.delete(ref);
    } catch (_) {}
    await _deleteAttachmentRemoteBestEffort(ref);
    final next = [...asset.attachments]..removeAt(index);
    await upsertAsset(asset.copyWith(attachments: next));
  }

  /// Replaces an existing ledger event row with [event] (same id).
  Future<void> replaceEvent(LedgerEvent event) async {
    final idx = _state.events.indexWhere((e) => e.id == event.id);
    if (idx < 0) return;
    final next = [..._state.events];
    next[idx] = event;
    _state = _replace(events: next);
    await _save();
    await _recordOutbox(
      payloadType: 'ledger_event',
      payload: event.toJson(),
      integrity: {'amount_ugx': event.amountUgx},
    );
  }

  Future<AttachmentRef> addEventAttachment({
    required String eventId,
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) async {
    _validateAttachment(bytes, mimeType);
    final idx = _state.events.indexWhere((e) => e.id == eventId);
    if (idx < 0) throw ArgumentError('Event not found');
    final ref = await attachments.write(
      documentId: 'event-$eventId',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      key: attachmentKey,
    );
    final effective = await _uploadAttachmentBestEffort(ref);
    final event = _state.events[idx];
    final next = [..._state.events];
    next[idx] = event.copyWith(attachments: [...event.attachments, effective]);
    _state = _replace(events: next);
    await _save();
    await _recordOutbox(
      payloadType: 'ledger_event',
      payload: next[idx].toJson(),
      integrity: {'amount_ugx': event.amountUgx},
    );
    return effective;
  }

  Future<void> removeEventAttachment(String eventId, int index) async {
    final i = _state.events.indexWhere((e) => e.id == eventId);
    if (i < 0) return;
    final event = _state.events[i];
    if (index < 0 || index >= event.attachments.length) return;
    final ref = event.attachments[index];
    try {
      await attachments.delete(ref);
    } catch (_) {}
    await _deleteAttachmentRemoteBestEffort(ref);
    final nextAtt = [...event.attachments]..removeAt(index);
    final next = [..._state.events];
    next[i] = event.copyWith(attachments: nextAtt);
    _state = _replace(events: next);
    await _save();
    await _recordOutbox(
      payloadType: 'ledger_event',
      payload: next[i].toJson(),
      integrity: {'amount_ugx': event.amountUgx},
    );
  }

  /// Writes, validates, and optionally uploads a receipt file for an expense.
  Future<AttachmentRef> writeExpenseReceipt({
    required String expenseId,
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) async {
    _validateAttachment(bytes, mimeType);
    final ref = await attachments.write(
      documentId: 'expense-$expenseId',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      key: attachmentKey,
    );
    return _uploadAttachmentBestEffort(ref);
  }

  /// Deletes a discarded/removed receipt attachment locally and remotely.
  Future<void> deleteAttachmentRef(AttachmentRef ref) async {
    try {
      await attachments.delete(ref);
    } catch (_) {}
    await _deleteAttachmentRemoteBestEffort(ref);
  }

  /// Encrypts and persists a user-uploaded custom provider brand icon logo for
  /// an asset (before or during AssetForm save).
  Future<AttachmentRef> writeAssetProviderLogo({
    required String assetId,
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) async {
    final ref = await attachments.write(
      documentId: 'provider-logo-$assetId',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      key: attachmentKey,
    );
    return _uploadAttachmentBestEffort(ref);
  }

  Future<void> archiveAsset(WealthAsset asset) async =>
      upsertAsset(asset.copyWith(archived: true));
  Future<void> restoreAsset(WealthAsset asset) async =>
      upsertAsset(asset.copyWith(archived: false));

  /// Promotes a managed child / minor sub-account into its own independent
  /// top-level account while preserving its full valuation & ledger history.
  Future<void> graduateSubAccount(WealthAsset subAccount) async =>
      upsertAsset(subAccount.copyWith(
        clearParentAssetId: true,
        isChildAccount: false,
        graduatedAt: DateTime.now(),
      ));

  Future<void> upsertLiability(Liability liability) async {
    if (liability.name.trim().isEmpty || liability.outstandingUgx < 0) {
      throw ArgumentError('Invalid debt');
    }
    final list = [..._state.liabilities];
    final i = list.indexWhere((x) => x.id == liability.id);
    if (i < 0) {
      list.add(liability);
    } else {
      list[i] = liability;
    }
    Set<String>? nextInstitutions;
    final trimmed = liability.lender.trim();
    if (trimmed.isNotEmpty &&
        !_state.knownInstitutions.contains(trimmed)) {
      nextInstitutions = {..._state.knownInstitutions, trimmed};
    }
    _state = _replace(
        liabilities: list, knownInstitutions: nextInstitutions);
    await _save();
    await _recordOutbox(payloadType: 'liability', payload: liability.toJson());
  }

  Future<void> archiveLiability(Liability debt) async =>
      upsertLiability(debt.copyWith(archived: true));
  Future<void> restoreLiability(Liability debt) async =>
      upsertLiability(debt.copyWith(archived: false));

  Future<void> postEvent(LedgerEvent event) async {
    if (event.amountUgx < 0 || event.description.trim().isEmpty) {
      throw ArgumentError('Invalid transaction');
    }
    if (_state.events.any((x) => x.id == event.id)) return;
    LedgerEvent? reversedTarget;
    if (event.kind == EventKind.reversal) {
      final idx = _state.events.indexWhere(
          (x) => x.id == event.reversalOf && x.kind != EventKind.reversal);
      if (idx < 0 ||
          _state.events.any((x) => x.reversalOf == event.reversalOf)) {
        throw ArgumentError('Invalid or duplicate reversal');
      }
      reversedTarget = _state.events[idx];
    }
    _state = _replace(events: [..._state.events, event]);
    await _save();
    await _recordOutbox(
      payloadType: 'ledger_event',
      payload: event.toJson(),
      integrity: {'amount_ugx': event.amountUgx},
    );

    // Apply balance capitalization / withdrawal delta on the linked asset for
    // local writes (remote replay receives the updated asset directly).
    if (!_suppressOutbox) {
      if (reversedTarget != null && reversedTarget.adjustAssetBalance) {
        await _applyEventBalanceDelta(reversedTarget, reverse: true);
      } else if (event.adjustAssetBalance) {
        await _applyEventBalanceDelta(event, reverse: false);
      }
    }
  }

  /// Capitalizes retained interest / dividends / contributions into a linked
  /// asset's balance (or deducts withdrawals) and updates SACCO buckets
  /// (Savings vs Retained Interest) so total SACCO worth stays exact.
  Future<void> _applyEventBalanceDelta(
    LedgerEvent event, {
    required bool reverse,
  }) async {
    final assetId = event.assetId;
    if (assetId == null || assetId.isEmpty || event.amountUgx <= 0) return;
    final idx = _state.assets.indexWhere((a) => a.id == assetId && !a.archived);
    if (idx < 0) return;
    final asset = _state.assets[idx];
    final amt = event.amountUgx;
    final isSacco = asset.hasSaccoBreakdown ||
        asset.category.toLowerCase().contains('sacco') ||
        asset.name.toLowerCase().contains('sacco');

    WealthAsset? updated;
    switch (event.kind) {
      case EventKind.interest:
      case EventKind.dividend:
        if (!reverse) {
          final nextRetained =
              isSacco ? (asset.retainedInterestUgx ?? 0) + amt : asset.retainedInterestUgx;
          final nextValue = isSacco && asset.hasSaccoBreakdown
              ? (asset.savingsBalanceUgx ?? 0) +
                  (asset.shareCapitalUgx ?? 0) +
                  (nextRetained ?? 0) +
                  (asset.welfareReserveUgx ?? 0)
              : asset.valueUgx + amt;
          updated = asset.copyWith(
            valueUgx: nextValue,
            retainedInterestUgx: nextRetained,
            valuedAt: event.occurredAt.isAfter(asset.valuedAt)
                ? event.occurredAt
                : asset.valuedAt,
          );
        } else {
          final nextRetained = asset.retainedInterestUgx != null
              ? (asset.retainedInterestUgx! - amt).clamp(0, 1 << 62)
              : null;
          final nextValue = (asset.valueUgx - amt).clamp(0, 1 << 62);
          updated = asset.copyWith(
            valueUgx: nextValue,
            retainedInterestUgx: nextRetained,
          );
        }
      case EventKind.contribution:
        if (!reverse) {
          final nextSavings = isSacco && asset.hasSaccoBreakdown
              ? (asset.savingsBalanceUgx ?? 0) + amt
              : asset.savingsBalanceUgx;
          final nextValue = isSacco && asset.hasSaccoBreakdown
              ? (nextSavings ?? 0) +
                  (asset.shareCapitalUgx ?? 0) +
                  (asset.retainedInterestUgx ?? 0) +
                  (asset.welfareReserveUgx ?? 0)
              : asset.valueUgx + amt;
          updated = asset.copyWith(
            valueUgx: nextValue,
            savingsBalanceUgx: nextSavings,
            valuedAt: event.occurredAt.isAfter(asset.valuedAt)
                ? event.occurredAt
                : asset.valuedAt,
          );
        } else {
          final nextSavings = asset.savingsBalanceUgx != null
              ? (asset.savingsBalanceUgx! - amt).clamp(0, 1 << 62)
              : null;
          updated = asset.copyWith(
            valueUgx: (asset.valueUgx - amt).clamp(0, 1 << 62),
            savingsBalanceUgx: nextSavings,
          );
        }
      case EventKind.withdrawal:
        if (!reverse) {
          if (asset.kind == AssetKind.socialSecurity) {
            final access =
                evaluateSocialSecurityAccess(asset, asOf: event.occurredAt);
            var remaining = amt;
            int? nextVoluntary = asset.voluntaryBalanceUgx;
            int? nextFixed = asset.smartlifeFixedBalanceUgx;
            int? nextMidterm = asset.midtermWithdrawnUgx;
            if (access.voluntaryAvailableUgx > 0) {
              if ((nextVoluntary ?? 0) > 0 && remaining > 0) {
                final fromFlexi =
                    remaining < nextVoluntary! ? remaining : nextVoluntary;
                nextVoluntary =
                    (nextVoluntary - fromFlexi).clamp(0, 1 << 62);
                remaining -= fromFlexi;
              }
              if ((nextFixed ?? 0) > 0 && remaining > 0) {
                final fromFixed =
                    remaining < nextFixed! ? remaining : nextFixed;
                nextFixed = (nextFixed - fromFixed).clamp(0, 1 << 62);
                remaining -= fromFixed;
              }
            }
            if (remaining > 0 &&
                access.mandatoryAvailableUgx > 0 &&
                access.mandatoryAvailableUgx < access.mandatoryBalanceUgx) {
              nextMidterm = (nextMidterm ?? 0) + remaining;
            }
            updated = asset.copyWith(
              valueUgx: (asset.valueUgx - amt).clamp(0, 1 << 62),
              voluntaryBalanceUgx: nextVoluntary,
              smartlifeFixedBalanceUgx: nextFixed,
              midtermWithdrawnUgx: nextMidterm,
            );
            break;
          }
          int? nextRetained = asset.retainedInterestUgx;
          int? nextSavings = asset.savingsBalanceUgx;
          if (asset.hasSaccoBreakdown) {
            var remaining = amt;
            if ((nextRetained ?? 0) > 0) {
              final take = remaining < nextRetained! ? remaining : nextRetained;
              nextRetained -= take;
              remaining -= take;
            }
            if (remaining > 0 && (nextSavings ?? 0) > 0) {
              final take = remaining < nextSavings! ? remaining : nextSavings;
              nextSavings -= take;
            }
          }
          updated = asset.copyWith(
            valueUgx: (asset.valueUgx - amt).clamp(0, 1 << 62),
            retainedInterestUgx: nextRetained,
            savingsBalanceUgx: nextSavings,
          );
        } else {
          if (asset.kind == AssetKind.socialSecurity) {
            final nextMidterm = (asset.midtermWithdrawnUgx ?? 0) > 0
                ? (asset.midtermWithdrawnUgx! - amt).clamp(0, 1 << 62)
                : asset.midtermWithdrawnUgx;
            updated = asset.copyWith(
              valueUgx: asset.valueUgx + amt,
              midtermWithdrawnUgx: nextMidterm,
            );
            break;
          }
          final nextSavings = asset.savingsBalanceUgx != null
              ? asset.savingsBalanceUgx! + amt
              : null;
          updated = asset.copyWith(
            valueUgx: asset.valueUgx + amt,
            savingsBalanceUgx: nextSavings,
          );
        }
      default:
        break;
    }

    if (updated != null) {
      await upsertAsset(updated);
    }
  }

  Future<void> reverseEvent(LedgerEvent event) async => postEvent(LedgerEvent(
      id: makeId(),
      description: 'Reversal: ${event.description}',
      kind: EventKind.reversal,
      amountUgx: event.amountUgx,
      occurredAt: DateTime.now(),
      assetId: event.assetId,
      reversalOf: event.id,
      adjustAssetBalance: event.adjustAssetBalance));

  Future<void> addGoal(WealthGoal goal) async {
    _state = _replace(goals: [..._state.goals, goal]);
    await _save();
    await _recordOutbox(payloadType: 'goal', payload: goal.toJson());
  }

  Future<void> upsertGoal(WealthGoal goal) async {
    if (goal.name.trim().isEmpty || goal.targetUgx <= 0 || goal.savedUgx < 0) {
      throw ArgumentError('Invalid goal');
    }
    final goals = [..._state.goals];
    final i = goals.indexWhere((x) => x.id == goal.id);
    if (i < 0) {
      goals.add(goal);
    } else {
      goals[i] = goal;
    }
    _state = _replace(goals: goals);
    await _save();
    await _recordOutbox(payloadType: 'goal', payload: goal.toJson());
  }

  Future<void> deleteGoal(String id) async {
    _state = _replace(goals: _state.goals.where((x) => x.id != id).toList());
    await _save();
    await _recordOutbox(
        payloadType: 'goal_delete', payload: {'id': id});
  }

  /// Append-only contact create. Preserved for back-compat with earlier
  /// call sites; new flows should prefer [upsertContact] so an existing
  /// row with the same id can be edited in place.
  Future<void> addContact(LegacyContact contact) async =>
      upsertContact(contact);

  Future<void> upsertContact(LegacyContact contact) async {
    if (contact.name.trim().isEmpty || contact.relationship.trim().isEmpty) {
      throw ArgumentError('Contact needs a name and relationship');
    }
    final contacts = [..._state.contacts];
    final i = contacts.indexWhere((x) => x.id == contact.id);
    if (i < 0) {
      contacts.add(contact);
    } else {
      contacts[i] = contact;
    }
    _state = _replace(contacts: contacts);
    await _save();
    await _recordOutbox(
        payloadType: 'trusted_contact', payload: contact.toJson());
  }

  Future<void> removeContact(String id) async {
    _state = _replace(
        contacts: _state.contacts.where((x) => x.id != id).toList());
    await _save();
    await _recordOutbox(
        payloadType: 'trusted_contact_delete', payload: {'id': id});
  }

  Future<void> addReminder(ReminderRecord reminder) async =>
      upsertReminder(reminder);

  Future<void> upsertReminder(ReminderRecord reminder) async {
    if (reminder.title.trim().isEmpty) {
      throw ArgumentError('Reminder title is required');
    }
    final list = [..._state.reminders];
    final i = list.indexWhere((r) => r.id == reminder.id);
    if (i < 0) {
      list.add(reminder);
    } else {
      list[i] = reminder;
    }
    _state = _replace(reminders: list);
    await _save();
    await _recordOutbox(payloadType: 'reminder', payload: reminder.toJson());
  }

  Future<void> removeReminder(String id) async {
    _state = _replace(
        reminders: _state.reminders.where((x) => x.id != id).toList());
    await _save();
    await _recordOutbox(
        payloadType: 'reminder_delete', payload: {'id': id});
  }

  Future<void> toggleReminder(String id) async {
    _state = _replace(
        reminders:
            _state.reminders.map((r) => r.id == id ? r.toggle() : r).toList());
    await _save();
    final toggled = _state.reminders.firstWhere(
      (r) => r.id == id,
      orElse: () => ReminderRecord(id: id, title: '', dueAt: DateTime.now()),
    );
    if (toggled.title.isNotEmpty) {
      await _recordOutbox(payloadType: 'reminder', payload: toggled.toJson());
    }
  }

  Future<void> upsertDocument(DocumentRecord document) async {
    if (document.title.trim().isEmpty || document.category.trim().isEmpty) {
      throw ArgumentError('Document title and category are required');
    }
    if (document.expiresAt != null &&
        document.issuedAt != null &&
        document.expiresAt!.isBefore(document.issuedAt!)) {
      throw ArgumentError('Expiry must follow issue date');
    }
    final docs = [..._state.documents];
    final i = docs.indexWhere((x) => x.id == document.id);
    if (i < 0) {
      docs.add(document);
    } else {
      docs[i] = document;
    }
    _state = _replace(documents: docs);
    await _save();
    await _recordOutbox(
      payloadType: 'document_record',
      payload: document.toJson(),
    );
  }

  Future<void> archiveDocument(DocumentRecord document) async =>
      upsertDocument(document.copyWith(archived: true));
  Future<void> restoreDocument(DocumentRecord document) async =>
      upsertDocument(document.copyWith(archived: false));

  /// Upserts an expense. On local writes, reconciles the linked asset's
  /// current value cleanly across creates, edits (restoring the previous
  /// amount and applying the new one), and archives. Skips asset drawdown
  /// during remote sync replay (`_suppressOutbox == true`) so peer devices
  /// never double-deduct an asset already updated by the authoring device.
  Future<void> upsertExpense(ExpenseRecord expense,
      {int? previousAmountForLinkedAsset}) async {
    if (expense.description.trim().isEmpty || expense.amountUgx < 0) {
      throw ArgumentError('Invalid expense');
    }
    final list = [..._state.expenses];
    final i = list.indexWhere((x) => x.id == expense.id);
    final existing = i < 0 ? null : list[i];
    if (i < 0) {
      list.add(expense);
    } else {
      list[i] = expense;
    }
    _state = _replace(expenses: list);
    await _save();

    // Clean up any replaced or removed receipt file on disk & remote relay.
    if (!_suppressOutbox &&
        existing?.receipt != null &&
        existing!.receipt!.relativePath != expense.receipt?.relativePath) {
      await deleteAttachmentRef(existing.receipt!);
    }

    if (!_suppressOutbox) {
      final oldAssetId = existing?.archived == true ? null : existing?.assetId;
      final oldAmount = existing?.archived == true
          ? 0
          : (previousAmountForLinkedAsset ?? existing?.amountUgx ?? 0);
      final newAssetId = expense.archived ? null : expense.assetId;
      final newAmount = expense.archived ? 0 : expense.amountUgx;

      if (oldAssetId == newAssetId) {
        final delta = newAmount - oldAmount;
        if (newAssetId != null && delta != 0) {
          await _adjustLinkedAssetValue(newAssetId, -delta);
        }
      } else {
        if (oldAssetId != null && oldAmount > 0) {
          await _adjustLinkedAssetValue(oldAssetId, oldAmount);
        }
        if (newAssetId != null && newAmount > 0) {
          await _adjustLinkedAssetValue(newAssetId, -newAmount);
        }
      }
    }

    await _recordOutbox(
      payloadType: 'expense',
      payload: expense.toJson(),
      integrity: {'amount_ugx': expense.amountUgx},
    );
  }

  Future<void> _adjustLinkedAssetValue(String assetId, int deltaUgx) async {
    final idx =
        _state.assets.indexWhere((a) => a.id == assetId && !a.archived);
    if (idx < 0) return;
    final asset = _state.assets[idx];
    final nextValue = (asset.valueUgx + deltaUgx).clamp(0, 1 << 62).toInt();
    if (nextValue != asset.valueUgx) {
      await upsertAsset(asset.copyWith(valueUgx: nextValue));
    }
  }

  Future<void> archiveExpense(ExpenseRecord expense) async =>
      upsertExpense(expense.copyWith(archived: true));

  Future<void> restoreExpense(ExpenseRecord expense) async =>
      upsertExpense(expense.copyWith(archived: false));

  Future<void> removeExpense(String id) async {
    final existing =
        _state.expenses.where((x) => x.id == id).firstOrNull;
    if (existing?.receipt != null) {
      await deleteAttachmentRef(existing!.receipt!);
    }
    _state = _replace(
        expenses: _state.expenses.where((x) => x.id != id).toList());
    await _save();
    if (!_suppressOutbox &&
        existing != null &&
        !existing.archived &&
        existing.assetId != null &&
        existing.amountUgx > 0) {
      await _adjustLinkedAssetValue(existing.assetId!, existing.amountUgx);
    }
    await _recordOutbox(
        payloadType: 'expense_delete', payload: {'id': id});
  }

  /// Maximum attachment size enforced client-side. Larger files are rejected
  /// before they ever touch disk so we never half-write an encrypted blob.
  /// The current cap mirrors the online-service plan's free-tier soft limit.
  static const maxAttachmentBytes = 25 * 1024 * 1024;

  /// Common MIME prefixes we let through. Anything else is rejected so a
  /// stray `.exe` from a filesystem picker cannot be smuggled into the vault
  /// disguised as a document.
  static const allowedMimePrefixes = {
    'application/pdf',
    'image/',
    'text/',
    'application/json',
    'application/zip',
    'application/vnd.oasis.opendocument',
    'application/vnd.openxmlformats-officedocument',
    'application/msword',
    'application/vnd.ms-excel',
    'application/octet-stream',
  };

  Future<DocumentRecord> attachFile(DocumentRecord document, List<int> bytes,
      {required String filename, required String mimeType}) async {
    _validateAttachment(bytes, mimeType);
    final key = attachmentKey;
    final ref = await attachments.write(
        documentId: document.id,
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
        key: key);
    final effective = await _uploadAttachmentBestEffort(ref);
    final updated = document.copyWith(attachment: effective);
    await upsertDocument(updated);
    return updated;
  }

  bool _retryingAttachments = false;

  /// Sweeps documents, assets, ledger events, and expenses for attachments
  /// missing a [serverId] and retries the three-phase presign upload.
  Future<int> retryPendingAttachments() async {
    final syncer = attachmentSyncer;
    if (syncer == null || _retryingAttachments) return 0;
    _retryingAttachments = true;
    var retried = 0;
    try {

    for (final doc in [..._state.documents]) {
      final ref = doc.attachment;
      if (ref == null || ref.serverId != null) continue;
      final uploaded = await _uploadAttachmentBestEffort(ref);
      if (uploaded.serverId != null) {
        await upsertDocument(doc.copyWith(attachment: uploaded));
        retried += 1;
      }
    }

    for (final asset in [..._state.assets]) {
      var changed = false;
      final next = <AttachmentRef>[];
      for (final ref in asset.attachments) {
        if (ref.serverId != null) {
          next.add(ref);
          continue;
        }
        final uploaded = await _uploadAttachmentBestEffort(ref);
        if (uploaded.serverId != null) {
          changed = true;
          retried += 1;
        }
        next.add(uploaded);
      }
      AttachmentRef? nextLogo = asset.providerLogo;
      if (nextLogo != null && nextLogo.serverId == null) {
        final uploadedLogo = await _uploadAttachmentBestEffort(nextLogo);
        if (uploadedLogo.serverId != null) {
          nextLogo = uploadedLogo;
          changed = true;
          retried += 1;
        }
      }
      if (changed) {
        await upsertAsset(asset.copyWith(
          attachments: next,
          providerLogo: nextLogo,
        ));
      }
    }

    for (final event in [..._state.events]) {
      var changed = false;
      final next = <AttachmentRef>[];
      for (final ref in event.attachments) {
        if (ref.serverId != null) {
          next.add(ref);
          continue;
        }
        final uploaded = await _uploadAttachmentBestEffort(ref);
        if (uploaded.serverId != null) {
          changed = true;
          retried += 1;
        }
        next.add(uploaded);
      }
      if (changed) {
        await replaceEvent(event.copyWith(attachments: next));
      }
    }

    for (final exp in [..._state.expenses]) {
      final ref = exp.receipt;
      if (ref == null || ref.serverId != null) continue;
      final uploaded = await _uploadAttachmentBestEffort(ref);
      if (uploaded.serverId != null) {
        await applyingRemote(
            () => upsertExpense(exp.copyWith(receipt: uploaded)));
        await _recordOutbox(
          payloadType: 'expense',
          payload: exp.copyWith(receipt: uploaded).toJson(),
          integrity: {'amount_ugx': exp.amountUgx},
        );
        retried += 1;
      }
    }

      return retried;
    } finally {
      _retryingAttachments = false;
    }
  }

  Future<void> removeAttachment(DocumentRecord document) async {
    final ref = document.attachment;
    if (ref == null) return;
    await attachments.delete(ref);
    await _deleteAttachmentRemoteBestEffort(ref);
    await upsertDocument(document.copyWith(clearAttachment: true));
  }

  /// Total basis points already assigned for [assetId] across all beneficiaries
  /// (optionally excluding [excludeBeneficiaryId] when editing that person).
  int assignedBpsForAsset(
    String assetId, {
    String? excludeBeneficiaryId,
  }) {
    var sum = 0;
    for (final b in _state.beneficiaries) {
      if (excludeBeneficiaryId != null && b.id == excludeBeneficiaryId) {
        continue;
      }
      for (final a in b.assetAssignments) {
        if (a.assetId == assetId) sum += a.shareBps;
      }
    }
    return sum;
  }

  void _validateAssetAssignments(List<BeneficiaryRecord> entries) {
    final perAsset = <String, int>{};
    for (final person in entries) {
      final seenInPerson = <String>{};
      for (final a in person.assetAssignments) {
        if (a.assetId.trim().isEmpty || a.shareBps <= 0 || a.shareBps > 10000) {
          throw ArgumentError('Invalid asset assignment percentage');
        }
        if (!seenInPerson.add(a.assetId)) {
          throw ArgumentError(
              'Duplicate asset assignment for the same beneficiary');
        }
        perAsset[a.assetId] = (perAsset[a.assetId] ?? 0) + a.shareBps;
      }
    }
    for (final entry in perAsset.entries) {
      if (entry.value > 10000) {
        final assetName = _state.assets
                .where((a) => a.id == entry.key)
                .firstOrNull
                ?.name ??
            'this asset';
        throw ArgumentError(
          'Combined beneficiary assignments for "$assetName" exceed 100% '
          '(${(entry.value / 100).toStringAsFixed(0)}%)',
        );
      }
    }
  }

  Future<void> upsertBeneficiary(BeneficiaryRecord person) async {
    if (person.name.trim().isEmpty ||
        person.relationship.trim().isEmpty ||
        person.intendedShareBps < 0 ||
        person.intendedShareBps > 10000) {
      throw ArgumentError('Invalid beneficiary planning note');
    }
    final entries = [..._state.beneficiaries];
    final i = entries.indexWhere((x) => x.id == person.id);
    if (i < 0) {
      entries.add(person);
    } else {
      entries[i] = person;
    }
    final total = entries.fold<int>(0, (sum, x) => sum + x.intendedShareBps);
    if (total > 10000) {
      throw ArgumentError('Combined planned allocation exceeds 100%');
    }
    _validateAssetAssignments(entries);
    _state = _replace(beneficiaries: entries);
    await _save();
    await _recordOutbox(
      payloadType: 'beneficiary_batch',
      payload: {'beneficiaries': entries.map((e) => e.toJson()).toList()},
      integrity: {'combined_bps': total},
    );
  }

  /// Atomically replaces the full beneficiaries list (used during cross-device
  /// sync/hydration so swapping 100% allocations never triggers a transient >100% error).
  Future<void> replaceBeneficiaries(List<BeneficiaryRecord> entries) async {
    for (final person in entries) {
      if (person.name.trim().isEmpty ||
          person.relationship.trim().isEmpty ||
          person.intendedShareBps < 0 ||
          person.intendedShareBps > 10000) {
        throw ArgumentError('Invalid beneficiary planning note');
      }
    }
    final total = entries.fold<int>(0, (sum, x) => sum + x.intendedShareBps);
    if (total > 10000) {
      throw ArgumentError('Combined planned allocation exceeds 100%');
    }
    _state = _replace(beneficiaries: List<BeneficiaryRecord>.from(entries));
    await _save();
    await _recordOutbox(
      payloadType: 'beneficiary_batch',
      payload: {'beneficiaries': entries.map((e) => e.toJson()).toList()},
      integrity: {'combined_bps': total},
    );
  }

  /// Removes a single dismissed alert key (used by tombstone hydration).
  Future<void> removeDismissedAlertKey(String key) async {
    if (!_state.dismissedAlertKeys.contains(key)) return;
    final next = {..._state.dismissedAlertKeys}..remove(key);
    _state = _replace(dismissedAlertKeys: next);
    await _save();
  }

  /// Enqueues all existing local records into the encrypted outbox + REST
  /// resources publisher (used after enabling a vault passphrase so records
  /// created offline before sync are uploaded to the cloud).
  Future<int> backfillAllRecordsToOutbox() async {
    if (outbox == null || vault.activeKey == null) return 0;
    var count = 0;
    for (final a in _state.assets) {
      await _recordOutbox(
        payloadType: 'asset',
        payload: a.toJson(),
        integrity: {'ownership_bps': a.ownershipBps},
      );
      count++;
    }
    for (final l in _state.liabilities) {
      await _recordOutbox(payloadType: 'liability', payload: l.toJson());
      count++;
    }
    for (final e in _state.events) {
      await _recordOutbox(
        payloadType: 'ledger_event',
        payload: e.toJson(),
        integrity: {'amount_ugx': e.amountUgx},
      );
      count++;
    }
    for (final ex in _state.expenses) {
      await _recordOutbox(
        payloadType: 'expense',
        payload: ex.toJson(),
        integrity: {'amount_ugx': ex.amountUgx},
      );
      count++;
    }
    for (final g in _state.goals) {
      await _recordOutbox(payloadType: 'goal', payload: g.toJson());
      count++;
    }
    for (final d in _state.documents) {
      await _recordOutbox(payloadType: 'document_record', payload: d.toJson());
      count++;
    }
    for (final v in _state.valuations) {
      await _recordOutbox(payloadType: 'valuation', payload: v.toJson());
      count++;
    }
    for (final s in _state.scheduled) {
      await _recordOutbox(payloadType: 'schedule', payload: s.toJson());
      count++;
    }
    if (_state.beneficiaries.isNotEmpty) {
      final total = _state.beneficiaries
          .fold<int>(0, (sum, x) => sum + x.intendedShareBps);
      await _recordOutbox(
        payloadType: 'beneficiary_batch',
        payload: {
          'beneficiaries': _state.beneficiaries.map((e) => e.toJson()).toList()
        },
        integrity: {'combined_bps': total},
      );
      count++;
    }
    return count;
  }

  Future<void> deleteBeneficiary(String id) async {
    final remaining =
        _state.beneficiaries.where((x) => x.id != id).toList();
    _state = _replace(beneficiaries: remaining);
    await _save();
    // Beneficiaries sync as a full batch so a second device sees the
    // deletion as the absence of an id — not emitting here would leave
    // the deleted person alive on every other install.
    final total = remaining.fold<int>(0, (sum, x) => sum + x.intendedShareBps);
    await _recordOutbox(
      payloadType: 'beneficiary_batch',
      payload: {'beneficiaries': remaining.map((e) => e.toJson()).toList()},
      integrity: {'combined_bps': total},
    );
  }

  Future<void> recordValuation(
      String assetId, int fullValueUgx, DateTime asOf, String source,
      {String notes = '', String? id, bool allowHistorical = false}) async {
    if (fullValueUgx < 0 || source.trim().isEmpty) {
      throw ArgumentError('Invalid valuation');
    }
    final index =
        _state.assets.indexWhere((x) => x.id == assetId && !x.archived);
    if (index < 0) throw ArgumentError('Asset not found');
    final asset = _state.assets[index];
    final asOfDay = DateTime(asOf.year, asOf.month, asOf.day);
    final assetDay =
        DateTime(asset.valuedAt.year, asset.valuedAt.month, asset.valuedAt.day);
    final isOlder = asOfDay.isBefore(assetDay);
    if (isOlder && !allowHistorical) {
      throw ArgumentError(
          'Use a valuation date on or after the current valuation');
    }
    final updated = [..._state.assets];
    // Only move the asset's current valuation forward when this record is on
    // or after the latest recorded valuation date.
    if (!isOlder) {
      updated[index] = asset.copyWith(
          valueUgx: fullValueUgx,
          valuedAt: asOf,
          status: RecordStatus.userEntered);
    }
    final record = ValuationRecord(
        id: id ?? makeId(),
        assetId: assetId,
        fullValueUgx: fullValueUgx,
        asOf: asOf,
        source: source.trim(),
        notes: notes.trim());
    final history = [..._state.valuations, record];
    _state = _replace(assets: updated, valuations: history);
    await _save();
    if (!isOlder) {
      await _recordOutbox(
          payloadType: 'asset', payload: updated[index].toJson(), integrity: {
        'ownership_bps': updated[index].ownershipBps,
      });
    }
    await _recordOutbox(payloadType: 'valuation', payload: record.toJson());
  }

  Future<void> updateNotificationOptions(NotificationOptions options) async {
    _state = _replace(notificationOptions: options);
    await _save();
    // Notification preferences are singleton per account; publish as
    // kind `notification_options` with id "all". A peer device's
    // hydrate replays the full options map.
    await _recordOutbox(
      payloadType: 'notification_options',
      payload: {'id': 'all', ...options.toJson()},
    );
  }

  /// Composite resource id for an FxRate. The REST layer wants a single
  /// string key per row; we synthesise it deterministically from the
  /// currency code plus the ISO as-of date so a conflict only happens
  /// when both devices truly wrote the same cell.
  static String _fxId(String currency, DateTime asOf) =>
      '${currency.toUpperCase()}:${asOf.toUtc().toIso8601String()}';

  Future<void> upsertFxRate(FxRate rate) async {
    if (rate.currency.trim().length != 3 || rate.ugxPerUnit <= 0) {
      throw ArgumentError('FX rate must have a 3-letter currency and positive quote');
    }
    final rates = [..._state.fxRates];
    final i = rates.indexWhere((r) =>
        r.currency == rate.currency && r.asOf.isAtSameMomentAs(rate.asOf));
    if (i < 0) {
      rates.add(rate);
    } else {
      rates[i] = rate;
    }
    _state = _replace(fxRates: rates);
    await _save();
    await _recordOutbox(
      payloadType: 'fx_rate',
      payload: {
        ...rate.toJson(),
        'id': _fxId(rate.currency, rate.asOf),
      },
      integrity: {'ugx_per_unit': rate.ugxPerUnit},
    );
  }

  Future<void> removeFxRate(String currency, DateTime asOf) async {
    _state = _replace(
        fxRates: _state.fxRates
            .where((r) => r.currency != currency || !r.asOf.isAtSameMomentAs(asOf))
            .toList());
    await _save();
    await _recordOutbox(
      payloadType: 'fx_rate_delete',
      payload: {'id': _fxId(currency, asOf)},
    );
  }

  Future<void> upsertSchedule(ScheduledContribution schedule) async {
    if (schedule.name.trim().isEmpty || schedule.amountUgx <= 0) {
      throw ArgumentError('Schedule needs a name and positive amount');
    }
    final list = [..._state.scheduled];
    final i = list.indexWhere((s) => s.id == schedule.id);
    if (i < 0) {
      list.add(schedule);
    } else {
      list[i] = schedule;
    }
    _state = _replace(scheduled: list);
    await _save();
    await _recordOutbox(payloadType: 'schedule', payload: schedule.toJson());
  }

  Future<void> pauseSchedule(String id, {required bool active}) async {
    final updated = _state.scheduled
        .map((s) => s.id == id ? s.withActive(active) : s)
        .toList();
    _state = _replace(scheduled: updated);
    await _save();
    for (final s in updated) {
      if (s.id == id) {
        await _recordOutbox(payloadType: 'schedule', payload: s.toJson());
        return;
      }
    }
  }

  Future<void> deleteSchedule(String id) async {
    _state = _replace(
        scheduled: _state.scheduled.where((s) => s.id != id).toList());
    await _save();
    await _recordOutbox(payloadType: 'schedule_delete', payload: {'id': id});
  }

  /// Posts a ledger event for the scheduled contribution and advances its
  /// next-fire date. The entry remains a regular, reversible LedgerEvent.
  Future<void> fireSchedule(ScheduledContribution schedule,
      {DateTime? at}) async {
    final when = at ?? DateTime.now();
    await postEvent(LedgerEvent(
        id: makeId(),
        description: 'Scheduled: ${schedule.name}',
        kind: EventKind.contribution,
        amountUgx: schedule.amountUgx,
        assetId: schedule.assetId,
        occurredAt: when));
    final advanced = schedule.advance(firedAt: when);
    await upsertSchedule(advanced);
  }

  /// Replaces the full target-weight map in one shot. Used by the sync
  /// reducer when a peer device publishes a new allocation plan.
  Future<void> replaceTargetWeights(Map<String, int> weights) async {
    final sanitised = <String, int>{};
    weights.forEach((k, v) {
      if (v > 0 && v <= 10000) sanitised[k] = v;
    });
    _state = _replace(targetWeightsBps: sanitised);
    await _save();
  }

  Future<void> setTargetWeight(String assetId, int bps) async {
    if (bps < 0 || bps > 10000) {
      throw ArgumentError('Target weight must be between 0 and 100%');
    }
    final weights = Map<String, int>.from(_state.targetWeightsBps);
    if (bps == 0) {
      weights.remove(assetId);
    } else {
      weights[assetId] = bps;
    }
    _state = _replace(targetWeightsBps: weights);
    await _save();
    // Sync the whole map as one row — target weights only make sense as
    // a coherent allocation, mirroring the beneficiary_batch shape.
    final combined = weights.values.fold<int>(0, (acc, v) => acc + v);
    await _recordOutbox(
      payloadType: 'target_weights',
      payload: {'id': 'all', 'weights': weights},
      integrity: {'combined_bps': combined},
    );
  }

  /// Portable JSON export is intentionally user-initiated and clearly warns
  /// that exported content is unencrypted. Never export passwords or tokens.
  String exportJson() => const JsonEncoder.withIndent('  ').convert(_state.toJson());

  Future<void> importJson(String raw) async {
    final parsed = PortfolioState.fromJson(jsonDecode(raw) as Json);
    if (parsed.assets.any((x) =>
            x.valueUgx < 0 ||
            x.costUgx < 0 ||
            x.interestRateBps < 0 ||
            x.ownershipBps < 0 ||
            x.ownershipBps > 10000) ||
        parsed.liabilities.any((x) =>
            x.outstandingUgx < 0 ||
            x.principalUgx < 0 ||
            x.ownershipBps < 0 ||
            x.ownershipBps > 10000) ||
        parsed.events.any((x) => x.amountUgx < 0) ||
        parsed.expenses.any((x) => x.amountUgx < 0) ||
        parsed.goals.any((x) => x.targetUgx <= 0 || x.savedUgx < 0) ||
        parsed.fxRates
            .any((x) => x.currency.trim().length != 3 || x.ugxPerUnit <= 0) ||
        parsed.scheduled.any((x) => x.amountUgx <= 0) ||
        parsed.valuations.any((x) => x.fullValueUgx < 0) ||
        parsed.beneficiaries
                .fold<int>(0, (n, x) => n + x.intendedShareBps) >
            10000) {
      throw const FormatException('Negative or invalid financial amount');
    }
    bool hasDupes(Iterable<String> ids) {
      final seen = <String>{};
      for (final id in ids) {
        if (id.isNotEmpty && !seen.add(id)) return true;
      }
      return false;
    }
    if (hasDupes(parsed.assets.map((e) => e.id)) ||
        hasDupes(parsed.liabilities.map((e) => e.id)) ||
        hasDupes(parsed.events.map((e) => e.id)) ||
        hasDupes(parsed.documents.map((e) => e.id)) ||
        hasDupes(parsed.expenses.map((e) => e.id)) ||
        hasDupes(parsed.goals.map((e) => e.id)) ||
        hasDupes(parsed.reminders.map((e) => e.id)) ||
        hasDupes(parsed.contacts.map((e) => e.id)) ||
        hasDupes(parsed.beneficiaries.map((e) => e.id)) ||
        hasDupes(parsed.valuations.map((e) => e.id)) ||
        hasDupes(parsed.scheduled.map((e) => e.id))) {
      throw const FormatException('Duplicate record IDs in import payload');
    }
    // Remove superseded local attachment files not referenced by the import.
    final keptPaths = <String>{
      for (final d in parsed.documents)
        if (d.attachment != null) d.attachment!.relativePath,
      for (final a in parsed.assets) ...[
        if (a.providerLogo != null) a.providerLogo!.relativePath,
        ...a.attachments.map((x) => x.relativePath),
      ],
      for (final e in parsed.events) ...e.attachments.map((x) => x.relativePath),
      for (final x in parsed.expenses)
        if (x.receipt != null) x.receipt!.relativePath,
    };
    for (final old in _allAttachments()) {
      if (!keptPaths.contains(old.relativePath)) {
        try {
          await attachments.delete(old);
        } catch (_) {}
      }
    }
    _state = parsed;
    await _save();
    await outbox?.clear();
  }

  /// Explicit test fixture only; never silently generate fabricated balances.
  Future<void> loadDemo() async {
    if (!_loaded) await vault.load();
    _loaded = true;
    final now = DateTime.now();
    isDemo = true;
    _state = PortfolioState(ownerName: 'Demo portfolio', onboardingDone: true, isDemo: true, assets: [
      WealthAsset(id: 'investment-unit-trust', name: 'Unit Trust', kind: AssetKind.investment,
          category: 'Unit trust', valueUgx: 70000000, costUgx: 65000000,
          valuedAt: now, status: RecordStatus.estimated),
      WealthAsset(id: 'investment-securities', name: 'Government Securities',
          kind: AssetKind.investment, category: 'Treasury bonds', valueUgx: 35000000,
          valuedAt: now),
      WealthAsset(id: 'savings-bank', name: 'Bank and NSSF Savings',
          kind: AssetKind.savings, valueUgx: 45000000, valuedAt: now),
      WealthAsset(id: 'property-rental', name: 'Rental Property',
          kind: AssetKind.property, location: 'Uganda', valueUgx: 300000000,
          ownershipBps: 8000, valuedAt: now, status: RecordStatus.estimated),
    ], liabilities: [
      Liability(id: 'mortgage', name: 'Property Mortgage',
          outstandingUgx: 60000000, asOf: now, propertyId: 'property-rental'),
      Liability(id: 'sacco-loan', name: 'SACCO Loan',
          outstandingUgx: 10000000, asOf: now)
    ]);
    await _save();
  }

  PortfolioState _replace({
    String? ownerName,
    bool? onboardingDone,
    bool? isDemo,
    List<WealthAsset>? assets,
    List<Liability>? liabilities,
    List<LedgerEvent>? events,
    List<WealthGoal>? goals,
    List<LegacyContact>? contacts,
    List<ReminderRecord>? reminders,
    List<DocumentRecord>? documents,
    List<BeneficiaryRecord>? beneficiaries,
    List<ValuationRecord>? valuations,
    List<ExpenseRecord>? expenses,
    NotificationOptions? notificationOptions,
    List<FxRate>? fxRates,
    List<ScheduledContribution>? scheduled,
    Map<String, int>? targetWeightsBps,
    Set<String>? dismissedAlertKeys,
    Set<String>? knownInstitutions,
  }) =>
      PortfolioState(
          ownerName: ownerName ?? _state.ownerName,
          onboardingDone: onboardingDone ?? _state.onboardingDone,
          isDemo: isDemo ?? _state.isDemo,
          assets: assets ?? _state.assets,
          liabilities: liabilities ?? _state.liabilities,
          events: events ?? _state.events,
          goals: goals ?? _state.goals,
          contacts: contacts ?? _state.contacts,
          reminders: reminders ?? _state.reminders,
          documents: documents ?? _state.documents,
          beneficiaries: beneficiaries ?? _state.beneficiaries,
          valuations: valuations ?? _state.valuations,
          expenses: expenses ?? _state.expenses,
          notificationOptions:
              notificationOptions ?? _state.notificationOptions,
          fxRates: fxRates ?? _state.fxRates,
          scheduled: scheduled ?? _state.scheduled,
          targetWeightsBps:
              targetWeightsBps ?? _state.targetWeightsBps,
          dismissedAlertKeys:
              dismissedAlertKeys ?? _state.dismissedAlertKeys,
          knownInstitutions:
              knownInstitutions ?? _state.knownInstitutions);

  /// Hides a single alert from the notification centre until the underlying
  /// record moves to a later occurrence. Persists through sync so a
  /// dismissal on one device sticks on the next.
  Future<void> dismissAlert(String key) async {
    if (_state.dismissedAlertKeys.contains(key)) return;
    _state = _replace(
        dismissedAlertKeys: {..._state.dismissedAlertKeys, key});
    await _save();
    await _recordOutbox(
        payloadType: 'alert_dismissal', payload: {'key': key});
  }

  /// Clears every suppression. Exposed on the notification-preferences
  /// screen so a user who dismissed a reminder too eagerly can get it back.
  Future<void> clearDismissedAlerts() async {
    if (_state.dismissedAlertKeys.isEmpty) return;
    _state = _replace(dismissedAlertKeys: const <String>{});
    await _save();
    await _recordOutbox(
        payloadType: 'alert_dismissal_clear', payload: const <String, dynamic>{});
  }
}
