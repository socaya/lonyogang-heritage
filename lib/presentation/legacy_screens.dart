import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/notifications.dart';
import '../data/ocr_service.dart';
import '../data/portfolio_store.dart';
import '../data/remote_sync.dart';
import '../data/report_generator.dart';
import '../domain/finance.dart';
import '../domain/models.dart';
import 'account_screens.dart';
import 'analysis_screens.dart';
import 'app_lock_screen.dart';
import 'attachments_block.dart';
import 'components.dart';
import 'detail_screens.dart';
import 'form_options.dart';
import 'forms.dart';
import 'onboarding_screens.dart';
import 'online_privacy_screen.dart';
import 'online_scope.dart';
import 'report_actions.dart';
import 'screens.dart' show AssetDetails;
import 'security_screens.dart';
import 'transparency_screen.dart';
import 'widgets.dart';
import 'wealth_screens.dart';

class DocumentsScreen extends StatefulWidget {
  final PortfolioStore store;
  const DocumentsScreen({super.key,required this.store});
  @override State<DocumentsScreen> createState()=>_DocumentsScreenState();
}
class _DocumentsScreenState extends State<DocumentsScreen> {
  final query = TextEditingController();
  String category = 'All';
  String statusFilter = 'All';
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final now = DateTime.now();
        final allActive =
            widget.store.state.documents.where((d) => !d.archived).toList();
        final withFiles =
            allActive.where((d) => d.attachment != null).length;
        final expiringSoon = allActive
            .where((d) =>
                d.expiresAt != null &&
                d.expiresAt!.difference(now).inDays <= 60)
            .length;
        final docs = allActive.where((d) {
          if (category != 'All' && d.category != category) return false;
          if (statusFilter == 'Expiring' &&
              (d.expiresAt == null ||
                  d.expiresAt!.difference(now).inDays > 60)) {
            return false;
          }
          if (statusFilter == 'With file' && d.attachment == null) return false;
          if (statusFilter == 'No file' && d.attachment != null) return false;
          final q = query.text.trim().toLowerCase();
          if (q.isEmpty) return true;
          return d.title.toLowerCase().contains(q) ||
              d.notes.toLowerCase().contains(q) ||
              (d.attachment?.originalFilename.toLowerCase().contains(q) ??
                  false) ||
              d.category.toLowerCase().contains(q);
        }).toList()
          ..sort((a, b) =>
              a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        final encryptionOn = widget.store.vault.hasPassphrase;
        return WealthPage(
          title: 'Documents & records',
          subtitle: encryptionOn
              ? 'Attachments are AES-GCM encrypted under your vault key on this device.'
              : 'Attachments are encrypted on disk with a per-file key. Enable a vault passphrase in More → Encryption to bind them to your master key.',
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: LG.navy,
                borderRadius: BorderRadius.circular(LG.r),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('INDEXED', style: LG.eyebrow(color: LG.onDarkMuted)),
                      const SizedBox(height: 3),
                      Text(
                        '${allActive.length}',
                        style: const TextStyle(
                          color: LG.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          fontFeatures: LG.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ENCRYPTED',
                          style: LG.eyebrow(color: LG.onDarkMuted)),
                      const SizedBox(height: 3),
                      Text(
                        '$withFiles',
                        style: const TextStyle(
                          color: LG.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          fontFeatures: LG.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('RENEW SOON',
                          style: LG.eyebrow(color: LG.onDarkMuted)),
                      const SizedBox(height: 3),
                      Text(
                        '$expiringSoon',
                        style: TextStyle(
                          color: expiringSoon > 0 ? LG.goldLight : LG.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          fontFeatures: LG.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            TextField(
                controller: query,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, color: LG.muted),
                    hintText: 'Find a document, file name or note')),
            const SizedBox(height: 10),
            SizedBox(
                height: 38,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final s in ['All', 'Expiring', 'With file', 'No file'])
                    Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: LGFilterChip(
                            label: s,
                            selected: statusFilter == s,
                            onTap: () => setState(() => statusFilter = s))),
                ])),
            const SizedBox(height: 8),
            SizedBox(
                height: 38,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final item in [
                    'All',
                    'Property',
                    'Investment',
                    'Insurance',
                    'Identity',
                    'Tax',
                    'Legal',
                    'Banking',
                    'Other'
                  ])
                    Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: LGFilterChip(
                            label: item,
                            selected: category == item,
                            onTap: () => setState(() => category = item))),
                ])),
            const SizedBox(height: 16),
            if (docs.isEmpty)
              const AppEmptyState(
                  title: 'No document records',
                  detail:
                      'Create a record for a deed, policy, contract or statement, or scan one with OCR.',
                  icon: Icons.folder_outlined)
            else
              ...docs.map((d) {
                final overdue =
                    d.expiresAt != null && d.expiresAt!.isBefore(now);
                final hasFile = d.attachment != null;
                return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SoftCard(
                        onTap: () => openWealthPage(context,
                            DocumentDetailScreen(store: widget.store, document: d)),
                        child: Row(children: [
                          Icon(
                              hasFile
                                  ? Icons.lock_outline
                                  : Icons.description_outlined,
                              color: LG.navy,
                              size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(d.title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14.5)),
                                const SizedBox(height: 3),
                                Text(
                                    d.expiresAt == null
                                        ? d.category
                                        : '${d.category} · Expires ${LG.date(d.expiresAt!)}',
                                    style: TextStyle(
                                        color:
                                            overdue ? LG.negative : LG.muted,
                                        fontSize: 12)),
                              ])),
                          const Icon(Icons.chevron_right,
                              color: LG.muted, size: 18),
                        ])));
              }),
            const SizedBox(height: 14),
            ElevatedButton.icon(
                onPressed: () => openWealthPage(
                    context, DocumentFormScreen(store: widget.store)),
                icon: const Icon(Icons.document_scanner_outlined, size: 19),
                label: const Text('Add or scan document')),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(encryptionOn ? Icons.lock_outline : Icons.key_outlined,
                  size: 14, color: LG.muted),
              const SizedBox(width: 6),
              Flexible(
                  child: Text(
                      encryptionOn
                          ? 'Vault-encrypted attachments'
                          : 'Encrypted with per-file key',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: LG.muted, fontSize: 12))),
            ]),
          ],
        );
      });
}

