import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/ocr_service.dart';
import '../data/portfolio_store.dart';
import '../domain/models.dart';
import 'components.dart';
import 'widgets.dart';

/// Compact, equal-height 3-tile monochrome action bar for attaching or
/// scanning files (`Scan` / `Gallery` / `File`). Replaces cramped horizontal
/// `OutlinedButton.icon` rows that broke labels like "Gallery" mid-word on
/// 360–390dp phone screens.
class AttachActionBar extends StatelessWidget {
  final bool busy;
  final VoidCallback onScan;
  final VoidCallback onGallery;
  final VoidCallback onFile;
  final String scanLabel;

  const AttachActionBar({
    super.key,
    required this.busy,
    required this.onScan,
    required this.onGallery,
    required this.onFile,
    this.scanLabel = 'Scan',
  });

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: _AttachActionTile(
            icon: Icons.document_scanner_outlined,
            label: scanLabel,
            disabled: busy,
            onTap: onScan,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _AttachActionTile(
            icon: Icons.photo_library_outlined,
            label: 'Gallery',
            disabled: busy,
            onTap: onGallery,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _AttachActionTile(
            icon: Icons.attach_file_rounded,
            label: 'File',
            disabled: busy,
            onTap: onFile,
          ),
        ),
      ]);
}

class _AttachActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool disabled;
  final VoidCallback onTap;

  const _AttachActionTile({
    required this.icon,
    required this.label,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => SoftCard(
        onTap: disabled ? null : onTap,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
        child: Opacity(
          opacity: disabled ? 0.45 : 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: LG.navy),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: LG.navy,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

/// Decrypts an encrypted [AttachmentRef] and opens it: images render inside an
/// in-app pinch-to-zoom viewer with Share & external-viewer controls, while
/// PDFs and other documents open via [OpenFilex] with explicit result handling.
Future<void> previewEncryptedAttachment(
  BuildContext context, {
  required PortfolioStore store,
  required AttachmentRef ref,
}) async {
  final bytes = await store.attachments.read(
    ref,
    key: store.attachmentKey,
    fallbackKey: store.vault.activeKey,
  );
  if (!context.mounted) return;
  if (ref.mimeType.startsWith('image/')) {
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => Dialog.fullscreen(
        backgroundColor: LG.navy,
        child: Scaffold(
          backgroundColor: LG.navy,
          appBar: AppBar(
            backgroundColor: LG.navy,
            foregroundColor: LG.white,
            title: Text(
              ref.originalFilename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: LG.white, fontSize: 15),
            ),
            actions: [
              IconButton(
                tooltip: 'Share',
                onPressed: () => shareEncryptedAttachment(
                  dlgCtx,
                  store: store,
                  ref: ref,
                ),
                icon: const Icon(Icons.ios_share_rounded, color: LG.white),
              ),
              IconButton(
                tooltip: 'Open externally',
                onPressed: () async {
                  final tmp = await store.attachments.materialize(
                    ref,
                    key: store.attachmentKey,
                    fallbackKey: store.vault.activeKey,
                  );
                  final result =
                      await OpenFilex.open(tmp.path, type: ref.mimeType);
                  if (!dlgCtx.mounted) return;
                  if (result.type != ResultType.done) {
                    ScaffoldMessenger.of(dlgCtx).showSnackBar(
                      SnackBar(
                          content: Text(
                              result.message.isNotEmpty
                                  ? result.message
                                  : 'No external viewer available')),
                    );
                  }
                },
                icon: const Icon(Icons.open_in_new, color: LG.white),
              ),
            ],
          ),
          body: InteractiveViewer(
            minScale: 0.5,
            maxScale: 5.0,
            child: Center(
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Could not render this image format inline. Tap Open externally above.',
                    style: TextStyle(color: LG.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }

  final tmp = await store.attachments.materialize(
    ref,
    key: store.attachmentKey,
    fallbackKey: store.vault.activeKey,
  );
  final result = await OpenFilex.open(tmp.path, type: ref.mimeType);
  if (!context.mounted) return;
  if (result.type != ResultType.done) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message.isNotEmpty
            ? 'Could not open file: ${result.message}'
            : 'No viewer installed for ${ref.mimeType}. Use Share to open in another app.'),
      ),
    );
  }
}

/// Decrypts an [AttachmentRef] to a temporary file and opens the OS share sheet.
Future<void> shareEncryptedAttachment(
  BuildContext context, {
  required PortfolioStore store,
  required AttachmentRef ref,
}) async {
  try {
    final tmp = await store.attachments.materialize(
      ref,
      key: store.attachmentKey,
      fallbackKey: store.vault.activeKey,
    );
    await Share.shareXFiles(
      [XFile(tmp.path, mimeType: ref.mimeType, name: ref.originalFilename)],
      subject: ref.originalFilename,
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Could not share file: $e')));
  }
}

/// Displays recognized on-device OCR fields, decoded line items, and raw text
/// in a structured bottom sheet so users can verify or apply extracted details
/// from printed or handwritten receipts and documents.
Future<void> showOcrTextSheet(
  BuildContext context, {
  required String title,
  required OcrScanResult result,
  VoidCallback? onApply,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      builder: (sheetCtx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (_, controller) => ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: Theme.of(sheetCtx).textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${result.looksHandwritten ? 'Handwritten' : 'Typed / printed'} · ${result.targetLabel}',
                        style: const TextStyle(color: LG.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: result.rawText));
                    Navigator.pop(sheetCtx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Extracted text copied')),
                    );
                  },
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: const Text('Copy'),
                ),
              ]),
              if (result.hasExtractedFields) ...[
                const SizedBox(height: 12),
                Text('DECODED FIELDS', style: LG.eyebrow()),
                const SizedBox(height: 6),
                SoftCard(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  child: Column(children: [
                    if (result.referenceNumber != null)
                      InfoLabel(
                        label: 'Receipt / Ref No.',
                        value: result.referenceNumber!,
                      ),
                    if (result.merchant != null)
                      InfoLabel(label: 'Merchant', value: result.merchant!),
                    if (result.documentTitle != null &&
                        result.merchant == null)
                      InfoLabel(label: 'Title', value: result.documentTitle!),
                    if (result.date != null)
                      InfoLabel(label: 'Date', value: LG.date(result.date!)),
                    if (result.expiryDate != null)
                      InfoLabel(
                          label: 'Expiry',
                          value: LG.date(result.expiryDate!)),
                    if (result.category != null)
                      InfoLabel(label: 'Category', value: result.category!),
                    if (result.documentCategory != null)
                      InfoLabel(
                        label: 'Document type',
                        value: result.documentCategory!,
                      ),
                    if (result.paymentMethod != null)
                      InfoLabel(
                          label: 'Payment', value: result.paymentMethod!),
                    if (result.subtotalUgx != null)
                      InfoLabel(
                        label: 'Subtotal',
                        value: LG.moneyIn(
                            result.subtotalUgx!, result.currency ?? 'UGX'),
                      ),
                    if (result.discountUgx != null && result.discountUgx! > 0)
                      InfoLabel(
                        label: 'Discount',
                        value:
                            '- ${LG.moneyIn(result.discountUgx!, result.currency ?? 'UGX')}',
                      ),
                    if (result.taxUgx != null && result.taxUgx! > 0)
                      InfoLabel(
                        label: 'Tax / VAT',
                        value: LG.moneyIn(
                            result.taxUgx!, result.currency ?? 'UGX'),
                      ),
                    if (result.amountUgx != null)
                      InfoLabel(
                        label: 'Total',
                        value: LG.moneyIn(
                            result.amountUgx!, result.currency ?? 'UGX'),
                      ),
                  ]),
                ),
              ],
              if (result.items.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'DECODED LINE ITEMS (${result.items.length})',
                  style: LG.eyebrow(),
                ),
                const SizedBox(height: 6),
                SoftCard(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  child: Column(children: [
                    for (var i = 0; i < result.items.length; i++) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    result.items[i].name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      color: LG.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      '${ExpenseRecord.formatQty(result.items[i].quantity)} ${result.items[i].unit} × ${LG.moneyIn(result.items[i].unitCostUgx, result.currency ?? 'UGX')}',
                                      if (result.items[i].category.isNotEmpty &&
                                          result.items[i].category !=
                                              result.category)
                                        result.items[i].category,
                                    ].join(' · '),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LG.muted,
                                      fontFeatures: LG.tabular,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              LG.moneyIn(result.items[i].lineTotalUgx,
                                  result.currency ?? 'UGX'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: LG.navy,
                                fontFeatures: LG.tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i < result.items.length - 1)
                        const Divider(height: 1),
                    ],
                  ]),
                ),
              ],
              if (onApply != null) ...[
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: () {
                    onApply();
                    Navigator.pop(sheetCtx);
                  },
                  child: const Text('Apply decoded fields to form'),
                ),
              ],
              const SizedBox(height: 14),
              Text('RAW RECOGNIZED TEXT', style: LG.eyebrow()),
              const SizedBox(height: 6),
              SoftCard(
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  result.rawText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: LG.navy,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

/// Shared block that lists a set of attachments and offers three attach
/// actions (`Scan`, `Gallery`, `File`) plus inline preview, Share, and
/// confirmed removal. Owner-agnostic — used on `AssetDetails`,
/// `TransactionDetailScreen`, and `EventForm`.
class AttachmentsBlock extends StatefulWidget {
  final String title;
  final String helpText;
  final PortfolioStore store;
  final List<AttachmentRef> attachments;
  final Future<AttachmentRef> Function({
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) onAdd;
  final Future<void> Function(int index) onRemove;
  final ValueChanged<OcrScanResult>? onOcrExtracted;
  final bool parseAsDocument;

  const AttachmentsBlock({
    super.key,
    required this.title,
    required this.helpText,
    required this.store,
    required this.attachments,
    required this.onAdd,
    required this.onRemove,
    this.onOcrExtracted,
    this.parseAsDocument = false,
  });

  @override
  State<AttachmentsBlock> createState() => _AttachmentsBlockState();
}

class _AttachmentsBlockState extends State<AttachmentsBlock> {
  bool _busy = false;
  String? _error;
  OcrScanResult? _lastOcr;

  @override
  Widget build(BuildContext context) {
    final list = widget.attachments;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(widget.title, hint: widget.helpText),
        if (list.isEmpty)
          const SoftCard(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Icon(Icons.description_outlined, color: LG.muted, size: 18),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'No files attached',
                  style: TextStyle(color: LG.muted, fontSize: 13),
                ),
              ),
            ]),
          ),
        for (var i = 0; i < list.length; i += 1) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SoftCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              onTap: _busy ? null : () => _preview(list[i]),
              child: Row(children: [
                Icon(
                  list[i].mimeType.startsWith('image/')
                      ? Icons.image_outlined
                      : Icons.attachment_rounded,
                  color: LG.navy,
                  size: 19,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        list[i].originalFilename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_sizeHuman(list[i].sizeBytes)} · ${list[i].mimeType}',
                        style: const TextStyle(
                          color: LG.muted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Share',
                  onPressed: _busy
                      ? null
                      : () => shareEncryptedAttachment(
                            context,
                            store: widget.store,
                            ref: list[i],
                          ),
                  icon: const Icon(Icons.ios_share_rounded,
                      color: LG.navy, size: 19),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: _busy ? null : () => _confirmRemove(i),
                  icon: const Icon(Icons.delete_outline,
                      color: LG.muted, size: 20),
                ),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 8),
        AttachActionBar(
          busy: _busy,
          onScan: _attachFromCamera,
          onGallery: _attachFromGallery,
          onFile: _attachFromFile,
        ),
        if (_lastOcr != null && _lastOcr!.hasText) ...[
          const SizedBox(height: 8),
          SoftCard(
            onTap: () => showOcrTextSheet(
              context,
              title: 'Scanned text (OCR)',
              result: _lastOcr!,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              const Icon(Icons.document_scanner_outlined,
                  color: LG.navy, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _lastOcr!.hasExtractedFields
                      ? 'OCR: ${_lastOcr!.summary()}'
                      : 'Text recognized — tap to view',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: LG.navy),
                ),
              ),
              const Icon(Icons.chevron_right, color: LG.muted, size: 18),
            ]),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(_error!,
              style: const TextStyle(color: LG.negative, fontSize: 12)),
        ],
        if (_busy) ...[
          const SizedBox(height: 6),
          const LinearProgressIndicator(
            minHeight: 3,
            color: LG.navy,
            backgroundColor: LG.line,
          ),
        ],
      ],
    );
  }

  Future<void> _confirmRemove(int index) async {
    final ok = await confirmActionSheet(
      context,
      title: 'Remove attachment?',
      consequence:
          'Deletes this encrypted file from your device and sync relay.',
      confirmLabel: 'Remove',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onRemove(index);
    } catch (e) {
      if (mounted) setState(() => _error = 'Remove failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attachFromCamera() async {
    await _tryPick(() async {
      final picker = ImagePicker();
      final shot = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 88,
      );
      return shot == null
          ? null
          : _PickedFile(
              path: shot.path,
              name: shot.name,
              mime: guessMimeType(shot.name) == 'application/octet-stream'
                  ? 'image/jpeg'
                  : guessMimeType(shot.name),
              runOcr: true,
            );
    });
  }

  Future<void> _attachFromGallery() async {
    await _tryPick(() async {
      final picker = ImagePicker();
      final shot = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
      return shot == null
          ? null
          : _PickedFile(
              path: shot.path,
              name: shot.name,
              mime: guessMimeType(shot.name) == 'application/octet-stream'
                  ? 'image/jpeg'
                  : guessMimeType(shot.name),
              runOcr: true,
            );
    });
  }

  Future<void> _attachFromFile() async {
    await _tryPick(() async {
      final pick = await FilePicker.platform
          .pickFiles(type: FileType.any, withData: false);
      final file = pick?.files.single;
      if (file == null || file.path == null) return null;
      final mime = guessMimeType(file.name);
      return _PickedFile(
        path: file.path!,
        name: file.name,
        mime: mime,
        runOcr: mime.startsWith('image/'),
      );
    });
  }

  Future<void> _tryPick(Future<_PickedFile?> Function() pickAction) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final appLock = AppLockScope.maybeOf(context);
      final file = appLock != null
          ? await appLock.runWithExternalPicker(pickAction)
          : await pickAction();
      if (file != null) {
        HapticFeedback.selectionClick();
        final bytes = await File(file.path).readAsBytes();
        await widget.onAdd(
          bytes: bytes,
          filename: file.name,
          mimeType: file.mime,
        );
        if (file.runOcr) {
          final ocr = widget.parseAsDocument
              ? await OcrService.scanDocument(file.path)
              : await OcrService.scanReceipt(file.path);
          if (mounted && ocr.hasText) {
            setState(() => _lastOcr = ocr);
            widget.onOcrExtracted?.call(ocr);
          }
        }
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() =>
            _error = 'Could not access source: ${e.message ?? e.code}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Attach failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview(AttachmentRef ref) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await previewEncryptedAttachment(
        context,
        store: widget.store,
        ref: ref,
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not preview: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _sizeHuman(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _PickedFile {
  final String path;
  final String name;
  final String mime;
  final bool runOcr;
  _PickedFile({
    required this.path,
    required this.name,
    required this.mime,
    this.runOcr = false,
  });
}
