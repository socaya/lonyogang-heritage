import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/design.dart';
import '../data/fx_remote.dart';
import '../data/portfolio_store.dart';
import '../domain/finance.dart';
import '../domain/models.dart';
import 'components.dart';
import 'form_options.dart';
import 'online_scope.dart';
import 'widgets.dart';
import 'wealth_screens.dart';

/// Target allocations, actual weights, and the resulting drift. Expressed as
/// basis points to match the rest of the domain model.
class AllocationScreen extends StatefulWidget {
  final PortfolioStore store;
  const AllocationScreen({super.key, required this.store});
  @override
  State<AllocationScreen> createState() => _AllocationScreenState();
}

class _AllocationScreenState extends State<AllocationScreen> {
  final Map<String, TextEditingController> _controllers = {};
  bool _saving = false;

  TextEditingController _controllerFor(WealthAsset a) {
    return _controllers.putIfAbsent(
      a.id,
      () => TextEditingController(
        text: ((widget.store.state.targetWeightsBps[a.id] ?? 0) / 100)
            .toStringAsFixed(1),
      ),
    );
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _draftTotalPct(List<WealthAsset> activeAssets) {
    var sum = 0.0;
    for (final a in activeAssets) {
      final raw = _controllers[a.id]?.text ??
          ((widget.store.state.targetWeightsBps[a.id] ?? 0) / 100)
              .toStringAsFixed(1);
      final parsed = double.tryParse(raw.trim());
      if (parsed != null && parsed > 0) sum += parsed;
    }
    return sum;
  }

  Future<void> _saveAll(List<WealthAsset> activeAssets) async {
    setState(() => _saving = true);
    try {
      for (final a in activeAssets) {
        final ctrl = _controllers[a.id];
        if (ctrl == null) continue;
        final value = double.tryParse(ctrl.text.trim()) ?? 0;
        final bps = (value * 100).round().clamp(0, 10000);
        await widget.store.setTargetWeight(a.id, bps);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Target weights saved')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final drifts = allocationDrift(
            widget.store.state.assets, widget.store.state.targetWeightsBps);
        final activeAssets =
            widget.store.state.assets.where((a) => !a.archived).toList();
        final draftTotal = _draftTotalPct(activeAssets);
        final over = draftTotal > 100.05;
        return WealthPage(
            title: 'Target allocation',
            subtitle:
                'Compare your recorded weights against the mix you want to hold.',
            children: [
              if (drifts.isEmpty)
                const EmptySection(
                    title: 'No targets yet',
                    detail:
                        'Set target percentages for one or more assets to see drift here.')
              else ...drifts.map((d) {
                final driftPct = d.driftBps / 100;
                final color = driftPct.abs() < 5
                    ? LG.sage
                    : driftPct < 0
                        ? LG.gold
                        : LG.navy;
                return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                        child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(d.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800))),
                          Text('${driftPct >= 0 ? '+' : ''}${driftPct.toStringAsFixed(1)}%',
                              style: TextStyle(
                                  color: color, fontWeight: FontWeight.w800))
                        ]),
                        const SizedBox(height: 10),
                        LinearProgressIndicator(
                          value: (d.actualBps / 10000).clamp(0, 1).toDouble(),
                          minHeight: 8,
                          color: LG.sage,
                          backgroundColor: LG.sageSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        const SizedBox(height: 6),
                        Text(
                            'Target ${(d.targetBps / 100).toStringAsFixed(1)}% · Actual ${(d.actualBps / 100).toStringAsFixed(1)}%',
                            style: const TextStyle(color: LG.muted, fontSize: 12)),
                      ],
                    )));
              }),
              const SizedBox(height: 16),
              SectionTitle(
                'Set targets',
                action: Text(
                  'Total: ${draftTotal.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: over ? LG.negative : LG.muted,
                  ),
                ),
              ),
              ...activeAssets.map((a) {
                final ctrl = _controllerFor(a);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    child: Row(children: [
                      Expanded(
                          child: Text(a.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      const SizedBox(width: 10),
                      SizedBox(
                          width: 96,
                          child: TextField(
                              controller: ctrl,
                              onChanged: (_) => setState(() {}),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[\d.]')),
                              ],
                              decoration: const InputDecoration(
                                  isDense: true, suffixText: '%'),
                              onSubmitted: (_) => _saveAll(activeAssets)))
                    ]),
                  ),
                );
              }),
              if (over)
                const Padding(
                  padding: EdgeInsets.only(top: 4, bottom: 8),
                  child: Text(
                    'Combined target weights exceed 100%. Adjust before saving.',
                    style: TextStyle(color: LG.negative, fontSize: 12),
                  ),
                ),
              if (activeAssets.isNotEmpty) ...[
                const SizedBox(height: 12),
                PrimaryCTA(
                  label: _saving ? 'Saving…' : 'Save target weights',
                  loading: _saving,
                  showArrow: false,
                  onPressed: over ? null : () => _saveAll(activeAssets),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                  'Targets do not change recorded values; they show how far your portfolio has drifted from your plan.',
                  style: TextStyle(color: LG.muted, fontSize: 12, height: 1.5)),
            ]);
      });
}