class DocumentFormScreen extends StatefulWidget {
  final PortfolioStore store;
  final DocumentRecord? existing;
  const DocumentFormScreen({super.key, required this.store, this.existing});
  @override
  State<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends State<DocumentFormScreen> {
  final key = GlobalKey<FormState>();
  late final title =
      TextEditingController(text: widget.existing?.title ?? '');
  late final notes =
      TextEditingController(text: widget.existing?.notes ?? '');
  late String category = _initialCategory();
  late final customCategory = TextEditingController(
      text: _isCustomCategory(widget.existing?.category)
          ? widget.existing!.category
          : '');
  late String? linkedAssetId = widget.existing?.linkedAssetId;
  late DateTime? issued = widget.existing?.issuedAt;
  late DateTime? expires = widget.existing?.expiresAt;
  (List<int>, String, String)? _pendingFile;
  OcrScanResult? _ocr;
  bool _scanning = false;
  bool saving = false;

  bool _isCustomCategory(String? v) {
    if (v == null || v.trim().isEmpty) return false;
    return !kDocumentCategories.contains(v.trim());
  }

  String _initialCategory() {
    final v = widget.existing?.category.trim() ?? '';
    if (v.isEmpty) return 'Property';
    return kDocumentCategories.contains(v) ? v : kOtherOptionValue;
  }

  @override
  void dispose() {
    title.dispose();
    customCategory.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _pickDocImage(ImageSource source) async {
    setState(() => _scanning = true);
    try {
      final appLock = AppLockScope.maybeOf(context);
      final shot = appLock != null
          ? await appLock.runWithExternalPicker(
              () => ImagePicker().pickImage(source: source, imageQuality: 90),
            )
          : await ImagePicker().pickImage(source: source, imageQuality: 90);
      if (shot == null) return;
      final bytes = await File(shot.path).readAsBytes();
      final mime = guessMimeType(shot.name) == 'application/octet-stream'
          ? 'image/jpeg'
          : guessMimeType(shot.name);
      final ocr = await OcrService.scanDocument(shot.path);
      if (!mounted) return;
      setState(() {
        _pendingFile = (bytes, shot.name, mime);
        _ocr = ocr;
        if (ocr.documentTitle != null && title.text.trim().isEmpty) {
          title.text = ocr.documentTitle!;
        }
        if (ocr.documentCategory != null &&
            kDocumentCategories.contains(ocr.documentCategory)) {
          category = ocr.documentCategory!;
        }
        if (ocr.date != null &&
            issued == null &&
            !ocr.date!.isAfter(DateTime.now())) {
          issued = ocr.date;
        }
        if (ocr.expiryDate != null && expires == null) {
          expires = ocr.expiryDate;
        }
        if (ocr.referenceNumber != null && notes.text.trim().isEmpty) {
          notes.text = 'Ref: ${ocr.referenceNumber}';
        }
      });
      if (ocr.hasExtractedFields) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('OCR extracted: ${ocr.summary()}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Scan failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _pickDocFile() async {
    setState(() => _scanning = true);
    try {
      final appLock = AppLockScope.maybeOf(context);
      final pick = appLock != null
          ? await appLock.runWithExternalPicker(
              () => FilePicker.platform.pickFiles(withData: false),
            )
          : await FilePicker.platform.pickFiles(withData: false);
      final file = pick?.files.single;
      if (file == null) return;
      final bytes = file.path != null
          ? await File(file.path!).readAsBytes()
          : file.bytes;
      if (bytes == null) return;
      final mime = guessMimeType(file.name);
      OcrScanResult? ocr;
      if (file.path != null && mime.startsWith('image/')) {
        ocr = await OcrService.scanDocument(file.path!);
      }
      if (!mounted) return;
      setState(() {
        _pendingFile = (bytes, file.name, mime);
        _ocr = ocr;
        if (ocr != null && ocr.documentTitle != null && title.text.trim().isEmpty) {
          title.text = ocr.documentTitle!;
        }
        if (ocr != null && ocr.expiryDate != null && expires == null) {
          expires = ocr.expiryDate;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('File pick failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assets = widget.store.state.assets.where((x) => !x.archived).toList();
    if (linkedAssetId != null && !assets.any((a) => a.id == linkedAssetId)) {
      linkedAssetId = null;
    }
    final formTitle = widget.existing == null
        ? 'New document record'
        : 'Edit document record';
    return AppPage(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                formTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            InfoHint(
              title: formTitle,
              message:
                  'Scan a document with on-device OCR to auto-fill title and renewal dates, or enter details manually.',
              size: 17,
            ),
          ],
        ),
      ),
      children: [
        if (widget.existing == null) ...[
          FormFieldBlock(
            title: 'Scan or attach document (optional)',
            help:
                'Scanning with camera or gallery extracts title, category, and expiry dates locally on-device.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_pendingFile != null)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Row(children: [
                      const Icon(Icons.attachment_rounded,
                          color: LG.navy, size: 19),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_pendingFile!.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 13.5)),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed: () => setState(() {
                          _pendingFile = null;
                          _ocr = null;
                        }),
                        icon: const Icon(Icons.close,
                            color: LG.muted, size: 18),
                      ),
                    ]),
                  )
                else
                  AttachActionBar(
                    busy: _scanning,
                    scanLabel: 'Scan OCR',
                    onScan: () => _pickDocImage(ImageSource.camera),
                    onGallery: () => _pickDocImage(ImageSource.gallery),
                    onFile: _pickDocFile,
                  ),
                if (_ocr != null && _ocr!.hasText) ...[
                  const SizedBox(height: 8),
                  SoftCard(
                    onTap: () => showOcrTextSheet(
                      context,
                      title: 'Document text (OCR)',
                      result: _ocr!,
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    child: Row(children: [
                      const Icon(Icons.document_scanner_outlined,
                          color: LG.navy, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _ocr!.hasExtractedFields
                              ? 'OCR: ${_ocr!.summary()}'
                              : 'Text recognized — tap to view',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: LG.navy),
                        ),
                      ),
                    ]),
                  ),
                ],
              ],
            ),
          ),
        ],
        Form(
            key: key,
            child: Column(children: [
              FormFieldBlock(
                  title: 'Document name',
                  required: true,
                  child: TextFormField(
                      controller: title,
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                      decoration: const InputDecoration(
                          hintText: 'e.g. Property insurance certificate'))),
              LGSelectWithOtherField(
                title: 'Category',
                required: true,
                selectedValue: category,
                options: kDocumentCategories
                    .map((v) => LGSelectOption<String>(value: v, label: v))
                    .toList(),
                customController: customCategory,
                hint: 'Select document category',
                customTitle: 'Custom document category',
                customHint: 'e.g. Trust deed, Vehicle logbook',
                searchable: false,
                onSelectedChanged: (v) => setState(() => category = v),
              ),
              FormFieldBlock(
                  title: 'Related asset (optional)',
                  child: LGSelectField<String>(
                      value: linkedAssetId,
                      sheetTitle: 'Related asset',
                      hint: 'No linked asset',
                      allowClear: true,
                      clearLabel: 'No linked asset',
                      options: assets
                          .map((a) => LGSelectOption<String>(
                                value: a.id,
                                label: a.name,
                                subtitle: a.accountNumber.isNotEmpty
                                    ? 'Portfolio # ${a.accountNumber}'
                                    : a.institution,
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => linkedAssetId = v))),
              FormFieldBlock(
                  title: 'Issue date',
                  child: SoftCard(
                      onTap: () async {
                        // Issue dates are always in the past: a document
                        // can't have been issued tomorrow. Clamp the picker
                        // so an accidental tap into next year is impossible.
                        final today = DateTime.now();
                        final v = await showDatePicker(
                            context: context,
                            initialDate: issued ?? today,
                            firstDate: DateTime(1950),
                            lastDate: today);
                        if (v != null) setState(() => issued = v);
                      },
                      child: Row(children: [
                        const Icon(Icons.event_outlined, color: LG.sage),
                        const SizedBox(width: 10),
                        Text(issued == null
                            ? 'Choose issue date'
                            : LG.date(issued!)),
                        const Spacer(),
                        if (issued != null)
                          IconButton(
                              tooltip: 'Clear issue date',
                              onPressed: () => setState(() => issued = null),
                              icon: const Icon(Icons.close,
                                  color: LG.muted, size: 18)),
                      ]))),
              FormFieldBlock(
                  title: 'Expiry or renewal date',
                  child: SoftCard(
                      onTap: () async {
                        final v = await showDatePicker(
                            context: context,
                            initialDate: expires ?? DateTime.now(),
                            firstDate: DateTime(1950),
                            lastDate: DateTime(2100));
                        if (v != null) setState(() => expires = v);
                      },
                      child: Row(children: [
                        const Icon(Icons.event_available_outlined,
                            color: LG.sage),
                        const SizedBox(width: 10),
                        Text(expires == null
                            ? 'No expiry set'
                            : LG.date(expires!)),
                        const Spacer(),
                        if (expires != null)
                          IconButton(
                              tooltip: 'Clear expiry',
                              onPressed: () => setState(() => expires = null),
                              icon: const Icon(Icons.close,
                                  color: LG.muted, size: 18)),
                      ]))),
              FormFieldBlock(
                  title: 'Notes (optional)',
                  child: TextFormField(
                      controller: notes,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          hintText:
                              'Storage location or renewal instructions (no secrets)'))),
            ])),
        PrimaryCTA(
          label: saving ? 'Saving…' : 'Save document record',
          loading: saving,
          onPressed: () async {
            if (!key.currentState!.validate()) return;
            if (issued != null &&
                expires != null &&
                expires!.isBefore(issued!)) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Expiry cannot precede issue date')));
              return;
            }
            if (issued != null && issued!.isAfter(DateTime.now())) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Issue date cannot be in the future')));
              return;
            }
            setState(() => saving = true);
            try {
              final resolvedCategory = category == kOtherOptionValue
                  ? customCategory.text.trim()
                  : category;
              final record = DocumentRecord(
                  id: widget.existing?.id ?? makeId(),
                  title: title.text.trim(),
                  category: resolvedCategory,
                  linkedAssetId: linkedAssetId,
                  issuedAt: issued,
                  expiresAt: expires,
                  notes: notes.text.trim(),
                  archived: widget.existing?.archived ?? false,
                  attachment: widget.existing?.attachment);
              await widget.store.upsertDocument(record);
              if (_pendingFile != null) {
                final (bytes, filename, mime) = _pendingFile!;
                await widget.store.attachFile(
                  record,
                  bytes,
                  filename: filename,
                  mimeType: mime,
                );
              }
              if (!context.mounted) return;
              Navigator.of(context).pop();
            } catch (e) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('$e')));
            } finally {
              if (mounted) setState(() => saving = false);
            }
          },
        ),
        const SizedBox(height: 18),
        const Text(
            'Attachments, previews and removal live on the document detail page. Metadata captured here stays on this device only.',
            style: TextStyle(fontSize: 12, color: LG.muted, height: 1.5)),
      ],
    );
  }
}

