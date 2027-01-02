import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/analysis_screens.dart';
import 'package:lonyogang_heritage/presentation/form_options.dart';
import 'package:lonyogang_heritage/presentation/forms.dart';
import 'package:lonyogang_heritage/presentation/legacy_screens.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:lonyogang_heritage/presentation/wealth_screens.dart';
import 'package:lonyogang_heritage/presentation/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Humanized enum labels and curated form option directories are complete',
      () {
    expect(kContactRelationships, contains('Spouse'));
    expect(kContactRelationships, contains('Legal counsel / Advocate'));
    expect(kBeneficiaryRelationships, contains('Spouse'));
    expect(kBeneficiaryRelationships, contains('Family trust'));
    expect(kValuationSources, contains('Official bank / fund statement'));
    expect(kFxRateSources, contains('Bank of Uganda (BoU)'));
    expect(kCollateralTypes, contains('Land / property title'));
    expect(kForeignCurrencies, containsAll(['USD', 'EUR', 'GBP', 'KES']));
    expect(eventKindLabel(EventKind.contribution), 'Contribution / Deposit');
    expect(eventKindLabel(EventKind.interest), 'Interest credited');
    expect(contributionFrequencyLabel(ContributionFrequency.annually),
        'Annually');
    expect(paymentDayLabel(1), '1st of every month');
    expect(paymentDayLabel(31), 'Last day of month');
  });

  testWidgets(
      'Pushed sub-screens and forms use single clean AppBar titles without repeated BrandMark',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    final asset = WealthAsset(
      id: 'a-1',
      name: 'Sanlam Unit Trust',
      kind: AssetKind.investment,
      valueUgx: 15000000,
      valuedAt: DateTime(2026, 11, 1),
    );
    await store.upsertAsset(asset);

    for (final screen in [
      WealthStatementScreen(store: store),
      AssetDetails(store: store, asset: asset),
      ContactForm(store: store),
      BeneficiaryFormScreen(store: store),
      ValuationForm(store: store, asset: asset),
      ScheduleForm(store: store),
      GoalForm(store: store),
      DocumentFormScreen(store: store),
    ]) {
      await tester.pumpWidget(MaterialApp(theme: LG.theme, home: screen));
      await tester.pumpAndSettle();
      expect(find.byType(BrandMark), findsNothing,
          reason: '${screen.runtimeType} should not repeat BrandMark in AppBar');
    }
  });

  testWidgets(
      'ContactForm renders selectable Relationship picker with Other… support and saves chosen relationship',
      (tester) async {
    final store = PortfolioStore();
    await store.load();

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ContactForm(store: store),
    ));
    await tester.pumpAndSettle();

    // Name input + Relationship selector (not a plain free-text input)
    await tester.enterText(find.byType(TextFormField).first, 'Grace Acen');
    await tester.tap(find.text('Select relationship or role'));
    await tester.pumpAndSettle();

    expect(find.text('Legal counsel / Advocate'), findsOneWidget);
    await tester.tap(find.text('Legal counsel / Advocate'));
    await tester.pumpAndSettle();

    expect(find.text('Legal counsel / Advocate'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Save contact'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save contact'));
    await tester.pumpAndSettle();

    expect(store.state.contacts.length, 1);
    expect(store.state.contacts.first.name, 'Grace Acen');
    expect(
        store.state.contacts.first.relationship, 'Legal counsel / Advocate');
  });

  testWidgets(
      'BeneficiaryFormScreen renders selectable Relationship picker and saves beneficiary',
      (tester) async {
    final store = PortfolioStore();
    await store.load();

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: BeneficiaryFormScreen(store: store),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Daniel Ocaya');
    await tester.tap(find.text('Select relationship'));
    await tester.pumpAndSettle();

    expect(find.text('Son'), findsOneWidget);
    await tester.tap(find.text('Son'));
    await tester.pumpAndSettle();

    // Share field is the second TextFormField when "Other…" is not active
    await tester.enterText(find.byType(TextFormField).at(1), '50');
    await tester.scrollUntilVisible(
      find.text('Save planning note'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save planning note'));
    await tester.pumpAndSettle();

    expect(store.state.beneficiaries.length, 1);
    expect(store.state.beneficiaries.first.relationship, 'Son');
    expect(store.state.beneficiaries.first.intendedShareBps, 5000);
  });

  testWidgets(
      'ValuationForm, FxRatesScreen, ScheduleForm, and EventForm use curated select fields',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    final asset = WealthAsset(
      id: 'a-val',
      name: 'Centenary Fixed Deposit',
      kind: AssetKind.savings,
      accountNumber: 'CEN-9001',
      valueUgx: 10000000,
      valuedAt: DateTime(2026, 10, 1),
    );
    await store.upsertAsset(asset);

    // 1. ValuationForm shows Portfolio # and selectable Valuation source
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ValuationForm(store: store, asset: asset),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Portfolio # CEN-9001'), findsOneWidget);
    expect(find.text('Select valuation source'), findsOneWidget);

    // 2. FxRatesScreen defaults to selectable USD currency + Rate source selector
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: FxRatesScreen(store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('USD'), findsOneWidget);
    expect(find.text('Select rate source'), findsOneWidget);

    // 3. ScheduleForm displays humanized frequency ("Monthly", not "monthly")
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ScheduleForm(store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Monthly'), findsOneWidget);

    // 4. EventForm displays humanized transaction type ("Contribution / Deposit")
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: EventForm(store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Contribution / Deposit'), findsOneWidget);
  });

  testWidgets(
      'PortfolioScreen integrates Liabilities filter pill and MoreScreen removes duplicate content',
      (tester) async {
    final store = PortfolioStore();
    await store.load();
    await store.upsertLiability(Liability(
      id: 'l-1',
      name: 'Stanbic Home Mortgage',
      category: 'Mortgage',
      lender: 'Stanbic Bank Uganda',
      outstandingUgx: 85000000,
      asOf: DateTime(2026, 11, 1),
    ));

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: Scaffold(body: PortfolioScreen(store: store)),
    ));
    await tester.pumpAndSettle();

    // Scroll the horizontal filter strip to reveal the Liabilities pill cleanly
    final horizontalScrollable = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
    );
    await tester.drag(horizontalScrollable, const Offset(-600, 0));
    await tester.pumpAndSettle();
    final chip = find.widgetWithText(LGFilterChip, 'Liabilities');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    expect(chip, findsOneWidget);
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(find.text('OUTSTANDING LIABILITIES'), findsOneWidget);
    expect(find.text('Stanbic Home Mortgage'), findsOneWidget);

    // MoreScreen no longer repeats PrivacyBanner or duplicate report links
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: Scaffold(body: MoreScreen(store: store)),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyBanner), findsNothing);
    expect(find.text('Financial position'), findsNothing);
  });
}
