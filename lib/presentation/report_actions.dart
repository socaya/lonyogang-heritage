import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/design.dart';
import '../data/portfolio_store.dart';
import '../data/report_generator.dart';
import '../domain/models.dart';
import 'widgets.dart';

/// Compact monochrome report context bar offering Share, Send, Export, and
/// PDF preview actions directly on report screens.
class ReportContextBar extends StatelessWidget {
  final PortfolioStore store;
  final ReportKind kind;
  final int periodDays;
  const ReportContextBar({
    super.key,
    required this.store,
    required this.kind,
    this.periodDays = 365,
  });

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: _ContextActionTile(
            icon: Icons.picture_as_pdf_outlined,
            label: 'Preview',
            onTap: () => ReportActions.previewPdf(
              context,
              store: store,
              kind: kind,
              periodDays: periodDays,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ContextActionTile(
            icon: Icons.ios_share_rounded,
            label: 'Share',
            onTap: () => ReportActions.sharePdf(
              context,
              store: store,
              kind: kind,
              periodDays: periodDays,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ContextActionTile(
            icon: Icons.send_outlined,
            label: 'Send',
            onTap: () => ReportActions.sendReport(
              context,
              store: store,
              kind: kind,
              periodDays: periodDays,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ContextActionTile(
            icon: Icons.download_outlined,
            label: 'Export',
            onTap: () => showReportActionsSheet(
              context,
              store: store,
              kind: kind,
              periodDays: periodDays,
            ),
          ),
        ),
      ]);
}

/// Compact AppBar/header icon button that opens the full report actions sheet.
class ReportActionsButton extends StatelessWidget {
  final PortfolioStore store;
  final ReportKind kind;
  final int periodDays;
  const ReportActionsButton({
    super.key,
    required this.store,
    required this.kind,
    this.periodDays = 365,
  });

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Share, send or export report',
        onPressed: () => showReportActionsSheet(
          context,
          store: store,
          kind: kind,
          periodDays: periodDays,
        ),
        icon: const Icon(Icons.ios_share_rounded, color: LG.navy, size: 20),
      );
}

/// Opens an institutional bottom sheet exposing every context option for a
/// generated financial report: Preview PDF, Share PDF, Send via Email/Apps,
/// Export PDF, Export CSV, and Copy Text Summary.
Future<void> showReportActionsSheet(
  BuildContext context, {
  required PortfolioStore store,
  required ReportKind kind,
  int periodDays = 365,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kind.title, style: Theme.of(sheetCtx).textTheme.titleMedium),
              const SizedBox(height: 12),
              _SheetOption(
                icon: Icons.picture_as_pdf_outlined,
                label: 'Preview styled PDF',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ReportActions.previewPdf(
                    context,
                    store: store,
                    kind: kind,
                    periodDays: periodDays,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.ios_share_rounded,
                label: 'Share PDF report',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ReportActions.sharePdf(
                    context,
                    store: store,
                    kind: kind,
                    periodDays: periodDays,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.send_outlined,
                label: 'Send with executive summary',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ReportActions.sendReport(
                    context,
                    store: store,
                    kind: kind,
                    periodDays: periodDays,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.download_outlined,
                label: 'Export PDF to device',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ReportActions.exportPdf(
                    context,
                    store: store,
                    kind: kind,
                    periodDays: periodDays,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.table_chart_outlined,
                label: 'Export CSV spreadsheet',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ReportActions.exportCsv(
                    context,
                    store: store,
                    kind: kind,
                    periodDays: periodDays,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.copy_outlined,
                label: 'Copy text summary',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ReportActions.copySummary(
                    context,
                    store: store,
                    kind: kind,
                    periodDays: periodDays,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );

class ReportActions {
  ReportActions._();

  static Future<File> _writeTempFile(String filename, Uint8List bytes) async {
    final dir = await getTemporaryDirectory();
    final reportsDir = Directory('${dir.path}/lonyogang-reports');
    if (!reportsDir.existsSync()) reportsDir.createSync(recursive: true);
    final file = File('${reportsDir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> previewPdf(
    BuildContext context, {
    required PortfolioStore store,
    required ReportKind kind,
    int periodDays = 365,
  }) async {
    try {
      final bytes = await ReportGenerator.buildPdf(
        store.state,
        kind: kind,
        periodDays: periodDays,
      );
      final name = ReportGenerator.suggestedFilename(kind, extension: 'pdf');
      final file = await _writeTempFile(name, bytes);
      final result = await OpenFilex.open(file.path, type: 'application/pdf');
      if (!context.mounted) return;
      if (result.type != ResultType.done) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF saved at ${file.path}')),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open PDF: $e')),
      );
    }
  }

  static Future<void> sharePdf(
    BuildContext context, {
    required PortfolioStore store,
    required ReportKind kind,
    int periodDays = 365,
  }) async {
    try {
      final bytes = await ReportGenerator.buildPdf(
        store.state,
        kind: kind,
        periodDays: periodDays,
      );
      final name = ReportGenerator.suggestedFilename(kind, extension: 'pdf');
      final file = await _writeTempFile(name, bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: name)],
        subject: 'LonyoGang Heritage — ${kind.title}',
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share report: $e')),
      );
    }
  }

  static Future<void> sendReport(
    BuildContext context, {
    required PortfolioStore store,
    required ReportKind kind,
    int periodDays = 365,
  }) async {
    try {
      final bytes = await ReportGenerator.buildPdf(
        store.state,
        kind: kind,
        periodDays: periodDays,
      );
      final summary = ReportGenerator.buildTextSummary(
        store.state,
        kind: kind,
        periodDays: periodDays,
      );
      final name = ReportGenerator.suggestedFilename(kind, extension: 'pdf');
      final file = await _writeTempFile(name, bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: name)],
        subject: 'LonyoGang Heritage — ${kind.title}',
        text: summary,
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send report: $e')),
      );
    }
  }

  static Future<void> exportPdf(
    BuildContext context, {
    required PortfolioStore store,
    required ReportKind kind,
    int periodDays = 365,
  }) async {
    try {
      final bytes = await ReportGenerator.buildPdf(
        store.state,
        kind: kind,
        periodDays: periodDays,
      );
      final name = ReportGenerator.suggestedFilename(kind, extension: 'pdf');
      String? savedPath;
      var cancelled = false;
      try {
        savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'Export ${kind.title}',
          fileName: name,
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (savedPath == null) cancelled = true;
      } on UnsupportedError {
        savedPath = null;
      } catch (_) {
        savedPath = null;
      }
      if (cancelled) return;
      if (savedPath == null) {
        final docs = await getApplicationDocumentsDirectory();
        final file = File('${docs.path}/$name');
        await file.writeAsBytes(bytes, flush: true);
        savedPath = file.path;
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported $name')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export PDF: $e')),
      );
    }
  }

  static Future<void> exportCsv(
    BuildContext context, {
    required PortfolioStore store,
    required ReportKind kind,
    int periodDays = 365,
  }) async {
    try {
      final csv = ReportGenerator.buildCsv(
        store.state,
        kind: kind,
        periodDays: periodDays,
      );
      final bytes = Uint8List.fromList(utf8.encode(csv));
      final name = ReportGenerator.suggestedFilename(kind, extension: 'csv');
      final file = await _writeTempFile(name, bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv', name: name)],
        subject: 'LonyoGang Heritage — ${kind.title} (CSV)',
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export CSV: $e')),
      );
    }
  }

  static Future<void> copySummary(
    BuildContext context, {
    required PortfolioStore store,
    required ReportKind kind,
    int periodDays = 365,
  }) async {
    final summary = ReportGenerator.buildTextSummary(
      store.state,
      kind: kind,
      periodDays: periodDays,
    );
    await Clipboard.setData(ClipboardData(text: summary));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Report summary copied to clipboard')),
    );
  }
}