class BeneficiariesScreen extends StatelessWidget {
  final PortfolioStore store;
  const BeneficiariesScreen({super.key,required this.store});
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:store,builder:(context,_){
    final people=store.state.beneficiaries;
    final total=people.fold<int>(0,(s,p)=>s+p.intendedShareBps);
    return WealthPage(
      title:'Legacy planning',
      subtitle:'Planning notes only. These records do not grant access, transfer property or replace a valid will or formal beneficiary nomination.',
      children:[
      SoftCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          const Text('INTENDED ALLOCATION',style:TextStyle(color:LG.muted,fontWeight:FontWeight.w700,fontSize:11,letterSpacing:0.9)),
          const SizedBox(width:4),
          const InfoHint(
            title:'Non-binding planning notes',
            message:'Percentages are non-binding intentions, not a legal division of assets, and do not grant access or replace a valid will.',
            size:14,
          ),
        ]),
        const SizedBox(height:8),Text('${(total/100).toStringAsFixed(0)}% planned',
          style:Theme.of(context).textTheme.titleLarge?.copyWith(fontFeatures:LG.tabular)),
        const SizedBox(height:10),LinearProgressIndicator(value:(total/10000).clamp(0.0,1.0).toDouble(),
          color:LG.navy,backgroundColor:LG.line,minHeight:5,borderRadius:BorderRadius.circular(3)),
        const SizedBox(height:8),const Text('Planning notes only — do not grant access',
          style:TextStyle(color:LG.muted,fontSize:11.5)),
      ])),const SizedBox(height:20),SectionTitle('Beneficiaries (${people.length})'),
      if(people.isEmpty)const EmptySection(title:'No intended beneficiaries',detail:'Create a planning entry. Avoid sensitive identification numbers.')
      else ...people.map((p)=>Padding(padding:const EdgeInsets.only(bottom:8),
        child:SoftCard(onTap:()=>openWealthPage(context,BeneficiaryFormScreen(store:store,existing:p)),child:Row(children:[
          const Icon(Icons.person_outline,color:LG.muted,size:20),
          const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(p.name,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14.5)),
            Text(p.relationship,style:const TextStyle(color:LG.muted,fontSize:12)),
          ])),
          Text('${(p.intendedShareBps/100).toStringAsFixed(0)}%',
            style:const TextStyle(color:LG.navy,fontWeight:FontWeight.w700,fontFeatures:LG.tabular)),
          const SizedBox(width:4),
          const Icon(Icons.chevron_right,color:LG.muted,size:18),
        ])))),
      const SizedBox(height:14),
      ElevatedButton.icon(onPressed:()=>openWealthPage(context,BeneficiaryFormScreen(store:store)),
        icon:const Icon(Icons.add),label:const Text('Add planning entry')),
      const SizedBox(height:20),
      const SectionTitle('Legacy continuity packet',
        hint:'Export or share a structured PDF/CSV packet of beneficiaries, trusted contacts, documents, and asset institutions.'),
      ReportContextBar(store:store,kind:ReportKind.legacyPacket,periodDays:0),
      const SizedBox(height:20),const SectionTitle('Other continuity records'),
      SoftCard(onTap:()=>openWealthPage(context,LegacyScreen(store:store)),child:const Row(children:[
        Icon(Icons.people_outline,color:LG.sage),SizedBox(width:12),
        Expanded(child:Text('Trusted contacts',style:TextStyle(fontWeight:FontWeight.w700))),
        Icon(Icons.chevron_right,color:LG.muted),
      ])),
      const SizedBox(height:10),
      SoftCard(onTap:()=>openWealthPage(context,DocumentsScreen(store:store)),child:const Row(children:[
        Icon(Icons.folder_outlined,color:LG.sage),SizedBox(width:12),
        Expanded(child:Text('Document records',style:TextStyle(fontWeight:FontWeight.w700))),
        Icon(Icons.chevron_right,color:LG.muted),
      ])),
    ]);
  });
}

