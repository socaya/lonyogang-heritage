import 'package:flutter/material.dart';

import '../core/design.dart';
import '../data/portfolio_store.dart';
import '../data/report_generator.dart';
import '../domain/finance.dart';
import '../domain/models.dart';
import 'detail_screens.dart';
import 'expenses_screen.dart';
import 'form_options.dart';
import 'forms.dart';
import 'report_actions.dart';
import 'screens.dart';
import 'widgets.dart';

void openWealthPage(BuildContext context,Widget page) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));
}

/// Clean modern Material 3 sub-page layout: single crisp AppBar title (with
/// optional InfoHint instead of a repeated BrandMark + duplicate PageHeading)
/// and responsive horizontal gutters across phone and tablet widths.
class WealthPage extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool showSubtitleInline;
  final List<Widget>? actions;
  final List<Widget> children;
  const WealthPage({
    super.key,
    required this.title,
    this.subtitle = '',
    this.showSubtitleInline = false,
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
              if (subtitle.isNotEmpty && !showSubtitleInline) ...[
                const SizedBox(width: 4),
                InfoHint(title: title, message: subtitle, size: 17),
              ],
            ],
          ),
          actions: actions,
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : MediaQuery.sizeOf(context).width;
              final hPad = LGLayout.horizontalPadding(w);
              final maxW = LGLayout.maxContentWidth(w);
              final extra = maxW.isFinite && w > maxW ? (w - maxW) / 2 : 0.0;
              return ListView(
                padding: EdgeInsets.fromLTRB(hPad + extra, 14, hPad + extra, 32),
                children: [
                  if (showSubtitleInline && subtitle.isNotEmpty) ...[
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: LG.muted,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  ...children,
                ],
              );
            },
          ),
        ),
      );
}

class WealthStatementScreen extends StatelessWidget {
  final PortfolioStore store;
  const WealthStatementScreen({super.key,required this.store});
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:store,builder:(context,_){
    final t=store.totals;
    return WealthPage(
      title:'Financial position',
      subtitle:'The wealth you own, the amounts you owe, and your net worth.',
      children:[
      SoftCard(color:LG.navy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Text('CURRENT NET WORTH',style:LG.eyebrow(color:LG.onDarkMuted)),
          const SizedBox(width:4),
          const InfoHint(
            title:'Basis of valuation',
            message:'Values reflect the ownership shares and last dates you recorded. This is not a bank statement, certified valuation or verified ownership record.',
            color:LG.onDarkMuted,
            size:14,
          ),
        ]),
        const SizedBox(height:10),FittedBox(child:Text(LG.money(t.netWorth),style:LG.financialHero(size:28))),
        const SizedBox(height:6),const Text('Based on recorded balances and estimates',style:TextStyle(color:LG.onDarkMuted,fontSize:12.5)),
      ])),
      const SizedBox(height:12),
      ReportContextBar(store:store,kind:ReportKind.financialPosition),
      const SizedBox(height:20),
      const SectionTitle('Statement of position'),
      SoftCard(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),child:Column(children:[
        InfoLabel(label:'Investments',value:LG.money(t.investments)),
        const Divider(),
        InfoLabel(label:'Savings',value:LG.money(t.savings)),
        const Divider(),
        InfoLabel(label:'Attributable property',value:LG.money(t.property)),
        const Divider(),
        InfoLabel(label:'Other assets',value:LG.money(t.other)),
        const Divider(),InfoLabel(label:'Total gross assets',value:LG.money(t.grossAssets)),
        const Divider(),
        InfoLabel(label:'Loans and mortgages',value:LG.money(t.liabilities),valueColor:LG.negative),
        const Divider(),InfoLabel(label:'Net worth',value:LG.money(t.netWorth)),
      ])),
      const SizedBox(height:20),const SectionTitle('Asset allocation'),
      SoftCard(child:WealthBreakdown(values:{'Investments':t.investments,'Properties':t.property,
        'Savings':t.savings,'Other':t.other})),
      const SizedBox(height:16),
      OutlinedButton.icon(onPressed:()=>openWealthPage(context,CashFlowScreen(store:store)),
        icon:const Icon(Icons.account_balance_wallet_outlined),label:const Text('See cash flow & income')),
    ]);
  });
}

