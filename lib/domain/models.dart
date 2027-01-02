import 'dart:convert';
import 'dart:math';

/// Values are stored in integer UGX units: never binary floating-point currency.
/// Native-currency holdings require a separately implemented sourced FX policy.
enum AssetKind { investment, property, savings, socialSecurity, other }
enum RecordStatus { estimated, userEntered, verified, stale }
enum EventKind { contribution, withdrawal, dividend, interest, rent, expense, fee, tax, transfer, adjustment, reversal }
enum InterestFrequency { none, daily, weekly, monthly, quarterly, semiAnnual, annual }

/// Human-readable label for the UI + semantics.
String interestFrequencyLabel(InterestFrequency f) => switch (f) {
      InterestFrequency.none => 'Not interest-bearing',
      InterestFrequency.daily => 'Daily',
      InterestFrequency.weekly => 'Weekly',
      InterestFrequency.monthly => 'Monthly',
      InterestFrequency.quarterly => 'Quarterly',
      InterestFrequency.semiAnnual => 'Semi-annual',
      InterestFrequency.annual => 'Annual',
    };

typedef Json = Map<String, dynamic>;

int asInt(Object? value, [int fallback = 0]) => switch (value) {
      int v => v,
      num v => v.toInt(),
      String v => int.tryParse(v) ?? fallback,
      _ => fallback,
    };
String asString(Object? value, [String fallback = '']) => value is String ? value : fallback;
DateTime readDate(Object? v) => DateTime.tryParse(asString(v)) ?? DateTime(2020);

final Random _idRng = Random.secure();
int _idCounter = _idRng.nextInt(1 << 32);
// Ids must be globally unique inside a single install so sync reconciliation
// can treat an id as a key. Microsecond resolution plus a per-process
// random-seeded counter and a random tail gives enough entropy that two
// writes in the same microsecond can't collide.
String makeId() {
  _idCounter = (_idCounter + 1) & 0xffffffff;
  final tail = _idRng.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-'
      '${_idCounter.toRadixString(16)}-$tail';
}

class WealthAsset {
  final String id;
  final String name;
  final AssetKind kind;
  final String category;
  final int valueUgx;
  final String currency;
  final int ownershipBps; // 10,000 means 100 percent.
  final int costUgx;
  final String institution;
  final String accountNumber; // Portfolio / broker / SACCO reference.
  final String location;
  final RecordStatus status;
  final DateTime valuedAt;
  final String notes;
  final bool archived;
  // Interest posture. interestRateBps is the rate expressed in basis points
  // (10,000 = 100%). When [interestRateIsAnnual] is true (default for new
  // entries), interestRateBps is the annual rate (% p.a.) and expected
  // interest per period is auto-computed for [interestFrequency]. When false
  // (legacy entries), interestRateBps is the per-period rate at [interestFrequency].
  final InterestFrequency interestFrequency;
  final int interestRateBps;
  final bool interestRateIsAnnual;
  /// Optional custom provider / institution brand icon uploaded by the user
  /// (stored encrypted in [AttachmentStore]) when the provider is not in the
  /// built-in national brand catalog or the user prefers a custom emblem.
  final AttachmentRef? providerLogo;
  /// Account statements, title deeds, portfolio reports etc. Stored
  /// encrypted on this device the same way DocumentRecord attachments
  /// are.
  final List<AttachmentRef> attachments;

  // ── Account hierarchy, Sub-accounts & Child / Minor Graduation ───────────
  final String accountHolder; // e.g. "STEPHEN OCAYA"
  final String accountLabel; // e.g. "Main", "SUB ACCOUNT 001", "Junior Account"
  final String? parentAssetId; // Links a sub-account to its managing main account.
  final bool isChildAccount; // Managed child / minor sub-account.
  final DateTime? holderDateOfBirth; // Child / minor DOB for age-limit tracking.
  final int? graduationAge; // Age limit to promote child account (default 18).
  final DateTime? graduatedAt; // Date promoted from sub-account to independent account.

  // ── SACCO & Cooperative Savings vs Share Capital Breakdown ───────────────
  final int? savingsBalanceUgx; // Interest-bearing savings / deposits balance.
  final int? shareCapitalUgx; // Dividend-bearing share capital / equity shares.
  final double? shareCount; // Optional number of SACCO shares held.
  final int? shareParValueUgx; // Optional par value per SACCO share.
  final int? retainedInterestUgx; // Credited/retained interest & dividends (not withdrawn) included in SACCO worth.
  final int? welfareReserveUgx; // Optional welfare / benevolent / special deposit.
  final bool rateDeclaredByBoard; // True when interest/dividend rates are board-declared (e.g. SACCO AGM).
  final int? rateDeclarationYear; // Financial year for which the board declared the rate (e.g. 2025).

  // ── Common institutional / heritage attributes ───────────────────────────
  final DateTime? acquiredAt; // Purchase / acquisition date.
  final String coOwners; // Joint holders / co-owner names.
  final String liquidity; // Liquid, Semi-liquid, Illiquid, Locked-in.
  final String custodianContact; // Relationship manager, broker, advocate, caretaker.
  final int? insuredValueUgx; // Insured sum (property, vehicle, equipment, art).
  final String insurancePolicyRef; // Policy / certificate reference.

  // ── Investment-specific attributes ───────────────────────────────────────
  final String ticker; // Ticker / ISIN / Security code (e.g. MTNUG, UG0000001533, VOO).
  final double? units; // Shares / units / tokens held.
  final int? unitPriceUgx; // Current price per unit in [currency].
  final DateTime? maturityDate; // Bond / T-bill / Fixed deposit maturity date.
  final int dividendYieldBps; // Expected annual dividend / distribution yield in bps.
  final String riskProfile; // Low, Moderate, Growth, High.

  // ── Property / real-estate-specific attributes ───────────────────────────
  final String tenureType; // Freehold, Mailo, Leasehold, Customary, Condominium.
  final String titleNumber; // Certificate of Title / Block & Plot / LRV / FRV.
  final String landSize; // e.g. "0.25 acres", "50 decimals", "240 sqm".
  final String occupancyStatus; // Owner-occupied, Rented / tenanted, Vacant, Under development.
  final int? monthlyRentUgx; // Expected monthly rent in [currency].
  final String tenantName; // Current tenant or property manager.
  final DateTime? leaseExpiryDate; // Tenancy or leasehold expiry date.
  final int? annualPropertyTaxUgx; // Annual KCCA / municipal rates or ground rent.

  // ── Savings-specific attributes ──────────────────────────────────────────
  final String branchOrChannel; // Bank branch, SACCO branch, or mobile wallet.
  final int? minimumBalanceUgx; // Minimum required or locked balance.
  final bool isEmergencyFund; // Designated household emergency reserve.

  // ── Other-asset-specific attributes (Vehicles, Equipment, Collectibles, IP)
  final String serialOrRegNumber; // Plate number, VIN, chassis, serial, or trademark no.
  final String makeModelYear; // e.g. "Toyota Land Cruiser Prado 2019".
  final String condition; // New, Excellent, Good, Fair, Needs repair.
  final int depreciationRateBps; // Optional annual depreciation rate in bps.

  // ── Social Security & Pension attributes (NSSF Uganda, URBRA, Pensions) ──
  final String socialSecurityScheme; // 'nssf_mandatory', 'nssf_smartlife', 'occupational_pension', 'public_service_pension', 'private_retirement'
  final DateTime? contributionStartDate; // First contribution date (tracks 10-year / 120-month rule).
  final int? contributionMonths; // Verified number of monthly contributions (overrides date estimate).
  final int? voluntaryBalanceUgx; // Voluntary / NSSF Smartlife Flexi balance (Unit Trust style, withdrawable).
  final int? smartlifeFixedBalanceUgx; // NSSF Smartlife Fixed balance (Fixed-term Unit Trust style, withdrawable).
  final DateTime? voluntaryLockInStartDate; // Start date of Smartlife Flexi/Fixed term.
  final int? employeeContributionMonthlyUgx; // Monthly employee contribution (e.g. 5% NSSF).
  final int? employerContributionMonthlyUgx; // Monthly employer contribution (e.g. 10% NSSF).
  final int? midtermWithdrawnUgx; // Cumulative amount already withdrawn under NSSF Midterm Access.
  final bool hasCertifiedDisability; // Certified by National Council for Persons with Disabilities Uganda.
  final DateTime? outOfEmploymentSince; // Date left regular employment (12 mo Age 50 Withdrawal; 3 mo Emigration).
  final bool isPermanentlyEmigrating; // Permanently exiting Uganda (Emigration Grant).
  final bool isExemptedEmployment; // Joined UPDF, Police, Prisons, Civil Service, or approved exempt scheme.
  final bool isInvalidityCertified; // Permanent incapacity certified by NSSF-designated doctor.
  final bool isSurvivorsClaimActive; // Legal dependents claim active (Survivors' Benefit).
  final int? pensionRetirementAge; // Statutory/scheme retirement age (55 NSSF Uganda; 55/60 other pensions).

  const WealthAsset({
    required this.id,
    required this.name,
    required this.kind,
    this.category = '',
    required this.valueUgx,
    this.currency = 'UGX',
    this.ownershipBps = 10000,
    this.costUgx = 0,
    this.institution = '',
    this.accountNumber = '',
    this.location = '',
    this.status = RecordStatus.userEntered,
    required this.valuedAt,
    this.notes = '',
    this.archived = false,
    this.interestFrequency = InterestFrequency.none,
    this.interestRateBps = 0,
    this.interestRateIsAnnual = false,
    this.providerLogo,
    this.attachments = const [],
    this.accountHolder = '',
    this.accountLabel = '',
    this.parentAssetId,
    this.isChildAccount = false,
    this.holderDateOfBirth,
    this.graduationAge,
    this.graduatedAt,
    this.savingsBalanceUgx,
    this.shareCapitalUgx,
    this.shareCount,
    this.shareParValueUgx,
    this.retainedInterestUgx,
    this.welfareReserveUgx,
    this.rateDeclaredByBoard = false,
    this.rateDeclarationYear,
    this.acquiredAt,
    this.coOwners = '',
    this.liquidity = '',
    this.custodianContact = '',
    this.insuredValueUgx,
    this.insurancePolicyRef = '',
    this.ticker = '',
    this.units,
    this.unitPriceUgx,
    this.maturityDate,
    this.dividendYieldBps = 0,
    this.riskProfile = '',
    this.tenureType = '',
    this.titleNumber = '',
    this.landSize = '',
    this.occupancyStatus = '',
    this.monthlyRentUgx,
    this.tenantName = '',
    this.leaseExpiryDate,
    this.annualPropertyTaxUgx,
    this.branchOrChannel = '',
    this.minimumBalanceUgx,
    this.isEmergencyFund = false,
    this.serialOrRegNumber = '',
    this.makeModelYear = '',
    this.condition = '',
    this.depreciationRateBps = 0,
    this.socialSecurityScheme = '',
    this.contributionStartDate,
    this.contributionMonths,
    this.voluntaryBalanceUgx,
    this.smartlifeFixedBalanceUgx,
    this.voluntaryLockInStartDate,
    this.employeeContributionMonthlyUgx,
    this.employerContributionMonthlyUgx,
    this.midtermWithdrawnUgx,
    this.hasCertifiedDisability = false,
    this.outOfEmploymentSince,
    this.isPermanentlyEmigrating = false,
    this.isExemptedEmployment = false,
    this.isInvalidityCertified = false,
    this.isSurvivorsClaimActive = false,
    this.pensionRetirementAge,
  });

