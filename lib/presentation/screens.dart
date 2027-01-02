import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/portfolio_store.dart';
import '../domain/finance.dart';
import '../domain/models.dart';
import '../domain/social_security.dart';
import 'app_lock_screen.dart';
import 'widgets.dart';
import 'forms.dart';
import 'wealth_screens.dart';
import 'legacy_screens.dart';
import 'account_screens.dart';
import 'analysis_screens.dart';
import 'attachments_block.dart';
import 'components.dart';
import 'detail_screens.dart';
import 'expenses_screen.dart';
import 'onboarding_screens.dart';
import 'online_scope.dart';
import 'provider_logos.dart';
import 'report_actions.dart';
import 'security_screens.dart';
import '../data/report_generator.dart';

Widget paddedBody(List<Widget> children) => LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final hPad = LGLayout.horizontalPadding(w);
        final maxW = LGLayout.maxContentWidth(w);
        final extra = maxW.isFinite && w > maxW ? (w - maxW) / 2 : 0.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(hPad + extra, 18, hPad + extra, 28),
          children: children,
        );
      },
    );

class HomeScreen extends StatefulWidget {
  final PortfolioStore store;
  final ValueChanged<int> onNavigate;
  final VoidCallback onAdd;
  const HomeScreen(
      {super.key,
      required this.store,
      required this.onNavigate,
      required this.onAdd});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _maskBalances = false;

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Still up,';
    if (h < 12) return 'Good morning,';
    if (h < 17) return 'Good afternoon,';
    if (h < 22) return 'Good evening,';
    return 'Still up,';
  }

  String _formatMoney(int amount) =>
      _maskBalances ? 'UGX •••••••' : LG.money(amount);

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final total = store.totals;
    final assets =
        store.state.assets.where((x) => !x.archived).toList();
    final ownerFirst = store.state.ownerName.split(' ').first.isEmpty
        ? 'there'
        : store.state.ownerName.split(' ').first;
    final alertCount = buildLocalAlerts(store.state, DateTime.now()).length;
    final appLock = AppLockScope.maybeOf(context);
    final lockConfigured =
        (appLock?.isEnabled ?? false) || store.vault.hasPassphrase;
    return RefreshIndicator(
      color: LG.gold,
      backgroundColor: LG.white,
      onRefresh: () async {
        HapticFeedback.selectionClick();
        final remote = OnlineScope.maybeOf(context)?.sync;
        if (remote != null) {
          try {
            await store.retryPendingAttachments();
            await remote.sync(force: true);
          } catch (_) {}
        }
        if (mounted) setState(() {});
      },
      child: paddedBody([
      Row(children: [
        const BrandMark(height: 32),
        const Spacer(),
        IconButton(
            tooltip: lockConfigured ? 'Lock app now' : 'Set up PIN & biometrics',
            onPressed: () async {
              HapticFeedback.selectionClick();
              if (lockConfigured) {
                final lockNow = AppLockScope.scopeOf(context)?.onLockNow;
                if (lockNow != null) {
                  await lockNow(reason: LockReason.manual);
                } else {
                  appLock?.lock(reason: LockReason.manual);
                  await store.lockVault();
                }
              } else if (appLock != null) {
                push(context, AppLockSetupScreen(appLock: appLock));
              } else {
                push(context, EncryptionSetupScreen(store: store));
              }
            },
            icon: Icon(
              lockConfigured
                  ? Icons.lock_outline_rounded
                  : Icons.lock_open_rounded,
              color: lockConfigured ? LG.navy : LG.negative,
              size: 21,
            )),
        IconButton(
            tooltip: 'Search',
            onPressed: () =>
                push(context, PortfolioSearchScreen(store: store)),
            icon: const Icon(Icons.search_rounded)),
        IconButton(
            tooltip: 'Notifications',
            onPressed: () => push(
                context, NotificationsCenterScreen(store: store)),
            icon: Badge(
              isLabelVisible: alertCount > 0,
              backgroundColor: LG.negative,
              label: Text(alertCount > 9 ? '9+' : '$alertCount',
                  style: const TextStyle(fontSize: 10, color: LG.white)),
              child: const Icon(Icons.notifications_none_rounded),
            ))
      ]),
      const SizedBox(height: 28),
      Text(_greeting(),
          style: Theme.of(context)
              .textTheme
              .bodyLarge
              ?.copyWith(color: LG.muted, fontSize: 16)),
      const SizedBox(height: 2),
      Text(ownerFirst,
          style: Theme.of(context)
              .textTheme
              .displaySmall
              ?.copyWith(height: 1.05)),
      if (store.isDemoMode) ...[
        const SizedBox(height: 14),
        SoftCard(
          bordered: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 36,
                decoration: BoxDecoration(
                  color: LG.gold,
                  borderRadius: BorderRadius.zero,
                ),
              ),
              const SizedBox(width: 12),
              const Icon(Icons.science_outlined, color: LG.goldDeep, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Demo mode (sample data)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: LG.navy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => push(
                        context,
                        PortfolioSetupScreen(
                          store: store,
                          clearExistingData: true,
                        ),
                      ),
                      child: const Text(
                        'Exit demo & create real account',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: LG.goldDeep,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Start real account',
                onPressed: () => push(
                  context,
                  PortfolioSetupScreen(
                    store: store,
                    clearExistingData: true,
                  ),
                ),
                icon: const Icon(Icons.arrow_forward_rounded,
                    color: LG.navy, size: 19),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 22),
      _NetWorthHero(
        netWorth: _formatMoney(total.netWorth),
        subtitle: 'Owner-attributable assets minus liabilities',
        masked: _maskBalances,
        onToggle: () {
          HapticFeedback.selectionClick();
          setState(() => _maskBalances = !_maskBalances);
        },
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
            child: _StatCard(
                label: 'Gross assets',
                value: _maskBalances
                    ? 'UGX •••'
                    : LG.money(total.grossAssets, compact: true))),
        const SizedBox(width: 10),
        Expanded(
            child: _StatCard(
                label: 'Liabilities',
                value: _maskBalances
                    ? 'UGX •••'
                    : LG.money(total.liabilities, compact: true),
                valueColor: total.liabilities > 0 ? LG.negative : null)),
      ]),
      if (total.restrictedAssets > 0) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: _StatCard(
                  label: 'Available assets',
                  value: _maskBalances
                      ? 'UGX •••'
                      : LG.money(total.availableAssets, compact: true),
                  valueColor: LG.navy)),
          const SizedBox(width: 10),
          Expanded(
              child: _StatCard(
                  label: 'Restricted (NSSF / pension)',
                  value: _maskBalances
                      ? 'UGX •••'
                      : LG.money(total.restrictedAssets, compact: true),
                  valueColor: LG.goldDeep)),
        ]),
      ],
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final actions = [
            _QuickAction(
                icon: Icons.add_rounded,
                label: 'Add',
                onTap: widget.onAdd),
            _QuickAction(
                icon: Icons.receipt_long_outlined,
                label: 'Expenses',
                onTap: () => push(context, ExpensesScreen(store: store))),
            _QuickAction(
                icon: Icons.description_outlined,
                label: 'Statement',
                onTap: () =>
                    push(context, WealthStatementScreen(store: store))),
            _QuickAction(
                icon: Icons.sync_rounded,
                label: 'Sync',
                onTap: () =>
                    push(context, DataSyncStatusScreen(store: store))),
          ];
          if (constraints.maxWidth < 330) {
            return Column(
              children: [
                Row(children: [
                  Expanded(child: actions[0]),
                  const SizedBox(width: 8),
                  Expanded(child: actions[1]),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: actions[2]),
                  const SizedBox(width: 8),
                  Expanded(child: actions[3]),
                ]),
              ],
            );
          }
          return Row(children: [
            Expanded(child: actions[0]),
            const SizedBox(width: 8),
            Expanded(child: actions[1]),
            const SizedBox(width: 8),
            Expanded(child: actions[2]),
            const SizedBox(width: 8),
            Expanded(child: actions[3]),
          ]);
        },
      ),
      if (appLock != null && !lockConfigured) ...[
        const SizedBox(height: 14),
        SoftCard(
          onTap: () => push(context, AppLockSetupScreen(appLock: appLock)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: const Row(children: [
            Icon(Icons.gpp_maybe_outlined, color: LG.negative, size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('App lock is off',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: LG.navy)),
                  SizedBox(height: 2),
                  Text('Set up 6-digit PIN, biometrics & idle auto-lock',
                      style: TextStyle(color: LG.muted, fontSize: 12)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: LG.muted, size: 18),
          ]),
        ),
      ],
      const SizedBox(height: 24),
      SectionTitle('Wealth composition',
          action: TextButton(
              onPressed: () => widget.onNavigate(3),
              child: const Text('View reports'))),
      SoftCard(
          child: WealthBreakdown(values: {
        'Investments': total.investments,
        'Properties': total.property,
        'Savings': total.savings,
        if (total.socialSecurity > 0) 'Social security': total.socialSecurity,
        'Other assets': total.other
      })),
      const SizedBox(height: 20),
      SectionTitle('Your assets',
          action: TextButton(
              onPressed: () => widget.onNavigate(1),
              child: const Text('View all'))),
      if (assets.isEmpty)
        EmptySection(
            title: 'Start building your portfolio',
            detail: 'Add an investment, property or savings account.',
            onAdd: widget.onAdd)
      else
        ResponsiveGrid(
          runSpacing: 10,
          children: assets.take(4).map((a) {
            final subs = subAccountsOf(a, store.state.assets).length;
            final parent = a.parentAssetId == null
                ? null
                : store.state.assets
                    .where((p) => p.id == a.parentAssetId)
                    .firstOrNull;
            return AssetTile(
              asset: a,
              store: store,
              subAccountCount: subs,
              parentName: parent?.name,
              onTap: () =>
                  push(context, AssetDetails(store: store, asset: a)),
            );
          }).toList(),
        ),
      const SizedBox(height: 18),
      SyncOutboxBadge(store: store),
      const SizedBox(height: 18),
      HomeRecentActivity(store: store),
    ]),
    );
  }
}

