import 'models.dart';

/// Statutory and scheme types for Social Security & Pension assets.
/// Reference: National Social Security Fund (NSSF) Uganda — https://www.nssfug.org/
/// and NSSF Amendment Act, 2022 & Voluntary Regulations (Smartlife Flexi & Fixed).
enum SocialSecurityScheme {
  nssfMandatory,
  nssfSmartlife,
  nssfSmartlifeFixed,
  occupationalPension,
  publicServicePension,
  privateRetirement,
}

String socialSecuritySchemeCode(SocialSecurityScheme s) => switch (s) {
      SocialSecurityScheme.nssfMandatory => 'nssf_mandatory',
      SocialSecurityScheme.nssfSmartlife => 'nssf_smartlife',
      SocialSecurityScheme.nssfSmartlifeFixed => 'nssf_smartlife_fixed',
      SocialSecurityScheme.occupationalPension => 'occupational_pension',
      SocialSecurityScheme.publicServicePension => 'public_service_pension',
      SocialSecurityScheme.privateRetirement => 'private_retirement',
    };

SocialSecurityScheme parseSocialSecurityScheme(
  String raw, {
  String category = '',
  String institution = '',
}) {
  switch (raw.trim().toLowerCase()) {
    case 'nssf_mandatory':
      return SocialSecurityScheme.nssfMandatory;
    case 'nssf_smartlife':
      return SocialSecurityScheme.nssfSmartlife;
    case 'nssf_smartlife_fixed':
      return SocialSecurityScheme.nssfSmartlifeFixed;
    case 'occupational_pension':
      return SocialSecurityScheme.occupationalPension;
    case 'public_service_pension':
      return SocialSecurityScheme.publicServicePension;
    case 'private_retirement':
      return SocialSecurityScheme.privateRetirement;
  }
  final haystack = '$category $institution'.toLowerCase();
  if (haystack.contains('smartlife fixed') ||
      (haystack.contains('smartlife') && haystack.contains('fixed'))) {
    return SocialSecurityScheme.nssfSmartlifeFixed;
  }
  if (haystack.contains('smartlife') || haystack.contains('flexi')) {
    return SocialSecurityScheme.nssfSmartlife;
  }
  if (haystack.contains('nssf')) {
    return SocialSecurityScheme.nssfMandatory;
  }
  if (haystack.contains('public service') || haystack.contains('government')) {
    return SocialSecurityScheme.publicServicePension;
  }
  if (haystack.contains('private') ||
      haystack.contains('mazima') ||
      haystack.contains('umbrella')) {
    return SocialSecurityScheme.privateRetirement;
  }
  if (haystack.contains('occupational') ||
      haystack.contains('urbra') ||
      haystack.contains('employer')) {
    return SocialSecurityScheme.occupationalPension;
  }
  return SocialSecurityScheme.nssfMandatory;
}

String socialSecuritySchemeLabel(SocialSecurityScheme s) => switch (s) {
      SocialSecurityScheme.nssfMandatory => 'NSSF Uganda — Mandatory (15%)',
      SocialSecurityScheme.nssfSmartlife =>
        'NSSF Smartlife Flexi (Voluntary · Unit Trust style)',
      SocialSecurityScheme.nssfSmartlifeFixed =>
        'NSSF Smartlife Fixed (Fixed Term · Unit Trust style)',
      SocialSecurityScheme.occupationalPension =>
        'Occupational / Employer Pension (URBRA)',
      SocialSecurityScheme.publicServicePension =>
        'Public Service / Government Pension',
      SocialSecurityScheme.privateRetirement =>
        'Private / Umbrella Retirement Scheme',
    };

/// Statutory NSSF Uganda constants (https://www.nssfug.org/ & Amendment Act 2022).
const int kNssfAgeBenefitYears = 55;
const int kNssfWithdrawalBenefitAge = 50;
const int kNssfWithdrawalUnemployedMonths = 12;
const int kNssfMidtermStandardAge = 45;
const int kNssfMidtermStandardBps = 2000; // 20%
const int kNssfMidtermDisabilityAge = 40;
const int kNssfMidtermDisabilityBps = 5000; // 50%
const int kNssfMidtermMinContributionMonths = 120; // 10 years
const int kNssfEmigrationUnemployedMonths = 3;
const int kNssfSmartlifeLockInMonths = 12; // 1-year habit term (early exit permitted net of cost)

/// Eligibility state of an individual statutory/scheme withdrawal term.
enum WithdrawalTermStatus {
  /// All criteria satisfied — funds under this rule are currently accessible.
  eligible,

  /// Time/age/contribution threshold not yet met (shows exact gap).
  pending,

  /// Conditional on a qualifying life or employment event (e.g. emigration,
  /// invalidity, exempted service, survivors).
  conditional,
}

/// Evaluation of a single NSSF Uganda or Pension withdrawal benefit term.
class WithdrawalTermEvaluation {
  final String code;
  final String title;
  final String statutoryRule;
  final int accessBps; // 2000 = 20%, 5000 = 50%, 10000 = 100%
  final int eligibleAmountUgx;
  final WithdrawalTermStatus status;
  final String statusNote;
  final List<String> requiredDocuments;
  final bool appliesToVoluntary;

  const WithdrawalTermEvaluation({
    required this.code,
    required this.title,
    required this.statutoryRule,
    required this.accessBps,
    required this.eligibleAmountUgx,
    required this.status,
    required this.statusNote,
    required this.requiredDocuments,
    this.appliesToVoluntary = false,
  });

  double get accessPercent => accessBps / 100.0;
}

