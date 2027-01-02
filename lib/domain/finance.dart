import 'models.dart';
import 'social_security.dart';

/// Financial aggregation is intentionally simple and verifiable. It never
/// presents invented performance returns or treats an estimate as a cash gain.
class WealthTotals {
  final int investments;
  final int property;
  final int savings;
  final int socialSecurity;
  final int other;
  final int liabilities;
  /// Gross assets whose access is restricted under statutory/pension lock-in
  /// terms (e.g. locked NSSF Uganda mandatory or 12-month Smartlife Flexi
  /// balances). Kept explicitly separate so restricted retirement funds are
  /// never confused with available wealth.
  final int restrictedAssets;
  const WealthTotals({
    required this.investments,
    required this.property,
    required this.savings,
    this.socialSecurity = 0,
    required this.other,
    required this.liabilities,
    this.restrictedAssets = 0,
  });
  int get grossAssets =>
      investments + property + savings + socialSecurity + other;
  /// Portion of gross assets not locked by statutory social security / pension
  /// withdrawal restrictions.
  int get availableAssets => (grossAssets - restrictedAssets).clamp(0, grossAssets);
  int get netWorth => grossAssets - liabilities;
  /// Net worth excluding restricted/locked social security & pension balances.
  int get accessibleNetWorth => availableAssets - liabilities;
}

WealthTotals computeTotals(
  Iterable<WealthAsset> allAssets,
  Iterable<Liability> allDebts, {
  Iterable<FxRate> fxRates = const [],
  DateTime? asOf,
}) {
  final effectiveAt = asOf ?? DateTime.now();
  int inUgx(int amount, String currency) {
    if (currency.toUpperCase() == 'UGX' || fxRates.isEmpty) return amount;
    return convertToUgx(amount, currency, effectiveAt, fxRates) ?? amount;
  }

  var investments = 0, property = 0, savings = 0, socialSecurity = 0, other = 0;
  var restrictedAssets = 0;
  for (final asset in allAssets) {
    if (asset.archived) continue;
    final v = inUgx(asset.attributableUgx, asset.currency);
    switch (asset.kind) {
      case AssetKind.investment:
        investments += v;
      case AssetKind.property:
        property += v;
      case AssetKind.savings:
        savings += v;
      case AssetKind.socialSecurity:
        socialSecurity += v;
        final access = evaluateSocialSecurityAccess(asset, asOf: effectiveAt);
        restrictedAssets += inUgx(access.restrictedUgx, asset.currency);
      case AssetKind.other:
        other += v;
    }
  }
  final debts = allDebts
      .where((x) => !x.archived)
      .fold<int>(0, (a, x) => a + inUgx(x.attributableUgx, x.currency));
  return WealthTotals(
      investments: investments,
      property: property,
      savings: savings,
      socialSecurity: socialSecurity,
      other: other,
      liabilities: debts,
      restrictedAssets: restrictedAssets);
}

/// Property equity is a *display subtotal* only. Never pass this subtotal into
/// computeTotals: linked mortgages are already included in allDebts.
int propertyEquity(WealthAsset property,Iterable<Liability> liabilities) {
  final debt=liabilities.where((x)=>!x.archived && x.propertyId==property.id)
      .fold<int>(0,(a,x)=>a+x.attributableUgx);
  return property.attributableUgx - debt;
}

bool eventIsReversed(LedgerEvent event,Iterable<LedgerEvent> ledger)=>
    ledger.any((x)=>x.kind==EventKind.reversal && x.reversalOf==event.id);

int realizedIncome(Iterable<LedgerEvent> all) {
  final list=all.toList();
  return list.where((x)=>!eventIsReversed(x,list) && x.kind!=EventKind.reversal)
      .fold<int>(0,(sum,x)=>sum + switch(x.kind){
        EventKind.dividend || EventKind.interest || EventKind.rent=>x.amountUgx,
        EventKind.fee || EventKind.tax || EventKind.expense=>-x.amountUgx,
        _=>0,
      });
}