class BeneficiaryFormScreen extends StatefulWidget {
  final PortfolioStore store; final BeneficiaryRecord? existing;
  const BeneficiaryFormScreen({super.key,required this.store,this.existing});
  @override State<BeneficiaryFormScreen> createState()=>_BeneficiaryFormScreenState();
}
class _BeneficiaryFormScreenState extends State<BeneficiaryFormScreen> {
  final key = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late String relationChoice = _initialRelationChoice();
  late final customRelation = TextEditingController(
      text: _isCustomRelation(widget.existing?.relationship)
          ? widget.existing!.relationship
          : '');
  late final share = TextEditingController(
      text: ((widget.existing?.intendedShareBps ?? 0) / 100).toStringAsFixed(0));
  late final notes = TextEditingController(text: widget.existing?.notes ?? '');
  bool saving = false;

  bool _isCustomRelation(String? v) {
    if (v == null || v.trim().isEmpty) return false;
    return !kBeneficiaryRelationships.contains(v.trim());
  }

  String _initialRelationChoice() {
    final v = widget.existing?.relationship.trim() ?? '';
    if (v.isEmpty) return '';
    return kBeneficiaryRelationships.contains(v) ? v : kOtherOptionValue;
  }

  @override
  void dispose() {
    for (final c in [name, customRelation, share, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allocatedOtherBps = widget.store.state.beneficiaries
        .where((b) => b.id != widget.existing?.id)
        .fold<int>(0, (sum, b) => sum + b.intendedShareBps);
    final remainingPct =
        ((10000 - allocatedOtherBps).clamp(0, 10000) / 100).toStringAsFixed(0);
    final formTitle =
        widget.existing == null ? 'New legacy note' : 'Edit legacy note';
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                formTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            InfoHint(
              title: formTitle,
              message:
                  'Record an intention without granting anyone account access.',
              size: 17,
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Form(
          key: key,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : MediaQuery.sizeOf(context).width;
              final hPad = LGLayout.horizontalPadding(w);
              final maxW = LGLayout.maxContentWidth(w);
              final extra = maxW.isFinite && w > maxW ? (w - maxW) / 2 : 0.0;
              return ListView(
                padding:
                    EdgeInsets.fromLTRB(hPad + extra, 14, hPad + extra, 24),
                children: [
                  FormFieldBlock(
                    title: 'Name',
                    required: true,
                    child: TextFormField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        hintText: 'Full name of beneficiary',
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                  LGSelectWithOtherField(
                    title: 'Relationship',
                    required: true,
                    selectedValue: relationChoice,
                    options: kBeneficiaryRelationships
                        .map((r) => LGSelectOption<String>(value: r, label: r))
                        .toList(),
                    customController: customRelation,
                    hint: 'Select relationship',
                    customTitle: 'Custom relationship',
                    customHint: 'e.g. Cousin, Godchild, School scholarship',
                    customCapitalization: TextCapitalization.words,
                    searchable: true,
                    onSelectedChanged: (v) =>
                        setState(() => relationChoice = v),
                  ),
                  FormFieldBlock(
                    title: 'Intended share (%)',
                    required: true,
                    help:
                        'All planned beneficiary shares combined must not exceed 100%. Remaining unallocated: $remainingPct%.',
                    child: TextFormField(
                      controller: share,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: InputDecoration(
                        hintText: 'Up to $remainingPct%',
                      ),
                      validator: (v) {
                        final n = double.tryParse(v ?? '');
                        return n == null || n < 0 || n > 100
                            ? 'Enter 0–100%'
                            : null;
                      },
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Planning notes',
                    child: TextFormField(controller: notes, maxLines: 3),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!key.currentState!.validate()) return;
                            setState(() => saving = true);
                            try {
                              final resolvedRel =
                                  relationChoice == kOtherOptionValue
                                      ? customRelation.text.trim()
                                      : relationChoice;
                              await widget.store.upsertBeneficiary(
                                BeneficiaryRecord(
                                  id: widget.existing?.id ?? makeId(),
                                  name: name.text.trim(),
                                  relationship: resolvedRel,
                                  intendedShareBps:
                                      (double.parse(share.text) * 100).round(),
                                  notes: notes.text.trim(),
                                ),
                              );
                              if (context.mounted) Navigator.pop(context);
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('$e')));
                              }
                            } finally {
                              if (mounted) setState(() => saving = false);
                            }
                          },
                    child: Text(saving ? 'Saving…' : 'Save planning note'),
                  ),
                  if (widget.existing != null) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: TextButton(
                        onPressed: saving
                            ? null
                            : () async {
                                final ok = await confirmActionSheet(
                                  context,
                                  title: 'Remove planning note?',
                                  consequence:
                                      'Removes this beneficiary note from your legacy plan.',
                                  confirmLabel: 'Remove',
                                );
                                if (!ok || !context.mounted) return;
                                await widget.store
                                    .deleteBeneficiary(widget.existing!.id);
                                if (context.mounted) Navigator.pop(context);
                              },
                        child: const Text(
                          'Remove planning note',
                          style: TextStyle(color: LG.negative),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Text(
                    'Consult a qualified adviser for enforceable nominations or succession documents.',
                    style:
                        TextStyle(color: LG.muted, fontSize: 12, height: 1.5),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

enum LocalAlertSource {
  reminder,
  documentExpiry,
  scheduledContribution,
  staleValuation,
  childGraduation,
}

class LocalAlert {
  final LocalAlertSource source;
  final String sourceId;
  final String title;
  final String detail;
  final IconData icon;
  final bool urgent;
  final DateTime occurrence;
  const LocalAlert({
    required this.source,
    required this.sourceId,
    required this.title,
    required this.detail,
    required this.icon,
    required this.urgent,
    required this.occurrence,
  });
}

String _canonicalAlertSource(LocalAlertSource source) => switch (source) {
      LocalAlertSource.reminder => 'reminder',
      LocalAlertSource.documentExpiry => 'document',
      LocalAlertSource.scheduledContribution => 'schedule',
      LocalAlertSource.staleValuation => 'stale',
      LocalAlertSource.childGraduation => 'graduation',
    };

/// Composes the canonical UTC dismissal key shared with
/// `computeScheduledAlerts` so dismissing an alert suppresses both in-app and
/// OS notifications.
String localAlertKey(LocalAlertSource source, String sourceId, DateTime occurrence) =>
    alertDismissalKey(_canonicalAlertSource(source), sourceId, occurrence);

List<LocalAlert> buildLocalAlerts(PortfolioState state, DateTime now) {
  final out = <LocalAlert>[];
  bool isDismissed(LocalAlertSource s, String id, DateTime occ) =>
      isAlertDismissed(state.dismissedAlertKeys, _canonicalAlertSource(s), id, occ);
  if (state.notificationOptions.upcomingReminders) {
    for (final r in state.reminders.where((x) => !x.completed)) {
      final delta = r.dueAt.difference(now).inDays;
      if (delta <= 30) {
        if (isDismissed(LocalAlertSource.reminder, r.id, r.dueAt)) continue;
        out.add(LocalAlert(
          source: LocalAlertSource.reminder,
          sourceId: r.id,
          title: r.title,
          detail: delta < 0 ? 'Overdue · ${LG.date(r.dueAt)}' : 'Due ${LG.date(r.dueAt)}',
          icon: Icons.notifications_none_rounded,
          urgent: delta < 0,
          occurrence: r.dueAt,
        ));
      }
    }
  }
  if (state.notificationOptions.expiringDocuments) {
    for (final d in state.documents.where((x) => !x.archived && x.expiresAt != null)) {
      final delta = d.expiresAt!.difference(now).inDays;
      if (delta <= 60) {
        if (isDismissed(LocalAlertSource.documentExpiry, d.id, d.expiresAt!)) continue;
        out.add(LocalAlert(
          source: LocalAlertSource.documentExpiry,
          sourceId: d.id,
          title: d.title,
          detail: delta < 0 ? 'Record expired' : 'Renew by ${LG.date(d.expiresAt!)}',
          icon: Icons.description_outlined,
          urgent: delta < 0,
          occurrence: d.expiresAt!,
        ));
      }
    }
  }
  for (final s in dueSchedules(state.scheduled, now.add(const Duration(days: 14)))) {
    if (isDismissed(LocalAlertSource.scheduledContribution, s.id, s.nextFire)) continue;
    final overdue = !s.nextFire.isAfter(now);
    out.add(LocalAlert(
      source: LocalAlertSource.scheduledContribution,
      sourceId: s.id,
      title: s.name,
      detail: overdue
          ? 'Due to post · ${LG.money(s.amountUgx, compact: true)}'
          : 'Scheduled ${LG.date(s.nextFire)} · ${LG.money(s.amountUgx, compact: true)}',
      icon: Icons.event_repeat_outlined,
      urgent: overdue,
      occurrence: s.nextFire,
    ));
  }
  if (state.notificationOptions.staleValuations) {
    for (final a in state.assets.where((x) => !x.archived)) {
      if (now.difference(a.valuedAt).inDays > 365) {
        if (isDismissed(LocalAlertSource.staleValuation, a.id, a.valuedAt)) continue;
        out.add(LocalAlert(
          source: LocalAlertSource.staleValuation,
          sourceId: a.id,
          title: a.name,
          detail: 'Recorded value is more than 12 months old',
          icon: Icons.update_rounded,
          urgent: false,
          occurrence: a.valuedAt,
        ));
      }
    }
  }
  for (final a in state.assets.where((x) => !x.archived)) {
    if (!a.isChildAccount || !a.isSubAccount) continue;
    final gradDate = a.graduationDate;
    if (gradDate == null) continue;
    if (isDismissed(LocalAlertSource.childGraduation, a.id, gradDate)) continue;
    final due = a.isDueForGraduation(now);
    final approaching = a.isApproachingGraduation(now, 90);
    if (due || approaching) {
      out.add(LocalAlert(
        source: LocalAlertSource.childGraduation,
        sourceId: a.id,
        title: a.name,
        detail: due
            ? 'Reached age ${a.effectiveGraduationAge} — promote to independent account'
            : 'Reaches age ${a.effectiveGraduationAge} on ${LG.date(gradDate)}',
        icon: Icons.child_care_rounded,
        urgent: due,
        occurrence: gradDate,
      ));
    }
  }
  return out..sort((a, b) => a.occurrence.compareTo(b.occurrence));
}

class NotificationsCenterScreen extends StatelessWidget {
  final PortfolioStore store;
  const NotificationsCenterScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final alerts = buildLocalAlerts(store.state, DateTime.now());
        return WealthPage(
            title: 'Notifications',
            subtitle: 'Useful reminders from your local wealth records.',
            children: [
              Row(children: [
                Expanded(
                    child: Text('${alerts.length} items',
                        style: Theme.of(context).textTheme.titleMedium)),
                TextButton.icon(
                    onPressed: () => openWealthPage(
                        context, NotificationPreferencesScreen(store: store)),
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('Preferences')),
              ]),
              const SizedBox(height: 12),
              if (alerts.isEmpty)
                const AppEmptyState(
                    title: 'You are up to date',
                    detail:
                        'Upcoming reminders, document renewals and stale valuations will appear here.',
                    icon: Icons.notifications_none_rounded)
              else
                ...alerts.map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Semantics(
                        label: '${a.title}, ${a.detail}',
                        button: true,
                        child: SoftCard(
                          onTap: () => openWealthPage(
                              context,
                              NotificationDetailScreen(store: store, alert: a)),
                          child: Row(children: [
                            Icon(a.icon,
                                color: a.urgent ? LG.negative : LG.navy,
                                size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(a.title,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14.5)),
                                  const SizedBox(height: 3),
                                  Text(a.detail,
                                      style: const TextStyle(
                                          color: LG.muted, fontSize: 12)),
                                ])),
                            IconButton(
                                tooltip: 'Dismiss',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close_rounded,
                                    color: LG.muted, size: 18),
                                onPressed: () async {
                                  final messenger =
                                      ScaffoldMessenger.maybeOf(context);
                                  await store.dismissAlert(localAlertKey(
                                      a.source, a.sourceId, a.occurrence));
                                  messenger?.showSnackBar(const SnackBar(
                                      content: Text('Alert dismissed')));
                                }),
                            const Icon(Icons.chevron_right,
                                color: LG.muted, size: 18),
                          ]),
                        ),
                      ),
                    )),
            ]);
      });
}