/// Complete access audit separating Available / Accessible funds from
/// Restricted / Locked funds so statutory retirement savings are never
/// mistaken for immediately withdrawable cash, while Smartlife Flexi and
/// Smartlife Fixed (Unit Trust style voluntary plans under main NSSF) remain
/// tracked as withdrawable.
class SocialSecurityAccessSummary {
  final SocialSecurityScheme scheme;
  final int totalBalanceUgx;
  final int mandatoryBalanceUgx;
  final int smartlifeFlexiBalanceUgx;
  final int smartlifeFixedBalanceUgx;
  final int voluntaryBalanceUgx;
  final int availableUgx;
  final int restrictedUgx;
  final int mandatoryAvailableUgx;
  final int voluntaryAvailableUgx;
  final String activeRuleLabel;
  final String nextUnlockHeadline;
  final int? memberAgeYears;
  final int contributionMonthsEffective;
  final bool isContributionMonthsEstimated;
  final int? unemployedMonths;
  final int? smartlifeLockInMonthsCompleted;
  final DateTime? smartlifeUnlockDate;
  final List<WithdrawalTermEvaluation> terms;

  const SocialSecurityAccessSummary({
    required this.scheme,
    required this.totalBalanceUgx,
    required this.mandatoryBalanceUgx,
    required this.smartlifeFlexiBalanceUgx,
    required this.smartlifeFixedBalanceUgx,
    required this.voluntaryBalanceUgx,
    required this.availableUgx,
    required this.restrictedUgx,
    required this.mandatoryAvailableUgx,
    required this.voluntaryAvailableUgx,
    required this.activeRuleLabel,
    required this.nextUnlockHeadline,
    required this.memberAgeYears,
    required this.contributionMonthsEffective,
    required this.isContributionMonthsEstimated,
    required this.unemployedMonths,
    required this.smartlifeLockInMonthsCompleted,
    required this.smartlifeUnlockDate,
    required this.terms,
  });

  double get availableRatio =>
      totalBalanceUgx <= 0 ? 0.0 : (availableUgx / totalBalanceUgx).clamp(0, 1);

  double get restrictedRatio => totalBalanceUgx <= 0
      ? 0.0
      : (restrictedUgx / totalBalanceUgx).clamp(0, 1);

  bool get isFullyAccessible =>
      totalBalanceUgx > 0 && restrictedUgx == 0 && availableUgx == totalBalanceUgx;

  bool get isFullyRestricted => totalBalanceUgx > 0 && availableUgx == 0;

  bool get isPartiallyAccessible =>
      availableUgx > 0 && restrictedUgx > 0;

  double get contributionYearsEffective => contributionMonthsEffective / 12.0;

  List<WithdrawalTermEvaluation> get eligibleTerms =>
      terms.where((t) => t.status == WithdrawalTermStatus.eligible).toList();
}

int _completedMonthsBetween(DateTime start, DateTime end) {
  if (end.isBefore(start)) return 0;
  var months = (end.year - start.year) * 12 + (end.month - start.month);
  if (end.day < start.day) months -= 1;
  return months < 0 ? 0 : months;
}

DateTime _addMonths(DateTime date, int months) {
  final totalMonths = date.year * 12 + (date.month - 1) + months;
  final y = totalMonths ~/ 12;
  final m = (totalMonths % 12) + 1;
  final lastDayOfMonth = DateTime(y, m + 1, 0).day;
  final d = date.day > lastDayOfMonth ? lastDayOfMonth : date.day;
  return DateTime(y, m, d);
}