int externalContributions(Iterable<LedgerEvent> all) {
  final list=all.toList();
  return list.where((x)=>!eventIsReversed(x,list) && x.kind!=EventKind.reversal)
      .fold<int>(0,(sum,x)=>sum+switch(x.kind){
        EventKind.contribution=>x.amountUgx,
        EventKind.withdrawal=>-x.amountUgx,
        _=>0,
      });
}

/// A single measurement point for TWR: the portfolio value and any external
/// cashflow in or out at that date. Positive flow is a contribution, negative
/// is a withdrawal.
class ValuedCashflow {
  final DateTime at;
  final int valueUgx;
  final int externalFlowUgx;
  const ValuedCashflow({required this.at,required this.valueUgx,
    this.externalFlowUgx=0});
}

/// Chain-linked time-weighted return. Each sub-period growth factor is
/// (end − flow) / start, where flow is the external cashflow recorded at the
/// end of the sub-period, following the end-of-period flow convention. The
/// factors are multiplied and the result is annualized over the series span.
///
/// Returns null if the series is too short, starts with zero, or any
/// sub-period degenerates — the preview never fabricates a return.
double? timeWeightedReturn(List<ValuedCashflow> series) {
  if (series.length < 2) return null;
  final ordered=[...series]..sort((a,b)=>a.at.compareTo(b.at));
  var chain=1.0;
  for (var i=1;i<ordered.length;i++){
    final start=ordered[i-1].valueUgx;
    final end=ordered[i].valueUgx;
    final flow=ordered[i].externalFlowUgx;
    if (start<=0) return null;
    final growth=(end-flow)/start;
    if (growth<=0 || growth.isInfinite || growth.isNaN) return null;
    chain *= growth;
  }
  final days=ordered.last.at.difference(ordered.first.at).inDays;
  final years=days/365.25;
  // Do not extrapolate sub-30-day spans into wildly exaggerated annualized
  // percentages (e.g. a 1-day +1% tick becoming +3,678%); return the plain
  // cumulative period return when under 30 days.
  if (days < 30) return chain-1;
  final annualized = _safePow(chain,1.0/years)-1;
  if (annualized.isNaN || annualized.isInfinite) return null;
  return annualized;
}

double _safePow(double base,double exponent){
  if (base<=0) return double.nan;
  return _exp(exponent*_ln(base));
}

double _exp(double x) {
  // Range-reduce by halving to [-1, 1] so the series converges quickly, then
  // square the result back. Avoids pulling in dart:math::exp.
  if (x.isNaN) return double.nan;
  var halvings=0;
  while (x.abs()>1){x/=2;halvings++;}
  var term=1.0, sum=1.0;
  for (var k=1;k<80;k++){
    term*=x/k;
    sum+=term;
    if (term.abs()<1e-17) break;
  }
  for (var i=0;i<halvings;i++){sum*=sum;}
  return sum;
}

double _ln(double x) {
  if (x<=0) return double.nan;
  // ln(x) via two steps: rescale to near 1, then atanh series.
  var scale=0.0;
  while (x>1.1){x/=2;scale+=0.6931471805599453;}
  while (x<0.9){x*=2;scale-=0.6931471805599453;}
  final y=(x-1)/(x+1);
  var term=y;final y2=y*y;var sum=y;
  for (var k=1;k<80;k++){
    term*=y2;sum+=term/(2*k+1);
    if ((term/(2*k+1)).abs()<1e-17) break;
  }
  return scale+2*sum;
}

class XirrCashflow {
  final DateTime at;
  final double amount;
  const XirrCashflow(this.at,this.amount);
}