  int get attributableUgx => (valueUgx * ownershipBps) ~/ 10000;

  /// Unrealized gain or loss when acquisition cost is recorded.
  int? get unrealizedGainUgx => costUgx > 0 ? valueUgx - costUgx : null;

  double? get unrealizedGainPct =>
      costUgx > 0 ? ((valueUgx - costUgx) / costUgx) * 100 : null;

  /// Annualized gross rental yield (%) for income-producing properties.
  double? get grossRentalYieldPct =>
      (monthlyRentUgx != null && monthlyRentUgx! > 0 && valueUgx > 0)
          ? ((monthlyRentUgx! * 12) / valueUgx) * 100
          : null;

  /// Best concise identifier for register tables & exports (ticker, title no.,
  /// reg/serial no., or account reference).
  String get primaryIdentifier {
    if (ticker.trim().isNotEmpty) return ticker.trim();
    if (titleNumber.trim().isNotEmpty) return titleNumber.trim();
    if (serialOrRegNumber.trim().isNotEmpty) return serialOrRegNumber.trim();
    return accountNumber.trim();
  }

  /// True when this asset is managed as a sub-account under a parent/main account.
  bool get isSubAccount =>
      parentAssetId != null && parentAssetId!.trim().isNotEmpty;

  /// True when a SACCO / cooperative Savings vs Share Capital breakdown is set.
  bool get hasSaccoBreakdown =>
      (savingsBalanceUgx ?? 0) > 0 ||
      (shareCapitalUgx ?? 0) > 0 ||
      (retainedInterestUgx ?? 0) > 0 ||
      (welfareReserveUgx ?? 0) > 0;

  /// Combined SACCO worth across Savings + Share Capital + Retained Interest/Dividends + Welfare.
  int get saccoTotalWorthUgx =>
      (savingsBalanceUgx ?? 0) +
      (shareCapitalUgx ?? 0) +
      (retainedInterestUgx ?? 0) +
      (welfareReserveUgx ?? 0);

  /// Formatted account identity label (e.g. "STEPHEN OCAYA · SUB ACCOUNT 001").
  String get accountDisplayTag {
    final parts = <String>[
      if (accountHolder.trim().isNotEmpty) accountHolder.trim(),
      if (accountLabel.trim().isNotEmpty) accountLabel.trim(),
    ];
    return parts.join(' · ');
  }

  /// Target graduation age limit for a child account (defaults to 18).
  int get effectiveGraduationAge => graduationAge ?? 18;

  /// Completed years of age of the account holder as of [now].
  int? holderAgeYears([DateTime? now]) {
    final dob = holderDateOfBirth;
    if (dob == null) return null;
    final ref = now ?? DateTime.now();
    var age = ref.year - dob.year;
    if (ref.month < dob.month ||
        (ref.month == dob.month && ref.day < dob.day)) {
      age -= 1;
    }
    return age < 0 ? 0 : age;
  }

  /// Exact date on which the child holder reaches [effectiveGraduationAge].
  DateTime? get graduationDate {
    final dob = holderDateOfBirth;
    if (dob == null) return null;
    return DateTime(dob.year + effectiveGraduationAge, dob.month, dob.day);
  }

  /// True when a managed child sub-account has reached or exceeded its age limit
  /// and should be promoted into its own independent account.
  bool isDueForGraduation([DateTime? now]) {
    if (!isChildAccount || !isSubAccount || holderDateOfBirth == null) {
      return false;
    }
    final age = holderAgeYears(now);
    return age != null && age >= effectiveGraduationAge;
  }

  /// True when a managed child sub-account is within [withinDays] of its
  /// graduation birthday (default 90 days) and not yet past it.
  bool isApproachingGraduation([DateTime? now, int withinDays = 90]) {
    if (!isChildAccount || !isSubAccount || graduationDate == null) {
      return false;
    }
    final ref = now ?? DateTime.now();
    final g = graduationDate!;
    if (!g.isAfter(ref)) return false;
    return g.difference(ref).inDays <= withinDays;
  }

  /// Number of interest-crediting periods per year for [interestFrequency].
  static int periodsPerYearFor(InterestFrequency f) => switch (f) {
        InterestFrequency.daily => 365,
        InterestFrequency.weekly => 52,
        InterestFrequency.monthly => 12,
        InterestFrequency.quarterly => 4,
        InterestFrequency.semiAnnual => 2,
        InterestFrequency.annual => 1,
        InterestFrequency.none => 0,
      };

  /// Principal base that earns interest (for SACCOs with breakdown, Savings
  /// plus any unwithdrawn retained interest earn interest while Share Capital
  /// earns board-declared dividends).
  int get interestBearingPrincipalUgx {
    if (hasSaccoBreakdown &&
        ((savingsBalanceUgx ?? 0) > 0 || (retainedInterestUgx ?? 0) > 0)) {
      final base = (savingsBalanceUgx ?? 0) + (retainedInterestUgx ?? 0);
      return (base * ownershipBps) ~/ 10000;
    }
    return attributableUgx;
  }

  /// Principal base that earns dividends (for SACCOs with breakdown, Share
  /// Capital earns dividends; for regular investments, full attributable value).
  int get dividendBearingPrincipalUgx {
    if (hasSaccoBreakdown && (shareCapitalUgx ?? 0) > 0) {
      return ((shareCapitalUgx!) * ownershipBps) ~/ 10000;
    }
    return attributableUgx;
  }

  /// Projected interest for one period at the stored frequency. When
  /// [interestRateIsAnnual] is true, divides the annual interest rate across
  /// the configured frequency automatically.
  int get projectedPeriodInterestUgx {
    if (interestRateBps <= 0 || interestFrequency == InterestFrequency.none) {
      return 0;
    }
    final principal = interestBearingPrincipalUgx;
    if (!interestRateIsAnnual) {
      return (principal * interestRateBps) ~/ 10000;
    }
    final periods = periodsPerYearFor(interestFrequency);
    if (periods <= 0) return 0;
    return ((principal * interestRateBps) / (10000 * periods)).round();
  }

  /// Projected annual interest (simple annualized across frequency).
  int get projectedAnnualInterestUgx {
    if (interestRateBps <= 0 || interestFrequency == InterestFrequency.none) {
      return 0;
    }
    final principal = interestBearingPrincipalUgx;
    if (interestRateIsAnnual) {
      return (principal * interestRateBps) ~/ 10000;
    }
    final periods = periodsPerYearFor(interestFrequency);
    return ((principal * interestRateBps * periods) / 10000).round();
  }

  /// Projected annual dividend (applied to Share Capital for SACCOs or full
  /// attributable value for dividend-paying investments).
  int get projectedAnnualDividendUgx {
    if (dividendYieldBps <= 0) return 0;
    return (dividendBearingPrincipalUgx * dividendYieldBps) ~/ 10000;
  }

  /// Combined expected annual passive income (interest + dividends).
  int get projectedAnnualIncomeUgx =>
      projectedAnnualInterestUgx + projectedAnnualDividendUgx;