class NotificationDetailScreen extends StatelessWidget {
  final PortfolioStore store;
  final LocalAlert alert;
  const NotificationDetailScreen(
      {super.key, required this.store, required this.alert});
  @override
  Widget build(BuildContext context) => WealthPage(
        title: 'Alert',
        subtitle: alert.title,
        children: [
          SoftCard(
              child: Row(children: [
                Icon(alert.icon,
                    color: alert.urgent ? LG.negative : LG.navy, size: 22),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(_sourceLabel(alert.source).toUpperCase(),
                          style: const TextStyle(
                              color: LG.muted,
                              fontSize: 10.5,
                              letterSpacing: 0.9,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(alert.title,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 17)),
                    ])),
                StatusChip(
                    label: alert.urgent ? 'Needs attention' : 'Upcoming',
                    tone: alert.urgent ? StatusTone.danger : StatusTone.info),
              ])),
          const SizedBox(height: 18),
          SoftCard(
              child: Column(children: [
            InfoLabel(label: 'When', value: LG.date(alert.occurrence)),
            InfoLabel(label: 'Detail', value: alert.detail),
            InfoLabel(label: 'Source', value: _sourceLabel(alert.source)),
          ])),
          const SizedBox(height: 22),
          PrimaryCTA(
            label: 'Open source record',
            showArrow: false,
            onPressed: () async => _openSource(context),
          ),
          const SizedBox(height: 10),
          TextButton(
              onPressed: () => openWealthPage(
                  context, NotificationPreferencesScreen(store: store)),
              child: const Text('Adjust alert preferences',
                  style: TextStyle(color: LG.muted))),
          const SizedBox(height: 16),
          const Text(
              'Alerts are derived from your state. If you dislike a specific alert, change the trigger (mark the reminder complete, archive the document, record a fresh valuation) or disable the category from preferences.',
              style: TextStyle(color: LG.muted, fontSize: 12, height: 1.5)),
        ],
      );

  Future<void> _openSource(BuildContext context) async {
    switch (alert.source) {
      case LocalAlertSource.reminder:
        openWealthPage(context, RemindersScreen(store: store));
      case LocalAlertSource.documentExpiry:
        final doc = store.state.documents.firstWhere(
            (d) => d.id == alert.sourceId,
            orElse: () => DocumentRecord(
                id: alert.sourceId,
                title: alert.title,
                category: 'Other',
                archived: true));
        openWealthPage(context, DocumentDetailScreen(store: store, document: doc));
      case LocalAlertSource.scheduledContribution:
        openWealthPage(context, ScheduledContributionsScreen(store: store));
      case LocalAlertSource.staleValuation:
        final asset = store.state.assets.firstWhere(
            (a) => a.id == alert.sourceId,
            orElse: () => WealthAsset(
                id: alert.sourceId,
                name: alert.title,
                kind: AssetKind.other,
                valueUgx: 0,
                valuedAt: DateTime(1970)));
        openWealthPage(context, ValuationHistoryScreen(store: store, asset: asset));
      case LocalAlertSource.childGraduation:
        final asset = store.state.assets.firstWhere(
            (a) => a.id == alert.sourceId,
            orElse: () => WealthAsset(
                id: alert.sourceId,
                name: alert.title,
                kind: AssetKind.savings,
                valueUgx: 0,
                valuedAt: DateTime(1970)));
        openWealthPage(context, AssetDetails(store: store, asset: asset));
    }
  }

  static String _sourceLabel(LocalAlertSource s) => switch (s) {
        LocalAlertSource.reminder => 'Reminder',
        LocalAlertSource.documentExpiry => 'Document renewal',
        LocalAlertSource.scheduledContribution => 'Scheduled contribution',
        LocalAlertSource.staleValuation => 'Stale valuation',
        LocalAlertSource.childGraduation => 'Child account graduation',
      };
}

