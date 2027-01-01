import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Structured fields extracted from a scanned receipt or financial document
/// via on-device OCR. All parsing runs locally on the device.
class OcrScanResult {
  final String rawText;
  final int? amountUgx;
  final String? currency;
  final String? merchant;
  final String? description;
  final DateTime? date;
  final DateTime? expiryDate;
  final String? category;
  final String? paymentMethod;
  final String? documentTitle;
  final String? documentCategory;
  final String? referenceNumber;

  const OcrScanResult({
    required this.rawText,
    this.amountUgx,
    this.currency,
    this.merchant,
    this.description,
    this.date,
    this.expiryDate,
    this.category,
    this.paymentMethod,
    this.documentTitle,
    this.documentCategory,
    this.referenceNumber,
  });

  bool get hasText => rawText.trim().isNotEmpty;

  bool get hasExtractedFields =>
      amountUgx != null ||
      merchant != null ||
      date != null ||
      expiryDate != null ||
      documentTitle != null ||
      category != null ||
      paymentMethod != null;

  /// Human-readable summary of what was extracted for a snackbar or banner.
  String summary() {
    final parts = <String>[];
    if (amountUgx != null) {
      parts.add('${currency ?? 'UGX'} ${_fmtInt(amountUgx!)}');
    }
    if (merchant != null) parts.add(merchant!);
    if (documentTitle != null && merchant == null) parts.add(documentTitle!);
    if (date != null) {
      parts.add(
          '${date!.year}-${date!.month.toString().padLeft(2, '0')}-${date!.day.toString().padLeft(2, '0')}');
    }
    if (expiryDate != null) {
      parts.add(
          'Exp ${expiryDate!.year}-${expiryDate!.month.toString().padLeft(2, '0')}-${expiryDate!.day.toString().padLeft(2, '0')}');
    }
    if (category != null) parts.add(category!);
    return parts.join(' · ');
  }

  static String _fmtInt(int n) {
    final s = n.toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
      out.write(s[i]);
    }
    return out.toString();
  }
}

/// Shared MIME type resolver across receipts, documents, and attachments.
String guessMimeType(String filename) {
  final dot = filename.lastIndexOf('.');
  if (dot < 0 || dot == filename.length - 1) return 'application/octet-stream';
  final ext = filename.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'heic' || 'heif' => 'image/heic',
    'gif' => 'image/gif',
    'pdf' => 'application/pdf',
    'txt' => 'text/plain',
    'csv' => 'text/csv',
    'json' => 'application/json',
    'zip' => 'application/zip',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    _ => 'application/octet-stream',
  };
}

/// On-device ML Kit OCR wrapper. Never uploads images or text to any server.
class OcrService {
  OcrService._();

  /// Runs Google ML Kit Latin text recognition on [imagePath]. Returns an
  /// empty string on unsupported platforms (desktop/web/unit tests) or if
  /// recognition yields no text.
  static Future<String> recognizeImageFile(String imagePath) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return '';
    }
    final file = File(imagePath);
    if (!file.existsSync()) return '';
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);
      return recognized.text.trim();
    } catch (e) {
      debugPrint('On-device OCR failed: $e');
      return '';
    } finally {
      try {
        await recognizer.close();
      } catch (_) {}
    }
  }

  /// Convenience helper: recognizes text on [imagePath] and parses it as a
  /// financial receipt (for expenses and transactions).
  static Future<OcrScanResult> scanReceipt(String imagePath) async {
    final text = await recognizeImageFile(imagePath);
    return OcrTextParser.parseReceipt(text);
  }

  /// Convenience helper: recognizes text on [imagePath] and parses it as an
  /// asset/legal/insurance/tax document.
  static Future<OcrScanResult> scanDocument(String imagePath) async {
    final text = await recognizeImageFile(imagePath);
    return OcrTextParser.parseDocument(text);
  }
}

/// Pure-Dart deterministic parser for OCR text extracted from receipts,
/// invoices, utility bills, and legal/financial documents.
class OcrTextParser {
  OcrTextParser._();

