import 'package:flutter/material.dart';
import '../core/design.dart';
import '../data/portfolio_store.dart';
import '../domain/models.dart';
import 'components.dart';
import 'expenses_screen.dart';
import 'legacy_screens.dart';
import 'widgets.dart';
import 'screens.dart';
import 'onboarding_screens.dart';
import 'online_scope.dart';
import 'forms.dart';

class AppRoot extends StatefulWidget {
  final PortfolioStore store;
  const AppRoot({super.key,required this.store});
  @override State<AppRoot> createState()=>_AppRootState();
}
class _AppRootState extends State<AppRoot> {
  int tab=0;
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:widget.store,builder:(context,_) {
    if(!widget.store.state.onboardingDone)return WelcomeScreen(store:widget.store);
    return Scaffold(
      body:SafeArea(child:IndexedStack(index:tab,children:[
        HomeScreen(store:widget.store,onNavigate:(v)=>setState(()=>tab=v),onAdd:()=>openCreateSheet(context,widget.store)),
        PortfolioScreen(store:widget.store),
        const SizedBox.shrink(),
        ReportsScreen(store:widget.store),
        MoreScreen(store:widget.store),
      ])),
      bottomNavigationBar:DecoratedBox(
        decoration:const BoxDecoration(
          border:Border(top:BorderSide(color:LG.line,width:1)),
        ),
        child:NavigationBar(selectedIndex:tab,onDestinationSelected:(idx){
          if(idx==2){openCreateSheet(context,widget.store);}else{setState(()=>tab=idx);}
        },destinations:[
          const NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home_rounded),label:'Home'),
          const NavigationDestination(icon:Icon(Icons.pie_chart_outline),selectedIcon:Icon(Icons.pie_chart_rounded),label:'Portfolio'),
          NavigationDestination(
            icon:Container(
              width:34,height:28,
              decoration:BoxDecoration(
                color:LG.gold,
                borderRadius:BorderRadius.zero,
              ),
              child:const Icon(Icons.add_rounded,color:LG.white,size:20),
            ),
            label:'Add',
          ),
          const NavigationDestination(icon:Icon(Icons.bar_chart_outlined),selectedIcon:Icon(Icons.bar_chart_rounded),label:'Reports'),
          const NavigationDestination(icon:Icon(Icons.more_horiz_rounded),label:'More'),
        ]),
      ),
    );
  });
}

void openCreateSheet(BuildContext context,PortfolioStore store) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: LG.canvas,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.zero,
    ),
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add to your wealth',
                style: Theme.of(sheetContext).textTheme.titleLarge),
            const SizedBox(height: 14),
            Text('QUICK CAPTURE', style: LG.eyebrow()),
            const SizedBox(height: 8),
            SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                for (final item in [
                  (
                    Icons.document_scanner_outlined,
                    'Scan receipt (OCR)',
                    () => ExpenseForm(store: store, autoTriggerScan: true),
                  ),
                  (
                    Icons.shopping_bag_outlined,
                    'Daily expense',
                    () => ExpenseForm(store: store),
                  ),
                  (
                    Icons.receipt_long_outlined,
                    'Transaction',
                    () => EventForm(store: store),
                  ),
                ]) ...[
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: LGIconBadge(
                      icon: item.$1,
                      size: 36,
                      iconSize: 18,
                      iconColor: LG.goldDeep,
                      background: LG.canvas,
                    ),
                    title: Text(item.$2,
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w600)),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: LG.muted, size: 18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => item.$3()),
                      );
                    },
                  ),
                  if (item.$2 != 'Transaction') const Divider(indent: 48),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            Text('PORTFOLIO & PLANNING', style: LG.eyebrow()),
            const SizedBox(height: 8),
            SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                for (final item in [
                  (
                    Icons.trending_up_rounded,
                    'Investment',
                    () => AssetForm(store: store, kind: AssetKind.investment),
                  ),
                  (
                    Icons.savings_outlined,
                    'Savings & SACCO',
                    () => AssetForm(store: store, kind: AssetKind.savings),
                  ),
                  (
                    Icons.verified_user_outlined,
                    'Social security & pension',
                    () =>
                        AssetForm(store: store, kind: AssetKind.socialSecurity),
                  ),
                  (
                    Icons.home_outlined,
                    'Property',
                    () => AssetForm(store: store, kind: AssetKind.property),
                  ),
                  (
                    Icons.inventory_2_outlined,
                    'Other asset',
                    () => AssetForm(store: store, kind: AssetKind.other),
                  ),
                  (
                    Icons.account_balance_outlined,
                    'Liability / loan',
                    () => LiabilityForm(store: store),
                  ),
                  (
                    Icons.folder_outlined,
                    'Document record',
                    () => DocumentFormScreen(store: store),
                  ),
                  (
                    Icons.track_changes_outlined,
                    'Wealth goal',
                    () => GoalForm(store: store),
                  ),
                ]) ...[
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: LGIconBadge(
                      icon: item.$1,
                      size: 36,
                      iconSize: 18,
                    ),
                    title: Text(item.$2,
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w600)),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: LG.muted, size: 18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => item.$3()),
                      );
                    },
                  ),
                  if (item.$2 != 'Wealth goal') const Divider(indent: 48),
                ],
              ]),
            ),
          ],
        ),
      ),
    ),
  );
}

class WelcomeScreen extends StatelessWidget {
  final PortfolioStore store;
  const WelcomeScreen({super.key, required this.store});
  @override
  Widget build(BuildContext context) {
    final hasOnline = OnlineScope.maybeOf(context)?.sync != null;
    return Scaffold(
        backgroundColor: LG.canvas,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: LG.hPad, vertical: 30),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const BrandMark(height: 44),
              const SizedBox(height: 52),
              Text('Your wealth.\nOne view.',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 36, height: 1.12, fontWeight: FontWeight.w800)),
              const SizedBox(height: 24),
              SecurityNotice(
                title: hasOnline ? 'End-to-end encrypted' : 'Local-first privacy',
                message: hasOnline
                    ? 'Your portfolio is encrypted on this device with AES-GCM 256 before any optional cloud sync leaves your phone.'
                    : 'Everything stays on this device. Enable a passphrase from More → Encryption once you have real data worth protecting.',
              ),
              const SizedBox(height: 28),
              PrimaryCTA(
                label: 'Create local portfolio',
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => PortfolioSetupScreen(store: store)));
                },
              ),
              const SizedBox(height: 10),
              Center(
                child: TextButton(
                  onPressed: () async => store.loadDemo(),
                  child: const Text('Explore with sample data'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => CreateAccountStep1Screen(store: store))),
                  child: Text(
                      hasOnline
                          ? 'Sign in or create online account'
                          : 'Create password-encrypted account',
                      style: const TextStyle(color: LG.muted)),
                ),
              ),
            ]),
          ),
        ),
      );
  }
}