/// Internal rate of return for a dated series of cashflows. Negative values
/// represent money paid in (contributions), positive values represent money
/// returned (withdrawals, including the final valuation). Returns null when
/// the series has no sign change or Newton–Raphson fails to converge.
double? xirr(List<XirrCashflow> cashflows,{double guess=0.1,int maxIter=80,
    double tolerance=1e-7}) {
  if (cashflows.length<2) return null;
  final hasPositive=cashflows.any((c)=>c.amount>0);
  final hasNegative=cashflows.any((c)=>c.amount<0);
  if (!hasPositive||!hasNegative) return null;
  final ordered=[...cashflows]..sort((a,b)=>a.at.compareTo(b.at));
  final first=ordered.first.at;

  double npvAt(double r) {
    var sum = 0.0;
    for (final c in ordered) {
      final years = c.at.difference(first).inDays / 365.25;
      final factor = _safePow(1 + r, years);
      if (factor.isNaN || factor.isInfinite || factor == 0) return double.nan;
      sum += c.amount / factor;
    }
    return sum;
  }

  double rate=guess;
  for (var i=0;i<maxIter;i++){
    var npv=0.0, dnpv=0.0;
    var valid=true;
    for (final c in ordered){
      final years=c.at.difference(first).inDays/365.25;
      final factor=_safePow(1+rate,years);
      if (factor.isNaN||factor.isInfinite||factor==0){valid=false;break;}
      npv+=c.amount/factor;
      dnpv+=-years*c.amount/(factor*(1+rate));
    }
    if (!valid || dnpv==0) break;
    var next=rate-npv/dnpv;
    if (next.isNaN||next.isInfinite) break;
    // Clamp step so 1 + rate never crosses <= 0 (domain of pow).
    if (next <= -0.9999) next = (rate - 0.9999) / 2;
    if (next > 100.0) next = (rate + 100.0) / 2;
    if ((next-rate).abs()<tolerance) return next;
    rate=next;
  }

  // Bisection fallback across [-0.99, 10.0] if Newton–Raphson failed to converge.
  double lo = -0.99, hi = 10.0;
  double fLo = npvAt(lo), fHi = npvAt(hi);
  if (fLo.isNaN || fHi.isNaN || fLo * fHi > 0) return null;
  for (var i = 0; i < 100; i++) {
    final mid = (lo + hi) / 2;
    final fMid = npvAt(mid);
    if (fMid.isNaN) return null;
    if (fMid.abs() < tolerance || (hi - lo) < tolerance) return mid;
    if (fLo * fMid <= 0) {
      hi = mid;
      fHi = fMid;
    } else {
      lo = mid;
      fLo = fMid;
    }
  }
  return (lo + hi) / 2;
}

/// Converts an amount in [currency] to UGX using the freshest FxRate that is
/// not newer than [asOf]. Returns null when no usable rate exists so callers
/// can degrade gracefully instead of silently inventing a value.
int? convertToUgx(int foreignAmount,String currency,DateTime asOf,
    Iterable<FxRate> rates){
  if (currency.toUpperCase()=='UGX') return foreignAmount;
  final eligible=rates
    .where((r)=>r.currency==currency.toUpperCase() && !r.asOf.isAfter(asOf))
    .toList()..sort((a,b)=>b.asOf.compareTo(a.asOf));
  if (eligible.isEmpty) return null;
  final best = eligible.first;
  if (best.ugxPerUnitMicros != null) {
    return (foreignAmount * best.effectiveRate).round();
  }
  return foreignAmount * best.ugxPerUnit;
}

/// A per-asset drift between recorded weight and the user's target weight.
/// drifts and targets are expressed in basis points (10000 = 100%).
class AllocationDrift {
  final String assetId;
  final String name;
  final int targetBps;
  final int actualBps;
  const AllocationDrift({required this.assetId,required this.name,
    required this.targetBps,required this.actualBps});
  int get driftBps => actualBps-targetBps;
}