  static final RegExp _boilerplateLine = RegExp(
    r'^(tax\s+invoice|fiscal\s+receipt|receipt|invoice|official\s+receipt|'
    r'cash\s+sale|sales\s+receipt|welcome|thank\s+you|tin\s*[:#]|tel\s*[:#]|'
    r'phone\s*[:#]|p\.?\s*o\.?\s*box|vat\s*[:#]|efris|fdn\s*[:#]|date\s*[:#]|'
    r'time\s*[:#]|cashier|served\s+by|branch|plot\s+\d|kampala|uganda|\d+[\s\-\/]+)$',
    caseSensitive: false,
  );

  static final RegExp _totalLineRegex = RegExp(
    r'(grand\s+total|total\s+due|amount\s+due|net\s+payable|total\s+payable|'
    r'balance\s+due|total\s+paid|amount\s+paid|net\s+total|invoice\s+total|'
    r'sub[\s-]?total|total\b)',
    caseSensitive: false,
  );

  static final RegExp _currencyNumberRegex = RegExp(
    r'(?:(UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*[:.]?\s*)?'
    r'(\d{1,3}(?:[,\s]\d{3})+(?:\.\d{1,2})?|\d{4,9}(?:\.\d{1,2})?|\d{1,3}\.\d{2})'
    r'(?:\s*(UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF))?',
    caseSensitive: false,
  );

  static final RegExp _referenceRegex = RegExp(
    r'\b(?:ref(?:erence)?|receipt|invoice|policy|title|certificate|fdn|txn|trans(?:action)?)'
    r'[ \t]*(?:no\.?|number|#|:)[ \t]*[:#-]?[ \t]*((?=[A-Z0-9\-\/]*\d)[A-Z0-9][A-Z0-9\-\/]{3,24})',
    caseSensitive: false,
  );

  static final RegExp _expiryLineRegex = RegExp(
    r'(expir(?:y|es|ation)|valid\s+(?:until|thru|through|to)|renewal\s+date|'
    r'maturity\s+date|due\s+date|cover\s+end|end\s+date)',
    caseSensitive: false,
  );

  static OcrScanResult parseReceipt(String rawText) {
    final cleaned = rawText.trim();
    if (cleaned.isEmpty) {
      return const OcrScanResult(rawText: '');
    }
    final lines = cleaned
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final merchant = _extractMerchant(lines);
    final amountInfo = _extractAmount(lines);
    final date = _extractFirstDate(lines);
    final payment = _inferPaymentMethod(cleaned);
    final category = _inferExpenseCategory(cleaned, merchant: merchant);
    final ref = _extractReference(cleaned);
    final description = merchant != null
        ? (category != null ? '$merchant ($category)' : merchant)
        : (ref != null ? 'Receipt $ref' : null);

    return OcrScanResult(
      rawText: cleaned,
      amountUgx: amountInfo?.$1,
      currency: amountInfo?.$2 ?? 'UGX',
      merchant: merchant,
      description: description,
      date: date,
      category: category,
      paymentMethod: payment,
      referenceNumber: ref,
    );
  }

  static OcrScanResult parseDocument(String rawText) {
    final cleaned = rawText.trim();
    if (cleaned.isEmpty) {
      return const OcrScanResult(rawText: '');
    }
    final lines = cleaned
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final docCategory = _inferDocumentCategory(cleaned);
    final ref = _extractReference(cleaned);
    final expiry = _extractExpiryDate(lines);
    final date = _extractFirstDate(lines);
    final amountInfo = _extractAmount(lines);
    final title = _extractDocumentTitle(lines, docCategory, ref);

    return OcrScanResult(
      rawText: cleaned,
      amountUgx: amountInfo?.$1,
      currency: amountInfo?.$2 ?? 'UGX',
      date: date,
      expiryDate: expiry,
      documentTitle: title,
      documentCategory: docCategory,
      referenceNumber: ref,
    );
  }

  static String? _extractMerchant(List<String> lines) {
    for (final line in lines.take(6)) {
      final compact = line.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (compact.length < 3 || compact.length > 60) continue;
      if (_boilerplateLine.hasMatch(compact)) continue;
      // Skip lines that are mostly digits or punctuation (dates, phone numbers, barcodes)
      final letters = RegExp(r'[A-Za-z]').allMatches(compact).length;
      if (letters < 3 || letters < compact.length * 0.4) continue;
      return compact;
    }
    return null;
  }

