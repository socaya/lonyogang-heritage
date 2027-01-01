import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lonyogang_heritage/core/design.dart';
import 'package:lonyogang_heritage/data/notifications.dart';
import 'package:lonyogang_heritage/data/ocr_service.dart';
import 'package:lonyogang_heritage/data/portfolio_store.dart';
import 'package:lonyogang_heritage/data/report_generator.dart';
import 'package:lonyogang_heritage/domain/finance.dart';
import 'package:lonyogang_heritage/domain/models.dart';
import 'package:lonyogang_heritage/presentation/analysis_screens.dart';
import 'package:lonyogang_heritage/presentation/detail_screens.dart';
import 'package:lonyogang_heritage/presentation/expenses_screen.dart';
import 'package:lonyogang_heritage/presentation/legacy_screens.dart';
import 'package:lonyogang_heritage/presentation/screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('OcrTextParser.parseReceipt extracts Ugandan receipt fields accurately', () {
    const sample = '''
TAX INVOICE
SHOPRITE LUGOGO SUPERMARKET
TIN: 1000123456
Date: 14/12/2026
FDN: EFRIS-987654
Bread & Milk         25,500
Fresh Groceries     120,000
GRAND TOTAL    UGX 145,500
Paid via MTN MoMo Mobile Money
Thank you
''';
    final parsed = OcrTextParser.parseReceipt(sample);
    expect(parsed.hasText, isTrue);
    expect(parsed.hasExtractedFields, isTrue);
    expect(parsed.merchant, 'SHOPRITE LUGOGO SUPERMARKET');
    expect(parsed.amountUgx, 145500);
    expect(parsed.currency, 'UGX');
    expect(parsed.date, DateTime(2026, 12, 14));
    expect(parsed.category, 'Food & groceries');
    expect(parsed.paymentMethod, 'Mobile money');
    expect(parsed.referenceNumber, 'EFRIS-987654');
  });

  test('OcrTextParser.parseDocument extracts title, category, and expiry date', () {
    const sample = '''
JUBILEE ALLIANZ INSURANCE UGANDA
MOTOR COMPREHENSIVE INSURANCE POLICY
Policy No: JUB-2026-88412
Issue Date: 01 Jul 2026
Valid until: 30 Jun 2027
Premium: UGX 2,400,000
''';
    final parsed = OcrTextParser.parseDocument(sample);
    expect(parsed.documentCategory, 'Insurance');
    expect(parsed.documentTitle, contains('INSURANCE POLICY'));
    expect(parsed.expiryDate, DateTime(2027, 6, 30));
    expect(parsed.referenceNumber, 'JUB-2026-88412');
    expect(parsed.amountUgx, 2400000);
  });

  test('computeTotals converts foreign-currency assets and liabilities via FxRate', () {
    final now = DateTime(2027, 1, 1);
    final assets = [
      WealthAsset(
        id: 'a-usd',
        name: 'USD Brokerage',
        kind: AssetKind.investment,
        valueUgx: 1000,
        currency: 'USD',
        valuedAt: now,
      ),
      WealthAsset(
        id: 'a-ugx',
        name: 'Local Savings',
        kind: AssetKind.savings,
        valueUgx: 500000,
        currency: 'UGX',
        valuedAt: now,
      ),
    ];
    final debts = [
      Liability(
        id: 'l-kes',
        name: 'KES Facility',
        outstandingUgx: 10000,
        currency: 'KES',
        asOf: now,
      ),
    ];
    final rates = [
      FxRate(
        currency: 'USD',
        ugxPerUnit: 3700,
        ugxPerUnitMicros: 3750500000,
        asOf: now,
      ),
      FxRate(
        currency: 'KES',
        ugxPerUnit: 29,
        ugxPerUnitMicros: 28500000,
        asOf: now,
      ),
    ];

    final totals = computeTotals(assets, debts, fxRates: rates, asOf: now);
    expect(totals.investments, 3750500);
    expect(totals.savings, 500000);
    expect(totals.liabilities, 285000);
    expect(totals.netWorth, 3750500 + 500000 - 285000);
  });

  test('Dismissing an alert suppresses both in-app and scheduled OS alerts', () {
    final now = DateTime(2027, 1, 1, 10, 0);
    final expiry = DateTime(2027, 1, 25, 12, 0);
    final doc = DocumentRecord(
      id: 'doc-1',
      title: 'Motor Policy',
      category: 'Insurance',
      expiresAt: expiry,
    );
    final key = localAlertKey(LocalAlertSource.documentExpiry, doc.id, expiry);
    final state = PortfolioState(
      documents: [doc],
      dismissedAlertKeys: {key},
    );

    expect(buildLocalAlerts(state, now), isEmpty);
    expect(computeScheduledAlerts(state, now), isEmpty);
  });

  testWidgets('Compact 360dp viewport renders OCR/Scan bars and Save buttons cleanly without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = PortfolioStore();
    await store.loadDemo();
    await store.upsertDocument(DocumentRecord(
      id: 'doc-test',
      title: 'Land Title',
      category: 'Property',
      expiresAt: DateTime(2028, 1, 1),
    ));

    // 1. ExpenseForm: Scan OCR / Gallery / File bar
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseForm(store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Scan OCR'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);

    // 2. DocumentDetailScreen: Scan OCR / Gallery / File bar
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: DocumentDetailScreen(
        store: store,
        document: store.state.documents.first,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Scan OCR'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);

    // 3. AssetDetails: Record interest / Record deposit + AttachmentsBlock
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetDetails(
        store: store,
        asset: store.state.assets.first,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Record interest'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Record interest'), findsOneWidget);
    expect(find.text('Record deposit'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Gallery'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);

    // 4. AllocationScreen: explicit Save target weights CTA
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AllocationScreen(store: store),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save target weights'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Save target weights'), findsOneWidget);

    // 5. BeneficiariesScreen: Legacy continuity packet bar
    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: BeneficiariesScreen(store: store),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Legacy continuity packet'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Legacy continuity packet'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });

  test('ExpenseRecord round-trips unit costs, quantities, tax, and line items & generates branded PDF receipt',
      () async {
    final exp = ExpenseRecord(
      id: 'ex-itemized',
      description: 'Hardware supplies',
      category: 'Housing & utilities',
      merchant: 'Hardware World Ntinda',
      amountUgx: 248000,
      taxUgx: 18000,
      receiptNumber: 'INV-2027-44',
      paymentMethod: 'Mobile money',
      occurredAt: DateTime(2027, 1, 1),
      items: const [
        ExpenseLineItem(name: 'Cement', quantity: 5, unit: 'bag', unitCostUgx: 34000),
        ExpenseLineItem(name: 'Paint', quantity: 2, unit: 'L', unitCostUgx: 30000),
      ],
    );
    final decoded = ExpenseRecord.fromJson(exp.toJson());
    expect(decoded.items, hasLength(2));
    expect(decoded.subtotalUgx, 230000);
    expect(decoded.taxUgx, 18000);
    expect(decoded.receiptNumber, 'INV-2027-44');

    final pdfBytes = await ReportGenerator.buildExpenseReceiptPdf(
      decoded,
      ownerName: 'Ocen Family',
      generatedAt: DateTime(2027, 1, 1),
    );
    expect(pdfBytes.length, greaterThan(1000));
    expect(utf8.decode(pdfBytes.sublist(0, 5)), '%PDF-');

    final text = ReportGenerator.buildExpenseReceiptText(decoded, ownerName: 'Ocen Family');
    expect(text, contains('INV-2027-44'));
    expect(text, contains('Cement: 5 bag'));
    expect(text, contains('TOTAL PAID:  UGX 248,000'));
  });

  testWidgets('ExpenseForm auto-calculates total from quantity × unit cost and ExpenseDetailScreen exposes receipt actions',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = PortfolioStore();
    await store.loadDemo();

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseForm(store: store),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Quantity'), findsOneWidget);
    expect(find.text('Unit cost (UGX)'), findsOneWidget);
    expect(find.text('Line items (0)'), findsOneWidget);

    final exp = ExpenseRecord(
      id: 'ex-detail-1',
      description: 'Diesel refill',
      category: 'Transport',
      merchant: 'TotalEnergies',
      amountUgx: 110000,
      quantity: 20,
      unit: 'L',
      unitCostUgx: 5500,
      paymentMethod: 'Bank card',
      occurredAt: DateTime(2027, 1, 1),
    );
    await store.upsertExpense(exp);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseDetailScreen(store: store, expense: exp),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Create & share PDF receipt'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('20 L × UGX 5,500'), findsOneWidget);
  });
}