class InvestmentOverviewScreen extends StatelessWidget {
  final PortfolioStore store;
  const InvestmentOverviewScreen({super.key,required this.store});
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:store,builder:(context,_){
    final now = DateTime.now();
    final rates = store.state.fxRates;
    int ugxValue(WealthAsset a) =>
        convertToUgx(a.attributableUgx, a.currency, now, rates) ??
        a.attributableUgx;
    final assets = store.state.assets
        .where((x) =>
            !x.archived &&
            (x.kind == AssetKind.investment ||
                x.kind == AssetKind.savings ||
                x.kind == AssetKind.socialSecurity))
        .toList();
    final invested = assets
        .where((x) => x.kind == AssetKind.investment)
        .fold<int>(0, (a, x) => a + ugxValue(x));
    final saved = assets
        .where((x) => x.kind == AssetKind.savings)
        .fold<int>(0, (a, x) => a + ugxValue(x));
    final socialSec = assets
        .where((x) => x.kind == AssetKind.socialSecurity)
        .fold<int>(0, (a, x) => a + ugxValue(x));
    final projectedAnnualIncome = assets.fold<int>(0, (sum, x) {
      final inc = x.projectedAnnualIncomeUgx;
      if (inc <= 0) return sum;
      return sum + (convertToUgx(inc, x.currency, now, rates) ?? inc);
    });
    return WealthPage(title:'Financial holdings',subtitle:'Investments, SACCOs, sub-accounts, and savings recorded in your portfolio.',children:[
      Row(children:[
        Expanded(child:SoftCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Investments',style:TextStyle(color:LG.muted,fontSize:12)),
          const SizedBox(height:8),FittedBox(child:Text(LG.money(invested,compact:true),style:LG.financialStat(size:20)))]))),
        const SizedBox(width:12),
        Expanded(child:SoftCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Savings & SACCO',style:TextStyle(color:LG.muted,fontSize:12)),
          const SizedBox(height:8),FittedBox(child:Text(LG.money(saved,compact:true),style:LG.financialStat(size:20)))]))),
      ]),
      if (socialSec > 0) ...[
        const SizedBox(height: 12),
        SoftCard(
          bordered: true,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            const LGIconBadge(
              icon: Icons.verified_user_outlined,
              iconColor: LG.navy,
              background: LG.canvas,
              size: 38,
              iconSize: 19,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('SOCIAL SECURITY & PENSIONS',
                      style: TextStyle(
                          color: LG.muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7)),
                  const SizedBox(height: 2),
                  Text(
                    LG.money(socialSec),
                    style: LG.financialStat(color: LG.navy, size: 18),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ],
      if (projectedAnnualIncome > 0) ...[
        const SizedBox(height: 12),
        SoftCard(
          bordered: true,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            const LGIconBadge(
              icon: Icons.auto_graph_rounded,
              iconColor: LG.goldDeep,
              background: LG.canvas,
              size: 38,
              iconSize: 19,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('PROJECTED ANNUAL RETURN',
                      style: TextStyle(
                          color: LG.muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7)),
                  const SizedBox(height: 2),
                  Text(
                    LG.money(projectedAnnualIncome),
                    style: LG.financialStat(color: LG.navy, size: 18),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ],
      const SizedBox(height:22),const SectionTitle('Holdings'),
      if(assets.isEmpty)const EmptySection(title:'No holdings yet',detail:'Record an investment or savings balance to get started.')
      else ResponsiveGrid(
        runSpacing: 10,
        children: assets.map((a){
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
            onTap: () => openWealthPage(context, AssetDetails(store: store, asset: a)),
          );
        }).toList(),
      ),
      const SizedBox(height:14),
      ElevatedButton.icon(onPressed:()=>openWealthPage(context,AssetForm(store:store,kind:AssetKind.investment)),
        icon:const Icon(Icons.add),label:const Text('Add investment')),
      const SizedBox(height:10),
      OutlinedButton.icon(onPressed:()=>openWealthPage(context,AssetForm(store:store,kind:AssetKind.savings)),
        icon:const Icon(Icons.savings_outlined),label:const Text('Record savings')),
      const SizedBox(height:10),
      OutlinedButton.icon(
        onPressed:()=>openWealthPage(context,AssetForm(store:store,kind:AssetKind.socialSecurity)),
        icon:const Icon(Icons.verified_user_outlined),
        label:const Text('Add social security / NSSF')),
    ]);
  });
}

