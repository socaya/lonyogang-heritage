import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/design.dart';
import '../data/ocr_service.dart';
import '../data/portfolio_store.dart';
import '../domain/models.dart';
import 'account_screens.dart';
import 'attachments_block.dart';
import 'bank_providers_screen.dart';
import 'components.dart';
import 'onboarding_screens.dart';
import 'online_scope.dart';
import 'wealth_screens.dart';
import 'widgets.dart';
import 'screens.dart';

const List<String> _kSupportedCurrencies = [
  'UGX',
  'USD',
  'EUR',
  'GBP',
  'KES',
  'TZS',
  'RWF',
];

int? parseAmount(String s)=>int.tryParse(s.replaceAll(RegExp(r'[ ,]'),''));
String? requireAmount(String? v){final n=parseAmount(v??'');return n==null||n<0?'Enter a valid non-negative UGX amount':null;}

/// Parses "1,500.5" / "1500" / "1500.00" into a whole-UGX int. Accepts
/// commas as thousand separators. Returns null on blank + raises on
/// malformed so the caller can decide.
int? parseDecimalAmount(String s) {
  final trimmed = s.trim().replaceAll(',', '');
  if (trimmed.isEmpty) return null;
  final parsed = double.tryParse(trimmed);
  if (parsed == null) return null;
  return parsed.round();
}

String? requireDecimalAmount(String? v) {
  if (v == null || v.trim().isEmpty) return 'Enter a value';
  final parsed = double.tryParse(v.replaceAll(',', ''));
  if (parsed == null || parsed < 0) return 'Enter a valid UGX amount';
  return null;
}

/// Liability types — presented as a dropdown on the LiabilityForm so
/// users pick a category instead of free-typing.
const List<String> kLiabilityTypes = [
  'Mortgage',
  'SACCO loan',
  'Bank loan',
  'Personal loan',
  'Credit card',
  'Overdraft',
  'Student loan',
  'Mobile money loan',
  'Family loan',
];

/// Sentinel reused across forms to mean "Other…, I'll type a name".
const String kOtherSentinel = '__other__';

class AssetForm extends StatefulWidget {
  final PortfolioStore store;final AssetKind kind;final WealthAsset? existing;
  const AssetForm({super.key,required this.store,required this.kind,this.existing});
  @override State<AssetForm> createState()=>_AssetFormState();
}
/// Category options per asset kind. "Other…" at the tail opens a free
/// text entry so the dropdown doesn't block an entry we didn't list.
const Map<AssetKind, List<String>> _kCategoryOptions = {
  AssetKind.investment: [
    'Equities / shares',
    'Mutual fund',
    'Unit trust',
    'Treasury bills',
    'Treasury bonds',
    'Corporate bonds',
    'SACCO shares',
    'Private equity',
    'Crypto',
  ],
  AssetKind.savings: [
    'Current account',
    'Savings account',
    'Fixed deposit',
    'SACCO savings',
    'Mobile money',
  ],
  AssetKind.property: [
    'Residential',
    'Commercial',
    'Land',
    'Agricultural',
    'Mixed-use',
  ],
  AssetKind.other: [
    'Vehicle',
    'Equipment',
    'Business equity',
    'Livestock / agricultural',
    'Precious metals / jewellery',
    'Collectible',
    'Intellectual property',
  ],
};

const List<String> _kTenureTypes = [
  'Freehold',
  'Mailo',
  'Leasehold',
  'Customary',
  'Condominium / Strata',
];

const List<String> _kOccupancyStatuses = [
  'Owner-occupied',
  'Rented / tenanted',
  'Vacant',
  'Under development',
  'Family residence',
];

const List<String> _kLiquidityOptions = [
  'Liquid',
  'Semi-liquid',
  'Illiquid',
  'Locked-in',
];

const List<String> _kRiskProfiles = [
  'Low',
  'Moderate',
  'Growth',
  'High',
];

const List<String> _kAssetConditions = [
  'New',
  'Excellent',
  'Good',
  'Fair',
  'Needs repair',
];

String _recordStatusLabel(RecordStatus s) => switch (s) {
      RecordStatus.estimated => 'Estimated',
      RecordStatus.userEntered => 'User-entered',
      RecordStatus.verified => 'Verified',
      RecordStatus.stale => 'Stale',
    };

/// Common Ugandan institutions pre-populated on the dropdown. Users can
/// still enter a name not in the list via the "Other…" option and that
/// value is remembered via PortfolioState.knownInstitutions.
const List<String> _kDefaultInstitutions = [
  'Stanbic Bank Uganda',
  'Centenary Bank',
  'DFCU Bank',
  'Standard Chartered Uganda',
  'Absa Bank Uganda',
  'Equity Bank Uganda',
  'KCB Bank Uganda',
  'Bank of Africa Uganda',
  'Housing Finance Bank',
  'Post Bank Uganda',
  'MTN MoMo',
  'Airtel Money',
  'Bank of Uganda (Treasuries)',
  'Uganda Securities Exchange',
  'Britam Asset Managers',
  'ICEA Lion Asset Management',
  'Sanlam Investments',
  'Old Mutual Investment Group',
  'Mazima Retirement Plan',
];

class _AssetFormState extends State<AssetForm> {
  final key = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final customCategory = TextEditingController(
      text: _isCustomCategory(widget.existing?.category)
          ? widget.existing!.category
          : '');
  late final amount = TextEditingController(
      text: widget.existing == null
          ? ''
          : widget.existing!.valueUgx.toString());
  late final owned = TextEditingController(
      text: ((widget.existing?.ownershipBps ?? 10000) / 100)
          .toStringAsFixed(0));
  late final cost = TextEditingController(
      text: widget.existing == null ? '' : widget.existing!.costUgx.toString());
  late final customInstitution = TextEditingController(
      text: _isCustomInstitution(widget.existing?.institution)
          ? widget.existing!.institution
          : '');
  late final accountNumber = TextEditingController(
      text: widget.existing?.accountNumber ?? '');
  late final location =
      TextEditingController(text: widget.existing?.location ?? '');
  late final notes =
      TextEditingController(text: widget.existing?.notes ?? '');
  late String category = _initialCategoryChoice();
  late String institution = _initialInstitutionChoice();
  late DateTime date = widget.existing?.valuedAt ?? DateTime.now();
  late RecordStatus status =
      widget.existing?.status ?? RecordStatus.userEntered;
  late InterestFrequency interestFrequency =
      widget.existing?.interestFrequency ?? InterestFrequency.none;
  late final interestRate = TextEditingController(
      text: widget.existing == null || widget.existing!.interestRateBps == 0
          ? ''
          : (widget.existing!.interestRateBps / 100).toStringAsFixed(2));
  late String currency = widget.existing?.currency ?? 'UGX';

  // Common institutional / heritage controllers
  late DateTime? acquiredAt = widget.existing?.acquiredAt;
  late final coOwners =
      TextEditingController(text: widget.existing?.coOwners ?? '');
  late String liquidity = _kLiquidityOptions.contains(widget.existing?.liquidity)
      ? widget.existing!.liquidity
      : '';
  late final custodianContact =
      TextEditingController(text: widget.existing?.custodianContact ?? '');
  late final insuredValue = TextEditingController(
      text: (widget.existing?.insuredValueUgx ?? 0) > 0
          ? widget.existing!.insuredValueUgx.toString()
          : '');
  late final insurancePolicyRef =
      TextEditingController(text: widget.existing?.insurancePolicyRef ?? '');

  // Investment controllers
  late final ticker =
      TextEditingController(text: widget.existing?.ticker ?? '');
  late final unitsCtrl = TextEditingController(
      text: widget.existing?.units == null
          ? ''
          : ExpenseRecord.formatQty(widget.existing!.units!));
  late final unitPriceCtrl = TextEditingController(
      text: widget.existing?.unitPriceUgx == null
          ? ''
          : widget.existing!.unitPriceUgx.toString());
  late DateTime? maturityDate = widget.existing?.maturityDate;
  late final dividendYieldCtrl = TextEditingController(
      text: (widget.existing?.dividendYieldBps ?? 0) > 0
          ? (widget.existing!.dividendYieldBps / 100).toStringAsFixed(2)
          : '');
  late String riskProfile =
      _kRiskProfiles.contains(widget.existing?.riskProfile)
          ? widget.existing!.riskProfile
          : '';

  // Property controllers
  late String tenureType = _kTenureTypes.contains(widget.existing?.tenureType)
      ? widget.existing!.tenureType
      : '';
  late final titleNumber =
      TextEditingController(text: widget.existing?.titleNumber ?? '');
  late final landSize =
      TextEditingController(text: widget.existing?.landSize ?? '');
  late String occupancyStatus =
      _kOccupancyStatuses.contains(widget.existing?.occupancyStatus)
          ? widget.existing!.occupancyStatus
          : '';
  late final monthlyRentCtrl = TextEditingController(
      text: (widget.existing?.monthlyRentUgx ?? 0) > 0
          ? widget.existing!.monthlyRentUgx.toString()
          : '');
  late final tenantName =
      TextEditingController(text: widget.existing?.tenantName ?? '');
  late DateTime? leaseExpiryDate = widget.existing?.leaseExpiryDate;
  late final annualPropertyTaxCtrl = TextEditingController(
      text: (widget.existing?.annualPropertyTaxUgx ?? 0) > 0
          ? widget.existing!.annualPropertyTaxUgx.toString()
          : '');

  // Savings controllers
  late final branchOrChannel =
      TextEditingController(text: widget.existing?.branchOrChannel ?? '');
  late final minimumBalanceCtrl = TextEditingController(
      text: (widget.existing?.minimumBalanceUgx ?? 0) > 0
          ? widget.existing!.minimumBalanceUgx.toString()
          : '');
  late bool isEmergencyFund = widget.existing?.isEmergencyFund ?? false;

