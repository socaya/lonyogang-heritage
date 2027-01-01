import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/finance.dart';
import '../domain/models.dart';

/// Supported report scopes that can be rendered to PDF, CSV, or plain text.
enum ReportKind {
  fullWealth,
  financialPosition,
  cashFlow,
  propertyIncome,
}

extension ReportKindMeta on ReportKind {
  String get title => switch (this) {
        ReportKind.fullWealth => 'Private Wealth Report',
        ReportKind.financialPosition => 'Statement of Financial Position',
        ReportKind.cashFlow => 'Cash Flow & Income Statement',
        ReportKind.propertyIncome => 'Property & Rental Income Statement',
      };

  String get fileSlug => switch (this) {
        ReportKind.fullWealth => 'wealth-report',
        ReportKind.financialPosition => 'financial-position',
        ReportKind.cashFlow => 'cash-flow',
        ReportKind.propertyIncome => 'property-income',
      };
}

/// Institutional report generator producing styled multi-section PDF documents,
/// RFC 4180 CSV datasets, and executive text summaries from [PortfolioState].
class ReportGenerator {
  ReportGenerator._();

  static const _navy = PdfColor.fromInt(0xFF102D3F);
  static const _gold = PdfColor.fromInt(0xFFB58A3A);
  static const _muted = PdfColor.fromInt(0xFF5A6B74);
  static const _line = PdfColor.fromInt(0xFFE2E7E4);
  static const _surface = PdfColor.fromInt(0xFFF6F8F7);
  static const _negative = PdfColor.fromInt(0xFFAB4E46);
  static const _onDarkMuted = PdfColor.fromInt(0xFFB8C7CE);
  static const _white = PdfColors.white;

  static String _money(int amount) =>
      'UGX ${NumberFormat('#,##0').format(amount)}';
  static String _date(DateTime d) => DateFormat('dd MMM yyyy').format(d);
  static String _isoDay(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  static String _periodLabel(int days) => switch (days) {
        0 => 'All recorded history',
        30 => 'Last 30 days',
        90 => 'Last 90 days',
        365 => 'Last 12 months',
        _ => 'Last $days days',
      };

  static String suggestedFilename(
    ReportKind kind, {
    required String extension,
    DateTime? generatedAt,
  }) {
    final stamp = _isoDay(generatedAt ?? DateTime.now());
    return 'lonyogang-${kind.fileSlug}-$stamp.$extension';
  }

  /// Generates a styled, branded A4 PDF report for the requested [kind].
  static Future<Uint8List> buildPdf(
    PortfolioState state, {
    required ReportKind kind,
    int periodDays = 365,
    DateTime? generatedAt,
  }) async {
    final now = generatedAt ?? DateTime.now();
    final fonts = await _loadFonts();
    final owner =
        state.ownerName.trim().isEmpty ? 'Private Portfolio' : state.ownerName.trim();
    final totals = computeTotals(state.assets, state.liabilities);
    final activeAssets = state.assets.where((a) => !a.archived).toList()
      ..sort((a, b) => b.attributableUgx.compareTo(a.attributableUgx));
    final activeDebts = state.liabilities.where((l) => !l.archived).toList()
      ..sort((a, b) => b.attributableUgx.compareTo(a.attributableUgx));

    final since = now.subtract(Duration(days: periodDays));
    final periodEvents = state.events
        .where((e) =>
            (periodDays == 0 || !e.occurredAt.isBefore(since)) &&
            e.kind != EventKind.reversal &&
            !eventIsReversed(e, state.events))
        .toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final periodExpenses = state.expenses
        .where((e) =>
            !e.archived && (periodDays == 0 || !e.occurredAt.isBefore(since)))
        .toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

    final doc = pw.Document(
      title: 'LonyoGang Heritage — ${kind.title}',
      author: owner,
      creator: 'LonyoGang Heritage',
      theme: fonts.theme,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 44),
        header: (ctx) => ctx.pageNumber == 1
            ? pw.SizedBox.shrink()
            : _runningHeader(kind.title, owner, now, fonts),
        footer: (ctx) => _footer(ctx, owner, now, fonts),
        build: (ctx) => [
          _masthead(kind, owner, now, periodDays, fonts),
          pw.SizedBox(height: 16),
          if (kind == ReportKind.fullWealth ||
              kind == ReportKind.financialPosition) ...[
            _executiveSummaryBand(totals, fonts),
            pw.SizedBox(height: 18),
            _sectionHeading('Statement of Financial Position', fonts),
            _positionTable(totals, fonts),
            pw.SizedBox(height: 18),
            _sectionHeading('Asset Allocation', fonts),
            _allocationTable(totals, fonts),
            pw.SizedBox(height: 18),
          ],
          if (kind == ReportKind.fullWealth ||
              kind == ReportKind.financialPosition) ...[
            _sectionHeading(
                'Assets Register (${activeAssets.length})', fonts),
            if (activeAssets.isEmpty)
              _emptyNote('No active assets recorded.', fonts)
            else
              _assetsTable(activeAssets, fonts),
            pw.SizedBox(height: 18),
            _sectionHeading(
                'Liabilities Register (${activeDebts.length})', fonts),
            if (activeDebts.isEmpty)
              _emptyNote('No active liabilities recorded.', fonts)
            else
              _liabilitiesTable(activeDebts, fonts),
            pw.SizedBox(height: 18),
          ],
          if (kind == ReportKind.fullWealth || kind == ReportKind.cashFlow) ...[
            _sectionHeading(
                'Cash Flow & Income (${_periodLabel(periodDays)})', fonts),
            _cashFlowSummaryTable(periodEvents, periodExpenses, fonts),
            if (periodEvents.isNotEmpty) ...[
              pw.SizedBox(height: 12),
              _eventsTable(periodEvents.take(40).toList(), fonts),
            ],
            if (periodExpenses.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              _sectionHeading(
                  'Daily Expenses (${periodExpenses.length})', fonts),
              _expensesTable(periodExpenses.take(30).toList(), fonts),
            ],
            pw.SizedBox(height: 18),
          ],
          if (kind == ReportKind.fullWealth ||
              kind == ReportKind.propertyIncome) ...[
            _sectionHeading(
                'Property & Rental Income (${_periodLabel(periodDays)})',
                fonts),
            _propertyIncomeTable(
                activeAssets, state.events, periodDays, now, fonts),
            pw.SizedBox(height: 18),
          ],
          if (kind == ReportKind.fullWealth) ...[
            _sectionHeading('Asset Return Measures', fonts),
            _returnsTable(activeAssets, state, now, fonts),
            pw.SizedBox(height: 18),
          ],
          _disclosureBox(fonts),
        ],
      ),
    );