class FxRatesScreen extends StatefulWidget {
  final PortfolioStore store;
  const FxRatesScreen({super.key, required this.store});
  @override
  State<FxRatesScreen> createState() => _FxRatesScreenState();
}

class _FxRatesScreenState extends State<FxRatesScreen> {
  final _formKey = GlobalKey<FormState>();
  String _currencyChoice = 'USD';
  final currency = TextEditingController();
  final amount = TextEditingController();
  DateTime asOf = DateTime.now();
  String _sourceChoice = '';
  final source = TextEditingController();
  bool _refreshing = false;
  String? _refreshError;

  @override
  void dispose() {
    currency.dispose();
    amount.dispose();
    source.dispose();
    super.dispose();
  }

  Future<void> _refreshFromServer(Uri baseUri) async {
    setState(() {
      _refreshing = true;
      _refreshError = null;
    });
    final client = FxRemoteClient(baseUri: baseUri);
    try {
      final remote = await client.fetchRates();
      for (final rate in remote) {
        await widget.store.upsertFxRate(rate);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Imported ${remote.length} server-verified rates.')));
    } catch (e) {
      setState(() => _refreshError = '$e');
    } finally {
      client.close();
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final c = (_currencyChoice == kOtherOptionValue
            ? currency.text
            : _currencyChoice)
        .trim()
        .toUpperCase();
    final parsed = double.tryParse(amount.text.replaceAll(',', '').trim());
    if (c.length != 3 || parsed == null || parsed <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter a 3-letter code and positive quote')));
      return;
    }
    final resolvedSource =
        _sourceChoice == kOtherOptionValue ? source.text.trim() : _sourceChoice;
    final micros = (parsed * 1000000).round();
    final whole = parsed.round().clamp(1, 1 << 62);
    await widget.store.upsertFxRate(FxRate(
      currency: c,
      ugxPerUnit: whole,
      ugxPerUnitMicros: micros,
      asOf: asOf,
      source: resolvedSource,
    ));
    currency.clear();
    amount.clear();
    source.clear();
    if (mounted) setState(() => _sourceChoice = '');
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final rates = [...widget.store.state.fxRates]
          ..sort((a, b) => b.asOf.compareTo(a.asOf));
        final remote = OnlineScope.maybeOf(context)?.sync?.baseUri;
        return WealthPage(
            title: 'FX reference rates',
            subtitle: remote == null
                ? 'Private, user-entered rates used only for display. Enter the UGX equivalent of 1 unit of foreign currency with its effective date; older quotes remain auditable.'
                : 'Manual entries are kept locally. Tap Refresh from server to fold in signed quotes; older quotes remain auditable.',
            children: [
              if (remote != null) ...[
                const SizedBox(height: 6),
                PrimaryCTA(
                  label: _refreshing
                      ? 'Fetching server rates…'
                      : 'Refresh from server',
                  loading: _refreshing,
                  showArrow: false,
                  onPressed: () async => _refreshFromServer(remote),
                ),
                if (_refreshError != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_refreshError!,
                          style:
                              const TextStyle(color: LG.negative, fontSize: 12))),
                const SizedBox(height: 14),
              ],
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LGSelectWithOtherField(
                      title: 'Currency',
                      required: true,
                      selectedValue: _currencyChoice,
                      options: kForeignCurrencies
                          .map((code) => LGSelectOption<String>(
                                value: code,
                                label: code,
                                subtitle: kCurrencyDirectory[code],
                              ))
                          .toList(),
                      customController: currency,
                      hint: 'Select currency',
                      otherLabel: 'Other ISO code…',
                      customTitle: '3-letter currency code',
                      customHint: 'e.g. JPY, CNY, NGN',
                      customCapitalization: TextCapitalization.characters,
                      searchable: true,
                      customValidator: (v) {
                        final raw = (v ?? '').trim().toUpperCase();
                        return raw.length == 3
                            ? null
                            : 'Enter a 3-letter ISO code';
                      },
                      onSelectedChanged: (v) =>
                          setState(() => _currencyChoice = v),
                    ),
                    FormFieldBlock(
                      title: 'UGX per unit',
                      required: true,
                      child: TextFormField(
                        controller: amount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration:
                            const InputDecoration(hintText: '3,750.50'),
                        validator: (v) {
                          final parsed = double.tryParse(
                              (v ?? '').replaceAll(',', '').trim());
                          return parsed == null || parsed <= 0
                              ? 'Enter a positive UGX rate'
                              : null;
                        },
                      ),
                    ),
                    FormFieldBlock(
                      title: 'Effective date',
                      child: SoftCard(
                        onTap: () async {
                          final v = await showDatePicker(
                              context: context,
                              initialDate: asOf,
                              firstDate: DateTime(1990),
                              lastDate: DateTime.now()
                                  .add(const Duration(days: 365)));
                          if (v != null) setState(() => asOf = v);
                        },
                        child: Row(children: [
                          const Icon(Icons.calendar_today_outlined,
                              color: LG.sage),
                          const SizedBox(width: 10),
                          Text(LG.date(asOf)),
                          const Spacer(),
                          const Icon(Icons.chevron_right_rounded,
                              color: LG.muted, size: 18),
                        ]),
                      ),
                    ),
                    LGSelectWithOtherField(
                      title: 'Rate source (optional)',
                      selectedValue: _sourceChoice,
                      options: kFxRateSources
                          .map((s) => LGSelectOption<String>(value: s, label: s))
                          .toList(),
                      customController: source,
                      hint: 'Select rate source',
                      customTitle: 'Custom rate source',
                      customHint: 'e.g. Stanbic treasury desk, Forex bureau',
                      allowClear: true,
                      searchable: false,
                      onSelectedChanged: (v) =>
                          setState(() => _sourceChoice = v),
                    ),
                    ElevatedButton(
                        onPressed: _submit, child: const Text('Save FX rate')),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const SectionTitle('Recorded rates'),
              if (rates.isEmpty)
                const EmptySection(
                    title: 'No FX rates yet',
                    detail: 'Add one above to start building a history.')
              else ...rates.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                      child: Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(
                              r.ugxPerUnitMicros != null
                                  ? '${r.currency} · UGX ${r.effectiveRate.toStringAsFixed(2)}'
                                  : '${r.currency} · ${LG.money(r.ugxPerUnit)}',
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text(
                              '${LG.date(r.asOf)}${r.source.isEmpty ? '' : ' · ${r.source}'}',
                              style: const TextStyle(color: LG.muted, fontSize: 12)),
                        ])),
                    IconButton(
                        onPressed: () =>
                            widget.store.removeFxRate(r.currency, r.asOf),
                        icon: const Icon(Icons.delete_outline, color: LG.muted)),
                  ])))),
            ]);
      });
}

