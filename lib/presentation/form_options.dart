import '../domain/models.dart';

/// Sentinel shared by all selectable fields that support a custom "Other…"
/// value when the user's choice is not in the curated list.
const String kOtherOptionValue = '__other__';

/// Known relationship options for Trusted Contacts (continuity & advisory roles).
const List<String> kContactRelationships = [
  'Spouse',
  'Child',
  'Parent',
  'Sibling',
  'Extended family',
  'Legal counsel / Advocate',
  'Financial advisor',
  'Accountant / Auditor',
  'Executor / Trustee',
  'Business partner',
  'SACCO officer',
  'Trusted friend',
];

/// Known relationship options for Legacy / Estate Beneficiaries.
const List<String> kBeneficiaryRelationships = [
  'Spouse',
  'Son',
  'Daughter',
  'Child',
  'Parent',
  'Brother',
  'Sister',
  'Grandchild',
  'Niece / Nephew',
  'Dependent',
  'Family trust',
  'Charity / Foundation',
];

/// Supported ISO 4217 currencies with readable display names.
const Map<String, String> kCurrencyDirectory = {
  'UGX': 'UGX — Ugandan Shilling',
  'USD': 'USD — US Dollar',
  'EUR': 'EUR — Euro',
  'GBP': 'GBP — British Pound',
  'KES': 'KES — Kenyan Shilling',
  'TZS': 'TZS — Tanzanian Shilling',
  'RWF': 'RWF — Rwandan Franc',
  'ZAR': 'ZAR — South African Rand',
  'AED': 'AED — UAE Dirham',
  'CAD': 'CAD — Canadian Dollar',
  'AUD': 'AUD — Australian Dollar',
  'CHF': 'CHF — Swiss Franc',
};

/// Foreign currencies commonly quoted against UGX on the FX reference screen.
const List<String> kForeignCurrencies = [
  'USD',
  'EUR',
  'GBP',
  'KES',
  'TZS',
  'RWF',
  'ZAR',
  'AED',
  'CAD',
  'AUD',
  'CHF',
];

/// Curated sources for manually recorded FX reference rates.
const List<String> kFxRateSources = [
  'Bank of Uganda (BoU)',
  'Commercial bank rate',
  'Forex bureau',
  'Mobile money / transfer rate',
  'Investment / broker statement',
  'Personal estimate',
];

/// Curated sources for asset valuation records.
const List<String> kValuationSources = [
  'Official bank / fund statement',
  'Certified appraisal / valuer',
  'Exchange / market quote',
  'SACCO member statement',
  'Land / tax registry assessment',
  'Owner estimate',
];

/// Curated collateral / security types for liabilities and loans.
const List<String> kCollateralTypes = [
  'Unsecured (no collateral)',
  'Land / property title',
  'Vehicle logbook',
  'Fixed deposit / savings pledge',
  'SACCO shares / guarantors',
  'Salary assignment',
  'Investment / treasury pledge',
];

/// Monthly repayment day options (1–28 + end of month).
const List<int> kPaymentDays = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14,
  15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28,
];

String paymentDayLabel(int day) {
  if (day == 31) return 'Last day of month';
  final suffix = switch (day % 10) {
    1 when day != 11 => 'st',
    2 when day != 12 => 'nd',
    3 when day != 13 => 'rd',
    _ => 'th',
  };
  return '$day$suffix of every month';
}

/// Curated account / sub-account role presets for investments and savings.
const List<String> kAccountLabelPresets = [
  'Main',
  'SUB ACCOUNT 001',
  'SUB ACCOUNT 002',
  'SUB ACCOUNT 003',
  'Joint Account',
  'Child / Education Sub-Account',
  'Emergency Reserve',
  'Fixed Term Deposit',
  'Retirement Account',
];

/// Curated wealth goal types for quick setup.
const List<String> kGoalCategories = [
  'Emergency fund',
  'Education / Children',
  'Land / Property purchase',
  'Retirement',
  'Investment milestone',
  'Business capital',
  'Debt freedom',
  'Family / Travel milestone',
];

/// Curated reminder categories for quick creation.
const List<String> kReminderTypes = [
  'Bond / T-Bill maturity',
  'Loan repayment due',
  'Insurance policy renewal',
  'Rent collection',
  'SACCO contribution',
  'Tax / URA filing',
  'Document renewal',
  'Portfolio valuation review',
];

/// Curated document record categories.
const List<String> kDocumentCategories = [
  'Property',
  'Investment',
  'Insurance',
  'Identity',
  'Tax',
  'Legal',
  'Banking',
];

/// Human-readable display label for [EventKind].
String eventKindLabel(EventKind kind) => switch (kind) {
      EventKind.contribution => 'Contribution / Deposit',
      EventKind.withdrawal => 'Withdrawal',
      EventKind.dividend => 'Dividend received',
      EventKind.interest => 'Interest credited',
      EventKind.rent => 'Rental income',
      EventKind.fee => 'Fee / Charge',
      EventKind.tax => 'Tax paid',
      EventKind.expense => 'Expense',
      EventKind.transfer => 'Internal transfer',
      EventKind.adjustment => 'Valuation adjustment',
      EventKind.reversal => 'Reversal',
    };

/// Human-readable display label for [ContributionFrequency].
String contributionFrequencyLabel(ContributionFrequency freq) => switch (freq) {
      ContributionFrequency.weekly => 'Weekly',
      ContributionFrequency.monthly => 'Monthly',
      ContributionFrequency.quarterly => 'Quarterly',
      ContributionFrequency.annually => 'Annually',
    };

