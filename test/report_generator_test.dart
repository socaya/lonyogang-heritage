import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/report_generator.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:lonyogang_heritage/presentation/wealth_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<PortfolioStore> seededStore() async {
    final store = PortfolioStore();
    await store.loadDemo();
    await store.postEvent(LedgerEvent(
      id: 'ev-rent-1',
      description: 'Monthly rent, Kololo',
      kind: EventKind.rent,
      amountUgx: 4500000,
      assetId: 'property-rental',
      occurredAt: DateTime(2026, 12, 1),
    ));
    await store.upsertExpense(ExpenseRecord(
      id: 'ex-1',
      description: 'Estate maintenance',
      category: 'Housing & utilities',
      amountUgx: 350000,
      occurredAt: DateTime(2026, 12, 5),
    ));
    return store;
  }

  test('ReportGenerator produces valid PDF bytes for every ReportKind', () async {
    final store = await seededStore();
    for (final kind in ReportKind.values) {
      final bytes = await ReportGenerator.buildPdf(
        store.state,
        kind: kind,
        periodDays: 0,
        generatedAt: DateTime(2027, 1, 1),
      );
      expect(bytes.length, greaterThan(1000), reason: 'Empty PDF for $kind');
      // PDF magic header "%PDF-"
      expect(utf8.decode(bytes.sublist(0, 5)), '%PDF-');
    }
  });

  test('ReportGenerator produces RFC 4180 CSV and executive text summary', () async {
    final store = await seededStore();
    final csv = ReportGenerator.buildCsv(
      store.state,
      kind: ReportKind.fullWealth,
      periodDays: 0,
      generatedAt: DateTime(2027, 1, 1),
    );
    expect(csv, contains('Statement of Financial Position'));
    expect(csv, contains('"Monthly rent, Kololo"'));
    expect(csv, contains('Estate maintenance'));

    final summary = ReportGenerator.buildTextSummary(
      store.state,
      kind: ReportKind.financialPosition,
      generatedAt: DateTime(2027, 1, 1),
    );
    expect(summary, contains('LONYOGANG HERITAGE'));
    expect(summary, contains('Net Worth:'));
    expect(summary, contains('UGX 320,000,000'));
  });

  testWidgets('ReportsScreen and WealthStatementScreen expose Share, Send, Export, and PDF context actions',
      (tester) async {
    final store = await seededStore();
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: Scaffold(body: ReportsScreen(store: store)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);

    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();

    expect(find.text('Preview styled PDF'), findsOneWidget);
    expect(find.text('Share PDF report'), findsOneWidget);
    expect(find.text('Send with executive summary'), findsOneWidget);
    expect(find.text('Export PDF to device'), findsOneWidget);
    expect(find.text('Export CSV spreadsheet'), findsOneWidget);
    expect(find.text('Copy text summary'), findsOneWidget);

    Navigator.of(tester.element(find.text('Copy text summary'))).pop();
    await tester.pumpAndSettle();

    // Also verify WealthStatementScreen renders its report bar cleanly.
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: WealthStatementScreen(store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });
}