/// Hero card with the brand navy gradient, a bigger net-worth number,
/// and a visibility toggle that masks the amount if someone is looking
/// over the user's shoulder.
class _NetWorthHero extends StatelessWidget {
  final String netWorth;
  final String subtitle;
  final bool masked;
  final VoidCallback onToggle;
  const _NetWorthHero({
    required this.netWorth,
    required this.subtitle,
    required this.masked,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: masked
          ? 'Total net worth hidden. Tap the eye to reveal.'
          : 'Total net worth $netWorth, owner-attributable assets minus liabilities',
      child: Container(
        decoration: LG.heroDecoration,
        padding: const EdgeInsets.fromLTRB(22, 22, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'TOTAL NET WORTH',
                        softWrap: true,
                        style: LG.eyebrow(color: LG.onDarkMuted),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InfoHint(
                      title: 'Total net worth',
                      message: subtitle,
                      color: LG.onDarkMuted,
                      size: 14,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: masked ? 'Reveal' : 'Hide',
                onPressed: onToggle,
                icon: Icon(
                    masked
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: LG.onDarkMuted,
                    size: 19),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ]),
            const SizedBox(height: 10),
            Container(
              width: 32,
              height: 2,
              decoration: BoxDecoration(
                color: LG.gold,
                borderRadius: BorderRadius.zero,
              ),
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(netWorth, style: LG.financialHero()),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact monochrome quick-action tile on Home for single-tap navigation.
class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => SoftCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: LG.navy),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w600, color: LG.navy),
              ),
            ),
          ],
        ),
      );
}

/// Compact stat card used for the two top-line tiles under the hero.
class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  const _StatCard({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) => SoftCard(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: LG.eyebrow()),
            const SizedBox(height: 6),
            FittedBox(
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: LG.financialStat(color: valueColor ?? LG.ink),
              ),
            ),
          ],
        ),
      );
}