  Json toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'category': category,
        'valueUgx': valueUgx,
        if (currency != 'UGX') 'currency': currency,
        'ownershipBps': ownershipBps,
        'costUgx': costUgx,
        'institution': institution,
        'accountNumber': accountNumber,
        'location': location,
        'status': status.name,
        'valuedAt': valuedAt.toIso8601String(),
        'notes': notes,
        'archived': archived,
        'interestFrequency': interestFrequency.name,
        'interestRateBps': interestRateBps,
        if (interestRateIsAnnual) 'interestRateIsAnnual': true,
        if (providerLogo != null) 'providerLogo': providerLogo!.toJson(),
        'attachments': attachments.map((a) => a.toJson()).toList(),
        if (accountHolder.isNotEmpty) 'accountHolder': accountHolder,
        if (accountLabel.isNotEmpty) 'accountLabel': accountLabel,
        if (parentAssetId != null && parentAssetId!.isNotEmpty)
          'parentAssetId': parentAssetId,
        if (isChildAccount) 'isChildAccount': true,
        if (holderDateOfBirth != null)
          'holderDateOfBirth': holderDateOfBirth!.toIso8601String(),
        if (graduationAge != null) 'graduationAge': graduationAge,
        if (graduatedAt != null)
          'graduatedAt': graduatedAt!.toIso8601String(),
        if (savingsBalanceUgx != null && savingsBalanceUgx! > 0)
          'savingsBalanceUgx': savingsBalanceUgx,
        if (shareCapitalUgx != null && shareCapitalUgx! > 0)
          'shareCapitalUgx': shareCapitalUgx,
        if (shareCount != null && shareCount! > 0) 'shareCount': shareCount,
        if (shareParValueUgx != null && shareParValueUgx! > 0)
          'shareParValueUgx': shareParValueUgx,
        if (retainedInterestUgx != null && retainedInterestUgx! > 0)
          'retainedInterestUgx': retainedInterestUgx,
        if (welfareReserveUgx != null && welfareReserveUgx! > 0)
          'welfareReserveUgx': welfareReserveUgx,
        if (rateDeclaredByBoard) 'rateDeclaredByBoard': true,
        if (rateDeclarationYear != null)
          'rateDeclarationYear': rateDeclarationYear,
        if (acquiredAt != null) 'acquiredAt': acquiredAt!.toIso8601String(),
        if (coOwners.isNotEmpty) 'coOwners': coOwners,
        if (liquidity.isNotEmpty) 'liquidity': liquidity,
        if (custodianContact.isNotEmpty) 'custodianContact': custodianContact,
        if (insuredValueUgx != null && insuredValueUgx! > 0)
          'insuredValueUgx': insuredValueUgx,
        if (insurancePolicyRef.isNotEmpty)
          'insurancePolicyRef': insurancePolicyRef,
        if (ticker.isNotEmpty) 'ticker': ticker,
        if (units != null) 'units': units,
        if (unitPriceUgx != null) 'unitPriceUgx': unitPriceUgx,
        if (maturityDate != null)
          'maturityDate': maturityDate!.toIso8601String(),
        if (dividendYieldBps > 0) 'dividendYieldBps': dividendYieldBps,
        if (riskProfile.isNotEmpty) 'riskProfile': riskProfile,
        if (tenureType.isNotEmpty) 'tenureType': tenureType,
        if (titleNumber.isNotEmpty) 'titleNumber': titleNumber,
        if (landSize.isNotEmpty) 'landSize': landSize,
        if (occupancyStatus.isNotEmpty) 'occupancyStatus': occupancyStatus,
        if (monthlyRentUgx != null && monthlyRentUgx! > 0)
          'monthlyRentUgx': monthlyRentUgx,
        if (tenantName.isNotEmpty) 'tenantName': tenantName,
        if (leaseExpiryDate != null)
          'leaseExpiryDate': leaseExpiryDate!.toIso8601String(),
        if (annualPropertyTaxUgx != null && annualPropertyTaxUgx! > 0)
          'annualPropertyTaxUgx': annualPropertyTaxUgx,
        if (branchOrChannel.isNotEmpty) 'branchOrChannel': branchOrChannel,
        if (minimumBalanceUgx != null && minimumBalanceUgx! > 0)
          'minimumBalanceUgx': minimumBalanceUgx,
        if (isEmergencyFund) 'isEmergencyFund': true,
        if (serialOrRegNumber.isNotEmpty)
          'serialOrRegNumber': serialOrRegNumber,
        if (makeModelYear.isNotEmpty) 'makeModelYear': makeModelYear,
        if (condition.isNotEmpty) 'condition': condition,
        if (depreciationRateBps > 0) 'depreciationRateBps': depreciationRateBps,
        if (socialSecurityScheme.isNotEmpty)
          'socialSecurityScheme': socialSecurityScheme,
        if (contributionStartDate != null)
          'contributionStartDate': contributionStartDate!.toIso8601String(),
        if (contributionMonths != null && contributionMonths! > 0)
          'contributionMonths': contributionMonths,
        if (voluntaryBalanceUgx != null && voluntaryBalanceUgx! > 0)
          'voluntaryBalanceUgx': voluntaryBalanceUgx,
        if (smartlifeFixedBalanceUgx != null && smartlifeFixedBalanceUgx! > 0)
          'smartlifeFixedBalanceUgx': smartlifeFixedBalanceUgx,
        if (voluntaryLockInStartDate != null)
          'voluntaryLockInStartDate':
              voluntaryLockInStartDate!.toIso8601String(),
        if (employeeContributionMonthlyUgx != null &&
            employeeContributionMonthlyUgx! > 0)
          'employeeContributionMonthlyUgx': employeeContributionMonthlyUgx,
        if (employerContributionMonthlyUgx != null &&
            employerContributionMonthlyUgx! > 0)
          'employerContributionMonthlyUgx': employerContributionMonthlyUgx,
        if (midtermWithdrawnUgx != null && midtermWithdrawnUgx! > 0)
          'midtermWithdrawnUgx': midtermWithdrawnUgx,
        if (hasCertifiedDisability) 'hasCertifiedDisability': true,
        if (outOfEmploymentSince != null)
          'outOfEmploymentSince': outOfEmploymentSince!.toIso8601String(),
        if (isPermanentlyEmigrating) 'isPermanentlyEmigrating': true,
        if (isExemptedEmployment) 'isExemptedEmployment': true,
        if (isInvalidityCertified) 'isInvalidityCertified': true,
        if (isSurvivorsClaimActive) 'isSurvivorsClaimActive': true,
        if (pensionRetirementAge != null)
          'pensionRetirementAge': pensionRetirementAge,
      };

  factory WealthAsset.fromJson(Json j) => WealthAsset(
        id: asString(j['id']),
        name: asString(j['name']),
        kind: AssetKind.values
            .firstWhere((x) => x.name == j['kind'], orElse: () => AssetKind.other),
        category: asString(j['category']),
        valueUgx: asInt(j['valueUgx']),
        currency: asString(j['currency'], 'UGX').toUpperCase(),
        ownershipBps: asInt(j['ownershipBps'], 10000).clamp(0, 10000).toInt(),
        costUgx: asInt(j['costUgx']),
        institution: asString(j['institution']),
        accountNumber: asString(j['accountNumber']),
        location: asString(j['location']),
        status: RecordStatus.values.firstWhere(
            (x) => x.name == j['status'],
            orElse: () => RecordStatus.userEntered),
        valuedAt: readDate(j['valuedAt']),
        notes: asString(j['notes']),
        archived: j['archived'] == true,
        interestFrequency: InterestFrequency.values.firstWhere(
            (x) => x.name == j['interestFrequency'],
            orElse: () => InterestFrequency.none),
        interestRateBps: asInt(j['interestRateBps']),
        interestRateIsAnnual: j['interestRateIsAnnual'] == true,
        providerLogo: j['providerLogo'] is Map
            ? AttachmentRef.fromJson(
                Map<String, dynamic>.from(j['providerLogo'] as Map))
            : null,
        attachments: (j['attachments'] as List<dynamic>? ?? const [])
            .map((e) => AttachmentRef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        accountHolder: asString(j['accountHolder']),
        accountLabel: asString(j['accountLabel']),
        parentAssetId: (j['parentAssetId'] as String?)?.trim().isEmpty == true
            ? null
            : j['parentAssetId'] as String?,
        isChildAccount: j['isChildAccount'] == true,
        holderDateOfBirth: j['holderDateOfBirth'] == null
            ? null
            : readDate(j['holderDateOfBirth']),
        graduationAge:
            j['graduationAge'] == null ? null : asInt(j['graduationAge']),
        graduatedAt:
            j['graduatedAt'] == null ? null : readDate(j['graduatedAt']),
        savingsBalanceUgx: j['savingsBalanceUgx'] == null
            ? null
            : asInt(j['savingsBalanceUgx']),
        shareCapitalUgx:
            j['shareCapitalUgx'] == null ? null : asInt(j['shareCapitalUgx']),
        shareCount: j['shareCount'] is num
            ? (j['shareCount'] as num).toDouble()
            : double.tryParse(j['shareCount']?.toString() ?? ''),
        shareParValueUgx: j['shareParValueUgx'] == null
            ? null
            : asInt(j['shareParValueUgx']),
        retainedInterestUgx: j['retainedInterestUgx'] == null
            ? null
            : asInt(j['retainedInterestUgx']),
        welfareReserveUgx: j['welfareReserveUgx'] == null
            ? null
            : asInt(j['welfareReserveUgx']),
        rateDeclaredByBoard: j['rateDeclaredByBoard'] == true,
        rateDeclarationYear: j['rateDeclarationYear'] == null
            ? null
            : asInt(j['rateDeclarationYear']),
        acquiredAt: j['acquiredAt'] == null ? null : readDate(j['acquiredAt']),
        coOwners: asString(j['coOwners']),
        liquidity: asString(j['liquidity']),
        custodianContact: asString(j['custodianContact']),
        insuredValueUgx:
            j['insuredValueUgx'] == null ? null : asInt(j['insuredValueUgx']),
        insurancePolicyRef: asString(j['insurancePolicyRef']),
        ticker: asString(j['ticker']),
        units: j['units'] is num
            ? (j['units'] as num).toDouble()
            : double.tryParse(j['units']?.toString() ?? ''),
        unitPriceUgx:
            j['unitPriceUgx'] == null ? null : asInt(j['unitPriceUgx']),
        maturityDate:
            j['maturityDate'] == null ? null : readDate(j['maturityDate']),
        dividendYieldBps: asInt(j['dividendYieldBps']),
        riskProfile: asString(j['riskProfile']),
        tenureType: asString(j['tenureType']),
        titleNumber: asString(j['titleNumber']),
        landSize: asString(j['landSize']),
        occupancyStatus: asString(j['occupancyStatus']),
        monthlyRentUgx:
            j['monthlyRentUgx'] == null ? null : asInt(j['monthlyRentUgx']),
        tenantName: asString(j['tenantName']),
        leaseExpiryDate: j['leaseExpiryDate'] == null
            ? null
            : readDate(j['leaseExpiryDate']),
        annualPropertyTaxUgx: j['annualPropertyTaxUgx'] == null
            ? null
            : asInt(j['annualPropertyTaxUgx']),
        branchOrChannel: asString(j['branchOrChannel']),
        minimumBalanceUgx: j['minimumBalanceUgx'] == null
            ? null
            : asInt(j['minimumBalanceUgx']),
        isEmergencyFund: j['isEmergencyFund'] == true,
        serialOrRegNumber: asString(j['serialOrRegNumber']),
        makeModelYear: asString(j['makeModelYear']),
        condition: asString(j['condition']),
        depreciationRateBps: asInt(j['depreciationRateBps']),
        socialSecurityScheme: asString(j['socialSecurityScheme']),
        contributionStartDate: j['contributionStartDate'] == null
            ? null
            : readDate(j['contributionStartDate']),
        contributionMonths: j['contributionMonths'] == null
            ? null
            : asInt(j['contributionMonths']),
        voluntaryBalanceUgx: j['voluntaryBalanceUgx'] == null
            ? null
            : asInt(j['voluntaryBalanceUgx']),
        smartlifeFixedBalanceUgx: j['smartlifeFixedBalanceUgx'] == null
            ? null
            : asInt(j['smartlifeFixedBalanceUgx']),
        voluntaryLockInStartDate: j['voluntaryLockInStartDate'] == null
            ? null
            : readDate(j['voluntaryLockInStartDate']),
        employeeContributionMonthlyUgx:
            j['employeeContributionMonthlyUgx'] == null
                ? null
                : asInt(j['employeeContributionMonthlyUgx']),
        employerContributionMonthlyUgx:
            j['employerContributionMonthlyUgx'] == null
                ? null
                : asInt(j['employerContributionMonthlyUgx']),
        midtermWithdrawnUgx: j['midtermWithdrawnUgx'] == null
            ? null
            : asInt(j['midtermWithdrawnUgx']),
        hasCertifiedDisability: j['hasCertifiedDisability'] == true,
        outOfEmploymentSince: j['outOfEmploymentSince'] == null
            ? null
            : readDate(j['outOfEmploymentSince']),
        isPermanentlyEmigrating: j['isPermanentlyEmigrating'] == true,
        isExemptedEmployment: j['isExemptedEmployment'] == true,
        isInvalidityCertified: j['isInvalidityCertified'] == true,
        isSurvivorsClaimActive: j['isSurvivorsClaimActive'] == true,
        pensionRetirementAge: j['pensionRetirementAge'] == null
            ? null
            : asInt(j['pensionRetirementAge']),
      );

  WealthAsset copyWith({
    bool? archived,
    int? valueUgx,
    String? currency,
    DateTime? valuedAt,
    RecordStatus? status,
    String? accountNumber,
    String? institution,
    String? category,
    InterestFrequency? interestFrequency,
    int? interestRateBps,
    bool? interestRateIsAnnual,
    AttachmentRef? providerLogo,
    bool clearProviderLogo = false,
    List<AttachmentRef>? attachments,
    String? accountHolder,
    String? accountLabel,
    String? parentAssetId,
    bool clearParentAssetId = false,
    bool? isChildAccount,
    DateTime? holderDateOfBirth,
    int? graduationAge,
    DateTime? graduatedAt,
    int? savingsBalanceUgx,
    int? shareCapitalUgx,
    double? shareCount,
    int? shareParValueUgx,
    int? retainedInterestUgx,
    int? welfareReserveUgx,
    bool? rateDeclaredByBoard,
    int? rateDeclarationYear,
    DateTime? acquiredAt,
    String? coOwners,
    String? liquidity,
    String? custodianContact,
    int? insuredValueUgx,
    String? insurancePolicyRef,
    String? ticker,
    double? units,
    int? unitPriceUgx,
    DateTime? maturityDate,
    int? dividendYieldBps,
    String? riskProfile,
    String? tenureType,
    String? titleNumber,
    String? landSize,
    String? occupancyStatus,
    int? monthlyRentUgx,
    String? tenantName,
    DateTime? leaseExpiryDate,
    int? annualPropertyTaxUgx,
    String? branchOrChannel,
    int? minimumBalanceUgx,
    bool? isEmergencyFund,
    String? serialOrRegNumber,
    String? makeModelYear,
    String? condition,
    int? depreciationRateBps,
    String? socialSecurityScheme,
    DateTime? contributionStartDate,
    int? contributionMonths,
    int? voluntaryBalanceUgx,
    int? smartlifeFixedBalanceUgx,
    DateTime? voluntaryLockInStartDate,
    int? employeeContributionMonthlyUgx,
    int? employerContributionMonthlyUgx,
    int? midtermWithdrawnUgx,
    bool? hasCertifiedDisability,
    DateTime? outOfEmploymentSince,
    bool clearOutOfEmploymentSince = false,
    bool? isPermanentlyEmigrating,
    bool? isExemptedEmployment,
    bool? isInvalidityCertified,
    bool? isSurvivorsClaimActive,
    int? pensionRetirementAge,
  }) =>
      WealthAsset(
        id: id,
        name: name,
        kind: kind,
        category: category ?? this.category,
        valueUgx: valueUgx ?? this.valueUgx,
        currency: currency ?? this.currency,
        ownershipBps: ownershipBps,
        costUgx: costUgx,
        institution: institution ?? this.institution,
        accountNumber: accountNumber ?? this.accountNumber,
        location: location,
        status: status ?? this.status,
        valuedAt: valuedAt ?? this.valuedAt,
        notes: notes,
        archived: archived ?? this.archived,
        interestFrequency: interestFrequency ?? this.interestFrequency,
        interestRateBps: interestRateBps ?? this.interestRateBps,
        interestRateIsAnnual: interestRateIsAnnual ?? this.interestRateIsAnnual,
        providerLogo:
            clearProviderLogo ? null : (providerLogo ?? this.providerLogo),
        attachments: attachments ?? this.attachments,
        accountHolder: accountHolder ?? this.accountHolder,
        accountLabel: accountLabel ?? this.accountLabel,
        parentAssetId:
            clearParentAssetId ? null : (parentAssetId ?? this.parentAssetId),
        isChildAccount: isChildAccount ?? this.isChildAccount,
        holderDateOfBirth: holderDateOfBirth ?? this.holderDateOfBirth,
        graduationAge: graduationAge ?? this.graduationAge,
        graduatedAt: graduatedAt ?? this.graduatedAt,
        savingsBalanceUgx: savingsBalanceUgx ?? this.savingsBalanceUgx,
        shareCapitalUgx: shareCapitalUgx ?? this.shareCapitalUgx,
        shareCount: shareCount ?? this.shareCount,
        shareParValueUgx: shareParValueUgx ?? this.shareParValueUgx,
        retainedInterestUgx: retainedInterestUgx ?? this.retainedInterestUgx,
        welfareReserveUgx: welfareReserveUgx ?? this.welfareReserveUgx,
        rateDeclaredByBoard: rateDeclaredByBoard ?? this.rateDeclaredByBoard,
        rateDeclarationYear: rateDeclarationYear ?? this.rateDeclarationYear,
        acquiredAt: acquiredAt ?? this.acquiredAt,
        coOwners: coOwners ?? this.coOwners,
        liquidity: liquidity ?? this.liquidity,
        custodianContact: custodianContact ?? this.custodianContact,
        insuredValueUgx: insuredValueUgx ?? this.insuredValueUgx,
        insurancePolicyRef: insurancePolicyRef ?? this.insurancePolicyRef,
        ticker: ticker ?? this.ticker,
        units: units ?? this.units,
        unitPriceUgx: unitPriceUgx ?? this.unitPriceUgx,
        maturityDate: maturityDate ?? this.maturityDate,
        dividendYieldBps: dividendYieldBps ?? this.dividendYieldBps,
        riskProfile: riskProfile ?? this.riskProfile,
        tenureType: tenureType ?? this.tenureType,
        titleNumber: titleNumber ?? this.titleNumber,
        landSize: landSize ?? this.landSize,
        occupancyStatus: occupancyStatus ?? this.occupancyStatus,
        monthlyRentUgx: monthlyRentUgx ?? this.monthlyRentUgx,
        tenantName: tenantName ?? this.tenantName,
        leaseExpiryDate: leaseExpiryDate ?? this.leaseExpiryDate,
        annualPropertyTaxUgx: annualPropertyTaxUgx ?? this.annualPropertyTaxUgx,
        branchOrChannel: branchOrChannel ?? this.branchOrChannel,
        minimumBalanceUgx: minimumBalanceUgx ?? this.minimumBalanceUgx,
        isEmergencyFund: isEmergencyFund ?? this.isEmergencyFund,
        serialOrRegNumber: serialOrRegNumber ?? this.serialOrRegNumber,
        makeModelYear: makeModelYear ?? this.makeModelYear,
        condition: condition ?? this.condition,
        depreciationRateBps: depreciationRateBps ?? this.depreciationRateBps,
        socialSecurityScheme: socialSecurityScheme ?? this.socialSecurityScheme,
        contributionStartDate:
            contributionStartDate ?? this.contributionStartDate,
        contributionMonths: contributionMonths ?? this.contributionMonths,
        voluntaryBalanceUgx: voluntaryBalanceUgx ?? this.voluntaryBalanceUgx,
        smartlifeFixedBalanceUgx:
            smartlifeFixedBalanceUgx ?? this.smartlifeFixedBalanceUgx,
        voluntaryLockInStartDate:
            voluntaryLockInStartDate ?? this.voluntaryLockInStartDate,
        employeeContributionMonthlyUgx: employeeContributionMonthlyUgx ??
            this.employeeContributionMonthlyUgx,
        employerContributionMonthlyUgx: employerContributionMonthlyUgx ??
            this.employerContributionMonthlyUgx,
        midtermWithdrawnUgx: midtermWithdrawnUgx ?? this.midtermWithdrawnUgx,
        hasCertifiedDisability:
            hasCertifiedDisability ?? this.hasCertifiedDisability,
        outOfEmploymentSince: clearOutOfEmploymentSince
            ? null
            : (outOfEmploymentSince ?? this.outOfEmploymentSince),
        isPermanentlyEmigrating:
            isPermanentlyEmigrating ?? this.isPermanentlyEmigrating,
        isExemptedEmployment:
            isExemptedEmployment ?? this.isExemptedEmployment,
        isInvalidityCertified:
            isInvalidityCertified ?? this.isInvalidityCertified,
        isSurvivorsClaimActive:
            isSurvivorsClaimActive ?? this.isSurvivorsClaimActive,
        pensionRetirementAge: pensionRetirementAge ?? this.pensionRetirementAge,
      );
}