class PortfolioSearchScreen extends StatefulWidget {
  final PortfolioStore store;
  const PortfolioSearchScreen({super.key,required this.store});
  @override State<PortfolioSearchScreen> createState()=>_PortfolioSearchScreenState();
}
class _PortfolioSearchScreenState extends State<PortfolioSearchScreen> {
  final search=TextEditingController();
  String filter='All';
  @override void dispose(){search.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:widget.store,builder:(context,_){
    final q=search.text.trim().toLowerCase();
    final assets=widget.store.state.assets.where((a)=>!a.archived&&(a.name.toLowerCase().contains(q)||
      a.category.toLowerCase().contains(q)||a.institution.toLowerCase().contains(q)||
      a.accountNumber.toLowerCase().contains(q)||
      a.accountHolder.toLowerCase().contains(q)||a.accountLabel.toLowerCase().contains(q)||
      a.ticker.toLowerCase().contains(q)||a.titleNumber.toLowerCase().contains(q)||
      a.serialOrRegNumber.toLowerCase().contains(q))).toList();
    final debts=widget.store.state.liabilities.where((d)=>!d.archived&&(d.name.toLowerCase().contains(q)||
      d.lender.toLowerCase().contains(q)||d.collateral.toLowerCase().contains(q))).toList();
    final events=widget.store.state.events.where((e)=>e.description.toLowerCase().contains(q)||
      e.notes.toLowerCase().contains(q)||e.kind.name.toLowerCase().contains(q)).toList()
      ..sort((a,b)=>b.occurredAt.compareTo(a.occurredAt));
    final expenses=widget.store.state.expenses.where((x)=>!x.archived&&(q.isEmpty||
      x.description.toLowerCase().contains(q)||x.category.toLowerCase().contains(q)||
      x.merchant.toLowerCase().contains(q)||x.receiptNumber.toLowerCase().contains(q)||
      x.items.any((it)=>it.name.toLowerCase().contains(q)))).toList();
    final docs=widget.store.state.documents.where((x)=>!x.archived&&(q.isEmpty||
      x.title.toLowerCase().contains(q)||x.category.toLowerCase().contains(q)||
      x.notes.toLowerCase().contains(q))).toList();
    return WealthPage(title:'Search your wealth',subtitle:'Find assets, liabilities, expenses, documents and activity quickly.',children:[
      TextField(controller:search,onChanged:(_)=>setState((){}),autofocus:false,
        decoration:const InputDecoration(prefixIcon:Icon(Icons.search,color:LG.sage),hintText:'Search your portfolio')),
      const SizedBox(height:16),
      SizedBox(height:38,child:ListView(scrollDirection:Axis.horizontal,children:[
        for(final name in ['All','Assets','Debts','Expenses','Documents','Activity'])
          Padding(padding:const EdgeInsets.only(right:8),child:LGFilterChip(label:name,selected:filter==name,
            onTap:()=>setState(()=>filter=name))),
      ])),
      const SizedBox(height:24),
      if(filter=='All'||filter=='Assets')...[
        SectionTitle('Assets (${assets.length})'),
        if(assets.isEmpty)const EmptySection(title:'No matching assets',detail:'Try another search term.')
        else ResponsiveGrid(
          runSpacing: 9,
          children: assets
              .map((a) => AssetTile(
                    asset: a,
                    store: widget.store,
                    onTap: () => openWealthPage(
                        context, AssetDetails(store: widget.store, asset: a)),
                  ))
              .toList(),
        ),
      ],
      if(filter=='All'||filter=='Debts')...[
        SectionTitle('Liabilities (${debts.length})'),
        ...debts.map((d)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(
          onTap:()=>openWealthPage(context,LiabilityDetailScreen(store:widget.store,liability:d)),
          child:Row(children:[const Icon(Icons.account_balance_outlined,color:LG.sage),
            const SizedBox(width:12),Expanded(child:Text(d.name)),
            Text(LG.moneyIn(d.attributableUgx,d.currency,true),style:const TextStyle(fontWeight:FontWeight.w800))])))),
        if(debts.isEmpty)const Text('No matching liabilities',style:TextStyle(color:LG.muted)),
      ],
      if(filter=='All'||filter=='Expenses')...[
        if(expenses.isNotEmpty||filter=='Expenses')...[
          SectionTitle('Daily expenses (${expenses.length})'),
          if(expenses.isEmpty)const Text('No matching expenses',style:TextStyle(color:LG.muted))
          else ...expenses.take(20).map((ex)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(
            onTap:()=>openWealthPage(context,ExpenseDetailScreen(store:widget.store,expense:ex)),
            child:Row(children:[
              const Icon(Icons.shopping_bag_outlined,color:LG.gold),const SizedBox(width:12),
              Expanded(child:Text(ex.description,style:const TextStyle(fontWeight:FontWeight.w700))),
              Text(LG.money(ex.amountUgx,compact:true),style:const TextStyle(color:LG.negative,fontWeight:FontWeight.w700)),
            ])))),
        ],
      ],
      if(filter=='All'||filter=='Documents')...[
        if(docs.isNotEmpty||filter=='Documents')...[
          SectionTitle('Documents (${docs.length})'),
          if(docs.isEmpty)const Text('No matching documents',style:TextStyle(color:LG.muted))
          else ...docs.take(20).map((doc)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(
            onTap:()=>openWealthPage(context,DocumentDetailScreen(store:widget.store,document:doc)),
            child:Row(children:[
              const Icon(Icons.description_outlined,color:LG.sage),const SizedBox(width:12),
              Expanded(child:Text(doc.title,style:const TextStyle(fontWeight:FontWeight.w700))),
              Text(doc.category,style:const TextStyle(color:LG.muted,fontSize:12)),
            ])))),
        ],
      ],
      if(filter=='All'||filter=='Activity')...[
        SectionTitle('Transactions (${events.length})'),
        ...events.take(30).map((e)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(
          onTap:()=>openWealthPage(context,TransactionDetailScreen(store:widget.store,event:e)),
          child:Row(children:[
          const Icon(Icons.receipt_long_outlined,color:LG.sage),const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(e.description,style:const TextStyle(fontWeight:FontWeight.w700)),
            Text(LG.date(e.occurredAt),style:const TextStyle(color:LG.muted,fontSize:12))])),
          Text(LG.money(e.amountUgx,compact:true),style:const TextStyle(fontWeight:FontWeight.w700))])))),
        if(events.isEmpty)const Text('No matching transactions',style:TextStyle(color:LG.muted)),
      ],
    ]);
  });
}

