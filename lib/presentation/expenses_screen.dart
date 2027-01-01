import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/design.dart';
import '../data/ocr_service.dart';
import '../data/portfolio_store.dart';
import '../data/report_generator.dart';
import '../domain/models.dart';
import 'attachments_block.dart';
import 'components.dart';
import 'forms.dart' show kOtherSentinel, parseDecimalAmount, requireDecimalAmount;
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
            if (_filter != null && e.category != _filter) return false;
            if (query.isEmpty) return true;
            return e.description.toLowerCase().contains(query) ||
                e.merchant.toLowerCase().contains(query) ||
                e.category.toLowerCase().contains(query) ||
                e.receiptNumber.toLowerCase().contains(query) ||
                e.items.any((it) => it.name.toLowerCase().contains(query)) ||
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
          final categories = all.map((e) => e.category).toSet().toList()
            ..sort();

          final catTotals = <String, int>{};
          for (final ex in byPeriod) {
            catTotals[ex.category] =
                (catTotals[ex.category] ?? 0) + ex.amountUgx;
          }
          final topCategories = catTotals.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          return Scaffold(
            appBar: AppBar(
              title: const Text('Daily expenses'),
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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 100),
                children: [
                  const PageHeading('Daily expenses',
                      hint:
                          'Log itemized purchases with quantities & unit costs, scan receipts with on-device OCR, and generate branded PDF receipts.'),
                  // Dark-navy spending hero card
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                    decoration: BoxDecoration(
                      color: LG.navy,
                      borderRadius: BorderRadius.circular(LG.r),
                    ),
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
                            height: 1,
                            color: LG.white.withValues(alpha: 0.12)),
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
                                color: LG.navy,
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
                    ...filtered.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ExpenseTile(store: widget.store, expense: e))),
                ],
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
    if (expense.items.isNotEmpty) {
      return '${expense.items.length} ${expense.items.length == 1 ? 'item' : 'items'}';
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
      if (expense.category.isNotEmpty) expense.category,
      if (expense.merchant.isNotEmpty) expense.merchant,
      if (unitText != null) unitText,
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
                    subtitle: current.effectiveReceiptNumber,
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
                        const SizedBox(height: 6),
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
                            _LineItemRow(item: current.items[i]),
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
  const _LineItemRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final qty = ExpenseRecord.formatQty(item.quantity);
    final unit = item.unit.isNotEmpty ? ' ${item.unit}' : '';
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
                  '$qty$unit × ${LG.money(item.unitCostUgx)}',
                  style: const TextStyle(
                      color: LG.muted,
                      fontSize: 12,
                      fontFeatures: LG.tabular),
                ),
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
  const ExpenseForm({
    super.key,
    required this.store,
    this.existing,
    this.autoTriggerScan = false,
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
    taxCtrl.dispose();
    receiptNumberCtrl.dispose();
    customCategory.dispose();
    notes.dispose();
    super.dispose();
  }

  /// Automatically recalculates total amount when line items or quantity × unit
  /// cost + tax are edited.
  void _recalculateTotal() {
    final tax = parseDecimalAmount(taxCtrl.text) ?? 0;
    if (_items.isNotEmpty) {
      final sub = _items.fold<int>(0, (s, item) => s + item.lineTotalUgx);
      amount.text = (sub + tax).toString();
      return;
    }
    final q = double.tryParse(quantityCtrl.text.replaceAll(',', '').trim());
    final u = parseDecimalAmount(unitCostCtrl.text);
    if (q != null && q > 0 && u != null && u >= 0) {
      final total = (q * u).round() + tax;
      amount.text = total.toString();
    }
  }

  Future<void> _openLineItemSheet({ExpenseLineItem? existing, int? index}) async {
    final itemName = TextEditingController(text: existing?.name ?? '');
    final itemQty = TextEditingController(
        text: existing == null
            ? '1'
            : ExpenseRecord.formatQty(existing.quantity));
    final itemUnitCost = TextEditingController(
        text: existing == null ? '' : existing.unitCostUgx.toString());
    var itemUnit = existing != null && _kUnits.contains(existing.unit)
        ? existing.unit
        : 'pcs';
    final sheetForm = GlobalKey<FormState>();

    final savedItem = await showModalBottomSheet<ExpenseLineItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Form(
              key: sheetForm,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null ? 'Add line item' : 'Edit line item',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 14),
                  FormFieldBlock(
                    title: 'Item name',
                    required: true,
                    child: TextFormField(
                      controller: itemName,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                          hintText: 'e.g. Cooking oil 5L, Petrol'),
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
                            controller: itemQty,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[\d.]')),
                            ],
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
                            initialValue: itemUnit,
                            isExpanded: true,
                            items: _kUnits
                                .map((u) =>
                                    DropdownMenuItem(value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) =>
                                setModalState(() => itemUnit = v ?? itemUnit),
                          ),
                        ),
                      ),
                    ],
                  ),
                  FormFieldBlock(
                    title: 'Unit cost (UGX)',
                    required: true,
                    child: TextFormField(
                      controller: itemUnitCost,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                      ],
                      decoration: const InputDecoration(hintText: '0'),
                      validator: requireDecimalAmount,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ElevatedButton(
                    onPressed: () {
                      if (!sheetForm.currentState!.validate()) return;
                      final qty = double.parse(itemQty.text.trim());
                      final cost = parseDecimalAmount(itemUnitCost.text) ?? 0;
                      Navigator.pop(
                        ctx,
                        ExpenseLineItem(
                          name: itemName.text.trim(),
                          quantity: qty,
                          unit: itemUnit,
                          unitCostUgx: cost,
                        ),
                      );
                    },
                    child: Text(existing == null ? 'Add item' : 'Update item'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    itemName.dispose();
    itemQty.dispose();
    itemUnitCost.dispose();
    if (savedItem == null || !mounted) return;
    setState(() {
      if (index != null) {
        _items[index] = savedItem;
      } else {
        _items.add(savedItem);
      }
      if (description.text.trim().isEmpty) {
        description.text = _items.length == 1
            ? savedItem.name
            : '${_items.first.name} + ${_items.length - 1} more';
      }
      _recalculateTotal();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cashAssets = widget.store.state.assets
        .where((a) =>
            !a.archived &&
            (a.kind == AssetKind.savings || a.kind == AssetKind.investment))
        .toList();
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null ? 'New expense' : 'Edit expense')),
      body: SafeArea(
        child: Form(
          key: formKey,
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              PageHeading(
                widget.existing == null ? 'New expense' : 'Edit expense',
                hint:
                    'Scan a receipt with on-device OCR, enter quantity × unit cost or multiple line items, and optionally generate a branded PDF receipt.',
              ),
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
                        title: 'Receipt text (OCR)',
                        result: _ocrResult!,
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
              FormFieldBlock(
                title: 'Category',
                required: true,
                child: DropdownButtonFormField<String>(
                  initialValue: category.isEmpty ? null : category,
                  isExpanded: true,
                  items: [
                    ..._kExpenseCategories.map(
                        (c) => DropdownMenuItem(value: c, child: Text(c))),
                    const DropdownMenuItem(
                        value: kOtherSentinel, child: Text('Other…')),
                  ],
                  onChanged: (v) => setState(() => category = v ?? ''),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Pick a category' : null,
                ),
              ),
              if (category == kOtherSentinel)
                FormFieldBlock(
                  title: 'Custom category',
                  child: TextFormField(
                    controller: customCategory,
                    decoration: const InputDecoration(
                        hintText: 'Name this spend category'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Describe the category'
                        : null,
                  ),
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
                        child: DropdownButtonFormField<String>(
                          initialValue: unit,
                          isExpanded: true,
                          items: _kUnits
                              .map((u) =>
                                  DropdownMenuItem(value: u, child: Text(u)))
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
                    'Optional itemized breakdown for multi-item purchases and PDF receipts.',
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
                            child: _LineItemRow(item: _items[i]),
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
                  ]),
                ),
                const SizedBox(height: 14),
              ],

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: FormFieldBlock(
                      title: 'Total amount (UGX)',
                      required: true,
                      child: TextFormField(
                        controller: amount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                        validator: requireDecimalAmount,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FormFieldBlock(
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
                ],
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
                child: DropdownButtonFormField<String>(
                  initialValue: _kPaymentMethods.contains(paymentMethod)
                      ? paymentMethod
                      : 'Cash',
                  isExpanded: true,
                  items: _kPaymentMethods
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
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
                  child: DropdownButtonFormField<String?>(
                    initialValue: cashAssets.any((a) => a.id == assetId)
                        ? assetId
                        : null,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('Not linked')),
                      ...cashAssets.map((a) => DropdownMenuItem<String?>(
                          value: a.id, child: Text(a.name))),
                    ],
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
          ),
        ),
      ),
    );
  }

  Future<void> _attachFromCamera() async {
    try {
      setState(() => _attaching = true);
      final picker = ImagePicker();
      final shot = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 88,
      );
      if (shot != null) {
        final mime = guessMimeType(shot.name) == 'application/octet-stream'
            ? 'image/jpeg'
            : guessMimeType(shot.name);
        await _ingestFile(shot.path, shot.name, mime: mime, runOcr: true);
      }
    } on PlatformException catch (e) {
      _snack('Camera unavailable: ${e.message}');
    } catch (e) {
      _snack('Scan failed: $e');
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _attachFromGallery() async {
    try {
      setState(() => _attaching = true);
      final picker = ImagePicker();
      final shot = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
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
      final pick = await FilePicker.platform
          .pickFiles(type: FileType.any, withData: false);
      final file = pick?.files.single;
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
      if (ocr.amountUgx != null && (overwrite || amount.text.trim().isEmpty)) {
        amount.text = ocr.amountUgx.toString();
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
    });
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
                            '${_sizeHuman(receipt!.sizeBytes)} · ${receipt!.mimeType}',
                            style: const TextStyle(
                                color: LG.muted, fontSize: 11.5)),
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
                  child: Text(
                    ocrResult!.hasExtractedFields
                        ? 'OCR: ${ocrResult!.summary()}'
                        : 'Text recognized — tap to view',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: LG.navy),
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