class Liability {
  final String id;
  final String name;
  final String category; // "Mortgage", "SACCO loan", etc.
  final String lender;
  final String accountNumber; // Loan reference.
  final int outstandingUgx;
  final int principalUgx;
  final int ownershipBps; // 10,000 means 100% owner responsibility.
  final String currency;
  final String? propertyId;
  final DateTime asOf;
  final DateTime? dueAt;
  final String notes;
  final bool archived;
  // ── Debt / facility terms ────────────────────────────────────────────────
  final int interestRateBps; // Annual APR in basis points (1850 = 18.50%).
  final int? monthlyPaymentUgx; // Scheduled monthly installment.
  final int? paymentDayOfMonth; // Day of month repayment is due (1–31).
  final DateTime? startDate; // Origination / draw-down date.
  final String collateral; // Security / pledged asset description.
  final String coBorrowers; // Joint borrowers or guarantors.

  const Liability({
    required this.id,
    required this.name,
    this.category = '',
    this.lender = '',
    this.accountNumber = '',
    required this.outstandingUgx,
    this.principalUgx = 0,
    this.ownershipBps = 10000,
    this.currency = 'UGX',
    this.propertyId,
    required this.asOf,
    this.dueAt,
    this.notes = '',
    this.archived = false,
    this.interestRateBps = 0,
    this.monthlyPaymentUgx,
    this.paymentDayOfMonth,
    this.startDate,
    this.collateral = '',
    this.coBorrowers = '',
  });

