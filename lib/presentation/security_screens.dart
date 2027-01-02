import 'package:flutter/material.dart';

import '../core/design.dart';
import '../data/biometric.dart';
import '../data/portfolio_store.dart';
import 'components.dart';
import 'online_scope.dart';
import 'widgets.dart';
import 'wealth_screens.dart';

/// First screen shown whenever the vault has a passphrase set and no key is
/// in memory. Gated by [AppRoot] so the rest of the UI never renders stale
/// cleartext from a previous session.
class UnlockScreen extends StatefulWidget {
  final PortfolioStore store;
  const UnlockScreen({super.key, required this.store});
  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final passphrase = TextEditingController();
  final form = GlobalKey<FormState>();
  final biometric = BiometricGateway();
  bool working = false;
  String? error;
  bool biometricAvailable = false;

  @override
  void initState() {
    super.initState();
    _checkBiometric();
  }

  Future<void> _checkBiometric() async {
    final available = await biometric.isAvailable();
    if (mounted) setState(() => biometricAvailable = available);
  }

  @override
  void dispose() {
    passphrase.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await widget.store.unlock(passphrase.text);
    } catch (e) {
      setState(() => error = 'Could not unlock: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _biometric() async {
    if (!widget.store.vault.hasBiometricStash) return;
    final ok = await biometric.authenticate('Unlock your portfolio');
    if (!ok) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await widget.store.unlockWithBiometrics();
    } catch (e) {
      setState(() => error = 'Biometric unlock failed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: LG.hPad, vertical: 30),
            child: Form(
              key: form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const BrandMark(height: 48),
                const SizedBox(height: 40),
                Text('Unlock your portfolio',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 10),
                const Text(
                    'Enter the passphrase you set when you turned on encryption on this device.',
                    style: TextStyle(color: LG.muted, height: 1.5)),
                const SizedBox(height: 28),
                FormFieldBlock(
                    title: 'Passphrase',
                    child: TextFormField(
                      controller: passphrase,
                      autofocus: true,
                      obscureText: true,
                      decoration: const InputDecoration(hintText: '••••••••'),
                      validator: (v) => (v == null || v.length < 8)
                          ? 'At least 8 characters'
                          : null,
                    )),
                if (error != null)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(error!,
                          style: const TextStyle(color: LG.negative, fontSize: 12))),
                ElevatedButton(
                    onPressed: working ? null : _submit,
                    child: Text(working ? 'Checking…' : 'Unlock')),
                if (biometricAvailable &&
                    widget.store.vault.hasBiometricStash) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                      onPressed: working ? null : _biometric,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Use biometrics')),
                ],
                const SizedBox(height: 24),
                const Text(
                    'Lost your passphrase? Encrypted local data cannot be decrypted without it. You can redeem a Shamir recovery share if online recovery was set up, or reset this device to restore from a backup.',
                    style: TextStyle(fontSize: 12, color: LG.muted, height: 1.5)),
                const SizedBox(height: 12),
                if (OnlineScope.maybeOf(context)?.sync != null)
                  OutlinedButton.icon(
                    onPressed: working ? null : _redeemShamirShare,
                    icon: const Icon(Icons.key_outlined, size: 18),
                    label: const Text('Recover with Shamir share'),
                  ),
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: working ? null : _resetDevice,
                    child: const Text('Reset local portfolio',
                        style: TextStyle(color: LG.negative)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  Future<void> _redeemShamirShare() async {
    final remote = OnlineScope.maybeOf(context)?.sync;
    if (remote == null) return;
    final shareCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final input = await showDialog<(String, String)>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Redeem recovery share'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter your printed Shamir recovery share and your online account password to reconstruct your recovery wrap key.',
                style: TextStyle(fontSize: 12.5, color: LG.muted),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: shareCtrl,
                decoration: const InputDecoration(
                  labelText: 'Printable recovery share',
                  hintText: '1:...',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Account password',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              c,
              (shareCtrl.text.trim(), passCtrl.text),
            ),
            child: const Text('Redeem'),
          ),
        ],
      ),
    );
    shareCtrl.dispose();
    passCtrl.dispose();
    if (input == null || input.$1.isEmpty || input.$2.isEmpty || !mounted) {
      return;
    }
    setState(() {
      working = true;
      error = null;
    });
    try {
      final wrapKey = await remote.redeemRecovery(
        printableShare: input.$1,
        password: input.$2,
      );
      if (!mounted) return;
      if (wrapKey.isEmpty) {
        setState(() => error = 'Could not reconstruct recovery key.');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Recovery share verified and wrap key reconstructed. Reset this device and sign in to re-hydrate your portfolio.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Recovery failed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _resetDevice() async {
    final confirmed = await confirmActionSheet(
      context,
      title: 'Reset this device?',
      consequence:
          'Permanently erases the encrypted local portfolio, passphrase, and cached attachments on this device so you can start fresh or import a JSON backup.',
      confirmLabel: 'Reset local portfolio',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await widget.store.resetLocal();
    } catch (e) {
      if (mounted) setState(() => error = 'Reset failed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }
}

class EncryptionSetupScreen extends StatefulWidget {
  final PortfolioStore store;
  const EncryptionSetupScreen({super.key, required this.store});
  @override
  State<EncryptionSetupScreen> createState() => _EncryptionSetupScreenState();
}

class _EncryptionSetupScreenState extends State<EncryptionSetupScreen> {
  final passphrase = TextEditingController();
  final biometricPassphrase = TextEditingController();
  final confirm = TextEditingController();
  final newPassphrase = TextEditingController();
  final confirmNewPassphrase = TextEditingController();
  final form = GlobalKey<FormState>();
  final biometric = BiometricGateway();
  bool working = false;
  bool biometricAvailable = false;
  String? message;
  bool messageIsError = false;

  @override
  void initState() {
    super.initState();
    biometric.isAvailable().then((v) {
      if (mounted) setState(() => biometricAvailable = v);
    });
  }

  @override
  void dispose() {
    passphrase.dispose();
    biometricPassphrase.dispose();
    confirm.dispose();
    newPassphrase.dispose();
    confirmNewPassphrase.dispose();
    super.dispose();
  }

  Future<void> _changePassphrase() async {
    if (passphrase.text.length < 8 || newPassphrase.text.length < 8) {
      setState(() {
        message = 'Both passphrases must be at least 8 characters';
        messageIsError = true;
      });
      return;
    }
    if (newPassphrase.text != confirmNewPassphrase.text) {
      setState(() {
        message = 'New passphrases do not match';
        messageIsError = true;
      });
      return;
    }
    setState(() {
      working = true;
      message = null;
      messageIsError = false;
    });
    try {
      final nextPass = newPassphrase.text;
      await widget.store.changePassphrase(
        currentPassphrase: passphrase.text,
        newPassphrase: nextPass,
      );
      if (mounted) {
        final remote = OnlineScope.maybeOf(context)?.sync;
        if (remote != null) {
          try {
            final wrapped =
                await widget.store.vault.exportSyncEnvelope(nextPass);
            await remote.putEnvelope(
              wrappedContentKey: wrapped,
              version: widget.store.vault.metadata.envelopeVersion,
            );
          } catch (_) {}
        }
      }
      passphrase.clear();
      newPassphrase.clear();
      confirmNewPassphrase.clear();
      if (mounted) {
        setState(() {
          message = 'Passphrase updated and attachments re-encrypted';
          messageIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          message = 'Could not change passphrase: $e';
          messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _enable() async {
    if (!form.currentState!.validate()) return;
    if (passphrase.text != confirm.text) {
      setState(() {
        message = 'Passphrases do not match';
        messageIsError = true;
      });
      return;
    }
    setState(() {
      working = true;
      message = null;
      messageIsError = false;
    });
    try {
      final chosenPass = passphrase.text;
      await widget.store.enablePassphrase(chosenPass);
      await widget.store.backfillAllRecordsToOutbox();
      if (mounted) {
        final remote = OnlineScope.maybeOf(context)?.sync;
        if (remote != null) {
          try {
            final wrapped =
                await widget.store.vault.exportSyncEnvelope(chosenPass);
            await remote.putEnvelope(
              wrappedContentKey: wrapped,
              version: widget.store.vault.metadata.envelopeVersion,
            );
          } catch (_) {}
        }
      }
      passphrase.clear();
      confirm.clear();
      if (mounted) {
        setState(() {
          message = 'Encryption enabled';
          messageIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          message = 'Could not enable: $e';
          messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _disable() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Remove encryption?'),
                content: const Text(
                    'Your portfolio will be written back to this device as unprotected JSON until you re-enable a passphrase.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: LG.negative),
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Remove'))
                ]));
    if (ok != true || !mounted) return;
    setState(() {
      working = true;
      message = null;
      messageIsError = false;
    });
    try {
      await widget.store.disablePassphrase();
      if (mounted) {
        setState(() {
          message = 'Encryption removed';
          messageIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          message = 'Could not remove encryption: $e';
          messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _linkBiometric() async {
    if (biometricPassphrase.text.length < 8) {
      setState(() {
        message = 'Enter your current passphrase above first';
        messageIsError = true;
      });
      return;
    }
    final gated = await biometric.authenticate(
        'Link this device\'s biometrics to your passphrase');
    if (!gated) return;
    setState(() {
      working = true;
      message = null;
      messageIsError = false;
    });
    try {
      await widget.store.vault.enableBiometricStash(biometricPassphrase.text);
      biometricPassphrase.clear();
      if (mounted) {
        setState(() {
          message = 'Biometrics linked';
          messageIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          message = 'Could not link biometrics: $e';
          messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final hasPassphrase = widget.store.vault.hasPassphrase;
        return WealthPage(
            title: 'Encryption',
            subtitle:
                'Lock this device\'s copy of your portfolio behind a passphrase and optional biometrics.',
            children: [
              SoftCard(
                  child: Row(children: [
                    Icon(hasPassphrase ? Icons.lock_outline : Icons.lock_open_outlined,
                        color: hasPassphrase ? LG.navy : LG.muted, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(
                            hasPassphrase
                                ? 'AES-GCM 256 enabled'
                                : 'Unencrypted (cleartext)',
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 13.5))),
                    InfoHint(
                      title: 'Device encryption',
                      message: hasPassphrase
                          ? 'Your portfolio and attachments are AES-GCM 256 encrypted on this device under a passphrase-derived key.'
                          : 'Your portfolio is currently stored in cleartext on this device. Enable a passphrase to encrypt local storage.',
                    ),
                  ])),
              const SizedBox(height: 24),
              if (!hasPassphrase) ...[
                Form(
                    key: form,
                    child: Column(children: [
                      FormFieldBlock(
                          title: 'Choose a passphrase',
                          help:
                              'At least 8 characters. There is no recovery.',
                          child: TextFormField(
                              controller: passphrase,
                              obscureText: true,
                              validator: (v) => (v == null || v.length < 8)
                                  ? 'At least 8 characters'
                                  : null)),
                      FormFieldBlock(
                          title: 'Confirm passphrase',
                          child: TextFormField(
                              controller: confirm,
                              obscureText: true,
                              validator: (v) => (v == null || v.length < 8)
                                  ? 'At least 8 characters'
                                  : null)),
                      ElevatedButton(
                          onPressed: working ? null : _enable,
                          child: Text(
                              working ? 'Encrypting…' : 'Enable encryption')),
                    ])),
              ] else ...[
                if (biometricAvailable) ...[
                  FormFieldBlock(
                      title: 'Link biometrics (optional)',
                      help:
                          'Verify your passphrase once more to allow biometrics to unlock the vault on this device.',
                      child: TextFormField(
                          controller: biometricPassphrase,
                          obscureText: true,
                          decoration:
                              const InputDecoration(hintText: 'Current passphrase'))),
                  OutlinedButton.icon(
                      onPressed: working ? null : _linkBiometric,
                      icon: const Icon(Icons.fingerprint),
                      label: Text(widget.store.vault.hasBiometricStash
                          ? 'Re-link biometrics'
                          : 'Link biometrics')),
                  if (widget.store.vault.hasBiometricStash)
                    Center(
                      child: TextButton(
                          onPressed: working
                              ? null
                              : () => widget.store.vault.clearBiometricStash(),
                          child: const Text('Remove biometric link',
                              style: TextStyle(color: LG.negative))),
                    ),
                ],
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: working
                      ? null
                      : () async {
                          await widget.store.lockVault();
                        },
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Lock vault now'),
                ),
                const SizedBox(height: 20),
                const SectionTitle('Change passphrase'),
                FormFieldBlock(
                  title: 'Current passphrase',
                  child: TextFormField(
                    controller: passphrase,
                    obscureText: true,
                    decoration: const InputDecoration(hintText: 'Current passphrase'),
                  ),
                ),
                FormFieldBlock(
                  title: 'New passphrase',
                  help: 'Re-encrypts your portfolio and all attachments in place.',
                  child: TextFormField(
                    controller: newPassphrase,
                    obscureText: true,
                    decoration: const InputDecoration(hintText: 'At least 8 characters'),
                  ),
                ),
                FormFieldBlock(
                  title: 'Confirm new passphrase',
                  child: TextFormField(
                    controller: confirmNewPassphrase,
                    obscureText: true,
                  ),
                ),
                OutlinedButton(
                  onPressed: working ? null : _changePassphrase,
                  child: Text(working ? 'Updating…' : 'Update passphrase'),
                ),
                const SizedBox(height: 10),
                Center(
                  child: TextButton(
                      onPressed: working ? null : _disable,
                      child: const Text('Remove passphrase',
                          style: TextStyle(color: LG.negative))),
                ),
              ],
              if (message != null) ...[
                const SizedBox(height: 14),
                Text(
                  message!,
                  style: TextStyle(
                    color: messageIsError ? LG.negative : LG.sage,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              const Text(
                  'Only this device holds the encrypted portfolio. There is no cloud key recovery. Keep an unencrypted JSON export in a safe place or a trusted physical backup.',
                  style: TextStyle(color: LG.muted, fontSize: 12, height: 1.5)),
            ]);
      });
}
