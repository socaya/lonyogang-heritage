import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/finance.dart';
import '../domain/models.dart';
import '../domain/social_security.dart';

/// Supported report scopes that can be rendered to PDF, CSV, or plain text.
enum ReportKind {
  fullWealth,
  financialPosition,
  cashFlow,
  propertyIncome,
  expenses,
  legacyPacket,
}

extension ReportKindMeta on ReportKind {
  String get title => switch (this) {
        ReportKind.fullWealth => 'Private Wealth Report',
        ReportKind.financialPosition => 'Statement of Financial Position',
        ReportKind.cashFlow => 'Cash Flow & Income Statement',
        ReportKind.propertyIncome => 'Property & Rental Income Statement',
        ReportKind.expenses => 'Daily Expenses Statement',
        ReportKind.legacyPacket => 'Legacy Continuity Packet',
      };

  String get fileSlug => switch (this) {
        ReportKind.fullWealth => 'wealth-report',
        ReportKind.financialPosition => 'financial-position',
        ReportKind.cashFlow => 'cash-flow',
        ReportKind.propertyIncome => 'property-income',
        ReportKind.expenses => 'expenses-report',
        ReportKind.legacyPacket => 'legacy-continuity-packet',
      };
}

/// Institutional report generator producing styled multi-section PDF documents,
/// RFC 4180 CSV datasets, and executive text summaries from [PortfolioState].
class ReportGenerator {
  ReportGenerator._();