class CashFlowScreen extends StatefulWidget {
  final PortfolioStore store;
  const CashFlowScreen({super.key,required this.store});
  @override State<CashFlowScreen> createState()=>_CashFlowScreenState();
}
class _CashFlowScreenState extends State<CashFlowScreen> {
  int days=365;
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:widget.store,builder:(context,_){
    final all=widget.store.state.events;
    final since=DateTime.now().subtract(Duration(days:days));
    final shown=all.where((e)=>(days==0||!e.occurredAt.isBefore(since))&&
      e.kind!=EventKind.reversal&&!eventIsReversed(e,all)).toList()
      ..sort((a,b)=>b.occurredAt.compareTo(a.occurredAt));
    final income=shown.where((e)=>[EventKind.dividend,EventKind.interest,EventKind.rent].contains(e.kind))
      .fold<int>(0,(n,e)=>n+e.amountUgx);
    final costs=shown.where((e)=>[EventKind.fee,EventKind.tax,EventKind.expense].contains(e.kind))
      .fold<int>(0,(n,e)=>n+e.amountUgx);
    final contributions=externalContributions(shown);
    final expensesTotal=widget.store.state.expenses
      .where((e)=>!e.archived&&(days==0||!e.occurredAt.isBefore(since)))
      .fold<int>(0,(n,e)=>n+e.amountUgx);
    return WealthPage(
      title:'Cash flow & income',
      subtitle:'Recorded activity only; transfers do not count as income and reversed entries are excluded.',
      children:[
      Wrap(spacing:8,runSpacing:8,children:[for(final option in [30,90,365,0])
        LGFilterChip(label:option==0?'All':option==365?'1 year':option==90?'90 days':'30 days',
          selected:days==option,onTap:()=>setState(()=>days=option))]),
      const SizedBox(height:16),SoftCard(color:LG.navy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('RECORDED NET INCOME',style:LG.eyebrow(color:LG.onDarkMuted)),
        const SizedBox(height:8),Text(LG.money(income-costs),style:LG.financialHero(size:26)),
      ])),
      const SizedBox(height:12),
      ReportContextBar(store:widget.store,kind:ReportKind.cashFlow,periodDays:days),
      const SizedBox(height:14),
      SoftCard(child:Column(children:[
        InfoLabel(label:'Dividends, interest and rent',value:LG.money(income)),
        InfoLabel(label:'Ledger expenses, fees and taxes',value:LG.money(costs),valueColor:LG.negative),
        InfoLabel(label:'Daily expenses logged',value:LG.money(expensesTotal),valueColor:expensesTotal>0?LG.negative:null),
        InfoLabel(label:'Net external contributions',value:LG.money(contributions)),
      ])),const SizedBox(height:22),SectionTitle('Activity (${shown.length})'),
      if(shown.isEmpty)const EmptySection(title:'No activity in this period',detail:'Record transactions to populate this report.')
      else ...shown.map((e)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(
        onTap:()=>openWealthPage(context,TransactionDetailScreen(store:widget.store,event:e)),
        child:Row(children:[
        const Icon(Icons.receipt_long_outlined,color:LG.sage),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(e.description,style:const TextStyle(fontWeight:FontWeight.w700)),
          Text('${e.kind.name} · ${LG.date(e.occurredAt)}',style:const TextStyle(color:LG.muted,fontSize:11)),
        ])),Text(LG.money(e.amountUgx,compact:true),style:const TextStyle(fontWeight:FontWeight.w800)),
      ])))),
      const SizedBox(height:16),ElevatedButton.icon(onPressed:()=>openWealthPage(context,EventForm(store:widget.store)),
        icon:const Icon(Icons.add),label:const Text('Record transaction')),
    ]);
  });
}