List<AllocationDrift> allocationDrift(Iterable<WealthAsset> assets,
    Map<String,int> targetsBps){
  final active=assets.where((a)=>!a.archived).toList();
  final total=active.fold<int>(0,(n,a)=>n+a.attributableUgx);
  final out=<AllocationDrift>[];
  for (final a in active){
    final target=targetsBps[a.id]??0;
    final actual=total==0?0:((a.attributableUgx*10000)~/total);
    if (target==0 && actual==0) continue;
    out.add(AllocationDrift(assetId:a.id,name:a.name,
      targetBps:target,actualBps:actual));
  }
  return out;
}

/// Scheduled contributions whose next-fire date has passed. These are shown
/// as pending postings and can also be fed into local notifications.
List<ScheduledContribution> dueSchedules(Iterable<ScheduledContribution> all,
    DateTime now)=>all
  .where((s)=>s.active && !s.nextFire.isAfter(now))
  .toList()..sort((a,b)=>a.nextFire.compareTo(b.nextFire));

/// Portfolio-level return measurements. Each is null when we lack the data.
class ReturnMetrics {
  final double? twr;
  final double? xirr;
  final int sampleCount;
  const ReturnMetrics({this.twr, this.xirr, this.sampleCount = 0});
  bool get hasAny => twr != null || xirr != null;
}

/// Derives TWR and XIRR for a single asset using its stored valuations as
/// dated balance observations and its linked ledger events as cashflows.
/// Reversals and transfers are excluded. Returns null-valued metrics when
/// there are too few observations for an honest measurement.
ReturnMetrics assetReturns(WealthAsset asset, Iterable<ValuationRecord> valuations,
    Iterable<LedgerEvent> events, DateTime now) {
  final history = valuations.where((v) => v.assetId == asset.id).toList()
    ..sort((a, b) => a.asOf.compareTo(b.asOf));

  final related = events
      .where((e) => e.assetId == asset.id && e.kind != EventKind.reversal
          && !eventIsReversed(e, events))
      .toList()
    ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

  if (history.length < 2 && related.isEmpty) {
    return const ReturnMetrics();
  }

  int flowBetween(DateTime start, DateTime end) {
    return related.where((e) => e.occurredAt.isAfter(start) && !e.occurredAt.isAfter(end))
        .fold<int>(0, (s, e) => s + switch (e.kind) {
              EventKind.contribution => e.amountUgx,
              EventKind.withdrawal => -e.amountUgx,
              _ => 0,
            });
  }

  double? twr;
  if (history.length >= 2) {
    final series = <ValuedCashflow>[];
    for (var i = 0; i < history.length; i++) {
      final flow = i == 0 ? 0 : flowBetween(history[i - 1].asOf, history[i].asOf);
      final ownerVal = (history[i].fullValueUgx * asset.ownershipBps) ~/ 10000;
      series.add(ValuedCashflow(
          at: history[i].asOf, valueUgx: ownerVal,
          externalFlowUgx: flow));
    }
    twr = timeWeightedReturn(series);
  }

  final cashflows = <XirrCashflow>[];
  for (final e in related) {
    switch (e.kind) {
      case EventKind.contribution:
        cashflows.add(XirrCashflow(e.occurredAt, -e.amountUgx.toDouble()));
      case EventKind.withdrawal:
      case EventKind.dividend:
      case EventKind.interest:
      case EventKind.rent:
        cashflows.add(XirrCashflow(e.occurredAt, e.amountUgx.toDouble()));
      case EventKind.fee:
      case EventKind.tax:
      case EventKind.expense:
        cashflows.add(XirrCashflow(e.occurredAt, -e.amountUgx.toDouble()));
      case EventKind.transfer:
      case EventKind.adjustment:
      case EventKind.reversal:
        // Transfers and bookkeeping entries are excluded from XIRR.
        break;
    }
  }
  // Anchor terminal value at the asset's recorded valuation date when it
  // precedes `now` (avoids diluting annualized return across unvalued gaps),
  // using owner-attributable value.
  final terminalAt = asset.valuedAt.isBefore(now) &&
          (related.isEmpty || !asset.valuedAt.isBefore(related.last.occurredAt))
      ? asset.valuedAt
      : now;
  cashflows.add(XirrCashflow(terminalAt, asset.attributableUgx.toDouble()));
  final rate = xirr(cashflows);

  return ReturnMetrics(twr: twr, xirr: rate, sampleCount: history.length);
}