  // Other-asset controllers
  late final serialOrRegNumber =
      TextEditingController(text: widget.existing?.serialOrRegNumber ?? '');
  late final makeModelYear =
      TextEditingController(text: widget.existing?.makeModelYear ?? '');
  late String condition =
      _kAssetConditions.contains(widget.existing?.condition)
          ? widget.existing!.condition
          : '';
  late final depreciationRateCtrl = TextEditingController(
      text: (widget.existing?.depreciationRateBps ?? 0) > 0
          ? (widget.existing!.depreciationRateBps / 100).toStringAsFixed(2)
          : '');

  bool saving = false;

  void _syncValueFromUnits() {
    final u = double.tryParse(unitsCtrl.text.replaceAll(',', '').trim());
    final p = parseDecimalAmount(unitPriceCtrl.text);
    if (u != null && u > 0 && p != null && p > 0) {
      amount.text = (u * p).round().toString();
    }
  }

  bool _isCustomCategory(String? value) {
    if (value == null || value.isEmpty) return false;
    final options = _kCategoryOptions[widget.kind] ?? const [];
    return !options.contains(value);
  }

  bool _isCustomInstitution(String? value) {
    if (value == null || value.isEmpty) return false;
    final known = {
      ..._kDefaultInstitutions,
      ...widget.store.state.knownInstitutions,
    };
    return !known.contains(value);
  }

  String _initialCategoryChoice() {
    final existing = widget.existing?.category ?? '';
    final options = _kCategoryOptions[widget.kind] ?? const [];
    if (options.contains(existing)) return existing;
    if (existing.isNotEmpty) return kOtherSentinel;
    return '';
  }

  String _initialInstitutionChoice() {
    final existing = widget.existing?.institution ?? '';
    if (existing.isEmpty) return '';
    final known = {
      ..._kDefaultInstitutions,
      ...widget.store.state.knownInstitutions,
    };
    if (known.contains(existing)) return existing;
    return kOtherSentinel;
  }