/// Evaluates all statutory NSSF Uganda / Smartlife / Pension withdrawal terms
/// for [asset] as of [asOf] (defaults to `DateTime.now()`), clearly separating
/// Available / Withdrawable amounts from Restricted statutory balances.
SocialSecurityAccessSummary evaluateSocialSecurityAccess(
  WealthAsset asset, {
  DateTime? asOf,
}) {
  final now = asOf ?? DateTime.now();
  final scheme = parseSocialSecurityScheme(
    asset.socialSecurityScheme,
    category: asset.category,
    institution: asset.institution,
  );
  final total = asset.attributableUgx;
  final scale = asset.ownershipBps / 10000.0;
  final age = asset.holderAgeYears(now);

  final verifiedMonths = asset.contributionMonths;
  final estimatedMonths = asset.contributionStartDate == null
      ? 0
      : _completedMonthsBetween(asset.contributionStartDate!, now);
  final contribMonths =
      (verifiedMonths != null && verifiedMonths > 0) ? verifiedMonths : estimatedMonths;
  final isContribEstimated =
      !(verifiedMonths != null && verifiedMonths > 0) &&
          asset.contributionStartDate != null;

  final unemployedMonths = asset.outOfEmploymentSince == null
      ? null
      : _completedMonthsBetween(asset.outOfEmploymentSince!, now);

  final lockStart = asset.voluntaryLockInStartDate ??
      ((scheme == SocialSecurityScheme.nssfSmartlife ||
              scheme == SocialSecurityScheme.nssfSmartlifeFixed)
          ? (asset.contributionStartDate ?? asset.acquiredAt)
          : asset.acquiredAt);
  final smartlifeMonths =
      lockStart == null ? null : _completedMonthsBetween(lockStart, now);
  final smartlifeUnlockDate = lockStart == null
      ? null
      : _addMonths(lockStart, kNssfSmartlifeLockInMonths);
  final smartlifePastOneYear =
      smartlifeMonths != null && smartlifeMonths >= kNssfSmartlifeLockInMonths;

  final fixedMaturity = asset.maturityDate ?? smartlifeUnlockDate;
  final fixedMatured =
      fixedMaturity != null && !now.isBefore(fixedMaturity);

  final terms = <WithdrawalTermEvaluation>[];

  // ── 1. Standalone or Sub-Account: NSSF Smartlife Flexi (Unit Trust style) ─
  if (scheme == SocialSecurityScheme.nssfSmartlife) {
    final monthsLeft = smartlifeMonths == null
        ? null
        : (kNssfSmartlifeLockInMonths - smartlifeMonths).clamp(0, 12);
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_smartlife_flexi',
        title: 'NSSF Smartlife Flexi (Voluntary · Unit Trust style)',
        statutoryRule:
            'Goal-driven voluntary savings under your main NSSF account (UGX 5,000 min; daily returns credited monthly, starting 3 days after deposit). Operates like a Unit Trust — withdrawable; penalty-free after 12 months, early exit permitted net of withdrawal cost (nssfug.org).',
        accessBps: 10000,
        eligibleAmountUgx: total,
        status: WithdrawalTermStatus.eligible,
        statusNote: lockStart == null
            ? 'Withdrawable like a Unit Trust (100% accessible). Record start date to track 12-month penalty-free milestone.'
            : smartlifePastOneYear
                ? '12-month term completed ($smartlifeMonths mos) — 100% withdrawable with no exit penalty.'
                : 'Withdrawable like a Unit Trust (early exit net of cost). $monthsLeft ${monthsLeft == 1 ? 'month' : 'months'} until penalty-free exit on ${_fmtDay(smartlifeUnlockDate!)}.',
        requiredDocuments: const [
          'Valid National ID (NIN) / Passport',
          'NSSFGO app / *254# or NSSF branch withdrawal request',
          'Verified personal bank account or Mobile Money details',
        ],
        appliesToVoluntary: true,
      ),
    );
    return SocialSecurityAccessSummary(
      scheme: scheme,
      totalBalanceUgx: total,
      mandatoryBalanceUgx: 0,
      smartlifeFlexiBalanceUgx: total,
      smartlifeFixedBalanceUgx: 0,
      voluntaryBalanceUgx: total,
      availableUgx: total,
      restrictedUgx: 0,
      mandatoryAvailableUgx: 0,
      voluntaryAvailableUgx: total,
      activeRuleLabel: smartlifePastOneYear
          ? 'Smartlife Flexi · Penalty-Free Access (100%)'
          : 'Smartlife Flexi · Withdrawable (Unit Trust)',
      nextUnlockHeadline: smartlifePastOneYear
          ? '100% withdrawable penalty-free (12-month term complete)'
          : (smartlifeUnlockDate != null
              ? 'Withdrawable now (early exit net of cost) · Penalty-free on ${_fmtDay(smartlifeUnlockDate)}'
              : 'Withdrawable like a Unit Trust · Set start date to track penalty-free milestone'),
      memberAgeYears: age,
      contributionMonthsEffective: contribMonths,
      isContributionMonthsEstimated: isContribEstimated,
      unemployedMonths: unemployedMonths,
      smartlifeLockInMonthsCompleted: smartlifeMonths,
      smartlifeUnlockDate: smartlifeUnlockDate,
      terms: terms,
    );
  }

  // ── 2. Standalone or Sub-Account: NSSF Smartlife Fixed (Fixed Term) ──────
  if (scheme == SocialSecurityScheme.nssfSmartlifeFixed) {
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_smartlife_fixed',
        title: 'NSSF Smartlife Fixed (Fixed Term · Unit Trust style)',
        statutoryRule:
            'Fixed-term voluntary plan under your main NSSF account earning competitive daily returns. Operates like a fixed-term Unit Trust — withdrawable penalty-free on/after maturity; early liquidation before maturity permitted net of exit cost.',
        accessBps: 10000,
        eligibleAmountUgx: total,
        status: WithdrawalTermStatus.eligible,
        statusNote: fixedMaturity == null
            ? 'Withdrawable like a Unit Trust (100% accessible). Set fixed maturity date to track penalty-free exit.'
            : fixedMatured
                ? 'Fixed term matured on ${_fmtDay(fixedMaturity)} — 100% withdrawable with no exit penalty.'
                : 'Withdrawable (early liquidation before maturity on ${_fmtDay(fixedMaturity)} may incur early-exit cost).',
        requiredDocuments: const [
          'Valid National ID (NIN) / Passport',
          'NSSFGO app / *254# or NSSF branch withdrawal request',
          'Verified personal bank account or Mobile Money details',
        ],
        appliesToVoluntary: true,
      ),
    );
    return SocialSecurityAccessSummary(
      scheme: scheme,
      totalBalanceUgx: total,
      mandatoryBalanceUgx: 0,
      smartlifeFlexiBalanceUgx: 0,
      smartlifeFixedBalanceUgx: total,
      voluntaryBalanceUgx: total,
      availableUgx: total,
      restrictedUgx: 0,
      mandatoryAvailableUgx: 0,
      voluntaryAvailableUgx: total,
      activeRuleLabel: fixedMatured
          ? 'Smartlife Fixed · Matured (100%)'
          : 'Smartlife Fixed · Withdrawable (Fixed Term)',
      nextUnlockHeadline: fixedMatured
          ? 'Fixed term matured — 100% withdrawable penalty-free'
          : (fixedMaturity != null
              ? 'Withdrawable now (early exit net of cost) · Matures on ${_fmtDay(fixedMaturity)}'
              : 'Withdrawable like a fixed-term Unit Trust · Set maturity date to track penalty-free exit'),
      memberAgeYears: age,
      contributionMonthsEffective: contribMonths,
      isContributionMonthsEstimated: isContribEstimated,
      unemployedMonths: unemployedMonths,
      smartlifeLockInMonthsCompleted: smartlifeMonths,
      smartlifeUnlockDate: fixedMaturity,
      terms: terms,
    );
  }

  // ── Compute Mandatory vs Smartlife Flexi / Fixed portions under Main NSSF ─
  final rawFlexi =
      ((asset.voluntaryBalanceUgx ?? 0) * scale).round().clamp(0, total);
  final rawFixed = ((asset.smartlifeFixedBalanceUgx ?? 0) * scale)
      .round()
      .clamp(0, (total - rawFlexi).clamp(0, total));
  final rawVoluntary = rawFlexi + rawFixed;
  final mandatory = (total - rawVoluntary).clamp(0, total);
  final midtermAlreadyWithdrawn =
      ((asset.midtermWithdrawnUgx ?? 0) * scale).round().clamp(0, 1 << 62);

  // Under NSSF Uganda, Smartlife Flexi and Smartlife Fixed are Unit Trust style
  // voluntary plans that can be withdrawn (not locked under mandatory statutory rules).
  final voluntaryAvailable = scheme == SocialSecurityScheme.nssfMandatory
      ? rawVoluntary
      : (smartlifePastOneYear ? rawVoluntary : 0);

  if (scheme == SocialSecurityScheme.nssfMandatory) {
    // 1. Age Benefit (Age 55+, 100%)
    final ageEligible = age != null && age >= kNssfAgeBenefitYears;
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_age_benefit',
        title: 'Age Benefit (Retirement)',
        statutoryRule:
            'Attained 55 years of age (whether still actively employed or retired) — 100% of accrued mandatory savings.',
        accessBps: 10000,
        eligibleAmountUgx: ageEligible ? mandatory : 0,
        status: ageEligible
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.pending,
        statusNote: age == null
            ? 'Add member Date of Birth to track statutory retirement at age 55.'
            : ageEligible
                ? 'Member is $age years old (≥ 55) — eligible for 100% full payout.'
                : '${kNssfAgeBenefitYears - age} ${(kNssfAgeBenefitYears - age) == 1 ? 'year' : 'years'} remaining to Age 55 full access (currently $age).',
        requiredDocuments: const [
          'Valid National ID (NIN), Passport, or Driving Permit',
          'Current passport-size photograph',
          'Bank statement / slip or bank letter confirming account details',
        ],
      ),
    );

    // 2. Withdrawal Benefit (Age 50+ AND out of regular employment ≥ 12 months, 100%)
    final withdrawalAgeOk = age != null && age >= kNssfWithdrawalBenefitAge;
    final withdrawalUnempOk =
        unemployedMonths != null && unemployedMonths >= kNssfWithdrawalUnemployedMonths;
    final withdrawalEligible = withdrawalAgeOk && withdrawalUnempOk;
    String withdrawalNote;
    if (withdrawalEligible) {
      withdrawalNote =
          'Age $age (≥ 50) & out of regular employment for $unemployedMonths months (≥ 12) — eligible for 100%.';
    } else if (age == null) {
      withdrawalNote =
          'Requires Age 50+ and ≥ 12 months out of regular employment. Add Date of Birth to track.';
    } else if (!withdrawalAgeOk) {
      withdrawalNote =
          'Requires Age 50+ (${kNssfWithdrawalBenefitAge - age} yrs remaining) and ≥ 12 months out of regular employment.';
    } else if (unemployedMonths == null) {
      withdrawalNote =
          'Age 50+ met; applies only if out of regular employment for at least 12 consecutive months.';
    } else {
      final rem = kNssfWithdrawalUnemployedMonths - unemployedMonths;
      withdrawalNote =
          'Age 50+ met; $rem more ${rem == 1 ? 'month' : 'months'} out of employment required ($unemployedMonths/12 months).';
    }
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_withdrawal_benefit',
        title: 'Withdrawal Benefit (Early Retirement)',
        statutoryRule:
            'Attained 50 years of age AND out of regular employment for at least 12 consecutive months — 100% access.',
        accessBps: 10000,
        eligibleAmountUgx: withdrawalEligible ? mandatory : 0,
        status: withdrawalEligible
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.pending,
        statusNote: withdrawalNote,
        requiredDocuments: const [
          'Disengagement / termination / end-of-contract letter from employer',
          'Valid National ID (NIN), Passport, or Driving Permit',
          'Proof of personal bank account & passport photograph',
        ],
      ),
    );

    // 3. Midterm Access — Standard (Age 45+ & ≥ 10 years / 120 months contributions, up to 20%)
    final midtermStdAgeOk = age != null && age >= kNssfMidtermStandardAge;
    final midtermContribOk = contribMonths >= kNssfMidtermMinContributionMonths;
    final midtermStdQuotaBase = mandatory + midtermAlreadyWithdrawn;
    final midtermStdGross =
        (midtermStdQuotaBase * kNssfMidtermStandardBps) ~/ 10000;
    final midtermStdAvailable = (midtermStdAgeOk && midtermContribOk)
        ? (midtermStdGross - midtermAlreadyWithdrawn).clamp(0, mandatory)
        : 0;
    final midtermStdEligible =
        midtermStdAgeOk && midtermContribOk && midtermStdAvailable > 0;
    final midtermStdExhausted =
        midtermStdAgeOk && midtermContribOk && midtermStdAvailable == 0 && midtermAlreadyWithdrawn > 0;
    String midtermStdNote;
    if (midtermStdEligible) {
      midtermStdNote = midtermAlreadyWithdrawn > 0
          ? 'Eligible (Age $age, ${(contribMonths / 12).toStringAsFixed(1)} yrs contributed). Remaining 20% quota available after prior midterm draw.'
          : 'Eligible (Age $age ≥ 45 & ${(contribMonths / 12).toStringAsFixed(1)} yrs ≥ 10 yrs) — up to 20% accessible; 80% remains restricted.';
    } else if (midtermStdExhausted) {
      midtermStdNote =
          '20% Midterm Access quota already drawn — remaining mandatory balance stays restricted until Age 55 or full-access event.';
    } else {
      final gaps = <String>[];
      if (age == null) {
        gaps.add('set Date of Birth (need Age 45+)');
      } else if (!midtermStdAgeOk) {
        gaps.add('${kNssfMidtermStandardAge - age} yrs to Age 45');
      }
      if (!midtermContribOk) {
        final remMo = kNssfMidtermMinContributionMonths - contribMonths;
        gaps.add(contribMonths == 0
            ? 'record contribution history (need 10 yrs / 120 mos)'
            : '$remMo more contribution ${remMo == 1 ? 'month' : 'months'} needed ($contribMonths/120 mos)');
      }
      midtermStdNote = 'Not yet eligible: ${gaps.join(' · ')}.';
    }
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_midterm_standard',
        title: 'Midterm Access (20% — Age 45+)',
        statutoryRule:
            'Age 45+ AND contributed for at least 10 years (120 months) — up to 20% of accrued benefits (80% stays restricted).',
        accessBps: kNssfMidtermStandardBps,
        eligibleAmountUgx: midtermStdAvailable,
        status: midtermStdEligible
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.pending,
        statusNote: midtermStdNote,
        requiredDocuments: const [
          'Valid National ID (NIN), Passport, Driving Permit, or Financial Card',
          'Current passport-size photograph',
          'Proof of personal bank account matching NSSF name',
        ],
      ),
    );

    // 4. Midterm Access — Persons with Disabilities (Age 40+ & ≥ 10 yrs + NCPD letter, up to 50%)
    final midtermDisAgeOk = age != null && age >= kNssfMidtermDisabilityAge;
    final midtermDisGross =
        (midtermStdQuotaBase * kNssfMidtermDisabilityBps) ~/ 10000;
    final midtermDisAvailable =
        (asset.hasCertifiedDisability && midtermDisAgeOk && midtermContribOk)
            ? (midtermDisGross - midtermAlreadyWithdrawn).clamp(0, mandatory)
            : 0;
    final midtermDisEligible = asset.hasCertifiedDisability &&
        midtermDisAgeOk &&
        midtermContribOk &&
        midtermDisAvailable > 0;
    String midtermDisNote;
    if (midtermDisEligible) {
      midtermDisNote =
          'Eligible (Disability certified, Age $age ≥ 40 & ${(contribMonths / 12).toStringAsFixed(1)} yrs contributed) — up to 50% accessible.';
    } else if (!asset.hasCertifiedDisability) {
      midtermDisNote =
          'Applies to members with a certified disability (National Council for Persons with Disabilities Uganda), Age 40+ & 10+ yrs contributions.';
    } else {
      final gaps = <String>[];
      if (age == null) {
        gaps.add('set Date of Birth (need Age 40+)');
      } else if (!midtermDisAgeOk) {
        gaps.add('${kNssfMidtermDisabilityAge - age} yrs to Age 40');
      }
      if (!midtermContribOk) {
        final remMo = kNssfMidtermMinContributionMonths - contribMonths;
        gaps.add('$remMo more contribution months ($contribMonths/120)');
      }
      midtermDisNote = gaps.isEmpty
          ? '50% Disability Midterm quota already drawn.'
          : 'Disability certified; pending: ${gaps.join(' · ')}.';
    }
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_midterm_disability',
        title: 'Midterm Access — Persons with Disabilities (50%)',
        statutoryRule:
            'Member with certified disability (NCPD Uganda), Age 40+, AND ≥ 10 years (120 months) contributions — up to 50% access.',
        accessBps: kNssfMidtermDisabilityBps,
        eligibleAmountUgx: midtermDisAvailable,
        status: midtermDisEligible
            ? WithdrawalTermStatus.eligible
            : (asset.hasCertifiedDisability
                ? WithdrawalTermStatus.pending
                : WithdrawalTermStatus.conditional),
        statusNote: midtermDisNote,
        requiredDocuments: const [
          'Supporting letter from National Council for Persons with Disabilities Uganda',
          'Valid National ID (NIN) / Passport & passport-size photograph',
          'Proof of personal bank account matching NSSF name',
        ],
      ),
    );

    // 5. Invalidity Benefit (100%)
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_invalidity_benefit',
        title: 'Invalidity Benefit',
        statutoryRule:
            'Permanent physical or mental incapacity causing loss of earning capacity, recommended by an NSSF-designated Doctor — 100% access.',
        accessBps: 10000,
        eligibleAmountUgx: asset.isInvalidityCertified ? mandatory : 0,
        status: asset.isInvalidityCertified
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.conditional,
        statusNote: asset.isInvalidityCertified
            ? 'Permanent incapacity certified — eligible for 100% full payout.'
            : 'Conditional benefit — available only upon permanent incapacity verified by an NSSF-designated doctor.',
        requiredDocuments: const [
          'Medical report & recommendation from an NSSF-designated Doctor',
          'Valid National ID (NIN) / Passport & passport photograph',
          'Proof of personal bank account details',
        ],
      ),
    );

    // 6. Emigration Grant (100%)
    final emigrationUnempOk =
        unemployedMonths != null && unemployedMonths >= kNssfEmigrationUnemployedMonths;
    final emigrationEligible = asset.isPermanentlyEmigrating && emigrationUnempOk;
    String emigrationNote;
    if (emigrationEligible) {
      emigrationNote =
          'Permanent exit declared & out of employment for $unemployedMonths months (≥ 3) — eligible for 100% Emigration Grant.';
    } else if (asset.isPermanentlyEmigrating) {
      final rem = unemployedMonths == null
          ? kNssfEmigrationUnemployedMonths
          : (kNssfEmigrationUnemployedMonths - unemployedMonths).clamp(0, 3);
      emigrationNote = unemployedMonths == null
          ? 'Permanent emigration marked; record date out of employment (must be ≥ 3 months with no contributions).'
          : 'Permanent emigration marked; $rem more ${rem == 1 ? 'month' : 'months'} out of employment required ($unemployedMonths/3 mos).';
    } else {
      emigrationNote =
          'Conditional — for Ugandans or expatriates permanently leaving Uganda after ≥ 3 months out of employment.';
    }
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_emigration_grant',
        title: 'Emigration Benefit (Grant)',
        statutoryRule:
            'Permanently leaving Uganda AND out of employment / stopped contributing for at least 3 months — 100% access.',
        accessBps: 10000,
        eligibleAmountUgx: emigrationEligible ? mandatory : 0,
        status: emigrationEligible
            ? WithdrawalTermStatus.eligible
            : (asset.isPermanentlyEmigrating
                ? WithdrawalTermStatus.pending
                : WithdrawalTermStatus.conditional),
        statusNote: emigrationNote,
        requiredDocuments: const [
          'Proof of permanent residence / citizenship abroad (green card, permanent visa, foreign passport)',
          'Proof of physical exit from Uganda & disengagement letter',
          'Valid Passport / ID & bank account details',
        ],
      ),
    );

    // 7. Exempted Employment Benefit (100%)
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_exempted_employment',
        title: 'Exempted Employment Benefit',
        statutoryRule:
            'Transitioned to legally exempted employment with an approved alternative scheme (UPDF, Police, Prisons, Civil Service, Govt Teaching) — 100% access.',
        accessBps: 10000,
        eligibleAmountUgx: asset.isExemptedEmployment ? mandatory : 0,
        status: asset.isExemptedEmployment
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.conditional,
        statusNote: asset.isExemptedEmployment
            ? 'Exempted public/statutory service confirmed — eligible for 100% payout.'
            : 'Conditional — applies when joining UPDF, Uganda Police, Prisons, Civil Service, or another Ministry-approved scheme.',
        requiredDocuments: const [
          'Appointment letter, warrant card, movement order, or pension card',
          'Disengagement letter from previous NSSF-contributing employer',
          'Valid National ID (NIN) & bank account proof',
        ],
      ),
    );

    // 8. Survivors' Benefit (100% to legal dependents)
    terms.add(
      WithdrawalTermEvaluation(
        code: 'nssf_survivors_benefit',
        title: "Survivors' Benefit (Legacy / Dependents)",
        statutoryRule:
            'Paid to eligible legal dependents (spouse, children, dependent parents) upon death of a contributing member — 100% access.',
        accessBps: 10000,
        eligibleAmountUgx: asset.isSurvivorsClaimActive ? mandatory : 0,
        status: asset.isSurvivorsClaimActive
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.conditional,
        statusNote: asset.isSurvivorsClaimActive
            ? "Survivors' Benefit claim active — 100% payable to verified legal dependents."
            : 'Estate continuity safeguard — link beneficiaries & store NSSF statement in Documents Vault.',
        requiredDocuments: const [
          'NIRA Death Certificate',
          'Proof of relationship (marriage / birth / baptism certificates)',
          'Letters of Administration or Grant of Probate (where required)',
          'Valid IDs & bank details of eligible dependents',
        ],
      ),
    );

    // 9. Smartlife Flexi portion under Main NSSF (Unit Trust style, withdrawable)
    if (rawFlexi > 0) {
      terms.add(
        WithdrawalTermEvaluation(
          code: 'nssf_smartlife_flexi_portion',
          title: 'Smartlife Flexi (Under Main NSSF · Unit Trust style)',
          statutoryRule:
              'Voluntary savings under main NSSF account earning daily returns credited monthly — withdrawable like a Unit Trust (penalty-free after 12 mos; early exit net of cost).',
          accessBps: 10000,
          eligibleAmountUgx: rawFlexi,
          status: WithdrawalTermStatus.eligible,
          statusNote: lockStart == null
              ? '100% withdrawable like a Unit Trust. Set start date to track 12-month penalty-free milestone.'
              : smartlifePastOneYear
                  ? '12-month term complete — 100% withdrawable penalty-free.'
                  : 'Withdrawable now (early exit net of cost) · Penalty-free on ${_fmtDay(smartlifeUnlockDate!)}.',
          requiredDocuments: const [
            'Valid National ID (NIN) & verified bank / Mobile Money details',
          ],
          appliesToVoluntary: true,
        ),
      );
    }

    // 10. Smartlife Fixed portion under Main NSSF (Fixed Term · Unit Trust style, withdrawable)
    if (rawFixed > 0) {
      terms.add(
        WithdrawalTermEvaluation(
          code: 'nssf_smartlife_fixed_portion',
          title: 'Smartlife Fixed (Under Main NSSF · Fixed Term)',
          statutoryRule:
              'Fixed-term voluntary plan under main NSSF account — withdrawable like a fixed-term Unit Trust (penalty-free on/after maturity; early liquidation net of exit cost).',
          accessBps: 10000,
          eligibleAmountUgx: rawFixed,
          status: WithdrawalTermStatus.eligible,
          statusNote: fixedMaturity == null
              ? '100% withdrawable like a fixed-term Unit Trust. Set maturity date to track penalty-free exit.'
              : fixedMatured
                  ? 'Matured on ${_fmtDay(fixedMaturity)} — 100% withdrawable penalty-free.'
                  : 'Withdrawable now (early liquidation before ${_fmtDay(fixedMaturity)} may incur exit cost).',
          requiredDocuments: const [
            'Valid National ID (NIN) & verified bank / Mobile Money details',
          ],
          appliesToVoluntary: true,
        ),
      );
    }

    // Determine best qualifying mandatory term
    WithdrawalTermEvaluation? bestMandatory;
    for (final t in terms) {
      if (t.appliesToVoluntary) continue;
      if (t.status != WithdrawalTermStatus.eligible) continue;
      if (bestMandatory == null ||
          t.eligibleAmountUgx > bestMandatory.eligibleAmountUgx) {
        bestMandatory = t;
      }
    }
    final mandatoryAvailable =
        (bestMandatory?.eligibleAmountUgx ?? 0).clamp(0, mandatory);
    final totalAvailable =
        (mandatoryAvailable + voluntaryAvailable).clamp(0, total);
    final totalRestricted = (total - totalAvailable).clamp(0, total);

    String activeRule;
    if (bestMandatory != null && voluntaryAvailable > 0) {
      activeRule = '${bestMandatory.title} + Smartlife Withdrawable';
    } else if (bestMandatory != null) {
      activeRule = bestMandatory.accessBps == 10000
          ? '${bestMandatory.title} (100%)'
          : bestMandatory.title;
    } else if (voluntaryAvailable > 0) {
      activeRule = 'Smartlife Withdrawable · Mandatory Restricted';
    } else {
      activeRule = 'Restricted Statutory Preservation';
    }

    final nextUnlock = _computeNextNssfMilestone(
      asset: asset,
      age: age,
      contribMonths: contribMonths,
      mandatoryAvailable: mandatoryAvailable,
      mandatory: mandatory,
      now: now,
    );

    return SocialSecurityAccessSummary(
      scheme: scheme,
      totalBalanceUgx: total,
      mandatoryBalanceUgx: mandatory,
      smartlifeFlexiBalanceUgx: rawFlexi,
      smartlifeFixedBalanceUgx: rawFixed,
      voluntaryBalanceUgx: rawVoluntary,
      availableUgx: totalAvailable,
      restrictedUgx: totalRestricted,
      mandatoryAvailableUgx: mandatoryAvailable,
      voluntaryAvailableUgx: voluntaryAvailable,
      activeRuleLabel: activeRule,
      nextUnlockHeadline: nextUnlock,
      memberAgeYears: age,
      contributionMonthsEffective: contribMonths,
      isContributionMonthsEstimated: isContribEstimated,
      unemployedMonths: unemployedMonths,
      smartlifeLockInMonthsCompleted: smartlifeMonths,
      smartlifeUnlockDate: smartlifeUnlockDate,
      terms: terms,
    );
  }

  // ── Other Pensions (URBRA Occupational, Public Service, Private Retirement) ─
  final retirementAge = asset.pensionRetirementAge ??
      (scheme == SocialSecurityScheme.publicServicePension ? 60 : 55);
  final earlyAge = (retirementAge - 5).clamp(45, retirementAge);
  final retEligible = age != null && age >= retirementAge;
  final earlyEligible = age != null &&
      age >= earlyAge &&
      unemployedMonths != null &&
      unemployedMonths >= 12;

  terms.addAll([
    WithdrawalTermEvaluation(
      code: 'pension_retirement_age',
      title: 'Statutory / Scheme Retirement (Age $retirementAge+)',
      statutoryRule:
          'Full retirement access upon attaining scheme retirement age ($retirementAge years).',
      accessBps: 10000,
      eligibleAmountUgx: retEligible ? mandatory : 0,
      status: retEligible
          ? WithdrawalTermStatus.eligible
          : WithdrawalTermStatus.pending,
      statusNote: age == null
          ? 'Add member Date of Birth to track retirement eligibility at age $retirementAge.'
          : retEligible
              ? 'Member is $age years old (≥ $retirementAge) — eligible for full scheme benefits.'
              : '${retirementAge - age} ${(retirementAge - age) == 1 ? 'year' : 'years'} remaining to Age $retirementAge retirement.',
      requiredDocuments: const [
        'Valid National ID (NIN) / Passport',
        'Scheme retirement claim form & trustee clearance',
        'Verified bank account details',
      ],
    ),
    WithdrawalTermEvaluation(
      code: 'pension_early_exit',
      title: 'Early Retirement / Cessation of Employment (Age $earlyAge+)',
      statutoryRule:
          'Access upon reaching age $earlyAge+ after leaving scheme employment for ≥ 12 months (subject to URBRA preservation rules).',
      accessBps: 10000,
      eligibleAmountUgx: earlyEligible ? mandatory : 0,
      status: earlyEligible
          ? WithdrawalTermStatus.eligible
          : WithdrawalTermStatus.pending,
      statusNote: earlyEligible
          ? 'Age $age (≥ $earlyAge) & $unemployedMonths months out of employment — early exit eligible.'
          : 'Requires Age $earlyAge+ and ≥ 12 months out of scheme employment.',
      requiredDocuments: const [
        'Employer disengagement letter & trustee approval',
        'Valid National ID (NIN) & bank account proof',
      ],
    ),
    WithdrawalTermEvaluation(
      code: 'pension_invalidity',
      title: 'Ill-Health / Invalidity Release',
      statutoryRule:
          'Full access upon certified permanent medical incapacity preventing continued employment.',
      accessBps: 10000,
      eligibleAmountUgx: asset.isInvalidityCertified ? mandatory : 0,
      status: asset.isInvalidityCertified
          ? WithdrawalTermStatus.eligible
          : WithdrawalTermStatus.conditional,
      statusNote: asset.isInvalidityCertified
          ? 'Permanent medical incapacity certified — 100% accessible.'
          : 'Conditional on certified permanent incapacity.',
      requiredDocuments: const [
        'Certified medical board report',
        'Scheme claim form & ID',
      ],
    ),
    WithdrawalTermEvaluation(
      code: 'pension_emigration',
      title: 'Permanent Emigration Release',
      statutoryRule:
          'Access upon permanent relocation outside the scheme jurisdiction (subject to URBRA rules).',
      accessBps: 10000,
      eligibleAmountUgx: asset.isPermanentlyEmigrating ? mandatory : 0,
      status: asset.isPermanentlyEmigrating
          ? WithdrawalTermStatus.eligible
          : WithdrawalTermStatus.conditional,
      statusNote: asset.isPermanentlyEmigrating
          ? 'Permanent emigration confirmed — eligible for release.'
          : 'Conditional on permanent emigration with supporting documentation.',
      requiredDocuments: const [
        'Proof of permanent residence / relocation abroad',
        'Valid Passport & scheme clearance',
      ],
    ),
    WithdrawalTermEvaluation(
      code: 'pension_survivors',
      title: "Death / Survivors' Benefit",
      statutoryRule:
          'Payable to nominated beneficiaries / legal estate upon death of the member.',
      accessBps: 10000,
      eligibleAmountUgx: asset.isSurvivorsClaimActive ? mandatory : 0,
      status: asset.isSurvivorsClaimActive
          ? WithdrawalTermStatus.eligible
          : WithdrawalTermStatus.conditional,
      statusNote: asset.isSurvivorsClaimActive
          ? "Survivors' claim active — 100% payable to legal dependents."
          : 'Ensure beneficiary nomination form is current with scheme trustees.',
      requiredDocuments: const [
        'Death certificate & proof of beneficiary identity',
        'Letters of Administration / Probate (if applicable)',
      ],
    ),
  ]);

  if (rawVoluntary > 0) {
    terms.add(
      WithdrawalTermEvaluation(
        code: 'pension_voluntary',
        title: 'Voluntary Additional Contributions',
        statutoryRule:
            'Additional voluntary contributions unlocked after 12-month initial lock-in.',
        accessBps: 10000,
        eligibleAmountUgx: voluntaryAvailable,
        status: smartlifePastOneYear
            ? WithdrawalTermStatus.eligible
            : WithdrawalTermStatus.pending,
        statusNote: smartlifePastOneYear
            ? 'Voluntary balance unlocked and accessible.'
            : 'Voluntary balance locked until 12-month term completes.',
        requiredDocuments: const ['Valid ID & withdrawal instruction'],
        appliesToVoluntary: true,
      ),
    );
  }

  WithdrawalTermEvaluation? best;
  for (final t in terms) {
    if (t.appliesToVoluntary) continue;
    if (t.status == WithdrawalTermStatus.eligible &&
        (best == null || t.eligibleAmountUgx > best.eligibleAmountUgx)) {
      best = t;
    }
  }
  final mandatoryAvail = (best?.eligibleAmountUgx ?? 0).clamp(0, mandatory);
  final totalAvail = (mandatoryAvail + voluntaryAvailable).clamp(0, total);
  final totalRestr = (total - totalAvail).clamp(0, total);

  return SocialSecurityAccessSummary(
    scheme: scheme,
    totalBalanceUgx: total,
    mandatoryBalanceUgx: mandatory,
    smartlifeFlexiBalanceUgx: rawFlexi,
    smartlifeFixedBalanceUgx: rawFixed,
    voluntaryBalanceUgx: rawVoluntary,
    availableUgx: totalAvail,
    restrictedUgx: totalRestr,
    mandatoryAvailableUgx: mandatoryAvail,
    voluntaryAvailableUgx: voluntaryAvailable,
    activeRuleLabel: best != null
        ? '${best.title} (100%)'
        : (voluntaryAvailable > 0
            ? 'Voluntary Unlocked · Pension Preserved'
            : 'Preserved Until Age $retirementAge'),
    nextUnlockHeadline: best != null
        ? 'Eligible for full retirement/scheme payout'
        : (age == null
            ? 'Add member Date of Birth to track Age $retirementAge unlock'
            : '${(retirementAge - age).clamp(0, 100)} years to Age $retirementAge retirement'),
    memberAgeYears: age,
    contributionMonthsEffective: contribMonths,
    isContributionMonthsEstimated: isContribEstimated,
    unemployedMonths: unemployedMonths,
    smartlifeLockInMonthsCompleted: smartlifeMonths,
    smartlifeUnlockDate: smartlifeUnlockDate,
    terms: terms,
  );
}