class ScheduledContributionsScreen extends StatelessWidget {
  final PortfolioStore store;
  const ScheduledContributionsScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final now = DateTime.now();
        final schedules = [...store.state.scheduled]
          ..sort((a, b) => a.nextFire.compareTo(b.nextFire));
        final due = dueSchedules(store.state.scheduled, now);
        return WealthPage(
            title: 'Scheduled contributions',
            subtitle:
                'Recurring contributions you plan to post automatically on due dates.',
            children: [
              if (due.isNotEmpty) ...[
                const SectionTitle('Due now'),
                ...due.map((s) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SoftCard(
                        child: Row(children: [
                          const Icon(Icons.event_available,
                              color: LG.navy, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(s.name,
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text(
                                    '${LG.money(s.amountUgx, compact: true)} · ${s.frequency.name}',
                                    style: const TextStyle(color: LG.muted, fontSize: 12))
                              ])),
                          TextButton(
                              onPressed: () => store.fireSchedule(s),
                              child: const Text('Post now'))
                        ])))),
                const SizedBox(height: 18),
              ],
              const SectionTitle('All schedules'),
              if (schedules.isEmpty)
                const EmptySection(
                    title: 'Nothing scheduled',
                    detail: 'Add a recurring contribution to see upcoming postings here.')
              else ...schedules.map((s) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Semantics(
                    label:
                        '${s.name}, ${LG.money(s.amountUgx, compact: true)} ${s.frequency.name}, next due ${LG.date(s.nextFire)}, ${s.active ? "active" : "paused"}',
                    button: true,
                    child: SoftCard(
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => ScheduleForm(store: store, existing: s))),
                        child: Row(children: [
                          Semantics(
                            label: s.active ? 'Pause schedule' : 'Resume schedule',
                            child: Switch.adaptive(
                                value: s.active,
                                onChanged: (v) =>
                                    store.pauseSchedule(s.id, active: v)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(s.name,
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text(
                                    '${LG.money(s.amountUgx, compact: true)} · ${s.frequency.name} · next ${LG.date(s.nextFire)}',
                                    style: const TextStyle(color: LG.muted, fontSize: 12)),
                              ])),
                          const Icon(Icons.chevron_right, color: LG.muted),
                        ])),
                  ))),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute<void>(builder: (_) => ScheduleForm(store: store))),
                  icon: const Icon(Icons.add),
                  label: const Text('New scheduled contribution')),
            ]);
      });
}