/// Subtle indicator on Home that lets the user see how many mutations are
/// still queued for the next sync run. Rebuilds whenever the outbox fires
/// its ChangeNotifier. Hidden entirely when there is no online outbox or
/// the queue is empty, so it doesn't clutter the dashboard.
class SyncOutboxBadge extends StatelessWidget {
  final PortfolioStore store;
  const SyncOutboxBadge({super.key, required this.store});
  @override
  Widget build(BuildContext context) {
    final outbox = store.outbox;
    if (outbox == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: outbox,
      builder: (context, _) {
        final count = outbox.length;
        if (count == 0) return const SizedBox.shrink();
        return SoftCard(
          bordered: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            const Icon(Icons.cloud_upload_outlined, color: LG.navy, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                count == 1
                    ? '1 change queued for the next sync.'
                    : '$count changes queued for the next sync.',
                style: const TextStyle(
                    color: LG.navy, fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Short summary of the most recent non-reversed ledger entries, rendered on
/// Home per spec B06. Tap-through opens the transaction detail. Hidden
/// entirely when the ledger is empty to avoid an uninformative empty card.
class HomeRecentActivity extends StatelessWidget {
  final PortfolioStore store;
  const HomeRecentActivity({super.key,required this.store});
  @override Widget build(BuildContext context){
    final events=store.state.events.where((e)=>e.kind!=EventKind.reversal
      && !eventIsReversed(e,store.state.events)).toList()
      ..sort((a,b)=>b.occurredAt.compareTo(a.occurredAt));
    if(events.isEmpty)return const SizedBox.shrink();
    final recent=events.take(3).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SectionTitle('Recent activity',action:TextButton(
        onPressed:()=>push(context,TransactionsScreen(store:store)),
        child:const Text('View all'))),
      ...recent.map((e)=>Padding(padding:const EdgeInsets.only(bottom:8),
        child:SoftCard(onTap:()=>push(context,TransactionDetailScreen(store:store,event:e)),
          padding:const EdgeInsets.symmetric(horizontal:14,vertical:12),
          child:Row(children:[
            const Icon(Icons.receipt_long_outlined,color:LG.muted,size:18),
            const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(e.description,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
              Text('${e.kind.name} · ${LG.date(e.occurredAt)}',
                style:const TextStyle(color:LG.muted,fontSize:11.5)),
            ])),Text(LG.money(e.amountUgx,compact:true),
              style:const TextStyle(fontWeight:FontWeight.w700,fontSize:13.5,fontFeatures:LG.tabular)),
            const SizedBox(width:6),const Icon(Icons.chevron_right,color:LG.muted,size:18),
          ])))),
    ]);
  }
}

class PortfolioScreen extends StatefulWidget {
  final PortfolioStore store;
  const PortfolioScreen({super.key,required this.store});
  @override State<PortfolioScreen> createState()=>_PortfolioScreenState();
}
enum _PortfolioSort { valueDesc, nameAsc, dateDesc }

class _PortfolioScreenState extends State<PortfolioScreen> {
  AssetKind? filter;
  bool showLiabilitiesOnly = false;
  _PortfolioSort sort = _PortfolioSort.valueDesc;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final rates = widget.store.state.fxRates;
    int ugxValue(WealthAsset a) =>
        convertToUgx(a.attributableUgx, a.currency, now, rates) ??
        a.attributableUgx;
    final assets = widget.store.state.assets
        .where((x) =>
            !x.archived && (filter == null || x.kind == filter))
        .toList();
    final liabilities = widget.store.state.liabilities
        .where((d) => !d.archived)
        .toList()
      ..sort((a, b) => b.attributableUgx.compareTo(a.attributableUgx));
    switch (sort) {
      case _PortfolioSort.valueDesc:
        assets.sort((a, b) => ugxValue(b).compareTo(ugxValue(a)));
      case _PortfolioSort.nameAsc:
        assets.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _PortfolioSort.dateDesc:
        assets.sort((a, b) => b.valuedAt.compareTo(a.valuedAt));
    }
    final filteredTotal = showLiabilitiesOnly
        ? widget.store.totals.liabilities
        : assets.fold<int>(0, (sum, a) => sum + ugxValue(a));
    return RefreshIndicator(
      color: LG.gold,
      backgroundColor: LG.white,
      onRefresh: () async {
        HapticFeedback.selectionClick();
        final remote = OnlineScope.maybeOf(context)?.sync;
        if (remote != null) {
          try {
            await widget.store.retryPendingAttachments();
            await remote.sync(force: true);
          } catch (_) {}
        }
        if (mounted) setState(() {});
      },
      child: paddedBody([
        const SizedBox(height: 8),
        PageHeading(
          'Your portfolio',
          hint: 'Every active asset, property, savings account, and liability in one unified view.',
          trailing: IconButton(
            tooltip: 'Search portfolio',
            onPressed: () =>
                push(context, PortfolioSearchScreen(store: widget.store)),
            icon: const Icon(Icons.search_rounded, color: LG.navy, size: 22),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          decoration: LG.heroDecoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(
                    showLiabilitiesOnly
                        ? 'OUTSTANDING LIABILITIES'
                        : (filter == null
                            ? 'GROSS ATTRIBUTABLE ASSETS'
                            : '${assetTitle(filter!).toUpperCase()} SUBTOTAL'),
                    softWrap: true,
                    style: LG.eyebrow(color: LG.onDarkMuted),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  showLiabilitiesOnly
                      ? '${liabilities.length} ${liabilities.length == 1 ? 'liability' : 'liabilities'}'
                      : '${assets.length} ${assets.length == 1 ? 'holding' : 'holdings'}',
                  style: const TextStyle(
                      color: LG.goldLight,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ]),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  LG.money(filteredTotal),
                  style: LG.financialHero(size: 26),
                ),
              ),
              const SizedBox(height: 12),
              Container(height: 1, color: LG.gold.withValues(alpha: 0.35)),
              const SizedBox(height: 10),
              if (filter == AssetKind.socialSecurity && !showLiabilitiesOnly) ...[
                Builder(builder: (_) {
                  var avail = 0;
                  var restr = 0;
                  for (final a in assets) {
                    final s = evaluateSocialSecurityAccess(a, asOf: now);
                    avail += convertToUgx(s.availableUgx, a.currency, now, rates) ??
                        s.availableUgx;
                    restr += convertToUgx(s.restrictedUgx, a.currency, now, rates) ??
                        s.restrictedUgx;
                  }
                  return Row(children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('AVAILABLE NOW',
                              style: LG.eyebrow(color: LG.onDarkMuted)),
                          const SizedBox(height: 2),
                          Text(
                            LG.money(avail, compact: true),
                            style: const TextStyle(
                              color: LG.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              fontFeatures: LG.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('RESTRICTED ACCESS',
                              style: LG.eyebrow(color: LG.onDarkMuted)),
                          const SizedBox(height: 2),
                          Text(
                            LG.money(restr, compact: true),
                            style: const TextStyle(
                              color: LG.goldLight,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              fontFeatures: LG.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ]);
                }),
              ] else
                Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('NET WORTH',
                            style: LG.eyebrow(color: LG.onDarkMuted)),
                        const SizedBox(height: 2),
                        Text(
                          LG.money(widget.store.totals.netWorth, compact: true),
                          style: const TextStyle(
                            color: LG.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            fontFeatures: LG.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.store.totals.restrictedAssets > 0)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text('RESTRICTED',
                              style: LG.eyebrow(color: LG.onDarkMuted)),
                          const SizedBox(height: 2),
                          Text(
                            LG.money(widget.store.totals.restrictedAssets,
                                compact: true),
                            style: const TextStyle(
                              color: LG.goldLight,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              fontFeatures: LG.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('LIABILITIES',
                            style: LG.eyebrow(color: LG.onDarkMuted)),
                        const SizedBox(height: 2),
                        Text(
                          LG.money(widget.store.totals.liabilities,
                              compact: true),
                          style: TextStyle(
                            color: widget.store.totals.liabilities > 0
                                ? LG.goldLight
                                : LG.onDarkMuted,
                            fontSize: 14,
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
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            LGFilterChip(
                label: 'All assets',
                selected: !showLiabilitiesOnly && filter == null,
                onTap: () => setState(() {
                      showLiabilitiesOnly = false;
                      filter = null;
                    })),
            const SizedBox(width: 8),
            for (final k in AssetKind.values) ...[
              LGFilterChip(
                  label: assetTitle(k),
                  selected: !showLiabilitiesOnly && filter == k,
                  onTap: () => setState(() {
                        showLiabilitiesOnly = false;
                        filter = k;
                      })),
              const SizedBox(width: 8),
            ],
            LGFilterChip(
                label: 'Liabilities',
                selected: showLiabilitiesOnly,
                onTap: () => setState(() => showLiabilitiesOnly = true)),
          ]),
        ),
        const SizedBox(height: 16),
        if (showLiabilitiesOnly) ...[
          Row(children: [
            Expanded(
              child: Text('${liabilities.length} liabilities',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            TextButton.icon(
              onPressed: () =>
                  push(context, LiabilityForm(store: widget.store)),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add loan'),
            ),
          ]),
          const SizedBox(height: 10),
          if (liabilities.isEmpty)
            EmptySection(
              title: 'No active liabilities',
              detail: 'Record a mortgage, SACCO loan, or credit balance.',
              icon: Icons.account_balance_outlined,
              onAdd: () => push(context, LiabilityForm(store: widget.store)),
            )
          else
            ResponsiveGrid(
              runSpacing: 10,
              children: liabilities
                  .map((d) => SoftCard(
                        onTap: () => push(
                          context,
                          LiabilityDetailScreen(
                              store: widget.store, liability: d),
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                        child: Row(
                          children: [
                            const LGIconBadge(
                              icon: Icons.account_balance_outlined,
                              iconColor: LG.negative,
                              background: LG.canvas,
                              size: 42,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.name,
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontFamily: LG.displayFont,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: LG.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    [
                                      if (d.lender.isNotEmpty) d.lender,
                                      if (d.category.isNotEmpty) d.category,
                                    ].join(' · '),
                                    style: const TextStyle(
                                      color: LG.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              LG.moneyIn(d.attributableUgx, d.currency, true),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: LG.negative,
                                fontFeatures: LG.tabular,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded,
                                size: 18, color: LG.subtle),
                          ],
                        ),
                      ))
                  .toList(),
            ),
        ] else ...[
          Row(children: [
            Expanded(
              child: Text(
                filter == null
                    ? 'Holdings (${assets.length})'
                    : '${assetTitle(filter!)} (${assets.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            PopupMenuButton<_PortfolioSort>(
              tooltip: 'Sort holdings',
              initialValue: sort,
              onSelected: (v) => setState(() => sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: _PortfolioSort.valueDesc,
                    child: Text('Highest value')),
                PopupMenuItem(
                    value: _PortfolioSort.nameAsc, child: Text('Name (A–Z)')),
                PopupMenuItem(
                    value: _PortfolioSort.dateDesc,
                    child: Text('Recently valued')),
              ],
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: LG.white,
                  borderRadius: BorderRadius.zero,
                  border: Border.all(color: LG.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sort_rounded, size: 15, color: LG.navy),
                    const SizedBox(width: 5),
                    Text(
                      switch (sort) {
                        _PortfolioSort.valueDesc => 'Value',
                        _PortfolioSort.nameAsc => 'Name',
                        _PortfolioSort.dateDesc => 'Recent',
                      },
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: LG.navy,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          if (assets.isEmpty)
            const EmptySection(
                title: 'Nothing here yet',
                detail: 'Choose Add to create your first asset.')
          else
            ResponsiveGrid(
              runSpacing: 10,
              children: assets.map((a) {
                final subs = subAccountsOf(a, widget.store.state.assets).length;
                final parent = a.parentAssetId == null
                    ? null
                    : widget.store.state.assets
                        .where((p) => p.id == a.parentAssetId)
                        .firstOrNull;
                return AssetTile(
                  asset: a,
                  store: widget.store,
                  subAccountCount: subs,
                  parentName: parent?.name,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    push(context, AssetDetails(store: widget.store, asset: a));
                  },
                );
              }).toList(),
            ),
          if (filter == null) ...[
            const SizedBox(height: 16),
            SectionTitle('Liabilities',
                action: TextButton(
                    onPressed: () =>
                        setState(() => showLiabilitiesOnly = true),
                    child: const Text('View all'))),
            SoftCard(
                onTap: () => setState(() => showLiabilitiesOnly = true),
                child: InfoLabel(
                    label: 'Outstanding debt',
                    value: LG.money(widget.store.totals.liabilities),
                    valueColor: widget.store.totals.liabilities > 0
                        ? LG.negative
                        : null)),
          ],
        ],
      ]),
    );
  }
}

class AssetDetails extends StatelessWidget {
  final PortfolioStore store;
  final WealthAsset asset;
  const AssetDetails({super.key, required this.store, required this.asset});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final current = store.state.assets
            .where((a) => a.id == asset.id)
            .firstOrNull ?? asset;
        final linked = store.state.liabilities
            .where((x) => !x.archived && x.propertyId == current.id)
            .toList();
        final linkedEvents = store.state.events
            .where((e) => e.assetId == current.id && e.kind != EventKind.reversal)
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
        final subAccounts = subAccountsOf(current, store.state.assets);
        final parentAccount = current.parentAssetId == null
            ? null
            : store.state.assets
                .where((a) => a.id == current.parentAssetId && !a.archived)
                .firstOrNull;
        final projection = computeExpectedYield(current);
        final childAge = current.holderAgeYears();
        final canManageSubAccounts = !current.isSubAccount &&
            (current.kind == AssetKind.investment ||
                current.kind == AssetKind.savings ||
                current.kind == AssetKind.socialSecurity);
        return ScreenPage(title: 'Asset details', children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProviderLogoAvatar(asset: current, store: store, size: 50),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.name,
                      softWrap: true,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (current.accountNumber.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        current.kind == AssetKind.socialSecurity
                            ? (current.institution
                                        .toLowerCase()
                                        .contains('nssf') ||
                                    current.socialSecurityScheme
                                        .startsWith('nssf')
                                ? 'NSSF # ${current.accountNumber.trim()}'
                                : 'Member # ${current.accountNumber.trim()}')
                            : 'Portfolio # ${current.accountNumber.trim()}',
                        style: const TextStyle(
                          color: LG.goldDeep,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: LG.tabular,
                        ),
                      ),
                    ],
                    if (current.accountDisplayTag.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        current.accountDisplayTag,
                        style: const TextStyle(
                          color: LG.muted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
              decoration: LG.heroDecoration,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Expanded(
                        child: Text('ATTRIBUTABLE VALUE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: LG.onDarkMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8)),
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        current.status.name,
                        color: LG.white.withValues(alpha: 0.14),
                        textColor: LG.onDark,
                      ),
                    ]),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                          LG.moneyIn(current.attributableUgx, current.currency),
                          style: LG.financialHero(size: 28)),
                    ),
                    if (current.unrealizedGainUgx != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${current.unrealizedGainUgx! >= 0 ? '+' : ''}${LG.moneyIn(current.unrealizedGainUgx!, current.currency)}'
                        ' (${current.unrealizedGainPct! >= 0 ? '+' : ''}${current.unrealizedGainPct!.toStringAsFixed(1)}% vs cost)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: LG.tabular,
                          color: current.unrealizedGainUgx! >= 0
                              ? LG.goldLight
                              : const Color(0xFFFFB4AB),
                        ),
                      ),
                    ],
                    if (subAccounts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                          height: 1,
                          color: LG.gold.withValues(alpha: 0.35)),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: Text(
                            'Combined with ${subAccounts.length} ${subAccounts.length == 1 ? 'sub-account' : 'sub-accounts'}',
                            style: const TextStyle(
                                color: LG.onDarkMuted, fontSize: 12),
                          ),
                        ),
                        Text(
                          LG.money(combinedWithSubAccountsUgx(
                            current,
                            store.state.assets,
                            fxRates: store.state.fxRates,
                          )),
                          style: const TextStyle(
                            color: LG.goldLight,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: LG.tabular,
                          ),
                        ),
                      ]),
                    ],
                  ])),
          if (parentAccount != null) ...[
            const SizedBox(height: 14),
            SoftCard(
              onTap: () => push(
                  context, AssetDetails(store: store, asset: parentAccount)),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
              child: Row(children: [
                const LGIconBadge(
                  icon: Icons.account_tree_outlined,
                  iconColor: LG.goldDeep,
                  background: LG.canvas,
                  size: 36,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MANAGED UNDER MAIN ACCOUNT',
                        style: TextStyle(
                            color: LG.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        parentAccount.accountDisplayTag.isNotEmpty
                            ? '${parentAccount.name} (${parentAccount.accountDisplayTag})'
                            : parentAccount.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: LG.navy),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: LG.subtle),
              ]),
            ),
          ],
          if (current.isChildAccount) ...[
            const SizedBox(height: 16),
            const SectionTitle('Child account & age limit'),
            SoftCard(
              bordered: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (current.accountHolder.isNotEmpty)
                    InfoLabel(
                        label: 'Child / minor holder',
                        value: current.accountHolder),
                  if (current.holderDateOfBirth != null)
                    InfoLabel(
                        label: 'Date of birth',
                        value: LG.date(current.holderDateOfBirth!)),
                  if (childAge != null)
                    InfoLabel(
                      label: 'Current age',
                      value: '$childAge years',
                      valueColor: current.isDueForGraduation()
                          ? LG.goldDeep
                          : LG.navy,
                    ),
                  InfoLabel(
                    label: 'Graduation age limit',
                    value: '${current.effectiveGraduationAge} years',
                  ),
                  if (current.graduationDate != null)
                    InfoLabel(
                      label: 'Graduation date',
                      value: LG.date(current.graduationDate!),
                    ),
                  if (current.isSubAccount) ...[
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: current.isDueForGraduation()
                            ? LG.gold
                            : LG.navy,
                        foregroundColor: LG.white,
                      ),
                      onPressed: () async {
                        final ok = await confirmActionSheet(
                          context,
                          title: 'Graduate to independent account?',
                          consequence:
                              'Removes "${current.name}" from its parent main account and promotes it into its own standalone account while preserving all balances, valuations, and transaction history.',
                          confirmLabel: 'Graduate account',
                        );
                        if (!ok || !context.mounted) return;
                        await store.graduateSubAccount(current);
                        if (context.mounted) {
                          snack(context,
                              '${current.name} promoted to an independent account');
                        }
                      },
                      icon: const Icon(Icons.school_outlined, size: 18),
                      label: Text(current.isDueForGraduation()
                          ? 'Age limit reached — graduate to own account'
                          : 'Graduate to independent account'),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (current.graduatedAt != null && !current.isChildAccount) ...[
            const SizedBox(height: 14),
            SoftCard(
              bordered: true,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              child: Row(children: [
                const Icon(Icons.verified_outlined,
                    color: LG.navy, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Graduated to independent account on ${LG.date(current.graduatedAt!)}',
                    style: const TextStyle(
                        color: LG.positive,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          ],
          if (projection.hasAnyProjection) ...[
            const SizedBox(height: 18),
            SectionTitle(
              current.rateDeclaredByBoard
                  ? 'Board-declared interest & dividends${current.rateDeclarationYear != null ? ' (${current.rateDeclarationYear})' : ''}'
                  : 'Expected interest & dividends',
              hint:
                  'Auto-computed from your recorded annual / Board-declared rate, payout frequency, and SACCO Savings vs Share Capital breakdown.',
            ),
            SoftCard(
              bordered: true,
              child: Column(children: [
                if (current.rateDeclaredByBoard)
                  InfoLabel(
                    label: 'Rate basis',
                    value: current.rateDeclarationYear != null
                        ? 'Board-declared (${current.rateDeclarationYear})'
                        : 'Board-declared',
                    valueColor: LG.goldDeep,
                  ),
                if (projection.periodInterestUgx > 0)
                  InfoLabel(
                    label:
                        'Expected interest (${interestFrequencyLabel(current.interestFrequency).toLowerCase()})',
                    value: LG.moneyIn(
                        projection.periodInterestUgx, current.currency),
                    valueColor: LG.navy,
                  ),
                if (projection.annualInterestUgx > 0)
                  InfoLabel(
                    label: current.hasSaccoBreakdown &&
                            ((current.savingsBalanceUgx ?? 0) > 0 ||
                                (current.retainedInterestUgx ?? 0) > 0)
                        ? 'Projected annual interest (on Savings + Retained)'
                        : 'Projected annual interest',
                    value: LG.moneyIn(
                        projection.annualInterestUgx, current.currency),
                    valueColor: LG.navy,
                  ),
                if (projection.effectiveAnnualRatePct > 0 &&
                    projection.periodsPerYear > 1)
                  InfoLabel(
                    label: 'Effective annual rate (compounded)',
                    value:
                        '${projection.effectiveAnnualRatePct.toStringAsFixed(2)}% p.a.',
                  ),
                if (projection.annualDividendUgx > 0)
                  InfoLabel(
                    label: current.hasSaccoBreakdown &&
                            (current.shareCapitalUgx ?? 0) > 0
                        ? 'Projected annual dividend (on Share Capital)'
                        : 'Projected annual dividend',
                    value: LG.moneyIn(
                        projection.annualDividendUgx, current.currency),
                    valueColor: LG.goldDeep,
                  ),
                if (projection.annualInterestUgx > 0 &&
                    projection.annualDividendUgx > 0) ...[
                  const Divider(),
                  InfoLabel(
                    label: 'Total projected annual income',
                    value: LG.moneyIn(
                        projection.totalAnnualIncomeUgx, current.currency),
                    valueColor: LG.navy,
                  ),
                ],
              ]),
            ),
          ],
          if (current.hasSaccoBreakdown) ...[
            const SizedBox(height: 18),
            const SectionTitle(
              'SACCO worth breakdown',
              hint:
                  'Total SACCO worth combines Savings, Share Capital, unwithdrawn Retained Interest/Dividends, and Welfare/Reserve.',
            ),
            SoftCard(
              child: Column(children: [
                if ((current.savingsBalanceUgx ?? 0) > 0)
                  InfoLabel(
                    label: 'Savings / deposits (interest-bearing)',
                    value: LG.moneyIn(
                        current.savingsBalanceUgx!, current.currency),
                    valueColor: LG.navy,
                  ),
                if ((current.shareCapitalUgx ?? 0) > 0)
                  InfoLabel(
                    label: 'Share capital (dividend-bearing)',
                    value: LG.moneyIn(
                        current.shareCapitalUgx!, current.currency),
                    valueColor: LG.goldDeep,
                  ),
                if ((current.retainedInterestUgx ?? 0) > 0)
                  InfoLabel(
                    label: 'Retained interest / dividends (not withdrawn)',
                    value: LG.moneyIn(
                        current.retainedInterestUgx!, current.currency),
                    valueColor: LG.navy,
                  ),
                if (current.shareCount != null && current.shareCount! > 0)
                  InfoLabel(
                    label: 'SACCO shares held',
                    value: current.shareParValueUgx != null &&
                            current.shareParValueUgx! > 0
                        ? '${ExpenseRecord.formatQty(current.shareCount!)} × ${LG.moneyIn(current.shareParValueUgx!, current.currency)}'
                        : '${ExpenseRecord.formatQty(current.shareCount!)} shares',
                  ),
                if ((current.welfareReserveUgx ?? 0) > 0)
                  InfoLabel(
                    label: 'Welfare / reserve',
                    value: LG.moneyIn(
                        current.welfareReserveUgx!, current.currency),
                  ),
                const Divider(),
                InfoLabel(
                  label: 'Total SACCO worth',
                  value: LG.moneyIn(
                      current.saccoTotalWorthUgx, current.currency),
                  valueColor: LG.navy,
                ),
              ]),
            ),
          ],
          if (canManageSubAccounts) ...[
            const SizedBox(height: 18),
            SectionTitle(
              'Sub-accounts (${subAccounts.length})',
              hint:
                  'Sub-accounts managed under this Main account (e.g. SUB ACCOUNT 001 or child accounts with age-limit graduation).',
              action: TextButton.icon(
                onPressed: () => push(
                  context,
                  AssetForm(
                    store: store,
                    kind: current.kind,
                    initialParentAsset: current,
                  ),
                ),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add sub-account'),
              ),
            ),
            if (subAccounts.isEmpty)
              SoftCard(
                onTap: () => push(
                  context,
                  AssetForm(
                    store: store,
                    kind: current.kind,
                    initialParentAsset: current,
                  ),
                ),
                child: const Row(children: [
                  LGIconBadge(
                    icon: Icons.account_tree_outlined,
                    iconColor: LG.goldDeep,
                    background: LG.canvas,
                    size: 38,
                    iconSize: 18,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('No sub-accounts yet',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: LG.navy)),
                        SizedBox(height: 2),
                        Text(
                          'Add SUB ACCOUNT 001 or a managed child account under this main account.',
                          style: TextStyle(color: LG.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.add_circle_outline, color: LG.goldDeep, size: 20),
                ]),
              )
            else
              ResponsiveGrid(
                runSpacing: 10,
                children: subAccounts
                    .map((sub) => AssetTile(
                          asset: sub,
                          store: store,
                          onTap: () => push(
                            context,
                            AssetDetails(store: store, asset: sub),
                          ),
                        ))
                    .toList(),
              ),
          ],
          const SizedBox(height: 16),
          SoftCard(
              child: Column(children: [
            InfoLabel(label: 'Asset class', value: assetTitle(current.kind)),
            if (current.accountHolder.isNotEmpty)
              InfoLabel(label: 'Account holder', value: current.accountHolder),
            if (current.accountLabel.isNotEmpty)
              InfoLabel(label: 'Account label', value: current.accountLabel),
            InfoLabel(
                label: 'Category',
                value: current.category.isEmpty
                    ? 'Not specified'
                    : current.category),
            InfoLabel(
                label: 'Full estimated / stated value',
                value: LG.moneyIn(current.valueUgx, current.currency)),
            InfoLabel(
                label: 'Economic ownership',
                value: '${(current.ownershipBps / 100).toStringAsFixed(2)}%'),
            InfoLabel(label: 'Valuation as of', value: LG.date(current.valuedAt)),
            InfoLabel(
                label: 'Recorded value source',
                value: switch (current.status) {
                  RecordStatus.estimated => 'Estimated',
                  RecordStatus.userEntered => 'User-entered',
                  RecordStatus.verified => 'Verified',
                  RecordStatus.stale => 'Stale',
                }),
            if (current.costUgx > 0)
              InfoLabel(
                  label: 'Original cost',
                  value: LG.moneyIn(current.costUgx, current.currency)),
            if (current.institution.isNotEmpty)
              InfoLabel(label: 'Institution', value: current.institution),
            if (current.accountNumber.isNotEmpty)
              InfoLabel(label: 'Account reference', value: current.accountNumber),
            if (current.location.isNotEmpty)
              InfoLabel(label: 'Location', value: current.location),
          ])),
          if (current.kind == AssetKind.investment &&
              (current.ticker.isNotEmpty ||
                  current.units != null ||
                  current.unitPriceUgx != null ||
                  current.maturityDate != null ||
                  current.dividendYieldBps > 0 ||
                  current.riskProfile.isNotEmpty ||
                  current.interestRateBps > 0)) ...[
            const SizedBox(height: 18),
            const SectionTitle('Investment profile'),
            SoftCard(
              child: Column(children: [
                if (current.ticker.isNotEmpty)
                  InfoLabel(
                      label: 'Instrument / security code',
                      value: current.ticker),
                if (current.units != null)
                  InfoLabel(
                      label: 'Units / shares',
                      value: ExpenseRecord.formatQty(current.units!)),
                if (current.unitPriceUgx != null)
                  InfoLabel(
                      label: 'Unit price',
                      value:
                          LG.moneyIn(current.unitPriceUgx!, current.currency)),
                if (current.dividendYieldBps > 0)
                  InfoLabel(
                      label: 'Expected dividend yield',
                      value:
                          '${(current.dividendYieldBps / 100).toStringAsFixed(2)}% p.a.'),
                if (current.interestFrequency != InterestFrequency.none)
                  InfoLabel(
                      label: 'Interest / coupon',
                      value: current.interestRateIsAnnual
                          ? '${(current.interestRateBps / 100).toStringAsFixed(2)}% p.a. (${interestFrequencyLabel(current.interestFrequency)})'
                          : '${(current.interestRateBps / 100).toStringAsFixed(2)}% (${interestFrequencyLabel(current.interestFrequency)})'),
                if (current.riskProfile.isNotEmpty)
                  InfoLabel(label: 'Risk profile', value: current.riskProfile),
                if (current.maturityDate != null)
                  InfoLabel(
                      label: 'Maturity date',
                      value: LG.date(current.maturityDate!)),
              ]),
            ),
          ],
          if (current.kind == AssetKind.property &&
              (current.tenureType.isNotEmpty ||
                  current.titleNumber.isNotEmpty ||
                  current.landSize.isNotEmpty ||
                  current.occupancyStatus.isNotEmpty ||
                  current.monthlyRentUgx != null ||
                  current.tenantName.isNotEmpty ||
                  current.leaseExpiryDate != null ||
                  current.annualPropertyTaxUgx != null)) ...[
            const SizedBox(height: 18),
            const SectionTitle('Property & title details'),
            SoftCard(
              child: Column(children: [
                if (current.tenureType.isNotEmpty)
                  InfoLabel(label: 'Land tenure', value: current.tenureType),
                if (current.titleNumber.isNotEmpty)
                  InfoLabel(
                      label: 'Title / Block & Plot',
                      value: current.titleNumber),
                if (current.landSize.isNotEmpty)
                  InfoLabel(label: 'Land / floor area', value: current.landSize),
                if (current.occupancyStatus.isNotEmpty)
                  InfoLabel(
                      label: 'Occupancy', value: current.occupancyStatus),
                if (current.monthlyRentUgx != null &&
                    current.monthlyRentUgx! > 0)
                  InfoLabel(
                      label: 'Expected monthly rent',
                      value:
                          LG.moneyIn(current.monthlyRentUgx!, current.currency)),
                if (current.grossRentalYieldPct != null)
                  InfoLabel(
                      label: 'Gross rental yield',
                      value:
                          '${current.grossRentalYieldPct!.toStringAsFixed(2)}% p.a.'),
                if (current.tenantName.isNotEmpty)
                  InfoLabel(
                      label: 'Tenant / manager', value: current.tenantName),
                if (current.leaseExpiryDate != null)
                  InfoLabel(
                      label: 'Lease / tenancy expiry',
                      value: LG.date(current.leaseExpiryDate!)),
                if (current.annualPropertyTaxUgx != null &&
                    current.annualPropertyTaxUgx! > 0)
                  InfoLabel(
                      label: 'Annual property rates',
                      value: LG.moneyIn(
                          current.annualPropertyTaxUgx!, current.currency)),
              ]),
            ),
          ],
          if (current.kind == AssetKind.savings &&
              (current.branchOrChannel.isNotEmpty ||
                  current.minimumBalanceUgx != null ||
                  current.maturityDate != null ||
                  current.isEmergencyFund ||
                  current.interestRateBps > 0)) ...[
            const SizedBox(height: 18),
            const SectionTitle('Savings terms'),
            SoftCard(
              child: Column(children: [
                if (current.branchOrChannel.isNotEmpty)
                  InfoLabel(
                      label: 'Branch / channel',
                      value: current.branchOrChannel),
                if (current.interestFrequency != InterestFrequency.none)
                  InfoLabel(
                      label: 'Interest rate',
                      value: current.interestRateIsAnnual
                          ? '${(current.interestRateBps / 100).toStringAsFixed(2)}% p.a. (${interestFrequencyLabel(current.interestFrequency)})'
                          : '${(current.interestRateBps / 100).toStringAsFixed(2)}% (${interestFrequencyLabel(current.interestFrequency)})'),
                if (current.dividendYieldBps > 0)
                  InfoLabel(
                      label: 'Share capital dividend',
                      value:
                          '${(current.dividendYieldBps / 100).toStringAsFixed(2)}% p.a.'),
                if (current.minimumBalanceUgx != null &&
                    current.minimumBalanceUgx! > 0)
                  InfoLabel(
                      label: 'Minimum / locked balance',
                      value: LG.moneyIn(
                          current.minimumBalanceUgx!, current.currency)),
                if (current.maturityDate != null)
                  InfoLabel(
                      label: 'Maturity date',
                      value: LG.date(current.maturityDate!)),
                if (current.isEmergencyFund)
                  const InfoLabel(
                      label: 'Emergency reserve', value: 'Yes'),
              ]),
            ),
          ],
          if (current.kind == AssetKind.socialSecurity) ...[
            Builder(builder: (_) {
              final access = evaluateSocialSecurityAccess(current);
              final isNssf = access.scheme == SocialSecurityScheme.nssfMandatory ||
                  access.scheme == SocialSecurityScheme.nssfSmartlife ||
                  access.scheme == SocialSecurityScheme.nssfSmartlifeFixed;
              final monthlyTotal =
                  (current.employeeContributionMonthlyUgx ?? 0) +
                      (current.employerContributionMonthlyUgx ?? 0);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 18),
                  SectionTitle(
                    isNssf
                        ? 'NSSF access & restriction status'
                        : 'Social security access & restrictions',
                    hint:
                        'Separates immediately withdrawable amounts from restricted statutory funds based on NSSF Uganda rules (nssfug.org).',
                  ),
                  SoftCard(
                    bordered: true,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(
                              socialSecuritySchemeLabel(access.scheme),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: LG.navy,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            access.isFullyAccessible
                                ? '100% available'
                                : (access.isPartiallyAccessible
                                    ? '${(access.availableRatio * 100).round()}% available'
                                    : 'Restricted'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: access.isFullyAccessible
                                  ? LG.positive
                                  : (access.isPartiallyAccessible
                                      ? LG.goldDeep
                                      : LG.negative),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('AVAILABLE NOW', style: LG.eyebrow()),
                                const SizedBox(height: 3),
                                Text(
                                  LG.moneyIn(
                                      access.availableUgx, current.currency),
                                  style: LG.financialStat(
                                    size: 16,
                                    color: access.availableUgx > 0
                                        ? LG.positive
                                        : LG.navy,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('RESTRICTED ACCESS', style: LG.eyebrow()),
                                const SizedBox(height: 3),
                                Text(
                                  LG.moneyIn(
                                      access.restrictedUgx, current.currency),
                                  style: LG.financialStat(
                                    size: 16,
                                    color: access.restrictedUgx > 0
                                        ? LG.goldDeep
                                        : LG.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ]),
                        if (access.totalBalanceUgx > 0) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.zero,
                            child: SizedBox(
                              height: 7,
                              child: Row(children: [
                                if (access.availableUgx > 0)
                                  Expanded(
                                    flex: access.availableUgx,
                                    child: Container(color: LG.navy),
                                  ),
                                if (access.restrictedUgx > 0)
                                  Expanded(
                                    flex: access.restrictedUgx,
                                    child: Container(color: LG.gold),
                                  ),
                              ]),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Container(height: 1, color: LG.line),
                        const SizedBox(height: 8),
                        InfoLabel(
                          label: 'Active status',
                          value: access.activeRuleLabel,
                          valueColor: LG.navy,
                        ),
                        InfoLabel(
                          label: 'Next unlock',
                          value: access.nextUnlockHeadline,
                        ),
                        if (access.mandatoryBalanceUgx > 0 &&
                            access.voluntaryBalanceUgx > 0) ...[
                          InfoLabel(
                            label: 'Mandatory portion (restricted rules)',
                            value: LG.moneyIn(access.mandatoryBalanceUgx,
                                current.currency),
                          ),
                          if (access.smartlifeFlexiBalanceUgx > 0)
                            InfoLabel(
                              label: 'Smartlife Flexi (withdrawable)',
                              value: LG.moneyIn(access.smartlifeFlexiBalanceUgx,
                                  current.currency),
                              valueColor: LG.positive,
                            ),
                          if (access.smartlifeFixedBalanceUgx > 0)
                            InfoLabel(
                              label: 'Smartlife Fixed (withdrawable)',
                              value: LG.moneyIn(access.smartlifeFixedBalanceUgx,
                                  current.currency),
                              valueColor: LG.positive,
                            ),
                        ],
                        if (access.memberAgeYears != null)
                          InfoLabel(
                            label: 'Member age',
                            value: '${access.memberAgeYears} years',
                          ),
                        if (access.contributionMonthsEffective > 0)
                          InfoLabel(
                            label: 'Contribution history',
                            value:
                                '${access.contributionYearsEffective.toStringAsFixed(1)} yrs (${access.contributionMonthsEffective} mos${access.isContributionMonthsEstimated ? ' est.' : ' verified'})',
                          ),
                        if ((current.midtermWithdrawnUgx ?? 0) > 0)
                          InfoLabel(
                            label: 'Midterm already drawn',
                            value: LG.moneyIn(
                                current.midtermWithdrawnUgx!, current.currency),
                            valueColor: LG.goldDeep,
                          ),
                        if (monthlyTotal > 0)
                          InfoLabel(
                            label: 'Monthly contribution',
                            value: LG.moneyIn(monthlyTotal, current.currency),
                          ),
                        if (current.interestFrequency !=
                                InterestFrequency.none &&
                            current.interestRateBps > 0)
                          InfoLabel(
                            label: current.rateDeclaredByBoard
                                ? 'Declared annual interest${current.rateDeclarationYear != null ? ' (${current.rateDeclarationYear})' : ''}'
                                : 'Annual interest rate',
                            value:
                                '${(current.interestRateBps / 100).toStringAsFixed(2)}% p.a.',
                            valueColor: LG.goldDeep,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  SectionTitle(
                    isNssf
                        ? 'NSSF Uganda withdrawal terms'
                        : 'Scheme withdrawal terms',
                    hint: isNssf
                        ? 'Statutory NSSF Uganda benefit categories per nssfug.org & the NSSF Amendment Act.'
                        : 'Withdrawal eligibility criteria and supporting documentation.',
                  ),
                  SoftCard(
                    bordered: true,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    child: Column(
                      children: [
                        for (var i = 0; i < access.terms.length; i++) ...[
                          () {
                            final t = access.terms[i];
                            final (statusLabel, statusColor) =
                                switch (t.status) {
                              WithdrawalTermStatus.eligible => (
                                  'Eligible',
                                  LG.positive
                                ),
                              WithdrawalTermStatus.pending => (
                                  'Pending',
                                  LG.goldDeep
                                ),
                              WithdrawalTermStatus.conditional => (
                                  'Conditional',
                                  LG.muted
                                ),
                            };
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.title,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                            color: LG.navy,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        statusLabel,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11.5,
                                          color: statusColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    t.statutoryRule,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: LG.muted,
                                        height: 1.35),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.statusNote,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: t.status ==
                                                    WithdrawalTermStatus
                                                        .eligible
                                                ? LG.positive
                                                : LG.navy,
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                      if (t.eligibleAmountUgx > 0) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          LG.moneyIn(t.eligibleAmountUgx,
                                              current.currency, true),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: LG.positive,
                                            fontFeatures: LG.tabular,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (t.requiredDocuments.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Required: ${t.requiredDocuments.join(' · ')}',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: LG.subtle,
                                          height: 1.35),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }(),
                          if (i < access.terms.length - 1)
                            const Divider(height: 1),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            }),
          ],
          if (current.kind == AssetKind.other &&
              (current.makeModelYear.isNotEmpty ||
                  current.serialOrRegNumber.isNotEmpty ||
                  current.condition.isNotEmpty ||
                  current.depreciationRateBps > 0)) ...[
            const SizedBox(height: 18),
            const SectionTitle('Asset specifications'),
            SoftCard(
              child: Column(children: [
                if (current.makeModelYear.isNotEmpty)
                  InfoLabel(
                      label: 'Make / model / year',
                      value: current.makeModelYear),
                if (current.serialOrRegNumber.isNotEmpty)
                  InfoLabel(
                      label: 'Reg / serial / VIN',
                      value: current.serialOrRegNumber),
                if (current.condition.isNotEmpty)
                  InfoLabel(label: 'Condition', value: current.condition),
                if (current.depreciationRateBps > 0)
                  InfoLabel(
                      label: 'Annual depreciation',
                      value:
                          '${(current.depreciationRateBps / 100).toStringAsFixed(2)}% p.a.'),
              ]),
            ),
          ],
          if (current.acquiredAt != null ||
              current.liquidity.isNotEmpty ||
              current.coOwners.isNotEmpty ||
              current.custodianContact.isNotEmpty ||
              (current.insuredValueUgx != null &&
                  current.insuredValueUgx! > 0) ||
              current.insurancePolicyRef.isNotEmpty) ...[
            const SizedBox(height: 18),
            const SectionTitle('Ownership, insurance & custody'),
            SoftCard(
              child: Column(children: [
                if (current.acquiredAt != null)
                  InfoLabel(
                      label: 'Acquired on',
                      value: LG.date(current.acquiredAt!)),
                if (current.liquidity.isNotEmpty)
                  InfoLabel(label: 'Liquidity', value: current.liquidity),
                if (current.coOwners.isNotEmpty)
                  InfoLabel(
                      label: 'Co-owners / joint holders',
                      value: current.coOwners),
                if (current.custodianContact.isNotEmpty)
                  InfoLabel(
                      label: 'Custodian / advisor',
                      value: current.custodianContact),
                if (current.insuredValueUgx != null &&
                    current.insuredValueUgx! > 0)
                  InfoLabel(
                      label: 'Insured value',
                      value: LG.moneyIn(
                          current.insuredValueUgx!, current.currency)),
                if (current.insurancePolicyRef.isNotEmpty)
                  InfoLabel(
                      label: 'Insurance policy ref',
                      value: current.insurancePolicyRef),
              ]),
            ),
          ],
          Builder(builder: (context) {
            final assignedHolders = <(BeneficiaryRecord, AssetAssignment)>[
              for (final b in store.state.beneficiaries)
                for (final a in b.assetAssignments)
                  if (a.assetId == current.id) (b, a),
            ];
            final totalAssignedBps = assignedHolders.fold<int>(
                0, (sum, item) => sum + item.$2.shareBps);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 18),
                SectionTitle(
                  'Legacy & beneficiary assignments',
                  hint:
                      'Non-binding estate planning assignments linking this asset to beneficiaries by percentage with protective Terms & Conditions.',
                  action: TextButton(
                    onPressed: () =>
                        push(context, BeneficiariesScreen(store: store)),
                    child: Text(assignedHolders.isEmpty ? 'Assign' : 'Manage'),
                  ),
                ),
                if (assignedHolders.isEmpty)
                  SoftCard(
                    bordered: true,
                    onTap: () => push(
                      context,
                      store.state.beneficiaries.isEmpty
                          ? BeneficiaryFormScreen(
                              store: store,
                              initialAssetId: current.id,
                            )
                          : BeneficiariesScreen(store: store),
                    ),
                    child: const Row(children: [
                      LGIconBadge(
                        icon: Icons.family_restroom_outlined,
                        iconColor: LG.goldDeep,
                        size: 38,
                        iconSize: 18,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Not yet assigned to a beneficiary',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: LG.navy,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Link to beneficiaries by % and add protective terms (No Sale, No Litigation, Creditor Shield).',
                              style: TextStyle(color: LG.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          color: LG.subtle, size: 18),
                    ]),
                  )
                else
                  SoftCard(
                    bordered: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InfoLabel(
                          label: 'Total assigned',
                          value:
                              '${(totalAssignedBps / 100).toStringAsFixed(0)}% of 100%',
                          valueColor: totalAssignedBps == 10000
                              ? LG.navy
                              : LG.goldDeep,
                        ),
                        for (final item in assignedHolders) ...[
                          const Divider(),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Expanded(
                                    child: Text(
                                      '${item.$1.name} (${item.$1.relationship})',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        color: LG.navy,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${item.$2.sharePct.toStringAsFixed(item.$2.shareBps % 100 == 0 ? 0 : 1)}%',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: LG.navy,
                                      fontFeatures: LG.tabular,
                                    ),
                                  ),
                                ]),
                                if (item.$2.releaseAge != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Vesting age: ${item.$2.releaseAge} years',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: LG.muted,
                                    ),
                                  ),
                                ],
                                if (item.$2.allTerms.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: item.$2.allTerms
                                        .map((t) => Pill(t, textColor: LG.navy))
                                        .toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          }),
          if (current.kind == AssetKind.property) ...[
            const SizedBox(height: 18),
            const SectionTitle('Property equity'),
            SoftCard(
                child: Column(children: [
              InfoLabel(
                  label: 'Owned property value',
                  value: LG.money(current.attributableUgx)),
              InfoLabel(
                  label: 'Linked mortgage debt',
                  value: LG.money(linked.fold<int>(
                      0, (a, x) => a + x.attributableUgx))),
              const Divider(),
              InfoLabel(
                  label: 'Property equity',
                  value:
                      LG.money(propertyEquity(current, store.state.liabilities)))
            ])),
            const SizedBox(height: 8),
            const Text(
                'Mortgage balances are deducted once in consolidated net worth.',
                style: TextStyle(color: LG.muted, fontSize: 11)),
          ],
          if (current.notes.isNotEmpty) ...[
            const SizedBox(height: 18),
            const SectionTitle('Notes'),
            SoftCard(child: Text(current.notes))
          ],
          const SizedBox(height: 16),
          SoftCard(
              onTap: () =>
                  push(context, ValuationHistoryScreen(store: store, asset: current)),
              child: const Row(children: [
                Icon(Icons.history, color: LG.sage),
                SizedBox(width: 12),
                Expanded(
                    child: Text('Valuation history',
                        style: TextStyle(fontWeight: FontWeight.w700))),
                Icon(Icons.chevron_right, color: LG.muted)
              ])),
          const SizedBox(height: 10),
          SoftCard(
              onTap: () =>
                  push(context, AssetPerformanceScreen(store: store, asset: current)),
              child: const Row(children: [
                Icon(Icons.insights_outlined, color: LG.sage),
                SizedBox(width: 12),
                Expanded(
                    child: Text('Performance',
                        style: TextStyle(fontWeight: FontWeight.w700))),
                Icon(Icons.chevron_right, color: LG.muted)
              ])),
          if (current.kind == AssetKind.property) ...[
            const SizedBox(height: 10),
            SoftCard(
                onTap: () => push(context, RentalIncomeScreen(store: store)),
                child: const Row(children: [
                  Icon(Icons.real_estate_agent_outlined, color: LG.sage),
                  SizedBox(width: 12),
                  Expanded(
                      child: Text('Recorded property income',
                          style: TextStyle(fontWeight: FontWeight.w700))),
                  Icon(Icons.chevron_right, color: LG.muted)
                ]))
          ],
          if (linkedEvents.isNotEmpty) ...[
            const SizedBox(height: 18),
            SectionTitle('Linked transactions (${linkedEvents.length})'),
            ...linkedEvents.take(5).map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    onTap: () => push(
                        context, TransactionDetailScreen(store: store, event: e)),
                    child: Row(children: [
                      const Icon(Icons.receipt_long_outlined,
                          color: LG.sage, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.description,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700, fontSize: 13)),
                              Text('${e.kind.name} · ${LG.date(e.occurredAt)}',
                                  style: const TextStyle(
                                      color: LG.muted, fontSize: 11)),
                            ]),
                      ),
                      Text(LG.money(e.amountUgx, compact: true),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                  ),
                )),
          ],
          const SizedBox(height: 18),
          AttachmentsBlock(
            title: 'Statements & documents',
            helpText:
                'Keep account statements, title deeds and reports with the asset. Stored encrypted on this device.',
            store: store,
            attachments: current.attachments,
            onAdd: ({required bytes, required filename, required mimeType}) =>
                store.addAssetAttachment(
                    assetId: current.id,
                    bytes: bytes,
                    filename: filename,
                    mimeType: mimeType),
            onRemove: (i) => store.removeAssetAttachment(current.id, i),
          ),
          if (current.interestFrequency != InterestFrequency.none ||
              current.kind == AssetKind.investment ||
              current.kind == AssetKind.savings) ...[
            const SizedBox(height: 18),
            const SectionTitle('Quick actions'),
            Row(children: [
              Expanded(
                child: _QuickAction(
                  icon: Icons.percent_rounded,
                  label: 'Record interest',
                  onTap: () => _recordInterestSheet(context, store, current),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickAction(
                  icon: Icons.north_east_rounded,
                  label: 'Record deposit',
                  onTap: () => _recordDepositSheet(context, store, current),
                ),
              ),
            ]),
            if (current.interestFrequency != InterestFrequency.none &&
                current.interestRateBps > 0) ...[
              const SizedBox(height: 10),
              Text(
                  '${interestFrequencyLabel(current.interestFrequency)} • ${(current.interestRateBps / 100).toStringAsFixed(2)}% → estimated ${LG.money(current.projectedPeriodInterestUgx)} per period',
                  style: const TextStyle(color: LG.muted, fontSize: 13)),
            ],
          ],
          const SizedBox(height: 24),
          ElevatedButton.icon(
              onPressed: () => push(
                  context,
                  AssetForm(
                      store: store, kind: current.kind, existing: current)),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit asset')),
          const SizedBox(height: 10),
          TextButton(
              onPressed: () =>
                  confirmArchive(context, () => store.archiveAsset(current)),
              child: const Text('Archive asset',
                  style: TextStyle(color: LG.negative))),
        ]);
      });
}

/// Bottom sheet that posts an interest LedgerEvent against [asset]. The
/// amount pre-fills from the asset's stored rate × attributable value so
/// a one-tap "accept" works for routine entries; users can override.
Future<void> _recordInterestSheet(
    BuildContext context, PortfolioStore store, WealthAsset asset) async {
  final amount = TextEditingController(
      text: asset.projectedPeriodInterestUgx > 0
          ? asset.projectedPeriodInterestUgx.toString()
          : '');
  final notes = TextEditingController();
  DateTime day = DateTime.now();
  final key = GlobalKey<FormState>();
  bool busy = false;
  try {
    await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero),
    builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheetState) {
        return Padding(
          padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Icon(Icons.percent_rounded, color: LG.sage),
                  const SizedBox(width: 10),
                  Text('Record interest',
                      style: Theme.of(ctx).textTheme.titleLarge),
                ]),
                const SizedBox(height: 6),
                Text('Posts an immutable interest entry for ${asset.name}.',
                    style:
                        const TextStyle(color: LG.muted, fontSize: 13)),
                const SizedBox(height: 18),
                FormFieldBlock(
                  title: 'Amount (UGX)',
                  required: true,
                  help: asset.interestRateBps > 0
                      ? 'Pre-filled from ${(asset.interestRateBps / 100).toStringAsFixed(2)}% at ${interestFrequencyLabel(asset.interestFrequency).toLowerCase()}. Override if the statement differs.'
                      : null,
                  child: TextFormField(
                    controller: amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))
                    ],
                    decoration: const InputDecoration(hintText: '0'),
                    validator: requireDecimalAmount,
                  ),
                ),
                FormFieldBlock(
                  title: 'Date credited',
                  child: SoftCard(
                    onTap: () async {
                      final d = await showDatePicker(
                          context: ctx,
                          initialDate: day,
                          firstDate: DateTime(1990),
                          lastDate: DateTime.now());
                      if (d != null) setSheetState(() => day = d);
                    },
                    child: Row(children: [
                      const Icon(Icons.calendar_today_outlined,
                          color: LG.sage, size: 18),
                      const SizedBox(width: 12),
                      Text(LG.date(day)),
                    ]),
                  ),
                ),
                FormFieldBlock(
                  title: 'Notes (optional)',
                  child: TextFormField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        hintText: 'Statement reference, period'),
                  ),
                ),
                const SizedBox(height: 4),
                ElevatedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          if (!key.currentState!.validate()) return;
                          HapticFeedback.mediumImpact();
                          setSheetState(() => busy = true);
                          await store.postEvent(LedgerEvent(
                              id: makeId(),
                              description:
                                  'Interest: ${asset.name}',
                              kind: EventKind.interest,
                              amountUgx:
                                  parseDecimalAmount(amount.text) ?? 0,
                              occurredAt: day,
                              assetId: asset.id,
                              notes: notes.text.trim()));
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                  icon: const Icon(Icons.check),
                  label: Text(busy ? 'Posting…' : 'Post interest'),
                ),
              ],
            ),
          ),
        );
      });
    },
  );
  } finally {
    amount.dispose();
    notes.dispose();
  }
}