class NotificationPreferencesScreen extends StatelessWidget {
  final PortfolioStore store;
  const NotificationPreferencesScreen({super.key,required this.store});
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:store,builder:(context,_){
    final options=store.state.notificationOptions;
    return WealthPage(title:'Alert preferences',subtitle:'Choose which local reminders appear in your inbox.',children:[
      SoftCard(child:Column(children:[
        SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,title:const Text('Upcoming reminders'),
          subtitle:const Text('Tasks due in the next 30 days'),
          value:options.upcomingReminders,
          onChanged:(v)=>store.updateNotificationOptions(options.copyWith(upcomingReminders:v))),
        const Divider(),
        SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,title:const Text('Document expirations'),
          subtitle:const Text('Renewals due within 60 days'),
          value:options.expiringDocuments,
          onChanged:(v)=>store.updateNotificationOptions(options.copyWith(expiringDocuments:v))),
        const Divider(),
        SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,title:const Text('Stale asset values'),
          subtitle:const Text('Valuations older than one year'),
          value:options.staleValuations,
          onChanged:(v)=>store.updateNotificationOptions(options.copyWith(staleValuations:v))),
      ])),const SizedBox(height:18),
      if(store.state.dismissedAlertKeys.isNotEmpty)...[
        OutlinedButton.icon(
          onPressed:()async{
            await store.clearDismissedAlerts();
            if(context.mounted){
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content:Text('Dismissed alerts restored')));
            }
          },
          icon:const Icon(Icons.restore_outlined),
          label:Text('Restore ${store.state.dismissedAlertKeys.length} dismissed ${store.state.dismissedAlertKeys.length == 1 ? 'alert' : 'alerts'}'),
        ),
        const SizedBox(height:14),
      ],
    ]);
  });
}

class ProfileScreen extends StatefulWidget {
  final PortfolioStore store;
  const ProfileScreen({super.key,required this.store});
  @override State<ProfileScreen> createState()=>_ProfileScreenState();
}
class _ProfileScreenState extends State<ProfileScreen> {
  late final name=TextEditingController(text:widget.store.state.ownerName);
  final key=GlobalKey<FormState>();
  @override void dispose(){name.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>WealthPage(
    title:'Portfolio profile',
    subtitle:'Local display name for this device. Do not enter official identity numbers or sensitive credentials here.',
    children:[
    Form(key:key,child:Column(children:[
      FormFieldBlock(title:'Portfolio owner / display name',child:TextFormField(controller:name,
        validator:(v)=>v==null||v.trim().length<2?'Enter at least 2 characters':null)),
      const SizedBox(height:8),ElevatedButton(onPressed:()async{
        if(!key.currentState!.validate())return;
        await widget.store.setOwner(name.text);
        if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Profile updated')));
      },child:const Text('Save profile')),
    ])),const SizedBox(height:24),
    const SectionTitle('Account status'),
    Builder(builder:(context){
      final hasOnline=OnlineScope.maybeOf(context)?.sync!=null;
      final encOn=widget.store.vault.hasPassphrase;
      final demo=widget.store.isDemoMode;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SoftCard(child:Column(children:[
            InfoLabel(label:'Account mode',value:demo?'Sample demo mode':(hasOnline?'Online E2E sync enabled':'Private on-device vault')),
            InfoLabel(label:'Local encryption',value:encOn?'AES-GCM 256 active':'Unencrypted'),
            InfoLabel(label:'Cloud sync',value:hasOnline?'Configured':'Local-only'),
          ])),
          const SizedBox(height: 16),
          SoftCard(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => PortfolioSetupScreen(
                store: widget.store,
                clearExistingData: true,
              ),
            )),
            child: Row(children: [
              Icon(
                demo ? Icons.person_add_alt_1_outlined : Icons.restart_alt,
                color: demo ? LG.goldDeep : LG.navy,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      demo
                          ? 'Exit demo & create real account'
                          : 'Start a fresh empty portfolio',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: LG.navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      demo
                          ? 'Removes sample data and creates your real portfolio starting from UGX 0.'
                          : 'Clears local data on this device and sets up a brand-new portfolio from UGX 0.',
                      style: const TextStyle(color: LG.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: LG.muted, size: 18),
            ]),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => runSignOut(context, widget.store),
                  icon: const Icon(Icons.logout_rounded, size: 17),
                  label: const Text('Sign out'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LG.negative,
                    side: const BorderSide(color: LG.negative),
                  ),
                  onPressed: () => runLocalReset(context, widget.store),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                  label: const Text('Reset to 0'),
                ),
              ),
            ],
          ),
        ],
      );
    }),
  ]);
}