    return doc.save();
  }

  /// Generates an RFC 4180 CSV spreadsheet for Excel / Google Sheets / advisors.
  static String buildCsv(
    PortfolioState state, {
    required ReportKind kind,
    int periodDays = 365,
    DateTime? generatedAt,
  }) {
    final now = generatedAt ?? DateTime.now();
    final owner =
        state.ownerName.trim().isEmpty ? 'Private Portfolio' : state.ownerName.trim();
    final totals = computeTotals(state.assets, state.liabilities);
    final rows = <List<String>>[
      ['Report', kind.title],
      ['Portfolio', owner],
      ['Generated', _date(now)],
      ['Currency', 'UGX'],
      [],
    ];

    if (kind == ReportKind.fullWealth || kind == ReportKind.financialPosition) {
      rows.addAll([
        ['SECTION', 'Statement of Financial Position'],
        ['Line Item', 'Amount (UGX)'],
        ['Investments', totals.investments.toString()],
        ['Savings', totals.savings.toString()],
        ['Attributable Property', totals.property.toString()],
        ['Other Assets', totals.other.toString()],
        ['Total Gross Assets', totals.grossAssets.toString()],
        ['Total Liabilities', totals.liabilities.toString()],
        ['Net Worth', totals.netWorth.toString()],
        [],
        ['SECTION', 'Assets Register'],
        [
          'Name',
          'Class',
          'Category',
          'Institution',
          'Full Value (UGX)',
          'Ownership (%)',
          'Attributable Value (UGX)',
          'Valuation Date',
          'Status',
        ],
      ]);
      for (final a in state.assets.where((x) => !x.archived)) {
        rows.add([
          a.name,
          a.kind.name,
          a.category,
          a.institution,
          a.valueUgx.toString(),
          (a.ownershipBps / 100).toStringAsFixed(2),
          a.attributableUgx.toString(),
          _isoDay(a.valuedAt),
          a.status.name,
        ]);
      }
      rows.addAll([
        [],
        ['SECTION', 'Liabilities Register'],
        [
          'Name',
          'Category',
          'Lender',
          'Outstanding (UGX)',
          'Ownership (%)',
          'Attributable (UGX)',
          'As Of',
        ],
      ]);
      for (final l in state.liabilities.where((x) => !x.archived)) {
        rows.add([
          l.name,
          l.category,
          l.lender,
          l.outstandingUgx.toString(),
          (l.ownershipBps / 100).toStringAsFixed(2),
          l.attributableUgx.toString(),
          _isoDay(l.asOf),
        ]);
      }
      rows.add([]);
    }

    if (kind == ReportKind.fullWealth || kind == ReportKind.cashFlow) {
      final since = now.subtract(Duration(days: periodDays));
      final events = state.events
          .where((e) =>
              (periodDays == 0 || !e.occurredAt.isBefore(since)) &&
              e.kind != EventKind.reversal &&
              !eventIsReversed(e, state.events))
          .toList()
        ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      rows.addAll([
        ['SECTION', 'Ledger Cash Flow (${_periodLabel(periodDays)})'],
        ['Date', 'Type', 'Description', 'Amount (UGX)', 'Notes'],
      ]);
      for (final e in events) {
        rows.add([
          _isoDay(e.occurredAt),
          e.kind.name,
          e.description,
          e.amountUgx.toString(),
          e.notes,
        ]);
      }
      rows.add([]);
      final expenses = state.expenses
          .where((e) =>
              !e.archived && (periodDays == 0 || !e.occurredAt.isBefore(since)))
          .toList()
        ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      rows.addAll([
        ['SECTION', 'Daily Expenses (${_periodLabel(periodDays)})'],
        ['Date', 'Category', 'Description', 'Merchant', 'Method', 'Amount (UGX)'],
      ]);
      for (final ex in expenses) {
        rows.add([
          _isoDay(ex.occurredAt),
          ex.category,
          ex.description,
          ex.merchant,
          ex.paymentMethod,
          ex.amountUgx.toString(),
        ]);
      }
      rows.add([]);
    }

    if (kind == ReportKind.fullWealth || kind == ReportKind.propertyIncome) {
      final since = now.subtract(Duration(days: periodDays));
      final props = state.assets
          .where((a) => !a.archived && a.kind == AssetKind.property)
          .toList();
      rows.addAll([
        ['SECTION', 'Property Income (${_periodLabel(periodDays)})'],
        ['Property', 'Rent Received (UGX)', 'Property Costs (UGX)', 'Net Income (UGX)'],
      ]);
      for (final p in props) {
        final entries = state.events.where((e) =>
            e.assetId == p.id &&
            (periodDays == 0 || !e.occurredAt.isBefore(since)) &&
            e.kind != EventKind.reversal &&
            !eventIsReversed(e, state.events));
        final rent = entries
            .where((e) => e.kind == EventKind.rent)
            .fold<int>(0, (s, e) => s + e.amountUgx);
        final costs = entries
            .where((e) =>
                [EventKind.expense, EventKind.fee, EventKind.tax].contains(e.kind))
            .fold<int>(0, (s, e) => s + e.amountUgx);
        rows.add([
          p.name,
          rent.toString(),
          costs.toString(),
          (rent - costs).toString(),
        ]);
      }
    }

    return rows.map((r) => r.map(_csvEscape).join(',')).join('\r\n');
  }

  /// Generates a clean executive plain-text summary suitable for Email,
  /// WhatsApp, messaging apps, or clipboard sharing.
  static String buildTextSummary(
    PortfolioState state, {
    required ReportKind kind,
    int periodDays = 365,
    DateTime? generatedAt,
  }) {
    final now = generatedAt ?? DateTime.now();
    final owner =
        state.ownerName.trim().isEmpty ? 'Private Portfolio' : state.ownerName.trim();
    final totals = computeTotals(state.assets, state.liabilities);
    final buf = StringBuffer()
      ..writeln('LONYOGANG HERITAGE — ${kind.title.toUpperCase()}')
      ..writeln('Portfolio: $owner')
      ..writeln('As of: ${_date(now)}')
      ..writeln('────────────────────────────────────────');

    if (kind == ReportKind.fullWealth || kind == ReportKind.financialPosition) {
      buf
        ..writeln('Net Worth:          ${_money(totals.netWorth)}')
        ..writeln('Gross Assets:       ${_money(totals.grossAssets)}')
        ..writeln('Total Liabilities:  ${_money(totals.liabilities)}')
        ..writeln('')
        ..writeln('Allocation:')
        ..writeln('  • Investments:    ${_money(totals.investments)}')
        ..writeln('  • Property:       ${_money(totals.property)}')
        ..writeln('  • Savings:        ${_money(totals.savings)}')
        ..writeln('  • Other assets:   ${_money(totals.other)}');
    }

    if (kind == ReportKind.fullWealth || kind == ReportKind.cashFlow) {
      final since = now.subtract(Duration(days: periodDays));
      final shown = state.events
          .where((e) =>
              (periodDays == 0 || !e.occurredAt.isBefore(since)) &&
              e.kind != EventKind.reversal &&
              !eventIsReversed(e, state.events))
          .toList();
      final income = shown
          .where((e) => [EventKind.dividend, EventKind.interest, EventKind.rent]
              .contains(e.kind))
          .fold<int>(0, (s, e) => s + e.amountUgx);
      final costs = shown
          .where((e) =>
              [EventKind.fee, EventKind.tax, EventKind.expense].contains(e.kind))
          .fold<int>(0, (s, e) => s + e.amountUgx);
      final expenses = state.expenses
          .where((e) =>
              !e.archived && (periodDays == 0 || !e.occurredAt.isBefore(since)))
          .fold<int>(0, (s, e) => s + e.amountUgx);
      buf
        ..writeln('')
        ..writeln('Cash Flow (${_periodLabel(periodDays)}):')
        ..writeln('  • Income (div/int/rent):  ${_money(income)}')
        ..writeln('  • Ledger costs/fees/tax:  ${_money(costs)}')
        ..writeln('  • Daily expenses:         ${_money(expenses)}')
        ..writeln('  • Net external inflow:    ${_money(externalContributions(shown))}');
    }

    if (kind == ReportKind.propertyIncome) {
      final since = now.subtract(Duration(days: periodDays));
      final props = state.assets
          .where((a) => !a.archived && a.kind == AssetKind.property)
          .toList();
      buf.writeln('Property Income (${_periodLabel(periodDays)}):');
      if (props.isEmpty) {
        buf.writeln('  No properties recorded.');
      } else {
        for (final p in props) {
          final entries = state.events.where((e) =>
              e.assetId == p.id &&
              (periodDays == 0 || !e.occurredAt.isBefore(since)) &&
              e.kind != EventKind.reversal &&
              !eventIsReversed(e, state.events));
          final rent = entries
              .where((e) => e.kind == EventKind.rent)
              .fold<int>(0, (s, e) => s + e.amountUgx);
          final costs = entries
              .where((e) => [EventKind.expense, EventKind.fee, EventKind.tax]
                  .contains(e.kind))
              .fold<int>(0, (s, e) => s + e.amountUgx);
          buf.writeln(
              '  • ${p.name}: Net ${_money(rent - costs)} (Rent ${_money(rent)}, Costs ${_money(costs)})');
        }
      }
    }

    buf
      ..writeln('')
      ..writeln(
          'Note: Based on user-recorded balances and estimates. Not a bank statement or certified valuation.');
    return buf.toString().trimRight();
  }

  static String _csvEscape(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  // ── PDF Visual Components ─────────────────────────────────────────────────

  static pw.Widget _masthead(
    ReportKind kind,
    String owner,
    DateTime now,
    int periodDays,
    _PdfFonts fonts,
  ) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Row(children: [
                _vectorEmblem(26),
                pw.SizedBox(width: 8),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.RichText(
                      text: pw.TextSpan(
                        children: [
                          pw.TextSpan(
                            text: 'LONYO',
                            style: pw.TextStyle(
                              font: fonts.displayBold,
                              fontSize: 13,
                              color: _navy,
                            ),
                          ),
                          pw.TextSpan(
                            text: 'GANG',
                            style: pw.TextStyle(
                              font: fonts.displayBold,
                              fontSize: 13,
                              color: _gold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.Text(
                      'HERITAGE',
                      style: pw.TextStyle(
                        font: fonts.uiSemi,
                        fontSize: 6.5,
                        color: _muted,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
              ]),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    owner,
                    style: pw.TextStyle(
                        font: fonts.uiSemi, fontSize: 9.5, color: _navy),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Prepared ${_date(now)} · UGX',
                    style: pw.TextStyle(
                        font: fonts.uiRegular, fontSize: 8.5, color: _muted),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(height: 1, color: _line),
          pw.SizedBox(height: 12),
          pw.Text(
            kind.title,
            style: pw.TextStyle(
              font: fonts.displayBold,
              fontSize: 18,
              color: _navy,
            ),
          ),
          if (kind == ReportKind.cashFlow ||
              kind == ReportKind.propertyIncome) ...[
            pw.SizedBox(height: 3),
            pw.Text(
              'Reporting period: ${_periodLabel(periodDays)}',
              style: pw.TextStyle(
                  font: fonts.uiRegular, fontSize: 9, color: _muted),
            ),
          ],
        ],
      );

  static pw.Widget _vectorEmblem(double size) => pw.CustomPaint(
        size: PdfPoint(size, size),
        painter: (canvas, pt) {
          final w = pt.x;
          final h = pt.y;
          double x(double u) => u * w;
          double y(double v) => (1 - v) * h;

          // Apex diamond finial (gold)
          canvas
            ..setFillColor(_gold)
            ..moveTo(x(0.50), y(0.05))
            ..lineTo(x(0.56), y(0.14))
            ..lineTo(x(0.50), y(0.19))
            ..lineTo(x(0.44), y(0.14))
            ..closePath()
            ..fillPath();

          // Conical architectural roof (gold)
          canvas
            ..setFillColor(_gold)
            ..moveTo(x(0.50), y(0.20))
            ..lineTo(x(0.92), y(0.47))
            ..lineTo(x(0.84), y(0.50))
            ..lineTo(x(0.16), y(0.50))
            ..lineTo(x(0.08), y(0.47))
            ..closePath()
            ..fillPath();

          // Vault body (navy)
          canvas
            ..setFillColor(_navy)
            ..moveTo(x(0.21), y(0.53))
            ..lineTo(x(0.79), y(0.53))
            ..lineTo(x(0.74), y(0.82))
            ..lineTo(x(0.26), y(0.82))
            ..closePath()
            ..fillPath();

          // 3 weave lines (white)
          canvas
            ..setStrokeColor(_white)
            ..setLineWidth(size * 0.032);
          for (final row in [
            (0.61, 0.27),
            (0.69, 0.29),
            (0.76, 0.30),
          ]) {
            canvas
              ..moveTo(x(row.$2), y(row.$1))
              ..lineTo(x(1 - row.$2), y(row.$1))
              ..strokePath();
          }

          // Twin pillars (navy)
          canvas
            ..setFillColor(_navy)
            ..drawRect(x(0.32), y(0.91), x(0.08), y(0.84) - y(0.91))
            ..drawRect(x(0.60), y(0.91), x(0.08), y(0.84) - y(0.91))
            ..fillPath();

          // Ground plinth (gold)
          canvas
            ..setFillColor(_gold)
            ..drawRect(x(0.18), y(0.96), x(0.64), y(0.93) - y(0.96))
            ..fillPath();
        },
      );

  static pw.Widget _runningHeader(
    String title,
    String owner,
    DateTime now,
    _PdfFonts fonts,
  ) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 12),
        padding: const pw.EdgeInsets.only(bottom: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.7)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'LONYOGANG HERITAGE · $title',
              style: pw.TextStyle(
                  font: fonts.uiSemi, fontSize: 8, color: _muted, letterSpacing: 0.5),
            ),
            pw.Text(
              '$owner · ${_date(now)}',
              style: pw.TextStyle(
                  font: fonts.uiRegular, fontSize: 8, color: _muted),
            ),
          ],
        ),
      );

  static pw.Widget _footer(
    pw.Context ctx,
    String owner,
    DateTime now,
    _PdfFonts fonts,
  ) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 10),
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _line, width: 0.7)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Confidential · $owner · ${_date(now)}',
              style: pw.TextStyle(
                  font: fonts.uiRegular, fontSize: 7.5, color: _muted),
            ),
            pw.Text(
              'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: pw.TextStyle(
                  font: fonts.uiRegular, fontSize: 7.5, color: _muted),
            ),
          ],
        ),
      );

  static pw.Widget _executiveSummaryBand(
    WealthTotals totals,
    _PdfFonts fonts,
  ) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: const pw.BoxDecoration(
          color: _navy,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _heroMetric('NET WORTH', _money(totals.netWorth), fonts,
                large: true),
            _heroMetric('GROSS ASSETS', _money(totals.grossAssets), fonts),
            _heroMetric('LIABILITIES', _money(totals.liabilities), fonts),
          ],
        ),
      );

  static pw.Widget _heroMetric(
    String label,
    String value,
    _PdfFonts fonts, {
    bool large = false,
  }) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              font: fonts.uiSemi,
              fontSize: 7.5,
              color: _onDarkMuted,
              letterSpacing: 0.8,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: pw.TextStyle(
              font: fonts.displayBold,
              fontSize: large ? 15 : 11.5,
              color: _white,
            ),
          ),
        ],
      );

  static pw.Widget _sectionHeading(String text, _PdfFonts fonts) =>
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(
          text,
          style: pw.TextStyle(
            font: fonts.displayBold,
            fontSize: 11.5,
            color: _navy,
          ),
        ),
      );

  static pw.Widget _emptyNote(String text, _PdfFonts fonts) => pw.Text(
        text,
        style: pw.TextStyle(font: fonts.uiRegular, fontSize: 9, color: _muted),
      );

  static pw.Widget _positionTable(WealthTotals totals, _PdfFonts fonts) =>
      _kvTable(
        [
          ('Investments', _money(totals.investments), false, _navy),
          ('Savings', _money(totals.savings), false, _navy),
          ('Attributable Property', _money(totals.property), false, _navy),
          ('Other Assets', _money(totals.other), false, _navy),
          ('Total Gross Assets', _money(totals.grossAssets), true, _navy),
          (
            'Loans & Mortgages',
            totals.liabilities > 0
                ? '- ${_money(totals.liabilities)}'
                : _money(0),
            false,
            totals.liabilities > 0 ? _negative : _navy,
          ),
          ('Net Worth', _money(totals.netWorth), true, _navy),
        ],
        fonts,
      );

  static pw.Widget _allocationTable(WealthTotals totals, _PdfFonts fonts) {
    final gross = totals.grossAssets;
    String pct(int v) =>
        gross <= 0 ? '0.0%' : '${((v / gross) * 100).toStringAsFixed(1)}%';
    return _dataTable(
      headers: const ['Asset Class', 'Attributable Value', 'Share'],
      alignments: const [
        pw.Alignment.centerLeft,
        pw.Alignment.centerRight,
        pw.Alignment.centerRight,
      ],
      rows: [
        ['Investments', _money(totals.investments), pct(totals.investments)],
        ['Property', _money(totals.property), pct(totals.property)],
        ['Savings', _money(totals.savings), pct(totals.savings)],
        ['Other Assets', _money(totals.other), pct(totals.other)],
      ],
      fonts: fonts,
    );
  }

  static pw.Widget _assetsTable(List<WealthAsset> assets, _PdfFonts fonts) =>
      _dataTable(
        headers: const ['Asset', 'Class', 'Valued', 'Share', 'Attributable'],
        alignments: const [
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerRight,
          pw.Alignment.centerRight,
        ],
        rows: [
          for (final a in assets)
            [
              a.name,
              a.category.isNotEmpty ? a.category : a.kind.name,
              _date(a.valuedAt),
              '${(a.ownershipBps / 100).toStringAsFixed(0)}%',
              _money(a.attributableUgx),
            ],
        ],
        fonts: fonts,
      );

  static pw.Widget _liabilitiesTable(
    List<Liability> debts,
    _PdfFonts fonts,
  ) =>
      _dataTable(
        headers: const ['Liability', 'Lender', 'As Of', 'Share', 'Attributable'],
        alignments: const [
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerRight,
          pw.Alignment.centerRight,
        ],
        rows: [
          for (final l in debts)
            [
              l.name,
              l.lender.isEmpty ? '—' : l.lender,
              _date(l.asOf),
              '${(l.ownershipBps / 100).toStringAsFixed(0)}%',
              _money(l.attributableUgx),
            ],
        ],
        fonts: fonts,
      );

  static pw.Widget _cashFlowSummaryTable(
    List<LedgerEvent> events,
    List<ExpenseRecord> expenses,
    _PdfFonts fonts,
  ) {
    final income = events
        .where((e) => [EventKind.dividend, EventKind.interest, EventKind.rent]
            .contains(e.kind))
        .fold<int>(0, (s, e) => s + e.amountUgx);
    final costs = events
        .where((e) =>
            [EventKind.fee, EventKind.tax, EventKind.expense].contains(e.kind))
        .fold<int>(0, (s, e) => s + e.amountUgx);
    final daily = expenses.fold<int>(0, (s, e) => s + e.amountUgx);
    return _kvTable(
      [
        ('Dividends, Interest & Rent', _money(income), false, _navy),
        ('Ledger Costs, Fees & Taxes', _money(costs), false,
            costs > 0 ? _negative : _navy),
        ('Recorded Net Income', _money(income - costs), true, _navy),
        ('Daily Expenses Logged', _money(daily), false,
            daily > 0 ? _negative : _navy),
        ('Net External Contributions',
            _money(externalContributions(events)), false, _navy),
      ],
      fonts,
    );
  }

  static pw.Widget _eventsTable(List<LedgerEvent> events, _PdfFonts fonts) =>
      _dataTable(
        headers: const ['Date', 'Type', 'Description', 'Amount'],
        alignments: const [
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerRight,
        ],
        rows: [
          for (final e in events)
            [_date(e.occurredAt), e.kind.name, e.description, _money(e.amountUgx)],
        ],
        fonts: fonts,
      );

  static pw.Widget _expensesTable(
    List<ExpenseRecord> expenses,
    _PdfFonts fonts,
  ) =>
      _dataTable(
        headers: const ['Date', 'Category', 'Description', 'Amount'],
        alignments: const [
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerRight,
        ],
        rows: [
          for (final ex in expenses)
            [
              _date(ex.occurredAt),
              ex.category,
              ex.description,
              _money(ex.amountUgx),
            ],
        ],
        fonts: fonts,
      );

  static pw.Widget _propertyIncomeTable(
    List<WealthAsset> activeAssets,
    List<LedgerEvent> allEvents,
    int periodDays,
    DateTime now,
    _PdfFonts fonts,
  ) {
    final props =
        activeAssets.where((a) => a.kind == AssetKind.property).toList();
    if (props.isEmpty) return _emptyNote('No properties recorded.', fonts);
    final since = now.subtract(Duration(days: periodDays));
    return _dataTable(
      headers: const ['Property', 'Rent Received', 'Property Costs', 'Net Income'],
      alignments: const [
        pw.Alignment.centerLeft,
        pw.Alignment.centerRight,
        pw.Alignment.centerRight,
        pw.Alignment.centerRight,
      ],
      rows: [
        for (final p in props)
          () {
            final entries = allEvents.where((e) =>
                e.assetId == p.id &&
                (periodDays == 0 || !e.occurredAt.isBefore(since)) &&
                e.kind != EventKind.reversal &&
                !eventIsReversed(e, allEvents));
            final rent = entries
                .where((e) => e.kind == EventKind.rent)
                .fold<int>(0, (s, e) => s + e.amountUgx);
            final costs = entries
                .where((e) => [EventKind.expense, EventKind.fee, EventKind.tax]
                    .contains(e.kind))
                .fold<int>(0, (s, e) => s + e.amountUgx);
            return [
              p.name,
              _money(rent),
              _money(costs),
              _money(rent - costs),
            ];
          }(),
      ],
      fonts: fonts,
    );
  }

  static pw.Widget _returnsTable(
    List<WealthAsset> activeAssets,
    PortfolioState state,
    DateTime now,
    _PdfFonts fonts,
  ) {
    final rows = activeAssets
        .map((a) => (a, assetReturns(a, state.valuations, state.events, now)))
        .where((r) => r.$2.hasAny)
        .toList();
    if (rows.isEmpty) {
      return _emptyNote(
        'Returns appear once an asset has at least two dated valuations or linked cashflows.',
        fonts,
      );
    }
    String pct(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(1)}%';
    return _dataTable(
      headers: const ['Asset', 'TWR (Annualized)', 'XIRR'],
      alignments: const [
        pw.Alignment.centerLeft,
        pw.Alignment.centerRight,
        pw.Alignment.centerRight,
      ],
      rows: [
        for (final r in rows) [r.$1.name, pct(r.$2.twr), pct(r.$2.xirr)],
      ],
      fonts: fonts,
    );
  }

  static pw.Widget _kvTable(
    List<(String, String, bool, PdfColor)> items,
    _PdfFonts fonts,
  ) =>
      pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _line, width: 0.7),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
        ),
        child: pw.Column(
          children: [
            for (var i = 0; i < items.length; i++)
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12, vertical: 6.5),
                decoration: pw.BoxDecoration(
                  color: items[i].$3 ? _surface : _white,
                  border: i < items.length - 1
                      ? const pw.Border(
                          bottom: pw.BorderSide(color: _line, width: 0.6))
                      : null,
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      items[i].$1,
                      style: pw.TextStyle(
                        font: items[i].$3 ? fonts.uiSemi : fonts.uiRegular,
                        fontSize: 9,
                        color: items[i].$3 ? _navy : _muted,
                      ),
                    ),
                    pw.Text(
                      items[i].$2,
                      style: pw.TextStyle(
                        font: fonts.uiSemi,
                        fontSize: 9,
                        color: items[i].$4,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );

  static pw.Widget _dataTable({
    required List<String> headers,
    required List<pw.Alignment> alignments,
    required List<List<String>> rows,
    required _PdfFonts fonts,
  }) =>
      pw.Table(
        border: const pw.TableBorder(
          top: pw.BorderSide(color: _line, width: 0.7),
          bottom: pw.BorderSide(color: _line, width: 0.7),
          horizontalInside: pw.BorderSide(color: _line, width: 0.5),
        ),
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _surface),
            children: [
              for (var i = 0; i < headers.length; i++)
                pw.Container(
                  alignment: alignments[i],
                  padding: const pw.EdgeInsets.symmetric(
                      horizontal: 7, vertical: 6),
                  child: pw.Text(
                    headers[i],
                    style: pw.TextStyle(
                      font: fonts.uiSemi,
                      fontSize: 8,
                      color: _muted,
                    ),
                  ),
                ),
            ],
          ),
          for (final r in rows)
            pw.TableRow(
              children: [
                for (var i = 0; i < r.length; i++)
                  pw.Container(
                    alignment: alignments[i],
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 7, vertical: 5.5),
                    child: pw.Text(
                      r[i],
                      style: pw.TextStyle(
                        font: i == r.length - 1 ? fonts.uiSemi : fonts.uiRegular,
                        fontSize: 8.5,
                        color: _navy,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );

  static pw.Widget _disclosureBox(_PdfFonts fonts) => pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _surface,
          border: pw.Border.all(color: _line, width: 0.7),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
        ),
        child: pw.Text(
          'Basis of Preparation: Figures in this report reflect owner-entered balances, ownership shares, and recorded valuations in LonyoGang Heritage. This document is for personal wealth management only and does not constitute a bank statement, audited financial statement, certified property appraisal, or tax advice.',
          style: pw.TextStyle(
            font: fonts.uiRegular,
            fontSize: 7.5,
            color: _muted,
            lineSpacing: 1.4,
          ),
        ),
      );

  static Future<_PdfFonts> _loadFonts() async {
    try {
      final interReg =
          pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf'));
      final interSemi =
          pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
      final manropeBold =
          pw.Font.ttf(await rootBundle.load('assets/fonts/Manrope-Bold.ttf'));
      return _PdfFonts(
        uiRegular: interReg,
        uiSemi: interSemi,
        displayBold: manropeBold,
      );
    } catch (_) {
      return _PdfFonts(
        uiRegular: pw.Font.helvetica(),
        uiSemi: pw.Font.helveticaBold(),
        displayBold: pw.Font.helveticaBold(),
      );
    }
  }
}

class _PdfFonts {
  final pw.Font uiRegular;
  final pw.Font uiSemi;
  final pw.Font displayBold;
  const _PdfFonts({
    required this.uiRegular,
    required this.uiSemi,
    required this.displayBold,
  });

  pw.ThemeData get theme => pw.ThemeData.withFont(
        base: uiRegular,
        bold: uiSemi,
      );
}