/// Bottom sheet that posts a contribution LedgerEvent AND bumps the
/// asset's current value by the deposit amount.
Future<void> _recordDepositSheet(
    BuildContext context, PortfolioStore store, WealthAsset asset) async {
  final amount = TextEditingController();
  final notes = TextEditingController();
  DateTime day = DateTime.now();
  final key = GlobalKey<FormState>();
  bool busy = false;
  try {
    await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero),
    builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheetState) {
        return Padding(
          padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Icon(Icons.north_east_rounded, color: LG.gold),
                  const SizedBox(width: 10),
                  Text('Record deposit',
                      style: Theme.of(ctx).textTheme.titleLarge),
                ]),
                const SizedBox(height: 6),
                Text(
                    'Logs a contribution into ${asset.name} and increases the current value by the same amount.',
                    style:
                        const TextStyle(color: LG.muted, fontSize: 13)),
                const SizedBox(height: 18),
                FormFieldBlock(
                  title: 'Deposit amount (UGX)',
                  required: true,
                  child: TextFormField(
                    controller: amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))
                    ],
                    decoration: const InputDecoration(hintText: '0'),
                    validator: requireDecimalAmount,
                  ),
                ),
                FormFieldBlock(
                  title: 'Date deposited',
                  child: SoftCard(
                    onTap: () async {
                      final d = await showDatePicker(
                          context: ctx,
                          initialDate: day,
                          firstDate: DateTime(1990),
                          lastDate: DateTime.now());
                      if (d != null) setSheetState(() => day = d);
                    },
                    child: Row(children: [
                      const Icon(Icons.calendar_today_outlined,
                          color: LG.sage, size: 18),
                      const SizedBox(width: 12),
                      Text(LG.date(day)),
                    ]),
                  ),
                ),
                FormFieldBlock(
                  title: 'Notes (optional)',
                  child: TextFormField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        hintText: 'Source, reference'),
                  ),
                ),
                const SizedBox(height: 4),
                ElevatedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          if (!key.currentState!.validate()) return;
                          HapticFeedback.mediumImpact();
                          setSheetState(() => busy = true);
                          final delta =
                              parseDecimalAmount(amount.text) ?? 0;
                          await store.postEvent(LedgerEvent(
                              id: makeId(),
                              description:
                                  'Deposit: ${asset.name}',
                              kind: EventKind.contribution,
                              amountUgx: delta,
                              occurredAt: day,
                              assetId: asset.id,
                              notes: notes.text.trim()));
                          // Push the asset value up by the deposit so
                          // the net-worth number stays consistent with
                          // the ledger. Keeps the previous valuedAt so
                          // we don't accidentally reset staleness.
                          await store.upsertAsset(asset.copyWith(
                              valueUgx: asset.valueUgx + delta));
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                  icon: const Icon(Icons.check),
                  label: Text(busy ? 'Posting…' : 'Post deposit'),
                ),
              ],
            ),
          ),
        );
      });
    },
  );
  } finally {
    amount.dispose();
    notes.dispose();
  }
}