class RentalIncomeScreen extends StatefulWidget {
  final PortfolioStore store;
  const RentalIncomeScreen({super.key,required this.store});
  @override State<RentalIncomeScreen> createState()=>_RentalIncomeScreenState();
}
class _RentalIncomeScreenState extends State<RentalIncomeScreen> {
  int days=365;
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:widget.store,builder:(context,_){
    final properties=widget.store.state.assets.where((a)=>!a.archived&&a.kind==AssetKind.property).toList();
    final all=widget.store.state.events;
    final since=DateTime.now().subtract(Duration(days:days));
    return WealthPage(
      title:'Property income',
      subtitle:'Cash receipts and costs linked to your properties from your transaction log.',
      children:[
      Wrap(spacing:8,runSpacing:8,children:[for(final option in [30,90,365,0])
        LGFilterChip(label:option==0?'All':option==365?'1 year':option==90?'90 days':'30 days',
          selected:days==option,onTap:()=>setState(()=>days=option))]),
      const SizedBox(height:12),
      ReportContextBar(store:widget.store,kind:ReportKind.propertyIncome,periodDays:days),
      const SizedBox(height:16),
      if(properties.isEmpty)const EmptySection(title:'No properties recorded',detail:'Add a property to associate rental income.')
      else ...properties.map((a){
        final entries=all.where((e)=>e.assetId==a.id&&(days==0||!e.occurredAt.isBefore(since))&&
          e.kind!=EventKind.reversal&&!eventIsReversed(e,all)).toList()
          ..sort((x,y)=>y.occurredAt.compareTo(x.occurredAt));
        final rent=entries.where((e)=>e.kind==EventKind.rent).fold<int>(0,(s,e)=>s+e.amountUgx);
        final costs=entries.where((e)=>[EventKind.expense,EventKind.fee,EventKind.tax].contains(e.kind))
            .fold<int>(0,(s,e)=>s+e.amountUgx);
        return Padding(padding:const EdgeInsets.only(bottom:14),child:SoftCard(child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Expanded(child:Text(a.name,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w800))),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed:()=>openWealthPage(context,AssetDetails(store:widget.store,asset:a)),
              child:const Text('Open'),
            ),
          ]),
          const SizedBox(height:10),InfoLabel(label:'Recorded rent received',value:LG.money(rent)),
          InfoLabel(label:'Recorded property costs',value:LG.money(costs),valueColor:LG.negative),
          const Divider(),InfoLabel(label:'Recorded net rental income',value:LG.money(rent-costs)),
          if(entries.isNotEmpty)...[
            const SizedBox(height:10),
            for(final e in entries.take(5))
              InkWell(
                onTap:()=>openWealthPage(context,TransactionDetailScreen(store:widget.store,event:e)),
                child:Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
                  Expanded(child:Text('${e.description} · ${LG.date(e.occurredAt)}',style:const TextStyle(fontSize:12,color:LG.muted))),
                  Text(LG.money(e.amountUgx,compact:true),style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
                ])),
              ),
          ],
          const SizedBox(height:8),
          OutlinedButton.icon(
            onPressed:()=>openWealthPage(context,EventForm(store:widget.store,initialAssetId:a.id,initialKind:EventKind.rent)),
            icon:const Icon(Icons.add,size:18),
            label:const Text('Record income or expense'),
          ),
        ])));
      }),
      const SizedBox(height:8),const Text(
        'These amounts come from your transaction log, not bank feeds or rent-collection services. Select the relevant property when posting entries.',
        style:TextStyle(color:LG.muted,fontSize:12,height:1.5)),
    ]);
  });
}