  int get attributableUgx => (outstandingUgx * ownershipBps) ~/ 10000;

  int? get paidOffUgx => principalUgx > 0
      ? (principalUgx - outstandingUgx).clamp(0, principalUgx)
      : null;

  double? get paidOffPct =>
      principalUgx > 0 ? ((paidOffUgx ?? 0) / principalUgx) * 100 : null;

  Json toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'lender': lender,
        'accountNumber': accountNumber,
        'outstandingUgx': outstandingUgx,
        'principalUgx': principalUgx,
        if (ownershipBps != 10000) 'ownershipBps': ownershipBps,
        if (currency != 'UGX') 'currency': currency,
        'propertyId': propertyId,
        'asOf': asOf.toIso8601String(),
        'dueAt': dueAt?.toIso8601String(),
        'notes': notes,
        'archived': archived,
        if (interestRateBps > 0) 'interestRateBps': interestRateBps,
        if (monthlyPaymentUgx != null && monthlyPaymentUgx! > 0)
          'monthlyPaymentUgx': monthlyPaymentUgx,
        if (paymentDayOfMonth != null) 'paymentDayOfMonth': paymentDayOfMonth,
        if (startDate != null) 'startDate': startDate!.toIso8601String(),
        if (collateral.isNotEmpty) 'collateral': collateral,
        if (coBorrowers.isNotEmpty) 'coBorrowers': coBorrowers,
      };
  factory Liability.fromJson(Json j) => Liability(
        id: asString(j['id']),
        name: asString(j['name']),
        category: asString(j['category']),
        lender: asString(j['lender']),
        accountNumber: asString(j['accountNumber']),
        outstandingUgx: asInt(j['outstandingUgx']),
        principalUgx: asInt(j['principalUgx']),
        ownershipBps: asInt(j['ownershipBps'], 10000).clamp(0, 10000).toInt(),
        currency: asString(j['currency'], 'UGX').toUpperCase(),
        propertyId: j['propertyId'] as String?,
        asOf: readDate(j['asOf']),
        dueAt: j['dueAt'] == null ? null : readDate(j['dueAt']),
        notes: asString(j['notes']),
        archived: j['archived'] == true,
        interestRateBps: asInt(j['interestRateBps']),
        monthlyPaymentUgx: j['monthlyPaymentUgx'] == null
            ? null
            : asInt(j['monthlyPaymentUgx']),
        paymentDayOfMonth: j['paymentDayOfMonth'] == null
            ? null
            : asInt(j['paymentDayOfMonth']).clamp(1, 31).toInt(),
        startDate: j['startDate'] == null ? null : readDate(j['startDate']),
        collateral: asString(j['collateral']),
        coBorrowers: asString(j['coBorrowers']),
      );
  Liability copyWith({
    bool? archived,
    int? outstandingUgx,
    int? principalUgx,
    int? ownershipBps,
    String? currency,
    DateTime? dueAt,
    int? interestRateBps,
    int? monthlyPaymentUgx,
    int? paymentDayOfMonth,
    DateTime? startDate,
    String? collateral,
    String? coBorrowers,
  }) =>
      Liability(
        id: id,
        name: name,
        category: category,
        lender: lender,
        accountNumber: accountNumber,
        outstandingUgx: outstandingUgx ?? this.outstandingUgx,
        principalUgx: principalUgx ?? this.principalUgx,
        ownershipBps: ownershipBps ?? this.ownershipBps,
        currency: currency ?? this.currency,
        propertyId: propertyId,
        asOf: asOf,
        dueAt: dueAt ?? this.dueAt,
        notes: notes,
        archived: archived ?? this.archived,
        interestRateBps: interestRateBps ?? this.interestRateBps,
        monthlyPaymentUgx: monthlyPaymentUgx ?? this.monthlyPaymentUgx,
        paymentDayOfMonth: paymentDayOfMonth ?? this.paymentDayOfMonth,
        startDate: startDate ?? this.startDate,
        collateral: collateral ?? this.collateral,
        coBorrowers: coBorrowers ?? this.coBorrowers,
      );
}

