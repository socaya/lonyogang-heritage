import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/ocr_service.dart';
import '../data/portfolio_store.dart';
import '../data/report_generator.dart';
import '../domain/models.dart';
import 'attachments_block.dart';
import 'components.dart';
import 'forms.dart' show kOtherSentinel, parseDecimalAmount, requireDecimalAmount;
import 'live_receipt_scanner_screen.dart';
import 'report_actions.dart';
import 'widgets.dart';

const List<String> _kExpenseCategories = [
  'Food & groceries',
  'Transport',
  'Housing & utilities',
  'Healthcare',
  'Education',
  'Entertainment',
  'Personal care',
  'Clothing',
  'Communications & airtime',
  'Travel',
  'Family support',
  'Charity',
  'Taxes & fees',
];

const List<String> _kPaymentMethods = [
  'Cash',
  'Mobile money',
  'Bank card',
  'Bank transfer',
  'Cheque',
  'Credit card',
];

const List<String> _kUnits = [
  'pcs',
  'kg',
  'g',
  'L',
  'pack',
  'box',
  'bag',
  'hrs',
  'days',
  'trip',
  'month',
  'unit',
];

enum _ExpensePeriod { all, thisMonth, lastMonth }

/// Modern Android daily-expenses browser with executive spending hero card,
/// search, period filters, category share bars, direct report export, and
/// itemized receipt detail access.
class ExpensesScreen extends StatefulWidget {
  final PortfolioStore store;
  const ExpensesScreen({super.key, required this.store});
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  String? _filter;
  _ExpensePeriod _period = _ExpensePeriod.all;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final monthStart = DateTime(now.year, now.month, 1);
          final prevMonthStart = DateTime(now.year, now.month - 1, 1);
          final all = [...widget.store.state.expenses.where((e) => !e.archived)]
            ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

          final byPeriod = all
              .where((e) => switch (_period) {
                    _ExpensePeriod.all => true,
                    _ExpensePeriod.thisMonth =>
                      !e.occurredAt.isBefore(monthStart),
                    _ExpensePeriod.lastMonth =>
                      !e.occurredAt.isBefore(prevMonthStart) &&
                          e.occurredAt.isBefore(monthStart),
                  })
              .toList();

          final query = _search.text.trim().toLowerCase();
          final filtered = byPeriod.where((e) {
            if (_filter != null &&
                e.category != _filter &&
                !e.allCategories.contains(_filter)) {
              return false;
            }
            if (query.isEmpty) return true;
            return e.description.toLowerCase().contains(query) ||
                e.merchant.toLowerCase().contains(query) ||
                e.category.toLowerCase().contains(query) ||
                e.receiptNumber.toLowerCase().contains(query) ||
                e.items.any((it) =>
                    it.name.toLowerCase().contains(query) ||
                    it.category.toLowerCase().contains(query) ||
                    it.notes.toLowerCase().contains(query)) ||
                e.notes.toLowerCase().contains(query);
          }).toList();

          final todaysTotal = all
              .where((e) => !e.occurredAt.isBefore(today))
              .fold<int>(0, (acc, e) => acc + e.amountUgx);
          final monthsTotal = all
              .where((e) => !e.occurredAt.isBefore(monthStart))
              .fold<int>(0, (acc, e) => acc + e.amountUgx);
          final periodTotal =
              byPeriod.fold<int>(0, (acc, e) => acc + e.amountUgx);
          final categories = all
              .expand((e) => e.allCategories)
              .where((c) => c.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

          // Allocate mixed multi-item receipts to each item's category.
          final catTotals = <String, int>{};
          for (final ex in byPeriod) {
            for (final entry in ex.categoryBreakdownUgx().entries) {
              catTotals[entry.key] = (catTotals[entry.key] ?? 0) + entry.value;
            }
          }
          final topCategories = catTotals.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          return Scaffold(
            appBar: AppBar(
              title: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'Daily expenses',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 4),
                  InfoHint(
                    title: 'Daily expenses',
                    message:
                        'Log itemized purchases with quantities & unit costs, scan receipts with on-device OCR, and generate branded PDF receipts.',
                    size: 17,
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Scan receipt (OCR)',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ExpenseForm(
                        store: widget.store,
                        autoTriggerScan: true,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.document_scanner_outlined,
                      color: LG.navy, size: 20),
                ),
                ReportActionsButton(
                  store: widget.store,
                  kind: ReportKind.expenses,
                  periodDays: _period == _ExpensePeriod.thisMonth ? 30 : 0,
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ExpenseForm(store: widget.store))),
              backgroundColor: LG.navy,
              foregroundColor: LG.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              icon: const Icon(Icons.add),
              label: const Text('New expense'),
            ),
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth.isFinite
                      ? constraints.maxWidth
                      : MediaQuery.sizeOf(context).width;
                  final hPad = LGLayout.horizontalPadding(w);
                  final maxW = LGLayout.maxContentWidth(w);
                  final extra =
                      maxW.isFinite && w > maxW ? (w - maxW) / 2 : 0.0;
                  return ListView(
                    padding: EdgeInsets.fromLTRB(
                        hPad + extra, 12, hPad + extra, 100),
                    children: [
                  // Dark-navy spending hero card
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    decoration: LG.heroDecoration,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('THIS MONTH SPEND',
                            style: LG.eyebrow(color: LG.onDarkMuted)),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            LG.money(monthsTotal),
                            style: LG.financialHero(size: 28),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                            height: 1.5,
                            color: LG.gold.withValues(alpha: 0.45)),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('TODAY',
                                    style: LG.eyebrow(color: LG.onDarkMuted)),
                                const SizedBox(height: 3),
                                Text(
                                  LG.money(todaysTotal, compact: true),
                                  style: const TextStyle(
                                    color: LG.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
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
                                Text('ENTRIES',
                                    style: LG.eyebrow(color: LG.onDarkMuted)),
                                const SizedBox(height: 3),
                                Text(
                                  '${byPeriod.length} recorded',
                                  style: const TextStyle(
                                    color: LG.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: LG.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search item, merchant, receipt no. or category',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _search.clear();
                                setState(() {});
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: LGFilterChip(
                        label: 'All',
                        selected: _period == _ExpensePeriod.all,
                        onTap: () =>
                            setState(() => _period = _ExpensePeriod.all),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LGFilterChip(
                        label: 'This month',
                        selected: _period == _ExpensePeriod.thisMonth,
                        onTap: () =>
                            setState(() => _period = _ExpensePeriod.thisMonth),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LGFilterChip(
                        label: 'Last month',
                        selected: _period == _ExpensePeriod.lastMonth,
                        onTap: () =>
                            setState(() => _period = _ExpensePeriod.lastMonth),
                      ),
                    ),
                  ]),
                  if (topCategories.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    SoftCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Text('TOP CATEGORIES', style: LG.eyebrow()),
                            const Spacer(),
                            Text(
                              LG.money(periodTotal, compact: true),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: LG.muted,
                                fontFeatures: LG.tabular,
                              ),
                            ),
                          ]),
                          const SizedBox(height: 10),
                          for (final entry in topCategories.take(3)) ...[
                            Row(children: [
                              Expanded(
                                child: Text(entry.key,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: LG.navy)),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                LG.money(entry.value, compact: true),
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: LG.navy,
                                    fontFeatures: LG.tabular),
                              ),
                            ]),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: periodTotal <= 0
                                    ? 0
                                    : (entry.value / periodTotal)
                                        .clamp(0.0, 1.0),
                                minHeight: 5,
                                color: LG.sage,
                                backgroundColor: LG.line,
                              ),
                            ),
                            if (entry != topCategories.take(3).last)
                              const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (categories.isNotEmpty)
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          LGFilterChip(
                            label: 'All categories',
                            selected: _filter == null,
                            onTap: () => setState(() => _filter = null),
                          ),
                          const SizedBox(width: 8),
                          for (final c in categories) ...[
                            LGFilterChip(
                                label: c,
                                selected: _filter == c,
                                onTap: () => setState(() => _filter = c)),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  if (filtered.isEmpty)
                    const EmptySection(
                      title: 'No matching expenses',
                      detail:
                          'Tap "New expense" to log an itemized purchase, scan a receipt with OCR, or generate a PDF receipt.',
                      icon: Icons.receipt_long_outlined,
                    )
                  else
                    ResponsiveGrid(
                      runSpacing: 10,
                      children: filtered
                          .map((e) =>
                              _ExpenseTile(store: widget.store, expense: e))
                          .toList(),
                    ),
                ],
              );
                },
              ),
            ),
          );
        },
      );
}