  @override
  void dispose() {
    for (final c in [
      name,
      customCategory,
      amount,
      owned,
      cost,
      customInstitution,
      accountNumber,
      location,
      notes,
      interestRate,
      coOwners,
      custodianContact,
      insuredValue,
      insurancePolicyRef,
      ticker,
      unitsCtrl,
      unitPriceCtrl,
      dividendYieldCtrl,
      titleNumber,
      landSize,
      monthlyRentCtrl,
      tenantName,
      annualPropertyTaxCtrl,
      branchOrChannel,
      minimumBalanceCtrl,
      serialOrRegNumber,
      makeModelYear,
      depreciationRateCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categoryOptions = _kCategoryOptions[widget.kind] ?? const [];
    final institutions = <String>{
      ..._kDefaultInstitutions,
      ...widget.store.state.knownInstitutions,
    }.toList()
      ..sort();
    final showInstitution = widget.kind != AssetKind.property;
    final showAccountNumber = widget.kind == AssetKind.investment ||
        widget.kind == AssetKind.savings;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null
              ? 'Add ${assetTitle(widget.kind).toLowerCase()}'
              : 'Edit asset')),
      body: SafeArea(
        child: Form(
          key: key,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            children: [
              PageHeading(
                  widget.existing == null
                      ? 'New ${assetTitle(widget.kind).toLowerCase()}'
                      : 'Update ${widget.existing!.name}',
                  subtitle:
                      'Capture value, ownership and the date of the source.'),
              FormFieldBlock(
                title: 'Asset name',
                required: true,
                child: TextFormField(
                  controller: name,
                  decoration: const InputDecoration(
                      hintText: 'e.g. Unit trust / Rental house'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Required'
                      : null,
                ),
              ),
              FormFieldBlock(
                title: 'Type or category',
                required: true,
                child: DropdownButtonFormField<String>(
                  initialValue: category.isEmpty ? null : category,
                  isExpanded: true,
                  items: [
                    ...categoryOptions.map((o) =>
                        DropdownMenuItem(value: o, child: Text(o))),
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
                    decoration:
                        const InputDecoration(hintText: 'Describe the category'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Describe the category'
                        : null,
                  ),
                ),
              FormFieldBlock(
                title: 'Currency',
                child: DropdownButtonFormField<String>(
                  initialValue: _kSupportedCurrencies.contains(currency)
                      ? currency
                      : 'UGX',
                  isExpanded: true,
                  items: _kSupportedCurrencies
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setState(() => currency = v ?? 'UGX'),
                ),
              ),
              FormFieldBlock(
                title: 'Current value ($currency)',
                required: true,
                help:
                    'Full market or account value before your ownership share. Decimals are rounded to the nearest unit.',
                child: TextFormField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  ],
                  decoration: const InputDecoration(hintText: '0'),
                  validator: _validateDecimalAmount,
                ),
              ),
              FormFieldBlock(
                title: 'Ownership share (%)',
                child: TextFormField(
                  controller: owned,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  decoration: const InputDecoration(hintText: '100'),
                  validator: (s) {
                    final d = double.tryParse(s ?? '');
                    return d == null || d < 0 || d > 100
                        ? 'Enter 0–100%'
                        : null;
                  },
                ),
              ),
              FormFieldBlock(
                title: 'Acquisition / original cost ($currency)',
                child: TextFormField(
                  controller: cost,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  ],
                  decoration: const InputDecoration(
                      hintText: 'Optional; enter 0 if unknown'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? null : _validateDecimalAmount(v),
                ),
              ),
              if (widget.kind == AssetKind.investment) ...[
                const SectionTitle('Investment details',
                    hint:
                        'Optional security code, share count, unit price, yield, risk profile, and bond/T-bill maturity.'),
                FormFieldBlock(
                  title: 'Ticker / ISIN / security code',
                  child: TextFormField(
                    controller: ticker,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        hintText: 'e.g. MTNUG, SBU, UG0000001533, VOO'),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Units / shares',
                        child: TextFormField(
                          controller: unitsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration: const InputDecoration(hintText: 'e.g. 500'),
                          onChanged: (_) => setState(_syncValueFromUnits),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Unit price ($currency)',
                        child: TextFormField(
                          controller: unitPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration: const InputDecoration(hintText: '0'),
                          onChanged: (_) => setState(_syncValueFromUnits),
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Dividend / yield (% p.a.)',
                        child: TextFormField(
                          controller: dividendYieldCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration: const InputDecoration(hintText: 'e.g. 8.5'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Risk profile',
                        child: DropdownButtonFormField<String>(
                          initialValue: riskProfile,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Unspecified')),
                            ..._kRiskProfiles.map((r) =>
                                DropdownMenuItem(value: r, child: Text(r))),
                          ],
                          onChanged: (v) =>
                              setState(() => riskProfile = v ?? ''),
                        ),
                      ),
                    ),
                  ],
                ),
                _optionalDatePickerBlock(
                  title: 'Maturity date (bonds / T-bills, optional)',
                  value: maturityDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  onChanged: (d) => setState(() => maturityDate = d),
                ),
              ],
              if (widget.kind == AssetKind.property) ...[
                const SectionTitle('Property & title details',
                    hint:
                        'Capture land tenure, title/block & plot reference, size, occupancy, and expected rental income.'),
                FormFieldBlock(
                  title: 'Property location',
                  child: TextFormField(
                    controller: location,
                    decoration: const InputDecoration(
                        hintText: 'District / suburb / plot address'),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Land tenure',
                        child: DropdownButtonFormField<String>(
                          initialValue: tenureType,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Unspecified')),
                            ..._kTenureTypes.map((t) =>
                                DropdownMenuItem(value: t, child: Text(t))),
                          ],
                          onChanged: (v) =>
                              setState(() => tenureType = v ?? ''),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Land / floor area',
                        child: TextFormField(
                          controller: landSize,
                          decoration: const InputDecoration(
                              hintText: 'e.g. 25 decimals, 240 sqm'),
                        ),
                      ),
                    ),
                  ],
                ),
                FormFieldBlock(
                  title: 'Title / Block & Plot number',
                  child: TextFormField(
                    controller: titleNumber,
                    decoration: const InputDecoration(
                        hintText: 'e.g. Kyadondo Block 244 Plot 1812 / LRV'),
                  ),
                ),
                FormFieldBlock(
                  title: 'Occupancy status',
                  child: DropdownButtonFormField<String>(
                    initialValue: occupancyStatus,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem(
                          value: '', child: Text('Unspecified')),
                      ..._kOccupancyStatuses.map(
                          (o) => DropdownMenuItem(value: o, child: Text(o))),
                    ],
                    onChanged: (v) =>
                        setState(() => occupancyStatus = v ?? ''),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Monthly rent ($currency)',
                        child: TextFormField(
                          controller: monthlyRentCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration: const InputDecoration(hintText: '0'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Annual rates ($currency)',
                        child: TextFormField(
                          controller: annualPropertyTaxCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration: const InputDecoration(hintText: '0'),
                        ),
                      ),
                    ),
                  ],
                ),
                FormFieldBlock(
                  title: 'Tenant / property manager',
                  child: TextFormField(
                    controller: tenantName,
                    decoration: const InputDecoration(
                        hintText: 'Current tenant or managing agent'),
                  ),
                ),
                _optionalDatePickerBlock(
                  title: 'Lease / tenancy expiry (optional)',
                  value: leaseExpiryDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2150),
                  onChanged: (d) => setState(() => leaseExpiryDate = d),
                ),
              ],
              if (widget.kind == AssetKind.savings) ...[
                const SectionTitle('Savings & deposit terms'),
                FormFieldBlock(
                  title: 'Branch / wallet channel',
                  child: TextFormField(
                    controller: branchOrChannel,
                    decoration: const InputDecoration(
                        hintText: 'e.g. Acacia Branch, MTN MoMo Wallet'),
                  ),
                ),
                FormFieldBlock(
                  title: 'Minimum / locked balance ($currency)',
                  child: TextFormField(
                    controller: minimumBalanceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                    ],
                    decoration: const InputDecoration(hintText: '0'),
                  ),
                ),
                _optionalDatePickerBlock(
                  title: 'Maturity date (fixed deposits, optional)',
                  value: maturityDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  onChanged: (d) => setState(() => maturityDate = d),
                ),
                SoftCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Emergency reserve fund',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: LG.navy),
                    ),
                    subtitle: const Text(
                      'Mark as part of household emergency savings',
                      style: TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    value: isEmergencyFund,
                    onChanged: (v) => setState(() => isEmergencyFund = v),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (widget.kind == AssetKind.other) ...[
                const SectionTitle('Asset specifications',
                    hint:
                        'Registration plate, serial/VIN number, make & model, physical condition, and storage location.'),
                FormFieldBlock(
                  title: 'Make, model & year',
                  child: TextFormField(
                    controller: makeModelYear,
                    decoration: const InputDecoration(
                        hintText: 'e.g. Toyota Land Cruiser Prado 2019'),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Reg / serial / VIN no.',
                        child: TextFormField(
                          controller: serialOrRegNumber,
                          textCapitalization: TextCapitalization.characters,
                          decoration:
                              const InputDecoration(hintText: 'e.g. UBK 412C'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Condition',
                        child: DropdownButtonFormField<String>(
                          initialValue: condition,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Unspecified')),
                            ..._kAssetConditions.map((c) =>
                                DropdownMenuItem(value: c, child: Text(c))),
                          ],
                          onChanged: (v) =>
                              setState(() => condition = v ?? ''),
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Annual depreciation (%)',
                        child: TextFormField(
                          controller: depreciationRateCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.,]')),
                          ],
                          decoration:
                              const InputDecoration(hintText: 'e.g. 10'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldBlock(
                        title: 'Location / custody',
                        child: TextFormField(
                          controller: location,
                          decoration: const InputDecoration(
                              hintText: 'Where it is kept'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (showInstitution) ...[
                FormFieldBlock(
                  title: 'Institution or provider',
                  help:
                      'Pick from your previous choices or add a new one via "Other…".',
                  child: DropdownButtonFormField<String>(
                    initialValue: institution.isEmpty ? null : institution,
                    isExpanded: true,
                    items: [
                      ...institutions.map((o) =>
                          DropdownMenuItem(value: o, child: Text(o))),
                      const DropdownMenuItem(
                          value: kOtherSentinel, child: Text('Other…')),
                    ],
                    onChanged: (v) => setState(() => institution = v ?? ''),
                    validator: (v) => v == null || v.isEmpty
                        ? 'Pick an institution'
                        : null,
                  ),
                ),
                if (institution == kOtherSentinel)
                  FormFieldBlock(
                    title: 'New institution name',
                    child: TextFormField(
                      controller: customInstitution,
                      decoration: const InputDecoration(
                          hintText: 'Bank, SACCO, fund or other provider'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Enter the institution name'
                          : null,
                    ),
                  ),
              ],
              if (showAccountNumber)
                FormFieldBlock(
                  title: 'Portfolio / account number',
                  help:
                      'Reference held by the institution. Stored encrypted on this device.',
                  child: TextFormField(
                    controller: accountNumber,
                    decoration: const InputDecoration(
                        hintText: 'e.g. CSD-12345 or your account number'),
                  ),
                ),
              if (widget.kind == AssetKind.investment ||
                  widget.kind == AssetKind.savings) ...[
                FormFieldBlock(
                  title: 'Interest frequency',
                  help:
                      'How often the institution credits interest or coupons. Pick "Not interest-bearing" to hide interest actions.',
                  child: DropdownButtonFormField<InterestFrequency>(
                    initialValue: interestFrequency,
                    isExpanded: true,
                    items: InterestFrequency.values
                        .map((f) => DropdownMenuItem(
                            value: f,
                            child: Text(interestFrequencyLabel(f))))
                        .toList(),
                    onChanged: (v) => setState(
                        () => interestFrequency = v ?? interestFrequency),
                  ),
                ),
                if (interestFrequency != InterestFrequency.none)
                  FormFieldBlock(
                    title:
                        'Current average rate per period (%)',
                    help:
                        'Rate at the frequency you selected. 0.9 for 0.9% monthly, 12.5 for 12.5% annual. Used to pre-fill the next interest posting.',
                    child: TextFormField(
                      controller: interestRate,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                      ],
                      decoration:
                          const InputDecoration(hintText: 'e.g. 0.9'),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final d =
                            double.tryParse(v.replaceAll(',', ''));
                        if (d == null || d < 0 || d > 100) {
                          return 'Enter 0–100%';
                        }
                        return null;
                      },
                    ),
                  ),
              ],
              FormFieldBlock(
                title: 'Valuation date',
                child: SoftCard(
                  onTap: () async {
                    final d = await showDatePicker(
                        context: context,
                        firstDate: DateTime(1990),
                        lastDate: DateTime.now()
                            .add(const Duration(days: 365)),
                        initialDate: date);
                    if (d != null) setState(() => date = d);
                  },
                  child: Row(children: [
                    const Icon(Icons.calendar_today_outlined,
                        color: LG.sage, size: 18),
                    const SizedBox(width: 12),
                    Text(LG.date(date)),
                    const Spacer(),
                    const Icon(Icons.chevron_right, color: LG.muted),
                  ]),
                ),
              ),
              FormFieldBlock(
                title: 'Valuation status',
                child: DropdownButtonFormField<RecordStatus>(
                  initialValue: status,
                  items: RecordStatus.values
                      .map((x) => DropdownMenuItem(
                          value: x, child: Text(_recordStatusLabel(x))))
                      .toList(),
                  onChanged: (v) => setState(() => status = v ?? status),
                ),
              ),
              const SectionTitle('Ownership, custody & insurance (optional)',
                  hint:
                      'Useful for joint ownership, liquidity planning, insurance tracking, and family continuity.'),
              _optionalDatePickerBlock(
                title: 'Acquisition / purchase date',
                value: acquiredAt,
                firstDate: DateTime(1950),
                lastDate: DateTime.now(),
                onChanged: (d) => setState(() => acquiredAt = d),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Liquidity',
                      child: DropdownButtonFormField<String>(
                        initialValue: liquidity,
                        isExpanded: true,
                        items: [
                          const DropdownMenuItem(
                              value: '', child: Text('Unspecified')),
                          ..._kLiquidityOptions.map((l) =>
                              DropdownMenuItem(value: l, child: Text(l))),
                        ],
                        onChanged: (v) => setState(() => liquidity = v ?? ''),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Insured value ($currency)',
                      child: TextFormField(
                        controller: insuredValue,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                  ),
                ],
              ),
              FormFieldBlock(
                title: 'Insurance policy ref',
                child: TextFormField(
                  controller: insurancePolicyRef,
                  decoration: const InputDecoration(
                      hintText: 'e.g. JUB-2027-88412'),
                ),
              ),
              FormFieldBlock(
                title: 'Co-owners / joint holders',
                child: TextFormField(
                  controller: coOwners,
                  decoration: const InputDecoration(
                      hintText: 'Names & shares if jointly held'),
                ),
              ),
              FormFieldBlock(
                title: 'Custodian / advisor contact',
                child: TextFormField(
                  controller: custodianContact,
                  decoration: const InputDecoration(
                      hintText: 'Relationship manager, broker, or advocate'),
                ),
              ),
              FormFieldBlock(
                title: 'Notes (optional)',
                child: TextFormField(
                  controller: notes,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      hintText: 'Valuation source, relevant context...'),
                ),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: saving ? null : save,
                child: Text(saving ? 'Saving...' : 'Save asset'),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _optionalDatePickerBlock({
    required String title,
    required DateTime? value,
    required DateTime firstDate,
    required DateTime lastDate,
    required ValueChanged<DateTime?> onChanged,
  }) =>
      FormFieldBlock(
        title: title,
        child: SoftCard(
          onTap: () async {
            final now = DateTime.now();
            final initial = value ??
                (now.isAfter(lastDate)
                    ? lastDate
                    : (now.isBefore(firstDate) ? firstDate : now));
            final picked = await showDatePicker(
              context: context,
              firstDate: firstDate,
              lastDate: lastDate,
              initialDate: initial,
            );
            if (picked != null && mounted) onChanged(picked);
          },
          child: Row(children: [
            const Icon(Icons.calendar_today_outlined,
                color: LG.sage, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value == null ? 'Not set' : LG.date(value)),
            ),
            if (value != null)
              IconButton(
                tooltip: 'Clear date',
                onPressed: () => onChanged(null),
                icon: const Icon(Icons.close, size: 18, color: LG.muted),
              )
            else
              const Icon(Icons.chevron_right, color: LG.muted),
          ]),
        ),
      );

  /// Accepts "1,500.50" / "1500.5" / "1500" etc. Rounds to the nearest
  /// whole UGX shilling because the backend model stores integers.
  static String? _validateDecimalAmount(String? v) {
    if (v == null || v.trim().isEmpty) return 'Enter a value';
    final parsed = double.tryParse(v.replaceAll(',', ''));
    if (parsed == null || parsed < 0) return 'Enter a valid UGX amount';
    return null;
  }

  static int _parseDecimalToInt(String v) =>
      double.parse(v.replaceAll(',', '')).round();

  Future<void> save() async {
    if (!key.currentState!.validate()) return;
    HapticFeedback.mediumImpact();
    setState(() => saving = true);
    try {
      final resolvedCategory = category == kOtherSentinel
          ? customCategory.text.trim()
          : category;
      final resolvedInstitution = institution == kOtherSentinel
          ? customInstitution.text.trim()
          : institution;
      final rawRate = interestRate.text.trim();
      final rateBps = rawRate.isEmpty ||
              interestFrequency == InterestFrequency.none
          ? 0
          : ((double.tryParse(rawRate.replaceAll(',', '')) ?? 0) * 100)
              .round();
      final parsedUnits =
          double.tryParse(unitsCtrl.text.replaceAll(',', '').trim());
      final parsedDivYieldBps = dividendYieldCtrl.text.trim().isEmpty
          ? 0
          : ((double.tryParse(dividendYieldCtrl.text.replaceAll(',', '')) ??
                      0) *
                  100)
              .round()
              .clamp(0, 100000);
      final parsedDepBps = depreciationRateCtrl.text.trim().isEmpty
          ? 0
          : ((double.tryParse(depreciationRateCtrl.text.replaceAll(',', '')) ??
                      0) *
                  100)
              .round()
              .clamp(0, 10000);
      final a = WealthAsset(
          id: widget.existing?.id ?? makeId(),
          name: name.text.trim(),
          kind: widget.kind,
          category: resolvedCategory,
          valueUgx: _parseDecimalToInt(amount.text),
          currency: currency,
          ownershipBps: (double.parse(owned.text) * 100).round(),
          costUgx: cost.text.trim().isEmpty
              ? 0
              : _parseDecimalToInt(cost.text),
          institution: resolvedInstitution,
          accountNumber: accountNumber.text.trim(),
          location: location.text.trim(),
          status: status,
          valuedAt: date,
          notes: notes.text.trim(),
          archived: widget.existing?.archived ?? false,
          interestFrequency: interestFrequency,
          interestRateBps: rateBps,
          attachments: widget.existing?.attachments ?? const [],
          acquiredAt: acquiredAt,
          coOwners: coOwners.text.trim(),
          liquidity: liquidity,
          custodianContact: custodianContact.text.trim(),
          insuredValueUgx: parseDecimalAmount(insuredValue.text),
          insurancePolicyRef: insurancePolicyRef.text.trim(),
          ticker: ticker.text.trim().toUpperCase(),
          units: parsedUnits != null && parsedUnits > 0 ? parsedUnits : null,
          unitPriceUgx: parseDecimalAmount(unitPriceCtrl.text),
          maturityDate: maturityDate,
          dividendYieldBps: parsedDivYieldBps,
          riskProfile: riskProfile,
          tenureType: tenureType,
          titleNumber: titleNumber.text.trim(),
          landSize: landSize.text.trim(),
          occupancyStatus: occupancyStatus,
          monthlyRentUgx: parseDecimalAmount(monthlyRentCtrl.text),
          tenantName: tenantName.text.trim(),
          leaseExpiryDate: leaseExpiryDate,
          annualPropertyTaxUgx: parseDecimalAmount(annualPropertyTaxCtrl.text),
          branchOrChannel: branchOrChannel.text.trim(),
          minimumBalanceUgx: parseDecimalAmount(minimumBalanceCtrl.text),
          isEmergencyFund: isEmergencyFund,
          serialOrRegNumber: serialOrRegNumber.text.trim().toUpperCase(),
          makeModelYear: makeModelYear.text.trim(),
          condition: condition,
          depreciationRateBps: parsedDepBps);
      await widget.store.upsertAsset(a);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) snack(context, 'Could not save asset: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

class LiabilityForm extends StatefulWidget {
  final PortfolioStore store;final Liability? existing;
  const LiabilityForm({super.key,required this.store,this.existing});
  @override State<LiabilityForm> createState()=>_LiabilityFormState();
}
class _LiabilityFormState extends State<LiabilityForm> {
  final key = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final customCategory = TextEditingController(
      text: widget.existing != null &&
              widget.existing!.category.isNotEmpty &&
              !kLiabilityTypes.contains(widget.existing!.category)
          ? widget.existing!.category
          : '');
  late final customLender = TextEditingController(
      text: _isCustomLender(widget.existing?.lender)
          ? widget.existing!.lender
          : '');
  late final amount = TextEditingController(
      text: widget.existing == null
          ? ''
          : widget.existing!.outstandingUgx.toString());
  late final principal = TextEditingController(
      text: widget.existing == null || widget.existing!.principalUgx == 0
          ? ''
          : widget.existing!.principalUgx.toString());
  late final owned = TextEditingController(
      text: widget.existing == null
          ? '100'
          : (widget.existing!.ownershipBps / 100).toStringAsFixed(0));
  late final accountNumber = TextEditingController(
      text: widget.existing?.accountNumber ?? '');
  late final note =
      TextEditingController(text: widget.existing?.notes ?? '');
  late final aprCtrl = TextEditingController(
      text: (widget.existing?.interestRateBps ?? 0) > 0
          ? (widget.existing!.interestRateBps / 100).toStringAsFixed(2)
          : '');
  late final monthlyPaymentCtrl = TextEditingController(
      text: (widget.existing?.monthlyPaymentUgx ?? 0) > 0
          ? widget.existing!.monthlyPaymentUgx.toString()
          : '');
  late final paymentDayCtrl = TextEditingController(
      text: widget.existing?.paymentDayOfMonth == null
          ? ''
          : widget.existing!.paymentDayOfMonth.toString());
  late final collateralCtrl =
      TextEditingController(text: widget.existing?.collateral ?? '');
  late final coBorrowersCtrl =
      TextEditingController(text: widget.existing?.coBorrowers ?? '');
  late DateTime? startDate = widget.existing?.startDate;
  late String category = _initialCategoryChoice();
  late String lender = _initialLenderChoice();
  late String _liabilityCurrency = widget.existing?.currency ?? 'UGX';
  late String? propertyId = widget.existing?.propertyId;
  late DateTime? dueAt = widget.existing?.dueAt;
  bool _savingLiability = false;

  bool _isCustomLender(String? v) {
    if (v == null || v.isEmpty) return false;
    final known = {
      ..._kDefaultInstitutions,
      ...widget.store.state.knownInstitutions,
    };
    return !known.contains(v);
  }

  String _initialCategoryChoice() {
    final v = widget.existing?.category ?? '';
    if (v.isEmpty) return '';
    return kLiabilityTypes.contains(v) ? v : kOtherSentinel;
  }

  String _initialLenderChoice() {
    final v = widget.existing?.lender ?? '';
    if (v.isEmpty) return '';
    final known = {
      ..._kDefaultInstitutions,
      ...widget.store.state.knownInstitutions,
    };
    return known.contains(v) ? v : kOtherSentinel;
  }

  @override
  void dispose() {
    name.dispose();
    customCategory.dispose();
    customLender.dispose();
    amount.dispose();
    principal.dispose();
    owned.dispose();
    accountNumber.dispose();
    note.dispose();
    aprCtrl.dispose();
    monthlyPaymentCtrl.dispose();
    paymentDayCtrl.dispose();
    collateralCtrl.dispose();
    coBorrowersCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final properties = widget.store.state.assets
        .where((x) => x.kind == AssetKind.property && !x.archived)
        .toList();
    if (propertyId != null && !properties.any((x) => x.id == propertyId)) {
      propertyId = null;
    }
    final lenders = <String>{
      ..._kDefaultInstitutions,
      ...widget.store.state.knownInstitutions,
    }.toList()
      ..sort();
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null
              ? 'Add liability'
              : 'Edit liability')),
      body: SafeArea(
        child: Form(
          key: key,
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              PageHeading(
                  widget.existing == null
                      ? 'Add liability'
                      : 'Edit liability',
                  subtitle:
                      'Record what you owe — including mortgages, SACCO loans and cards.'),
              FormFieldBlock(
                title: 'Liability name',
                required: true,
                child: TextFormField(
                  controller: name,
                  decoration: const InputDecoration(
                      hintText: 'e.g. KCB SACCO loan'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Required'
                      : null,
                ),
              ),
              FormFieldBlock(
                title: 'Liability type',
                required: true,
                child: DropdownButtonFormField<String>(
                  initialValue: category.isEmpty ? null : category,
                  isExpanded: true,
                  items: [
                    ...kLiabilityTypes.map(
                        (t) => DropdownMenuItem(value: t, child: Text(t))),
                    const DropdownMenuItem(
                        value: kOtherSentinel, child: Text('Other…')),
                  ],
                  onChanged: (v) => setState(() => category = v ?? ''),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Pick a type' : null,
                ),
              ),
              if (category == kOtherSentinel)
                FormFieldBlock(
                  title: 'Custom liability type',
                  child: TextFormField(
                    controller: customCategory,
                    decoration: const InputDecoration(
                        hintText: 'Describe the liability type'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Describe the type'
                        : null,
                  ),
                ),
              FormFieldBlock(
                title: 'Lender',
                required: true,
                help:
                    'Pick from your institutions or add a new one via "Other…".',
                child: DropdownButtonFormField<String>(
                  initialValue: lender.isEmpty ? null : lender,
                  isExpanded: true,
                  items: [
                    ...lenders.map(
                        (o) => DropdownMenuItem(value: o, child: Text(o))),
                    const DropdownMenuItem(
                        value: kOtherSentinel, child: Text('Other…')),
                  ],
                  onChanged: (v) => setState(() => lender = v ?? ''),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Pick a lender' : null,
                ),
              ),
              if (lender == kOtherSentinel)
                FormFieldBlock(
                  title: 'New lender name',
                  child: TextFormField(
                    controller: customLender,
                    decoration: const InputDecoration(
                        hintText: 'Bank, SACCO or individual'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Enter the lender name'
                        : null,
                  ),
                ),
              FormFieldBlock(
                title: 'Loan / account reference',
                help:
                    'The reference the lender holds. Stored encrypted on this device.',
                child: TextFormField(
                  controller: accountNumber,
                  decoration: const InputDecoration(
                      hintText: 'e.g. LN-7788-22 or your reference'),
                ),
              ),
              FormFieldBlock(
                title: 'Outstanding balance ($_liabilityCurrency)',
                required: true,
                help:
                    'Current amount owed. Decimals are rounded to the nearest unit.',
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
              FormFieldBlock(
                title: 'Link to property (optional)',
                help:
                    'A linked mortgage is counted only once in net worth.',
                child: DropdownButtonFormField<String?>(
                  initialValue: propertyId,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem<String?>(
                        value: null, child: Text('Not linked')),
                    ...properties.map((p) => DropdownMenuItem<String?>(
                        value: p.id, child: Text(p.name))),
                  ],
                  onChanged: (v) => setState(() => propertyId = v),
                ),
              ),
              FormFieldBlock(
                title: 'Original principal ($_liabilityCurrency, optional)',
                help: 'Initial borrowed amount, if tracked separately from current balance.',
                child: TextFormField(
                  controller: principal,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  ],
                  decoration: const InputDecoration(hintText: '0'),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    return parseDecimalAmount(v) == null
                        ? 'Enter a valid amount'
                        : null;
                  },
                ),
              ),
              const SectionTitle('Loan terms & security (optional)'),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Annual APR (%)',
                      child: TextFormField(
                        controller: aprCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration:
                            const InputDecoration(hintText: 'e.g. 18.5'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Monthly payment',
                      child: TextFormField(
                        controller: monthlyPaymentCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FormFieldBlock(
                      title: 'Due day (1–31)',
                      child: TextFormField(
                        controller: paymentDayCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(hintText: 'e.g. 25'),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          final d = int.tryParse(v.trim());
                          return (d == null || d < 1 || d > 31)
                              ? '1–31'
                              : null;
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FormFieldBlock(
                      title: 'Origination date',
                      child: SoftCard(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: startDate ?? DateTime.now(),
                            firstDate: DateTime(1980),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null && mounted) {
                            setState(() => startDate = picked);
                          }
                        },
                        child: Row(children: [
                          const Icon(Icons.calendar_today_outlined,
                              color: LG.sage, size: 17),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              startDate == null
                                  ? 'Not set'
                                  : LG.date(startDate!),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (startDate != null)
                            InkWell(
                              onTap: () => setState(() => startDate = null),
                              child: const Icon(Icons.close,
                                  size: 16, color: LG.muted),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ],
              ),
              FormFieldBlock(
                title: 'Collateral / pledged security',
                child: TextFormField(
                  controller: collateralCtrl,
                  decoration: const InputDecoration(
                      hintText: 'e.g. Land title Block 244, Logbook, Unsecured'),
                ),
              ),
              FormFieldBlock(
                title: 'Co-borrowers / guarantors',
                child: TextFormField(
                  controller: coBorrowersCtrl,
                  decoration: const InputDecoration(
                      hintText: 'Joint borrowers or guarantors'),
                ),
              ),
              FormFieldBlock(
                title: 'Your share of liability (%)',
                help: 'Use less than 100% for a jointly held mortgage or loan.',
                child: TextFormField(
                  controller: owned,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  decoration: const InputDecoration(hintText: '100'),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').trim());
                    if (n == null || n < 0 || n > 100) {
                      return 'Enter a percentage from 0 to 100';
                    }
                    return null;
                  },
                ),
              ),
              FormFieldBlock(
                title: 'Maturity / due date (optional)',
                child: SoftCard(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: dueAt ?? DateTime.now().add(const Duration(days: 365)),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null && mounted) {
                      setState(() => dueAt = picked);
                    }
                  },
                  child: Row(children: [
                    const Icon(Icons.calendar_today_outlined,
                        color: LG.sage, size: 18),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(dueAt == null ? 'No due date set' : LG.date(dueAt!))),
                    if (dueAt != null)
                      IconButton(
                        tooltip: 'Clear due date',
                        onPressed: () => setState(() => dueAt = null),
                        icon: const Icon(Icons.close, size: 18, color: LG.muted),
                      ),
                  ]),
                ),
              ),
              FormFieldBlock(
                title: 'Currency',
                child: DropdownButtonFormField<String>(
                  initialValue:
                      _kSupportedCurrencies.contains(_liabilityCurrency)
                          ? _liabilityCurrency
                          : 'UGX',
                  isExpanded: true,
                  items: _kSupportedCurrencies
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _liabilityCurrency = v ?? 'UGX'),
                ),
              ),
              FormFieldBlock(
                title: 'Notes',
                child: TextFormField(controller: note, maxLines: 3),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _savingLiability
                    ? null
                    : () async {
                        if (!key.currentState!.validate()) return;
                        setState(() => _savingLiability = true);
                        try {
                          final resolvedCategory = category == kOtherSentinel
                              ? customCategory.text.trim()
                              : category;
                          final resolvedLender = lender == kOtherSentinel
                              ? customLender.text.trim()
                              : lender;
                          final ownerBps =
                              ((double.tryParse(owned.text.trim()) ?? 100) *
                                      100)
                                  .round()
                                  .clamp(0, 10000);
                          final parsedAprBps = aprCtrl.text.trim().isEmpty
                              ? 0
                              : ((double.tryParse(
                                              aprCtrl.text.replaceAll(',', '')) ??
                                          0) *
                                      100)
                                  .round()
                                  .clamp(0, 100000);
                          final parsedPayDay =
                              int.tryParse(paymentDayCtrl.text.trim());
                          await widget.store.upsertLiability(Liability(
                              id: widget.existing?.id ?? makeId(),
                              name: name.text.trim(),
                              category: resolvedCategory,
                              lender: resolvedLender,
                              accountNumber: accountNumber.text.trim(),
                              outstandingUgx:
                                  parseDecimalAmount(amount.text) ?? 0,
                              currency: _liabilityCurrency,
                              principalUgx: principal.text.trim().isEmpty
                                  ? 0
                                  : (parseDecimalAmount(principal.text) ?? 0),
                              ownershipBps: ownerBps,
                              propertyId: propertyId,
                              asOf: DateTime.now(),
                              dueAt: dueAt,
                              notes: note.text.trim(),
                              archived: widget.existing?.archived ?? false,
                              interestRateBps: parsedAprBps,
                              monthlyPaymentUgx:
                                  parseDecimalAmount(monthlyPaymentCtrl.text),
                              paymentDayOfMonth: parsedPayDay != null &&
                                      parsedPayDay >= 1 &&
                                      parsedPayDay <= 31
                                  ? parsedPayDay
                                  : null,
                              startDate: startDate,
                              collateral: collateralCtrl.text.trim(),
                              coBorrowers: coBorrowersCtrl.text.trim()));
                          if (context.mounted) Navigator.pop(context);
                        } finally {
                          if (mounted) {
                            setState(() => _savingLiability = false);
                          }
                        }
                      },
                child: Text(_savingLiability ? 'Saving…' : 'Save liability'),
              ),
              if (widget.existing != null)
                TextButton(
                  onPressed: () => confirmArchive(context,
                      () => widget.store.archiveLiability(widget.existing!)),
                  child: const Text('Archive liability',
                      style: TextStyle(color: LG.negative)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class EventForm extends StatefulWidget {
  final PortfolioStore store;
  final String? initialAssetId;
  final EventKind? initialKind;
  const EventForm({
    super.key,
    required this.store,
    this.initialAssetId,
    this.initialKind,
  });
  @override State<EventForm> createState()=>_EventFormState();
}
class _EventFormState extends State<EventForm>{
  final form=GlobalKey<FormState>();
  final desc=TextEditingController();final amt=TextEditingController();final notes=TextEditingController();
  late EventKind kind=widget.initialKind??EventKind.contribution;
  late String? assetId=widget.initialAssetId;
  DateTime day=DateTime.now();
  bool _saving=false;
  bool _scanning=false;
  (List<int>, String, String)? _pendingReceipt;
  OcrScanResult? _ocr;

  @override void dispose(){desc.dispose();amt.dispose();notes.dispose();super.dispose();}

  Future<void> _scanImage(ImageSource source) async {
    setState(() => _scanning = true);
    try {
      final shot = await ImagePicker().pickImage(source: source, imageQuality: 88);
      if (shot == null) return;
      final bytes = await File(shot.path).readAsBytes();
      final mime = guessMimeType(shot.name) == 'application/octet-stream'
          ? 'image/jpeg'
          : guessMimeType(shot.name);
      final ocr = await OcrService.scanReceipt(shot.path);
      if (!mounted) return;
      setState(() {
        _pendingReceipt = (bytes, shot.name, mime);
        _ocr = ocr;
        if (ocr.amountUgx != null && amt.text.trim().isEmpty) {
          amt.text = ocr.amountUgx.toString();
        }
        if (ocr.description != null && desc.text.trim().isEmpty) {
          desc.text = ocr.description!;
        }
        if (ocr.date != null && !ocr.date!.isAfter(DateTime.now())) {
          day = ocr.date!;
        }
        if (ocr.suggestedEventKind != null && widget.initialKind == null) {
          kind = ocr.suggestedEventKind!;
        }
        if (notes.text.trim().isEmpty) {
          final noteLines = <String>[];
          if (ocr.referenceNumber != null && ocr.referenceNumber!.isNotEmpty) {
            noteLines.add('Receipt / Ref: ${ocr.referenceNumber}');
          }
          if (ocr.merchant != null && ocr.merchant!.isNotEmpty) {
            noteLines.add('Payee: ${ocr.merchant}');
          }
          if (ocr.items.isNotEmpty) {
            noteLines.add(
              'Items: ${ocr.items.map((i) => '${i.name} (${ExpenseRecord.formatQty(i.quantity)} ${i.unit})').join(', ')}',
            );
          }
          if (noteLines.isNotEmpty) {
            notes.text = noteLines.join('\n');
          }
        }
      });
      if (ocr.hasExtractedFields) {
        snack(context, 'OCR extracted: ${ocr.summary()}');
      }
    } catch (e) {
      if (mounted) snack(context, 'Scan failed: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _pickFile() async {
    setState(() => _scanning = true);
    try {
      final pick = await FilePicker.platform.pickFiles(withData: false);
      final file = pick?.files.single;
      if (file == null) return;
      final bytes = file.path != null
          ? await File(file.path!).readAsBytes()
          : file.bytes;
      if (bytes == null) return;
      final mime = guessMimeType(file.name);
      if (!mounted) return;
      setState(() => _pendingReceipt = (bytes, file.name, mime));
    } catch (e) {
      if (mounted) snack(context, 'File pick failed: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Record transaction')),
    body:SafeArea(child:Form(key:form,child:ListView(padding:const EdgeInsets.all(22),children:[
      const PageHeading('New transaction',
          hint:
              'Post an immutable entry to your portfolio activity log. Optionally scan a receipt with on-device OCR to pre-fill details.'),
      FormFieldBlock(
        title: 'Receipt or confirmation (optional)',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_pendingReceipt != null)
              SoftCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  const Icon(Icons.attachment_rounded, color: LG.navy, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_pendingReceipt!.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13.5)),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    onPressed: () => setState(() {
                      _pendingReceipt = null;
                      _ocr = null;
                    }),
                    icon: const Icon(Icons.close, color: LG.muted, size: 18),
                  ),
                ]),
              )
            else
              AttachActionBar(
                busy: _scanning,
                scanLabel: 'Scan OCR',
                onScan: () => _scanImage(ImageSource.camera),
                onGallery: () => _scanImage(ImageSource.gallery),
                onFile: _pickFile,
              ),
            if (_ocr != null && _ocr!.hasText) ...[
              const SizedBox(height: 8),
              SoftCard(
                onTap: () => showOcrTextSheet(
                  context,
                  title: 'Scanned text (OCR)',
                  result: _ocr!,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  const Icon(Icons.document_scanner_outlined,
                      color: LG.navy, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _ocr!.hasExtractedFields
                          ? 'OCR: ${_ocr!.summary()}'
                          : 'Text recognized — tap to view',
                      maxLines: 1,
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
      FormFieldBlock(
          title: 'Description',
          required: true,
          child: TextFormField(
              controller: desc,
              decoration:
                  const InputDecoration(hintText: 'e.g. Savings contribution'),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Required' : null)),
      FormFieldBlock(
          title: 'Type',
          required: true,
          child: DropdownButtonFormField<EventKind>(
              initialValue: kind,
              isExpanded: true,
              items: EventKind.values
                  .where((x) => x != EventKind.reversal)
                  .map((x) =>
                      DropdownMenuItem(value: x, child: Text(x.name)))
                  .toList(),
              onChanged: (v) => setState(() => kind = v ?? kind))),
      FormFieldBlock(
          title: 'Amount (UGX)',
          required: true,
          help:
              'Positive amount; decimals are rounded to the nearest shilling.',
          child: TextFormField(
              controller: amt,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))
              ],
              validator: requireDecimalAmount)),
      FormFieldBlock(
          title: 'Related asset (optional)',
          child: DropdownButtonFormField<String?>(
              initialValue: widget.store.state.assets
                      .any((a) => !a.archived && a.id == assetId)
                  ? assetId
                  : null,
              isExpanded: true,
              items: [
                const DropdownMenuItem(
                    value: null, child: Text('Portfolio-level entry')),
                ...widget.store.state.assets
                    .where((x) => !x.archived)
                    .map((a) =>
                        DropdownMenuItem(value: a.id, child: Text(a.name)))
              ],
              onChanged: (v) => setState(() => assetId = v))),
      FormFieldBlock(
          title: 'Date',
          required: true,
          child: SoftCard(
              onTap: () async {
                final picked = await showDatePicker(
                    context: context,
                    initialDate: day,
                    firstDate: DateTime(1990),
                    lastDate:
                        DateTime.now().add(const Duration(days: 365)));
                if (picked != null) setState(() => day = picked);
              },
              child: Row(children: [
                const Icon(Icons.calendar_today_outlined, color: LG.navy, size: 18),
                const SizedBox(width: 12),
                Text(LG.date(day))
              ]))),
      FormFieldBlock(
          title: 'Notes',
          help:
              'An activity entry does not automatically change asset valuations. Update the asset value separately after reconciling statements.',
          child: TextFormField(controller: notes, maxLines: 3)),
      const SizedBox(height: 16),
      ElevatedButton(
          onPressed: _saving
              ? null
              : () async {
                  if (!form.currentState!.validate()) return;
                  setState(() => _saving = true);
                  try {
                    final id = makeId();
                    await widget.store.postEvent(LedgerEvent(
                        id: id,
                        description: desc.text.trim(),
                        kind: kind,
                        amountUgx: parseDecimalAmount(amt.text) ?? 0,
                        occurredAt: day,
                        assetId: assetId,
                        notes: notes.text));
                    if (_pendingReceipt != null) {
                      final (bytes, filename, mime) = _pendingReceipt!;
                      await widget.store.addEventAttachment(
                        eventId: id,
                        bytes: bytes,
                        filename: filename,
                        mimeType: mime,
                      );
                    }
                    if (context.mounted) Navigator.pop(context);
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
          child: Text(_saving ? 'Posting…' : 'Post transaction')),
    ]))));
}

class GoalsScreen extends StatelessWidget {
  final PortfolioStore store;
  const GoalsScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final goals = store.state.goals;
        return ScreenPage(
            title: 'Wealth goals',
            subtitle: 'Make long-term progress visible.',
            children: [
              if (goals.isEmpty)
                const AppEmptyState(
                  title: 'No goals yet',
                  detail: 'Create a goal to track your financial priorities.',
                  icon: Icons.track_changes_outlined,
                )
              else
                ...goals.map((g) {
                  final pct = g.targetUgx <= 0
                      ? 0.0
                      : (g.savedUgx / g.targetUgx).clamp(0.0, 1.0);
                  final overdueTail = g.targetDate != null &&
                          g.targetDate!.isBefore(DateTime.now())
                      ? ', overdue since ${LG.date(g.targetDate!)}'
                      : g.targetDate != null
                          ? ', due ${LG.date(g.targetDate!)}'
                          : '';
                  return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Semantics(
                        label:
                            '${g.name}, ${(pct * 100).round()}% funded — ${LG.money(g.savedUgx)} of ${LG.money(g.targetUgx)}$overdueTail',
                        button: true,
                        child: SoftCard(
                          onTap: () => push(context, GoalForm(store: store, existing: g)),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Expanded(
                                      child: Text(g.name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800))),
                                  if (g.targetDate != null) ...[
                                    StatusChip(
                                        label: 'Due ${LG.date(g.targetDate!)}',
                                        tone: g.targetDate!.isBefore(DateTime.now())
                                            ? StatusTone.warn
                                            : StatusTone.info),
                                    const SizedBox(width: 6),
                                  ],
                                  const Icon(Icons.chevron_right, color: LG.muted),
                                ]),
                                const SizedBox(height: 10),
                                LinearProgressIndicator(
                                    value: pct.toDouble(),
                                    minHeight: 5,
                                    color: LG.navy,
                                    backgroundColor: LG.line,
                                    borderRadius: BorderRadius.circular(3)),
                                const SizedBox(height: 9),
                                Text(
                                    '${LG.money(g.savedUgx)} of ${LG.money(g.targetUgx)}',
                                    style: const TextStyle(
                                        fontSize: 12, color: LG.muted)),
                              ]),
                        ),
                      ));
                }),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                  onPressed: () => push(context, GoalForm(store: store)),
                  icon: const Icon(Icons.add),
                  label: const Text('Add wealth goal')),
            ]);
      });
}

/// Full-screen goal editor (G02). Previously only a create AlertDialog existed;
/// this adds a real form with a target date and an Archive-equivalent remove.
class GoalForm extends StatefulWidget {
  final PortfolioStore store;
  final WealthGoal? existing;
  const GoalForm({super.key, required this.store, this.existing});
  @override
  State<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<GoalForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late final target =
      TextEditingController(text: widget.existing?.targetUgx.toString() ?? '');
  late final saved = TextEditingController(
      text: widget.existing?.savedUgx.toString() ?? '0');
  late DateTime? targetDate = widget.existing?.targetDate;
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    target.dispose();
    saved.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    final targetUgx = parseAmount(target.text)!;
    final savedUgx = parseAmount(saved.text) ?? 0;
    if (savedUgx > targetUgx) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Saved amount cannot exceed the target')));
      return;
    }
    setState(() => saving = true);
    try {
      await widget.store.upsertGoal(WealthGoal(
          id: widget.existing?.id ?? makeId(),
          name: name.text.trim(),
          targetUgx: targetUgx,
          savedUgx: savedUgx,
          targetDate: targetDate));
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save goal: $e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final confirm = await confirmActionSheet(context,
        title: 'Remove this goal?',
        consequence:
            'Progress will be deleted. This does not change any linked asset balance.',
        confirmLabel: 'Remove');
    if (!confirm) return;
    await widget.store.deleteGoal(existing.id);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AppPage(
        appBar: const AppHeader(),
        children: [
          PageHeading(widget.existing == null ? 'New wealth goal' : 'Edit goal',
              subtitle:
                  'A target you want to reach, tracked against the amount you have already set aside.'),
          Form(
              key: form,
              child: Column(children: [
                FormFieldBlock(
                    title: 'Goal name',
                    child: TextFormField(
                        controller: name,
                        decoration: const InputDecoration(
                            hintText: 'e.g. Land purchase, school fees'),
                        validator: (v) => v == null || v.trim().length < 2
                            ? 'Enter at least two characters'
                            : null)),
                FormFieldBlock(
                    title: 'Target (UGX)',
                    child: MoneyField(
                        controller: target, hint: 'Required target amount')),
                FormFieldBlock(
                    title: 'Saved so far (UGX)',
                    child: MoneyField(
                        controller: saved,
                        required: false,
                        hint: 'Enter 0 if you have not started yet')),
                FormFieldBlock(
                    title: 'Target date (optional)',
                    help: 'Leave blank for an open-ended goal.',
                    child: SoftCard(
                        onTap: () async {
                          final v = await showDatePicker(
                              context: context,
                              initialDate: targetDate ??
                                  DateTime.now().add(const Duration(days: 365)),
                              firstDate: DateTime.now()
                                  .subtract(const Duration(days: 30)),
                              lastDate: DateTime(2100));
                          if (v != null) setState(() => targetDate = v);
                        },
                        child: Row(children: [
                          const Icon(Icons.event_outlined,
                              color: LG.sage, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(
                                  targetDate == null
                                      ? 'No target date set'
                                      : LG.date(targetDate!),
                                  overflow: TextOverflow.ellipsis)),
                          if (targetDate != null)
                            IconButton(
                                tooltip: 'Clear target date',
                                onPressed: () => setState(() => targetDate = null),
                                icon: const Icon(Icons.close,
                                    color: LG.muted, size: 18))
                        ]))),
              ])),
          PrimaryCTA(
              label: saving ? 'Saving…' : 'Save goal',
              loading: saving,
              onPressed: _save),
          if (widget.existing != null) ...[
            const SizedBox(height: 10),
            TextButton(
                onPressed: _delete,
                child: const Text('Remove goal',
                    style: TextStyle(color: LG.negative))),
          ],
        ],
      );
}

class LegacyScreen extends StatelessWidget {
  final PortfolioStore store;
  const LegacyScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final contacts = store.state.contacts;
        return ScreenPage(
          title: 'Heritage & legacy',
          subtitle:
              'Organise trusted contacts and estate-planning notes. Contacts are private notes, not legally binding nominations or instructions.',
          children: [
            const SectionTitle('Trusted contacts'),
            if (contacts.isEmpty)
              const EmptySection(
                  title: 'No trusted contacts',
                  detail:
                      'Record a contact without sharing access to your portfolio.')
            else
              ...contacts.map((c) => Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: SoftCard(
                      onTap: () => push(
                          context, ContactForm(store: store, existing: c)),
                      child: Row(children: [
                        const Icon(Icons.person_outline,
                            color: LG.muted, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                              Text(c.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              Text(c.relationship,
                                  style: const TextStyle(
                                      color: LG.muted, fontSize: 12)),
                              if (c.email.isNotEmpty)
                                Text(c.email,
                                    style: const TextStyle(
                                        color: LG.muted, fontSize: 11)),
                              if (c.phone.isNotEmpty)
                                Text(c.phone,
                                    style: const TextStyle(
                                        color: LG.muted, fontSize: 11)),
                              if (c.instructions.isNotEmpty)
                                Text(c.instructions,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: LG.muted, fontSize: 11)),
                            ])),
                        const Icon(Icons.chevron_right, color: LG.muted),
                      ]),
                    ),
                  )),
            const SizedBox(height: 16),
            ElevatedButton.icon(
                onPressed: () => push(context, ContactForm(store: store)),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('Add trusted contact')),
          ],
        );
      });
}

/// Full-screen add/edit trusted contact form. Replaces the earlier dialog
/// so edits are reachable and the fields are consistent with the rest of
/// the app.
class ContactForm extends StatefulWidget {
  final PortfolioStore store;
  final LegacyContact? existing;
  const ContactForm({super.key, required this.store, this.existing});
  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  final form = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final relation =
      TextEditingController(text: widget.existing?.relationship ?? '');
  late final email =
      TextEditingController(text: widget.existing?.email ?? '');
  late final phone =
      TextEditingController(text: widget.existing?.phone ?? '');
  late final instructions =
      TextEditingController(text: widget.existing?.instructions ?? '');
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    relation.dispose();
    email.dispose();
    phone.dispose();
    instructions.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final contact = LegacyContact(
        id: widget.existing?.id ?? makeId(),
        name: name.text.trim(),
        relationship: relation.text.trim(),
        instructions: instructions.text.trim(),
        email: email.text.trim(),
        phone: phone.text.trim(),
      );
      await widget.store.upsertContact(contact);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      snack(context, 'Could not save contact: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final ok = await confirmActionSheet(
      context,
      title: 'Remove trusted contact?',
      consequence:
          'Removes ${existing.name} from your trusted continuity contacts.',
      confirmLabel: 'Remove contact',
    );
    if (!ok || !mounted) return;
    await widget.store.removeContact(existing.id);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ScreenPage(
        title: widget.existing == null ? 'New trusted contact' : 'Edit contact',
        subtitle: 'Reachability notes only — no portfolio access is granted.',
        children: [
          Form(
            key: form,
            child: Column(children: [
              FormFieldBlock(
                  title: 'Name',
                  child: TextFormField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null)),
              FormFieldBlock(
                  title: 'Relationship',
                  child: TextFormField(
                      controller: relation,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                          hintText: 'Spouse, lawyer, SACCO chair…'),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null)),
              FormFieldBlock(
                  title: 'Email (optional)',
                  child: TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration:
                          const InputDecoration(hintText: 'them@example.com'))),
              FormFieldBlock(
                  title: 'Phone (optional)',
                  child: TextFormField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                          hintText: '+256 700 123 456'))),
              FormFieldBlock(
                  title: 'Notes (optional)',
                  help:
                      'What should they know or do? Avoid identity numbers or passwords.',
                  child: TextFormField(
                      controller: instructions,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          hintText:
                              'Where documents live, instructions for next steps…'))),
            ]),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
              onPressed: saving ? null : _save,
              child: Text(saving ? 'Saving…' : 'Save contact')),
          if (widget.existing != null) ...[
            const SizedBox(height: 10),
            TextButton(
                onPressed: saving ? null : _delete,
                child: const Text('Remove contact',
                    style: TextStyle(color: LG.negative))),
          ],
        ],
      );
}