class LedgerEvent {
  final String id;
  final String description;
  final EventKind kind;
  final int amountUgx;
  final DateTime occurredAt;
  final String? assetId;
  final String? reversalOf;
  final String notes;
  /// Receipts, statements, invoices related to this transaction. Stored
  /// encrypted on-device the same way DocumentRecord attachments are.
  final List<AttachmentRef> attachments;
  /// When true, posting this event capitalized/adjusted the linked asset's
  /// balance (e.g. unwithdrawn SACCO interest, dividend, contribution, or
  /// withdrawal) and reversing this event will reverse that adjustment.
  final bool adjustAssetBalance;
  const LedgerEvent({
    required this.id,
    required this.description,
    required this.kind,
    required this.amountUgx,
    required this.occurredAt,
    this.assetId,
    this.reversalOf,
    this.notes = '',
    this.attachments = const [],
    this.adjustAssetBalance = false,
  });
  Json toJson() => {
        'id': id,
        'description': description,
        'kind': kind.name,
        'amountUgx': amountUgx,
        'occurredAt': occurredAt.toIso8601String(),
        'assetId': assetId,
        'reversalOf': reversalOf,
        'notes': notes,
        'attachments': attachments.map((a) => a.toJson()).toList(),
        if (adjustAssetBalance) 'adjustAssetBalance': true,
      };
  factory LedgerEvent.fromJson(Json j) => LedgerEvent(
        id: asString(j['id']),
        description: asString(j['description']),
        kind: EventKind.values.firstWhere((x) => x.name == j['kind'],
            orElse: () => EventKind.adjustment),
        amountUgx: asInt(j['amountUgx']),
        occurredAt: readDate(j['occurredAt']),
        assetId: j['assetId'] as String?,
        reversalOf: j['reversalOf'] as String?,
        notes: asString(j['notes']),
        attachments: (j['attachments'] as List<dynamic>? ?? const [])
            .map((e) => AttachmentRef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        adjustAssetBalance: j['adjustAssetBalance'] == true,
      );
  LedgerEvent copyWith({
    List<AttachmentRef>? attachments,
    bool? adjustAssetBalance,
  }) =>
      LedgerEvent(
        id: id,
        description: description,
        kind: kind,
        amountUgx: amountUgx,
        occurredAt: occurredAt,
        assetId: assetId,
        reversalOf: reversalOf,
        notes: notes,
        attachments: attachments ?? this.attachments,
        adjustAssetBalance: adjustAssetBalance ?? this.adjustAssetBalance,
      );
}

class WealthGoal {
  final String id;final String name;final int targetUgx;final int savedUgx;final DateTime? targetDate;
  const WealthGoal({required this.id,required this.name,required this.targetUgx,this.savedUgx=0,this.targetDate});
  Json toJson()=>{'id':id,'name':name,'targetUgx':targetUgx,'savedUgx':savedUgx,'targetDate':targetDate?.toIso8601String()};
  factory WealthGoal.fromJson(Json j)=>WealthGoal(id:asString(j['id']),name:asString(j['name']),targetUgx:asInt(j['targetUgx']),
    savedUgx:asInt(j['savedUgx']),targetDate:j['targetDate']==null?null:readDate(j['targetDate']));
}

class LegacyContact {
  final String id;
  final String name;
  final String relationship;
  final String instructions;
  final String email;
  final String phone;
  const LegacyContact({
    required this.id,
    required this.name,
    required this.relationship,
    this.instructions = '',
    this.email = '',
    this.phone = '',
  });
  Json toJson() => {
        'id': id,
        'name': name,
        'relationship': relationship,
        'instructions': instructions,
        if (email.isNotEmpty) 'email': email,
        if (phone.isNotEmpty) 'phone': phone,
      };
  factory LegacyContact.fromJson(Json j) => LegacyContact(
        id: asString(j['id']),
        name: asString(j['name']),
        relationship: asString(j['relationship']),
        instructions: asString(j['instructions']),
        email: asString(j['email']),
        phone: asString(j['phone']),
      );
}

class ReminderRecord {
  final String id;final String title;final DateTime dueAt;final bool completed;
  const ReminderRecord({required this.id,required this.title,required this.dueAt,this.completed=false});
  Json toJson()=>{'id':id,'title':title,'dueAt':dueAt.toIso8601String(),'completed':completed};
  factory ReminderRecord.fromJson(Json j)=>ReminderRecord(id:asString(j['id']),title:asString(j['title']),
    dueAt:readDate(j['dueAt']),completed:j['completed']==true);
  ReminderRecord toggle()=>ReminderRecord(id:id,title:title,dueAt:dueAt,completed:!completed);
}

class PortfolioState {
  final String ownerName;
  final bool onboardingDone;
  final bool isDemo;
  final List<WealthAsset> assets;
  final List<Liability> liabilities;
  final List<LedgerEvent> events;
  final List<WealthGoal> goals;
  final List<LegacyContact> contacts;
  final List<ReminderRecord> reminders;
  final List<DocumentRecord> documents;
  final List<BeneficiaryRecord> beneficiaries;
  final List<ValuationRecord> valuations;
  final List<ExpenseRecord> expenses;
  final NotificationOptions notificationOptions;
  final List<FxRate> fxRates;
  final List<ScheduledContribution> scheduled;
  /// Target weights by asset id, stored as basis points (10,000 = 100%).
  final Map<String,int> targetWeightsBps;
  /// Dismissed alerts, keyed `source:sourceId:isoOccurrence`. The notification
  /// center suppresses an entry whose key is present until the underlying
  /// record moves to a later occurrence (e.g. reminder dueAt changes).
  final Set<String> dismissedAlertKeys;
  /// Institutions the user has entered at least once. Investment / savings
  /// forms show them as a dropdown so the second write is a tap instead
  /// of a re-type, while still accepting a new "Other..." entry.
  final Set<String> knownInstitutions;
  const PortfolioState({this.ownerName='',this.onboardingDone=false,this.isDemo=false,this.assets=const [],this.liabilities=const [],
    this.events=const [],this.goals=const [],this.contacts=const [],this.reminders=const [],
    this.documents=const [],this.beneficiaries=const [],this.valuations=const [],
    this.expenses=const [],
    this.notificationOptions=const NotificationOptions(),
    this.fxRates=const [],this.scheduled=const [],
    this.targetWeightsBps=const <String,int>{},
    this.dismissedAlertKeys=const <String>{},
    this.knownInstitutions=const <String>{}});
  Json toJson()=>{'schemaVersion':2,'ownerName':ownerName,'onboardingDone':onboardingDone,
    if (isDemo) 'isDemo':true,
    'assets':assets.map((x)=>x.toJson()).toList(),'liabilities':liabilities.map((x)=>x.toJson()).toList(),
    'events':events.map((x)=>x.toJson()).toList(),'goals':goals.map((x)=>x.toJson()).toList(),
    'contacts':contacts.map((x)=>x.toJson()).toList(),'reminders':reminders.map((x)=>x.toJson()).toList(),
    'documents':documents.map((x)=>x.toJson()).toList(),
    'beneficiaries':beneficiaries.map((x)=>x.toJson()).toList(),
    'valuations':valuations.map((x)=>x.toJson()).toList(),
    'expenses':expenses.map((x)=>x.toJson()).toList(),
    'notificationOptions':notificationOptions.toJson(),
    'fxRates':fxRates.map((x)=>x.toJson()).toList(),
    'scheduled':scheduled.map((x)=>x.toJson()).toList(),
    'targetWeightsBps':targetWeightsBps,
    'dismissedAlertKeys':dismissedAlertKeys.toList(),
    'knownInstitutions':knownInstitutions.toList()};
  factory PortfolioState.fromJson(Json j) {
    final v=asInt(j['schemaVersion']);
    if (v!=1 && v!=2) throw const FormatException('Unsupported portfolio data schema');
    List<T> read<T>(String key,T Function(Json) parse)=>(j[key] as List<dynamic>? ?? const [])
      .map((x)=>parse(Map<String,dynamic>.from(x as Map))).toList();
    final weightsRaw=j['targetWeightsBps'];
    final weights=<String,int>{};
    if (weightsRaw is Map) {
      weightsRaw.forEach((k,x){weights[k.toString()]=asInt(x).clamp(0,10000).toInt();});
    }
    return PortfolioState(ownerName:asString(j['ownerName']),onboardingDone:j['onboardingDone']==true,
      isDemo:j['isDemo']==true,
      assets:read('assets',WealthAsset.fromJson),liabilities:read('liabilities',Liability.fromJson),
      events:read('events',LedgerEvent.fromJson),goals:read('goals',WealthGoal.fromJson),
      contacts:read('contacts',LegacyContact.fromJson),reminders:read('reminders',ReminderRecord.fromJson),
      documents:read('documents',DocumentRecord.fromJson),
      beneficiaries:read('beneficiaries',BeneficiaryRecord.fromJson),
      valuations:read('valuations',ValuationRecord.fromJson),
      expenses:read('expenses',ExpenseRecord.fromJson),
      fxRates:read('fxRates',FxRate.fromJson),
      scheduled:read('scheduled',ScheduledContribution.fromJson),
      targetWeightsBps:weights,
      dismissedAlertKeys:(j['dismissedAlertKeys'] as List<dynamic>? ?? const [])
          .map((e)=>e.toString()).toSet(),
      knownInstitutions:(j['knownInstitutions'] as List<dynamic>? ?? const [])
          .map((e)=>e.toString()).toSet(),
      notificationOptions:NotificationOptions.fromJson(j['notificationOptions'] is Map ? Map<String,dynamic>.from(j['notificationOptions'] as Map) : <String,dynamic>{}));
  }
  String encode()=>jsonEncode(toJson());
}

/// A manually-recorded or synced foreign-exchange rate. Keeps the integer
/// `ugxPerUnit` for backward compatibility while optionally storing higher
/// precision `ugxPerUnitMicros` (1 UGX = 1,000,000 micros) for low-unit
/// regional currencies like TZS, RWF, and KES.
class FxRate {
  final String currency;
  final int ugxPerUnit;
  final int? ugxPerUnitMicros;
  final DateTime asOf;
  final String source;
  const FxRate({
    required this.currency,
    required this.ugxPerUnit,
    this.ugxPerUnitMicros,
    required this.asOf,
    this.source = '',
  });
  double get effectiveRate =>
      ugxPerUnitMicros != null ? ugxPerUnitMicros! / 1000000.0 : ugxPerUnit.toDouble();
  Json toJson() => {
        'currency': currency,
        'ugxPerUnit': ugxPerUnit,
        if (ugxPerUnitMicros != null) 'ugxPerUnitMicros': ugxPerUnitMicros,
        'asOf': asOf.toIso8601String(),
        'source': source,
      };
  factory FxRate.fromJson(Json j) => FxRate(
        currency: asString(j['currency']).toUpperCase(),
        ugxPerUnit: asInt(j['ugxPerUnit']),
        ugxPerUnitMicros: j['ugxPerUnitMicros'] == null ? null : asInt(j['ugxPerUnitMicros']),
        asOf: readDate(j['asOf']),
        source: asString(j['source']),
      );
}

enum ContributionFrequency { weekly, monthly, quarterly, annually }
int frequencyDays(ContributionFrequency f)=>switch(f){
  ContributionFrequency.weekly=>7,ContributionFrequency.monthly=>30,
  ContributionFrequency.quarterly=>91,ContributionFrequency.annually=>365};

DateTime _addCalendarMonths(DateTime base, int months) {
  final totalMonths = (base.year * 12 + (base.month - 1)) + months;
  final targetYear = totalMonths ~/ 12;
  final targetMonth = (totalMonths % 12) + 1;
  final lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
  final day = base.day > lastDayOfMonth ? lastDayOfMonth : base.day;
  return base.isUtc
      ? DateTime.utc(targetYear, targetMonth, day, base.hour, base.minute, base.second)
      : DateTime(targetYear, targetMonth, day, base.hour, base.minute, base.second);
}

/// A recurring contribution schedule. The next-fire date is a display and
/// scheduling anchor; actual posting still produces a regular LedgerEvent.
class ScheduledContribution {
  final String id;
  final String name;
  final int amountUgx;
  final String? assetId;
  final ContributionFrequency frequency;
  final DateTime nextFire;
  final DateTime? lastFired;
  final bool active;
  const ScheduledContribution({required this.id,required this.name,
    required this.amountUgx,this.assetId,required this.frequency,
    required this.nextFire,this.lastFired,this.active=true});
  Json toJson()=>{'id':id,'name':name,'amountUgx':amountUgx,'assetId':assetId,
    'frequency':frequency.name,'nextFire':nextFire.toIso8601String(),
    'lastFired':lastFired?.toIso8601String(),'active':active};
  factory ScheduledContribution.fromJson(Json j)=>ScheduledContribution(
    id:asString(j['id']),name:asString(j['name']),amountUgx:asInt(j['amountUgx']),
    assetId:j['assetId'] as String?,
    frequency:ContributionFrequency.values.firstWhere((x)=>x.name==j['frequency'],
      orElse:()=>ContributionFrequency.monthly),
    nextFire:readDate(j['nextFire']),
    lastFired:j['lastFired']==null?null:readDate(j['lastFired']),
    active:j['active']!=false);
  ScheduledContribution advance({DateTime? firedAt}) {
    final anchor = firedAt ?? nextFire;
    final DateTime next = switch (frequency) {
      ContributionFrequency.weekly => anchor.add(const Duration(days: 7)),
      ContributionFrequency.monthly => _addCalendarMonths(anchor, 1),
      ContributionFrequency.quarterly => _addCalendarMonths(anchor, 3),
      ContributionFrequency.annually => _addCalendarMonths(anchor, 12),
    };
    return ScheduledContribution(
      id: id,
      name: name,
      amountUgx: amountUgx,
      assetId: assetId,
      frequency: frequency,
      nextFire: next,
      lastFired: anchor,
      active: active,
    );
  }
  ScheduledContribution withActive(bool value)=>ScheduledContribution(
    id:id,name:name,amountUgx:amountUgx,assetId:assetId,frequency:frequency,
    nextFire:nextFire,lastFired:lastFired,active:value);
}


/// A catalog record plus an optional encrypted file attachment stored on the
/// device. The attachment is referenced by relative path; its bytes are
/// AES-GCM encrypted at rest and decrypted on demand for preview.
class DocumentRecord {
  final String id;
  final String title;
  final String category;
  final String? linkedAssetId;
  final DateTime? issuedAt;
  final DateTime? expiresAt;
  final String notes;
  final bool archived;
  final AttachmentRef? attachment;
  const DocumentRecord({required this.id,required this.title,required this.category,
    this.linkedAssetId,this.issuedAt,this.expiresAt,this.notes='',this.archived=false,
    this.attachment});
  Json toJson()=>{'id':id,'title':title,'category':category,'linkedAssetId':linkedAssetId,
    'issuedAt':issuedAt?.toIso8601String(),'expiresAt':expiresAt?.toIso8601String(),
    'notes':notes,'archived':archived,
    if(attachment!=null)'attachment':attachment!.toJson()};
  factory DocumentRecord.fromJson(Json j)=>DocumentRecord(id:asString(j['id']),
    title:asString(j['title']),category:asString(j['category'],'Other'),
    linkedAssetId:j['linkedAssetId'] as String?,
    issuedAt:j['issuedAt']==null?null:readDate(j['issuedAt']),
    expiresAt:j['expiresAt']==null?null:readDate(j['expiresAt']),
    notes:asString(j['notes']),archived:j['archived']==true,
    attachment:j['attachment'] is Map
      ? AttachmentRef.fromJson(Map<String,dynamic>.from(j['attachment'] as Map))
      : null);
  DocumentRecord copyWith({bool? archived,AttachmentRef? attachment,bool clearAttachment=false})=>
    DocumentRecord(id:id,title:title,category:category,
      linkedAssetId:linkedAssetId,issuedAt:issuedAt,expiresAt:expiresAt,notes:notes,
      archived:archived??this.archived,
      attachment:clearAttachment?null:(attachment??this.attachment));
}

/// Reference to an encrypted-at-rest file in the app's private documents
/// directory. The hash lets us verify integrity before decryption. When
/// [serverId] is non-null the same ciphertext has been uploaded to the
/// online backend under that id so other devices can pull it; the server
/// treats the bytes as opaque.
class AttachmentRef {
  final String originalFilename;
  final String mimeType;
  final String relativePath;
  final int sizeBytes;
  final String sha256Hex;
  final DateTime addedAt;
  final String? serverId;
  const AttachmentRef({required this.originalFilename,required this.mimeType,
    required this.relativePath,required this.sizeBytes,required this.sha256Hex,
    required this.addedAt,this.serverId});
  Json toJson()=>{'originalFilename':originalFilename,'mimeType':mimeType,
    'relativePath':relativePath,'sizeBytes':sizeBytes,'sha256Hex':sha256Hex,
    'addedAt':addedAt.toIso8601String(),
    if(serverId!=null)'serverId':serverId};
  factory AttachmentRef.fromJson(Json j)=>AttachmentRef(
    originalFilename:asString(j['originalFilename']),
    mimeType:asString(j['mimeType'],'application/octet-stream'),
    relativePath:asString(j['relativePath']),
    sizeBytes:asInt(j['sizeBytes']),
    sha256Hex:asString(j['sha256Hex']),
    addedAt:readDate(j['addedAt']),
    serverId:j['serverId'] as String?);
  AttachmentRef withServerId(String id)=>AttachmentRef(
    originalFilename:originalFilename,mimeType:mimeType,
    relativePath:relativePath,sizeBytes:sizeBytes,sha256Hex:sha256Hex,
    addedAt:addedAt,serverId:id);
}

/// Single purchased line item on an itemized [ExpenseRecord]. Multiple items
/// can share one receipt while each tracking its own quantity, unit, unit
/// cost, optional per-item category (for mixed receipts), discount, tax, and
/// notes.
class ExpenseLineItem {
  final String id;
  final String name;
  final String category; // Optional; falls back to parent ExpenseRecord.category
  final double quantity;
  final String unit;
  final int unitCostUgx;
  final int discountUgx;
  final int taxUgx;
  final String notes;