class SecurityCenterScreen extends StatelessWidget {
  final PortfolioStore store;
  const SecurityCenterScreen({super.key,required this.store});
  @override Widget build(BuildContext context){
    final appLock = AppLockScope.maybeOf(context);
    return AnimatedBuilder(
      animation: appLock == null ? store : Listenable.merge([store, appLock]),
      builder: (context, _) {
        final encryptionOn = store.vault.hasPassphrase;
        final biometricLinked =
            store.vault.hasBiometricStash || (appLock?.biometricEnabled ?? false);
        final pinOn = appLock?.hasPin ?? false;
        return WealthPage(
          title: 'Security & privacy',
          subtitle: (pinOn || encryptionOn)
              ? 'Your app is protected with local authentication, idle auto-lock, and AES-GCM 256 encryption.'
              : 'No app lock is active yet. Enable a 6-digit PIN, biometrics, and idle auto-lock to protect your portfolio.',
          children: [
            const SectionTitle('Security readiness'),
            SoftCard(child: Column(children: [
              InfoLabel(
                label: '6-digit PIN lock',
                value: pinOn ? 'Enabled' : 'Not set',
                valueColor: pinOn ? LG.navy : LG.negative,
              ),
              InfoLabel(
                label: 'Biometric unlock',
                value: biometricLinked ? 'Enabled' : 'Not enabled',
                valueColor: biometricLinked ? LG.navy : LG.muted,
              ),
              if (appLock != null)
                InfoLabel(
                  label: 'Auto-lock on idle',
                  value: appLock.idleTimeout.label,
                ),
              InfoLabel(
                label: 'Passphrase vault',
                value: encryptionOn ? 'AES-GCM 256' : 'Not set',
                valueColor: encryptionOn ? LG.navy : LG.muted,
              ),
              const InfoLabel(
                label: 'Key derivation',
                value: 'PBKDF2-HMAC-SHA256 · 120,000 rounds',
              ),
              Builder(builder: (context) {
                final hasOnline = OnlineScope.maybeOf(context)?.sync != null;
                return Column(children: [
                  InfoLabel(
                      label: 'Cloud backup',
                      value: hasOnline ? 'Optional E2E sync' : 'Not connected'),
                  InfoLabel(
                      label: 'Multi-device sync',
                      value: hasOnline ? 'Available' : 'Not connected'),
                ]);
              }),
            ])),
            const SizedBox(height: 18),
            if (appLock != null) ...[
              ElevatedButton.icon(
                onPressed: () => openWealthPage(
                  context,
                  AppLockSettingsScreen(store: store, appLock: appLock),
                ),
                icon: Icon(pinOn ? Icons.phonelink_lock : Icons.lock_outline),
                label: Text(
                  pinOn
                      ? 'Manage app lock & auto-logout'
                      : 'Enable PIN, biometrics & auto-lock',
                ),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              onPressed: () =>
                  openWealthPage(context, EncryptionSetupScreen(store: store)),
              icon: Icon(encryptionOn ? Icons.manage_accounts : Icons.lock),
              label: Text(encryptionOn
                  ? 'Manage vault encryption'
                  : 'Enable vault passphrase'),
            ),
      const SizedBox(height:10),
      OutlinedButton.icon(onPressed:()=>openWealthPage(context,SettingsScreen(store:store)),
        icon:const Icon(Icons.settings_backup_restore),label:const Text('Data management settings')),
      const SizedBox(height:10),
      // Online privacy (data-subject rights, erasure, export) belongs on the
      // security surface: a user looking for "how do I delete my data" starts
      // here, not under Account. Only surface the entry when the device has
      // an online session configured — otherwise the screen has nothing to
      // show.
      Builder(builder:(context){
        final scope=OnlineScope.maybeOf(context);
        final remote=scope?.sync;
        final baseUri=remote?.baseUri;
        if(baseUri==null||scope==null||remote==null)return const SizedBox.shrink();
        return Column(children:[
          OutlinedButton.icon(
            onPressed:()=>openWealthPage(context,OnlinePrivacyScreen(
              baseUri:baseUri,
              credentials:scope.credentials,
              store:store)),
            icon:const Icon(Icons.policy_outlined),
            label:const Text('Online privacy & data rights')),
          const SizedBox(height:10),
          OutlinedButton.icon(
            onPressed:()=>openWealthPage(context,TransparencyScreen(sync:remote)),
            icon:const Icon(Icons.verified_outlined),
            label:const Text('Audit transparency')),
        ]);
      }),
      const SizedBox(height:18),const Text(
        'This device is the only place holding your PIN, passphrase, or derived key — there is no server-side recovery. Keep a JSON backup in a safe physical location.',
        style:TextStyle(color:LG.muted,fontSize:12,height:1.55)),
    ]);
      },
    );
  }
}

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});
  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  Future<RemoteSubscription>? _future;
  RemoteSyncService? _remote;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = OnlineScope.maybeOf(context)?.sync;
    if (!identical(remote, _remote)) {
      _remote = remote;
      _future = remote?.getSubscription();
    }
  }

  void _reload() {
    setState(() => _future = _remote?.getSubscription());
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remote;
    if (remote == null || _future == null) {
      return const _SubscriptionDesignPreview();
    }
    return FutureBuilder<RemoteSubscription>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const WealthPage(
              title: 'Subscription & billing',
              subtitle: 'Fetching current tier from the backend.',
              children: [LoadingState(message: 'Loading subscription')]);
        }
        if (snap.hasError) {
          return WealthPage(
              title: 'Subscription & billing',
              subtitle: 'Could not reach the billing service.',
              children: [
                ErrorState(
                    message: '${snap.error}',
                    onRetry: () async => _reload()),
              ]);
        }
        final sub = snap.data!;
        return WealthPage(
          title: 'Subscription & billing',
          subtitle: 'Current tier on this account.',
          children: [
            SoftCard(
              color: sub.status == 'active' ? LG.sageSoft : LG.white,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_tierLabel(sub.tier),
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text('Status: ${sub.status}',
                        style:
                            const TextStyle(color: LG.muted, fontSize: 12)),
                    if (sub.currentPeriodEnd != null) ...[
                      const SizedBox(height: 4),
                      Text('Renews ${LG.date(sub.currentPeriodEnd!)}',
                          style: const TextStyle(
                              color: LG.muted, fontSize: 12)),
                    ],
                    if (sub.provider != null) ...[
                      const SizedBox(height: 4),
                      Text('Provider: ${sub.provider}',
                          style: const TextStyle(
                              color: LG.muted, fontSize: 12)),
                    ],
                  ]),
            ),
            const SizedBox(height: 22),
            const SectionTitle('What this tier covers'),
            SoftCard(
                child: Column(children: [
              InfoLabel(
                  label: 'Attachment quota', value: _quotaLabel(sub.tier)),
              const InfoLabel(label: 'Multi-device sync', value: 'Included'),
              const InfoLabel(
                  label: 'Audit trail + anchors', value: 'Included'),
              InfoLabel(
                  label: 'Bank-feed aggregation',
                  value: sub.tier == 'free' ? 'Not included' : 'Included'),
            ])),
            const SizedBox(height: 22),
            const Text(
                'Changes take effect at the start of the next billing period. Payment provider interactions remain subject to local law.',
                style:
                    TextStyle(color: LG.muted, fontSize: 12, height: 1.5)),
          ],
        );
      },
    );
  }

  static String _tierLabel(String tier) {
    switch (tier) {
      case 'family':
        return 'Family';
      case 'legacy':
        return 'Legacy';
      case 'heritage':
        return 'Heritage';
      default:
        return 'Free';
    }
  }

  static String _quotaLabel(String tier) {
    switch (tier) {
      case 'family':
      case 'legacy':
        return '10 GB';
      case 'heritage':
        return '2 GB';
      default:
        return '100 MB';
    }
  }
}