class RemindersScreen extends StatefulWidget {
  final PortfolioStore store;
  const RemindersScreen({super.key, required this.store});
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  String _filter = 'All';

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final now = DateTime.now();
        final all = [...widget.store.state.reminders]
          ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
        final filtered = all.where((r) {
          switch (_filter) {
            case 'Upcoming':
              return !r.completed && !r.dueAt.isBefore(now);
            case 'Overdue':
              return !r.completed && r.dueAt.isBefore(now);
            case 'Completed':
              return r.completed;
            default:
              return true;
          }
        }).toList();
        return ScreenPage(
            title: 'Reminders',
            subtitle: 'Dates and tasks you want to keep in view.',
            children: [
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final label in ['All', 'Upcoming', 'Overdue', 'Completed']) ...[
                      LGFilterChip(
                        label: label,
                        selected: _filter == label,
                        onTap: () => setState(() => _filter = label),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (filtered.isEmpty)
                const EmptySection(
                    title: 'No reminders',
                    detail:
                        'Record a maturity, rent, renewal or contribution date.')
              else
                ...filtered.map((r) {
                  final overdue = !r.completed && r.dueAt.isBefore(now);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SoftCard(
                      child: Row(children: [
                        Checkbox(
                          value: r.completed,
                          activeColor: LG.sage,
                          onChanged: (_) => widget.store.toggleReminder(r.id),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: () => _reminderDialog(
                                context, widget.store, existing: r),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.title,
                                      style: TextStyle(
                                          decoration: r.completed
                                              ? TextDecoration.lineThrough
                                              : null,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14)),
                                  Text(
                                    '${LG.date(r.dueAt)}${overdue ? ' · Overdue' : ''}',
                                    style: TextStyle(
                                        color: overdue ? LG.negative : LG.muted,
                                        fontSize: 12),
                                  ),
                                ]),
                          ),
                        ),
                        if (!r.completed)
                          IconButton(
                            tooltip: 'Snooze 7 days',
                            onPressed: () => widget.store.upsertReminder(
                              ReminderRecord(
                                id: r.id,
                                title: r.title,
                                dueAt: r.dueAt.add(const Duration(days: 7)),
                                completed: false,
                              ),
                            ),
                            icon: const Icon(Icons.snooze_outlined,
                                color: LG.muted, size: 20),
                          ),
                        IconButton(
                          tooltip: 'Delete reminder',
                          onPressed: () async {
                            final ok = await confirmActionSheet(
                              context,
                              title: 'Delete reminder?',
                              consequence:
                                  'Removes "${r.title}" from your reminders list.',
                              confirmLabel: 'Delete',
                            );
                            if (ok) await widget.store.removeReminder(r.id);
                          },
                          icon: const Icon(Icons.delete_outline,
                              color: LG.muted, size: 20),
                        ),
                      ]),
                    ),
                  );
                }),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                  onPressed: () => _reminderDialog(context, widget.store),
                  icon: const Icon(Icons.add_alert_outlined),
                  label: const Text('Add reminder')),
              const SizedBox(height: 12),
              const Text(
                  'Active reminders appear in your in-app inbox and schedule local OS notifications when permission is granted.',
                  style: TextStyle(color: LG.muted, fontSize: 11)),
            ]);
      });
}