class _ContextActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ContextActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => SoftCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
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
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: LG.navy,
                ),
              ),
            ),
          ],
        ),
      );
}

class _SheetOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SheetOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: LG.navy, size: 20),
        title: Text(
          label,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: LG.navy,
          ),
        ),
        trailing: const Icon(Icons.chevron_right, color: LG.muted, size: 18),
        onTap: onTap,
      );
}

/// Compact 4-tile monochrome context bar for a generated single-expense PDF receipt.
class ExpenseReceiptContextBar extends StatelessWidget {
  final PortfolioStore store;
  final ExpenseRecord expense;
  const ExpenseReceiptContextBar({
    super.key,
    required this.store,
    required this.expense,
  });

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: _ContextActionTile(
            icon: Icons.picture_as_pdf_outlined,
            label: 'Preview',
            onTap: () => ExpenseReceiptActions.previewPdf(
              context,
              store: store,
              expense: expense,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ContextActionTile(
            icon: Icons.ios_share_rounded,
            label: 'Share',
            onTap: () => ExpenseReceiptActions.sharePdf(
              context,
              store: store,
              expense: expense,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ContextActionTile(
            icon: Icons.send_outlined,
            label: 'Send',
            onTap: () => ExpenseReceiptActions.sendReceipt(
              context,
              store: store,
              expense: expense,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ContextActionTile(
            icon: Icons.download_outlined,
            label: 'Export',
            onTap: () => showExpenseReceiptSheet(
              context,
              store: store,
              expense: expense,
            ),
          ),
        ),
      ]);
}

/// Opens a bottom sheet exposing every context option for a generated expense
/// receipt: Preview PDF, Share PDF, Send with text, Export PDF to device,
/// Save PDF as encrypted attachment on this expense, and Copy text receipt.
Future<void> showExpenseReceiptSheet(
  BuildContext context, {
  required PortfolioStore store,
  required ExpenseRecord expense,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Receipt · ${expense.effectiveReceiptNumber}',
                style: Theme.of(sheetCtx).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              _SheetOption(
                icon: Icons.picture_as_pdf_outlined,
                label: 'Preview PDF receipt',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ExpenseReceiptActions.previewPdf(
                    context,
                    store: store,
                    expense: expense,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.ios_share_rounded,
                label: 'Share PDF receipt',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ExpenseReceiptActions.sharePdf(
                    context,
                    store: store,
                    expense: expense,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.send_outlined,
                label: 'Send receipt with summary',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ExpenseReceiptActions.sendReceipt(
                    context,
                    store: store,
                    expense: expense,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.download_outlined,
                label: 'Export PDF to device',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ExpenseReceiptActions.exportPdf(
                    context,
                    store: store,
                    expense: expense,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.lock_outline,
                label: 'Save PDF as encrypted attachment',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ExpenseReceiptActions.attachGeneratedPdf(
                    context,
                    store: store,
                    expense: expense,
                  );
                },
              ),
              const Divider(),
              _SheetOption(
                icon: Icons.copy_outlined,
                label: 'Copy text receipt',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ExpenseReceiptActions.copyText(
                    context,
                    store: store,
                    expense: expense,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );

class ExpenseReceiptActions {
  ExpenseReceiptActions._();

  static Future<File> _writeTemp(String filename, Uint8List bytes) async {
    final dir = await getTemporaryDirectory();
    final reportsDir = Directory('${dir.path}/lonyogang-reports');
    if (!reportsDir.existsSync()) reportsDir.createSync(recursive: true);
    final file = File('${reportsDir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> previewPdf(
    BuildContext context, {
    required PortfolioStore store,
    required ExpenseRecord expense,
  }) async {
    try {
      final bytes = await ReportGenerator.buildExpenseReceiptPdf(
        expense,
        ownerName: store.state.ownerName,
      );
      final name = ReportGenerator.expenseReceiptFilename(expense);
      final file = await _writeTemp(name, bytes);
      final result = await OpenFilex.open(file.path, type: 'application/pdf');
      if (!context.mounted) return;
      if (result.type != ResultType.done) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Receipt saved at ${file.path}')),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not preview receipt: $e')),
      );
    }
  }

  static Future<void> sharePdf(
    BuildContext context, {
    required PortfolioStore store,
    required ExpenseRecord expense,
  }) async {
    try {
      final bytes = await ReportGenerator.buildExpenseReceiptPdf(
        expense,
        ownerName: store.state.ownerName,
      );
      final name = ReportGenerator.expenseReceiptFilename(expense);
      final file = await _writeTemp(name, bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: name)],
        subject: 'Expense Receipt — ${expense.description}',
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share receipt: $e')),
      );
    }
  }

  static Future<void> sendReceipt(
    BuildContext context, {
    required PortfolioStore store,
    required ExpenseRecord expense,
  }) async {
    try {
      final bytes = await ReportGenerator.buildExpenseReceiptPdf(
        expense,
        ownerName: store.state.ownerName,
      );
      final summary = ReportGenerator.buildExpenseReceiptText(
        expense,
        ownerName: store.state.ownerName,
      );
      final name = ReportGenerator.expenseReceiptFilename(expense);
      final file = await _writeTemp(name, bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: name)],
        subject: 'Expense Receipt — ${expense.description}',
        text: summary,
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send receipt: $e')),
      );
    }
  }

  static Future<void> exportPdf(
    BuildContext context, {
    required PortfolioStore store,
    required ExpenseRecord expense,
  }) async {
    try {
      final bytes = await ReportGenerator.buildExpenseReceiptPdf(
        expense,
        ownerName: store.state.ownerName,
      );
      final name = ReportGenerator.expenseReceiptFilename(expense);
      String? savedPath;
      var cancelled = false;
      try {
        savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'Export Expense Receipt',
          fileName: name,
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (savedPath == null) cancelled = true;
      } on UnsupportedError {
        savedPath = null;
      } catch (_) {
        savedPath = null;
      }
      if (cancelled) return;
      if (savedPath == null) {
        final docs = await getApplicationDocumentsDirectory();
        final file = File('${docs.path}/$name');
        await file.writeAsBytes(bytes, flush: true);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported $name')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export receipt: $e')),
      );
    }
  }

  static Future<void> attachGeneratedPdf(
    BuildContext context, {
    required PortfolioStore store,
    required ExpenseRecord expense,
  }) async {
    try {
      final bytes = await ReportGenerator.buildExpenseReceiptPdf(
        expense,
        ownerName: store.state.ownerName,
      );
      final name = ReportGenerator.expenseReceiptFilename(expense);
      final ref = await store.writeExpenseReceipt(
        expenseId: expense.id,
        bytes: bytes,
        filename: name,
        mimeType: 'application/pdf',
      );
      await store.upsertExpense(expense.copyWith(receipt: ref));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Generated and attached $name')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not attach generated receipt: $e')),
      );
    }
  }

  static Future<void> copyText(
    BuildContext context, {
    required PortfolioStore store,
    required ExpenseRecord expense,
  }) async {
    final text = ReportGenerator.buildExpenseReceiptText(
      expense,
      ownerName: store.state.ownerName,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Receipt copied to clipboard')),
    );
  }
}