/// Structured protective legacy term / covenant selectable for beneficiaries
/// and per-asset assignments.
class LegacyTermSpec {
  final String title;
  final String category;
  final String summary;
  const LegacyTermSpec({
    required this.title,
    required this.category,
    required this.summary,
  });
}

/// Comprehensive directory of 20 protective legacy Terms & Conditions grouped
/// by Preservation, Legal/Creditor Protection, and Income/Governance.
const List<LegacyTermSpec> kLegacyTermsCatalog = [
  // ── Asset Preservation & Anti-Disposal ───────────────────────────────────
  LegacyTermSpec(
    title: 'No Sale / Non-Alienation',
    category: 'Asset Preservation',
    summary:
        'Asset must not be sold, transferred, or alienated outside the family.',
  ),
  LegacyTermSpec(
    title: 'No Mortgage / No Collateral Pledge',
    category: 'Asset Preservation',
    summary:
        'Asset may not be mortgaged, charged, or pledged as security for any loan.',
  ),
  LegacyTermSpec(
    title: 'No Partition / Keep Intact',
    category: 'Asset Preservation',
    summary:
        'Land or real estate must remain undivided and managed collectively.',
  ),
  LegacyTermSpec(
    title: 'Family Lineage Retention',
    category: 'Asset Preservation',
    summary:
        'Ownership must pass strictly to direct descendants within the family lineage.',
  ),
  LegacyTermSpec(
    title: 'Right of First Refusal (Family)',
    category: 'Asset Preservation',
    summary:
        'If disposal is ever unanimously approved by trustees, family members hold first right to buy.',
  ),

  // ── Legal, Dispute & Creditor Protection ─────────────────────────────────
  LegacyTermSpec(
    title: 'No Litigation / Mediation First',
    category: 'Legal & Creditor Protection',
    summary:
        'Disputes must be settled via family council or formal mediation before court action.',
  ),
  LegacyTermSpec(
    title: 'Creditor & Debt Shield (Spendthrift)',
    category: 'Legal & Creditor Protection',
    summary:
        'Protects beneficiary allocation from third-party personal creditors or debt attachment.',
  ),
  LegacyTermSpec(
    title: 'Matrimonial / Spousal Claim Exclusion',
    category: 'Legal & Creditor Protection',
    summary:
        'Designated as separate personal heritage property excluded from external marital claims.',
  ),
  LegacyTermSpec(
    title: 'No-Contest Clause (No Legal Challenge)',
    category: 'Legal & Creditor Protection',
    summary:
        'Discourages ungrounded legal contestation of documented estate wishes.',
  ),
  LegacyTermSpec(
    title: 'Trustee / Executor Oversight Required',
    category: 'Legal & Creditor Protection',
    summary:
        'Major structural, lease, or disposal decisions require written trustee/executor approval.',
  ),

  // ── Income, Custody & Governance ─────────────────────────────────────────
  LegacyTermSpec(
    title: 'Income / Yield Only (Preserve Principal)',
    category: 'Income & Governance',
    summary:
        'Beneficiary receives rent, dividends, or interest while underlying capital stays intact.',
  ),
  LegacyTermSpec(
    title: 'Education & Healthcare Priority',
    category: 'Income & Governance',
    summary:
        'Proceeds prioritized for tuition, higher education, vocational training, and medical care.',
  ),
  LegacyTermSpec(
    title: 'Age Milestone Release',
    category: 'Income & Governance',
    summary:
        'Full control transfers only after the beneficiary reaches the designated maturity age.',
  ),
  LegacyTermSpec(
    title: 'Staged / Phased Distribution',
    category: 'Income & Governance',
    summary:
        'Released in structured tranches (e.g. 25% at 21, 25% at 25, 50% at 30) to safeguard wealth.',
  ),
  LegacyTermSpec(
    title: 'Guardian Management Until Maturity',
    category: 'Income & Governance',
    summary:
        'Administered by appointed guardian or trustee while beneficiary is a minor.',
  ),
  LegacyTermSpec(
    title: 'Co-Beneficiary Unanimous Consent',
    category: 'Income & Governance',
    summary:
        'Requires joint written consent of all assigned co-beneficiaries for major asset changes.',
  ),
  LegacyTermSpec(
    title: 'Maintenance, Rates & Insurance Upkeep',
    category: 'Income & Governance',
    summary:
        'Property rates, ground rent, maintenance, and insurance must be funded first from income.',
  ),
  LegacyTermSpec(
    title: 'Mandatory Reinvestment of Surplus Returns',
    category: 'Income & Governance',
    summary:
        'A designated share of annual dividends or interest must be reinvested to compound family wealth.',
  ),
  LegacyTermSpec(
    title: 'Business Governance / Voting Charter',
    category: 'Income & Governance',
    summary:
        'Company or SACCO shares remain bound by family governance and voting agreements.',
  ),
  LegacyTermSpec(
    title: 'Family Foundation / Community Stewardship',
    category: 'Income & Governance',
    summary:
        'Portion dedicated to family scholarship, welfare reserve, or charitable stewardship.',
  ),
];

/// Recommended vesting / release ages for legacy asset assignments.
const List<int> kLegacyReleaseAges = [18, 21, 25, 30, 35];