class DebtsScreen extends StatelessWidget {
  final PortfolioStore store;
  const DebtsScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final debts =
            store.state.liabilities.where((x) => !x.archived).toList();
        return ScreenPage(
            title: 'Liabilities',
            subtitle: 'Track loans and mortgages separately from assets.',
            children: [
              SoftCard(
                  color: LG.navy,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('TOTAL OUTSTANDING',
                            style: LG.eyebrow(color: LG.onDarkMuted)),
                        const SizedBox(height: 8),
                        Text(LG.money(store.totals.liabilities),
                            style: LG.financialHero(size: 28))
                      ])),
              const SizedBox(height: 18),
              if (debts.isEmpty)
                const EmptySection(
                    title: 'No liabilities recorded',
                    detail:
                        'Add loans and mortgages for an accurate net-worth view.')
              else
                ...debts.map((d) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Semantics(
                        container: true,
                        button: true,
                        label:
                            '${d.name}. Outstanding ${LG.money(d.attributableUgx)}. As of ${LG.date(d.asOf)}.',
                        child: SoftCard(
                            onTap: () => push(
                                context,
                                LiabilityDetailScreen(
                                    store: store, liability: d)),
                            child: Column(children: [
                              Row(children: [
                                const Icon(Icons.account_balance_outlined,
                                    color: LG.navy, size: 20),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Text(d.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14.5))),
                                Text(LG.money(d.attributableUgx, compact: true),
                                    style: LG.financialCell()),
                                const SizedBox(width: 6),
                                const Icon(Icons.chevron_right,
                                    color: LG.muted, size: 18)
                              ]),
                              const SizedBox(height: 8),
                              InfoLabel(label: 'As of', value: LG.date(d.asOf))
                            ]))))),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                  onPressed: () => push(context, LiabilityForm(store: store)),
                  icon: const Icon(Icons.add),
                  label: const Text('Add liability')),
            ]);
      });
}

