import 'dart:async';

import 'package:flutter/material.dart';

import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/backend_config.dart';
import '../data/portfolio_store.dart';
import '../data/remote_sync.dart';
import '../data/resource_hydrator.dart';
import '../data/sync.dart';
import '../data/sync_reducer.dart';
import 'components.dart';
import 'online_account_screen.dart';
import 'online_privacy_screen.dart';
import 'online_scope.dart';
import 'widgets.dart';
import 'wealth_screens.dart';

/// Data and sync status (I11). Surfaces local persistence, encryption state,
/// tracked counts, and live online sync controls when [OnlineScope] or [sync]
/// provides a [SyncService].
class DataSyncStatusScreen extends StatelessWidget {
  final PortfolioStore store;
  final SyncService? sync;
  const DataSyncStatusScreen({super.key, required this.store, this.sync});

  @override
  Widget build(BuildContext context) {
    final scope = OnlineScope.maybeOf(context);
    final effectiveSync = sync ?? scope?.sync;
    final hasOnline = effectiveSync != null;
    return AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final encrypted = store.vault.hasPassphrase;
          final attachments = store.state.documents
                  .where((d) => !d.archived && d.attachment != null)
                  .length +
              store.state.assets
                  .where((a) => !a.archived)
                  .fold<int>(0, (sum, a) => sum + a.attachments.length) +
              store.state.events
                  .fold<int>(0, (sum, e) => sum + e.attachments.length) +
              store.state.expenses
                  .where((e) => !e.archived && e.receipt != null)
                  .length;
          final lastSaved = store.lastSavedAt;
          return WealthPage(
              title: 'Data & sync',
              subtitle: hasOnline
                  ? 'Local encrypted storage and zero-knowledge cloud sync status.'
                  : 'How your records are stored on this device. No remote sync is active.',
              children: [
                SoftCard(
                    child: Row(children: [
                      Icon(encrypted ? Icons.lock_outline : Icons.devices_outlined,
                          color: encrypted ? LG.navy : LG.muted, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(
                              encrypted
                                  ? 'AES-GCM encrypted on device'
                                  : 'Stored in cleartext on device',
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600))),
                      InfoHint(
                        title: 'Storage protection',
                        message: encrypted
                            ? 'Your portfolio is AES-GCM encrypted on this device under a passphrase-derived key.'
                            : 'Your portfolio is stored in cleartext on this device. Enable a passphrase from More → Encryption to protect it.',
                      ),
                    ])),
                const SizedBox(height: 18),
                const SectionTitle('Local state'),
                SoftCard(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Column(children: [
                  InfoLabel(
                      label: 'Owner name',
                      value: store.state.ownerName.isEmpty
                          ? 'Not set'
                          : store.state.ownerName),
                  const Divider(),
                  InfoLabel(
                      label: 'Onboarding',
                      value: store.state.onboardingDone
                          ? 'Complete'
                          : 'Incomplete'),
                  const Divider(),
                  InfoLabel(
                      label: 'Demo data loaded',
                      value: store.isDemoMode ? 'Yes' : 'No'),
                  const Divider(),
                  InfoLabel(
                      label: 'Last saved',
                      value: lastSaved == null
                          ? 'Never'
                          : '${LG.date(lastSaved)} at ${lastSaved.hour.toString().padLeft(2, '0')}:${lastSaved.minute.toString().padLeft(2, '0')}'),
                  if (store.outbox != null) ...[
                    const Divider(),
                    InfoLabel(
                        label: 'Queued sync changes',
                        value: store.outbox!.length.toString()),
                  ],
                  if (store.loadError != null) ...[
                    const Divider(),
                    InfoLabel(
                        label: 'Last error',
                        value: store.loadError!,
                        valueColor: LG.negative),
                  ],
                ])),
                if (store.loadError != null) ...[
                  const SizedBox(height: 10),
                  ErrorState(
                    message: store.loadError!,
                    retryLabel: 'Retry load',
                    onRetry: () async {
                      await store.load();
                    },
                  ),
                ],
                const SizedBox(height: 18),
                const SectionTitle('Remote state'),
                _CloudServerConfigCard(store: store),
                const SizedBox(height: 12),
                _RemoteStatusCard(sync: effectiveSync),
                _OnlineAccountCta(store: store),
                _ResourceHydrateCta(store: store),
                const SizedBox(height: 18),
                const SectionTitle('What is being tracked'),
                SoftCard(
                    child: Column(children: [
                  InfoLabel(
                      label: 'Active assets',
                      value: store.state.assets
                          .where((a) => !a.archived)
                          .length
                          .toString()),
                  InfoLabel(
                      label: 'Active liabilities',
                      value: store.state.liabilities
                          .where((l) => !l.archived)
                          .length
                          .toString()),
                  InfoLabel(
                      label: 'Ledger entries',
                      value: store.state.events.length.toString()),
                  InfoLabel(
                      label: 'Daily expenses',
                      value: store.state.expenses
                          .where((e) => !e.archived)
                          .length
                          .toString()),
                  InfoLabel(
                      label: 'Valuation samples',
                      value: store.state.valuations.length.toString()),
                  InfoLabel(
                      label: 'Encrypted attachments',
                      value: attachments.toString()),
                  InfoLabel(
                      label: 'FX rates recorded',
                      value: store.state.fxRates.length.toString()),
                  InfoLabel(
                      label: 'Active schedules',
                      value: store.state.scheduled
                          .where((s) => s.active)
                          .length
                          .toString()),
                ])),
                const SizedBox(height: 18),
                SecurityNotice(
                  title: hasOnline
                      ? 'End-to-end encrypted sync'
                      : 'No silent cloud backup',
                  message: hasOnline
                      ? 'Mutations are AES-GCM encrypted under your vault content key before upload. Enable a passphrase from More → Encryption to start syncing events.'
                      : 'This local build never uploads your portfolio. Use JSON export under Settings → Data management to make an offline backup.',
                  icon: hasOnline
                      ? Icons.enhanced_encryption_outlined
                      : Icons.cloud_off_outlined,
                ),
              ]);
        });
  }
}