  const ExpenseLineItem({
    this.id = '',
    required this.name,
    this.category = '',
    this.quantity = 1,
    this.unit = 'pcs',
    required this.unitCostUgx,
    this.discountUgx = 0,
    this.taxUgx = 0,
    this.notes = '',
  });

  int get grossTotalUgx => (quantity * unitCostUgx).round();

  int get lineTotalUgx {
    final gross = grossTotalUgx;
    final afterDiscount = (gross - discountUgx).clamp(0, gross);
    return afterDiscount + (taxUgx > 0 ? taxUgx : 0);
  }

  String effectiveCategory(String parentCategory) =>
      category.trim().isNotEmpty ? category.trim() : parentCategory.trim();

  Json toJson() => {
        if (id.isNotEmpty) 'id': id,
        'name': name,
        if (category.isNotEmpty) 'category': category,
        'quantity': quantity,
        'unit': unit,
        'unitCostUgx': unitCostUgx,
        if (discountUgx > 0) 'discountUgx': discountUgx,
        if (taxUgx > 0) 'taxUgx': taxUgx,
        if (notes.isNotEmpty) 'notes': notes,
      };

  factory ExpenseLineItem.fromJson(Json j) => ExpenseLineItem(
        id: asString(j['id']),
        name: asString(j['name']),
        category: asString(j['category']),
        quantity: (j['quantity'] is num)
            ? (j['quantity'] as num).toDouble()
            : double.tryParse(j['quantity']?.toString() ?? '') ?? 1,
        unit: asString(j['unit'], 'pcs'),
        unitCostUgx: asInt(j['unitCostUgx']),
        discountUgx: asInt(j['discountUgx']),
        taxUgx: asInt(j['taxUgx']),
        notes: asString(j['notes']),
      );

  ExpenseLineItem copyWith({
    String? id,
    String? name,
    String? category,
    double? quantity,
    String? unit,
    int? unitCostUgx,
    int? discountUgx,
    int? taxUgx,
    String? notes,
  }) =>
      ExpenseLineItem(
        id: id ?? this.id,
        name: name ?? this.name,
        category: category ?? this.category,
        quantity: quantity ?? this.quantity,
        unit: unit ?? this.unit,
        unitCostUgx: unitCostUgx ?? this.unitCostUgx,
        discountUgx: discountUgx ?? this.discountUgx,
        taxUgx: taxUgx ?? this.taxUgx,
        notes: notes ?? this.notes,
      );
}

/// Daily purchase / expense record. Supports both single purchases and
/// multi-item purchases sharing a single receipt, where each [ExpenseLineItem]
/// carries its own quantity, unit, unit cost, optional category, discount,
/// tax, and notes. When `assetId` is set the matching asset's current value is
/// reduced by `amountUgx` on write.
class ExpenseRecord {
  final String id;
  final String description;
  final String category; // Primary / default category (Food, Transport, Housing, …)
  final String merchant;
  final int amountUgx;
  final double? quantity;
  final String unit; // pcs, kg, L, hrs, days, pack, box, trip, month…
  final int? unitCostUgx;
  final int discountUgx; // Receipt-level discount
  final int taxUgx; // Receipt-level tax / VAT
  final String receiptNumber;
  final String currency;
  final List<ExpenseLineItem> items;
  final DateTime occurredAt;
  final String paymentMethod; // Cash, MoMo, Bank card, Cheque, Other
  final String? assetId; // Optional: account the money came from.
  final String notes;
  final AttachmentRef? receipt;
  final bool archived;
  const ExpenseRecord({
    required this.id,
    required this.description,
    this.category = '',
    this.merchant = '',
    required this.amountUgx,
    this.quantity,
    this.unit = '',
    this.unitCostUgx,
    this.discountUgx = 0,
    this.taxUgx = 0,
    this.receiptNumber = '',
    this.currency = 'UGX',
    this.items = const [],
    required this.occurredAt,
    this.paymentMethod = '',
    this.assetId,
    this.notes = '',
    this.receipt,
    this.archived = false,
  });

  bool get hasItemizedDetails =>
      items.isNotEmpty || (quantity != null && unitCostUgx != null);

  bool get isMultiItem => items.length >= 2;

  int get itemCount => items.isNotEmpty ? items.length : 1;

  /// Normalized list of purchased items so receipts, exports, and analytics
  /// can always iterate over items uniformly (1 synthetic item for legacy
  /// single-item records, or the exact [items] list for multi-item receipts).
  List<ExpenseLineItem> get effectiveItems {
    if (items.isNotEmpty) return items;
    return [
      ExpenseLineItem(
        name: description,
        category: category,
        quantity: quantity ?? 1,
        unit: unit.isEmpty ? 'pcs' : unit,
        unitCostUgx: unitCostUgx ?? subtotalUgx,
      ),
    ];
  }

  /// Sum of all purchased item totals before receipt-level discount & tax.
  int get subtotalUgx {
    if (items.isNotEmpty) {
      return items.fold<int>(0, (s, item) => s + item.lineTotalUgx);
    }
    if (quantity != null && unitCostUgx != null) {
      return (quantity! * unitCostUgx!).round();
    }
    return (amountUgx - taxUgx + discountUgx).clamp(0, amountUgx + discountUgx);
  }

  /// Total computed from items/quantity − receipt discount + receipt tax.
  int get computedTotalUgx {
    final afterDiscount = (subtotalUgx - discountUgx).clamp(0, subtotalUgx);
    return afterDiscount + (taxUgx > 0 ? taxUgx : 0);
  }

  int get totalItemDiscountsUgx =>
      items.fold<int>(0, (s, item) => s + item.discountUgx);

  int get totalItemTaxUgx =>
      items.fold<int>(0, (s, item) => s + item.taxUgx);

  /// All distinct categories represented across this receipt (parent + item overrides).
  Set<String> get allCategories {
    if (items.isEmpty) {
      return category.trim().isEmpty ? const {} : {category.trim()};
    }
    final out = <String>{};
    for (final item in items) {
      final c = item.effectiveCategory(category);
      if (c.isNotEmpty) out.add(c);
    }
    if (out.isEmpty && category.trim().isNotEmpty) {
      out.add(category.trim());
    }
    return out;
  }

  bool get hasMixedCategories => allCategories.length >= 2;

  /// Allocates [amountUgx] across categories based on each item's cost.
  /// Any receipt-level tax, discount, or rounding delta is distributed
  /// proportionally so the category values sum exactly to [amountUgx].
  Map<String, int> categoryBreakdownUgx() {
    final fallbackCat = category.trim().isEmpty ? 'Uncategorized' : category.trim();
    if (items.isEmpty) {
      return {fallbackCat: amountUgx};
    }
    final raw = <String, int>{};
    var rawSum = 0;
    for (final item in items) {
      final cat = item.effectiveCategory(fallbackCat);
      final key = cat.isEmpty ? fallbackCat : cat;
      raw[key] = (raw[key] ?? 0) + item.lineTotalUgx;
      rawSum += item.lineTotalUgx;
    }
    if (raw.length <= 1) {
      final singleKey = raw.isEmpty ? fallbackCat : raw.keys.first;
      return {singleKey: amountUgx};
    }
    if (rawSum <= 0) {
      return {fallbackCat: amountUgx};
    }
    if (rawSum == amountUgx) return raw;

    // Proportional allocation with largest-category remainder adjustment so
    // the split reconciles to the exact receipt total.
    final scaled = <String, int>{};
    var allocated = 0;
    String largestKey = raw.keys.first;
    var largestRaw = -1;
    for (final entry in raw.entries) {
      if (entry.value > largestRaw) {
        largestRaw = entry.value;
        largestKey = entry.key;
      }
      final share = ((amountUgx * entry.value) / rawSum).round();
      scaled[entry.key] = share;
      allocated += share;
    }
    final diff = amountUgx - allocated;
    if (diff != 0) {
      scaled[largestKey] = (scaled[largestKey]! + diff).clamp(0, amountUgx);
    }
    return scaled;
  }

