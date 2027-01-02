import 'dart:async';

import 'package:flutter/material.dart';

import '../core/design.dart';
import '../data/portfolio_store.dart';
import '../data/remote_sync.dart';
import '../domain/models.dart';
import 'components.dart';
import 'widgets.dart';

/// Bank aggregation hub: lists registered providers, lets signed-in users
/// link/sync/revoke read-only connections, and approves pending imported
/// bank transactions into the local append-only [PortfolioStore] ledger.
class BankProvidersScreen extends StatefulWidget {
  final RemoteSyncService sync;
  final PortfolioStore? store;
  const BankProvidersScreen({super.key, required this.sync, this.store});
  @override
  State<BankProvidersScreen> createState() => _BankProvidersScreenState();
}

class _BankProvidersScreenState extends State<BankProvidersScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<String> _providers = const [];
  List<Map<String, dynamic>> _connections = const [];
  List<Map<String, dynamic>> _pendingImports = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final providers = await widget.sync.listBankProviders();
      List<Map<String, dynamic>> connections = const [];
      List<Map<String, dynamic>> pending = const [];
      try {
        connections = await widget.sync.listBankConnections();
        pending = await widget.sync.listPendingBankImports();
      } catch (_) {
        // Unauthenticated users can still inspect available providers.
      }
      if (!mounted) return;
      setState(() {
        _providers = providers;
        _connections = connections;
        _pendingImports = pending;
      });
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _linkProvider(String provider) async {
    final accountCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    bool? submitted;
    try {
      submitted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Link ${_pretty(provider)}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: accountCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Provider account / MSISDN',
                    hintText: 'e.g. ACC-001 or +25677...',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokenCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'OAuth bearer token (optional for mock)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Display label (optional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Link'),
            ),
          ],
        ),
      );
      if (submitted != true || accountCtrl.text.trim().isEmpty || !mounted) {
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      await widget.sync.linkBankConnection(
        provider: provider,
        providerAccountId: accountCtrl.text.trim(),
        providerToken: tokenCtrl.text.trim(),
        displayLabel: labelCtrl.text.trim(),
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Linked ${_pretty(provider)}.')),
        );
      }
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      accountCtrl.dispose();
      tokenCtrl.dispose();
      labelCtrl.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncConnection(String connectionId) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final imported = await widget.sync.syncBankConnection(connectionId);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pulled $imported new transaction(s) for review.')),
        );
      }
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeConnection(String connectionId) async {
    final ok = await confirmActionSheet(
      context,
      title: 'Revoke bank connection?',
      consequence:
          'Stops future pulls from this provider. Previously approved ledger transactions stay intact.',
      confirmLabel: 'Revoke',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.sync.revokeBankConnection(connectionId);
      await _load();
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approveImport(Map<String, dynamic> item) async {
    final store = widget.store;
    if (store == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rawAmount = (item['amountUgx'] as num?)?.toInt() ?? 0;
      final eventId = makeId();
      final occurred = DateTime.tryParse(item['occurredAt']?.toString() ?? '') ??
          DateTime.now();
      await store.postEvent(LedgerEvent(
        id: eventId,
        description: (item['description']?.toString().trim().isNotEmpty == true)
            ? item['description'].toString().trim()
            : 'Bank import (${item['provider'] ?? 'bank'})',
        kind: rawAmount >= 0 ? EventKind.contribution : EventKind.expense,
        amountUgx: rawAmount.abs(),
        occurredAt: occurred,
        notes: 'Imported from ${item['provider'] ?? 'bank'}',
      ));
      await widget.sync.markBankImportDone(item['id'].toString(), eventId);
      await _load();
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
        appBar: const AppHeader(),
        children: [
          Text('Bank aggregation',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 10),
          const Text(
            'Link read-only bank or mobile money feeds via the backend. Pulled transactions wait for your explicit review before entering your portfolio ledger.',
            style: TextStyle(color: LG.muted, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 20),
          if (_loading)
            const LoadingState(message: 'Fetching providers')
          else if (_error != null)
            ErrorState(message: _error!, onRetry: _load)
          else ...[
            if (_connections.isNotEmpty) ...[
              const SectionTitle('Linked connections'),
              ..._connections.map((c) {
                final status = c['status']?.toString() ?? 'linked';
                final id = c['id'].toString();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(
                              c['displayLabel']?.toString() ??
                                  _pretty(c['provider']?.toString() ?? ''),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          StatusChip(
                            label: status,
                            tone: status == 'linked'
                                ? StatusTone.positive
                                : StatusTone.warn,
                          ),
                        ]),
                        const SizedBox(height: 8),
                        Row(children: [
                          if (status == 'linked')
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                              ),
                              onPressed:
                                  _busy ? null : () => _syncConnection(id),
                              icon: const Icon(Icons.sync, size: 16),
                              label: const Text('Pull'),
                            ),
                          if (status == 'linked' && status != 'revoked')
                            const SizedBox(width: 8),
                          if (status != 'revoked')
                            TextButton(
                              onPressed:
                                  _busy ? null : () => _revokeConnection(id),
                              child: const Text('Revoke',
                                  style: TextStyle(color: LG.negative)),
                            ),
                        ]),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 12),
            ],
            if (_pendingImports.isNotEmpty) ...[
              const SectionTitle('Pending imports for review'),
              ..._pendingImports.map((item) {
                final amt = (item['amountUgx'] as num?)?.toInt() ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SoftCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['description']?.toString() ?? 'Transaction',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${item['provider']} · ${LG.money(amt.abs())}',
                              style: const TextStyle(
                                  color: LG.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (widget.store != null) ...[
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final id = item['id']?.toString();
                                  setState(() => _busy = true);
                                  try {
                                    if (id != null && id.isNotEmpty) {
                                      await widget.sync.dismissBankImport(id);
                                    }
                                    if (mounted) {
                                      setState(
                                          () => _pendingImports.remove(item));
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      setState(() => _error = '$e');
                                    }
                                  } finally {
                                    if (mounted) setState(() => _busy = false);
                                  }
                                },
                          child: const Text('Dismiss',
                              style: TextStyle(color: LG.muted)),
                        ),
                        TextButton(
                          onPressed:
                              _busy ? null : () => _approveImport(item),
                          child: const Text('Approve'),
                        ),
                      ],
                    ]),
                  ),
                );
              }),
              const SizedBox(height: 12),
            ],
            const SectionTitle('Available providers'),
            if (_providers.isEmpty)
              const AppEmptyState(
                title: 'No providers configured',
                detail:
                    'This deployment has no bank aggregation adapters registered. Only manual entries are available.',
                icon: Icons.account_balance_outlined,
              )
            else
              ..._providers.map((p) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      child: Row(children: [
                        const Icon(Icons.account_balance, color: LG.sage),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_pretty(p),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              const Text(
                                  'Read-only mandate; credentials stay KMS-sealed on the server.',
                                  style: TextStyle(
                                      color: LG.muted, fontSize: 12)),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _busy ? null : () => _linkProvider(p),
                          child: const Text('Link'),
                        ),
                      ]),
                    ),
                  )),
          ],
        ],
      );

  static String _pretty(String code) {
    switch (code) {
      case 'mock':
        return 'Mock (test fixtures)';
      case 'stanbic':
        return 'Stanbic Bank Uganda Partner API';
      case 'mtn_momo':
        return 'MTN Mobile Money Collections';
      default:
        return code;
    }
  }
}