class _CloudServerConfigCard extends StatefulWidget {
  final PortfolioStore store;
  const _CloudServerConfigCard({required this.store});

  @override
  State<_CloudServerConfigCard> createState() => _CloudServerConfigCardState();
}

class _CloudServerConfigCardState extends State<_CloudServerConfigCard> {
  final _urlCtrl = TextEditingController();
  bool _initialized = false;
  bool _testing = false;
  bool _saving = false;
  BackendHealthResult? _health;
  String? _validationError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final scope = OnlineScope.maybeOf(context);
      final current = scope?.backendBaseUri ?? scope?.sync?.baseUri;
      _urlCtrl.text = current?.toString() ?? '';
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _testHealth() async {
    final uri = BackendConfigStore.normalizeAndValidate(_urlCtrl.text);
    if (uri == null) {
      setState(() {
        _validationError =
            'Enter a valid HTTPS server URL (e.g. https://api.lonyogang.com)';
        _health = null;
      });
      return;
    }
    setState(() {
      _validationError = null;
      _testing = true;
      _health = null;
    });
    final result = await BackendConfigStore.probeHealth(uri);
    if (mounted) {
      setState(() {
        _testing = false;
        _health = result;
      });
    }
  }

  Future<void> _saveUrl() async {
    final scope = OnlineScope.maybeOf(context);
    final updater = scope?.onUpdateBackendUrl;
    if (updater == null) return;
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _saving = true);
      try {
        await updater(null);
        if (mounted) {
          setState(() {
            _health = null;
            _validationError = null;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Disconnected from cloud server (local-only)')),
          );
        }
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }
    final uri = BackendConfigStore.normalizeAndValidate(raw);
    if (uri == null) {
      setState(() {
        _validationError =
            'Enter a valid HTTPS server URL (e.g. https://api.lonyogang.com)';
      });
      return;
    }
    setState(() {
      _validationError = null;
      _saving = true;
    });
    try {
      await updater(uri);
      if (mounted) {
        _urlCtrl.text = uri.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cloud API connected: $uri')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = OnlineScope.maybeOf(context);
    final canConfigure = scope?.onUpdateBackendUrl != null;
    final currentUri = scope?.backendBaseUri ?? scope?.sync?.baseUri;
    return SoftCard(
      bordered: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(
              currentUri != null
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_outlined,
              color: currentUri != null ? LG.navy : LG.muted,
              size: 19,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Cloud API server',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            InfoHint(
              title: 'Cloud API server',
              message:
                  'Connect this Android app to your deployed LonyoGang Heritage backend API (HTTPS) for E2E encrypted sync, attachments, FX rates, and recovery.',
              size: 15,
            ),
          ]),
          const SizedBox(height: 10),
          if (!canConfigure)
            InfoLabel(
              label: 'Endpoint',
              value: currentUri?.toString() ?? 'Local-only build',
            )
          else ...[
            TextField(
              controller: _urlCtrl,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                hintText: 'https://api.lonyogang.com',
                errorText: _validationError,
                isDense: true,
              ),
            ),
            if (_health != null) ...[
              const SizedBox(height: 8),
              Row(children: [
                Icon(
                  _health!.healthy
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  size: 16,
                  color: _health!.healthy ? LG.navy : LG.negative,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _health!.message,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _health!.healthy ? LG.navy : LG.negative,
                    ),
                  ),
                ),
              ]),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                  ),
                  onPressed: _testing || _saving ? null : _testHealth,
                  icon: _testing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_rounded, size: 16),
                  label: Text(_testing ? 'Testing…' : 'Test connection'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                  ),
                  onPressed: _saving || _testing ? null : _saveUrl,
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: Text(_saving
                      ? 'Saving…'
                      : (currentUri == null ? 'Connect server' : 'Update URL')),
                ),
                if (currentUri != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      foregroundColor: LG.negative,
                    ),
                    onPressed: _saving
                        ? null
                        : () {
                            _urlCtrl.clear();
                            _saveUrl();
                          },
                    child: const Text('Disconnect'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RemoteStatusCard extends StatelessWidget {
  final SyncService? sync;
  const _RemoteStatusCard({required this.sync});
  @override
  Widget build(BuildContext context) {
    final service = sync;
    if (service == null) {
      return const SoftCard(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(children: [
        InfoLabel(label: 'Cloud sync', value: 'Not connected'),
        Divider(),
        InfoLabel(label: 'Server account', value: 'Not configured'),
        Divider(),
        InfoLabel(label: 'Multi-device access', value: 'Not available'),
        Divider(),
        InfoLabel(label: 'Server-backed recovery', value: 'Not available'),
      ]));
    }
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: service.status,
      builder: (context, status, _) {
        final connected =
            status == SyncStatus.ready || status == SyncStatus.syncing;
        return SoftCard(
            child: Column(children: [
          InfoLabel(
              label: 'Cloud sync',
              value: describeSyncStatus(status),
              valueColor: connected ? LG.sage : null),
          InfoLabel(
              label: 'Server account',
              value: connected ? 'Configured' : 'Not configured'),
          InfoLabel(
              label: 'Multi-device access',
              value: connected ? 'Available' : 'Not available'),
          InfoLabel(
              label: 'Server-backed recovery',
              value: connected ? 'Available' : 'Not available'),
          if (service.lastError != null) ...[
            const Divider(),
            InfoLabel(
                label: 'Last sync error',
                value: service.lastError!,
                valueColor: LG.negative),
          ],
        ]));
      },
    );
  }
}