class ValuationHistoryScreen extends StatelessWidget {
  final PortfolioStore store;
  final WealthAsset asset;
  const ValuationHistoryScreen({super.key,required this.store,required this.asset});
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:store,builder:(context,_){
    final history=store.state.valuations.where((v)=>v.assetId==asset.id).toList()
      ..sort((a,b)=>b.asOf.compareTo(a.asOf));
    final current=store.state.assets.firstWhere((x)=>x.id==asset.id,orElse:()=>asset);
    return WealthPage(title:'Valuation history',subtitle:current.name,showSubtitleInline:true,children:[
      SoftCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('CURRENT FULL VALUE',style:TextStyle(color:LG.muted,fontWeight:FontWeight.w700,fontSize:11,letterSpacing:0.8)),
        const SizedBox(height:6),Text(LG.money(current.valueUgx),style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontFeatures:LG.tabular)),
        const SizedBox(height:4),Text('As of ${LG.date(current.valuedAt)}',style:const TextStyle(color:LG.muted,fontSize:12)),
      ])),const SizedBox(height:22),
      const SectionTitle('Previous valuations'),
      if(history.isEmpty)const EmptySection(title:'No history yet',detail:'Save a new valuation to begin tracking sources and dates.')
      else ...history.map((v)=>Padding(padding:const EdgeInsets.only(bottom:9),child:SoftCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[const Icon(Icons.event_note_outlined,color:LG.sage),const SizedBox(width:10),
            Expanded(child:Text(LG.date(v.asOf),style:const TextStyle(fontWeight:FontWeight.w700))),
            Text(LG.money(v.fullValueUgx,compact:true),style:const TextStyle(fontWeight:FontWeight.w800))]),
          const SizedBox(height:7),Text('Source: ${v.source}',style:const TextStyle(color:LG.muted,fontSize:12)),
          if(v.notes.isNotEmpty)Text(v.notes,style:const TextStyle(color:LG.muted,fontSize:12)),
        ])))),
      const SizedBox(height:14),ElevatedButton.icon(onPressed:()=>openWealthPage(context,ValuationForm(store:store,asset:current)),
        icon:const Icon(Icons.add),label:const Text('Record valuation')),
      const SizedBox(height:16),const Text('Estimates remain estimates. Historical valuations do not by themselves establish investment performance.',
        style:TextStyle(color:LG.muted,fontSize:12,height:1.5)),
    ]);
  });
}