class ReportsScreen extends StatelessWidget {
  final PortfolioStore store;
  const ReportsScreen({super.key,required this.store});
  @override Widget build(BuildContext context) {
    final total=store.totals;
    return paddedBody([
      const SizedBox(height: 10),
      const PageHeading(
        'Reports & insights',
        subtitle: 'Understand your financial standing, performance, and legacy.',
      ),
      SoftCard(color:LG.navy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Text('NET WORTH',style:LG.eyebrow(color:LG.onDarkMuted)),
          const SizedBox(width:4),
          const InfoHint(title:'Net worth basis',message:'Based on current user-entered and estimated values recorded in your portfolio.',color:LG.onDarkMuted,size:14),
        ]),
        const SizedBox(height:8),
        Container(width:28,height:2,color:LG.gold),
        const SizedBox(height:8),
        Text(LG.money(total.netWorth),style:LG.financialHero(size:28)),
      ])),
      const SizedBox(height:12),
      ReportContextBar(store:store,kind:ReportKind.fullWealth),
      const SizedBox(height:20),
      const SectionTitle('Statement of financial position'),
      SoftCard(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),child:Column(children:[
        InfoLabel(label:'Gross financial holdings',value:LG.money(total.investments+total.savings)),
        const Divider(),
        InfoLabel(label:'Owner-attributable property',value:LG.money(total.property)),
        const Divider(),
        InfoLabel(label:'Other assets',value:LG.money(total.other)),
        const Divider(),
        InfoLabel(label:'Gross assets',value:LG.money(total.grossAssets)),
        const Divider(),
        InfoLabel(label:'Liabilities',value:'− ${LG.money(total.liabilities)}',valueColor:LG.negative),
        const Divider(),
        InfoLabel(label:'Net worth',value:LG.money(total.netWorth)),
      ])),const SizedBox(height:20),const SectionTitle('Asset allocation'),
      SoftCard(child:WealthBreakdown(values:{'Investments':total.investments,'Property':total.property,
        'Savings':total.savings,'Other':total.other})),
      const SizedBox(height:20),const SectionTitle('Cashflow records'),
      SoftCard(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),child:Column(children:[
        InfoLabel(label:'Recorded net external contributions',value:LG.money(externalContributions(store.state.events))),
        const Divider(),
        InfoLabel(label:'Recorded net income after costs',value:LG.money(realizedIncome(store.state.events))),
      ])),
      const SizedBox(height:20),
      const SectionTitle(
        'Returns per asset',
        hint:'Tap an asset to view cashflows and valuation history. TWR is annualized; XIRR incorporates contributions, withdrawals, distributions, and current value.',
      ),
      ReturnsList(store:store),
      const SizedBox(height:18),const SectionTitle('Detailed reports'),
      SoftCard(padding:const EdgeInsets.symmetric(horizontal:16,vertical:4),child:Column(children:[
        ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.account_balance_wallet_outlined,color:LG.navy,size:20),
          title:const Text('Financial position',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,WealthStatementScreen(store:store))),
        const Divider(),ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.payments_outlined,color:LG.navy,size:20),
          title:const Text('Cash flow & income',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,CashFlowScreen(store:store))),
        const Divider(),ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.home_work_outlined,color:LG.navy,size:20),
          title:const Text('Rental income',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,RentalIncomeScreen(store:store))),
        const Divider(),ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.shopping_bag_outlined,color:LG.navy,size:20),
          title:const Text('Daily expenses & receipts',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,ExpensesScreen(store:store))),
        const Divider(),ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.family_restroom_outlined,color:LG.navy,size:20),
          title:const Text('Legacy continuity packet',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,BeneficiariesScreen(store:store))),
        const Divider(),ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.tune_outlined,color:LG.navy,size:20),
          title:const Text('Target allocation & drift',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,AllocationScreen(store:store))),
        const Divider(),ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.insights_outlined,color:LG.navy,size:20),
          title:const Text('Historical wealth trend',style:TextStyle(fontWeight:FontWeight.w600,fontSize:14)),trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),
          onTap:()=>push(context,HistoricalTrendScreen(store:store))),
      ])),
    ]);
  }
}

