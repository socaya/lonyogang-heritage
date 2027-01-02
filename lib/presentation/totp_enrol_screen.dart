import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../core/design.dart';
import '../data/credentials_store.dart';
import '../data/remote_sync.dart';
import 'components.dart';
import 'online_scope.dart';
import 'widgets.dart';

/// Two-step TOTP enrolment screen: generates a Base32 seed via
/// `POST /identity/totp`, then requires the user to verify a live 6-digit
/// code via `POST /identity/totp/confirm` before activating 2FA. Also
/// supports disabling TOTP with a current code via `DELETE /identity/totp`.
class TotpEnrolScreen extends StatefulWidget {
  final Uri baseUri;
  final CredentialsStore credentials;
  const TotpEnrolScreen({
    super.key,
    required this.baseUri,
    required this.credentials,
  });
  @override
  State<TotpEnrolScreen> createState() => _TotpEnrolScreenState();
}

class _TotpEnrolScreenState extends State<TotpEnrolScreen> {
  RemoteSyncService? _ownedSync;
  final _confirmCode = TextEditingController();
  String? _secret;
  String? _otpauthUrl;
  bool _confirmed = false;
  String? _error;
  bool _working = false;

  @override
  void dispose() {
    _confirmCode.dispose();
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

  Future<void> _enrol() async {
    setState(() {
      _working = true;
      _error = null;
      _confirmed = false;
    });
    try {
      final res = await _remote(context).enrollTotp();
      if (!mounted) return;
      setState(() {
        _secret = res.secret;
        _otpauthUrl = res.otpauthUrl;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _confirm() async {
    final code = _confirmCode.text.trim();
    if (code.length < 6) {
      setState(() => _error = 'Enter the 6-digit code from your authenticator app.');
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _remote(context).confirmTotp(code);
      if (!mounted) return;
      setState(() => _confirmed = true);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('TOTP second factor is now active.')));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$label copied to clipboard')));
  }

  @override
  Widget build(BuildContext context) => AppPage(
        appBar: const AppHeader(),
        children: [
          Text('Enrol a TOTP second factor',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 10),
          const Text(
            'Set up a time-based one-time passcode (TOTP) so sign-in requires both your password and a 6-digit code. TOTP is only activated after you verify a live code below.',
            style: TextStyle(color: LG.muted, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 22),
          if (_secret == null)
            PrimaryCTA(
              label: _working ? 'Generating…' : 'Generate TOTP seed',
              loading: _working,
              showArrow: false,
              onPressed: _enrol,
            )
          else ...[
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text('SCAN WITH AUTHENTICATOR APP',
                      style: LG.eyebrow(color: LG.sage)),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: LG.white,
                      border: Border.all(color: LG.line, width: 1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: _QrCodeBox(data: _otpauthUrl!, size: 176),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SoftCard(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('BASE32 SEED',
                    style: TextStyle(
                        color: LG.sage,
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                SelectableText(_secret!,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.3)),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                    onPressed: () => _copy('Seed', _secret!),
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('Copy seed')),
              ]),
            ),
            const SizedBox(height: 12),
            SoftCard(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('OTPAUTH URL',
                    style: TextStyle(
                        color: LG.sage,
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                SelectableText(_otpauthUrl!,
                    style: const TextStyle(fontSize: 12, color: LG.muted)),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                    onPressed: () => _copy('otpauth URL', _otpauthUrl!),
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('Copy otpauth URL')),
              ]),
            ),
            const SizedBox(height: 16),
            if (!_confirmed) ...[
              FormFieldBlock(
                title: 'Verify setup with a live code',
                help:
                    'Add the seed to your authenticator app, then enter the 6-digit code it generates to activate 2FA.',
                child: TextField(
                  controller: _confirmCode,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8),
                  ],
                  decoration: const InputDecoration(hintText: '6-digit code'),
                ),
              ),
              PrimaryCTA(
                label: _working ? 'Confirming…' : 'Confirm & activate TOTP',
                loading: _working,
                showArrow: false,
                onPressed: _confirm,
              ),
            ] else ...[
              const SecurityNotice(
                title: 'TOTP active',
                message:
                    'Your authenticator app is verified and active. Next sign-in will require a 6-digit code.',
                icon: Icons.verified_user_outlined,
              ),
              const SizedBox(height: 14),
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done', style: TextStyle(color: LG.muted))),
            ],
          ],
          const SizedBox(height: 22),
          const Divider(),
          const SizedBox(height: 10),
          Text('Remove TOTP', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text(
            'If you still hold the authenticator app, you can remove the second factor. The server requires a current code so a stolen session cannot disable it.',
            style: TextStyle(color: LG.muted, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _working ? null : _disable,
            icon: const Icon(Icons.remove_moderator_outlined),
            label: const Text('Remove TOTP…'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!,
                style: const TextStyle(color: LG.negative, fontSize: 12)),
          ],
        ],
      );

  Future<void> _disable() async {
    final code = await _promptCode();
    if (code == null || code.isEmpty || !mounted) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _remote(context).disableTotp(code);
      if (!mounted) return;
      setState(() {
        _secret = null;
        _otpauthUrl = null;
        _confirmed = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('TOTP removed. Sign-in no longer requires a code.')));
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<String?> _promptCode() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String?>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Current TOTP code'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: '6-digit code'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
                child: const Text('Remove')),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }
}

class _QrCodeBox extends StatelessWidget {
  final String data;
  final double size;
  const _QrCodeBox({required this.data, this.size = 176});

  @override
  Widget build(BuildContext context) {
    final code = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(code);
    return CustomPaint(
      size: Size.square(size),
      painter: _QrPainter(qrImage),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage qrImage;
  const _QrPainter(this.qrImage);

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;
    final cell = size.width / count;
    final paint = Paint()..color = LG.navy;
    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (qrImage.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell + 0.25, cell + 0.25),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}