class ValuationForm extends StatefulWidget {
  final PortfolioStore store; final WealthAsset asset;
  const ValuationForm({super.key,required this.store,required this.asset});
  @override State<ValuationForm> createState()=>_ValuationFormState();
}
class _ValuationFormState extends State<ValuationForm> {
  final key = GlobalKey<FormState>();
  final amount = TextEditingController();
  String _sourceChoice = '';
  final source = TextEditingController();
  final notes = TextEditingController();
  late DateTime date = widget.asset.valuedAt.isAfter(DateTime.now())
      ? widget.asset.valuedAt
      : DateTime.now();
  bool allowHistorical = false;
  bool saving = false;

  @override
  void dispose() {
    amount.dispose();
    source.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Record valuation',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: 4),
              InfoHint(
                title: 'Record valuation',
                message: 'An auditable value and date for an existing asset.',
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
                final extra =
                    maxW.isFinite && w > maxW ? (w - maxW) / 2 : 0.0;
                return ListView(
                  padding:
                      EdgeInsets.fromLTRB(hPad + extra, 14, hPad + extra, 24),
                  children: [
                    Text(
                      widget.asset.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (widget.asset.accountNumber.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Portfolio # ${widget.asset.accountNumber}',
                        style: const TextStyle(
                          color: LG.goldDeep,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    FormFieldBlock(
                      title: 'Full valuation (${widget.asset.currency})',
                      required: true,
                      help: 'Enter the total value before any ownership share.',
                      child: TextFormField(
                        controller: amount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        validator: requireDecimalAmount,
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                    LGSelectWithOtherField(
                      title: 'Valuation source',
                      required: true,
                      selectedValue: _sourceChoice,
                      options: kValuationSources
                          .map((s) => LGSelectOption<String>(value: s, label: s))
                          .toList(),
                      customController: source,
                      hint: 'Select valuation source',
                      customTitle: 'Custom valuation source',
                      customHint: 'e.g. Broker PDF statement, County valuer',
                      searchable: false,
                      onSelectedChanged: (v) =>
                          setState(() => _sourceChoice = v),
                    ),
                    SoftCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 4),
                      child: SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Historical backfill',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: LG.navy,
                          ),
                        ),
                        subtitle: const Text(
                          'Record a past valuation without replacing today\'s current value',
                          style: TextStyle(fontSize: 12, color: LG.muted),
                        ),
                        value: allowHistorical,
                        onChanged: (v) => setState(() => allowHistorical = v),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FormFieldBlock(
                      title: 'Valuation date',
                      required: true,
                      child: SoftCard(
                        onTap: () async {
                          final picked = await showDatePicker(
                              context: context,
                              initialDate: date,
                              firstDate: allowHistorical
                                  ? DateTime(1970)
                                  : widget.asset.valuedAt,
                              lastDate: DateTime.now()
                                  .add(const Duration(days: 365)));
                          if (picked != null) setState(() => date = picked);
                        },
                        child: Row(children: [
                          const Icon(Icons.calendar_today_outlined,
                              color: LG.sage),
                          const SizedBox(width: 12),
                          Text(LG.date(date)),
                          const Spacer(),
                          const Icon(Icons.chevron_right_rounded,
                              color: LG.muted, size: 18),
                        ]),
                      ),
                    ),
                    FormFieldBlock(
                      title: 'Notes (optional)',
                      child: TextFormField(controller: notes, maxLines: 3),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: saving
                          ? null
                          : () async {
                              if (!key.currentState!.validate()) return;
                              setState(() => saving = true);
                              try {
                                final resolvedSource =
                                    _sourceChoice == kOtherOptionValue
                                        ? source.text.trim()
                                        : _sourceChoice;
                                await widget.store.recordValuation(
                                  widget.asset.id,
                                  parseDecimalAmount(amount.text) ?? 0,
                                  date,
                                  resolvedSource,
                                  notes: notes.text,
                                  allowHistorical: allowHistorical,
                                );
                                if (context.mounted) Navigator.pop(context);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('$e')));
                                }
                              } finally {
                                if (mounted) setState(() => saving = false);
                              }
                            },
                      child: Text(saving ? 'Saving…' : 'Save valuation'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
}

class ArchivedRecordsScreen extends StatelessWidget {
  final PortfolioStore store;
  const ArchivedRecordsScreen({super.key,required this.store});
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:store,builder:(context,_){
    final assets=store.state.assets.where((a)=>a.archived).toList();
    final debts=store.state.liabilities.where((d)=>d.archived).toList();
    final docs=store.state.documents.where((d)=>d.archived).toList();
    final expenses=store.state.expenses.where((e)=>e.archived).toList();
    return WealthPage(title:'Archived records',subtitle:'Restore items without re-entering them.',children:[
      const SectionTitle('Assets'),
      if(assets.isEmpty)const Text('No archived assets',style:TextStyle(color:LG.muted))
      else ...assets.map((a)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(child:ListTile(contentPadding:EdgeInsets.zero,
        title:Text(a.name),subtitle:Text(LG.moneyIn(a.attributableUgx,a.currency)),
        trailing:TextButton(onPressed:()=>store.restoreAsset(a),child:const Text('Restore')))))),
      const SizedBox(height:16),const SectionTitle('Liabilities'),
      if(debts.isEmpty)const Text('No archived debts',style:TextStyle(color:LG.muted))
      else ...debts.map((d)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(child:ListTile(contentPadding:EdgeInsets.zero,
        title:Text(d.name),subtitle:Text(LG.moneyIn(d.attributableUgx,d.currency)),
        trailing:TextButton(onPressed:()=>store.restoreLiability(d),child:const Text('Restore')))))),
      const SizedBox(height:16),const SectionTitle('Document records'),
      if(docs.isEmpty)const Text('No archived document records',style:TextStyle(color:LG.muted))
      else ...docs.map((d)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(child:ListTile(contentPadding:EdgeInsets.zero,
        title:Text(d.title),subtitle:Text(d.category),
        trailing:TextButton(onPressed:()=>store.restoreDocument(d),child:const Text('Restore')))))),
      const SizedBox(height:16),const SectionTitle('Daily expenses'),
      if(expenses.isEmpty)const Text('No archived expenses',style:TextStyle(color:LG.muted))
      else ...expenses.map((ex)=>Padding(padding:const EdgeInsets.only(bottom:8),child:SoftCard(child:ListTile(contentPadding:EdgeInsets.zero,
        title:Text(ex.description),subtitle:Text(LG.money(ex.amountUgx)),
        trailing:TextButton(onPressed:()=>store.restoreExpense(ex),child:const Text('Restore')))))),
    ]);
  });
}