class ReturnsList extends StatelessWidget {
  final PortfolioStore store;
  const ReturnsList({super.key,required this.store});
  @override Widget build(BuildContext context){
    final now=DateTime.now();
    final rows=store.state.assets.where((a)=>!a.archived)
      .map((a)=>(a,assetReturns(a,store.state.valuations,store.state.events,now)))
      .where((row)=>row.$2.hasAny).toList();
    if(rows.isEmpty){
      return const SoftCard(child:Row(children:[
        Icon(Icons.insights_outlined,color:LG.muted,size:18),
        SizedBox(width:10),
        Expanded(child:Text('No return series available yet',style:TextStyle(color:LG.muted,fontSize:13))),
        InfoHint(title:'Asset returns',message:'Returns appear once an asset has at least two dated valuations or linked cashflows.',size:15),
      ]));
    }
    String fmt(double? v)=>v==null?'—':'${(v*100).toStringAsFixed(1)}%';
    return SoftCard(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),child:Column(children:[
      for(var i=0;i<rows.length;i++)...[
        InkWell(
          onTap:()=>push(context,AssetPerformanceScreen(store:store,asset:rows[i].$1)),
          borderRadius:BorderRadius.zero,
          child:Padding(padding:const EdgeInsets.symmetric(vertical:10),
            child:Row(children:[Expanded(child:Text(rows[i].$1.name,
              style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14))),
              Text('TWR ${fmt(rows[i].$2.twr)}  ·  XIRR ${fmt(rows[i].$2.xirr)}',
                style:LG.financialCell(
                  size:12.5,
                  color: (rows[i].$2.twr ?? rows[i].$2.xirr ?? 0) > 0
                      ? LG.positive
                      : ((rows[i].$2.twr ?? rows[i].$2.xirr ?? 0) < 0
                          ? LG.negative
                          : LG.ink),
                )),
              const SizedBox(width:6),
              const Icon(Icons.chevron_right,color:LG.muted,size:18)]))),
        if(i<rows.length-1)const Divider(),
      ],
    ]));
  }
}