/// A dated net-worth observation synthesized from the available history.
/// Each snapshot uses the freshest recorded valuation for every asset not
/// yet archived at [at] and the current outstanding of every liability not
/// yet archived — liabilities carry no dated history in the current schema,
/// so historical snapshots inherit today's debt.
class WealthSnapshot {
  final DateTime at;
  final int grossAssetsUgx;
  final int liabilitiesUgx;
  const WealthSnapshot(
      {required this.at,
      required this.grossAssetsUgx,
      required this.liabilitiesUgx});
  int get netWorthUgx => grossAssetsUgx - liabilitiesUgx;
}

/// Derives a portfolio-level snapshot series from the current assets,
/// liabilities and valuation history. Returns at most [maxPoints] evenly
/// sampled points so the sparkline stays legible. Returns an empty list if
/// fewer than two distinct snapshot dates are available.
List<WealthSnapshot> wealthHistory(
  Iterable<WealthAsset> assets,
  Iterable<Liability> liabilities,
  Iterable<ValuationRecord> valuations, {
  int maxPoints = 24,
}) {
  final activeAssets = assets.where((a) => !a.archived).toList();
  final activeDebts = liabilities.where((l) => !l.archived).toList();
  if (activeAssets.isEmpty) return const [];

  final allValuations = valuations.toList()
    ..sort((a, b) => a.asOf.compareTo(b.asOf));

  // Build the set of relevant dates: every valuation asOf plus each asset's
  // own valuedAt (its latest known value). We dedupe on day resolution.
  final rawDates = <DateTime>{};
  for (final v in allValuations) {
    rawDates.add(DateTime(v.asOf.year, v.asOf.month, v.asOf.day));
  }
  for (final a in activeAssets) {
    rawDates
        .add(DateTime(a.valuedAt.year, a.valuedAt.month, a.valuedAt.day));
  }
  if (rawDates.length < 2) return const [];

  final sortedDates = rawDates.toList()..sort();
  final debtTotal = activeDebts.fold<int>(0, (s, l) => s + l.attributableUgx);

  int valueAt(WealthAsset asset, DateTime date) {
    // Compare against the end of [date] so valuations recorded at any time
    // during that calendar day (e.g. DateTime.now()) are included on that
    // day's snapshot rather than dropped until the next day.
    final dayEnd = DateTime(date.year, date.month, date.day, 23, 59, 59, 999, 999);
    final history = allValuations
        .where((v) => v.assetId == asset.id && !v.asOf.isAfter(dayEnd))
        .toList();
    final lastObservedAt = history.isNotEmpty ? history.last.asOf : null;
    // Use the asset's current value when its own valuedAt is the most
    // recent observation on or before [date] — otherwise fall back to the
    // freshest valuation record.
    final useCurrent = !asset.valuedAt.isAfter(dayEnd) &&
        (lastObservedAt == null || !asset.valuedAt.isBefore(lastObservedAt));
    final int fullValue;
    if (useCurrent) {
      fullValue = asset.valueUgx;
    } else if (history.isNotEmpty) {
      fullValue = history.last.fullValueUgx;
    } else {
      fullValue = 0;
    }
    return (fullValue * asset.ownershipBps) ~/ 10000;
  }

  final rawSnapshots = sortedDates.map((d) {
    final gross =
        activeAssets.fold<int>(0, (s, a) => s + valueAt(a, d));
    return WealthSnapshot(
        at: d, grossAssetsUgx: gross, liabilitiesUgx: debtTotal);
  }).toList();

  if (rawSnapshots.length <= maxPoints) return rawSnapshots;

  // Downsample by picking evenly spaced indices while preserving first + last.
  final step = (rawSnapshots.length - 1) / (maxPoints - 1);
  return List<WealthSnapshot>.generate(
      maxPoints, (i) => rawSnapshots[(i * step).round().clamp(0, rawSnapshots.length - 1)]);
}