String _computeNextNssfMilestone({
  required WealthAsset asset,
  required int? age,
  required int contribMonths,
  required int mandatoryAvailable,
  required int mandatory,
  required DateTime now,
}) {
  if (mandatory <= 0 || mandatoryAvailable >= mandatory) {
    return '100% of mandatory NSSF savings are eligible for access';
  }
  if (age == null) {
    return 'Add Date of Birth & contribution history to track Age 45 Midterm & Age 55 unlock';
  }
  if (mandatoryAvailable > 0) {
    final yrsTo55 = (kNssfAgeBenefitYears - age).clamp(0, 100);
    return 'Remaining mandatory balance unlocks at Age 55 ($yrsTo55 ${yrsTo55 == 1 ? 'year' : 'years'} left) or Age 50 after 12 mos out of work';
  }
  final targetMidtermAge = asset.hasCertifiedDisability
      ? kNssfMidtermDisabilityAge
      : kNssfMidtermStandardAge;
  final targetMidtermPct = asset.hasCertifiedDisability ? '50%' : '20%';
  final yrsToMid = (targetMidtermAge - age).clamp(0, 100);
  final mosLeft = (kNssfMidtermMinContributionMonths - contribMonths).clamp(0, 120);
  if (yrsToMid > 0 && mosLeft > 0) {
    return '$targetMidtermPct Midterm unlocks in $yrsToMid ${yrsToMid == 1 ? 'yr' : 'yrs'} (Age $targetMidtermAge) & $mosLeft more contribution mos';
  }
  if (yrsToMid > 0) {
    return '$targetMidtermPct Midterm unlocks at Age $targetMidtermAge ($yrsToMid ${yrsToMid == 1 ? 'yr' : 'yrs'} left) · 10-yr contribution rule met';
  }
  if (mosLeft > 0) {
    return 'Age $targetMidtermAge+ met · $mosLeft more contribution ${mosLeft == 1 ? 'month' : 'months'} to unlock $targetMidtermPct Midterm';
  }
  final yrsTo55 = (kNssfAgeBenefitYears - age).clamp(0, 100);
  return 'Full mandatory balance unlocks at Age 55 ($yrsTo55 ${yrsTo55 == 1 ? 'year' : 'years'} left)';
}

String _fmtDay(DateTime d) {
  const m = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day.toString().padLeft(2, '0')} ${m[d.month - 1]} ${d.year}';
}