  /// Auto-generates a clean, deterministic receipt reference when the user
  /// has not entered a merchant/EFRIS receipt number.
  String get effectiveReceiptNumber {
    if (receiptNumber.trim().isNotEmpty) return receiptNumber.trim();
    final d = occurredAt;
    final stamp =
        '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final tail = id.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final suffix = tail.length >= 4 ? tail.substring(tail.length - 4) : tail.padLeft(4, '0');
    return 'LG-$stamp-$suffix';
  }

  static String formatQty(double q) =>
      q == q.roundToDouble() ? q.round().toString() : q.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');

  Json toJson() => {
        'id': id,
        'description': description,
        'category': category,
        'merchant': merchant,
        'amountUgx': amountUgx,
        if (quantity != null) 'quantity': quantity,
        if (unit.isNotEmpty) 'unit': unit,
        if (unitCostUgx != null) 'unitCostUgx': unitCostUgx,
        if (discountUgx > 0) 'discountUgx': discountUgx,
        if (taxUgx > 0) 'taxUgx': taxUgx,
        if (receiptNumber.isNotEmpty) 'receiptNumber': receiptNumber,
        if (currency != 'UGX') 'currency': currency,
        if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
        'occurredAt': occurredAt.toIso8601String(),
        'paymentMethod': paymentMethod,
        if (assetId != null) 'assetId': assetId,
        'notes': notes,
        if (receipt != null) 'receipt': receipt!.toJson(),
        'archived': archived,
      };
  factory ExpenseRecord.fromJson(Json j) => ExpenseRecord(
        id: asString(j['id']),
        description: asString(j['description']),
        category: asString(j['category']),
        merchant: asString(j['merchant']),
        amountUgx: asInt(j['amountUgx']),
        quantity: j['quantity'] is num
            ? (j['quantity'] as num).toDouble()
            : double.tryParse(j['quantity']?.toString() ?? ''),
        unit: asString(j['unit']),
        unitCostUgx: j['unitCostUgx'] == null ? null : asInt(j['unitCostUgx']),
        discountUgx: asInt(j['discountUgx']),
        taxUgx: asInt(j['taxUgx']),
        receiptNumber: asString(j['receiptNumber']),
        currency: asString(j['currency'], 'UGX'),
        items: (j['items'] as List? ?? const [])
            .whereType<Map>()
            .map((x) => ExpenseLineItem.fromJson(Map<String, dynamic>.from(x)))
            .toList(),
        occurredAt: readDate(j['occurredAt']),
        paymentMethod: asString(j['paymentMethod']),
        assetId: j['assetId'] as String?,
        notes: asString(j['notes']),
        receipt: j['receipt'] is Map
            ? AttachmentRef.fromJson(Map<String, dynamic>.from(j['receipt'] as Map))
            : null,
        archived: j['archived'] == true,
      );
  ExpenseRecord copyWith({
    bool? archived,
    AttachmentRef? receipt,
    bool clearReceipt = false,
    double? quantity,
    String? unit,
    int? unitCostUgx,
    int? discountUgx,
    int? taxUgx,
    String? receiptNumber,
    String? currency,
    List<ExpenseLineItem>? items,
  }) =>
      ExpenseRecord(
        id: id,
        description: description,
        category: category,
        merchant: merchant,
        amountUgx: amountUgx,
        quantity: quantity ?? this.quantity,
        unit: unit ?? this.unit,
        unitCostUgx: unitCostUgx ?? this.unitCostUgx,
        discountUgx: discountUgx ?? this.discountUgx,
        taxUgx: taxUgx ?? this.taxUgx,
        receiptNumber: receiptNumber ?? this.receiptNumber,
        currency: currency ?? this.currency,
        items: items ?? this.items,
        occurredAt: occurredAt,
        paymentMethod: paymentMethod,
        assetId: assetId,
        notes: notes,
        receipt: clearReceipt ? null : (receipt ?? this.receipt),
        archived: archived ?? this.archived,
      );
}

/// A planning note, NOT a registered beneficiary nomination or legal instrument.
/// Specific portfolio asset assignment to a beneficiary with share percentage
/// (in basis points, 10,000 = 100%), optional vesting/release age, and
/// protective legacy Terms & Conditions (e.g. No Sale, No Litigation, Creditor Shield).
class AssetAssignment {
  final String assetId;
  final int shareBps; // 0..10000 (10000 = 100.00% of this asset)
  final List<String> termsAndConditions;
  final String customTerms;
  final int? releaseAge;

  const AssetAssignment({
    required this.assetId,
    required this.shareBps,
    this.termsAndConditions = const [],
    this.customTerms = '',
    this.releaseAge,
  });

  double get sharePct => shareBps / 100.0;

  List<String> get allTerms => [
        ...termsAndConditions,
        if (customTerms.trim().isNotEmpty) customTerms.trim(),
      ];

  Json toJson() => {
        'assetId': assetId,
        'shareBps': shareBps,
        if (termsAndConditions.isNotEmpty)
          'termsAndConditions': termsAndConditions,
        if (customTerms.trim().isNotEmpty) 'customTerms': customTerms.trim(),
        if (releaseAge != null) 'releaseAge': releaseAge,
      };

  factory AssetAssignment.fromJson(Json j) => AssetAssignment(
        assetId: asString(j['assetId']),
        shareBps: asInt(j['shareBps']).clamp(0, 10000).toInt(),
        termsAndConditions: (j['termsAndConditions'] as List<dynamic>? ??
                const [])
            .map((e) => e.toString())
            .where((s) => s.trim().isNotEmpty)
            .toList(),
        customTerms: asString(j['customTerms']),
        releaseAge: j['releaseAge'] == null ? null : asInt(j['releaseAge']),
      );

  AssetAssignment copyWith({
    String? assetId,
    int? shareBps,
    List<String>? termsAndConditions,
    String? customTerms,
    int? releaseAge,
    bool clearReleaseAge = false,
  }) =>
      AssetAssignment(
        assetId: assetId ?? this.assetId,
        shareBps: shareBps ?? this.shareBps,
        termsAndConditions: termsAndConditions ?? this.termsAndConditions,
        customTerms: customTerms ?? this.customTerms,
        releaseAge: clearReleaseAge ? null : (releaseAge ?? this.releaseAge),
      );
}

class BeneficiaryRecord {
  final String id;
  final String name;
  final String relationship;
  final int intendedShareBps;
  final String notes;
  /// Specific portfolio assets assigned to this beneficiary with per-asset
  /// percentage splits and protective legacy terms & conditions.
  final List<AssetAssignment> assetAssignments;
  /// General protective legacy Terms & Conditions applying across this
  /// beneficiary's allocation (e.g. No Sale, No Litigation, Creditor Shield).
  final List<String> legacyTerms;

  const BeneficiaryRecord({
    required this.id,
    required this.name,
    required this.relationship,
    this.intendedShareBps = 0,
    this.notes = '',
    this.assetAssignments = const [],
    this.legacyTerms = const [],
  });

  Json toJson() => {
        'id': id,
        'name': name,
        'relationship': relationship,
        'intendedShareBps': intendedShareBps,
        'notes': notes,
        if (assetAssignments.isNotEmpty)
          'assetAssignments': assetAssignments.map((a) => a.toJson()).toList(),
        if (legacyTerms.isNotEmpty) 'legacyTerms': legacyTerms,
      };

  factory BeneficiaryRecord.fromJson(Json j) => BeneficiaryRecord(
        id: asString(j['id']),
        name: asString(j['name']),
        relationship: asString(j['relationship']),
        intendedShareBps: asInt(j['intendedShareBps']).clamp(0, 10000).toInt(),
        notes: asString(j['notes']),
        assetAssignments:
            (j['assetAssignments'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .map((m) =>
                    AssetAssignment.fromJson(Map<String, dynamic>.from(m)))
                .where((a) => a.assetId.isNotEmpty && a.shareBps > 0)
                .toList(),
        legacyTerms: (j['legacyTerms'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .where((s) => s.trim().isNotEmpty)
            .toList(),
      );

  BeneficiaryRecord copyWith({
    String? name,
    String? relationship,
    int? intendedShareBps,
    String? notes,
    List<AssetAssignment>? assetAssignments,
    List<String>? legacyTerms,
  }) =>
      BeneficiaryRecord(
        id: id,
        name: name ?? this.name,
        relationship: relationship ?? this.relationship,
        intendedShareBps: intendedShareBps ?? this.intendedShareBps,
        notes: notes ?? this.notes,
        assetAssignments: assetAssignments ?? this.assetAssignments,
        legacyTerms: legacyTerms ?? this.legacyTerms,
      );
}

class ValuationRecord {
  final String id;
  final String assetId;
  final int fullValueUgx;
  final DateTime asOf;
  final String source;
  final String notes;
  const ValuationRecord({required this.id,required this.assetId,required this.fullValueUgx,
    required this.asOf,required this.source,this.notes=''});
  Json toJson()=>{'id':id,'assetId':assetId,'fullValueUgx':fullValueUgx,
    'asOf':asOf.toIso8601String(),'source':source,'notes':notes};
  factory ValuationRecord.fromJson(Json j)=>ValuationRecord(id:asString(j['id']),
    assetId:asString(j['assetId']),fullValueUgx:asInt(j['fullValueUgx']),
    asOf:readDate(j['asOf']),source:asString(j['source']),notes:asString(j['notes']));
}

class NotificationOptions {
  final bool upcomingReminders;
  final bool expiringDocuments;
  final bool staleValuations;
  const NotificationOptions({this.upcomingReminders=true,
    this.expiringDocuments=true,this.staleValuations=true});
  Json toJson()=>{'upcomingReminders':upcomingReminders,
    'expiringDocuments':expiringDocuments,'staleValuations':staleValuations};
  factory NotificationOptions.fromJson(Json j)=>NotificationOptions(
    upcomingReminders:j['upcomingReminders']!=false,
    expiringDocuments:j['expiringDocuments']!=false,
    staleValuations:j['staleValuations']!=false);
  NotificationOptions copyWith({bool? upcomingReminders,bool? expiringDocuments,
    bool? staleValuations})=>NotificationOptions(
      upcomingReminders:upcomingReminders??this.upcomingReminders,
      expiringDocuments:expiringDocuments??this.expiringDocuments,
      staleValuations:staleValuations??this.staleValuations);
}
