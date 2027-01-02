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

  test('OcrTextParser reconstructs multi-column ML Kit spatial blocks into paired items & receipt number', () {
    // Simulates ML Kit returning left column and right column in separate TextBlocks
    final layoutLines = <OcrPositionedLine>[
      const OcrPositionedLine(text: 'CARREFOUR ACACIA MALL', left: 40, top: 10, right: 320, bottom: 34),
      const OcrPositionedLine(text: 'Receipt No:', left: 20, top: 50, right: 140, bottom: 72),
      const OcrPositionedLine(text: 'Date:', left: 20, top: 82, right: 80, bottom: 104),
      const OcrPositionedLine(text: 'Basmati Rice 5kg', left: 20, top: 130, right: 200, bottom: 152),
      const OcrPositionedLine(text: 'Cooking Oil 2L', left: 20, top: 164, right: 190, bottom: 186),
      const OcrPositionedLine(text: '18% VAT', left: 20, top: 202, right: 120, bottom: 224),
      const OcrPositionedLine(text: 'GRAND TOTAL', left: 20, top: 238, right: 160, bottom: 262),
      // Right column block (shifted right on same y rows)
      const OcrPositionedLine(text: '004821', left: 260, top: 51, right: 340, bottom: 73),
      const OcrPositionedLine(text: '20/12/2026', left: 250, top: 83, right: 350, bottom: 105),
      const OcrPositionedLine(text: '60,000', left: 270, top: 131, right: 350, bottom: 153),
      const OcrPositionedLine(text: '25,000', left: 270, top: 165, right: 350, bottom: 187),
      const OcrPositionedLine(text: '15,300', left: 270, top: 203, right: 350, bottom: 225),
      const OcrPositionedLine(text: 'UGX 100,300', left: 235, top: 239, right: 355, bottom: 263),
    ];

    final parsed = OcrTextParser.parseReceiptFromLayout(layoutLines);
    expect(parsed.merchant, 'CARREFOUR ACACIA MALL');
    expect(parsed.referenceNumber, '004821');
    expect(parsed.date, DateTime(2026, 12, 20));
    expect(parsed.items, hasLength(2));
    expect(parsed.items[0].name, 'Basmati Rice 5kg');
    expect(parsed.items[0].lineTotalUgx, 60000);
    expect(parsed.items[1].name, 'Cooking Oil 2L');
    expect(parsed.items[1].lineTotalUgx, 25000);
    expect(parsed.taxUgx, 15300);
    expect(parsed.amountUgx, 100300);
    expect(parsed.category, 'Food & groceries');
    expect(parsed.suggestedTarget, OcrTargetKind.expense);
  });

  test('OcrTextParser decodes handwritten cash sale receipt with OCR noise, /= marks, and multiple items', () {
    const handwritten = '''
CASH SALE
No. 00428
Date: 05/01/2027
Paid to: Kisekka Hardware Depot
5 bags Cement x 34,OOO = 170,000/=
2 L Paint @ 30,000 = 60,000/=
3 kg Nails   l5,000/-
VAT: 18,000/=
Total: 263,000/=
Cash
''';
    final parsed = OcrTextParser.parseReceipt(handwritten);
    expect(parsed.looksHandwritten, isTrue);
    expect(parsed.referenceNumber, '00428');
    expect(parsed.merchant, 'Kisekka Hardware Depot');
    expect(parsed.date, DateTime(2027, 1, 5));
    expect(parsed.items, hasLength(3));
    expect(parsed.items[0].name, 'Cement');
    expect(parsed.items[0].quantity, 5);
    expect(parsed.items[0].unit, 'bag');
    expect(parsed.items[0].unitCostUgx, 34000);
    expect(parsed.items[1].name, 'Paint');
    expect(parsed.items[1].quantity, 2);
    expect(parsed.items[1].unit, 'L');
    expect(parsed.items[1].unitCostUgx, 30000);
    expect(parsed.items[2].name, 'Nails');
    expect(parsed.items[2].quantity, 3);
    expect(parsed.items[2].unit, 'kg');
    expect(parsed.items[2].unitCostUgx, 5000);
    expect(parsed.taxUgx, 18000);
    expect(parsed.amountUgx, 263000);
    expect(parsed.paymentMethod, 'Cash');
    expect(parsed.category, 'Housing & utilities');
  });

  test('OcrTextParser decodes two-line thermal supermarket items and classifies rent income receipts', () {
    const thermal = '''
QUALITY SUPERMARKET NAALYA
Rcpt No: QS-88412
14/01/2027
FRESH DAIRY MILK 1L
2 x 4,500   9,000
SUPA LOAF BREAD
3 x 5,500   16,500
TOTAL PAID  UGX 25,500
Paid via Airtel Money
''';
    final parsed = OcrTextParser.parseReceipt(thermal);
    expect(parsed.merchant, 'QUALITY SUPERMARKET NAALYA');
    expect(parsed.referenceNumber, 'QS-88412');
    expect(parsed.items, hasLength(2));
    expect(parsed.items[0].name, 'FRESH DAIRY MILK 1L');
    expect(parsed.items[0].quantity, 2);
    expect(parsed.items[0].unitCostUgx, 4500);
    expect(parsed.items[1].name, 'SUPA LOAF BREAD');
    expect(parsed.items[1].quantity, 3);
    expect(parsed.items[1].unitCostUgx, 5500);
    expect(parsed.amountUgx, 25500);
    expect(parsed.paymentMethod, 'Mobile money');
    expect(parsed.category, 'Food & groceries');

    const rentReceipt = '''
OFFICIAL RENT RECEIPT
Receipt No: RNT-2027-09
Date: 02/01/2027
Received from: Grace Namono (Tenant)
Being payment for January 2027 Rent - Apt 4B
Amount Paid: UGX 1,800,000
Bank transfer
''';
    final rentParsed = OcrTextParser.parseReceipt(rentReceipt);
    expect(rentParsed.referenceNumber, 'RNT-2027-09');
    expect(rentParsed.amountUgx, 1800000);
    expect(rentParsed.suggestedTarget, OcrTargetKind.income);
    expect(rentParsed.suggestedEventKind, EventKind.rent);
  });

  testWidgets('ExpenseForm allocates multi-item OCR scan into Line items, Receipt No., Tax, and review sheet',
      (tester) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = PortfolioStore();
    await store.loadDemo();

    final ocr = OcrTextParser.parseReceipt('''
CASH SALE
Rcpt No: 00428
Date: 05/01/2027
Paid to: Kisekka Hardware Depot
5 bags Cement x 34,000 = 170,000/=
2 L Paint @ 30,000 = 60,000/=
VAT: 18,000/=
Total: 248,000/=
''');

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseForm(store: store, initialOcr: ocr),
    ));
    await tester.pumpAndSettle();

    // Tap OCR banner first (visible at top of form) to inspect the decoded review sheet
    await tester.tap(find.textContaining('Tap to review'));
    await tester.pumpAndSettle();
    expect(find.text('DECODED FIELDS'), findsOneWidget);
    expect(find.text('Receipt / Ref No.'), findsOneWidget);
    final sheetScroll = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('DECODED LINE ITEMS (2)'), 150,
        scrollable: sheetScroll);
    expect(find.text('DECODED LINE ITEMS (2)'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.text('Apply decoded fields to form'), 150,
        scrollable: sheetScroll);
    expect(find.text('Apply decoded fields to form'), findsOneWidget);
    await tester.tap(find.text('Apply decoded fields to form'));
    await tester.pumpAndSettle();

    // Verify form fields allocated across the scrollable ExpenseForm
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Line items (2)'), 200,
        scrollable: scrollable);
    expect(find.text('Line items (2)'), findsOneWidget);
    expect(find.text('Cement'), findsOneWidget);
    expect(find.text('Paint'), findsOneWidget);
    expect(find.text('5 bag × UGX 34,000'), findsOneWidget);
    expect(find.text('2 L × UGX 30,000'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('248000'), 200,
        scrollable: scrollable);
    expect(find.text('248000'), findsOneWidget);
    expect(find.text('18000'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('00428'), 200,
        scrollable: scrollable);
    expect(find.text('00428'), findsOneWidget);
    expect(find.text('Kisekka Hardware Depot'), findsOneWidget);
  });

  test('Single receipt with multiple mixed-category items splits category spend, round-trips, and exports itemized CSV/PDF',
      () async {
    final exp = ExpenseRecord(
      id: 'ex-mixed-1',
      description: 'Carrefour weekly run (3 items)',
      category: 'Food & groceries',
      merchant: 'Carrefour Acacia',
      amountUgx: 112000, // Subtotal 105,000 - 3,000 receipt disc + 10,000 VAT
      discountUgx: 3000,
      taxUgx: 10000,
      receiptNumber: 'CF-2027-0091',
      paymentMethod: 'Mobile money',
      occurredAt: DateTime(2027, 1, 2),
      items: const [
        ExpenseLineItem(
          id: 'it-1',
          name: 'Basmati Rice 5kg',
          category: 'Food & groceries',
          quantity: 1,
          unit: 'bag',
          unitCostUgx: 60000,
        ),
        ExpenseLineItem(
          id: 'it-2',
          name: 'Bath Soap Pack',
          category: 'Personal care',
          quantity: 2,
          unit: 'pack',
          unitCostUgx: 15000,
          discountUgx: 5000, // lineTotal = 25,000
          notes: 'Dettol 4-pack',
        ),
        ExpenseLineItem(
          id: 'it-3',
          name: 'LED Bulbs 12W',
          category: 'Housing & utilities',
          quantity: 2,
          unit: 'pcs',
          unitCostUgx: 10000, // lineTotal = 20,000
        ),
      ],
    );

    // JSON round-trip preserves every item field and receipt discount
    final decoded = ExpenseRecord.fromJson(exp.toJson());
    expect(decoded.isMultiItem, isTrue);
    expect(decoded.hasMixedCategories, isTrue);
    expect(decoded.allCategories,
        containsAll(['Food & groceries', 'Personal care', 'Housing & utilities']));
    expect(decoded.subtotalUgx, 105000);
    expect(decoded.discountUgx, 3000);
    expect(decoded.computedTotalUgx, 112000);
    expect(decoded.items[1].discountUgx, 5000);
    expect(decoded.items[1].lineTotalUgx, 25000);
    expect(decoded.items[1].notes, 'Dettol 4-pack');

    // Proportional category split sums EXACTLY to amountUgx
    final split = decoded.categoryBreakdownUgx();
    expect(split.keys,
        containsAll(['Food & groceries', 'Personal care', 'Housing & utilities']));
    expect(split.values.fold<int>(0, (a, b) => a + b), 112000);
    expect(split['Food & groceries']!, greaterThan(split['Personal care']!));
    expect(split['Personal care']!, greaterThan(split['Housing & utilities']!));

    // CSV exports one row per purchased item sharing the same Receipt No.
    final state = PortfolioState(ownerName: 'Ocen Family', expenses: [decoded]);
    final csv = ReportGenerator.buildCsv(
      state,
      kind: ReportKind.expenses,
      periodDays: 0,
      generatedAt: DateTime(2027, 1, 2),
    );
    expect(csv, contains('CF-2027-0091'));
    expect(csv, contains('Basmati Rice 5kg'));
    expect(csv, contains('Bath Soap Pack'));
    expect(csv, contains('LED Bulbs 12W'));
    expect(csv, contains('Personal care'));
    expect(csv, contains('Housing & utilities'));
    // All 3 item rows carry the shared receipt number
    expect(RegExp('CF-2027-0091').allMatches(csv).length, 3);

    // Individual receipt PDF & text include per-item categories & discount
    final txt = ReportGenerator.buildExpenseReceiptText(decoded);
    expect(txt, contains('[Personal care]'));
    expect(txt, contains('[Housing & utilities]'));
    expect(txt, contains('Discount:    - UGX 3,000'));
    final pdf = await ReportGenerator.buildExpenseReceiptPdf(
      decoded,
      ownerName: 'Ocen Family',
      generatedAt: DateTime(2027, 1, 2),
    );
    expect(utf8.decode(pdf.sublist(0, 5)), '%PDF-');
  });

  test('OcrTextParser infers per-item categories and receipt discount on a mixed supermarket receipt', () {
    const mixedReceipt = '''
CARREFOUR ACACIA MALL
Receipt No: CF-55102
Date: 02/01/2027
Fresh Milk 1L   2 x 4,500   9,000
Bath Soap Pack   1 x 15,000   15,000
LED Bulbs 12W   2 x 10,000   20,000
Discount: 4,000
GRAND TOTAL   UGX 40,000
''';
    final parsed = OcrTextParser.parseReceipt(mixedReceipt);
    expect(parsed.referenceNumber, 'CF-55102');
    expect(parsed.discountUgx, 4000);
    expect(parsed.amountUgx, 40000);
    expect(parsed.items, hasLength(3));
    expect(parsed.items[0].category, 'Food & groceries');
    expect(parsed.items[1].category, 'Personal care');
    expect(parsed.items[2].category, 'Housing & utilities');
  });

  testWidgets('ExpenseForm Add & next flow builds multi-item receipt and ExpenseDetailScreen renders category split',
      (tester) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = PortfolioStore();
    await store.loadDemo();

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseForm(store: store),
    ));
    await tester.pumpAndSettle();

    final formScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Add item'), 200,
        scrollable: formScroll);
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();

    // Add Item #1 via "Add & next"
    final sheet = find.byType(BottomSheet);
    expect(find.text('Add purchased item'), findsOneWidget);
    await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(
              TextFormField, 'e.g. Cooking oil 5L, Cement, Soap'),
        ),
        'Milk 1L');
    await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, '0'),
        ).first,
        '4500');
    await tester.pumpAndSettle();
    final sheetScroll = find.descendant(
      of: sheet,
      matching: find.byType(Scrollable),
    ).first;
    await tester.scrollUntilVisible(find.text('Add & next'), 150,
        scrollable: sheetScroll);
    await tester.tap(find.text('Add & next'));
    await tester.pumpAndSettle();

    // Sheet stays open for Item #2 with live feedback!
    expect(find.text('Add purchased item'), findsOneWidget);
    expect(find.text('1 item added to receipt'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(
            TextFormField, 'e.g. Cooking oil 5L, Cement, Soap'),
      ),
      -150,
      scrollable: sheetScroll,
    );
    await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(
              TextFormField, 'e.g. Cooking oil 5L, Cement, Soap'),
        ),
        'Bath Soap');
    await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, '0'),
        ).first,
        '12000');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.descendant(of: sheet, matching: find.text('Add item')), 150,
        scrollable: sheetScroll);
    await tester.tap(find.descendant(of: sheet, matching: find.text('Add item')));
    await tester.pumpAndSettle();

    // Since single-item qty row collapsed when items were added, scroll up slightly if needed
    await tester.scrollUntilVisible(find.text('Line items (2)'), -150,
        scrollable: formScroll);
    expect(find.text('Line items (2)'), findsOneWidget);
    expect(find.text('Milk 1L'), findsOneWidget);
    expect(find.text('Bath Soap'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Items subtotal (2)'), 150,
        scrollable: formScroll);
    expect(find.text('Items subtotal (2)'), findsOneWidget);
    expect(find.text('UGX 16,500'), findsOneWidget);

    // Verify ExpenseDetailScreen renders "2 items on 1 receipt" and "Category split on this receipt"
    final mixedExp = ExpenseRecord(
      id: 'ex-ui-mixed',
      description: 'Supermarket run (2 items)',
      category: 'Food & groceries',
      merchant: 'Shoprite',
      amountUgx: 24500,
      discountUgx: 1000,
      taxUgx: 2000,
      receiptNumber: 'SH-991',
      paymentMethod: 'Cash',
      occurredAt: DateTime(2027, 1, 2),
      items: const [
        ExpenseLineItem(
          name: 'Bread',
          category: 'Food & groceries',
          quantity: 2,
          unit: 'pcs',
          unitCostUgx: 5500,
        ),
        ExpenseLineItem(
          name: 'Detergent',
          category: 'Personal care',
          quantity: 1,
          unit: 'pack',
          unitCostUgx: 12500,
        ),
      ],
    );
    await store.upsertExpense(mixedExp);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: ExpenseDetailScreen(store: store, expense: mixedExp),
    ));
    await tester.pumpAndSettle();

    expect(find.text('SH-991 · 2 items on 1 receipt'), findsOneWidget);
    final detailScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
        find.text('Category split on this receipt'), 200,
        scrollable: detailScroll);
    expect(find.text('Category split on this receipt'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Personal care'), 200,
        scrollable: detailScroll);
    expect(find.text('Personal care'), findsWidgets);
  });

  test('WealthAsset and Liability round-trip all class-specific attributes and export to CSV register',
      () {
    final inv = WealthAsset(
      id: 'a-inv-rich',
      name: 'MTN Uganda Shares',
      kind: AssetKind.investment,
      category: 'Equities / shares',
      valueUgx: 25000000,
      costUgx: 20000000,
      institution: 'Uganda Securities Exchange',
      valuedAt: DateTime(2027, 1, 2),
      acquiredAt: DateTime(2024, 6, 15),
      ticker: 'MTNUG',
      units: 125000,
      unitPriceUgx: 200,
      dividendYieldBps: 850,
      riskProfile: 'Growth',
      liquidity: 'Liquid',
      custodianContact: 'SBG Securities Desk',
    );
    final invDecoded = WealthAsset.fromJson(inv.toJson());
    expect(invDecoded.ticker, 'MTNUG');
    expect(invDecoded.units, 125000);
    expect(invDecoded.unitPriceUgx, 200);
    expect(invDecoded.dividendYieldBps, 850);
    expect(invDecoded.riskProfile, 'Growth');
    expect(invDecoded.unrealizedGainUgx, 5000000);
    expect(invDecoded.unrealizedGainPct, closeTo(25.0, 0.01));
    expect(invDecoded.primaryIdentifier, 'MTNUG');
    // copyWith preserves all new attributes
    expect(invDecoded.copyWith(valueUgx: 26000000).ticker, 'MTNUG');

    final prop = WealthAsset(
      id: 'a-prop-rich',
      name: 'Ntinda Apartments',
      kind: AssetKind.property,
      category: 'Residential',
      valueUgx: 360000000,
      location: 'Ntinda, Kampala',
      valuedAt: DateTime(2027, 1, 2),
      tenureType: 'Mailo',
      titleNumber: 'Kyadondo Block 244 Plot 1812',
      landSize: '25 decimals',
      occupancyStatus: 'Rented / tenanted',
      monthlyRentUgx: 3000000,
      tenantName: 'Knight Frank Managed',
      leaseExpiryDate: DateTime(2028, 12, 31),
      annualPropertyTaxUgx: 1200000,
      insuredValueUgx: 300000000,
      insurancePolicyRef: 'JUB-PROP-881',
      coOwners: 'Joint with Spouse (50/50)',
    );
    final propDecoded = WealthAsset.fromJson(prop.toJson());
    expect(propDecoded.tenureType, 'Mailo');
    expect(propDecoded.titleNumber, 'Kyadondo Block 244 Plot 1812');
    expect(propDecoded.grossRentalYieldPct, closeTo(10.0, 0.01));
    expect(propDecoded.insuredValueUgx, 300000000);
    expect(propDecoded.primaryIdentifier, 'Kyadondo Block 244 Plot 1812');

    final vehicle = WealthAsset(
      id: 'a-other-rich',
      name: 'Family Land Cruiser',
      kind: AssetKind.other,
      category: 'Vehicle',
      valueUgx: 145000000,
      valuedAt: DateTime(2027, 1, 2),
      serialOrRegNumber: 'UBK 412C',
      makeModelYear: 'Toyota Land Cruiser Prado 2019',
      condition: 'Excellent',
      depreciationRateBps: 1000,
      location: 'Kampala Residence',
    );
    final vehDecoded = WealthAsset.fromJson(vehicle.toJson());
    expect(vehDecoded.serialOrRegNumber, 'UBK 412C');
    expect(vehDecoded.makeModelYear, 'Toyota Land Cruiser Prado 2019');
    expect(vehDecoded.depreciationRateBps, 1000);

    final debt = Liability(
      id: 'l-rich',
      name: 'Ntinda Mortgage',
      category: 'Mortgage',
      lender: 'Stanbic Bank Uganda',
      outstandingUgx: 60000000,
      principalUgx: 100000000,
      asOf: DateTime(2027, 1, 2),
      startDate: DateTime(2023, 1, 10),
      dueAt: DateTime(2033, 1, 10),
      interestRateBps: 1650,
      monthlyPaymentUgx: 1950000,
      paymentDayOfMonth: 25,
      collateral: 'Kyadondo Block 244 Plot 1812',
      coBorrowers: 'Spouse',
    );
    final debtDecoded = Liability.fromJson(debt.toJson());
    expect(debtDecoded.interestRateBps, 1650);
    expect(debtDecoded.monthlyPaymentUgx, 1950000);
    expect(debtDecoded.paymentDayOfMonth, 25);
    expect(debtDecoded.collateral, 'Kyadondo Block 244 Plot 1812');
    expect(debtDecoded.paidOffUgx, 40000000);
    expect(debtDecoded.paidOffPct, closeTo(40.0, 0.01));

    final csv = ReportGenerator.buildCsv(
      PortfolioState(
        ownerName: 'Ocen Family',
        assets: [invDecoded, propDecoded, vehDecoded],
        liabilities: [debtDecoded],
      ),
      kind: ReportKind.financialPosition,
      generatedAt: DateTime(2027, 1, 2),
    );
    expect(csv, contains('MTNUG'));
    expect(csv, contains('Kyadondo Block 244 Plot 1812'));
    expect(csv, contains('Mailo · Rented / tenanted'));
    expect(csv, contains('UBK 412C'));
    expect(csv, contains('16.50'));
    expect(csv, contains('1950000'));
  });

  testWidgets('AssetDetails and LiabilityDetailScreen display rich investment, property, and loan profiles',
      (tester) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = PortfolioStore();
    await store.loadDemo();

    final prop = WealthAsset(
      id: 'a-prop-ui',
      name: 'Bugolobi Townhouse',
      kind: AssetKind.property,
      category: 'Residential',
      valueUgx: 400000000,
      costUgx: 320000000,
      location: 'Bugolobi, Kampala',
      valuedAt: DateTime(2027, 1, 2),
      tenureType: 'Freehold',
      titleNumber: 'FRV 1029 Folio 7',
      landSize: '18 decimals',
      occupancyStatus: 'Rented / tenanted',
      monthlyRentUgx: 3500000,
      tenantName: 'A. Mukasa',
      insuredValueUgx: 350000000,
      insurancePolicyRef: 'BRITAM-2027-01',
    );
    await store.upsertAsset(prop);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: AssetDetails(store: store, asset: prop),
    ));
    await tester.pumpAndSettle();

    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Property & title details'), 200,
        scrollable: scroll);
    expect(find.text('Property & title details'), findsOneWidget);
    expect(find.text('Freehold'), findsOneWidget);
    expect(find.text('FRV 1029 Folio 7'), findsOneWidget);
    expect(find.text('10.50% p.a.'), findsOneWidget);

    await tester.scrollUntilVisible(
        find.text('Ownership, insurance & custody'), 200,
        scrollable: scroll);
    expect(find.text('BRITAM-2027-01'), findsOneWidget);

    final debt = Liability(
      id: 'l-ui-rich',
      name: 'SACCO Development Loan',
      category: 'SACCO loan',
      lender: 'KCB SACCO',
      outstandingUgx: 15000000,
      principalUgx: 30000000,
      asOf: DateTime(2027, 1, 2),
      interestRateBps: 1400,
      monthlyPaymentUgx: 950000,
      paymentDayOfMonth: 28,
      collateral: 'SACCO Shares',
    );
    await store.upsertLiability(debt);

    await tester.pumpWidget(MaterialApp(
      theme: LG.theme,
      home: LiabilityDetailScreen(store: store, liability: debt),
    ));
    await tester.pumpAndSettle();

    final debtScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('14.00% p.a.'), 200,
        scrollable: debtScroll);
    expect(find.text('14.00% p.a.'), findsOneWidget);
    expect(find.text('UGX 950,000'), findsOneWidget);
    expect(find.text('SACCO Shares'), findsOneWidget);
  });
}