class _OnlineAccountCta extends StatefulWidget {
  final PortfolioStore store;
  const _OnlineAccountCta({required this.store});
  @override
  State<_OnlineAccountCta> createState() => _OnlineAccountCtaState();
}

class _OnlineAccountCtaState extends State<_OnlineAccountCta> {
  bool _signedIn = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_refreshSignedIn());
  }

  Future<void> _refreshSignedIn() async {
    final scope = OnlineScope.maybeOf(context);
    if (scope == null) return;
    final creds = await scope.credentials.load();
    if (mounted) setState(() => _signedIn = creds != null);
  }

  @override
  Widget build(BuildContext context) {
    final scope = OnlineScope.maybeOf(context);
    final remote = scope?.sync;
    if (remote == null || scope == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(children: [
        PrimaryCTA(
          label: _signedIn ? 'Switch online account' : 'Connect online account',
          showArrow: false,
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => OnlineAccountScreen(
                      sync: remote,
                      credentials: scope.credentials,
                    )));
            await _refreshSignedIn();
          },
        ),
        if (_signedIn) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => OnlinePrivacyScreen(
                        baseUri: remote.baseUri,
                        credentials: scope.credentials,
                        store: widget.store,
                      )));
              await _refreshSignedIn();
            },
            icon: const Icon(Icons.policy_outlined),
            label: const Text('Online privacy & data rights'),
          ),
        ],
      ]),
    );
  }
}