class _ExpenseTile extends StatelessWidget {
  final PortfolioStore store;
  final ExpenseRecord expense;
  const _ExpenseTile({required this.store, required this.expense});

  String? _unitSummary() {
    if (expense.isMultiItem) {
      final preview = expense.items.take(2).map((i) => i.name).join(', ');
      final extra = expense.items.length > 2 ? ' +${expense.items.length - 2}' : '';
      return '${expense.items.length} items ($preview$extra)';
    }
    if (expense.items.length == 1) {
      final it = expense.items.first;
      final qty = ExpenseRecord.formatQty(it.quantity);
      final u = it.unit.isNotEmpty ? ' ${it.unit}' : '';
      return '$qty$u × ${LG.money(it.unitCostUgx, compact: true)}';
    }
    if (expense.quantity != null && expense.unitCostUgx != null) {
      final qty = ExpenseRecord.formatQty(expense.quantity!);
      final u = expense.unit.isNotEmpty ? ' ${expense.unit}' : '';
      return '$qty$u × ${LG.money(expense.unitCostUgx!, compact: true)}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final unitText = _unitSummary();
    final subtitle = [
      if (expense.hasMixedCategories)
        '${expense.allCategories.length} categories'
      else if (expense.category.isNotEmpty)
        expense.category,
      if (expense.merchant.isNotEmpty) expense.merchant,
      LG.date(expense.occurredAt),
    ].join(' · ');
    return SoftCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ExpenseDetailScreen(store: store, expense: expense))),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(children: [
        const Icon(Icons.receipt_long_outlined, color: LG.navy, size: 19),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(expense.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: LG.muted, fontSize: 12)),
          if (unitText != null) ...[
            const SizedBox(height: 2),
            Text(unitText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: LG.subtle, fontSize: 11.5)),
          ],
        ])),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('- ${LG.money(expense.amountUgx, compact: true)}',
              style: const TextStyle(
                  color: LG.negative,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  fontFeatures: LG.tabular)),
          const SizedBox(height: 3),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (expense.receipt != null)
              const Icon(Icons.attachment_rounded, color: LG.muted, size: 13.5),
            if (expense.receipt != null) const SizedBox(width: 3),
            const Icon(Icons.chevron_right, color: LG.muted, size: 15),
          ]),
        ]),
      ]),
    );
  }
}