class TransactionsScreen extends StatefulWidget {
  final PortfolioStore store;
  const TransactionsScreen({super.key, required this.store});
  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final _search = TextEditingController();
  EventKind? _kindFilter;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final all = [...widget.store.state.events]
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
        final events = all.where((e) {
          if (_kindFilter != null && e.kind != _kindFilter) return false;
          if (q.isEmpty) return true;
          return e.description.toLowerCase().contains(q) ||
              e.kind.name.toLowerCase().contains(q) ||
              e.notes.toLowerCase().contains(q);
        }).toList();
        return ScreenPage(
            title: 'Transactions',
            subtitle: 'A record of money movements and income.',
            children: [
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, color: LG.sage),
                  hintText: 'Filter transactions by description or note',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    LGFilterChip(
                      label: 'All',
                      selected: _kindFilter == null,
                      onTap: () => setState(() => _kindFilter = null),
                    ),
                    const SizedBox(width: 8),
                    for (final k in EventKind.values) ...[
                      LGFilterChip(
                        label: k.name,
                        selected: _kindFilter == k,
                        onTap: () => setState(() => _kindFilter = k),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (events.isEmpty)
                const EmptySection(
                    title: 'No matching transactions',
                    detail:
                        'Add contributions, income, rental receipts or expenses.')
              else
                ...events.map((e) {
                  final reversed = eventIsReversed(e, all);
                  final label =
                      '${e.description}. ${e.kind.name}. ${LG.money(e.amountUgx)}. ${LG.date(e.occurredAt)}.'
                      '${reversed ? ' Reversed.' : ''}';
                  return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Semantics(
                          container: true,
                          button: true,
                          label: label,
                          child: SoftCard(
                              onTap: () => push(
                                  context,
                                  TransactionDetailScreen(
                                      store: widget.store, event: e)),
                              child: Row(children: [
                                Icon(
                                    e.kind == EventKind.reversal
                                        ? Icons.undo
                                        : Icons.receipt_long_outlined,
                                    color: LG.navy,
                                    size: 19),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Text(e.description,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 4),
                                      Text(
                                          '${e.kind.name} · ${LG.date(e.occurredAt)}',
                                          style: const TextStyle(
                                              fontSize: 11, color: LG.muted)),
                                      if (reversed)
                                        const Text('Reversed',
                                            style: TextStyle(
                                                color: LG.negative,
                                                fontSize: 11)),
                                    ])),
                                Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      () {
                                        final isOutflow = [
                                          EventKind.withdrawal,
                                          EventKind.expense,
                                          EventKind.fee,
                                          EventKind.tax,
                                        ].contains(e.kind);
                                        final isInflow = [
                                          EventKind.dividend,
                                          EventKind.interest,
                                          EventKind.rent,
                                          EventKind.contribution,
                                        ].contains(e.kind);
                                        final prefix = isOutflow
                                            ? '- '
                                            : (isInflow ? '+ ' : '');
                                        final color = reversed
                                            ? LG.muted
                                            : (isOutflow
                                                ? LG.negative
                                                : (isInflow
                                                    ? LG.positive
                                                    : LG.navy));
                                        return Text(
                                          '$prefix${LG.money(e.amountUgx, compact: true)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: color,
                                            fontFeatures: LG.tabular,
                                          ),
                                        );
                                      }(),
                                      const SizedBox(height: 4),
                                      const Icon(Icons.chevron_right,
                                          color: LG.muted, size: 18),
                                    ])
                              ]))));
                }),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                  onPressed: () => push(context, EventForm(store: widget.store)),
                  icon: const Icon(Icons.add),
                  label: const Text('Record transaction')),
            ]);
      });
}

class MoreScreen extends StatelessWidget {
  final PortfolioStore store;
  const MoreScreen({super.key,required this.store});
  @override Widget build(BuildContext context)=>paddedBody([
    const SizedBox(height:8),const PageHeading('More',subtitle:'Tools, estate continuity, security, and app settings.'),
    SoftCard(onTap:()=>push(context,ProfileScreen(store:store)),child:Row(children:[
      CircleAvatar(backgroundColor:LG.navy,child:Text(store.state.ownerName.isEmpty?'LG':store.state.ownerName.substring(0,1).toUpperCase(),
        style:const TextStyle(fontWeight:FontWeight.w800,color:LG.goldLight))),
      const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(store.state.ownerName.isEmpty?'Private portfolio':store.state.ownerName,style:const TextStyle(fontWeight:FontWeight.w800)),
        const SizedBox(height:4),Text(store.isDemoMode?'Demo mode · Tap to create real account':(OnlineScope.maybeOf(context)?.sync!=null?'E2E encrypted portfolio':'On-device portfolio'),style:TextStyle(color:store.isDemoMode?LG.goldDeep:LG.muted,fontSize:12,fontWeight:store.isDemoMode?FontWeight.w600:FontWeight.w400))])),
      const Icon(Icons.chevron_right,color:LG.muted),
    ])),
    const SizedBox(height:22),const SectionTitle('Daily tools & planning'),
    SoftCard(child:Column(children:[
      _moreItem(context,Icons.search_rounded,'Search portfolio',PortfolioSearchScreen(store:store)),
      const Divider(),_moreItem(context,Icons.shopping_bag_outlined,'Daily expenses',ExpensesScreen(store:store)),
      const Divider(),_moreItem(context,Icons.receipt_long_outlined,'Transactions',TransactionsScreen(store:store)),
      const Divider(),_moreItem(context,Icons.savings_outlined,'Investments & savings',InvestmentOverviewScreen(store:store)),
      const Divider(),_moreItem(context,Icons.track_changes_outlined,'Wealth goals',GoalsScreen(store:store)),
      const Divider(),_moreItem(context,Icons.event_repeat_outlined,'Scheduled contributions',ScheduledContributionsScreen(store:store)),
      const Divider(),_moreItem(context,Icons.currency_exchange_outlined,'FX reference rates',FxRatesScreen(store:store)),
      const Divider(),_moreItem(context,Icons.event_available_outlined,'Reminders',RemindersScreen(store:store)),
      const Divider(),_moreItem(context,Icons.folder_copy_outlined,'Document records',DocumentsScreen(store:store)),
    ])),
    const SizedBox(height:22),const SectionTitle('Estate & continuity'),
    SoftCard(child:Column(children:[
      _moreItem(context,Icons.family_restroom_outlined,'Beneficiaries & legacy',BeneficiariesScreen(store:store)),
      const Divider(),_moreItem(context,Icons.people_outline,'Trusted contacts',LegacyScreen(store:store)),
      const Divider(),_moreItem(context,Icons.notifications_none_outlined,'Notifications & alerts',NotificationsCenterScreen(store:store)),
    ])),
    const SizedBox(height:22),const SectionTitle('Security & system'),
    SoftCard(child:Column(children:[
      if (AppLockScope.maybeOf(context) != null) ...[
        _moreItem(
          context,
          Icons.phonelink_lock_outlined,
          'App lock & auto-logout',
          AppLockSettingsScreen(
            store: store,
            appLock: AppLockScope.maybeOf(context)!,
          ),
        ),
        const Divider(),
      ],
      _moreItem(context,Icons.lock_outline,'Vault encryption',EncryptionSetupScreen(store:store)),
      const Divider(),_moreItem(context,Icons.shield_outlined,'Security & privacy',SecurityCenterScreen(store:store)),
      const Divider(),_moreItem(context,Icons.settings_outlined,'Data, backup & sync',SettingsScreen(store:store)),
      const Divider(),_moreItem(context,Icons.credit_card_outlined,'Subscription & billing',const SubscriptionScreen()),
      const Divider(),_moreItem(context,Icons.help_outline,'Help & guidance',const HelpCenterScreen()),
      const Divider(),_moreItem(context,Icons.info_outline,'About LonyoGang',const AboutScreen()),
      const Divider(),
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.logout_rounded, color: LG.navy, size: 20),
        title: const Text('Sign out',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        trailing: const Icon(Icons.chevron_right, color: LG.muted, size: 18),
        onTap: () => runSignOut(context, store),
      ),
      const Divider(),
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.delete_sweep_outlined,
            color: LG.negative, size: 20),
        title: const Text('Reset database to 0',
            style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: LG.negative)),
        trailing: const Icon(Icons.chevron_right, color: LG.muted, size: 18),
        onTap: () => runLocalReset(context, store),
      ),
    ])),
  ]);
  Widget _moreItem(BuildContext context,IconData icon,String name,Widget target)=>ListTile(
    dense:true,
    contentPadding:EdgeInsets.zero,leading:Icon(icon,color:LG.navy,size:20),title:Text(name,
      style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
    trailing:const Icon(Icons.chevron_right,color:LG.muted,size:18),onTap:()=>push(context,target));
}

class ScreenPage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final List<Widget> children;
  const ScreenPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    required this.children,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(width: 4),
                InfoHint(title: title, message: subtitle!, size: 17),
              ],
            ],
          ),
          actions: actions,
        ),
        body: SafeArea(child: paddedBody(children)),
      );
}

void push(BuildContext context,Widget page)=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>page));
void snack(BuildContext context,String message)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));

Future<void> confirmArchive(BuildContext context,Future<void> Function() action,{String text='Archive this entry?'})async{
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(text),
    content:const Text('This change will be saved on the device.'),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
      TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm'))]));
  if(ok!=true || !context.mounted)return;
  await action();if(context.mounted){Navigator.maybePop(context);snack(context,'Saved');}
}