class _ResourceHydrateCta extends StatefulWidget {
  final PortfolioStore store;
  const _ResourceHydrateCta({required this.store});
  @override
  State<_ResourceHydrateCta> createState() => _ResourceHydrateCtaState();
}

class _ResourceHydrateCtaState extends State<_ResourceHydrateCta> {
  bool _busy = false;
  String? _status;

  Future<void> _syncEnvelope(RemoteSyncService remote) async {
    final controller = TextEditingController();
    String? passphrase;
    try {
      passphrase = await showDialog<String?>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sync encryption key envelope'),
          content: TextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Vault passphrase',
              helperText:
                  'Wraps or unwraps your cross-device sync key using /sync/envelope.',
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text),
                child: const Text('Continue')),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
    if (passphrase == null || passphrase.length < 8 || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'Checking server key envelope…';
    });
    try {
      final existing = await remote.getEnvelope();
      if (existing != null) {
        await widget.store.vault.importSyncEnvelope(
          existing.wrappedContentKey,
          passphrase,
          version: existing.version,
        );
        if (mounted) {
          setState(() => _status =
              'Imported shared sync key envelope (v${existing.version}).');
        }
      } else {
        final wrapped =
            await widget.store.vault.exportSyncEnvelope(passphrase);
        await remote.putEnvelope(
          wrappedContentKey: wrapped,
          version: widget.store.vault.metadata.envelopeVersion,
        );
        if (mounted) {
          setState(() => _status = 'Uploaded encrypted sync key envelope.');
        }
      }
    } catch (err) {
      if (mounted) setState(() => _status = 'Key envelope sync failed: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = OnlineScope.maybeOf(context);
    final remote = scope?.sync;
    if (remote == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          onPressed: _busy || remote.status.value == SyncStatus.syncing
              ? null
              : () async {
                  setState(() {
                    _busy = true;
                    _status = 'Sync running…';
                  });
                  try {
                    await widget.store.retryPendingAttachments();
                    await remote.sync(force: true);
                    if (mounted) setState(() => _status = 'Sync complete.');
                  } catch (err) {
                    if (mounted) setState(() => _status = 'Sync failed: $err');
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          icon: const Icon(Icons.sync),
          label: const Text('Sync now'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy || !widget.store.vault.hasPassphrase
              ? null
              : () => _syncEnvelope(remote),
          icon: const Icon(Icons.vpn_key_outlined),
          label: const Text('Sync key envelope'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy || !widget.store.isUnlocked
              ? null
              : () => _run(remote),
          icon: const Icon(Icons.cloud_download_outlined),
          label: Text(_busy ? 'Rehydrating…' : 'Rehydrate from server'),
        ),
        if (_status != null) ...[
          const SizedBox(height: 6),
          Text(_status!,
              style: const TextStyle(color: LG.muted, fontSize: 12)),
        ],
      ]),
    );
  }

  Future<void> _run(RemoteSyncService remote) async {
    final confirmed = await confirmActionSheet(
      context,
      title: 'Rehydrate from server?',
      consequence:
          'Pulls every record the server has on file for this account and merges it into the local portfolio under the vault content key. Existing local entries with the same id will be overwritten with the server copy.',
      confirmLabel: 'Rehydrate',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'Starting…';
    });
    try {
      final hydrator = ResourceHydrator(
        remote: remote,
        reducer: SyncReducer(widget.store,
            attachmentSyncer: widget.store.attachmentSyncer),
      );
      final result = await hydrator.hydrate(onProgress: (tick) {
        if (mounted) setState(() => _status = '${tick.kind}: +${tick.applied}');
      });
      if (mounted) {
        setState(() => _status =
            'Done: ${result.applied} applied, ${result.skipped} skipped');
      }
    } catch (err) {
      if (mounted) setState(() => _status = 'Rehydration failed: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Presents a clean Sign Out sheet offering either:
/// - **Sign out & lock**: revokes any online session and locks the local vault
///   / App Lock without erasing local data.
/// - **Sign out & reset database to 0**: signs out and erases every local
///   record, attachment, passphrase, and PIN so the app starts cleanly at 0.
Future<void> runSignOut(BuildContext context, PortfolioStore store) async {
  final scope = OnlineScope.maybeOf(context);
  final appLockScope = AppLockScope.scopeOf(context);
  final appLock = appLockScope?.notifier;
  final hasLock = (appLock?.isEnabled ?? false) || store.vault.hasPassphrase;

  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: LG.white,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sign out', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              hasLock
                  ? 'Sign out of online sync and lock this device, or reset the local database to 0.'
                  : 'Clear any online session or erase all local records to reset this database to 0.',
              style: const TextStyle(fontSize: 12.5, color: LG.muted),
            ),
            const SizedBox(height: 14),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.logout_rounded,
                  color: LG.navy, size: 20),
              title: Text(
                hasLock ? 'Sign out & lock app' : 'Sign out of online session',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                hasLock
                    ? 'Keeps your local portfolio safe and locks the screen immediately'
                    : 'Clears online credentials while keeping your local portfolio',
                style: const TextStyle(fontSize: 12, color: LG.muted),
              ),
              onTap: () => Navigator.pop(ctx, 'lock'),
            ),
            const Divider(),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_sweep_outlined,
                  color: LG.negative, size: 20),
              title: const Text(
                'Sign out & reset database to 0',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: LG.negative),
              ),
              subtitle: const Text(
                'Clears online session and erases all local records, attachments, PIN & encryption',
                style: TextStyle(fontSize: 12, color: LG.muted),
              ),
              onTap: () => Navigator.pop(ctx, 'reset'),
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'reset') {
    await runLocalReset(context, store);
    return;
  }

  // Sign out online session (if connected) and lock app/vault.
  if (scope != null) {
    await scope.credentials.clear();
    await scope.sync?.wipeLocalCredentials();
  }
  await store.outbox?.clear();

  if (appLockScope?.onLockNow != null && hasLock) {
    await appLockScope!.onLockNow!(reason: LockReason.manual);
  } else {
    appLock?.lock(reason: LockReason.manual);
    await store.lockVault();
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(hasLock
        ? 'Signed out and locked.'
        : 'Signed out of online session. Enable PIN or encryption in More to lock the app.'),
  ));
}

Future<void> runLocalReset(BuildContext context, PortfolioStore store) async {
  final confirmed = await confirmActionSheet(
    context,
    title: 'Reset database to 0?',
    consequence:
        'Signs out of any online session and permanently removes every asset, liability, transaction, expense, valuation, schedule, document record, encrypted attachment, vault passphrase, and App Lock PIN on this device. Your database will reset cleanly to UGX 0. This cannot be undone.',
    confirmLabel: 'Reset database to 0',
  );
  if (!confirmed || !context.mounted) return;
  final scope = OnlineScope.maybeOf(context);
  final appLock = AppLockScope.maybeOf(context);
  if (scope != null) {
    await scope.credentials.clear();
    await scope.sync?.wipeLocalCredentials();
  }
  await store.resetLocal();
  await appLock?.resetAll();
  if (!context.mounted) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text(
          'Database reset to 0 and signed out. Create a fresh portfolio or import a backup.')));
}