class ScheduleForm extends StatefulWidget {
  final PortfolioStore store;
  final ScheduledContribution? existing;
  const ScheduleForm({super.key, required this.store, this.existing});
  @override
  State<ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends State<ScheduleForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late final amount = TextEditingController(
      text: widget.existing?.amountUgx.toString() ?? '');
  late ContributionFrequency frequency =
      widget.existing?.frequency ?? ContributionFrequency.monthly;
  late DateTime nextFire = widget.existing?.nextFire ??
      DateTime.now().add(const Duration(days: 30));
  late String? assetId = widget.existing?.assetId;

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assets =
        widget.store.state.assets.where((x) => !x.archived).toList();
    final formTitle = widget.existing == null
        ? 'New scheduled contribution'
        : 'Edit scheduled contribution';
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
                  'A recurring ledger entry you commit to posting on each due date.',
              size: 17,
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Form(
          key: form,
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
                      decoration: const InputDecoration(
                          hintText: 'e.g. Monthly SACCO contribution'),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Amount (UGX)',
                    required: true,
                    child: TextFormField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      validator: (v) {
                        final n = int.tryParse((v ?? '').replaceAll(',', ''));
                        return n == null || n <= 0
                            ? 'Enter a positive UGX amount'
                            : null;
                      },
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Frequency',
                    required: true,
                    child: LGSelectField<ContributionFrequency>(
                      value: frequency,
                      sheetTitle: 'Contribution frequency',
                      searchable: false,
                      options: ContributionFrequency.values
                          .map((f) => LGSelectOption<ContributionFrequency>(
                              value: f, label: contributionFrequencyLabel(f)))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => frequency = v ?? frequency),
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Next due date',
                    required: true,
                    child: SoftCard(
                      onTap: () async {
                        final v = await showDatePicker(
                            context: context,
                            initialDate: nextFire,
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 30)),
                            lastDate: DateTime(2100));
                        if (v != null) setState(() => nextFire = v);
                      },
                      child: Row(children: [
                        const Icon(Icons.event_available_outlined,
                            color: LG.sage),
                        const SizedBox(width: 10),
                        Text(LG.date(nextFire)),
                        const Spacer(),
                        const Icon(Icons.chevron_right_rounded,
                            color: LG.muted, size: 18),
                      ]),
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Associated asset (optional)',
                    child: LGSelectField<String>(
                      value: assets.any((a) => a.id == assetId)
                          ? assetId
                          : null,
                      sheetTitle: 'Associated asset',
                      hint: 'Portfolio-level',
                      allowClear: true,
                      clearLabel: 'Portfolio-level',
                      options: assets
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
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () async {
                      if (!form.currentState!.validate()) return;
                      final earliest =
                          DateTime.now().subtract(const Duration(days: 30));
                      if (nextFire.isBefore(earliest)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Next due date can be at most 30 days in the past')));
                        return;
                      }
                      final n = int.parse(amount.text.replaceAll(',', ''));
                      await widget.store.upsertSchedule(ScheduledContribution(
                          id: widget.existing?.id ?? makeId(),
                          name: name.text.trim(),
                          amountUgx: n,
                          assetId: assetId,
                          frequency: frequency,
                          nextFire: nextFire,
                          lastFired: widget.existing?.lastFired,
                          active: widget.existing?.active ?? true));
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: const Text('Save schedule'),
                  ),
                  if (widget.existing != null) ...[
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () async {
                        await widget.store.deleteSchedule(widget.existing!.id);
                        if (context.mounted) Navigator.pop(context);
                      },
                      child: const Text('Delete schedule',
                          style: TextStyle(color: LG.negative)),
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
}

/// Historical wealth trend (F06). Synthesizes net-worth snapshots from the
/// valuation history and shows an honest "Not enough history" state when
/// the series is too short to be meaningful.
class HistoricalTrendScreen extends StatelessWidget {
  final PortfolioStore store;
  const HistoricalTrendScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final snapshots = wealthHistory(
            store.state.assets, store.state.liabilities, store.state.valuations);
        return WealthPage(
            title: 'Wealth trend',
            subtitle:
                'Derived from the dated valuations you have recorded. We never fabricate a growth curve.',
            children: [
              if (snapshots.length < 2)
                const AppEmptyState(
                  title: 'Not enough history yet',
                  detail:
                      'Record at least two dated valuations for any asset to see a wealth trend. The series uses the freshest value known at each date.',
                  icon: Icons.insights_outlined,
                )
              else ...[
                SoftCard(
                    color: LG.navy,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      const Text('RECORDED NET WORTH TREND',
                          style: TextStyle(
                              color: LG.onDarkMuted,
                              fontSize: 11,
                              letterSpacing: 1.1,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 12),
                      SizedBox(
                          height: 120,
                          child: Sparkline(
                              values: [
                                for (final s in snapshots)
                                  s.netWorthUgx.toDouble()
                              ],
                              lineColor: LG.gold,
                              fillColor: LG.gold.withValues(alpha: 0.18))),
                      const SizedBox(height: 10),
                      Text(
                          '${LG.money(snapshots.first.netWorthUgx, compact: true)} → ${LG.money(snapshots.last.netWorthUgx, compact: true)}',
                          style: const TextStyle(
                              color: LG.onDark,
                              fontWeight: FontWeight.w700,
                              fontFeatures: LG.tabular)),
                    ])),
                const SizedBox(height: 18),
                const SectionTitle('Snapshots'),
                SoftCard(
                    child: Column(
                        children: [
                  for (var i = snapshots.length - 1; i >= 0; i--) ...[
                    Row(children: [
                      Expanded(
                          child: Text(LG.date(snapshots[i].at),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      Text(LG.money(snapshots[i].netWorthUgx, compact: true),
                          style:
                              const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                    if (i > 0) const Divider(),
                  ],
                ])),
                const SizedBox(height: 16),
                const Text(
                    'Liabilities are carried at the current outstanding balance because dated debt history is not yet modelled. Treat older snapshots as directional, not audited.',
                    style:
                        TextStyle(color: LG.muted, fontSize: 12, height: 1.5)),
              ],
            ]);
      });
}

/// Per-asset performance (F07). Shows the asset's TWR, XIRR, a cashflow
/// table and a valuation sparkline. Every number is derived from recorded
/// state — no projections or fabricated curves.
class AssetPerformanceScreen extends StatelessWidget {
  final PortfolioStore store;
  final WealthAsset asset;
  const AssetPerformanceScreen(
      {super.key, required this.store, required this.asset});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final current = store.state.assets.firstWhere(
          (a) => a.id == asset.id,
          orElse: () => asset,
        );
        final now = DateTime.now();
        final metrics = assetReturns(
            current, store.state.valuations, store.state.events, now);
        final history = store.state.valuations
            .where((v) => v.assetId == current.id)
            .toList()
          ..sort((a, b) => a.asOf.compareTo(b.asOf));
        final related = store.state.events
            .where((e) =>
                e.assetId == current.id &&
                e.kind != EventKind.reversal &&
                !eventIsReversed(e, store.state.events))
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

        String fmt(double? v) =>
            v == null ? 'Not available yet' : '${(v * 100).toStringAsFixed(1)}%';

        return WealthPage(
            title: 'Performance',
            subtitle: current.name,
            showSubtitleInline: true,
            children: [
              SoftCard(
                  color: LG.navy,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    const Text('CURRENT ATTRIBUTABLE VALUE',
                        style: TextStyle(
                            color: LG.onDarkMuted,
                            fontSize: 11,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(LG.moneyIn(current.attributableUgx, current.currency),
                        style: const TextStyle(
                            color: LG.onDark,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            fontFeatures: LG.tabular)),
                    const SizedBox(height: 8),
                    Text(
                        'Valued ${LG.date(current.valuedAt)} · ${switch (current.status) {
                          RecordStatus.estimated => 'Estimated',
                          RecordStatus.userEntered => 'User-entered',
                          RecordStatus.verified => 'Verified',
                          RecordStatus.stale => 'Stale',
                        }}',
                        style: const TextStyle(
                            color: LG.onDarkMuted, fontSize: 12)),
                  ])),
              const SizedBox(height: 18),
              const SectionTitle('Return measures'),
              SoftCard(
                  child: Column(children: [
                InfoLabel(
                    label: 'Time-weighted return (annualized)',
                    value: fmt(metrics.twr)),
                InfoLabel(
                    label: 'Internal rate of return (XIRR)',
                    value: fmt(metrics.xirr)),
                InfoLabel(
                    label: 'Valuation samples',
                    value: metrics.sampleCount.toString()),
                const SizedBox(height: 6),
                const Text(
                    'TWR uses dated valuations and excludes the impact of contributions / withdrawals. XIRR folds contributions, distributions and the current value together. Both are pure-Dart derivations with no external benchmark.',
                    style: TextStyle(
                        color: LG.muted, fontSize: 11, height: 1.5)),
              ])),
              if (history.length >= 2) ...[
                const SizedBox(height: 18),
                const SectionTitle('Valuation curve'),
                SoftCard(
                    child: SizedBox(
                        height: 120,
                        child: Sparkline(
                            values: [
                              for (final v in history)
                                v.fullValueUgx.toDouble()
                            ],
                            lineColor: LG.sage,
                            fillColor: LG.sageSoft))),
              ],
              const SizedBox(height: 18),
              const SectionTitle('Cashflows feeding XIRR'),
              if (related.isEmpty)
                const AppEmptyState(
                    title: 'No linked cashflows',
                    detail:
                        'Record contributions, distributions or costs and link them to this asset to feed the XIRR computation.',
                    icon: Icons.account_balance_wallet_outlined)
              else
                SoftCard(
                    child: Column(children: [
                  for (var i = 0; i < related.length; i++) ...[
                    Row(children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                            color: LG.sageSoft,
                            borderRadius: BorderRadius.circular(10)),
                        child: Icon(_eventIcon(related[i].kind),
                            color: LG.sage, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(related[i].description,
                                style:
                                    const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                                '${related[i].kind.name} · ${LG.date(related[i].occurredAt)}',
                                style: const TextStyle(
                                    color: LG.muted, fontSize: 11)),
                          ])),
                      Text(LG.money(related[i].amountUgx, compact: true),
                          style:
                              const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                    if (i < related.length - 1) const Divider(),
                  ]
                ])),
            ]);
      });
}