  static (int, String)? _extractAmount(List<String> lines) {
    // Pass 1: Look specifically at lines with total/payable keywords (bottom-up
    // because grand totals appear near the bottom of receipts).
    int? bestLabeled;
    String bestCurrency = 'UGX';
    int bestPriority = -1;

    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      final match = _totalLineRegex.firstMatch(line);
      if (match == null) continue;
      final lower = line.toLowerCase();
      if (lower.contains('change') ||
          lower.contains('vat') && !lower.contains('total') ||
          lower.contains('tax') && !lower.contains('total')) {
        continue;
      }
      final priority = lower.contains('grand') ||
              lower.contains('payable') ||
              lower.contains('amount due') ||
              lower.contains('total due')
          ? 3
          : lower.contains('sub')
              ? 1
              : 2;

      // Check current line and optionally the next line (split label/value)
      final candidateText =
          (i + 1 < lines.length && !_currencyNumberRegex.hasMatch(line))
              ? '$line ${lines[i + 1]}'
              : line;
      final parsed = _largestAmountInLine(candidateText);
      if (parsed != null && priority >= bestPriority) {
        if (priority > bestPriority ||
            bestLabeled == null ||
            parsed.$1 > bestLabeled) {
          bestPriority = priority;
          bestLabeled = parsed.$1;
          bestCurrency = parsed.$2;
        }
      }
    }
    if (bestLabeled != null) return (bestLabeled, bestCurrency);

    // Pass 2: Look for explicit currency-tagged amounts anywhere in text.
    int? maxCurrencyTagged;
    String taggedCur = 'UGX';
    for (final line in lines) {
      for (final m in _currencyNumberRegex.allMatches(line)) {
        final cur = (m.group(1) ?? m.group(3))?.toUpperCase();
        if (cur == null) continue;
        final val = _parseNumericToken(m.group(2)!);
        if (val != null && val > 0 && val <= 5000000000) {
          if (maxCurrencyTagged == null || val > maxCurrencyTagged) {
            maxCurrencyTagged = val;
            taggedCur = _normalizeCurrency(cur);
          }
        }
      }
    }
    if (maxCurrencyTagged != null) return (maxCurrencyTagged, taggedCur);