/// Digital Expense Receipt & Detail screen. Lets the user view itemized
/// quantities & unit costs, preview/share/send/export a branded PDF receipt,
/// attach the generated PDF directly to the encrypted vault, or edit/archive.
class ExpenseDetailScreen extends StatelessWidget {
  final PortfolioStore store;
  final ExpenseRecord expense;
  const ExpenseDetailScreen({
    super.key,
    required this.store,
    required this.expense,
  });

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final current = store.state.expenses.firstWhere(
            (e) => e.id == expense.id,
            orElse: () => expense,
          );
          final linkedAsset = current.assetId == null
              ? null
              : store.state.assets
                  .where((a) => a.id == current.assetId)
                  .firstOrNull;
          return Scaffold(
            appBar: AppBar(
              title: const Text('Expense receipt'),
              actions: [
                IconButton(
                  tooltip: 'Edit expense',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ExpenseForm(store: store, existing: current),
                    ),
                  ),
                  icon: const Icon(Icons.edit_outlined,
                      color: LG.navy, size: 20),
                ),
                IconButton(
                  tooltip: 'Receipt actions',
                  onPressed: () => showExpenseReceiptSheet(
                    context,
                    store: store,
                    expense: current,
                  ),
                  icon: const Icon(Icons.ios_share_rounded,
                      color: LG.navy, size: 20),
                ),
              ],
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
                children: [
                  PageHeading(
                    current.description,
                    subtitle: current.isMultiItem
                        ? '${current.effectiveReceiptNumber} · ${current.items.length} items on 1 receipt'
                        : current.effectiveReceiptNumber,
                    showSubtitleInline: true,
                  ),
                  // Dark-navy total paid banner
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: LG.navy,
                      borderRadius: BorderRadius.circular(LG.r),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Text('TOTAL PAID',
                              style: LG.eyebrow(color: LG.onDarkMuted)),
                          const Spacer(),
                          Text(
                            LG.date(current.occurredAt),
                            style: const TextStyle(
                                color: LG.onDarkMuted, fontSize: 12),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        Container(width: 28, height: 2, color: LG.gold),
                        const SizedBox(height: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            LG.money(current.amountUgx),
                            style: LG.financialHero(size: 28),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          [
                            if (current.category.isNotEmpty) current.category,
                            if (current.paymentMethod.isNotEmpty)
                              current.paymentMethod,
                          ].join(' · '),
                          style: const TextStyle(
                              color: LG.onDarkMuted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const SectionTitle(
                    'Create & share PDF receipt',
                    hint:
                        'Generate an institutional A5 PDF receipt from these line items to preview, share, send, export, or save encrypted.',
                  ),
                  ExpenseReceiptContextBar(store: store, expense: current),
                  const SizedBox(height: 18),
                  const SectionTitle('Itemized breakdown'),
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (current.items.isNotEmpty) ...[
                          for (var i = 0; i < current.items.length; i++) ...[
                            _LineItemRow(
                              item: current.items[i],
                              parentCategory: current.category,
                            ),
                            if (i < current.items.length - 1) const Divider(),
                          ],
                        ] else if (current.quantity != null &&
                            current.unitCostUgx != null) ...[
                          _LineItemRow(
                            item: ExpenseLineItem(
                              name: current.description,
                              quantity: current.quantity!,
                              unit: current.unit,
                              unitCostUgx: current.unitCostUgx!,
                            ),
                            parentCategory: current.category,
                          ),
                        ] else ...[
                          InfoLabel(
                            label: current.description,
                            value: LG.money(current.subtotalUgx),
                          ),
                        ],
                        const Divider(),
                        InfoLabel(
                          label: 'Subtotal',
                          value: LG.money(current.subtotalUgx),
                        ),
                        if (current.discountUgx > 0)
                          InfoLabel(
                            label: 'Discount',
                            value: '- ${LG.money(current.discountUgx)}',
                          ),
                        if (current.taxUgx > 0)
                          InfoLabel(
                            label: 'Tax / VAT',
                            value: LG.money(current.taxUgx),
                          ),
                        InfoLabel(
                          label: 'Total paid',
                          value: LG.money(current.amountUgx),
                        ),
                      ],
                    ),
                  ),
                  if (current.hasMixedCategories) ...[
                    const SizedBox(height: 18),
                    const SectionTitle(
                      'Category split on this receipt',
                      hint:
                          'Spend across mixed categories on a single receipt is allocated proportionally to each item.',
                    ),
                    SoftCard(
                      child: Column(
                        children: [
                          for (final entry
                              in current.categoryBreakdownUgx().entries)
                            InfoLabel(
                              label: entry.key,
                              value: LG.money(entry.value),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  const SectionTitle('Transaction details'),
                  SoftCard(
                    child: Column(children: [
                      InfoLabel(
                        label: 'Receipt No.',
                        value: current.effectiveReceiptNumber,
                      ),
                      if (current.merchant.isNotEmpty)
                        InfoLabel(label: 'Merchant', value: current.merchant),
                      if (current.category.isNotEmpty)
                        InfoLabel(label: 'Category', value: current.category),
                      if (current.paymentMethod.isNotEmpty)
                        InfoLabel(
                            label: 'Payment method',
                            value: current.paymentMethod),
                      if (linkedAsset != null)
                        InfoLabel(
                            label: 'Funded from', value: linkedAsset.name),
                      if (current.notes.isNotEmpty)
                        InfoLabel(label: 'Notes', value: current.notes),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  const SectionTitle('Stored receipt attachment'),
                  if (current.receipt != null)
                    SoftCard(
                      onTap: () => previewEncryptedAttachment(
                        context,
                        store: store,
                        ref: current.receipt!,
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                      child: Row(children: [
                        const Icon(Icons.lock_outline,
                            color: LG.navy, size: 19),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current.receipt!.originalFilename,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5),
                              ),
                              Text(
                                current.receipt!.mimeType,
                                style: const TextStyle(
                                    color: LG.muted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Share attachment',
                          onPressed: () => shareEncryptedAttachment(
                            context,
                            store: store,
                            ref: current.receipt!,
                          ),
                          icon: const Icon(Icons.ios_share_rounded,
                              color: LG.navy, size: 19),
                        ),
                      ]),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () =>
                          ExpenseReceiptActions.attachGeneratedPdf(
                        context,
                        store: store,
                        expense: current,
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('Generate & attach PDF receipt'),
                    ),
                  const SizedBox(height: 20),
                  PrimaryCTA(
                    label: 'Edit expense',
                    showArrow: false,
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              ExpenseForm(store: store, existing: current),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
}

class _LineItemRow extends StatelessWidget {
  final ExpenseLineItem item;
  final String parentCategory;
  const _LineItemRow({required this.item, this.parentCategory = ''});

  @override
  Widget build(BuildContext context) {
    final qty = ExpenseRecord.formatQty(item.quantity);
    final unit = item.unit.isNotEmpty ? ' ${item.unit}' : '';
    final showCat = item.category.trim().isNotEmpty &&
        item.category.trim() != parentCategory.trim();
    final meta = [
      '$qty$unit × ${LG.money(item.unitCostUgx)}',
      if (item.discountUgx > 0) '- ${LG.money(item.discountUgx)} disc',
      if (item.taxUgx > 0) '+ ${LG.money(item.taxUgx)} tax',
      if (showCat) item.category.trim(),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                      color: LG.navy),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  style: const TextStyle(
                      color: LG.muted,
                      fontSize: 12,
                      fontFeatures: LG.tabular),
                ),
                if (item.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.notes.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: LG.subtle, fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            LG.money(item.lineTotalUgx),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              color: LG.navy,
              fontFeatures: LG.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

/// Add / edit expense form with on-device OCR scanning, quantity × unit cost
/// calculator, multi-item receipt builder, tax/VAT, receipt number, and
/// one-tap branded PDF receipt generation on save.
class ExpenseForm extends StatefulWidget {
  final PortfolioStore store;
  final ExpenseRecord? existing;
  final bool autoTriggerScan;
  final OcrScanResult? initialOcr;
  const ExpenseForm({
    super.key,
    required this.store,
    this.existing,
    this.autoTriggerScan = false,
    this.initialOcr,
  });
  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final formKey = GlobalKey<FormState>();
  late final String _expenseId = widget.existing?.id ?? makeId();
  late final description =
      TextEditingController(text: widget.existing?.description ?? '');
  late final merchant =
      TextEditingController(text: widget.existing?.merchant ?? '');
  late final amount = TextEditingController(
      text: widget.existing == null
          ? ''
          : widget.existing!.amountUgx.toString());
  late final quantityCtrl = TextEditingController(
      text: widget.existing?.quantity == null
          ? ''
          : ExpenseRecord.formatQty(widget.existing!.quantity!));
  late final unitCostCtrl = TextEditingController(
      text: widget.existing?.unitCostUgx == null
          ? ''
          : widget.existing!.unitCostUgx.toString());
  late final discountCtrl = TextEditingController(
      text: (widget.existing?.discountUgx ?? 0) > 0
          ? widget.existing!.discountUgx.toString()
          : '');
  late final taxCtrl = TextEditingController(
      text: (widget.existing?.taxUgx ?? 0) > 0
          ? widget.existing!.taxUgx.toString()
          : '');
  late final receiptNumberCtrl =
      TextEditingController(text: widget.existing?.receiptNumber ?? '');
  late final customCategory = TextEditingController(
      text: _isCustomCategory(widget.existing?.category)
          ? widget.existing!.category
          : '');
  late final notes =
      TextEditingController(text: widget.existing?.notes ?? '');

  late String category = _initialCategoryChoice();
  late String unit = widget.existing?.unit.isNotEmpty == true &&
          _kUnits.contains(widget.existing!.unit)
      ? widget.existing!.unit
      : 'pcs';
  late String paymentMethod = widget.existing?.paymentMethod.isNotEmpty == true
      ? widget.existing!.paymentMethod
      : 'Cash';
  late String? assetId = widget.existing?.assetId;
  late DateTime date = widget.existing?.occurredAt ?? DateTime.now();
  late AttachmentRef? receipt = widget.existing?.receipt;
  late final List<ExpenseLineItem> _items =
      List<ExpenseLineItem>.from(widget.existing?.items ?? const []);

  final List<AttachmentRef> _pendingReceipts = [];
  OcrScanResult? _ocrResult;
  bool _generatePdfReceiptOnSave = false;
  bool _saved = false;
  bool busy = false;
  bool _attaching = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialOcr != null) {
      _ocrResult = widget.initialOcr;
      _applyOcrValues(widget.initialOcr!, overwrite: false);
    }
    if (widget.autoTriggerScan && widget.existing == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _attachFromCamera();
      });
    }
  }

  bool _isCustomCategory(String? v) {
    if (v == null || v.isEmpty) return false;
    return !_kExpenseCategories.contains(v);
  }

  String _initialCategoryChoice() {
    final v = widget.existing?.category ?? '';
    if (v.isEmpty) return '';
    return _kExpenseCategories.contains(v) ? v : kOtherSentinel;
  }

  @override
  void dispose() {
    if (!_saved) {
      for (final ref in _pendingReceipts) {
        unawaited(widget.store.deleteAttachmentRef(ref));
      }
    }
    description.dispose();
    merchant.dispose();
    amount.dispose();
    quantityCtrl.dispose();
    unitCostCtrl.dispose();
    discountCtrl.dispose();
    taxCtrl.dispose();
    receiptNumberCtrl.dispose();
    customCategory.dispose();
    notes.dispose();
    super.dispose();
  }

  /// Automatically recalculates total amount when line items or quantity × unit
  /// cost − discount + tax are edited.
  void _recalculateTotal() {
    final discount = parseDecimalAmount(discountCtrl.text) ?? 0;
    final tax = parseDecimalAmount(taxCtrl.text) ?? 0;
    if (_items.isNotEmpty) {
      final sub = _items.fold<int>(0, (s, item) => s + item.lineTotalUgx);
      final afterDisc = (sub - discount).clamp(0, sub);
      amount.text = (afterDisc + tax).toString();
      return;
    }
    final q = double.tryParse(quantityCtrl.text.replaceAll(',', '').trim());
    final u = parseDecimalAmount(unitCostCtrl.text);
    if (q != null && q > 0 && u != null && u >= 0) {
      final gross = (q * u).round();
      final afterDisc = (gross - discount).clamp(0, gross);
      amount.text = (afterDisc + tax).toString();
    }
  }

  /// Promotes an already-entered single item into Item #1 when the user taps
  /// "Add item" to convert a single purchase into a multi-item receipt.
  void _promoteSingleEntryToFirstItemIfNeeded() {
    if (_items.isNotEmpty) return;
    final name = description.text.trim();
    final q = double.tryParse(quantityCtrl.text.replaceAll(',', '').trim());
    final u = parseDecimalAmount(unitCostCtrl.text);
    if (name.isNotEmpty && u != null && u > 0) {
      _items.add(ExpenseLineItem(
        id: makeId(),
        name: name,
        quantity: (q != null && q > 0) ? q : 1,
        unit: unit,
        unitCostUgx: u,
      ));
      quantityCtrl.clear();
      unitCostCtrl.clear();
    }
  }

  void _commitLineItem(ExpenseLineItem savedItem, {int? index}) {
    setState(() {
      if (index != null) {
        _items[index] = savedItem;
      } else {
        _promoteSingleEntryToFirstItemIfNeeded();
        _items.add(savedItem);
      }
      if (description.text.trim().isEmpty ||
          (_items.length >= 2 && description.text.trim() == _items.first.name)) {
        final m = merchant.text.trim();
        description.text = _items.length == 1
            ? savedItem.name
            : (m.isNotEmpty
                ? '$m (${_items.length} items)'
                : '${_items.first.name} + ${_items.length - 1} more');
      }
      _recalculateTotal();
    });
  }

  Future<void> _openLineItemSheet({ExpenseLineItem? existing, int? index}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      builder: (ctx) => _LineItemEditorSheet(
        existing: existing,
        onCommit: (item) => _commitLineItem(item, index: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cashAssets = widget.store.state.assets
        .where((a) =>
            !a.archived &&
            (a.kind == AssetKind.savings || a.kind == AssetKind.investment))
        .toList();
    final formTitle = widget.existing == null ? 'New expense' : 'Edit expense';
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
                  'Scan a receipt with on-device OCR, enter quantity × unit cost or multiple line items, and optionally generate a branded PDF receipt.',
              size: 17,
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Form(
          key: formKey,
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
                title: 'Receipt & OCR scan',
                help:
                    'Scan or pick a receipt image to extract amount, merchant, date, receipt number, and category locally on-device.',
                child: _ReceiptPicker(
                  store: widget.store,
                  receipt: receipt,
                  ocrResult: _ocrResult,
                  busy: _attaching,
                  onScan: _attachFromCamera,
                  onGallery: _attachFromGallery,
                  onFile: _attachFromFiles,
                  onPreview: _previewReceipt,
                  onShare: _shareReceipt,
                  onApplyOcr: () {
                    if (_ocrResult != null) {
                      _applyOcr(_ocrResult!, overwrite: true);
                    }
                  },
                  onViewOcrText: () {
                    if (_ocrResult != null) {
                      showOcrTextSheet(
                        context,
                        title: 'Decoded receipt (OCR)',
                        result: _ocrResult!,
                        onApply: _ocrResult!.hasExtractedFields
                            ? () => _applyOcr(_ocrResult!, overwrite: true)
                            : null,
                      );
                    }
                  },
                  onClear: () async {
                    final old = receipt;
                    setState(() {
                      receipt = null;
                      _ocrResult = null;
                    });
                    if (old != null && _pendingReceipts.contains(old)) {
                      _pendingReceipts.remove(old);
                      await widget.store.deleteAttachmentRef(old);
                    }
                  },
                ),
              ),
              FormFieldBlock(
                title: 'What was it',
                required: true,
                child: TextFormField(
                  controller: description,
                  decoration: const InputDecoration(
                      hintText: 'e.g. Weekly groceries at Shoprite'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
              ),
              LGSelectWithOtherField(
                title: 'Category',
                required: true,
                selectedValue: category,
                options: _kExpenseCategories
                    .map((c) => LGSelectOption<String>(value: c, label: c))
                    .toList(),
                customController: customCategory,
                hint: 'Select spend category',
                customTitle: 'Custom category',
                customHint: 'Name this spend category',
                searchable: true,
                onSelectedChanged: (v) => setState(() => category = v),
              ),

              // Quantity, Unit, and Unit Cost breakdown (auto-computes total)
              if (_items.isEmpty) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: FormFieldBlock(
                        title: 'Quantity',
                        child: TextFormField(
                          controller: quantityCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                          ],
                          decoration: const InputDecoration(hintText: '1'),
                          onChanged: (_) => setState(_recalculateTotal),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FormFieldBlock(
                        title: 'Unit',
                        child: LGSelectField<String>(
                          value: unit,
                          sheetTitle: 'Unit',
                          searchable: false,
                          options: _kUnits
                              .map((u) =>
                                  LGSelectOption<String>(value: u, label: u))
                              .toList(),
                          onChanged: (v) => setState(() => unit = v ?? unit),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: FormFieldBlock(
                        title: 'Unit cost (UGX)',
                        child: TextFormField(
                          controller: unitCostCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration: const InputDecoration(hintText: '0'),
                          onChanged: (_) => setState(_recalculateTotal),
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              // Itemized multi-line receipt section
              SectionTitle(
                'Line items (${_items.length})',
                hint:
                    'Add every purchased item that shares this receipt — each with its own quantity, unit cost, optional category, and discount.',
                action: TextButton.icon(
                  onPressed: () => _openLineItemSheet(),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Add item'),
                ),
              ),
              if (_items.isNotEmpty) ...[
                SoftCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Column(children: [
                    for (var i = 0; i < _items.length; i++) ...[
                      Row(children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _openLineItemSheet(
                                existing: _items[i], index: i),
                            child: _LineItemRow(
                              item: _items[i],
                              parentCategory: category == kOtherSentinel
                                  ? customCategory.text.trim()
                                  : category,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove item',
                          onPressed: () => setState(() {
                            _items.removeAt(i);
                            _recalculateTotal();
                          }),
                          icon: const Icon(Icons.close,
                              color: LG.muted, size: 18),
                        ),
                      ]),
                      if (i < _items.length - 1) const Divider(height: 1),
                    ],
                    const Divider(height: 12),
                    InfoLabel(
                      label: 'Items subtotal (${_items.length})',
                      value: LG.money(_items.fold<int>(
                          0, (s, item) => s + item.lineTotalUgx)),
                    ),
                    Builder(builder: (_) {
                      final sub = _items.fold<int>(
                          0, (s, item) => s + item.lineTotalUgx);
                      final disc = parseDecimalAmount(discountCtrl.text) ?? 0;
                      final tax = parseDecimalAmount(taxCtrl.text) ?? 0;
                      final expected =
                          (sub - disc).clamp(0, sub) + (tax > 0 ? tax : 0);
                      final entered = parseDecimalAmount(amount.text) ?? 0;
                      final delta = entered - expected;
                      if (delta == 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Expanded(
                            child: Text(
                              'Total differs from items by ${LG.money(delta.abs())}',
                              style: const TextStyle(
                                  fontSize: 11.5, color: LG.warning),
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(_recalculateTotal),
                            child: const Text('Sync total'),
                          ),
                        ]),
                      );
                    }),
                  ]),
                ),
                const SizedBox(height: 14),
              ],

              FormFieldBlock(
                title: 'Total amount (UGX)',
                required: true,
                child: TextFormField(
                  controller: amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  ],
                  decoration: const InputDecoration(hintText: '0'),
                  onChanged: (_) => setState(() {}),
                  validator: requireDecimalAmount,
                ),
              ),
              ResponsiveFormRow(
                first: FormFieldBlock(
                  title: 'Discount (UGX)',
                  child: TextFormField(
                    controller: discountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                    ],
                    decoration: const InputDecoration(hintText: '0'),
                    onChanged: (_) => setState(_recalculateTotal),
                  ),
                ),
                second: FormFieldBlock(
                  title: 'Tax / VAT (UGX)',
                  child: TextFormField(
                    controller: taxCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                    ],
                    decoration: const InputDecoration(hintText: '0'),
                    onChanged: (_) => setState(_recalculateTotal),
                  ),
                ),
              ),
              FormFieldBlock(
                title: 'Merchant / payee',
                child: TextFormField(
                  controller: merchant,
                  decoration:
                      const InputDecoration(hintText: 'e.g. Shoprite Lugogo'),
                ),
              ),
              FormFieldBlock(
                title: 'Receipt / invoice no. (optional)',
                help:
                    'Leave blank to auto-assign a LonyoGang receipt reference.',
                child: TextFormField(
                  controller: receiptNumberCtrl,
                  decoration: const InputDecoration(
                      hintText: 'e.g. EFRIS-987654 or auto'),
                ),
              ),
              FormFieldBlock(
                title: 'Payment method',
                required: true,
                child: LGSelectField<String>(
                  value: _kPaymentMethods.contains(paymentMethod)
                      ? paymentMethod
                      : 'Cash',
                  sheetTitle: 'Payment method',
                  searchable: false,
                  options: _kPaymentMethods
                      .map((p) => LGSelectOption<String>(value: p, label: p))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => paymentMethod = v ?? paymentMethod),
                ),
              ),
              if (cashAssets.isNotEmpty)
                FormFieldBlock(
                  title: 'Draw from (optional)',
                  help:
                      'When set, the linked account value drops by this amount on save.',
                  child: LGSelectField<String>(
                    value: cashAssets.any((a) => a.id == assetId)
                        ? assetId
                        : null,
                    sheetTitle: 'Draw from account',
                    hint: 'Not linked',
                    allowClear: true,
                    clearLabel: 'Not linked',
                    options: cashAssets
                        .map((a) => LGSelectOption<String>(
                              value: a.id,
                              label: a.name,
                              subtitle: a.accountNumber.isNotEmpty
                                  ? 'Portfolio # ${a.accountNumber}'
                                  : a.institution,
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => assetId = v),
                  ),
                ),
              FormFieldBlock(
                title: 'Date',
                required: true,
                child: SoftCard(
                  onTap: () async {
                    final picked = await showDatePicker(
                        context: context,
                        initialDate: date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now());
                    if (picked != null) setState(() => date = picked);
                  },
                  child: Row(children: [
                    const Icon(Icons.calendar_today_outlined,
                        color: LG.navy, size: 18),
                    const SizedBox(width: 12),
                    Text(LG.date(date)),
                  ]),
                ),
              ),
              FormFieldBlock(
                title: 'Notes',
                child: TextFormField(controller: notes, maxLines: 3),
              ),
              if (receipt == null) ...[
                SoftCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Generate & attach PDF receipt',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: LG.navy),
                    ),
                    subtitle: const Text(
                      'Creates an encrypted LonyoGang PDF receipt on save',
                      style: TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    value: _generatePdfReceiptOnSave,
                    onChanged: (v) =>
                        setState(() => _generatePdfReceiptOnSave = v),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: busy ? null : _save,
                child: Text(busy ? 'Saving…' : 'Save expense'),
              ),
              if (widget.existing != null) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final confirmed = await confirmActionSheet(
                                context,
                                title: 'Archive expense?',
                                consequence:
                                    'Hides this expense from active summaries and restores any linked account drawdown. You can restore it from Settings → Archived records.',
                                confirmLabel: 'Archive expense',
                              );
                              if (!confirmed || !context.mounted) return;
                              await widget.store
                                  .archiveExpense(widget.existing!);
                              _saved = true;
                              if (context.mounted) Navigator.pop(context);
                            },
                      child: const Text('Archive'),
                    ),
                    const SizedBox(width: 16),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final confirmed = await confirmActionSheet(
                                context,
                                title: 'Delete expense?',
                                consequence:
                                    'Removes this expense record and its receipt from this device. If it drew from a linked account, that balance will be restored.',
                                confirmLabel: 'Delete expense',
                              );
                              if (!confirmed || !context.mounted) return;
                              await widget.store
                                  .removeExpense(widget.existing!.id);
                              _saved = true;
                              if (context.mounted) Navigator.pop(context);
                            },
                      child: const Text('Delete expense',
                          style: TextStyle(color: LG.negative)),
                    ),
                  ],
                ),
              ],
            ],
          );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _attachFromCamera() async {
    try {
      setState(() => _attaching = true);
      final capture = await Navigator.of(context).push<LiveReceiptCapture>(
        MaterialPageRoute<LiveReceiptCapture>(
          builder: (_) => const LiveReceiptScannerScreen(autoScanDefault: true),
        ),
      );
      if (capture != null && mounted) {
        await _ingestLiveCapture(capture);
      }
    } on PlatformException catch (e) {
      _snack('Camera unavailable: ${e.message}');
    } catch (e) {
      _snack('Scan failed: $e');
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _ingestLiveCapture(LiveReceiptCapture capture) async {
    final bytes = await File(capture.imagePath).readAsBytes();
    final ref = await widget.store.writeExpenseReceipt(
      expenseId: _expenseId,
      bytes: bytes,
      filename: capture.filename,
      mimeType: capture.mimeType,
    );
    if (!mounted) return;
    _pendingReceipts.add(ref);
    final ocr = capture.ocr;
    setState(() {
      receipt = ref;
      _ocrResult = ocr;
      if (ocr.hasExtractedFields) {
        _applyOcrValues(ocr, overwrite: false);
      }
    });
    if (ocr.hasExtractedFields) {
      _snack('Receipt saved & applied: ${ocr.summary()}');
    } else if (ocr.hasText) {
      _snack('Receipt scan attached — tap OCR card to inspect text.');
    } else {
      _snack('Receipt scan saved as encrypted attachment.');
    }
  }

  Future<void> _attachFromGallery() async {
    try {
      setState(() => _attaching = true);
      final appLock = AppLockScope.maybeOf(context);
      Future<XFile?> pick() => ImagePicker().pickImage(
            source: ImageSource.gallery,
            imageQuality: 88,
          );
      final shot = appLock != null
          ? await appLock.runWithExternalPicker(pick)
          : await pick();
      if (shot != null) {
        final mime = guessMimeType(shot.name) == 'application/octet-stream'
            ? 'image/jpeg'
            : guessMimeType(shot.name);
        await _ingestFile(shot.path, shot.name, mime: mime, runOcr: true);
      }
    } catch (e) {
      _snack('Pick failed: $e');
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _attachFromFiles() async {
    try {
      setState(() => _attaching = true);
      final appLock = AppLockScope.maybeOf(context);
      Future<FilePickerResult?> pick() =>
          FilePicker.platform.pickFiles(type: FileType.any, withData: false);
      final res = appLock != null
          ? await appLock.runWithExternalPicker(pick)
          : await pick();
      final file = res?.files.single;
      if (file?.path != null) {
        final mime = guessMimeType(file!.name);
        await _ingestFile(
          file.path!,
          file.name,
          mime: mime,
          runOcr: mime.startsWith('image/'),
        );
      }
    } catch (e) {
      _snack('File pick failed: $e');
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _ingestFile(
    String path,
    String name, {
    required String mime,
    bool runOcr = false,
  }) async {
    final bytes = await File(path).readAsBytes();
    final ref = await widget.store.writeExpenseReceipt(
      expenseId: _expenseId,
      bytes: bytes,
      filename: name,
      mimeType: mime,
    );
    OcrScanResult? ocr;
    if (runOcr) {
      ocr = await OcrService.scanReceipt(path);
    }
    if (!mounted) return;
    _pendingReceipts.add(ref);
    setState(() {
      receipt = ref;
      _ocrResult = ocr;
    });
    if (ocr != null && ocr.hasExtractedFields) {
      _applyOcr(ocr, overwrite: false);
      _snack('OCR extracted: ${ocr.summary()}');
    } else if (ocr != null && ocr.hasText) {
      _snack('Receipt text recognized — tap OCR card to inspect.');
    }
  }

  void _applyOcr(OcrScanResult ocr, {required bool overwrite}) {
    setState(() {
      _applyOcrValues(ocr, overwrite: overwrite);
    });
  }

  void _applyOcrValues(OcrScanResult ocr, {required bool overwrite}) {
    // Allocate decoded line items (multi-item receipts populate Line items;
    // single-item receipts populate Quantity × Unit cost).
    if (ocr.items.length >= 2) {
      if (overwrite || _items.isEmpty) {
        _items
          ..clear()
          ..addAll(ocr.items);
        quantityCtrl.clear();
        unitCostCtrl.clear();
      }
    } else if (ocr.items.length == 1) {
      final item = ocr.items.first;
      if (_items.isNotEmpty && overwrite) {
        _items
          ..clear()
          ..add(item);
      } else if (_items.isEmpty &&
          (overwrite ||
              (quantityCtrl.text.trim().isEmpty &&
                  unitCostCtrl.text.trim().isEmpty))) {
        quantityCtrl.text = ExpenseRecord.formatQty(item.quantity);
        if (_kUnits.contains(item.unit)) {
          unit = item.unit;
        }
        unitCostCtrl.text = item.unitCostUgx.toString();
      }
    }

    if (ocr.discountUgx != null &&
        ocr.discountUgx! > 0 &&
        (overwrite || discountCtrl.text.trim().isEmpty)) {
      discountCtrl.text = ocr.discountUgx.toString();
    }
    if (ocr.taxUgx != null &&
        ocr.taxUgx! > 0 &&
        (overwrite || taxCtrl.text.trim().isEmpty)) {
      taxCtrl.text = ocr.taxUgx.toString();
    }
    if (ocr.amountUgx != null && (overwrite || amount.text.trim().isEmpty)) {
      amount.text = ocr.amountUgx.toString();
    } else if (ocr.items.isNotEmpty &&
        (overwrite || amount.text.trim().isEmpty)) {
      _recalculateTotal();
    }
    if (ocr.merchant != null && (overwrite || merchant.text.trim().isEmpty)) {
      merchant.text = ocr.merchant!;
    }
    if (ocr.description != null &&
        (overwrite || description.text.trim().isEmpty)) {
      description.text = ocr.description!;
    }
    if (ocr.category != null &&
        _kExpenseCategories.contains(ocr.category) &&
        (overwrite || category.isEmpty)) {
      category = ocr.category!;
    }
    if (ocr.paymentMethod != null &&
        _kPaymentMethods.contains(ocr.paymentMethod) &&
        (overwrite || paymentMethod == 'Cash')) {
      paymentMethod = ocr.paymentMethod!;
    }
    if (ocr.date != null &&
        !ocr.date!.isAfter(DateTime.now()) &&
        (overwrite || widget.existing == null)) {
      date = ocr.date!;
    }
    if (ocr.referenceNumber != null &&
        (overwrite || receiptNumberCtrl.text.trim().isEmpty)) {
      receiptNumberCtrl.text = ocr.referenceNumber!;
    }
  }

  Future<void> _previewReceipt() async {
    if (receipt == null) return;
    try {
      await previewEncryptedAttachment(
        context,
        store: widget.store,
        ref: receipt!,
      );
    } catch (e) {
      _snack('Could not preview receipt: $e');
    }
  }

  Future<void> _shareReceipt() async {
    if (receipt == null) return;
    await shareEncryptedAttachment(
      context,
      store: widget.store,
      ref: receipt!,
    );
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final resolvedCategory = category == kOtherSentinel
          ? customCategory.text.trim()
          : category;
      final parsedQty = _items.isNotEmpty
          ? null
          : double.tryParse(quantityCtrl.text.replaceAll(',', '').trim());
      final parsedUnitCost =
          _items.isNotEmpty ? null : parseDecimalAmount(unitCostCtrl.text);
      final parsedDiscount = parseDecimalAmount(discountCtrl.text) ?? 0;
      final parsedTax = parseDecimalAmount(taxCtrl.text) ?? 0;

      var record = ExpenseRecord(
        id: _expenseId,
        description: description.text.trim(),
        category: resolvedCategory,
        merchant: merchant.text.trim(),
        amountUgx: parseDecimalAmount(amount.text) ?? 0,
        quantity: parsedQty != null && parsedQty > 0 ? parsedQty : null,
        unit: parsedQty != null && parsedQty > 0 ? unit : '',
        unitCostUgx: parsedUnitCost,
        discountUgx: parsedDiscount > 0 ? parsedDiscount : 0,
        taxUgx: parsedTax > 0 ? parsedTax : 0,
        receiptNumber: receiptNumberCtrl.text.trim(),
        items: List<ExpenseLineItem>.unmodifiable(_items),
        occurredAt: date,
        paymentMethod: paymentMethod,
        assetId: assetId,
        notes: notes.text.trim(),
        receipt: receipt,
      );

      if (receipt == null && _generatePdfReceiptOnSave) {
        final pdfBytes = await ReportGenerator.buildExpenseReceiptPdf(
          record,
          ownerName: widget.store.state.ownerName,
        );
        final pdfName = ReportGenerator.expenseReceiptFilename(record);
        final generatedRef = await widget.store.writeExpenseReceipt(
          expenseId: _expenseId,
          bytes: pdfBytes,
          filename: pdfName,
          mimeType: 'application/pdf',
        );
        record = record.copyWith(receipt: generatedRef);
        receipt = generatedRef;
      }

      await widget.store.upsertExpense(record);
      for (final ref in _pendingReceipts) {
        if (ref.relativePath != receipt?.relativePath) {
          unawaited(widget.store.deleteAttachmentRef(ref));
        }
      }
      _pendingReceipts.clear();
      _saved = true;
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _snack('Could not save: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Visual helper block that shows the current receipt metadata, OCR banner,
/// and the three non-wrapping attach actions (`Scan OCR`, `Gallery`, `File`).
class _ReceiptPicker extends StatelessWidget {
  final PortfolioStore store;
  final AttachmentRef? receipt;
  final OcrScanResult? ocrResult;
  final bool busy;
  final VoidCallback onScan;
  final VoidCallback onGallery;
  final VoidCallback onFile;
  final VoidCallback onPreview;
  final VoidCallback onShare;
  final VoidCallback onApplyOcr;
  final VoidCallback onViewOcrText;
  final VoidCallback onClear;

  const _ReceiptPicker({
    required this.store,
    required this.receipt,
    required this.ocrResult,
    required this.busy,
    required this.onScan,
    required this.onGallery,
    required this.onFile,
    required this.onPreview,
    required this.onShare,
    required this.onApplyOcr,
    required this.onViewOcrText,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (receipt != null)
            SoftCard(
              onTap: onPreview,
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              child: Row(children: [
                Icon(
                  receipt!.mimeType.startsWith('image/')
                      ? Icons.image_outlined
                      : Icons.attachment_rounded,
                  color: LG.navy,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(receipt!.originalFilename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 13.5)),
                        Text(
                            'Saved scan attachment · ${_sizeHuman(receipt!.sizeBytes)}',
                            style: const TextStyle(
                                color: LG.positive,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600)),
                      ]),
                ),
                IconButton(
                  tooltip: 'Share',
                  onPressed: onShare,
                  icon: const Icon(Icons.ios_share_rounded,
                      color: LG.navy, size: 19),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: onClear,
                  icon: const Icon(Icons.close, color: LG.muted, size: 19),
                ),
              ]),
            ),
          if (ocrResult != null && ocrResult!.hasText) ...[
            const SizedBox(height: 8),
            SoftCard(
              onTap: onViewOcrText,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                const Icon(Icons.document_scanner_outlined,
                    color: LG.navy, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ocrResult!.hasExtractedFields
                            ? ocrResult!.summary()
                            : 'Text recognized — tap to inspect',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: LG.navy),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          ocrResult!.looksHandwritten
                              ? 'Handwritten'
                              : 'Typed / printed',
                          ocrResult!.targetLabel,
                          if (ocrResult!.items.isNotEmpty)
                            '${ocrResult!.items.length} ${ocrResult!.items.length == 1 ? 'item' : 'items'}',
                          'Tap to review',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: LG.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (ocrResult!.hasExtractedFields)
                  TextButton(
                    onPressed: onApplyOcr,
                    child: const Text('Apply'),
                  ),
              ]),
            ),
          ],
          if (receipt == null)
            AttachActionBar(
              busy: busy,
              scanLabel: 'Scan OCR',
              onScan: onScan,
              onGallery: onGallery,
              onFile: onFile,
            ),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(
                  minHeight: 3, color: LG.navy, backgroundColor: LG.line),
            ),
        ],
      );

  static String _sizeHuman(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Dedicated StatefulWidget for adding or editing a purchased line item on an
/// expense receipt. Owns its own [TextEditingController] lifecycle so closing
/// animations never touch disposed controllers, and supports rapid multi-item
/// entry via "Add & next".
class _LineItemEditorSheet extends StatefulWidget {
  final ExpenseLineItem? existing;
  final ValueChanged<ExpenseLineItem> onCommit;

  const _LineItemEditorSheet({
    this.existing,
    required this.onCommit,
  });

  @override
  State<_LineItemEditorSheet> createState() => _LineItemEditorSheetState();
}

class _LineItemEditorSheetState extends State<_LineItemEditorSheet> {
  final _sheetForm = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _qty = TextEditingController(
      text: widget.existing == null
          ? '1'
          : ExpenseRecord.formatQty(widget.existing!.quantity));
  late final TextEditingController _unitCost = TextEditingController(
      text: widget.existing == null
          ? ''
          : widget.existing!.unitCostUgx.toString());
  late final TextEditingController _discount = TextEditingController(
      text: (widget.existing?.discountUgx ?? 0) > 0
          ? widget.existing!.discountUgx.toString()
          : '');
  late final TextEditingController _notes =
      TextEditingController(text: widget.existing?.notes ?? '');

  late String _unit = widget.existing != null &&
          _kUnits.contains(widget.existing!.unit)
      ? widget.existing!.unit
      : 'pcs';
  late String _category = widget.existing != null &&
          widget.existing!.category.isNotEmpty &&
          _kExpenseCategories.contains(widget.existing!.category)
      ? widget.existing!.category
      : '';
  int _addedCount = 0;

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _unitCost.dispose();
    _discount.dispose();
    _notes.dispose();
    super.dispose();
  }

  int _previewTotal() {
    final q = double.tryParse(_qty.text.trim()) ?? 0;
    final c = parseDecimalAmount(_unitCost.text) ?? 0;
    final d = parseDecimalAmount(_discount.text) ?? 0;
    final gross = (q * c).round();
    return (gross - d).clamp(0, gross);
  }

  ExpenseLineItem _buildCurrentItem() {
    final qty = double.parse(_qty.text.trim());
    final cost = parseDecimalAmount(_unitCost.text) ?? 0;
    final disc = parseDecimalAmount(_discount.text) ?? 0;
    return ExpenseLineItem(
      id: widget.existing?.id.isNotEmpty == true
          ? widget.existing!.id
          : makeId(),
      name: _name.text.trim(),
      category: _category,
      quantity: qty,
      unit: _unit,
      unitCostUgx: cost,
      discountUgx: disc > 0 ? disc : 0,
      notes: _notes.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Form(
          key: _sheetForm,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isNew ? 'Add purchased item' : 'Edit purchased item',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (_addedCount > 0)
                        Text(
                          '$_addedCount ${_addedCount == 1 ? 'item' : 'items'} added to receipt',
                          style: const TextStyle(
                              color: LG.positive,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                Text(
                  LG.money(_previewTotal()),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: LG.navy,
                    fontFeatures: LG.tabular,
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              FormFieldBlock(
                title: 'Item name',
                required: true,
                child: TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      hintText: 'e.g. Cooking oil 5L, Cement, Soap'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Quantity',
                      required: true,
                      child: TextFormField(
                        controller: _qty,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                        ],
                        onChanged: (_) => setState(() {}),
                        validator: (v) {
                          final n = double.tryParse(v?.trim() ?? '');
                          return n == null || n <= 0 ? 'Invalid' : null;
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Unit',
                      child: DropdownButtonFormField<String>(
                        initialValue: _unit,
                        isExpanded: true,
                        items: _kUnits
                            .map((u) =>
                                DropdownMenuItem(value: u, child: Text(u)))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _unit = v ?? _unit),
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: FormFieldBlock(
                      title: 'Unit cost (UGX)',
                      required: true,
                      child: TextFormField(
                        controller: _unitCost,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                        onChanged: (_) => setState(() {}),
                        validator: requireDecimalAmount,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FormFieldBlock(
                      title: 'Discount (UGX)',
                      child: TextFormField(
                        controller: _discount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ),
                ],
              ),
              FormFieldBlock(
                title: 'Item category (optional)',
                help:
                    'Use when one receipt covers multiple categories (e.g. groceries + personal care).',
                child: DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Same as receipt category')),
                    ..._kExpenseCategories.map(
                        (c) => DropdownMenuItem(value: c, child: Text(c))),
                  ],
                  onChanged: (v) => setState(() => _category = v ?? ''),
                ),
              ),
              FormFieldBlock(
                title: 'Item note (optional)',
                child: TextFormField(
                  controller: _notes,
                  decoration: const InputDecoration(
                      hintText: 'Brand, size, warranty, or spec'),
                ),
              ),
              const SizedBox(height: 6),
              if (isNew)
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        if (!_sheetForm.currentState!.validate()) return;
                        widget.onCommit(_buildCurrentItem());
                        setState(() {
                          _addedCount++;
                          _name.clear();
                          _qty.text = '1';
                          _unitCost.clear();
                          _discount.clear();
                          _notes.clear();
                          _category = '';
                        });
                      },
                      child: const Text('Add & next'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        if (!_sheetForm.currentState!.validate()) return;
                        widget.onCommit(_buildCurrentItem());
                        Navigator.pop(context);
                      },
                      child: const Text('Add item'),
                    ),
                  ),
                ])
              else
                ElevatedButton(
                  onPressed: () {
                    if (!_sheetForm.currentState!.validate()) return;
                    widget.onCommit(_buildCurrentItem());
                    Navigator.pop(context);
                  },
                  child: const Text('Update item'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