/// Auto-computed projected interest & dividend breakdown for an investment or
/// savings / SACCO account. Pure calculation — never mutates balances.
class ExpectedYieldProjection {
  final int interestPrincipalUgx;
  final int dividendPrincipalUgx;
  final int periodInterestUgx;
  final int annualInterestUgx;
  final int annualDividendUgx;
  final int periodsPerYear;
  final double effectiveAnnualRatePct;
  final InterestFrequency frequency;

  const ExpectedYieldProjection({
    required this.interestPrincipalUgx,
    required this.dividendPrincipalUgx,
    required this.periodInterestUgx,
    required this.annualInterestUgx,
    required this.annualDividendUgx,
    required this.periodsPerYear,
    required this.effectiveAnnualRatePct,
    required this.frequency,
  });

  int get totalAnnualIncomeUgx => annualInterestUgx + annualDividendUgx;
  bool get hasAnyProjection => totalAnnualIncomeUgx > 0 || periodInterestUgx > 0;
}

/// Computes expected interest per configured frequency + annual interest +
/// annual dividends (separating SACCO Savings from Share Capital when present).
ExpectedYieldProjection computeExpectedYield(WealthAsset asset) {
  final periods = WealthAsset.periodsPerYearFor(asset.interestFrequency);
  final periodInt = asset.projectedPeriodInterestUgx;
  final annualInt = asset.projectedAnnualInterestUgx;
  final annualDiv = asset.projectedAnnualDividendUgx;

  double earPct = 0;
  if (asset.interestRateBps > 0 && periods > 0) {
    final periodRate = asset.interestRateIsAnnual
        ? (asset.interestRateBps / 10000.0) / periods
        : (asset.interestRateBps / 10000.0);
    final compounded = _safePow(1 + periodRate, periods.toDouble()) - 1;
    if (!compounded.isNaN && !compounded.isInfinite) {
      earPct = compounded * 100;
    }
  }

  return ExpectedYieldProjection(
    interestPrincipalUgx: asset.interestBearingPrincipalUgx,
    dividendPrincipalUgx: asset.dividendBearingPrincipalUgx,
    periodInterestUgx: periodInt,
    annualInterestUgx: annualInt,
    annualDividendUgx: annualDiv,
    periodsPerYear: periods,
    effectiveAnnualRatePct: earPct,
    frequency: asset.interestFrequency,
  );
}

/// Returns active sub-accounts managed under [mainAccount].
List<WealthAsset> subAccountsOf(
  WealthAsset mainAccount,
  Iterable<WealthAsset> allAssets,
) =>
    allAssets
        .where((a) => !a.archived && a.parentAssetId == mainAccount.id)
        .toList();

/// Display-only rollup combining [mainAccount] and all its active sub-accounts
/// converted into UGX (never pass this into [computeTotals] to avoid double-counting).
int combinedWithSubAccountsUgx(
  WealthAsset mainAccount,
  Iterable<WealthAsset> allAssets, {
  Iterable<FxRate> fxRates = const [],
  DateTime? asOf,
}) {
  final ref = asOf ?? DateTime.now();
  int inUgx(WealthAsset a) {
    if (a.currency.toUpperCase() == 'UGX' || fxRates.isEmpty) {
      return a.attributableUgx;
    }
    return convertToUgx(a.attributableUgx, a.currency, ref, fxRates) ??
        a.attributableUgx;
  }

  var sum = inUgx(mainAccount);
  for (final sub in subAccountsOf(mainAccount, allAssets)) {
    sum += inUgx(sub);
  }
  return sum;
}