IconData _eventIcon(EventKind kind) => switch (kind) {
      EventKind.contribution => Icons.input,
      EventKind.withdrawal => Icons.output,
      EventKind.dividend => Icons.payments_outlined,
      EventKind.interest => Icons.percent_rounded,
      EventKind.rent => Icons.home_work_outlined,
      EventKind.fee => Icons.monetization_on_outlined,
      EventKind.tax => Icons.receipt_long_outlined,
      EventKind.expense => Icons.shopping_cart_outlined,
      EventKind.transfer => Icons.swap_horiz,
      EventKind.adjustment => Icons.tune,
      EventKind.reversal => Icons.undo,
    };

/// Minimal sparkline painter. Avoids pulling in a charting library for a
/// single-line visualization. No axes, no ticks — the numeric context lives
/// in surrounding Text widgets so the chart remains honest about what it
/// shows (relative shape only).
class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color lineColor;
  final Color fillColor;
  final String? semanticsLabel;
  const Sparkline(
      {super.key,
      required this.values,
      this.lineColor = LG.sage,
      this.fillColor = LG.sageSoft,
      this.semanticsLabel});
  @override
  Widget build(BuildContext context) {
    final label = semanticsLabel ??
        (values.length < 2
            ? 'Trend sparkline with insufficient data'
            : 'Trend sparkline over ${values.length} points, from ${values.first.toStringAsFixed(0)} to ${values.last.toStringAsFixed(0)}');
    return Semantics(
      label: label,
      image: true,
      child: CustomPaint(
          painter: _SparklinePainter(values, lineColor, fillColor),
          size: Size.infinite),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  final Color fillColor;
  const _SparklinePainter(this.values, this.lineColor, this.fillColor);
  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var minV = values.first, maxV = values.first;
    for (final v in values) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    if (maxV - minV == 0) {
      maxV = minV + 1;
    }
    final dx = size.width / (values.length - 1);
    double y(double v) =>
        size.height - ((v - minV) / (maxV - minV)) * size.height;
    final line = Path()..moveTo(0, y(values.first));
    final fill = Path()..moveTo(0, size.height)..lineTo(0, y(values.first));
    for (var i = 1; i < values.length; i++) {
      line.lineTo(i * dx, y(values[i]));
      fill.lineTo(i * dx, y(values[i]));
    }
    fill
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
        fill, Paint()..color = fillColor..style = PaintingStyle.fill);
    canvas.drawPath(
        line,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.values != values || old.lineColor != lineColor;
}