    // Pass 3: Largest plausible standalone money number (ignoring phone/TIN/years)
    int? fallbackMax;
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.contains('tel') ||
          lower.contains('phone') ||
          lower.contains('tin') ||
          lower.contains('fdn') ||
          lower.contains('receipt') ||
          lower.contains('invoice') ||
          lower.contains('account') ||
          lower.contains('box')) {
        continue;
      }
      final parsed = _largestAmountInLine(line);
      if (parsed != null && parsed.$1 >= 500 && parsed.$1 <= 500000000) {
        if (fallbackMax == null || parsed.$1 > fallbackMax) {
          fallbackMax = parsed.$1;
        }
      }
    }
    return fallbackMax == null ? null : (fallbackMax, 'UGX');
  }

  static (int, String)? _largestAmountInLine(String line) {
    int? maxVal;
    String cur = 'UGX';
    for (final m in _currencyNumberRegex.allMatches(line)) {
      final raw = m.group(2);
      if (raw == null) continue;
      // Skip 4-digit years like 2025, 2026, 2027 when unformatted
      if (RegExp(r'^(19|20)\d{2}$').hasMatch(raw.trim()) &&
          m.group(1) == null &&
          m.group(3) == null) {
        continue;
      }
      final val = _parseNumericToken(raw);
      if (val != null && val > 0 && val <= 5000000000) {
        if (maxVal == null || val > maxVal) {
          maxVal = val;
          final rawCur = (m.group(1) ?? m.group(3))?.toUpperCase();
          cur = rawCur == null ? 'UGX' : _normalizeCurrency(rawCur);
        }
      }
    }
    return maxVal == null ? null : (maxVal, cur);
  }

  static int? _parseNumericToken(String token) {
    final normalized = token.replaceAll(RegExp(r'[,\s]'), '');
    final d = double.tryParse(normalized);
    if (d == null || d.isNaN || d.isInfinite || d <= 0) return null;
    return d.round();
  }

  static String _normalizeCurrency(String raw) {
    if (raw == 'USH' || raw == 'SHS') return 'UGX';
    return raw;
  }

  static DateTime? _extractExpiryDate(List<String> lines) {
    for (var i = 0; i < lines.length; i++) {
      if (!_expiryLineRegex.hasMatch(lines[i])) continue;
      final onLine = _parseDateInString(lines[i]);
      if (onLine != null) return onLine;
      if (i + 1 < lines.length) {
        final onNext = _parseDateInString(lines[i + 1]);
        if (onNext != null) return onNext;
      }
    }
    return null;
  }

  static DateTime? _extractFirstDate(List<String> lines) {
    for (final line in lines) {
      final parsed = _parseDateInString(line);
      if (parsed != null) return parsed;
    }
    return null;
  }

  static const _months = {
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };

  static DateTime? _parseDateInString(String s) {
    // 1. ISO YYYY-MM-DD or YYYY/MM/DD
    final iso = RegExp(r'\b(20\d{2}|19\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b')
        .firstMatch(s);
    if (iso != null) {
      final y = int.parse(iso.group(1)!);
      final m = int.parse(iso.group(2)!);
      final d = int.parse(iso.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }

    // 2. DD/MM/YYYY or DD-MM-YYYY (East Africa / UK convention)
    final dmy = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](20\d{2}|19\d{2}|\d{2})\b')
        .firstMatch(s);
    if (dmy != null) {
      var a = int.parse(dmy.group(1)!);
      var b = int.parse(dmy.group(2)!);
      var y = int.parse(dmy.group(3)!);
      if (y < 100) y += 2000;
      if (b > 12 && a <= 12) {
        final tmp = a;
        a = b;
        b = tmp;
      }
      if (b >= 1 && b <= 12 && a >= 1 && a <= 31) {
        return DateTime(y, b, a);
      }
    }

    // 3. DD MMM YYYY (e.g. 14 Jan 2027)
    final dMonY = RegExp(
      r'\b(\d{1,2})\s+([A-Za-z]{3,9})[,.]?\s+(20\d{2}|19\d{2})\b',
    ).firstMatch(s);
    if (dMonY != null) {
      final d = int.parse(dMonY.group(1)!);
      final m = _months[dMonY.group(2)!.toLowerCase()];
      final y = int.parse(dMonY.group(3)!);
      if (m != null && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }

    // 4. MMM DD, YYYY (e.g. Jan 14, 2027)
    final monDY = RegExp(
      r'\b([A-Za-z]{3,9})\s+(\d{1,2})[,.]?\s+(20\d{2}|19\d{2})\b',
    ).firstMatch(s);
    if (monDY != null) {
      final m = _months[monDY.group(1)!.toLowerCase()];
      final d = int.parse(monDY.group(2)!);
      final y = int.parse(monDY.group(3)!);
      if (m != null && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  static String? _extractReference(String text) {
    final m = _referenceRegex.firstMatch(text);
    return m?.group(1)?.trim();
  }

  static String? _inferPaymentMethod(String text) {
    final l = text.toLowerCase();
    if (l.contains('mobile money') ||
        l.contains('momo') ||
        l.contains('mtn') && l.contains('pay') ||
        l.contains('airtel money') ||
        l.contains('m-pesa') ||
        l.contains('mpesa')) {
      return 'Mobile money';
    }
    if (l.contains('credit card') || l.contains('amex')) {
      return 'Credit card';
    }
    if (l.contains('visa') ||
        l.contains('mastercard') ||
        l.contains('debit') ||
        l.contains('pos ') ||
        l.contains('card')) {
      return 'Bank card';
    }
    if (l.contains('bank transfer') ||
        l.contains('eft') ||
        l.contains('rtgs') ||
        l.contains('swift')) {
      return 'Bank transfer';
    }
    if (l.contains('cheque') || l.contains('check #')) {
      return 'Cheque';
    }
    if (l.contains('cash')) {
      return 'Cash';
    }
    return null;
  }

  static String? _inferExpenseCategory(String text, {String? merchant}) {
    final l = '${merchant ?? ''} $text'.toLowerCase();
    if (RegExp(r'supermarket|shoprite|carrefour|capital shoppers|quality|market|grocer|bakery|cafe|coffee|java|restaurant|kfc|pizza|food|milk|bread|rice|meat')
        .hasMatch(l)) {
      return 'Food & groceries';
    }
    if (RegExp(r'shell|total|stabex|rubis|fuel|petrol|diesel|uber|bolt|safeboda|boda|parking|garage|tyre|service station|transport')
        .hasMatch(l)) {
      return 'Transport';
    }
    if (RegExp(r'umeme|uedcl|nwsc|water|electricity|yaka|rent|hardware|plumber|maintenance|estate|solar|gas')
        .hasMatch(l)) {
      return 'Housing & utilities';
    }
    if (RegExp(r'hospital|clinic|pharmacy|chemist|medical|doctor|dental|lab|medicine|drug|health')
        .hasMatch(l)) {
      return 'Healthcare';
    }
    if (RegExp(r'school|tuition|university|college|academy|bookshop|stationery|fees')
        .hasMatch(l)) {
      return 'Education';
    }
    if (RegExp(r'airtime|data bundle|mtn|airtel|internet|fiber|wifi|roke|liquid|telecom')
        .hasMatch(l)) {
      return 'Communications & airtime';
    }
    if (RegExp(r'airline|flight|hotel|lodge|resort|airport|booking|travel')
        .hasMatch(l)) {
      return 'Travel';
    }
    if (RegExp(r'ura|tax|stamp duty|levy|kcca|license|permit|fee')
        .hasMatch(l)) {
      return 'Taxes & fees';
    }
    if (RegExp(r'boutique|clothes|shoes|tailor|fashion|apparel').hasMatch(l)) {
      return 'Clothing';
    }
    if (RegExp(r'cinema|movie|concert|netflix|spotify|club|gym').hasMatch(l)) {
      return 'Entertainment';
    }
    return null;
  }

  static String? _inferDocumentCategory(String text) {
    final l = text.toLowerCase();
    if (RegExp(r'certificate of title|land title|mailo|freehold|leasehold|deed|tenancy|valuation report|survey|plot')
        .hasMatch(l)) {
      return 'Property';
    }
    if (RegExp(r'insurance|policy|underwriter|premium|motor third party|comprehensive cover|britam|jubilee|uap|sanlam|apa')
        .hasMatch(l)) {
      return 'Insurance';
    }
    if (RegExp(r'ura|tax clearance|tin certificate|income tax|withholding tax|vat return')
        .hasMatch(l)) {
      return 'Tax';
    }
    if (RegExp(r'passport|national id|nin|driving permit|birth certificate|marriage certificate')
        .hasMatch(l)) {
      return 'Identity';
    }
    if (RegExp(r'will|testament|power of attorney|trust deed|affidavit|agreement|contract|court|advocate')
        .hasMatch(l)) {
      return 'Legal';
    }
    if (RegExp(r'treasury|bond|unit trust|share certificate|dividend|equity|investment|broker|use |alx')
        .hasMatch(l)) {
      return 'Investment';
    }
    if (RegExp(r'bank|statement|account|stanbic|centenary|dfcu|absa|standard chartered|equity bank|nssf|sacco|loan|mortgage')
        .hasMatch(l)) {
      return 'Banking';
    }
    return null;
  }

  static String? _extractDocumentTitle(
    List<String> lines,
    String? docCategory,
    String? ref,
  ) {
    final keywordTitle = RegExp(
      r'(certificate\s+of\s+title|land\s+title|insurance\s+policy|tax\s+clearance|'
      r'bank\s+statement|tenancy\s+agreement|loan\s+agreement|valuation\s+report|'
      r'power\s+of\s+attorney|last\s+will|trust\s+deed|passport|national\s+id|'
      r'driving\s+permit|share\s+certificate|treasury\s+bond)',
      caseSensitive: false,
    );
    for (final line in lines.take(10)) {
      if (keywordTitle.hasMatch(line) && line.length <= 72) {
        return line;
      }
    }
    final header = _extractMerchant(lines);
    if (header != null) return header;
    if (docCategory != null && ref != null) return '$docCategory ($ref)';
    return docCategory;
  }
}
