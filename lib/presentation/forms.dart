import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/ocr_service.dart';
import '../data/portfolio_store.dart';
import '../domain/finance.dart';
import '../domain/models.dart';
import '../domain/social_security.dart';
import 'account_screens.dart';
import 'attachments_block.dart';
import 'bank_providers_screen.dart';
import 'components.dart';
import 'form_options.dart';
import 'onboarding_screens.dart';
import 'online_scope.dart';
import 'provider_logos.dart';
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
const String kOtherSentinel = kOtherOptionValue;

/// Builds searchable select options for national providers with crisp
/// icon-only brand emblems shown directly inside the picker sheet.
List<LGSelectOption<String>> _providerSelectOptions(List<String> names) =>
    names.map((inst) {
      final brand = ProviderBrandCatalog.match(inst);
      return LGSelectOption<String>(
        value: inst,
        label: inst,
        leading: brand != null
            ? ProviderBrandIcon(spec: brand, size: 28)
            : const LGIconBadge(
                icon: Icons.account_balance_outlined,
                size: 28,
                iconSize: 15,
              ),
      );
    }).toList();

class AssetForm extends StatefulWidget {
  final PortfolioStore store;
  final AssetKind kind;
  final WealthAsset? existing;
  /// When creating a sub-account from a Main account's detail screen, pre-links
  /// the parent account, inherits institution & currency, and suggests the next
  /// sub-account label (e.g. `SUB ACCOUNT 001`).
  final WealthAsset? initialParentAsset;
  const AssetForm({
    super.key,
    required this.store,
    required this.kind,
    this.existing,
    this.initialParentAsset,
  });
  @override
  State<AssetForm> createState() => _AssetFormState();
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
  AssetKind.socialSecurity: [
    'NSSF Uganda (Mandatory 15%)',
    'NSSF Smartlife Flexi (Voluntary)',
    'NSSF Smartlife Fixed (Fixed Term)',
    'Occupational / Employer Pension (URBRA)',
    'Public Service / Government Pension',
    'Private / Umbrella Retirement Scheme',
    'Foreign Social Security / Pension',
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

/// Full national directory of Uganda & East Africa commercial banks, unit
/// trusts, asset managers, insurance companies, retirement schemes, SACCOs,
/// mobile money operators, and exchanges. Users can still add any other
/// provider via "Other…" and optionally upload a custom icon logo.
List<String> get _kDefaultInstitutions => ProviderBrandCatalog.institutionNames;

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
      text: _isCustomInstitution(
              widget.existing?.institution ?? widget.initialParentAsset?.institution)
          ? (widget.existing?.institution ??
              widget.initialParentAsset?.institution ??
              '')
          : '');
  late final accountNumber = TextEditingController(
      text: widget.existing?.accountNumber ?? '');
  late final accountHolder = TextEditingController(
      text: widget.existing?.accountHolder ??
          (widget.initialParentAsset?.accountHolder.isNotEmpty == true
              ? widget.initialParentAsset!.accountHolder
              : (widget.store.state.ownerName.isNotEmpty &&
                      !widget.store.isDemoMode
                  ? widget.store.state.ownerName
                  : '')));
  late final accountLabel = TextEditingController(
      text: _isCustomAccountLabel(
              widget.existing?.accountLabel ?? _suggestSubAccountLabel())
          ? (widget.existing?.accountLabel ?? _suggestSubAccountLabel())
          : '');
  late String accountLabelChoice = _initialAccountLabelChoice();
  late String? parentAssetId =
      widget.existing?.parentAssetId ?? widget.initialParentAsset?.id;
  late bool isChildAccount = widget.existing?.isChildAccount ?? false;
  late DateTime? holderDateOfBirth = widget.existing?.holderDateOfBirth;
  late int graduationAge = widget.existing?.effectiveGraduationAge ?? 18;

  // SACCO / Cooperative Savings vs Share Capital breakdown controllers
  late final savingsBalanceCtrl = TextEditingController(
      text: (widget.existing?.savingsBalanceUgx ?? 0) > 0
          ? widget.existing!.savingsBalanceUgx.toString()
          : '');
  late final shareCapitalCtrl = TextEditingController(
      text: (widget.existing?.shareCapitalUgx ?? 0) > 0
          ? widget.existing!.shareCapitalUgx.toString()
          : '');
  late final shareCountCtrl = TextEditingController(
      text: widget.existing?.shareCount == null
          ? ''
          : ExpenseRecord.formatQty(widget.existing!.shareCount!));
  late final shareParValueCtrl = TextEditingController(
      text: (widget.existing?.shareParValueUgx ?? 0) > 0
          ? widget.existing!.shareParValueUgx.toString()
          : '');
  late final retainedInterestCtrl = TextEditingController(
      text: (widget.existing?.retainedInterestUgx ?? 0) > 0
          ? widget.existing!.retainedInterestUgx.toString()
          : '');
  late final welfareReserveCtrl = TextEditingController(
      text: (widget.existing?.welfareReserveUgx ?? 0) > 0
          ? widget.existing!.welfareReserveUgx.toString()
          : '');
  late bool rateDeclaredByBoard = widget.existing?.rateDeclaredByBoard ??
      (widget.kind == AssetKind.socialSecurity);
  late int? rateDeclarationYear = widget.existing?.rateDeclarationYear ??
      (widget.kind == AssetKind.socialSecurity ? DateTime.now().year - 1 : null);

  // Social Security & Pension controllers (NSSF Uganda / Smartlife / Pensions)
  late SocialSecurityScheme socialSecurityScheme = widget.existing != null
      ? parseSocialSecurityScheme(
          widget.existing!.socialSecurityScheme,
          category: widget.existing!.category,
          institution: widget.existing!.institution,
        )
      : (widget.initialParentAsset?.kind == AssetKind.socialSecurity
          ? SocialSecurityScheme.nssfSmartlife
          : SocialSecurityScheme.nssfMandatory);
  late DateTime? contributionStartDate = widget.existing?.contributionStartDate;
  late final contributionMonthsCtrl = TextEditingController(
      text: (widget.existing?.contributionMonths ?? 0) > 0
          ? widget.existing!.contributionMonths.toString()
          : '');
  late final voluntaryBalanceCtrl = TextEditingController(
      text: (widget.existing?.voluntaryBalanceUgx ?? 0) > 0
          ? widget.existing!.voluntaryBalanceUgx.toString()
          : '');
  late final smartlifeFixedBalanceCtrl = TextEditingController(
      text: (widget.existing?.smartlifeFixedBalanceUgx ?? 0) > 0
          ? widget.existing!.smartlifeFixedBalanceUgx.toString()
          : '');
  late DateTime? voluntaryLockInStartDate =
      widget.existing?.voluntaryLockInStartDate;
  late final employeeContribCtrl = TextEditingController(
      text: (widget.existing?.employeeContributionMonthlyUgx ?? 0) > 0
          ? widget.existing!.employeeContributionMonthlyUgx.toString()
          : '');
  late final employerContribCtrl = TextEditingController(
      text: (widget.existing?.employerContributionMonthlyUgx ?? 0) > 0
          ? widget.existing!.employerContributionMonthlyUgx.toString()
          : '');
  late final midtermWithdrawnCtrl = TextEditingController(
      text: (widget.existing?.midtermWithdrawnUgx ?? 0) > 0
          ? widget.existing!.midtermWithdrawnUgx.toString()
          : '');
  late bool hasCertifiedDisability =
      widget.existing?.hasCertifiedDisability ?? false;
  late DateTime? outOfEmploymentSince = widget.existing?.outOfEmploymentSince;
  late bool isPermanentlyEmigrating =
      widget.existing?.isPermanentlyEmigrating ?? false;
  late bool isExemptedEmployment =
      widget.existing?.isExemptedEmployment ?? false;
  late bool isInvalidityCertified =
      widget.existing?.isInvalidityCertified ?? false;
  late bool isSurvivorsClaimActive =
      widget.existing?.isSurvivorsClaimActive ?? false;
  late int pensionRetirementAge = widget.existing?.pensionRetirementAge ?? 55;

  late final location =
      TextEditingController(text: widget.existing?.location ?? '');
  late final notes =
      TextEditingController(text: widget.existing?.notes ?? '');
  late String category = _initialCategoryChoice();
  late String institution = _initialInstitutionChoice();
  late DateTime date = widget.existing?.valuedAt ?? DateTime.now();
  late RecordStatus status =
      widget.existing?.status ?? RecordStatus.userEntered;
  late InterestFrequency interestFrequency = widget.existing?.interestFrequency ??
      (widget.kind == AssetKind.socialSecurity
          ? InterestFrequency.annual
          : InterestFrequency.none);
  late final interestRate = TextEditingController(
      text: widget.existing == null || widget.existing!.interestRateBps == 0
          ? ''
          : (widget.existing!.interestRateBps / 100).toStringAsFixed(2));
  // Default to annual rate (% p.a.) for new entries so expected interest auto-computes across frequencies.
  late bool interestRateIsAnnual =
      widget.existing == null ? true : widget.existing!.interestRateIsAnnual;
  late String currency =
      widget.existing?.currency ?? widget.initialParentAsset?.currency ?? 'UGX';