Future<void> _reminderDialog(BuildContext context, PortfolioStore store,
    {ReminderRecord? existing}) async {
  final controller = TextEditingController(text: existing?.title ?? '');
  DateTime due = existing?.dueAt ?? DateTime.now().add(const Duration(days: 7));
  try {
    await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialog) => AlertDialog(
                  title: Text(
                      existing == null ? 'Add reminder' : 'Edit reminder'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: controller,
                        decoration:
                            const InputDecoration(labelText: 'Reminder title')),
                    const SizedBox(height: 14),
                    TextButton.icon(
                        onPressed: () async {
                          final p = await showDatePicker(
                              context: ctx,
                              initialDate: due,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100));
                          if (p != null) setDialog(() => due = p);
                        },
                        icon: const Icon(Icons.calendar_month),
                        label: Text(LG.date(due))),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel')),
                    TextButton(
                        onPressed: () async {
                          if (controller.text.trim().isEmpty) return;
                          await store.upsertReminder(ReminderRecord(
                              id: existing?.id ?? makeId(),
                              title: controller.text.trim(),
                              dueAt: due,
                              completed: existing?.completed ?? false));
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Text('Save'))
                  ],
                )));
  } finally {
    controller.dispose();
  }
}

class SettingsScreen extends StatelessWidget {
  final PortfolioStore store;
  const SettingsScreen({super.key,required this.store});
  @override Widget build(BuildContext context){
    final hasOnline = OnlineScope.maybeOf(context)?.sync != null;
    return ScreenPage(
      title:'Settings & data',
      subtitle: hasOnline
          ? 'Encrypted on this device with optional end-to-end cloud sync.'
          : 'Your data stays encrypted on this device with portable JSON backups.',
      children:[
    const PrivacyBanner(),const SizedBox(height:20),const SectionTitle('Local data management'),
    SoftCard(child:Column(children:[ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.upload_file_outlined,color:LG.navy),
      title:const Text('Export portfolio JSON'),subtitle:const Text('Save, share file, or copy unencrypted JSON'),
      trailing:const Icon(Icons.chevron_right,color:LG.muted),onTap:()=>_export(context,store)),
      const Divider(),ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.download_outlined,color:LG.navy),
      title:const Text('Import portfolio JSON'),subtitle:const Text('Pick a .json backup file or paste JSON'),
      trailing:const Icon(Icons.chevron_right,color:LG.muted),onTap:()=>_import(context,store)),
      const Divider(),ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.person_add_alt_1_outlined,color:LG.goldDeep),
      title:Text(store.isDemoMode?'Exit demo & create real account':'Start fresh empty portfolio (UGX 0)'),
      subtitle:Text(store.isDemoMode?'Clear sample data and set up your real portfolio from 0':'Erase local entries and begin a brand-new portfolio from 0'),
      trailing:const Icon(Icons.chevron_right,color:LG.muted),onTap:()=>push(context,PortfolioSetupScreen(store:store,clearExistingData:true))),
      const Divider(),ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.science_outlined,color:LG.sage),
      title:const Text('Load demo portfolio'),subtitle:const Text('Replaces local records with sample SRS data'),
      trailing:const Icon(Icons.chevron_right,color:LG.muted),onTap:()async{
        final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Replace portfolio?'),
          content:const Text('This overwrites your local entries with demonstration data.'),actions:[
            TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),
            TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Load demo'))]));
        if(yes==true)await store.loadDemo();
      }),
    ])),const SizedBox(height:22),const SectionTitle('Device state'),
    SoftCard(child:Column(children:[
      ListTile(contentPadding:EdgeInsets.zero,
        leading:const Icon(Icons.archive_outlined,color:LG.sage),
        title:const Text('Archived records'),
        subtitle:const Text('Restore archived assets, liabilities, documents and expenses'),
        trailing:const Icon(Icons.chevron_right,color:LG.muted),
        onTap:()=>push(context,ArchivedRecordsScreen(store:store))),
      const Divider(),
      ListTile(contentPadding:EdgeInsets.zero,
        leading:const Icon(Icons.storage_outlined,color:LG.sage),
        title:const Text('Data & sync status'),
        subtitle:const Text('Counts, last-saved time, encryption and remote status'),
        trailing:const Icon(Icons.chevron_right,color:LG.muted),
        onTap:()=>push(context,DataSyncStatusScreen(store:store))),
      const Divider(),
      ListTile(contentPadding:EdgeInsets.zero,
        leading:const Icon(Icons.logout_rounded,color:LG.navy),
        title:const Text('Sign out & lock',style:TextStyle(fontWeight:FontWeight.w700)),
        subtitle:const Text('End online session and lock vault without deleting local data'),
        trailing:const Icon(Icons.chevron_right,color:LG.muted),
        onTap:()=>runSignOut(context,store)),
      const Divider(),
      ListTile(contentPadding:EdgeInsets.zero,
        leading:const Icon(Icons.delete_sweep_outlined,color:LG.negative),
        title:const Text('Reset database to 0',style:TextStyle(color:LG.negative,fontWeight:FontWeight.w800)),
        subtitle:const Text('Sign out and remove every local record, attachment, PIN and passphrase'),
        onTap:()=>runLocalReset(context,store)),
    ])),
    // Bank aggregation is purely an online surface; only show the entry
    // when a backend is configured, otherwise it would advertise a
    // service that cannot run.
    Builder(builder:(context){
      final remote=OnlineScope.maybeOf(context)?.sync;
      if(remote==null)return const SizedBox.shrink();
      return Column(children:[
        const SizedBox(height:22),
        const SectionTitle('Online integrations'),
        SoftCard(child:ListTile(
          contentPadding:EdgeInsets.zero,
          leading:const Icon(Icons.account_balance_outlined,color:LG.sage),
          title:const Text('Bank aggregation providers'),
          subtitle:const Text('Link read-only accounts and review imports'),
          trailing:const Icon(Icons.chevron_right,color:LG.muted),
          onTap:()=>push(context,BankProvidersScreen(sync:remote,store:store)),
        )),
      ]);
    }),
    const SizedBox(height:22),const SectionTitle('About'),
    Builder(builder:(context){
      final hasOnline=OnlineScope.maybeOf(context)?.sync!=null;
      return SoftCard(child:Column(children:[
        const InfoLabel(label:'App',value:'LonyoGang Heritage'),
        const InfoLabel(label:'Version',value:'0.5.4'),
        const InfoLabel(label:'Default currency',value:'UGX'),
        InfoLabel(label:'Cloud synchronization',value:hasOnline?'Configured (E2E encrypted)':'Local-only mode'),
        const InfoLabel(label:'Encrypted local storage',value:'User-configurable (AES-GCM 256)'),
      ]));
    }),
  ]);
  }
}
Future<void> _export(BuildContext context,PortfolioStore store)async{
  final mode=await showModalBottomSheet<String>(
    context:context,
    showDragHandle:true,
    backgroundColor:LG.white,
    builder:(c)=>SafeArea(child:Padding(
      padding:const EdgeInsets.fromLTRB(20,4,20,20),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Export unencrypted JSON backup',style:Theme.of(c).textTheme.titleMedium),
        const SizedBox(height:6),
        const Text('JSON exports are unencrypted. Store the file in a secure location.',style:TextStyle(fontSize:12.5,color:LG.muted)),
        const SizedBox(height:12),
        ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.ios_share_rounded,color:LG.navy,size:20),
          title:const Text('Share / save .json file'),onTap:()=>Navigator.pop(c,'file')),
        const Divider(),
        ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.copy_outlined,color:LG.navy,size:20),
          title:const Text('Copy JSON to clipboard'),onTap:()=>Navigator.pop(c,'clipboard')),
      ]),
    )),
  );
  if(mode==null||!context.mounted)return;
  final jsonStr=store.exportJson();
  if(mode=='clipboard'){
    await Clipboard.setData(ClipboardData(text:jsonStr));
    if(context.mounted)snack(context,'Portfolio JSON copied to clipboard');
    return;
  }
  try {
    final now=DateTime.now();
    final stamp='${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}';
    final name='lonyogang-backup-$stamp.json';
    final dir=await getTemporaryDirectory();
    final reportsDir=Directory('${dir.path}/lonyogang-reports');
    if(!reportsDir.existsSync())reportsDir.createSync(recursive:true);
    final file=File('${reportsDir.path}/$name');
    await file.writeAsString(jsonStr,flush:true);
    await Share.shareXFiles([XFile(file.path,mimeType:'application/json',name:name)],subject:'LonyoGang Heritage backup');
  } catch (e) {
    if(context.mounted)snack(context,'Export failed: $e');
  }
}
Future<void> _import(BuildContext context,PortfolioStore store)async{
  final mode=await showModalBottomSheet<String>(
    context:context,
    showDragHandle:true,
    backgroundColor:LG.white,
    builder:(c)=>SafeArea(child:Padding(
      padding:const EdgeInsets.fromLTRB(20,4,20,20),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Import portfolio JSON',style:Theme.of(c).textTheme.titleMedium),
        const SizedBox(height:12),
        ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.folder_open_outlined,color:LG.navy,size:20),
          title:const Text('Pick .json backup file'),onTap:()=>Navigator.pop(c,'file')),
        const Divider(),
        ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.paste_outlined,color:LG.navy,size:20),
          title:const Text('Paste JSON text'),onTap:()=>Navigator.pop(c,'paste')),
      ]),
    )),
  );
  if(mode==null||!context.mounted)return;
  final controller=TextEditingController();
  try {
    String? rawJson;
    if(mode=='file'){
      final pick=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:const ['json'],withData:false);
      final file=pick?.files.single;
      if(file==null)return;
      if(file.path!=null){
        rawJson=await File(file.path!).readAsString();
      }else if(file.bytes!=null){
        rawJson=utf8.decode(file.bytes!);
      }
    }else{
      rawJson=await showDialog<String?>(context:context,builder:(c)=>AlertDialog(title:const Text('Import portfolio JSON'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('Paste an exported portfolio JSON to preview its contents before replacing local data.',style:TextStyle(fontSize:12,color:LG.muted)),
          const SizedBox(height:12),TextField(controller:controller,maxLines:6,decoration:const InputDecoration(hintText:'Paste exported JSON here')),
        ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,null),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(c,controller.text),child:const Text('Preview'))]));
    }
    if(rawJson==null || rawJson.trim().isEmpty || !context.mounted)return;
    final parsed=PortfolioState.fromJson(jsonDecode(rawJson) as Json);
    final confirm=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('Confirm import'),
      content:Text(
        'This will replace your current local portfolio with:\n'
        '• ${parsed.assets.length} asset(s)\n'
        '• ${parsed.liabilities.length} liability(ies)\n'
        '• ${parsed.events.length} transaction(s)\n'
        '• ${parsed.expenses.length} expense(s)\n'
        '• ${parsed.documents.length} document record(s)\n'
        '• ${parsed.goals.length} goal(s)\n\n'
        'Save an export of your current data first if needed.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Replace data')),
      ]));
    if(confirm==true){
      await store.importJson(rawJson);
      if(context.mounted)snack(context,'Portfolio imported');
    }
  } catch (e) {
    if(context.mounted)snack(context,'Import rejected: $e');
  } finally {
    controller.dispose();
  }
}
