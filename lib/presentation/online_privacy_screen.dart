import 'dart:async';

import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/crypto.dart';
import '../core/design.dart';
import '../data/credentials_store.dart';
import '../data/portfolio_store.dart';
import '../data/remote_sync.dart';
import 'components.dart';
import 'online_scope.dart';
import 'sessions_screen.dart';
import 'totp_enrol_screen.dart';
import 'widgets.dart';

/// Lets a signed-in user exercise Uganda DPPA 2019 data-subject rights,
/// manage TOTP, sessions, Shamir recovery shares, sign out, or erase their
/// online account. All authenticated requests flow through [RemoteSyncService]
/// so expired access tokens refresh transparently on HTTP 401.
class OnlinePrivacyScreen extends StatefulWidget {
  final Uri baseUri;
  final CredentialsStore credentials;
  final PortfolioStore? store;
  const OnlinePrivacyScreen({
    super.key,
    required this.baseUri,
    required this.credentials,
    this.store,
  });
  @override
  State<OnlinePrivacyScreen> createState() => _OnlinePrivacyScreenState();
}

class _OnlinePrivacyScreenState extends State<OnlinePrivacyScreen> {
  RemoteSyncService? _ownedSync;
  Map<String, dynamic>? _profile;
  String? _error;
  bool _loading = true;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _ownedSync?.close();
    super.dispose();
  }

  RemoteSyncService _remote(BuildContext context) {
    final scoped = OnlineScope.maybeOf(context)?.sync;
    if (scoped != null) return scoped;
    return _ownedSync ??= RemoteSyncService(
      baseUri: widget.baseUri,
      credentialsLoader: widget.credentials.load,
      credentialsSaver: widget.credentials.save,
      outboxLoader: () async => const [],
      pullHandler: (_) async {},
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _remote(context).fetchMe();
      if (!mounted) return;
      setState(() => _profile = profile);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _export() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final body = await _remote(context).exportMe();
      try {
        final dir = await getTemporaryDirectory();
        final file = File(
            '${dir.path}/lonyogang-dsar-export-${DateTime.now().millisecondsSinceEpoch}.json');
        await file.writeAsString(body, flush: true);
        await Share.shareXFiles(
          [
            XFile(file.path,
                mimeType: 'application/json',
                name: 'lonyogang-account-export.json')
          ],
          subject: 'LonyoGang Heritage — Account Data Export (DPPA 2019)',
        );
      } catch (_) {
        await Clipboard.setData(ClipboardData(text: body));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'DSAR export copied to clipboard. Save it somewhere safe before wiping the device.')));
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _signOut() async {
    final confirmed = await confirmActionSheet(
      context,
      title: 'Sign out of online account?',
      consequence:
          'Clears online session tokens and pending sync queue from this device and pauses cloud sync. Your local portfolio stays intact on this device.',
      confirmLabel: 'Sign out',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final remote = _remote(context);
      await widget.store?.outbox?.clear();
      await widget.credentials.clear();
      await remote.wipeLocalCredentials();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signed out of online sync.')));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _enrollRecovery() async {
    final password = await _promptPassword();
    if (password == null || password.isEmpty || !mounted) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final remote = _remote(context);
      final shares = await remote.enrollRecovery(password: password);
      // If a vault content key is active, wrap it under the Shamir wrapKey
      // and store the recovery envelope so redemption restores vault access.
      final contentKey = widget.store?.vault.contentKey;
      if (contentKey != null && shares.wrapKey.length == 32) {
        final rawContent = await contentKey.extractBytes();
        final recoveryWrapped = await VaultCrypto.encryptBytes(
          rawContent,
          SecretKey(shares.wrapKey),
        );
        await remote.putRecoveryEnvelope(recoveryWrapped);
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save your printable recovery share'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Store this printable Shamir share offline (e.g. printed in a safe). Combined with the server share after password re-auth, it reconstructs your vault wrap key.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  shares.printableShare,
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(
                    ClipboardData(text: shares.printableShare));
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Copy share'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _erase() async {
    final password = await _promptPassword();
    if (password == null || password.isEmpty || !mounted) return;
    final confirmed = await confirmActionSheet(
      context,
      title: 'Erase online account?',
      consequence:
          'The server account is tombstoned and every encrypted event, resource, attachment, vault envelope and session is deleted. Your local vault remains on this device until you reset it from Settings. This cannot be undone.',
      confirmLabel: 'Erase account',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final remote = _remote(context);
      await remote.eraseMe(password: password);
      await widget.credentials.clear();
      await remote.wipeLocalCredentials();
      try {
        await widget.store?.outbox?.clear();
      } catch (_) {}
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Online account erased. Credentials and queued sync events cleared.')));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _editDisplayName(RemoteSyncService remote) async {
    final current = _profile?['displayName']?.toString() ?? '';
    final value = await _promptText(
      title: 'Display name',
      initial: current,
      hint: 'How your account is labelled',
    );
    if (value == null || !mounted) return;
    setState(() => _working = true);
    try {
      await remote.patchMe(displayName: value);
      await widget.store?.setOwner(value);
      await _load();
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _editPhone(RemoteSyncService remote) async {
    final current = _profile?['phone']?.toString() ?? '';
    final value = await _promptText(
      title: 'Phone number',
      initial: current,
      hint: '+256 700 123 456',
    );
    if (value == null || !mounted) return;
    setState(() => _working = true);
    try {
      await remote.patchMe(phone: value);
      await _load();
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<String?> _promptText({
    required String title,
    required String initial,
    required String hint,
  }) async {
    final controller = TextEditingController(text: initial);
    try {
      return await showDialog<String?>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(hintText: hint),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
                child: const Text('Save')),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<String?> _promptPassword() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String?>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm with your online password'),
          content: TextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Password'),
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
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remote(context);
    return AppPage(
      appBar: const AppHeader(),
      children: [
        Text('Online privacy',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 10),
        const Text(
          'Exercise your Uganda DPPA 2019 data-subject rights. All calls go through your authenticated session; the server keeps a Merkle-chained audit entry for every action.',
          style: TextStyle(color: LG.muted, fontSize: 14, height: 1.5),
        ),
        const SizedBox(height: 22),
        if (_loading)
          const LoadingState(message: 'Fetching profile')
        else if (_profile != null)
          SoftCard(
            child: Column(children: [
              InfoLabel(label: 'Email', value: '${_profile!['email']}'),
              InfoLabel(
                  label: 'Phone',
                  value: _profile!['phone']?.toString() ?? '—'),
              InfoLabel(
                  label: 'Display name',
                  value: _profile!['displayName']?.toString() ?? '—'),
              InfoLabel(
                  label: 'Status',
                  value: '${_profile!['status']}',
                  valueColor: _profile!['status'] == 'active'
                      ? LG.sage
                      : LG.negative),
              InfoLabel(
                  label: 'Verified',
                  value: _profile!['verifiedAt']?.toString() ?? 'Pending'),
              InfoLabel(
                  label: 'Marketing consent',
                  value: _profile!['marketingConsentAt']?.toString() ??
                      'Not granted'),
            ]),
          )
        else if (_error != null)
          ErrorState(
            message: _error!,
            onRetry: _load,
          ),
        const SizedBox(height: 20),
        if (_profile != null) ...[
          OutlinedButton.icon(
            onPressed: _working ? null : () => _editDisplayName(remote),
            icon: const Icon(Icons.badge_outlined),
            label: const Text('Edit display name'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _working ? null : () => _editPhone(remote),
            icon: const Icon(Icons.phone_outlined),
            label: const Text('Update phone number'),
          ),
          const SizedBox(height: 10),
          SoftCard(
            child: Row(children: [
              const Icon(Icons.campaign_outlined, color: LG.sage),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Marketing updates (occasional emails about new features)',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              Switch(
                value: _profile!['marketingConsentAt'] != null,
                onChanged: _working
                    ? null
                    : (v) async {
                        setState(() => _working = true);
                        try {
                          await remote.patchMe(marketingConsent: v);
                          await _load();
                        } catch (err) {
                          if (mounted) setState(() => _error = '$err');
                        } finally {
                          if (mounted) setState(() => _working = false);
                        }
                      },
              ),
            ]),
          ),
          const SizedBox(height: 10),
        ],
        PrimaryCTA(
          label: _working ? 'Working…' : 'Download DSAR export',
          loading: _working,
          showArrow: false,
          onPressed: _profile == null ? null : _export,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _profile == null || _working
              ? null
              : () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => TotpEnrolScreen(
                            baseUri: widget.baseUri,
                            credentials: widget.credentials,
                          )));
                },
          icon: const Icon(Icons.shield_outlined),
          label: const Text('Enrol TOTP second factor'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _profile == null || _working ? null : _enrollRecovery,
          icon: const Icon(Icons.key_outlined),
          label: const Text('Generate Shamir recovery sheet'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _profile == null || _working
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SessionsScreen(sync: remote))),
          icon: const Icon(Icons.devices_other),
          label: const Text('Active sessions'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _working ? null : _signOut,
          icon: const Icon(Icons.logout),
          label: const Text('Sign out on this device'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _profile == null || _working ? null : _erase,
          icon: const Icon(Icons.delete_forever, color: LG.negative),
          label: const Text('Erase online account',
              style: TextStyle(color: LG.negative)),
        ),
        const SizedBox(height: 18),
        const SecurityNotice(
          title: 'Keep a copy',
          message:
              'The DSAR export is handed to the clipboard as JSON. Paste it into a safe place before you erase the account or reset the device.',
          icon: Icons.copy_outlined,
        ),
      ],
    );
  }
}