  // Common institutional / heritage controllers
  late DateTime? acquiredAt = widget.existing?.acquiredAt;
  late final coOwners =
      TextEditingController(text: widget.existing?.coOwners ?? '');
  late String liquidity = _kLiquidityOptions.contains(widget.existing?.liquidity)
      ? widget.existing!.liquidity
      : (widget.existing == null && widget.kind == AssetKind.socialSecurity
          ? (widget.initialParentAsset?.kind == AssetKind.socialSecurity
              ? 'Liquid'
              : 'Locked-in')
          : '');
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

  late AttachmentRef? _providerLogo = widget.existing?.providerLogo;
  final List<AttachmentRef> _pendingLogos = [];
  bool _uploadingLogo = false;
  bool _saved = false;
  bool saving = false;

  String get _resolvedInstitutionPreview => institution == kOtherSentinel
      ? customInstitution.text.trim()
      : institution;

  Future<void> _pickProviderLogo() async {
    if (_uploadingLogo) return;
    setState(() => _uploadingLogo = true);
    try {
      final picker = ImagePicker();
      final appLock = AppLockScope.maybeOf(context);
      final picked = appLock != null
          ? await appLock.runWithExternalPicker(() => picker.pickImage(
                source: ImageSource.gallery,
                maxWidth: 512,
                maxHeight: 512,
                imageQuality: 88,
              ))
          : await picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 512,
              maxHeight: 512,
              imageQuality: 88,
            );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) return;
      final lower = picked.name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      final ref = await widget.store.writeAssetProviderLogo(
        assetId: widget.existing?.id ?? 'draft-${DateTime.now().millisecondsSinceEpoch}',
        bytes: bytes,
        filename: picked.name.isEmpty ? 'provider_logo.png' : picked.name,
        mimeType: mime,
      );
      _pendingLogos.add(ref);
      if (mounted) {
        setState(() => _providerLogo = ref);
        snack(context, 'Provider icon logo attached');
      }
    } catch (e) {
      if (mounted) snack(context, 'Could not load icon logo: $e');
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  String _suggestSubAccountLabel() {
    final parent = widget.initialParentAsset;
    if (parent == null) return '';
    final existingCount = subAccountsOf(parent, widget.store.state.assets).length;
    final nextNum = (existingCount + 1).toString().padLeft(3, '0');
    return 'SUB ACCOUNT $nextNum';
  }

  List<String> get _accountLabelChoices {
    final suggested = _suggestSubAccountLabel();
    return <String>{
      if (suggested.isNotEmpty) suggested,
      ...kAccountLabelPresets,
    }.toList();
  }

  bool _isCustomAccountLabel(String? v) {
    if (v == null || v.trim().isEmpty) return false;
    return !_accountLabelChoices.contains(v.trim());
  }

  String _initialAccountLabelChoice() {
    final raw =
        (widget.existing?.accountLabel ?? _suggestSubAccountLabel()).trim();
    if (raw.isEmpty) return '';
    return _accountLabelChoices.contains(raw) ? raw : kOtherSentinel;
  }

  String get _resolvedAccountLabel => accountLabelChoice == kOtherSentinel
      ? accountLabel.text.trim()
      : accountLabelChoice;

  void _syncShareCapitalFromShares() {
    final count =
        double.tryParse(shareCountCtrl.text.replaceAll(',', '').trim());
    final par = parseDecimalAmount(shareParValueCtrl.text);
    if (count != null && count > 0 && par != null && par > 0) {
      shareCapitalCtrl.text = (count * par).round().toString();
      _syncValueFromSaccoBreakdown();
    }
  }

  void _syncValueFromSaccoBreakdown() {
    final sav = parseDecimalAmount(savingsBalanceCtrl.text) ?? 0;
    final cap = parseDecimalAmount(shareCapitalCtrl.text) ?? 0;
    final ret = parseDecimalAmount(retainedInterestCtrl.text) ?? 0;
    final wel = parseDecimalAmount(welfareReserveCtrl.text) ?? 0;
    final total = sav + cap + ret + wel;
    if (total > 0) {
      amount.text = total.toString();
    }
  }

  void _syncValueFromUnits() {
    final u = double.tryParse(unitsCtrl.text.replaceAll(',', '').trim());
    final p = parseDecimalAmount(unitPriceCtrl.text);
    if (u != null && u > 0 && p != null && p > 0) {
      amount.text = (u * p).round().toString();
    }
  }

  /// Builds a live preview [WealthAsset] from the current form controllers so
  /// expected interest & dividend projections update as the user types.
  WealthAsset _draftForProjection() {
    final val = parseDecimalAmount(amount.text) ?? 0;
    final ownPct = double.tryParse(owned.text.replaceAll(',', '')) ?? 100;
    final rate = double.tryParse(interestRate.text.replaceAll(',', '')) ?? 0;
    final div = double.tryParse(dividendYieldCtrl.text.replaceAll(',', '')) ?? 0;
    return WealthAsset(
      id: widget.existing?.id ?? 'draft',
      name: name.text.trim(),
      kind: widget.kind,
      valueUgx: val,
      currency: currency,
      ownershipBps: (ownPct.clamp(0, 100) * 100).round(),
      valuedAt: date,
      interestFrequency: interestFrequency,
      interestRateBps: (rate.clamp(0, 100) * 100).round(),
      interestRateIsAnnual: interestRateIsAnnual,
      dividendYieldBps: (div.clamp(0, 1000) * 100).round(),
      savingsBalanceUgx: parseDecimalAmount(savingsBalanceCtrl.text),
      shareCapitalUgx: parseDecimalAmount(shareCapitalCtrl.text),
      retainedInterestUgx: parseDecimalAmount(retainedInterestCtrl.text),
      welfareReserveUgx: parseDecimalAmount(welfareReserveCtrl.text),
      rateDeclaredByBoard: rateDeclaredByBoard,
      rateDeclarationYear: rateDeclaredByBoard ? rateDeclarationYear : null,
      holderDateOfBirth: holderDateOfBirth,
      socialSecurityScheme: widget.kind == AssetKind.socialSecurity
          ? socialSecuritySchemeCode(socialSecurityScheme)
          : '',
      contributionStartDate: contributionStartDate,
      contributionMonths: int.tryParse(contributionMonthsCtrl.text.trim()),
      voluntaryBalanceUgx: parseDecimalAmount(voluntaryBalanceCtrl.text),
      smartlifeFixedBalanceUgx:
          parseDecimalAmount(smartlifeFixedBalanceCtrl.text),
      voluntaryLockInStartDate: voluntaryLockInStartDate,
      maturityDate: maturityDate,
      employeeContributionMonthlyUgx:
          parseDecimalAmount(employeeContribCtrl.text),
      employerContributionMonthlyUgx:
          parseDecimalAmount(employerContribCtrl.text),
      midtermWithdrawnUgx: parseDecimalAmount(midtermWithdrawnCtrl.text),
      hasCertifiedDisability: hasCertifiedDisability,
      outOfEmploymentSince: outOfEmploymentSince,
      isPermanentlyEmigrating: isPermanentlyEmigrating,
      isExemptedEmployment: isExemptedEmployment,
      isInvalidityCertified: isInvalidityCertified,
      isSurvivorsClaimActive: isSurvivorsClaimActive,
      pensionRetirementAge: pensionRetirementAge,
      acquiredAt: acquiredAt,
    );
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
    final existing =
        widget.existing?.institution ?? widget.initialParentAsset?.institution ?? '';
    if (existing.isEmpty) {
      if (widget.kind == AssetKind.socialSecurity) {
        return 'NSSF Uganda';
      }
      return '';
    }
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
      accountHolder,
      accountLabel,
      savingsBalanceCtrl,
      shareCapitalCtrl,
      shareCountCtrl,
      shareParValueCtrl,
      retainedInterestCtrl,
      welfareReserveCtrl,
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
      contributionMonthsCtrl,
      voluntaryBalanceCtrl,
      smartlifeFixedBalanceCtrl,
      employeeContribCtrl,
      employerContribCtrl,
      midtermWithdrawnCtrl,
    ]) {
      c.dispose();
    }
    if (!_saved && _pendingLogos.isNotEmpty) {
      for (final ref in _pendingLogos) {
        if (ref.relativePath != widget.existing?.providerLogo?.relativePath) {
          widget.store.attachments.delete(ref);
        }
      }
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
        widget.kind == AssetKind.savings ||
        widget.kind == AssetKind.socialSecurity;
    final showSaccoBreakdown = widget.kind == AssetKind.savings ||
        (widget.kind == AssetKind.investment &&
            (category.toLowerCase().contains('sacco') ||
                customCategory.text.toLowerCase().contains('sacco') ||
                widget.existing?.hasSaccoBreakdown == true));
    final parentCandidates = widget.store.state.assets
        .where((a) =>
            !a.archived &&
            a.id != widget.existing?.id &&
            !a.isSubAccount &&
            (a.kind == AssetKind.investment ||
                a.kind == AssetKind.savings ||
                a.kind == AssetKind.socialSecurity))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final projection = computeExpectedYield(_draftForProjection());
    final formTitle = widget.initialParentAsset != null
        ? 'Add sub-account'
        : (widget.existing == null
            ? 'Add ${assetTitle(widget.kind).toLowerCase()}'
            : 'Edit asset');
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
              message: widget.initialParentAsset != null
                  ? 'New sub-account managed under ${widget.initialParentAsset!.name}.'
                  : 'Capture account details, value, expected interest or dividends, and sub-account hierarchy.',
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
                  if (widget.initialParentAsset != null) ...[
                    SoftCard(
                      bordered: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      child: Row(children: [
                        const Icon(Icons.account_tree_outlined,
                            color: LG.goldDeep, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Under ${widget.initialParentAsset!.name}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: LG.navy,
                            ),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 16),
                  ],
              FormFieldBlock(
                title: widget.kind == AssetKind.socialSecurity
                    ? 'Social security / pension account name'
                    : (widget.kind == AssetKind.investment ||
                            widget.kind == AssetKind.savings
                        ? 'Portfolio / account name'
                        : 'Asset name'),
                required: true,
                help: widget.kind == AssetKind.socialSecurity
                    ? 'e.g. NSSF Uganda Mandatory Savings, NSSF Smartlife Flexi, or Employer Pension.'
                    : (widget.kind == AssetKind.investment ||
                            widget.kind == AssetKind.savings
                        ? 'The name of this fund, SACCO, or account (e.g. Sanlam Unit Trust, Stanbic SACCO, or Child Education Fund).'
                        : null),
                child: TextFormField(
                  controller: name,
                  decoration: InputDecoration(
                      hintText: widget.initialParentAsset != null
                          ? 'e.g. ${widget.initialParentAsset!.name} — Sub Account 001'
                          : (widget.kind == AssetKind.socialSecurity
                              ? 'e.g. NSSF Uganda Retirement Savings'
                              : 'e.g. Unit trust / SACCO / Rental house')),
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
                  onChanged: (v) => setState(() {
                    category = v ?? '';
                    if (widget.kind == AssetKind.socialSecurity &&
                        category.isNotEmpty &&
                        category != kOtherSentinel) {
                      socialSecurityScheme = parseSocialSecurityScheme(
                        '',
                        category: category,
                        institution: _resolvedInstitutionPreview,
                      );
                    }
                  }),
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
                        'Optional listed security code, share/unit count, unit price, expected dividend yield, risk profile, and bond/T-bill maturity.'),
                FormFieldBlock(
                  title: 'Instrument / security code (optional)',
                  help:
                      'Only needed for exchange-listed shares, Treasury bonds, or coded funds (e.g. MTNU, SBU, UG12G0907268). Your portfolio name belongs in "Portfolio / account name" above — leave blank for SACCOs or general funds.',
                  child: TextFormField(
                    controller: ticker,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        hintText: 'Optional — e.g. MTNU, SBU, UG12G0907268'),
                  ),
                ),
                ResponsiveFormRow(
                  first: FormFieldBlock(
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
                  second: FormFieldBlock(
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
                ResponsiveFormRow(
                  first: FormFieldBlock(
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
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  second: FormFieldBlock(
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
              if (widget.kind == AssetKind.socialSecurity) ...[
                const SectionTitle(
                  'Social security & withdrawal terms',
                  hint:
                      'Tracks NSSF Uganda statutory withdrawal rules (nssfug.org) and pension preservation so available amounts are never confused with restricted funds.',
                ),
                FormFieldBlock(
                  title: 'Scheme & statutory ruleset',
                  required: true,
                  child: LGSelectField<SocialSecurityScheme>(
                    value: socialSecurityScheme,
                    sheetTitle: 'Social security / pension scheme',
                    searchable: false,
                    options: SocialSecurityScheme.values
                        .map((s) => LGSelectOption<SocialSecurityScheme>(
                              value: s,
                              label: socialSecuritySchemeLabel(s),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        socialSecurityScheme = v;
                        if (v == SocialSecurityScheme.publicServicePension &&
                            pensionRetirementAge == 55) {
                          pensionRetirementAge = 60;
                        } else if (v == SocialSecurityScheme.nssfMandatory) {
                          pensionRetirementAge = 55;
                        }
                      });
                    },
                  ),
                ),
                _optionalDatePickerBlock(
                  title: 'Member date of birth (drives Age 40 / 45 / 50 / 55 rules)',
                  value: holderDateOfBirth,
                  firstDate: DateTime(1930),
                  lastDate: DateTime.now(),
                  onChanged: (d) => setState(() => holderDateOfBirth = d),
                ),
                if (socialSecurityScheme == SocialSecurityScheme.nssfSmartlife) ...[
                  _optionalDatePickerBlock(
                    title:
                        'Smartlife Flexi start date (12-mo penalty-free milestone)',
                    value: voluntaryLockInStartDate ?? contributionStartDate,
                    firstDate: DateTime(2015),
                    lastDate: DateTime.now(),
                    onChanged: (d) => setState(() {
                      voluntaryLockInStartDate = d;
                      contributionStartDate ??= d;
                    }),
                  ),
                ] else if (socialSecurityScheme ==
                    SocialSecurityScheme.nssfSmartlifeFixed) ...[
                  _optionalDatePickerBlock(
                    title: 'Smartlife Fixed start date',
                    value: voluntaryLockInStartDate ?? contributionStartDate,
                    firstDate: DateTime(2015),
                    lastDate: DateTime.now(),
                    onChanged: (d) => setState(() {
                      voluntaryLockInStartDate = d;
                      contributionStartDate ??= d;
                    }),
                  ),
                  _optionalDatePickerBlock(
                    title: 'Smartlife Fixed maturity date',
                    value: maturityDate,
                    firstDate: DateTime(2015),
                    lastDate: DateTime(2100),
                    onChanged: (d) => setState(() => maturityDate = d),
                  ),
                ] else ...[
                  _optionalDatePickerBlock(
                    title: 'First contribution date (tracks 10-yr / 120-mo rule)',
                    value: contributionStartDate,
                    firstDate: DateTime(1970),
                    lastDate: DateTime.now(),
                    onChanged: (d) => setState(() => contributionStartDate = d),
                  ),
                  ResponsiveFormRow(
                    first: FormFieldBlock(
                      title: 'Verified contribution months',
                      help:
                          'Optional exact count of months contributed from your NSSF statement (120 months = 10 years for Midterm Access). Overrides date estimate.',
                      child: TextFormField(
                        controller: contributionMonthsCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration:
                            const InputDecoration(hintText: 'e.g. 120'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    second: FormFieldBlock(
                      title: 'Midterm already withdrawn ($currency)',
                      help:
                          'Deducted from your 20% / 50% Midterm Access quota so previously drawn funds are not double-counted.',
                      child: TextFormField(
                        controller: midtermWithdrawnCtrl,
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
                  ResponsiveFormRow(
                    first: FormFieldBlock(
                      title: 'Monthly employee (5%) ($currency)',
                      child: TextFormField(
                        controller: employeeContribCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                    second: FormFieldBlock(
                      title: 'Monthly employer (10%) ($currency)',
                      child: TextFormField(
                        controller: employerContribCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                  ),
                  ResponsiveFormRow(
                    first: FormFieldBlock(
                      title: 'Smartlife Flexi portion ($currency)',
                      help:
                          'Voluntary Smartlife Flexi balance under your main NSSF account (Unit Trust style — withdrawable).',
                      child: TextFormField(
                        controller: voluntaryBalanceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    second: socialSecurityScheme ==
                            SocialSecurityScheme.nssfMandatory
                        ? FormFieldBlock(
                            title: 'Smartlife Fixed portion ($currency)',
                            help:
                                'Fixed-term Smartlife Fixed balance under your main NSSF account (Unit Trust style — withdrawable).',
                            child: TextFormField(
                              controller: smartlifeFixedBalanceCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[\d.,]')),
                              ],
                              decoration: const InputDecoration(hintText: '0'),
                              onChanged: (_) => setState(() {}),
                            ),
                          )
                        : FormFieldBlock(
                            title: 'Scheme retirement age',
                            child: LGSelectField<int>(
                              value: pensionRetirementAge,
                              sheetTitle: 'Scheme retirement age',
                              searchable: false,
                              options: const [50, 55, 60, 62, 65]
                                  .map((a) => LGSelectOption<int>(
                                      value: a, label: '$a years'))
                                  .toList(),
                              onChanged: (v) => setState(() =>
                                  pensionRetirementAge =
                                      v ?? pensionRetirementAge),
                            ),
                          ),
                  ),
                  if (socialSecurityScheme == SocialSecurityScheme.nssfMandatory)
                    ResponsiveFormRow(
                      first: _optionalDatePickerBlock(
                        title: 'Smartlife Flexi start date',
                        value: voluntaryLockInStartDate,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now(),
                        onChanged: (d) =>
                            setState(() => voluntaryLockInStartDate = d),
                      ),
                      second: _optionalDatePickerBlock(
                        title: 'Smartlife Fixed maturity',
                        value: maturityDate,
                        firstDate: DateTime(2015),
                        lastDate: DateTime(2100),
                        onChanged: (d) => setState(() => maturityDate = d),
                      ),
                    ),
                  LGCollapsibleSection(
                    title: 'Qualifying NSSF / pension access events',
                    subtitle:
                        'Disability (50% @ 40), Unemployment (12 mo @ 50), Emigration, Exempted Service, Invalidity',
                    icon: Icons.gavel_outlined,
                    initiallyExpanded: hasCertifiedDisability ||
                        outOfEmploymentSince != null ||
                        isPermanentlyEmigrating ||
                        isExemptedEmployment ||
                        isInvalidityCertified ||
                        isSurvivorsClaimActive,
                    children: [
                      _optionalDatePickerBlock(
                        title:
                            'Out of regular employment since (12 mo Age 50 Withdrawal · 3 mo Emigration)',
                        value: outOfEmploymentSince,
                        firstDate: DateTime(1990),
                        lastDate: DateTime.now(),
                        onChanged: (d) =>
                            setState(() => outOfEmploymentSince = d),
                      ),
                      SoftCard(
                        bordered: true,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        child: Column(children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Certified person with disability (NCPD Uganda)',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: LG.navy),
                            ),
                            subtitle: const Text(
                              'Unlocks 50% Midterm Access at Age 40+ with ≥ 10 years contributions',
                              style:
                                  TextStyle(fontSize: 11.5, color: LG.muted),
                            ),
                            value: hasCertifiedDisability,
                            onChanged: (v) =>
                                setState(() => hasCertifiedDisability = v),
                          ),
                          const Divider(height: 1),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Permanently emigrating from Uganda',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: LG.navy),
                            ),
                            subtitle: const Text(
                              'Emigration Grant (100% once ≥ 3 months out of employment)',
                              style:
                                  TextStyle(fontSize: 11.5, color: LG.muted),
                            ),
                            value: isPermanentlyEmigrating,
                            onChanged: (v) =>
                                setState(() => isPermanentlyEmigrating = v),
                          ),
                          const Divider(height: 1),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Transitioned to exempted employment',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: LG.navy),
                            ),
                            subtitle: const Text(
                              'UPDF, Police, Prisons, Civil Service, Govt Teaching, or approved scheme (100%)',
                              style:
                                  TextStyle(fontSize: 11.5, color: LG.muted),
                            ),
                            value: isExemptedEmployment,
                            onChanged: (v) =>
                                setState(() => isExemptedEmployment = v),
                          ),
                          const Divider(height: 1),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Invalidity certified by NSSF doctor',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: LG.navy),
                            ),
                            subtitle: const Text(
                              'Permanent incapacity causing loss of earning capacity (100%)',
                              style:
                                  TextStyle(fontSize: 11.5, color: LG.muted),
                            ),
                            value: isInvalidityCertified,
                            onChanged: (v) =>
                                setState(() => isInvalidityCertified = v),
                          ),
                          const Divider(height: 1),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              "Survivors' benefit claim active",
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: LG.navy),
                            ),
                            subtitle: const Text(
                              '100% payable to verified legal dependents (spouse, children, dependent parents)',
                              style:
                                  TextStyle(fontSize: 11.5, color: LG.muted),
                            ),
                            value: isSurvivorsClaimActive,
                            onChanged: (v) =>
                                setState(() => isSurvivorsClaimActive = v),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ],
                Builder(builder: (_) {
                  final draft = _draftForProjection();
                  if (draft.valueUgx <= 0) return const SizedBox.shrink();
                  final preview = evaluateSocialSecurityAccess(draft);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SoftCard(
                      bordered: true,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Icon(Icons.verified_user_outlined,
                                color: LG.navy, size: 17),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'LIVE ACCESS SPLIT · ${preview.activeRuleLabel.toUpperCase()}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: LG.navy,
                                ),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 8),
                          InfoLabel(
                            label: 'Available for withdrawal now',
                            value: LG.moneyIn(preview.availableUgx, currency),
                            valueColor: preview.availableUgx > 0
                                ? LG.positive
                                : LG.muted,
                          ),
                          InfoLabel(
                            label: 'Restricted / locked balance',
                            value: LG.moneyIn(preview.restrictedUgx, currency),
                            valueColor: preview.restrictedUgx > 0
                                ? LG.goldDeep
                                : LG.muted,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            preview.nextUnlockHeadline,
                            style: const TextStyle(
                                fontSize: 12, color: LG.muted, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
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
                LGSelectWithOtherField(
                  title: 'Institution or provider',
                  required: true,
                  help:
                      'Search national banks, unit trusts, insurers, and SACCOs, or choose "Other…" to add your own provider.',
                  selectedValue: institution,
                  options: _providerSelectOptions(institutions),
                  customController: customInstitution,
                  hint: 'Select bank, unit trust, insurer, or SACCO',
                  customTitle: 'New institution name',
                  customHint: 'Bank, SACCO, fund, insurer or other provider',
                  searchable: true,
                  onSelectedChanged: (v) => setState(() => institution = v),
                  onCustomChanged: (_) => setState(() {}),
                ),
                Builder(builder: (context) {
                  final inst = _resolvedInstitutionPreview;
                  final matched = ProviderBrandCatalog.match(
                    inst,
                    assetName: name.text.trim(),
                    category: category == kOtherSentinel
                        ? customCategory.text.trim()
                        : category,
                  );
                  final previewAsset = WealthAsset(
                    id: widget.existing?.id ?? 'preview',
                    name: name.text.trim(),
                    kind: widget.kind,
                    category: category == kOtherSentinel
                        ? customCategory.text.trim()
                        : category,
                    institution: inst,
                    valueUgx: 0,
                    valuedAt: date,
                    providerLogo: _providerLogo,
                  );
                  final statusText = _providerLogo != null
                      ? 'Custom icon uploaded (encrypted on device)'
                      : matched != null
                          ? 'Matched provider icon: ${matched.displayName}'
                          : 'Category icon (upload custom logo for other providers)';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: SoftCard(
                      color: LG.surfaceSubtle,
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          ProviderLogoAvatar(
                            asset: previewAsset,
                            store: widget.store,
                            size: 46,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Provider icon logo',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: LG.navy,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  statusText,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: LG.muted,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 36),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 6),
                                      ),
                                      onPressed: _uploadingLogo
                                          ? null
                                          : _pickProviderLogo,
                                      icon: _uploadingLogo
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2),
                                            )
                                          : const Icon(
                                              Icons.upload_file_outlined,
                                              size: 16),
                                      label: Text(_providerLogo == null
                                          ? 'Upload icon logo'
                                          : 'Change icon'),
                                    ),
                                    if (_providerLogo != null)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(0, 36),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 6),
                                          foregroundColor: LG.negative,
                                        ),
                                        onPressed: () =>
                                            setState(() => _providerLogo = null),
                                        child: const Text('Remove'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
              if (showAccountNumber) ...[
                const SectionTitle(
                  'Account & sub-account hierarchy',
                  hint:
                      'Record the account holder (e.g. STEPHEN OCAYA Main), sub-account code (SUB ACCOUNT 001), parent main account, and child age-limit graduation.',
                ),
                FormFieldBlock(
                  title: 'Account holder',
                  child: TextFormField(
                    controller: accountHolder,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                        hintText: 'e.g. STEPHEN OCAYA'),
                  ),
                ),
                LGSelectWithOtherField(
                  title: 'Account / sub-account role',
                  help:
                      'Pick Main, SUB ACCOUNT 001, Child / Education Sub-Account, or specify a custom label.',
                  selectedValue: accountLabelChoice,
                  options: _accountLabelChoices
                      .map((l) => LGSelectOption<String>(value: l, label: l))
                      .toList(),
                  customController: accountLabel,
                  hint: 'Select Main, SUB ACCOUNT 001…',
                  customTitle: 'Custom account label',
                  customHint: 'e.g. SUB ACCOUNT 004, Trust A',
                  allowClear: true,
                  searchable: false,
                  onSelectedChanged: (v) =>
                      setState(() => accountLabelChoice = v),
                ),
                FormFieldBlock(
                  title: 'Portfolio / member / account no.',
                  help:
                      'Reference held by the bank, fund manager, or SACCO. Stored encrypted on this device.',
                  child: TextFormField(
                    controller: accountNumber,
                    decoration: const InputDecoration(
                        hintText: 'e.g. CSD-12345 or SACCO Member #'),
                  ),
                ),
                if (parentCandidates.isNotEmpty)
                  FormFieldBlock(
                    title: 'Managed under (Main account)',
                    help:
                        'Link this as a sub-account managed by a Main account (e.g. STEPHEN OCAYA Main managing SUB ACCOUNT 001 or a child account).',
                    child: DropdownButtonFormField<String?>(
                      key: ValueKey('parent-$parentAssetId'),
                      initialValue: parentCandidates
                              .any((p) => p.id == parentAssetId)
                          ? parentAssetId
                          : null,
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None — Main / Independent account'),
                        ),
                        ...parentCandidates.map((p) => DropdownMenuItem<String?>(
                              value: p.id,
                              child: Text(
                                p.accountDisplayTag.isNotEmpty
                                    ? '${p.name} (${p.accountDisplayTag})'
                                    : p.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            )),
                      ],
                      onChanged: (v) => setState(() => parentAssetId = v),
                    ),
                  ),
                SoftCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Child / minor account',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: LG.navy),
                    ),
                    subtitle: const Text(
                      'Track age limit to graduate into their own independent account',
                      style: TextStyle(fontSize: 12, color: LG.muted),
                    ),
                    value: isChildAccount,
                    onChanged: (v) => setState(() => isChildAccount = v),
                  ),
                ),
                const SizedBox(height: 12),
                if (isChildAccount) ...[
                  _optionalDatePickerBlock(
                    title: 'Child date of birth',
                    value: holderDateOfBirth,
                    firstDate: DateTime(1990),
                    lastDate: DateTime.now(),
                    onChanged: (d) => setState(() => holderDateOfBirth = d),
                  ),
                  FormFieldBlock(
                    title: 'Graduation age limit (years)',
                    help:
                        'When the child reaches this age, LonyoGang alerts you to promote this sub-account into their own independent account.',
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('grad-age-$graduationAge'),
                      initialValue: const [16, 18, 21, 25].contains(graduationAge)
                          ? graduationAge
                          : 18,
                      isExpanded: true,
                      items: const [16, 18, 21, 25]
                          .map((age) => DropdownMenuItem(
                              value: age,
                              child: Text('$age years (move to own account)')))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => graduationAge = v ?? 18),
                    ),
                  ),
                  if (holderDateOfBirth != null) ...[
                    Builder(builder: (_) {
                      final draftChild = WealthAsset(
                        id: 'draft-child',
                        name: '',
                        kind: widget.kind,
                        valueUgx: 0,
                        valuedAt: date,
                        isChildAccount: true,
                        holderDateOfBirth: holderDateOfBirth,
                        graduationAge: graduationAge,
                      );
                      final ageNow = draftChild.holderAgeYears() ?? 0;
                      final gradDate = draftChild.graduationDate!;
                      final reached = ageNow >= graduationAge;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: SoftCard(
                          bordered: true,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          child: Row(children: [
                            Icon(
                              reached
                                  ? Icons.school_outlined
                                  : Icons.cake_outlined,
                              color: reached ? LG.goldDeep : LG.navy,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                reached
                                    ? 'Current age: $ageNow yrs — already reached age $graduationAge limit (eligible for independent account).'
                                    : 'Current age: $ageNow yrs · Graduates to own account on ${LG.date(gradDate)}.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: reached ? LG.goldDeep : LG.navy,
                                ),
                              ),
                            ),
                          ]),
                        ),
                      );
                    }),
                  ],
                ],
              ],
              if (showSaccoBreakdown) ...[
                const SectionTitle(
                  'SACCO / Savings vs Share Capital',
                  hint:
                      'Break cooperative & SACCO balances into Savings (earns interest) and Share Capital (earns dividends) so projected returns calculate separately.',
                ),
                ResponsiveFormRow(
                  first: FormFieldBlock(
                    title: 'Savings / deposits ($currency)',
                    help: 'Interest-bearing savings component.',
                    child: TextFormField(
                      controller: savingsBalanceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration: const InputDecoration(hintText: '0'),
                      onChanged: (_) =>
                          setState(_syncValueFromSaccoBreakdown),
                    ),
                  ),
                  second: FormFieldBlock(
                    title: 'Share capital ($currency)',
                    help:
                        'Equity share capital component (attracts annual dividends, not savings interest).',
                    child: TextFormField(
                      controller: shareCapitalCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration: const InputDecoration(hintText: '0'),
                      onChanged: (_) =>
                          setState(_syncValueFromSaccoBreakdown),
                    ),
                  ),
                ),
                ResponsiveFormRow(
                  first: FormFieldBlock(
                    title: 'No. of SACCO shares',
                    child: TextFormField(
                      controller: shareCountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration:
                          const InputDecoration(hintText: 'e.g. 200'),
                      onChanged: (_) =>
                          setState(_syncShareCapitalFromShares),
                    ),
                  ),
                  second: FormFieldBlock(
                    title: 'Par value / share ($currency)',
                    child: TextFormField(
                      controller: shareParValueCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration:
                          const InputDecoration(hintText: 'e.g. 20,000'),
                      onChanged: (_) =>
                          setState(_syncShareCapitalFromShares),
                    ),
                  ),
                ),
                ResponsiveFormRow(
                  first: FormFieldBlock(
                    title: 'Retained interest / dividends ($currency)',
                    help:
                        'Credited interest & dividends kept in the SACCO (not withdrawn). Included in Total SACCO worth.',
                    child: TextFormField(
                      controller: retainedInterestCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration: const InputDecoration(hintText: '0'),
                      onChanged: (_) =>
                          setState(_syncValueFromSaccoBreakdown),
                    ),
                  ),
                  second: FormFieldBlock(
                    title: 'Welfare / reserve ($currency)',
                    child: TextFormField(
                      controller: welfareReserveCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration: const InputDecoration(hintText: '0'),
                      onChanged: (_) =>
                          setState(_syncValueFromSaccoBreakdown),
                    ),
                  ),
                ),
                if (widget.kind == AssetKind.savings)
                  FormFieldBlock(
                    title: rateDeclaredByBoard
                        ? 'Board-declared dividend rate (% p.a.)'
                        : 'Share dividend rate (% p.a.)',
                    help:
                        'Declared annual dividend rate on Share Capital (not applied to savings).',
                    child: TextFormField(
                      controller: dividendYieldCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'[\d.,]')),
                      ],
                      decoration: const InputDecoration(hintText: 'e.g. 12'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                Builder(builder: (_) {
                  final sav = parseDecimalAmount(savingsBalanceCtrl.text) ?? 0;
                  final cap = parseDecimalAmount(shareCapitalCtrl.text) ?? 0;
                  final ret =
                      parseDecimalAmount(retainedInterestCtrl.text) ?? 0;
                  final wel = parseDecimalAmount(welfareReserveCtrl.text) ?? 0;
                  final total = sav + cap + ret + wel;
                  if (total <= 0) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SoftCard(
                      bordered: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      child: InfoLabel(
                        label: 'Total SACCO worth (auto-summed)',
                        value: LG.moneyIn(total, currency),
                        valueColor: LG.navy,
                      ),
                    ),
                  );
                }),
              ],
              if (widget.kind == AssetKind.investment ||
                  widget.kind == AssetKind.savings ||
                  widget.kind == AssetKind.socialSecurity) ...[
                const SectionTitle(
                  'Interest & return schedule',
                  hint:
                      'Enter the annual or declared interest rate (% p.a.) and payout frequency to auto-compute expected returns.',
                ),
                SoftCard(
                  bordered: true,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      widget.kind == AssetKind.socialSecurity
                          ? 'Annual interest declared by Minister / Trustees'
                          : 'Rates declared by Board (AGM / annual)',
                      style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: LG.navy),
                    ),
                    subtitle: Text(
                      widget.kind == AssetKind.socialSecurity
                          ? 'Mark NSSF / pension rate as annual declared interest (e.g. Minister of Finance)'
                          : 'Mark SACCO interest & dividend rates as Board-declared rates',
                      style: const TextStyle(fontSize: 11.5, color: LG.muted),
                    ),
                    value: rateDeclaredByBoard,
                    onChanged: (v) => setState(() {
                      rateDeclaredByBoard = v;
                      if (v && rateDeclarationYear == null) {
                        rateDeclarationYear = DateTime.now().year - 1;
                      }
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                if (rateDeclaredByBoard)
                  FormFieldBlock(
                    title: 'Board declaration financial year',
                    child: LGSelectField<int>(
                      value: rateDeclarationYear,
                      sheetTitle: 'Declaration year',
                      hint: 'Select financial year',
                      searchable: false,
                      options: [
                        for (var y = DateTime.now().year + 1;
                            y >= DateTime.now().year - 6;
                            y--)
                          LGSelectOption<int>(value: y, label: '$y'),
                      ],
                      onChanged: (v) =>
                          setState(() => rateDeclarationYear = v),
                    ),
                  ),
                FormFieldBlock(
                  title: 'Interest frequency',
                  help:
                      'How often the institution credits interest or coupons. Pick "Not interest-bearing" to hide interest projections.',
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
                if (interestFrequency != InterestFrequency.none) ...[
                  FormFieldBlock(
                    title: interestRateIsAnnual
                        ? (rateDeclaredByBoard
                            ? 'Board-declared interest rate (% p.a.)'
                            : 'Annual interest rate (% p.a.)')
                        : 'Rate per ${interestFrequencyLabel(interestFrequency).toLowerCase()} period (%)',
                    help: interestRateIsAnnual
                        ? 'Annual rate (e.g. 12 for 12% p.a.). LonyoGang automatically divides it by your chosen frequency to compute expected interest.'
                        : 'Per-period rate at the frequency selected above.',
                    child: TextFormField(
                      controller: interestRate,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                      ],
                      decoration: InputDecoration(
                          hintText: interestRateIsAnnual
                              ? 'e.g. 12.0'
                              : 'e.g. 0.9'),
                      onChanged: (_) => setState(() {}),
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
                  if (interestFrequency != InterestFrequency.annual)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: SoftCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 4),
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Rate entered is annual (% p.a.)',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: LG.navy),
                          ),
                          subtitle: const Text(
                            'Auto-compute per-period interest for the frequency selected',
                            style: TextStyle(fontSize: 11.5, color: LG.muted),
                          ),
                          value: interestRateIsAnnual,
                          onChanged: (v) =>
                              setState(() => interestRateIsAnnual = v),
                        ),
                      ),
                    ),
                ],
                if (projection.hasAnyProjection) ...[
                  SoftCard(
                    bordered: true,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(children: [
                          Icon(Icons.auto_graph_rounded,
                              color: LG.navy, size: 18),
                          SizedBox(width: 8),
                          Text(
                            'AUTO-COMPUTED EXPECTED RETURN',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                              color: LG.navy,
                            ),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        if (projection.periodInterestUgx > 0)
                          InfoLabel(
                            label:
                                'Expected interest (${interestFrequencyLabel(interestFrequency).toLowerCase()})',
                            value: LG.moneyIn(
                                projection.periodInterestUgx, currency),
                            valueColor: LG.positive,
                          ),
                        if (projection.annualInterestUgx > 0)
                          InfoLabel(
                            label: showSaccoBreakdown &&
                                    (parseDecimalAmount(
                                                savingsBalanceCtrl.text) ??
                                            0) >
                                        0
                                ? 'Expected annual interest (on Savings)'
                                : 'Expected annual interest',
                            value: LG.moneyIn(
                                projection.annualInterestUgx, currency),
                            valueColor: LG.navy,
                          ),
                        if (projection.annualDividendUgx > 0)
                          InfoLabel(
                            label: showSaccoBreakdown &&
                                    (parseDecimalAmount(
                                                shareCapitalCtrl.text) ??
                                            0) >
                                        0
                                ? 'Expected annual dividend (on Share Capital)'
                                : 'Expected annual dividend',
                            value: LG.moneyIn(
                                projection.annualDividendUgx, currency),
                            valueColor: LG.goldDeep,
                          ),
                        if (projection.annualInterestUgx > 0 &&
                            projection.annualDividendUgx > 0) ...[
                          const Divider(),
                          InfoLabel(
                            label: 'Total projected annual income',
                            value: LG.moneyIn(
                                projection.totalAnnualIncomeUgx, currency),
                            valueColor: LG.positive,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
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
              LGCollapsibleSection(
                title: 'Ownership, custody & insurance',
                subtitle: 'Optional acquisition date, liquidity, policy & co-owners',
                icon: Icons.verified_user_outlined,
                initiallyExpanded: acquiredAt != null ||
                    liquidity.isNotEmpty ||
                    insuredValue.text.isNotEmpty ||
                    insurancePolicyRef.text.isNotEmpty ||
                    coOwners.text.isNotEmpty ||
                    custodianContact.text.isNotEmpty,
                children: [
                  _optionalDatePickerBlock(
                    title: 'Acquisition / purchase date',
                    value: acquiredAt,
                    firstDate: DateTime(1950),
                    lastDate: DateTime.now(),
                    onChanged: (d) => setState(() => acquiredAt = d),
                  ),
                  ResponsiveFormRow(
                    first: FormFieldBlock(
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
                    second: FormFieldBlock(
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
                ],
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
          );
            },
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
          interestRateIsAnnual: interestRateIsAnnual,
          attachments: widget.existing?.attachments ?? const [],
          providerLogo: _providerLogo,
          accountHolder: accountHolder.text.trim(),
          accountLabel: _resolvedAccountLabel,
          parentAssetId: parentAssetId,
          isChildAccount: isChildAccount,
          holderDateOfBirth: (isChildAccount ||
                  widget.kind == AssetKind.socialSecurity)
              ? holderDateOfBirth
              : null,
          graduationAge: isChildAccount ? graduationAge : null,
          graduatedAt: widget.existing?.graduatedAt,
          savingsBalanceUgx: parseDecimalAmount(savingsBalanceCtrl.text),
          shareCapitalUgx: parseDecimalAmount(shareCapitalCtrl.text),
          shareCount: () {
            final c =
                double.tryParse(shareCountCtrl.text.replaceAll(',', '').trim());
            return c != null && c > 0 ? c : null;
          }(),
          shareParValueUgx: parseDecimalAmount(shareParValueCtrl.text),
          retainedInterestUgx: parseDecimalAmount(retainedInterestCtrl.text),
          welfareReserveUgx: parseDecimalAmount(welfareReserveCtrl.text),
          rateDeclaredByBoard: rateDeclaredByBoard,
          rateDeclarationYear: rateDeclaredByBoard ? rateDeclarationYear : null,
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
          depreciationRateBps: parsedDepBps,
          socialSecurityScheme: widget.kind == AssetKind.socialSecurity
              ? socialSecuritySchemeCode(socialSecurityScheme)
              : '',
          contributionStartDate: widget.kind == AssetKind.socialSecurity
              ? contributionStartDate
              : null,
          contributionMonths: widget.kind == AssetKind.socialSecurity
              ? int.tryParse(contributionMonthsCtrl.text.trim())
              : null,
          voluntaryBalanceUgx: widget.kind == AssetKind.socialSecurity
              ? parseDecimalAmount(voluntaryBalanceCtrl.text)
              : null,
          smartlifeFixedBalanceUgx: widget.kind == AssetKind.socialSecurity
              ? parseDecimalAmount(smartlifeFixedBalanceCtrl.text)
              : null,
          voluntaryLockInStartDate: widget.kind == AssetKind.socialSecurity
              ? voluntaryLockInStartDate
              : null,
          employeeContributionMonthlyUgx:
              widget.kind == AssetKind.socialSecurity
                  ? parseDecimalAmount(employeeContribCtrl.text)
                  : null,
          employerContributionMonthlyUgx:
              widget.kind == AssetKind.socialSecurity
                  ? parseDecimalAmount(employerContribCtrl.text)
                  : null,
          midtermWithdrawnUgx: widget.kind == AssetKind.socialSecurity
              ? parseDecimalAmount(midtermWithdrawnCtrl.text)
              : null,
          hasCertifiedDisability: widget.kind == AssetKind.socialSecurity &&
              hasCertifiedDisability,
          outOfEmploymentSince: widget.kind == AssetKind.socialSecurity
              ? outOfEmploymentSince
              : null,
          isPermanentlyEmigrating: widget.kind == AssetKind.socialSecurity &&
              isPermanentlyEmigrating,
          isExemptedEmployment: widget.kind == AssetKind.socialSecurity &&
              isExemptedEmployment,
          isInvalidityCertified: widget.kind == AssetKind.socialSecurity &&
              isInvalidityCertified,
          isSurvivorsClaimActive: widget.kind == AssetKind.socialSecurity &&
              isSurvivorsClaimActive,
          pensionRetirementAge: widget.kind == AssetKind.socialSecurity
              ? pensionRetirementAge
              : null);
      await widget.store.upsertAsset(a);
      _saved = true;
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
  late int? paymentDay = widget.existing?.paymentDayOfMonth;
  late String collateralChoice = _initialCollateralChoice();
  late final collateralCtrl = TextEditingController(
      text: _isCustomCollateral(widget.existing?.collateral)
          ? widget.existing!.collateral
          : '');
  late final coBorrowersCtrl =
      TextEditingController(text: widget.existing?.coBorrowers ?? '');
  late DateTime? startDate = widget.existing?.startDate;
  late String category = _initialCategoryChoice();
  late String lender = _initialLenderChoice();
  late String _liabilityCurrency = widget.existing?.currency ?? 'UGX';
  late String? propertyId = widget.existing?.propertyId;
  late DateTime? dueAt = widget.existing?.dueAt;
  bool _savingLiability = false;

  bool _isCustomCollateral(String? v) {
    if (v == null || v.trim().isEmpty) return false;
    return !kCollateralTypes.contains(v.trim());
  }

  String _initialCollateralChoice() {
    final v = widget.existing?.collateral.trim() ?? '';
    if (v.isEmpty) return '';
    return kCollateralTypes.contains(v) ? v : kOtherSentinel;
  }

  String get _resolvedCollateral => collateralChoice == kOtherSentinel
      ? collateralCtrl.text.trim()
      : collateralChoice;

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
    final formTitle =
        widget.existing == null ? 'Add liability' : 'Edit liability';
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
                  'Record what you owe — including mortgages, SACCO loans, bank loans, and credit balances.',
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
                  LGSelectWithOtherField(
                    title: 'Liability type',
                    required: true,
                    selectedValue: category,
                    options: kLiabilityTypes
                        .map((t) => LGSelectOption<String>(value: t, label: t))
                        .toList(),
                    customController: customCategory,
                    hint: 'Select liability type',
                    customTitle: 'Custom liability type',
                    customHint: 'Describe the liability type',
                    searchable: false,
                    onSelectedChanged: (v) => setState(() => category = v),
                  ),
                  LGSelectWithOtherField(
                    title: 'Lender',
                    required: true,
                    help:
                        'Search national banks, SACCOs, or lenders, or pick "Other…" to enter a custom lender.',
                    selectedValue: lender,
                    options: _providerSelectOptions(lenders),
                    customController: customLender,
                    hint: 'Select bank, SACCO, or lender',
                    customTitle: 'New lender name',
                    customHint: 'Bank, SACCO or individual',
                    searchable: true,
                    onSelectedChanged: (v) => setState(() => lender = v),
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
                  ResponsiveFormRow(
                    first: FormFieldBlock(
                      title: 'Currency',
                      child: LGSelectField<String>(
                        value: kCurrencyDirectory.containsKey(_liabilityCurrency)
                            ? _liabilityCurrency
                            : 'UGX',
                        sheetTitle: 'Currency',
                        searchable: true,
                        options: kCurrencyDirectory.entries
                            .map((e) => LGSelectOption<String>(
                                value: e.key,
                                label: e.key,
                                subtitle: e.value))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _liabilityCurrency = v ?? 'UGX'),
                      ),
                    ),
                    second: FormFieldBlock(
                      title: 'Outstanding balance ($_liabilityCurrency)',
                      required: true,
                      help:
                          'Current amount owed. Decimals are rounded to the nearest unit.',
                      child: TextFormField(
                        controller: amount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'[\d.,]')),
                        ],
                        decoration: const InputDecoration(hintText: '0'),
                        validator: requireDecimalAmount,
                      ),
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Link to property (optional)',
                    help:
                        'A linked mortgage is counted only once in net worth.',
                    child: LGSelectField<String>(
                      value: propertyId,
                      sheetTitle: 'Link to property',
                      hint: 'Not linked',
                      allowClear: true,
                      clearLabel: 'Not linked',
                      options: properties
                          .map((p) => LGSelectOption<String>(
                                value: p.id,
                                label: p.name,
                                subtitle: p.titleNumber.isNotEmpty
                                    ? 'Title # ${p.titleNumber}'
                                    : p.location,
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => propertyId = v),
                    ),
                  ),
                  FormFieldBlock(
                    title: 'Original principal ($_liabilityCurrency, optional)',
                    help:
                        'Initial borrowed amount, if tracked separately from current balance.',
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
                  LGCollapsibleSection(
                    title: 'Loan terms & security',
                    subtitle:
                        'Optional APR, monthly payment, due day, collateral & guarantors',
                    icon: Icons.gavel_outlined,
                    initiallyExpanded: aprCtrl.text.isNotEmpty ||
                        monthlyPaymentCtrl.text.isNotEmpty ||
                        paymentDay != null ||
                        startDate != null ||
                        dueAt != null ||
                        collateralChoice.isNotEmpty ||
                        coBorrowersCtrl.text.isNotEmpty,
                    children: [
                      ResponsiveFormRow(
                        first: FormFieldBlock(
                          title: 'Annual APR (%)',
                          child: TextFormField(
                            controller: aprCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[\d.,]')),
                            ],
                            decoration:
                                const InputDecoration(hintText: 'e.g. 18.5'),
                          ),
                        ),
                        second: FormFieldBlock(
                          title: 'Monthly payment',
                          child: TextFormField(
                            controller: monthlyPaymentCtrl,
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
                      ResponsiveFormRow(
                        first: FormFieldBlock(
                          title: 'Monthly due day',
                          child: LGSelectField<int>(
                            value: paymentDay,
                            sheetTitle: 'Monthly due day',
                            hint: 'Select day',
                            allowClear: true,
                            searchable: false,
                            options: [
                              ...kPaymentDays.map((d) => LGSelectOption<int>(
                                  value: d, label: paymentDayLabel(d))),
                              LGSelectOption<int>(
                                  value: 31, label: paymentDayLabel(31)),
                            ],
                            onChanged: (v) => setState(() => paymentDay = v),
                          ),
                        ),
                        second: FormFieldBlock(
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
                                  onTap: () =>
                                      setState(() => startDate = null),
                                  child: const Icon(Icons.close,
                                      size: 16, color: LG.muted),
                                ),
                            ]),
                          ),
                        ),
                      ),
                      LGSelectWithOtherField(
                        title: 'Collateral / pledged security',
                        selectedValue: collateralChoice,
                        options: kCollateralTypes
                            .map((c) =>
                                LGSelectOption<String>(value: c, label: c))
                            .toList(),
                        customController: collateralCtrl,
                        hint: 'Select collateral type',
                        customTitle: 'Custom collateral / security',
                        customHint:
                            'e.g. Land title Block 244, Logbook, Guarantor',
                        allowClear: true,
                        searchable: false,
                        onSelectedChanged: (v) =>
                            setState(() => collateralChoice = v),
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
                        help:
                            'Use less than 100% for a jointly held mortgage or loan.',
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
                              initialDate: dueAt ??
                                  DateTime.now().add(const Duration(days: 365)),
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
                                child: Text(dueAt == null
                                    ? 'No due date set'
                                    : LG.date(dueAt!))),
                            if (dueAt != null)
                              IconButton(
                                tooltip: 'Clear due date',
                                onPressed: () => setState(() => dueAt = null),
                                icon: const Icon(Icons.close,
                                    size: 18, color: LG.muted),
                              ),
                          ]),
                        ),
                      ),
                    ],
                  ),
                  FormFieldBlock(
                    title: 'Notes',
                    child: TextFormField(controller: note, maxLines: 3),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: _savingLiability
                        ? null
                        : () async {
                            if (!key.currentState!.validate()) return;
                            setState(() => _savingLiability = true);
                            try {
                              final resolvedCategory =
                                  category == kOtherSentinel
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
                                  : ((double.tryParse(aprCtrl.text
                                                  .replaceAll(',', '')) ??
                                              0) *
                                          100)
                                      .round()
                                      .clamp(0, 100000);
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
                                      : (parseDecimalAmount(principal.text) ??
                                          0),
                                  ownershipBps: ownerBps,
                                  propertyId: propertyId,
                                  asOf: DateTime.now(),
                                  dueAt: dueAt,
                                  notes: note.text.trim(),
                                  archived: widget.existing?.archived ?? false,
                                  interestRateBps: parsedAprBps,
                                  monthlyPaymentUgx: parseDecimalAmount(
                                      monthlyPaymentCtrl.text),
                                  paymentDayOfMonth: paymentDay,
                                  startDate: startDate,
                                  collateral: _resolvedCollateral,
                                  coBorrowers: coBorrowersCtrl.text.trim()));
                              if (context.mounted) Navigator.pop(context);
                            } finally {
                              if (mounted) {
                                setState(() => _savingLiability = false);
                              }
                            }
                          },
                    child: Text(
                        _savingLiability ? 'Saving…' : 'Save liability'),
                  ),
                  if (widget.existing != null)
                    TextButton(
                      onPressed: () => confirmArchive(
                          context,
                          () => widget.store
                              .archiveLiability(widget.existing!)),
                      child: const Text('Archive liability',
                          style: TextStyle(color: LG.negative)),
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
  bool _adjustAssetBalance = true;
  DateTime day=DateTime.now();

  bool get _supportsBalanceAdjustment =>
      assetId != null &&
      assetId!.isNotEmpty &&
      (kind == EventKind.interest ||
          kind == EventKind.dividend ||
          kind == EventKind.contribution ||
          kind == EventKind.withdrawal);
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

  @override Widget build(BuildContext context)=>Scaffold(
    appBar: AppBar(
      title: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              'Record transaction',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 4),
          InfoHint(
            title: 'Record transaction',
            message:
                'Post an immutable entry to your portfolio activity log. Optionally scan a receipt with on-device OCR to pre-fill details.',
            size: 17,
          ),
        ],
      ),
    ),
    body:SafeArea(child:Form(key:form,child:LayoutBuilder(builder:(context,constraints){
      final w = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : MediaQuery.sizeOf(context).width;
      final hPad = LGLayout.horizontalPadding(w);
      final maxW = LGLayout.maxContentWidth(w);
      final extra = maxW.isFinite && w > maxW ? (w - maxW) / 2 : 0.0;
      return ListView(padding:EdgeInsets.fromLTRB(hPad+extra,14,hPad+extra,24),children:[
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
          child: LGSelectField<EventKind>(
              value: kind,
              sheetTitle: 'Transaction type',
              searchable: false,
              options: EventKind.values
                  .where((x) => x != EventKind.reversal)
                  .map((x) => LGSelectOption<EventKind>(
                      value: x, label: eventKindLabel(x)))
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
              validator: (v) {
                final base = requireDecimalAmount(v);
                if (base != null) return base;
                if (kind == EventKind.withdrawal &&
                    _adjustAssetBalance &&
                    assetId != null) {
                  final linked = widget.store.state.assets
                      .where((a) => a.id == assetId && !a.archived)
                      .firstOrNull;
                  if (linked != null &&
                      linked.kind == AssetKind.socialSecurity) {
                    final access = evaluateSocialSecurityAccess(linked);
                    final parsed = parseDecimalAmount(v ?? '') ?? 0;
                    if (parsed > access.availableUgx) {
                      return 'Exceeds available balance (${LG.moneyIn(access.availableUgx, linked.currency)}). Restricted funds cannot be withdrawn until eligibility is met.';
                    }
                  }
                }
                return null;
              })),
      FormFieldBlock(
          title: 'Related asset (optional)',
          child: LGSelectField<String>(
              value: widget.store.state.assets
                      .any((a) => !a.archived && a.id == assetId)
                  ? assetId
                  : null,
              sheetTitle: 'Related asset',
              hint: 'Portfolio-level entry',
              allowClear: true,
              clearLabel: 'Portfolio-level entry',
              options: widget.store.state.assets
                  .where((x) => !x.archived)
                  .map((a) => LGSelectOption<String>(
                        value: a.id,
                        label: a.name,
                        subtitle: a.accountNumber.isNotEmpty
                            ? 'Portfolio # ${a.accountNumber}'
                            : a.institution,
                      ))
                  .toList(),
              onChanged: (v) => setState(() => assetId = v))),
      Builder(builder: (_) {
        if (kind != EventKind.withdrawal || assetId == null) {
          return const SizedBox.shrink();
        }
        final linked = widget.store.state.assets
            .where((a) => a.id == assetId && !a.archived)
            .firstOrNull;
        if (linked == null || linked.kind != AssetKind.socialSecurity) {
          return const SizedBox.shrink();
        }
        final access = evaluateSocialSecurityAccess(linked);
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: SoftCard(
            bordered: true,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(
                    access.availableUgx > 0
                        ? Icons.verified_user_outlined
                        : Icons.lock_outline_rounded,
                    color: access.availableUgx > 0 ? LG.navy : LG.negative,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'WITHDRAWAL ACCESS GUARD · ${access.activeRuleLabel.toUpperCase()}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: LG.navy,
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                InfoLabel(
                  label: 'Available to withdraw',
                  value: LG.moneyIn(access.availableUgx, linked.currency),
                  valueColor:
                      access.availableUgx > 0 ? LG.positive : LG.negative,
                ),
                InfoLabel(
                  label: 'Restricted (locked)',
                  value: LG.moneyIn(access.restrictedUgx, linked.currency),
                  valueColor: LG.goldDeep,
                ),
                const SizedBox(height: 4),
                Text(
                  access.nextUnlockHeadline,
                  style: const TextStyle(fontSize: 11.5, color: LG.muted),
                ),
              ],
            ),
          ),
        );
      }),
      if (_supportsBalanceAdjustment) ...[
        SoftCard(
          bordered: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              kind == EventKind.withdrawal
                  ? 'Deduct from linked asset balance'
                  : (kind == EventKind.contribution
                      ? 'Add to linked asset balance'
                      : 'Credit to asset balance (not withdrawn)'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: LG.navy,
              ),
            ),
            subtitle: Text(
              kind == EventKind.withdrawal
                  ? 'Reduces the linked account balance (retained interest first, then savings).'
                  : (kind == EventKind.contribution
                      ? 'Increases the linked account savings & total worth.'
                      : 'Adds retained interest / dividend to total SACCO or account worth unless withdrawn.'),
              style: const TextStyle(fontSize: 11.5, color: LG.muted),
            ),
            value: _adjustAssetBalance,
            onChanged: (v) => setState(() => _adjustAssetBalance = v),
          ),
        ),
        const SizedBox(height: 16),
      ],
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
              'When balance capitalization is turned off, this entry is logged in cashflow history without altering the asset balance.',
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
                        notes: notes.text,
                        adjustAssetBalance:
                            _supportsBalanceAdjustment && _adjustAssetBalance));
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
    ]);}))));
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
                                    borderRadius: BorderRadius.zero),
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
  String? _goalPreset;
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
  Widget build(BuildContext context) {
    final formTitle = widget.existing == null ? 'New wealth goal' : 'Edit goal';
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
                  'A target you want to reach, tracked against the amount you have already set aside.',
              size: 17,
            ),
          ],
        ),
      ),
      children: [
        Form(
          key: form,
          child: Column(children: [
            if (widget.existing == null)
              FormFieldBlock(
                title: 'Goal category (optional preset)',
                child: LGSelectField<String>(
                  value: _goalPreset,
                  sheetTitle: 'Goal category',
                  hint: 'Pick a common goal type',
                  allowClear: true,
                  searchable: false,
                  options: kGoalCategories
                      .map((g) => LGSelectOption<String>(value: g, label: g))
                      .toList(),
                  onChanged: (v) {
                    setState(() => _goalPreset = v);
                    if (v != null && name.text.trim().isEmpty) {
                      name.text = v;
                    }
                  },
                ),
              ),
            FormFieldBlock(
                title: 'Goal name',
                required: true,
                child: TextFormField(
                    controller: name,
                    decoration: const InputDecoration(
                        hintText: 'e.g. Land purchase, school fees'),
                    validator: (v) => v == null || v.trim().length < 2
                        ? 'Enter at least two characters'
                        : null)),
            FormFieldBlock(
                title: 'Target (UGX)',
                required: true,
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
          ]),
        ),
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
  late String relationChoice = _initialRelationChoice();
  late final customRelation = TextEditingController(
      text: _isCustomRelation(widget.existing?.relationship)
          ? widget.existing!.relationship
          : '');
  late final email =
      TextEditingController(text: widget.existing?.email ?? '');
  late final phone =
      TextEditingController(text: widget.existing?.phone ?? '');
  late final instructions =
      TextEditingController(text: widget.existing?.instructions ?? '');
  bool saving = false;

  bool _isCustomRelation(String? v) {
    if (v == null || v.trim().isEmpty) return false;
    return !kContactRelationships.contains(v.trim());
  }

  String _initialRelationChoice() {
    final v = widget.existing?.relationship.trim() ?? '';
    if (v.isEmpty) return '';
    return kContactRelationships.contains(v) ? v : kOtherSentinel;
  }

  @override
  void dispose() {
    name.dispose();
    customRelation.dispose();
    email.dispose();
    phone.dispose();
    instructions.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final resolvedRelation = relationChoice == kOtherSentinel
          ? customRelation.text.trim()
          : relationChoice;
      final contact = LegacyContact(
        id: widget.existing?.id ?? makeId(),
        name: name.text.trim(),
        relationship: resolvedRelation,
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
                  required: true,
                  child: TextFormField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null)),
              LGSelectWithOtherField(
                title: 'Relationship',
                required: true,
                selectedValue: relationChoice,
                options: kContactRelationships
                    .map((r) => LGSelectOption<String>(value: r, label: r))
                    .toList(),
                customController: customRelation,
                hint: 'Select relationship or role',
                customTitle: 'Custom relationship',
                customHint: 'e.g. Clan elder, Family trustee',
                customCapitalization: TextCapitalization.words,
                searchable: true,
                onSelectedChanged: (v) =>
                    setState(() => relationChoice = v),
              ),
              FormFieldBlock(
                  title: 'Email (optional)',
                  child: TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration:
                          const InputDecoration(hintText: 'them@example.com'),
                      validator: (v) {
                        final raw = (v ?? '').trim();
                        if (raw.isEmpty) return null;
                        return isLikelyEmail(raw)
                            ? null
                            : 'Enter a valid email address';
                      })),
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
  final formKey = GlobalKey<FormState>();
  final controller = TextEditingController(text: existing?.title ?? '');
  String? reminderType;
  DateTime due = existing?.dueAt ?? DateTime.now().add(const Duration(days: 7));
  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              4,
              22,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null ? 'New reminder' : 'Edit reminder',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    if (existing == null)
                      FormFieldBlock(
                        title: 'Reminder type (optional preset)',
                        child: LGSelectField<String>(
                          value: reminderType,
                          sheetTitle: 'Reminder type',
                          hint: 'Choose a common reminder type',
                          allowClear: true,
                          searchable: false,
                          options: kReminderTypes
                              .map((r) =>
                                  LGSelectOption<String>(value: r, label: r))
                              .toList(),
                          onChanged: (v) {
                            setSheet(() => reminderType = v);
                            if (v != null && controller.text.trim().isEmpty) {
                              controller.text = v;
                            }
                          },
                        ),
                      ),
                    FormFieldBlock(
                      title: 'Reminder title',
                      required: true,
                      child: TextFormField(
                        controller: controller,
                        decoration: const InputDecoration(
                          hintText: 'e.g. Renew motor insurance policy',
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                    ),
                    FormFieldBlock(
                      title: 'Due date',
                      required: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final preset in const [
                                (7, 'In 7 days'),
                                (30, 'In 30 days'),
                                (90, 'In 90 days'),
                              ])
                                LGFilterChip(
                                  label: preset.$2,
                                  selected: due
                                          .difference(DateTime.now())
                                          .inDays ==
                                      preset.$1,
                                  onTap: () => setSheet(() => due =
                                      DateTime.now()
                                          .add(Duration(days: preset.$1))),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SoftCard(
                            color: LG.surfaceSubtle,
                            onTap: () async {
                              final p = await showDatePicker(
                                context: ctx,
                                initialDate: due,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (p != null) setSheet(() => due = p);
                            },
                            child: Row(children: [
                              const Icon(Icons.calendar_today_outlined,
                                  color: LG.navy, size: 18),
                              const SizedBox(width: 10),
                              Text(
                                LG.date(due),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                              const Spacer(),
                              const Icon(Icons.chevron_right_rounded,
                                  color: LG.muted, size: 18),
                            ]),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    ElevatedButton(
                      onPressed: () async {
                        if (!formKey.currentState!.validate()) return;
                        await store.upsertReminder(ReminderRecord(
                          id: existing?.id ?? makeId(),
                          title: controller.text.trim(),
                          dueAt: due,
                          completed: existing?.completed ?? false,
                        ));
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Save reminder'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
      title:'Data, backup & sync',
      subtitle: hasOnline
          ? 'Encrypted on this device with optional end-to-end cloud sync.'
          : 'Your data stays encrypted on this device with portable JSON backups.',
      children:[
    const SectionTitle('Local data management'),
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
        const InfoLabel(label:'Version',value:'0.5.6'),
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