  static const _navy = PdfColor.fromInt(0xFF102D3F);
  static const _gold = PdfColor.fromInt(0xFFB58A3A);
  static const _sage = PdfColor.fromInt(0xFF62816B);
  static const _positive = PdfColor.fromInt(0xFF2E6F4E);
  static const _muted = PdfColor.fromInt(0xFF5A6B74);
  static const _line = PdfColor.fromInt(0xFFE2E7E4);
  static const _surface = PdfColor.fromInt(0xFFF6F8F7);
  static const _negative = PdfColor.fromInt(0xFFAB4E46);
  static const _onDarkMuted = PdfColor.fromInt(0xFFB8C7CE);
  static const _white = PdfColors.white;
  static _PdfFonts? _cachedFonts;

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
    final totals = computeTotals(state.assets, state.liabilities,
        fxRates: state.fxRates, asOf: now);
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
              if (periodEvents.length > 40)
                _emptyNote(
                    'Showing latest 40 of ${periodEvents.length} recorded ledger entries. Export CSV for the full history.',
                    fonts),
            ],
            if (periodExpenses.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              _sectionHeading(
                  'Daily Expenses (${periodExpenses.length})', fonts),
              _expensesTable(periodExpenses.take(30).toList(), fonts),
              if (periodExpenses.length > 30)
                _emptyNote(
                    'Showing latest 30 of ${periodExpenses.length} expenses. Export CSV for the full list.',
                    fonts),
            ],
            pw.SizedBox(height: 18),
          ],
          if (kind == ReportKind.expenses) ...[
            _sectionHeading(
                'Daily Expenses Summary (${_periodLabel(periodDays)})', fonts),
            if (periodExpenses.isEmpty)
              _emptyNote('No daily expenses recorded for this period.', fonts)
            else ...[
              () {
                final catTotals = <String, int>{};
                var grand = 0;
                for (final ex in periodExpenses) {
                  grand += ex.amountUgx;
                  for (final entry in ex.categoryBreakdownUgx().entries) {
                    catTotals[entry.key] =
                        (catTotals[entry.key] ?? 0) + entry.value;
                  }
                }
                final sortedCats = catTotals.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value));
                return _dataTable(
                  headers: const ['Category', 'Spend', 'Share'],
                  alignments: const [
                    pw.Alignment.centerLeft,
                    pw.Alignment.centerRight,
                    pw.Alignment.centerRight,
                  ],
                  rows: [
                    for (final c in sortedCats)
                      [
                        c.key,
                        _money(c.value),
                        grand <= 0
                            ? '0.0%'
                            : '${((c.value / grand) * 100).toStringAsFixed(1)}%',
                      ],
                  ],
                  fonts: fonts,
                );
              }(),
              pw.SizedBox(height: 12),
              _sectionHeading(
                  'Receipts & Itemized Entries (${periodExpenses.length})',
                  fonts),
              _expensesTable(periodExpenses.take(100).toList(), fonts),
              if (periodExpenses.length > 100)
                _emptyNote(
                    'Showing latest 100 of ${periodExpenses.length} expenses. Export CSV for the full ledger.',
                    fonts),
            ],
            pw.SizedBox(height: 18),
          ],
          if (kind == ReportKind.legacyPacket) ...[
            _executiveSummaryBand(totals, fonts),
            pw.SizedBox(height: 16),
            _sectionHeading(
                'Beneficiaries (${state.beneficiaries.length})', fonts),
            if (state.beneficiaries.isEmpty)
              _emptyNote('No beneficiaries recorded yet.', fonts)
            else
              _dataTable(
                headers: const [
                  'Name',
                  'Relationship',
                  'Overall Share',
                  'Protective Terms & Notes',
                ],
                alignments: const [
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerRight,
                  pw.Alignment.centerLeft,
                ],
                rows: [
                  for (final b in state.beneficiaries)
                    [
                      b.name,
                      b.relationship,
                      '${(b.intendedShareBps / 100).toStringAsFixed(1)}%',
                      () {
                        final joined = [
                          if (b.legacyTerms.isNotEmpty)
                            b.legacyTerms.join('; '),
                          if (b.notes.isNotEmpty) b.notes,
                        ].join(' | ');
                        return joined.isEmpty ? '—' : joined;
                      }(),
                    ],
                ],
                fonts: fonts,
              ),
            pw.SizedBox(height: 16),
            ...() {
              final assetById = {for (final a in state.assets) a.id: a};
              final assignmentRows = <List<String>>[
                for (final b in state.beneficiaries)
                  for (final assign in b.assetAssignments)
                    [
                      assetById[assign.assetId]?.name ?? assign.assetId,
                      '${b.name} (${b.relationship})',
                      '${assign.sharePct.toStringAsFixed(assign.shareBps % 100 == 0 ? 0 : 1)}%',
                      () {
                        final joined = [
                          if (assign.releaseAge != null)
                            'Vesting age ${assign.releaseAge}',
                          ...assign.allTerms,
                        ].join('; ');
                        return joined.isEmpty ? 'Standard allocation' : joined;
                      }(),
                    ],
              ];
              if (assignmentRows.isEmpty) return <pw.Widget>[];
              return <pw.Widget>[
                _sectionHeading(
                  'Asset Assignments & Protective Terms (${assignmentRows.length})',
                  fonts,
                ),
                _dataTable(
                  headers: const [
                    'Portfolio Asset',
                    'Beneficiary',
                    'Share',
                    'Terms & Conditions',
                  ],
                  alignments: const [
                    pw.Alignment.centerLeft,
                    pw.Alignment.centerLeft,
                    pw.Alignment.centerRight,
                    pw.Alignment.centerLeft,
                  ],
                  rows: assignmentRows,
                  fonts: fonts,
                ),
                pw.SizedBox(height: 16),
              ];
            }(),
            _sectionHeading(
                'Trusted & Emergency Contacts (${state.contacts.length})',
                fonts),
            if (state.contacts.isEmpty)
              _emptyNote('No trusted contacts recorded yet.', fonts)
            else
              _dataTable(
                headers: const ['Name', 'Role', 'Phone / Email'],
                alignments: const [
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerLeft,
                ],
                rows: [
                  for (final c in state.contacts)
                    [
                      c.name,
                      c.relationship,
                      [c.phone, c.email].where((x) => x.isNotEmpty).join(' · '),
                    ],
                ],
                fonts: fonts,
              ),
            pw.SizedBox(height: 16),
            _sectionHeading(
                'Key Documents & Custodians (${state.documents.where((d) => !d.archived).length})',
                fonts),
            if (state.documents.where((d) => !d.archived).isEmpty)
              _emptyNote('No active documents indexed.', fonts)
            else
              _dataTable(
                headers: const ['Document', 'Category', 'Expires / Renews', 'Notes'],
                alignments: const [
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerLeft,
                  pw.Alignment.centerLeft,
                ],
                rows: [
                  for (final d in state.documents.where((d) => !d.archived))
                    [
                      d.title,
                      d.category,
                      d.expiresAt == null ? '—' : _date(d.expiresAt!),
                      d.notes.isEmpty ? '—' : d.notes,
                    ],
                ],
                fonts: fonts,
              ),
            pw.SizedBox(height: 16),
            _sectionHeading(
                'Assets & Institutions (${activeAssets.length})', fonts),
            if (activeAssets.isEmpty)
              _emptyNote('No active assets recorded.', fonts)
            else
              _assetsTable(activeAssets, fonts),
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
    final totals = computeTotals(state.assets, state.liabilities,
        fxRates: state.fxRates, asOf: now);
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
        ['Social Security & Pensions', totals.socialSecurity.toString()],
        ['Attributable Property', totals.property.toString()],
        ['Other Assets', totals.other.toString()],
        ['Total Gross Assets', totals.grossAssets.toString()],
        ['Available / Accessible Assets', totals.availableAssets.toString()],
        ['Restricted Social Security / Pension Funds', totals.restrictedAssets.toString()],
        ['Total Liabilities', totals.liabilities.toString()],
        ['Net Worth', totals.netWorth.toString()],
        ['Accessible Net Worth (Excl. Restricted)', totals.accessibleNetWorth.toString()],
        [],
        ['SECTION', 'Assets Register'],
        [
          'Name',
          'Class',
          'Category',
          'Institution',
          'Currency',
          'Identifier (Ticker / Title / Reg)',
          'Units',
          'Unit Price',
          'Full Value',
          'Original Cost',
          'Ownership (%)',
          'Attributable Value',
          'Valuation Date',
          'Acquired At',
          'Maturity / Lease Expiry',
          'Tenure / Occupancy',
          'Monthly Rent',
          'Liquidity',
          'Location',
          'Insured Value',
          'Account Holder',
          'Account / Sub-Account',
          'SACCO Savings',
          'Share Capital',
          'Expected Annual Interest',
          'Expected Annual Dividend',
          'Available Balance',
          'Restricted Balance',
          'Withdrawal Access Status',
          'Status',
        ],
      ]);
      for (final a in state.assets.where((x) => !x.archived)) {
        final expiry = a.maturityDate ?? a.leaseExpiryDate;
        final propMeta = [a.tenureType, a.occupancyStatus]
            .where((s) => s.isNotEmpty)
            .join(' · ');
        final ss = a.kind == AssetKind.socialSecurity
            ? evaluateSocialSecurityAccess(a, asOf: now)
            : null;
        rows.add([
          a.name,
          a.kind.name,
          a.category,
          a.institution,
          a.currency,
          a.primaryIdentifier,
          a.units == null ? '' : ExpenseRecord.formatQty(a.units!),
          a.unitPriceUgx?.toString() ?? '',
          a.valueUgx.toString(),
          a.costUgx > 0 ? a.costUgx.toString() : '',
          (a.ownershipBps / 100).toStringAsFixed(2),
          a.attributableUgx.toString(),
          _isoDay(a.valuedAt),
          a.acquiredAt == null ? '' : _isoDay(a.acquiredAt!),
          expiry == null ? '' : _isoDay(expiry),
          propMeta,
          (a.monthlyRentUgx ?? 0) > 0 ? a.monthlyRentUgx.toString() : '',
          a.liquidity,
          a.location,
          (a.insuredValueUgx ?? 0) > 0 ? a.insuredValueUgx.toString() : '',
          a.accountHolder,
          a.accountLabel,
          (a.savingsBalanceUgx ?? 0) > 0 ? a.savingsBalanceUgx.toString() : '',
          (a.shareCapitalUgx ?? 0) > 0 ? a.shareCapitalUgx.toString() : '',
          a.projectedAnnualInterestUgx > 0
              ? a.projectedAnnualInterestUgx.toString()
              : '',
          a.projectedAnnualDividendUgx > 0
              ? a.projectedAnnualDividendUgx.toString()
              : '',
          ss != null ? ss.availableUgx.toString() : a.attributableUgx.toString(),
          ss != null ? ss.restrictedUgx.toString() : '0',
          ss != null ? ss.activeRuleLabel : 'Unrestricted',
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
          'Currency',
          'Outstanding',
          'Principal',
          'APR (%)',
          'Monthly Payment',
          'Ownership (%)',
          'Attributable',
          'Start Date',
          'Due Date',
          'Collateral',
          'Co-borrowers',
          'As Of',
        ],
      ]);
      for (final l in state.liabilities.where((x) => !x.archived)) {
        rows.add([
          l.name,
          l.category,
          l.lender,
          l.currency,
          l.outstandingUgx.toString(),
          l.principalUgx > 0 ? l.principalUgx.toString() : '',
          l.interestRateBps > 0
              ? (l.interestRateBps / 100).toStringAsFixed(2)
              : '',
          (l.monthlyPaymentUgx ?? 0) > 0 ? l.monthlyPaymentUgx.toString() : '',
          (l.ownershipBps / 100).toStringAsFixed(2),
          l.attributableUgx.toString(),
          l.startDate == null ? '' : _isoDay(l.startDate!),
          l.dueAt == null ? '' : _isoDay(l.dueAt!),
          l.collateral,
          l.coBorrowers,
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

    if (kind == ReportKind.expenses) {
      final since = now.subtract(Duration(days: periodDays));
      final expenses = state.expenses
          .where((e) =>
              !e.archived && (periodDays == 0 || !e.occurredAt.isBefore(since)))
          .toList()
        ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      rows.addAll([
        ['SECTION', 'Daily Expenses — Itemized Ledger (${_periodLabel(periodDays)})'],
        [
          'Date',
          'Receipt No.',
          'Merchant',
          'Category',
          'Item / Description',
          'Qty',
          'Unit',
          'Unit Cost (UGX)',
          'Item Discount (UGX)',
          'Item Total (UGX)',
          'Receipt Discount (UGX)',
          'Receipt Tax (UGX)',
          'Receipt Total (UGX)',
          'Method',
          'Notes',
        ],
      ]);
      for (final ex in expenses) {
        final lineItems = ex.effectiveItems;
        for (var i = 0; i < lineItems.length; i++) {
          final item = lineItems[i];
          final isFirst = i == 0;
          rows.add([
            _isoDay(ex.occurredAt),
            ex.effectiveReceiptNumber,
            ex.merchant,
            item.effectiveCategory(ex.category),
            item.name,
            ExpenseRecord.formatQty(item.quantity),
            item.unit,
            item.unitCostUgx.toString(),
            item.discountUgx > 0 ? item.discountUgx.toString() : '',
            item.lineTotalUgx.toString(),
            isFirst && ex.discountUgx > 0 ? ex.discountUgx.toString() : '',
            isFirst && ex.taxUgx > 0 ? ex.taxUgx.toString() : '',
            isFirst ? ex.amountUgx.toString() : '',
            ex.paymentMethod,
            item.notes.isNotEmpty ? item.notes : (isFirst ? ex.notes : ''),
          ]);
        }
      }
      rows.add([]);
    }

    if (kind == ReportKind.legacyPacket) {
      final assetById = {for (final a in state.assets) a.id: a};
      rows.addAll([
        ['SECTION', 'Beneficiaries'],
        ['Name', 'Relationship', 'Intended Share (%)', 'Protective Terms', 'Notes'],
        ...state.beneficiaries.map((b) => [
              b.name,
              b.relationship,
              (b.intendedShareBps / 100).toStringAsFixed(2),
              b.legacyTerms.join('; '),
              b.notes,
            ]),
        [],
        ['SECTION', 'Asset Assignments & Protective Terms'],
        [
          'Asset',
          'Portfolio #',
          'Beneficiary',
          'Relationship',
          'Assigned Share (%)',
          'Vesting Age',
          'Terms & Conditions',
        ],
        for (final b in state.beneficiaries)
          for (final assign in b.assetAssignments)
            [
              assetById[assign.assetId]?.name ?? assign.assetId,
              assetById[assign.assetId]?.accountNumber ?? '',
              b.name,
              b.relationship,
              (assign.shareBps / 100).toStringAsFixed(2),
              assign.releaseAge?.toString() ?? '',
              assign.allTerms.join('; '),
            ],
        [],
        ['SECTION', 'Trusted Contacts'],
        ['Name', 'Role', 'Phone', 'Email', 'Instructions'],
        ...state.contacts.map((c) => [
              c.name,
              c.relationship,
              c.phone,
              c.email,
              c.instructions,
            ]),
        [],
        ['SECTION', 'Document Index'],
        ['Title', 'Category', 'Expires', 'Notes'],
        ...state.documents.where((d) => !d.archived).map((d) => [
              d.title,
              d.category,
              d.expiresAt == null ? '' : _isoDay(d.expiresAt!),
              d.notes,
            ]),
      ]);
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
    final totals = computeTotals(state.assets, state.liabilities,
        fxRates: state.fxRates, asOf: now);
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

    if (kind == ReportKind.expenses) {
      final since = now.subtract(Duration(days: periodDays));
      final expenses = state.expenses
          .where((e) =>
              !e.archived && (periodDays == 0 || !e.occurredAt.isBefore(since)))
          .toList();
      final total = expenses.fold<int>(0, (s, e) => s + e.amountUgx);
      buf
        ..writeln('Daily Expenses (${_periodLabel(periodDays)}):')
        ..writeln('  • Total spend:      ${_money(total)}')
        ..writeln('  • Entries logged:   ${expenses.length}');
      final byCat = <String, int>{};
      for (final ex in expenses) {
        for (final entry in ex.categoryBreakdownUgx().entries) {
          byCat[entry.key] = (byCat[entry.key] ?? 0) + entry.value;
        }
      }
      final top = byCat.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final entry in top.take(6)) {
        buf.writeln('  • ${entry.key}: ${_money(entry.value)}');
      }
    }

    if (kind == ReportKind.legacyPacket) {
      buf
        ..writeln('Net Worth:          ${_money(totals.netWorth)}')
        ..writeln('Beneficiaries:      ${state.beneficiaries.length}')
        ..writeln('Trusted contacts:   ${state.contacts.length}')
        ..writeln(
            'Indexed documents:  ${state.documents.where((d) => !d.archived).length}')
        ..writeln(
            'Active assets:      ${state.assets.where((a) => !a.archived).length}');
      if (state.beneficiaries.isNotEmpty) {
        buf.writeln('');
        buf.writeln('Beneficiary allocations:');
        for (final b in state.beneficiaries) {
          buf.writeln(
              '  • ${b.name} (${b.relationship}): ${(b.intendedShareBps / 100).toStringAsFixed(1)}%');
        }
      }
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
    // Guard against spreadsheet CSV formula injection (=, +, -, @, tab, CR)
    var safe = value;
    if (safe.isNotEmpty &&
        const ['=', '+', '-', '@', '\t', '\r'].contains(safe[0]) &&
        double.tryParse(safe) == null) {
      safe = "'$safe";
    }
    if (safe.contains(',') ||
        safe.contains('"') ||
        safe.contains('\n') ||
        safe.contains('\r')) {
      return '"${safe.replaceAll('"', '""')}"';
    }
    return safe;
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
          pw.Container(height: 1.5, color: _gold),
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
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Container(width: 2.5, height: 11, color: _sage),
            pw.SizedBox(width: 6),
            pw.Text(
              text,
              style: pw.TextStyle(
                font: fonts.displayBold,
                fontSize: 11.5,
                color: _navy,
              ),
            ),
          ],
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
          if (totals.socialSecurity > 0)
            (
              'Social Security & Pensions',
              _money(totals.socialSecurity),
              false,
              _navy
            ),
          ('Attributable Property', _money(totals.property), false, _navy),
          ('Other Assets', _money(totals.other), false, _navy),
          ('Total Gross Assets', _money(totals.grossAssets), true, _navy),
          if (totals.restrictedAssets > 0) ...[
            (
              '  Available / Accessible Assets',
              _money(totals.availableAssets),
              false,
              _positive
            ),
            (
              '  Restricted (NSSF / Pension Lock-In)',
              _money(totals.restrictedAssets),
              false,
              _gold
            ),
          ],
          (
            'Loans & Mortgages',
            totals.liabilities > 0
                ? '- ${_money(totals.liabilities)}'
                : _money(0),
            false,
            totals.liabilities > 0 ? _negative : _navy,
          ),
          (
            'Net Worth',
            _money(totals.netWorth),
            true,
            totals.netWorth >= 0 ? _positive : _negative,
          ),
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
        if (totals.socialSecurity > 0)
          [
            'Social Security & Pensions',
            _money(totals.socialSecurity),
            pct(totals.socialSecurity),
          ],
        ['Other Assets', _money(totals.other), pct(totals.other)],
      ],
      fonts: fonts,
    );
  }

  static pw.Widget _assetsTable(List<WealthAsset> assets, _PdfFonts fonts) =>
      _dataTable(
        headers: const ['Asset', 'Class', 'Access', 'Share', 'Attributable'],
        alignments: const [
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerLeft,
          pw.Alignment.centerRight,
          pw.Alignment.centerRight,
        ],
        rows: [
          for (final a in assets)
            () {
              final accessLabel = a.kind == AssetKind.socialSecurity
                  ? () {
                      final s = evaluateSocialSecurityAccess(a);
                      if (s.isFullyAccessible) return 'Available (100%)';
                      if (s.isPartiallyAccessible) {
                        return '${_money(s.availableUgx)} avail · ${_money(s.restrictedUgx)} restr.';
                      }
                      return 'Restricted';
                    }()
                  : _date(a.valuedAt);
              return [
                a.name,
                a.category.isNotEmpty ? a.category : a.kind.name,
                accessLabel,
                '${(a.ownershipBps / 100).toStringAsFixed(0)}%',
                _money(a.attributableUgx),
              ];
            }(),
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
              ex.hasMixedCategories
                  ? '${ex.category} (+${ex.allCategories.length - 1})'
                  : ex.category,
              ex.isMultiItem
                  ? '${ex.description} (${ex.items.length} items)'
                  : ex.description,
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

  static String expenseReceiptFilename(ExpenseRecord expense) {
    final slug = expense.effectiveReceiptNumber
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\-]+'), '-');
    return 'lonyogang-receipt-$slug.pdf';
  }

  /// Generates a clean plain-text expense receipt for WhatsApp, email, or clipboard.
  static String buildExpenseReceiptText(
    ExpenseRecord expense, {
    String ownerName = '',
  }) {
    final buf = StringBuffer()
      ..writeln('LONYOGANG HERITAGE — EXPENSE RECEIPT')
      ..writeln('Receipt No.: ${expense.effectiveReceiptNumber}')
      ..writeln('Date:        ${_date(expense.occurredAt)}');
    if (ownerName.trim().isNotEmpty) {
      buf.writeln('Recorded by: ${ownerName.trim()}');
    }
    if (expense.merchant.trim().isNotEmpty) {
      buf.writeln('Merchant:    ${expense.merchant.trim()}');
    }
    if (expense.category.trim().isNotEmpty) {
      buf.writeln('Category:    ${expense.category.trim()}');
    }
    if (expense.paymentMethod.trim().isNotEmpty) {
      buf.writeln('Payment:     ${expense.paymentMethod.trim()}');
    }
    buf.writeln('────────────────────────────────────────');
    if (expense.items.isNotEmpty) {
      for (final item in expense.items) {
        final qty = ExpenseRecord.formatQty(item.quantity);
        final unitPart = item.unit.isNotEmpty ? ' ${item.unit}' : '';
        final discPart =
            item.discountUgx > 0 ? ' - ${_money(item.discountUgx)} disc' : '';
        final catPart = item.category.isNotEmpty &&
                item.category != expense.category
            ? ' [${item.category}]'
            : '';
        buf.writeln(
            '• ${item.name}$catPart: $qty$unitPart × ${_money(item.unitCostUgx)}$discPart = ${_money(item.lineTotalUgx)}');
      }
    } else if (expense.quantity != null && expense.unitCostUgx != null) {
      final qty = ExpenseRecord.formatQty(expense.quantity!);
      final unitPart = expense.unit.isNotEmpty ? ' ${expense.unit}' : '';
      buf.writeln(
          '• ${expense.description}: $qty$unitPart × ${_money(expense.unitCostUgx!)} = ${_money(expense.subtotalUgx)}');
    } else {
      buf.writeln('• ${expense.description}: ${_money(expense.amountUgx)}');
    }
    buf.writeln('────────────────────────────────────────');
    if (expense.discountUgx > 0 || expense.taxUgx > 0) {
      buf.writeln('Subtotal:    ${_money(expense.subtotalUgx)}');
      if (expense.discountUgx > 0) {
        buf.writeln('Discount:    - ${_money(expense.discountUgx)}');
      }
      if (expense.taxUgx > 0) {
        buf.writeln('Tax / VAT:   ${_money(expense.taxUgx)}');
      }
    }
    buf.writeln('TOTAL PAID:  ${_money(expense.amountUgx)}');
    if (expense.notes.trim().isNotEmpty) {
      buf
        ..writeln('')
        ..writeln('Notes: ${expense.notes.trim()}');
    }
    return buf.toString().trimRight();
  }

  /// Generates a styled, branded A5 PDF expense receipt with itemized line
  /// items (or quantity × unit cost), subtotal, tax/VAT, and payment metadata.
  static Future<Uint8List> buildExpenseReceiptPdf(
    ExpenseRecord expense, {
    String ownerName = '',
    DateTime? generatedAt,
  }) async {
    final now = generatedAt ?? DateTime.now();
    final fonts = await _loadFonts();
    final owner =
        ownerName.trim().isEmpty ? 'Private Portfolio' : ownerName.trim();
    final receiptNo = expense.effectiveReceiptNumber;

    final itemRows = <List<String>>[];
    if (expense.items.isNotEmpty) {
      for (final item in expense.items) {
        final labelParts = <String>[
          item.name,
          if (item.category.isNotEmpty && item.category != expense.category)
            '[${item.category}]',
          if (item.discountUgx > 0) '(disc -${_money(item.discountUgx)})',
          if (item.notes.isNotEmpty) '— ${item.notes}',
        ];
        itemRows.add([
          labelParts.join(' '),
          ExpenseRecord.formatQty(item.quantity),
          item.unit.isEmpty ? '—' : item.unit,
          _money(item.unitCostUgx),
          _money(item.lineTotalUgx),
        ]);
      }
    } else {
      itemRows.add([
        expense.description,
        expense.quantity == null
            ? '1'
            : ExpenseRecord.formatQty(expense.quantity!),
        expense.unit.isEmpty ? '—' : expense.unit,
        _money(expense.unitCostUgx ?? expense.subtotalUgx),
        _money(expense.subtotalUgx),
      ]);
    }

    final doc = pw.Document(
      title: 'Expense Receipt $receiptNo',
      author: owner,
      creator: 'LonyoGang Heritage',
      theme: fonts.theme,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.fromLTRB(26, 26, 26, 32),
        footer: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: _line, width: 0.6)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'LonyoGang Heritage · $receiptNo',
                style: pw.TextStyle(
                    font: fonts.uiRegular, fontSize: 7.5, color: _muted),
              ),
              pw.Text(
                'Issued ${_date(now)} · Page ${ctx.pageNumber}/${ctx.pagesCount}',
                style: pw.TextStyle(
                    font: fonts.uiRegular, fontSize: 7.5, color: _muted),
              ),
            ],
          ),
        ),
        build: (ctx) => [
          // Branded receipt masthead
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              _vectorEmblem(28),
              pw.SizedBox(width: 10),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.RichText(
                      text: pw.TextSpan(children: [
                        pw.TextSpan(
                          text: 'LONYO',
                          style: pw.TextStyle(
                            font: fonts.displayBold,
                            fontSize: 13,
                            color: _navy,
                            letterSpacing: 0.6,
                          ),
                        ),
                        pw.TextSpan(
                          text: 'GANG',
                          style: pw.TextStyle(
                            font: fonts.displayBold,
                            fontSize: 13,
                            color: _gold,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ]),
                    ),
                    pw.Text(
                      'HERITAGE · EXPENSE RECEIPT',
                      style: pw.TextStyle(
                        font: fonts.uiSemi,
                        fontSize: 7,
                        color: _muted,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    receiptNo,
                    style: pw.TextStyle(
                      font: fonts.uiSemi,
                      fontSize: 9,
                      color: _navy,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    _date(expense.occurredAt),
                    style: pw.TextStyle(
                      font: fonts.uiRegular,
                      fontSize: 8,
                      color: _muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(height: 1.5, color: _gold),
          pw.SizedBox(height: 10),

          // Dark-navy total paid banner
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'TOTAL PAID',
                      style: pw.TextStyle(
                        font: fonts.uiSemi,
                        fontSize: 7.5,
                        color: _onDarkMuted,
                        letterSpacing: 1.1,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      _money(expense.amountUgx),
                      style: pw.TextStyle(
                        font: fonts.displayBold,
                        fontSize: 17,
                        color: _white,
                      ),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      expense.paymentMethod.isEmpty
                          ? 'Recorded'
                          : expense.paymentMethod,
                      style: pw.TextStyle(
                        font: fonts.uiSemi,
                        fontSize: 9,
                        color: _white,
                      ),
                    ),
                    if (expense.category.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text(
                        expense.category,
                        style: pw.TextStyle(
                          font: fonts.uiRegular,
                          fontSize: 8,
                          color: _onDarkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // Metadata block
          _kvTable(
            [
              ('Description', expense.description, false, _navy),
              if (expense.merchant.trim().isNotEmpty)
                ('Merchant / Payee', expense.merchant.trim(), false, _navy),
              ('Recorded By', owner, false, _navy),
              ('Transaction Date', _date(expense.occurredAt), false, _navy),
              if (expense.paymentMethod.trim().isNotEmpty)
                ('Payment Method', expense.paymentMethod.trim(), false, _navy),
            ],
            fonts,
          ),
          pw.SizedBox(height: 14),

          // Itemized breakdown table
          _sectionHeading('Itemized Breakdown', fonts),
          _dataTable(
            headers: const ['Item', 'Qty', 'Unit', 'Unit Cost', 'Total'],
            alignments: const [
              pw.Alignment.centerLeft,
              pw.Alignment.centerRight,
              pw.Alignment.centerLeft,
              pw.Alignment.centerRight,
              pw.Alignment.centerRight,
            ],
            rows: itemRows,
            fonts: fonts,
          ),
          pw.SizedBox(height: 10),

          // Totals summary
          _kvTable(
            [
              ('Subtotal', _money(expense.subtotalUgx), false, _navy),
              if (expense.discountUgx > 0)
                ('Discount', '- ${_money(expense.discountUgx)}', false, _navy),
              if (expense.taxUgx > 0)
                ('Tax / VAT', _money(expense.taxUgx), false, _navy),
              ('Total Paid', _money(expense.amountUgx), true, _navy),
            ],
            fonts,
          ),

          if (expense.notes.trim().isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: _surface,
                border: pw.Border.all(color: _line, width: 0.6),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'NOTES',
                    style: pw.TextStyle(
                      font: fonts.uiSemi,
                      fontSize: 7.5,
                      color: _muted,
                      letterSpacing: 0.8,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    expense.notes.trim(),
                    style: pw.TextStyle(
                      font: fonts.uiRegular,
                      fontSize: 8.5,
                      color: _navy,
                      lineSpacing: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  static Future<_PdfFonts> _loadFonts() async {
    if (_cachedFonts != null) return _cachedFonts!;
    try {
      final interReg =
          pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf'));
      final interSemi =
          pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
      final manropeBold =
          pw.Font.ttf(await rootBundle.load('assets/fonts/Manrope-Bold.ttf'));
      _cachedFonts = _PdfFonts(
        uiRegular: interReg,
        uiSemi: interSemi,
        displayBold: manropeBold,
      );
      return _cachedFonts!;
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