/// The original hard-coded panel. Still shown when the device was built
/// without a backend URL so the user is never misled about what the
/// preview can actually do.
class _SubscriptionDesignPreview extends StatelessWidget {
  const _SubscriptionDesignPreview();
  @override
  Widget build(BuildContext context) => const WealthPage(
          title: 'Subscription & billing',
          subtitle: 'How LonyoGang will offer ongoing access.',
          children: [
            SoftCard(
                color: LG.sageSoft,
                child: Row(children: [
                  Icon(Icons.info_outline, color: LG.sage),
                  SizedBox(width: 12),
                  Expanded(
                      child: Text(
                          'Payments are not connected in this preview. No subscription or charge has been created.',
                          style: TextStyle(
                              color: LG.muted, fontSize: 12, height: 1.5))),
                ])),
            SizedBox(height: 22),
            SectionTitle('Planned personal portfolio access'),
            SoftCard(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Personal wealth tracking',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800)),
                  SizedBox(height: 12),
                  InfoLabel(label: 'Owner', value: 'One personal portfolio'),
                  InfoLabel(
                      label: 'Assets & net worth',
                      value: 'Included in design'),
                  InfoLabel(
                      label: 'Properties & savings',
                      value: 'Included in design'),
                  InfoLabel(
                      label: 'Legacy planning',
                      value: 'Included in design'),
                  InfoLabel(label: 'Billing price', value: 'Not finalized'),
                  InfoLabel(
                      label: 'Payment service', value: 'Not available'),
                ])),
            SizedBox(height: 22),
            Text(
                'Prices, billing cycles, eligibility and cancellation terms must be approved before paid subscriptions can be offered.',
                style: TextStyle(color: LG.muted, fontSize: 12, height: 1.5)),
          ]);
}

class HelpCenterScreen extends StatefulWidget {
  const HelpCenterScreen({super.key});
  @override State<HelpCenterScreen> createState()=>_HelpCenterScreenState();
}
class _HelpCenterScreenState extends State<HelpCenterScreen> {
  final _search = TextEditingController();
  @override void dispose() { _search.dispose(); super.dispose(); }
  static const _faqs = <(String,String)>[
    ('How is net worth calculated?','Net worth equals your attributable recorded assets minus all active liabilities, including any linked mortgage just once.'),
    ('Are property values verified?','No. Values are manually entered and tagged with dates and source information.'),
    ('Does LonyoGang hold my money?','No. It is a tracking and personal record-keeping application, not a bank or broker.'),
    ('What does the Stale badge mean on an asset?','The recorded valuation is more than 12 months old. Record a fresh valuation to clear the flag; the old history is kept for TWR and XIRR.'),
    ('How do TWR and XIRR differ?','Time-weighted return (TWR) uses only your dated valuations, so contributions and withdrawals do not distort it. XIRR folds contributions, distributions and the current value together, giving a money-weighted return. Both appear on the Performance screen for each asset.'),
    ('What is the target allocation screen for?','Set a target weight for each asset in basis points (100% = 10,000 bps). Drift shows how far actual holdings are from the plan without changing any value.'),
    ('Can I attach files to a document record?','Yes. Open a document, asset, transaction, or expense and attach a file or scanned receipt. Files are AES-GCM encrypted under your vault key and SHA-256 verified on every read.'),
    ('What does enabling encryption actually protect?','We derive an AES-GCM 256 key from your passphrase with PBKDF2-HMAC-SHA-256 (120k iterations). The portfolio payload and all attachments on disk are then ciphertext. Biometric unlock wraps your passphrase under a hardware-backed OS keystore key.'),
    ('What happens if I forget my passphrase?','Without Shamir recovery enrolled on an online account, encrypted local data cannot be recovered. Keep an unencrypted JSON export (Settings → Export) or your printed Shamir recovery share in a safe physical location.'),
    ('How do scheduled contributions work?','Each schedule has a next-fire date and a frequency. Tap Post now to append a normal ledger contribution and advance the next-fire date. Reversals still work on the posted entries.'),
    ('Can I transfer assets to beneficiaries?','No. Legacy planning entries are non-binding notes and cannot transfer ownership.'),
    ('How do I start over on this device?','Settings → Reset portfolio wipes every record, deletes encrypted attachments and disables the passphrase. There is no undo, so export first if you want a backup.'),
  ];
  @override Widget build(BuildContext context){
    final q = _search.text.trim().toLowerCase();
    final matched = _faqs.where((qa) => q.isEmpty || qa.$1.toLowerCase().contains(q) || qa.$2.toLowerCase().contains(q)).toList();
    return WealthPage(title:'Help & guidance',
      subtitle:'Answers to common questions about the portfolio.',children:[
      TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search, color: LG.sage),
          hintText: 'Search help topics',
        ),
      ),
      const SizedBox(height: 14),
      if (matched.isEmpty)
        const EmptySection(title: 'No matching help articles', detail: 'Try a different keyword.')
      else SoftCard(child:Column(children:[
        for(final qa in matched)ExpansionTile(title:Text(qa.$1,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:14)),
          iconColor:LG.sage,collapsedIconColor:LG.muted,tilePadding:EdgeInsets.zero,
          childrenPadding:const EdgeInsets.only(bottom:16),
          children:[Align(alignment:Alignment.centerLeft,child:Text(qa.$2,
            style:const TextStyle(color:LG.muted,fontSize:13,height:1.5)))]),
      ])),const SizedBox(height:20),
      OutlinedButton.icon(onPressed:()async{
        await Clipboard.setData(const ClipboardData(text:'LonyoGang Heritage support'));
        if(context.mounted){ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text('Feedback subject copied. Use your preferred support channel.')));}
      },icon:const Icon(Icons.copy_outlined),label:const Text('Copy feedback subject')),
    ]);
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override Widget build(BuildContext context)=>const WealthPage(title:'About LonyoGang',
    subtitle:'Your wealth and what it means for tomorrow.',children:[
    Center(child:BrandMark(height:58)),SizedBox(height:26),
    SoftCard(child:Text(
      'LonyoGang combines the Acholi words Lonyo (wealth) and Gang (home). The traditional granary symbolizes stewardship, family assets and lasting heritage.',
      style:TextStyle(fontSize:14,height:1.65))),
    SizedBox(height:18),SectionTitle('Product purpose'),
    SoftCard(child:Column(children:[
      InfoLabel(label:'Product',value:'LonyoGang Heritage'),
      InfoLabel(label:'Version',value:'0.5.5'),
      InfoLabel(label:'Financial reporting',value:'UGX'),
      InfoLabel(label:'Data protection officer',value:'privacy@lonyogang.com'),
      InfoLabel(label:'Main use',value:'Personal wealth records'),
    ])),SizedBox(height:18),
    Text('The app does not provide custody, investments, financial advice, property conveyancing or legal estate services.',
      style:TextStyle(color:LG.muted,fontSize:12,height:1.5)),
  ]);
}
