import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../domain/models.dart';

/// Destination record type inferred from a scanned receipt or document.
enum OcrTargetKind { expense, income, document, transaction }

/// Pure-Dart representation of a single recognized text line and its bounding
/// box in image coordinates. Keeping this independent of ML Kit allows spatial
/// column reconstruction to be deterministically unit-tested.
class OcrPositionedLine {
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  const OcrPositionedLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  double get width => math.max(0, right - left);
  double get height => math.max(1, bottom - top);
  double get centerY => (top + bottom) / 2;
}

/// Reconstructs true horizontal receipt rows from ML Kit text lines.
///
/// ML Kit groups text into independent column blocks (putting item names in one
/// block and prices in another), which scrambles naive `recognized.text`.
/// Grouping lines with overlapping vertical centers and sorting left-to-right
/// restores `"Sugar 2kg   9,000"` and `"Receipt No:   004821"` onto single rows.
class OcrLayoutReconstructor {
  OcrLayoutReconstructor._();

  static String reconstructRows(List<OcrPositionedLine> rawLines) {
    final lines = rawLines
        .where((l) => l.text.trim().isNotEmpty)
        .toList()
      ..sort((a, b) {
        final dy = a.centerY.compareTo(b.centerY);
        if (dy != 0) return dy;
        return a.left.compareTo(b.left);
      });
    if (lines.isEmpty) return '';

    final rows = <_TextRow>[];
    for (final line in lines) {
      _TextRow? bestRow;
      double bestDist = double.infinity;
      for (final row in rows) {
        final tol = math.max(8.0, math.max(row.avgHeight, line.height) * 0.55);
        final dist = (line.centerY - row.avgCenterY).abs();
        if (dist <= tol && dist < bestDist) {
          bestDist = dist;
          bestRow = row;
        }
      }
      if (bestRow != null) {
        bestRow.add(line);
      } else {
        rows.add(_TextRow(line));
      }
    }

    rows.sort((a, b) => a.avgCenterY.compareTo(b.avgCenterY));

    final out = StringBuffer();
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      row.items.sort((a, b) => a.left.compareTo(b.left));
      final buf = StringBuffer();
      for (var i = 0; i < row.items.length; i++) {
        final item = row.items[i];
        final txt = item.text.trim();
        if (i > 0) {
          final prev = row.items[i - 1];
          final gap = item.left - prev.right;
          final colGap = math.max(10.0, row.avgHeight * 0.85);
          buf.write(gap >= colGap ? '   ' : ' ');
        }
        buf.write(txt);
      }
      if (r > 0) out.writeln();
      out.write(buf.toString().trim());
    }
    return out.toString().trim();
  }
}

class _TextRow {
  final List<OcrPositionedLine> items = [];
  double _sumCenterY = 0;
  double _sumHeight = 0;

  _TextRow(OcrPositionedLine first) {
    add(first);
  }

  void add(OcrPositionedLine line) {
    items.add(line);
    _sumCenterY += line.centerY;
    _sumHeight += line.height;
  }

  double get avgCenterY => _sumCenterY / items.length;
  double get avgHeight => _sumHeight / items.length;
}

/// Structured fields extracted from a scanned receipt or financial document
/// via on-device OCR. All parsing runs locally on the device.
class OcrScanResult {
  final String rawText;
  final int? amountUgx;
  final int? subtotalUgx;
  final int? discountUgx;
  final int? taxUgx;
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
  final List<ExpenseLineItem> items;
  final OcrTargetKind suggestedTarget;
  final EventKind? suggestedEventKind;
  final bool looksHandwritten;

  const OcrScanResult({
    required this.rawText,
    this.amountUgx,
    this.subtotalUgx,
    this.discountUgx,
    this.taxUgx,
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
    this.items = const [],
    this.suggestedTarget = OcrTargetKind.expense,
    this.suggestedEventKind,
    this.looksHandwritten = false,
  });

  bool get hasText => rawText.trim().isNotEmpty;

  bool get hasExtractedFields =>
      amountUgx != null ||
      subtotalUgx != null ||
      discountUgx != null ||
      taxUgx != null ||
      merchant != null ||
      date != null ||
      expiryDate != null ||
      documentTitle != null ||
      category != null ||
      paymentMethod != null ||
      referenceNumber != null ||
      items.isNotEmpty;

  String get targetLabel => switch (suggestedTarget) {
        OcrTargetKind.expense => 'Expense receipt',
        OcrTargetKind.income => 'Income receipt',
        OcrTargetKind.document => 'Vault document',
        OcrTargetKind.transaction => 'Portfolio transaction',
      };

  /// Human-readable summary of what was extracted for a snackbar or banner.
  String summary() {
    final parts = <String>[];
    if (amountUgx != null) {
      parts.add('${currency ?? 'UGX'} ${_fmtInt(amountUgx!)}');
    }
    if (items.length >= 2) {
      parts.add('${items.length} items');
    } else if (items.length == 1 && items.first.quantity != 1) {
      parts.add(
          '${ExpenseRecord.formatQty(items.first.quantity)} ${items.first.unit}');
    }
    if (referenceNumber != null && referenceNumber!.isNotEmpty) {
      parts.add('#${referenceNumber!}');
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

  /// Runs Google ML Kit Latin text recognition on [imagePath] and reconstructs
  /// horizontal receipt rows using bounding boxes so multi-column receipts and
  /// handwritten cash books keep labels paired with values.
  static Future<String> recognizeImageFile(String imagePath) async {
    final layout = await recognizeLayout(imagePath);
    if (layout.$1.isNotEmpty) {
      final reconstructed = OcrLayoutReconstructor.reconstructRows(layout.$1);
      if (reconstructed.isNotEmpty) return reconstructed;
    }
    return layout.$2;
  }

  /// Converts an ML Kit [RecognizedText] result into [OcrPositionedLine]s.
  static List<OcrPositionedLine> extractPositionedLines(
      RecognizedText recognized) {
    final positioned = <OcrPositionedLine>[];
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;
        final txt = line.text.trim();
        if (txt.isEmpty) continue;
        positioned.add(OcrPositionedLine(
          text: txt,
          left: box.left,
          top: box.top,
          right: box.right,
          bottom: box.bottom,
        ));
      }
    }
    return positioned;
  }

  /// Returns both spatial [OcrPositionedLine]s and fallback raw text from ML Kit.
  static Future<(List<OcrPositionedLine>, String)> recognizeLayout(
      String imagePath) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return (const <OcrPositionedLine>[], '');
    }
    final file = File(imagePath);
    if (!file.existsSync()) return (const <OcrPositionedLine>[], '');
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);
      return (extractPositionedLines(recognized), recognized.text.trim());
    } catch (e) {
      debugPrint('On-device OCR failed: $e');
      return (const <OcrPositionedLine>[], '');
    } finally {
      try {
        await recognizer.close();
      } catch (_) {}
    }
  }

  /// Runs on-device ML Kit OCR on a live camera [InputImage] frame, reusing
  /// [recognizer] across frames for low-latency real-time receipt reading.
  static Future<OcrScanResult> scanReceiptFromInputImage(
    InputImage inputImage, {
    TextRecognizer? recognizer,
  }) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return const OcrScanResult(rawText: '');
    }
    final ownsRecognizer = recognizer == null;
    final active =
        recognizer ?? TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final recognized = await active.processImage(inputImage);
      final lines = extractPositionedLines(recognized);
      if (lines.isNotEmpty) {
        return OcrTextParser.parseReceiptFromLayout(lines);
      }
      return OcrTextParser.parseReceipt(recognized.text.trim());
    } catch (e) {
      debugPrint('Live OCR frame failed: $e');
      return const OcrScanResult(rawText: '');
    } finally {
      if (ownsRecognizer) {
        try {
          await active.close();
        } catch (_) {}
      }
    }
  }

  /// Merges a high-resolution capture [primary] with a live-stream [secondary]
  /// scan so no field or line item read live is lost if the final still frame
  /// had slight motion blur or glare.
  static OcrScanResult mergeResults(
    OcrScanResult primary,
    OcrScanResult? secondary,
  ) {
    if (secondary == null || !secondary.hasText) return primary;
    if (!primary.hasText) return secondary;

    final chosenItems = primary.items.length >= secondary.items.length
        ? primary.items
        : secondary.items;
    final rawText = primary.rawText.length >= secondary.rawText.length
        ? primary.rawText
        : secondary.rawText;

    return OcrScanResult(
      rawText: rawText,
      amountUgx: primary.amountUgx ?? secondary.amountUgx,
      subtotalUgx: primary.subtotalUgx ?? secondary.subtotalUgx,
      discountUgx: primary.discountUgx ?? secondary.discountUgx,
      taxUgx: primary.taxUgx ?? secondary.taxUgx,
      currency: primary.currency ?? secondary.currency,
      merchant: primary.merchant ?? secondary.merchant,
      description: primary.description ?? secondary.description,
      date: primary.date ?? secondary.date,
      expiryDate: primary.expiryDate ?? secondary.expiryDate,
      category: primary.category ?? secondary.category,
      paymentMethod: primary.paymentMethod ?? secondary.paymentMethod,
      documentTitle: primary.documentTitle ?? secondary.documentTitle,
      documentCategory: primary.documentCategory ?? secondary.documentCategory,
      referenceNumber: primary.referenceNumber ?? secondary.referenceNumber,
      items: chosenItems,
      suggestedTarget: primary.hasExtractedFields
          ? primary.suggestedTarget
          : secondary.suggestedTarget,
      suggestedEventKind:
          primary.suggestedEventKind ?? secondary.suggestedEventKind,
      looksHandwritten: primary.looksHandwritten || secondary.looksHandwritten,
    );
  }

  /// Recognizes text on [imagePath] using spatial layout reconstruction and
  /// parses it as a financial receipt (typed or handwritten).
  static Future<OcrScanResult> scanReceipt(String imagePath) async {
    final (lines, fallback) = await recognizeLayout(imagePath);
    if (lines.isNotEmpty) {
      return OcrTextParser.parseReceiptFromLayout(lines);
    }
    return OcrTextParser.parseReceipt(fallback);
  }

  /// Recognizes text on [imagePath] using spatial layout reconstruction and
  /// parses it as an asset/legal/insurance/tax document.
  static Future<OcrScanResult> scanDocument(String imagePath) async {
    final (lines, fallback) = await recognizeLayout(imagePath);
    final text = lines.isNotEmpty
        ? OcrLayoutReconstructor.reconstructRows(lines)
        : fallback;
    return OcrTextParser.parseDocument(text);
  }
}

/// Real-time progress stages for the in-app live receipt scanner.
enum LiveScanStage {
  searching,
  reading,
  stabilizing,
  ready,
}

/// Snapshot emitted after each live camera OCR frame so the scanner HUD can
/// show detected fields and trigger auto-capture once readings stabilize.
class LiveScanSnapshot {
  final LiveScanStage stage;
  final OcrScanResult? bestResult;
  final int stableFrames;
  final int requiredFrames;
  final List<String> detectedFields;
  final String statusText;

  const LiveScanSnapshot({
    required this.stage,
    required this.bestResult,
    required this.stableFrames,
    required this.requiredFrames,
    required this.detectedFields,
    required this.statusText,
  });

  bool get shouldAutoCapture => stage == LiveScanStage.ready;
}

/// Tracks consecutive live OCR frames and signals auto-capture once the
/// receipt's total amount and supporting expense details stabilize cleanly.
class LiveReceiptStabilityTracker {
  LiveReceiptStabilityTracker({
    this.requiredConsistentFrames = 2,
    this.amountOnlyFallbackFrames = 3,
  });

  final int requiredConsistentFrames;
  final int amountOnlyFallbackFrames;

  int? _lastAmountUgx;
  int _consistentFullFrames = 0;
  int _consistentAmountFrames = 0;
  int _emptyStreak = 0;
  OcrScanResult? _bestResult;

  OcrScanResult? get bestResult => _bestResult;

  void reset() {
    _lastAmountUgx = null;
    _consistentFullFrames = 0;
    _consistentAmountFrames = 0;
    _emptyStreak = 0;
    _bestResult = null;
  }

  static bool hasSupportingDetail(OcrScanResult r) =>
      r.items.isNotEmpty ||
      (r.merchant != null && r.merchant!.trim().isNotEmpty) ||
      (r.referenceNumber != null && r.referenceNumber!.trim().isNotEmpty) ||
      r.date != null ||
      (r.category != null && r.category!.trim().isNotEmpty) ||
      (r.description != null && r.description!.trim().isNotEmpty);

  static List<String> detectedFieldLabels(OcrScanResult? r) {
    if (r == null) return const [];
    final out = <String>[];
    if (r.amountUgx != null && r.amountUgx! > 0) {
      out.add('${r.currency ?? 'UGX'} ${OcrScanResult._fmtInt(r.amountUgx!)}');
    }
    if (r.merchant != null && r.merchant!.trim().isNotEmpty) {
      out.add(r.merchant!.trim());
    }
    if (r.items.isNotEmpty) {
      out.add('${r.items.length} ${r.items.length == 1 ? 'item' : 'items'}');
    }
    if (r.referenceNumber != null && r.referenceNumber!.trim().isNotEmpty) {
      out.add('#${r.referenceNumber!.trim()}');
    }
    if (r.date != null) {
      final d = r.date!;
      out.add(
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
    }
    if (r.category != null && r.category!.trim().isNotEmpty) {
      out.add(r.category!.trim());
    }
    return out;
  }

  static int _richnessScore(OcrScanResult r) {
    var score = 0;
    if (r.amountUgx != null && r.amountUgx! > 0) score += 4;
    if (r.items.isNotEmpty) score += 3 + math.min(r.items.length, 6);
    if (r.merchant != null && r.merchant!.trim().isNotEmpty) score += 2;
    if (r.referenceNumber != null && r.referenceNumber!.trim().isNotEmpty) {
      score += 2;
    }
    if (r.date != null) score += 2;
    if (r.category != null && r.category!.trim().isNotEmpty) score += 1;
    if (r.taxUgx != null && r.taxUgx! > 0) score += 1;
    if (r.discountUgx != null && r.discountUgx! > 0) score += 1;
    if (r.paymentMethod != null && r.paymentMethod!.trim().isNotEmpty) {
      score += 1;
    }
    return score;
  }

  LiveScanSnapshot ingest(OcrScanResult frame) {
    if (!frame.hasText) {
      _emptyStreak += 1;
      if (_emptyStreak >= 3) {
        reset();
      }
      return LiveScanSnapshot(
        stage: _bestResult == null
            ? LiveScanStage.searching
            : LiveScanStage.reading,
        bestResult: _bestResult,
        stableFrames: _consistentFullFrames,
        requiredFrames: requiredConsistentFrames,
        detectedFields: detectedFieldLabels(_bestResult),
        statusText: _bestResult == null
            ? 'Point camera at receipt — reading live…'
            : 'Keep receipt inside frame…',
      );
    }

    _emptyStreak = 0;

    // Accumulate best known fields when amount is consistent or richer.
    if (_bestResult == null) {
      _bestResult = frame;
    } else if (frame.amountUgx != null &&
        (_bestResult!.amountUgx == null ||
            frame.amountUgx == _bestResult!.amountUgx)) {
      _bestResult = _richnessScore(frame) >= _richnessScore(_bestResult!)
          ? OcrService.mergeResults(frame, _bestResult)
          : OcrService.mergeResults(_bestResult!, frame);
    } else if (_richnessScore(frame) > _richnessScore(_bestResult!)) {
      _bestResult = frame;
    }

    final merged = _bestResult!;
    final amt = frame.amountUgx;
    if (amt != null && amt > 0) {
      if (_lastAmountUgx == amt) {
        _consistentAmountFrames += 1;
        if (hasSupportingDetail(merged)) {
          _consistentFullFrames += 1;
        }
      } else {
        _lastAmountUgx = amt;
        _consistentAmountFrames = 1;
        _consistentFullFrames = hasSupportingDetail(merged) ? 1 : 0;
      }

      if (_consistentFullFrames >= requiredConsistentFrames ||
          _consistentAmountFrames >= amountOnlyFallbackFrames) {
        return LiveScanSnapshot(
          stage: LiveScanStage.ready,
          bestResult: merged,
          stableFrames: requiredConsistentFrames,
          requiredFrames: requiredConsistentFrames,
          detectedFields: detectedFieldLabels(merged),
          statusText: 'Receipt read — capturing & attaching scan…',
        );
      }

      return LiveScanSnapshot(
        stage: LiveScanStage.stabilizing,
        bestResult: merged,
        stableFrames: math.max(_consistentFullFrames, 1),
        requiredFrames: requiredConsistentFrames,
        detectedFields: detectedFieldLabels(merged),
        statusText: 'Hold steady — verifying total & receipt details…',
      );
    }

    // Text visible, still waiting for clear total amount.
    _consistentFullFrames = 0;
    _consistentAmountFrames = 0;
    return LiveScanSnapshot(
      stage: LiveScanStage.reading,
      bestResult: merged,
      stableFrames: 0,
      requiredFrames: requiredConsistentFrames,
      detectedFields: detectedFieldLabels(merged),
      statusText: 'Reading receipt text — include total amount in view…',
    );
  }
}

/// Pure-Dart intelligent parser for OCR text extracted from printed thermal
/// receipts, A4 invoices, handwritten receipt/cash-sale books, utility bills,
/// and legal/financial documents.
class OcrTextParser {
  OcrTextParser._();

  static final RegExp _boilerplateLine = RegExp(
    r'^(tax\s+invoice|fiscal\s+receipt|receipt|invoice|official\s+receipt|'
    r'cash\s+sale(?:\s+receipt)?|sales\s+receipt|cash\s+receipt|payment\s+voucher|'
    r'delivery\s+note|welcome|thank\s+you|tin\s*[:#]|tel\s*[:#]|mobile\s*[:#]|'
    r'phone\s*[:#]|p\.?\s*o\.?\s*box|vat\s*(?:reg|tin|no)?\s*[:#]|efris|fdn\s*[:#]|'
    r'date\s*[:#]|time\s*[:#]|cashier|served\s+by|branch|plot\s+\d|kampala|uganda|'
    r'no\.?\s*[:#]?\s*\d+|rcpt|rct|serial\s+no|s\/n|m\/s\b|customer\b|received\s+from|'
    r'paid\s+to|particulars|description|item|qty|quantity|rate|amount|'
    r'\d+[\s\-\/]+)$',
    caseSensitive: false,
  );

  static final RegExp _totalLineRegex = RegExp(
    r'(grand\s+total|total\s+due|amount\s+due|net\s+payable|total\s+payable|'
    r'balance\s+due|total\s+paid|amount\s+paid|net\s+total|invoice\s+total|'
    r'final\s+total|total\s+amount|sub[\s-]?total|\btotal\b)',
    caseSensitive: false,
  );

  static final RegExp _subtotalLineRegex = RegExp(
    r'(sub[\s-]?total|net\s+amount|amount\s+before\s+tax|taxable\s+amount|vatable\s+amount)',
    caseSensitive: false,
  );

  static final RegExp _taxLineRegex = RegExp(
    r'(?:\bvat\b|\bv\.a\.t\b|\bsales\s+tax\b|\bservice\s+charge\b|\bexcise\b|\bwithholding\s+tax\b|\bwht\b|\btax\b(?:\s*\(\s*\d+%?\s*\))?|\b\d{1,2}%\s*vat\b)',
    caseSensitive: false,
  );

  static final RegExp _discountLineRegex = RegExp(
    r'(?:\bdiscount\b|\bsavings\b|\bpromo(?:tion)?\b|\bless\s+disc(?:ount)?\b|\bmember\s+disc)',
    caseSensitive: false,
  );

  static final RegExp _currencyNumberRegex = RegExp(
    r'(?:(UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*[:.]?\s*)?'
    r'(\d{1,3}(?:[,\s]\d{3})+(?:\.\d{1,2})?|\d{3,9}(?:\.\d{1,2})?|\d{1,3}\.\d{2})'
    r'(?:\s*(?:/=|/-))?'
    r'(?:\s*(UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF))?',
    caseSensitive: false,
  );

  static final RegExp _expiryLineRegex = RegExp(
    r'(expir(?:y|es|ation)|valid\s+(?:until|thru|through|to)|renewal\s+date|'
    r'maturity\s+date|due\s+date|cover\s+end|end\s+date)',
    caseSensitive: false,
  );

  /// Strict receipt / invoice / serial / reference number patterns, ordered
  /// from most specific to most general.
  static final List<RegExp> _receiptNumberPatterns = [
    // Fiscal / EFRIS / explicit receipt, invoice, cash sale, voucher, serial, bill, order, policy, title
    RegExp(
      r'\b(?:cash\s+sale|official\s+receipt|sales\s+receipt|tax\s+invoice|'
      r'fiscal\s+doc(?:ument)?|receipt|rcpt|rct|rec\.?|invoice|inv\.?|'
      r'voucher|bill|slip|order|ticket|serial|s\/n|policy|title|certificate|'
      r'fdn|efris(?:\s+fdn)?|txn|trans(?:action)?|momo\s+ref|mpesa\s+ref|ref(?:erence)?)'
      r'[ \t]*(?:n[o0]\.?|number|id|#|:)?[ \t]*[:#\-]?[ \t]*'
      r'((?=[A-Z0-9\-\/]*\d)[A-Z0-9][A-Z0-9\-\/]{2,24})\b',
      caseSensitive: false,
    ),
    // Explicit "No. 004821" or "No: 884" (very common on handwritten receipt books)
    RegExp(
      r'(?:^|\s)n[o0][.:#][ \t]*((?=[A-Z0-9\-\/]*\d)[A-Z0-9][A-Z0-9\-\/]{2,18})\b',
      caseSensitive: false,
    ),
  ];

  /// Label-only receipt number line where the actual ID sits on the next line.
  static final RegExp _receiptNumberLabelOnly = RegExp(
    r'\b(?:cash\s+sale|receipt|rcpt|rct|rec\.?|invoice|inv\.?|voucher|bill|'
    r'slip|order|serial|s\/n|fdn|efris|policy|ref(?:erence)?)[ \t]*(?:n[o0]\.?|number|id|#|:)?[ \t]*[:#]?$',
    caseSensitive: false,
  );

  /// Lines that are definitely NOT purchased items.
  static final RegExp _nonItemLineRegex = RegExp(
    r'\b(?:grand\s+total|total\s+due|amount\s+due|net\s+payable|total\s+payable|'
    r'balance\s+due|total\s+paid|amount\s+paid|net\s+total|invoice\s+total|'
    r'sub[\s-]?total|total\b|vat\b|v\.a\.t|sales\s+tax|tax\s+invoice|taxable|'
    r'vatable|service\s+charge|discount|rounding|change\b|cash\s+tendered|'
    r'tendered|balance\b|paid\s+via|paid\s+by|payment\s+method|mobile\s+money|'
    r'mtn\s+momo|airtel\s+money|visa\b|mastercard|card\s+payment|cash\s+paid|'
    r'tin\b|tel\b|phone\b|mobile\b|email\b|www\.|p\.?\s*o\.?\s*box|plot\s+\d|'
    r'date\b|time\b|receipt\s*n[o0]|rcpt|rct\b|invoice\s*n[o0]|inv\s*#|'
    r'cash\s+sale|serial\s*n[o0]|s\/n|fdn\b|efris|cashier|served\s+by|'
    r'thank\s+you|goods\s+once\s+sold|welcome|branch\b|customer\b|'
    r'received\s+from|paid\s+to|m\/s\b|items?\s+count|qty\s+total|'
    r'particulars|unit\s+price|qty\s+rate)\b',
    caseSensitive: false,
  );

  static final RegExp _tableHeaderRegex = RegExp(
    r'^(?:no\.?\s+)?(?:item|description|particulars|product|details)\b.*\b(?:qty|quantity|unit|rate|price|amount|total)\b',
    caseSensitive: false,
  );

  /// Parses spatial ML Kit lines into a full structured [OcrScanResult].
  static OcrScanResult parseReceiptFromLayout(List<OcrPositionedLine> lines) {
    final reconstructed = OcrLayoutReconstructor.reconstructRows(lines);
    return parseReceipt(reconstructed);
  }

  /// Parses printed or handwritten receipt text into structured fields,
  /// multiple line items, tax/subtotal, receipt number, and record target.
  static OcrScanResult parseReceipt(String rawText) {
    final cleaned = rawText.trim();
    if (cleaned.isEmpty) {
      return const OcrScanResult(rawText: '');
    }

    final rawLines = cleaned
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    // Repair handwriting & faded-thermal numeric OCR noise line-by-line.
    var noiseRepairs = 0;
    final lines = <String>[];
    for (final line in rawLines) {
      final (fixed, count) = _repairLineNumericNoise(line);
      noiseRepairs += count;
      lines.add(fixed);
    }
    final normalizedText = lines.join('\n');

    final merchant = _extractMerchant(lines);
    final ref = _extractReceiptNumber(lines);
    final date = _extractFirstDate(lines);
    final expiry = _extractExpiryDate(lines);
    final payment = _inferPaymentMethod(normalizedText);
    final discountUgx = _extractDiscount(lines);
    final taxUgx = _extractTax(lines);
    final subtotalExplicit = _extractSubtotal(lines);
    final labeledTotal = _extractLabeledTotal(lines);

    // Extract multi-item lines
    var items = _extractLineItems(
      lines,
      merchant: merchant,
      knownGrandTotal: labeledTotal?.$1,
    );

    // Deduplicate if an item accidentally captured the grand total alongside
    // the real items.
    if (items.length >= 2 && labeledTotal != null) {
      final nonTotal =
          items.where((i) => i.lineTotalUgx != labeledTotal.$1).toList();
      final nonTotalSum = nonTotal.fold<int>(0, (s, i) => s + i.lineTotalUgx);
      if (nonTotal.length == items.length - 1 &&
          (nonTotalSum == labeledTotal.$1 ||
              (taxUgx != null && nonTotalSum + taxUgx == labeledTotal.$1))) {
        items = nonTotal;
      }
    }

    final itemsSum = items.fold<int>(0, (s, i) => s + i.lineTotalUgx);
    final subtotalUgx = subtotalExplicit ?? (itemsSum > 0 ? itemsSum : null);

    // Reconcile grand total across labeled total, items − discount + tax, and fallbacks.
    var amountInfo = labeledTotal;
    if (amountInfo == null && itemsSum > 0) {
      final cur = _detectCurrency(normalizedText);
      final net = (itemsSum - (discountUgx ?? 0)).clamp(0, itemsSum);
      amountInfo = (net + (taxUgx ?? 0), cur);
    }
    amountInfo ??= _extractFallbackAmount(lines);

    final itemNames = items.map((e) => e.name).join(' ');
    final category = _inferExpenseCategory(
      '$normalizedText $itemNames',
      merchant: merchant,
    );

    // Tag individual items with their own inferred category when mixed items
    // appear on a single receipt (e.g. Milk + Soap + Bulbs at a supermarket).
    if (items.isNotEmpty) {
      items = [
        for (final item in items)
          item.copyWith(
            category: _inferExpenseCategory(item.name) ?? '',
          ),
      ];
    }

    final looksHandwritten = _detectHandwrittenSignals(
      rawText: cleaned,
      noiseRepairs: noiseRepairs,
    );

    final target = _classifyTarget(normalizedText, items: items);
    final eventKind = _inferEventKind(normalizedText, target: target);

    final description = _buildDescription(
      merchant: merchant,
      items: items,
      category: category,
      ref: ref,
    );

    return OcrScanResult(
      rawText: cleaned,
      amountUgx: amountInfo?.$1,
      subtotalUgx: subtotalUgx,
      discountUgx: discountUgx,
      taxUgx: taxUgx,
      currency: amountInfo?.$2 ?? _detectCurrency(normalizedText),
      merchant: merchant,
      description: description,
      date: date,
      expiryDate: expiry,
      category: category,
      paymentMethod: payment,
      referenceNumber: ref,
      items: items,
      suggestedTarget: target,
      suggestedEventKind: eventKind,
      looksHandwritten: looksHandwritten,
    );
  }

  static OcrScanResult parseDocument(String rawText) {
    final cleaned = rawText.trim();
    if (cleaned.isEmpty) {
      return const OcrScanResult(
        rawText: '',
        suggestedTarget: OcrTargetKind.document,
      );
    }
    final rawLines = cleaned
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final lines = rawLines.map((l) => _repairLineNumericNoise(l).$1).toList();
    final normalizedText = lines.join('\n');

    final docCategory = _inferDocumentCategory(normalizedText);
    final ref = _extractReceiptNumber(lines);
    final expiry = _extractExpiryDate(lines);
    final date = _extractFirstDate(lines);
    final amountInfo =
        _extractLabeledTotal(lines) ?? _extractFallbackAmount(lines);
    final title = _extractDocumentTitle(lines, docCategory, ref);

    return OcrScanResult(
      rawText: cleaned,
      amountUgx: amountInfo?.$1,
      currency: amountInfo?.$2 ?? _detectCurrency(normalizedText),
      date: date,
      expiryDate: expiry,
      documentTitle: title,
      documentCategory: docCategory,
      referenceNumber: ref,
      suggestedTarget: OcrTargetKind.document,
    );
  }

  /// Repairs common OCR digit-letter confusions inside numeric/money tokens
  /// (e.g. `50,OOO` -> `50,000`, `l2,500` -> `12,500`, `15,000/=` -> `15,000`).
  /// Never modifies regular English words or measurement suffixes like `2kg`/`5L`.
  static (String, int) _repairLineNumericNoise(String line) {
    var repairs = 0;
    // Preserve horizontal spacing while inspecting individual whitespace-delimited tokens.
    final result = line.replaceAllMapped(RegExp(r'\S+'), (match) {
      final token = match.group(0)!;
      // Preserve explicit currency prefixes/suffixes attached with punctuation
      final stripped = token.replaceAll(RegExp(r'(?:/=|/-)+$'), '');
      if (stripped.isEmpty) return token;

      // Only consider tokens that look like corrupted numbers:
      // Must contain at least one digit OR a comma/shilling mark, and ONLY
      // characters from digits + confusable glyphs (O,o,I,l,|,S,B,Z) + , .
      final hasDigit = RegExp(r'\d').hasMatch(stripped);
      final hasMoneyComma = RegExp(r'[0-9OoIl|SBZ]{1,3},[0-9OoIl|SBZ]{3}').hasMatch(stripped);
      final hasShillingMark = token.endsWith('/=') || token.endsWith('/-');
      if (!hasDigit && !hasMoneyComma && !hasShillingMark) {
        return token;
      }

      // Skip dates like 14/12/2026 or alphanumeric IDs with hyphens/slashes
      if (stripped.contains('-') || stripped.contains('/')) {
        return token;
      }

      // Skip valid quantity+unit tokens like 2kg, 5L, 500g, 2x, 3pcs
      if (RegExp(r'^\d+(?:\.\d+)?(?:kg|kgs|g|gm|l|lt|ltr|ml|pcs|pc|x|×|bags?|box|pk|pkt|hrs?|days?)$',
              caseSensitive: false)
          .hasMatch(stripped)) {
        return token;
      }

      // Must contain only digits, separators, and OCR-confusable letters, AND
      // at least one confusable letter to bother repairing.
      if (!RegExp(r'^[0-9OoIl|SBZ,.]+$').hasMatch(stripped)) {
        return token;
      }
      if (!RegExp(r'[OoIl|SBZ]').hasMatch(stripped)) {
        return token;
      }

      // Require either a money comma pattern, shilling mark, or >= 50% real digits
      // so short words like "OIL" or "BOB" are never touched.
      final digitCount = RegExp(r'\d').allMatches(stripped).length;
      final letterCount = RegExp(r'[A-Za-z|]').allMatches(stripped).length;
      if (!hasMoneyComma && !hasShillingMark && digitCount < letterCount) {
        return token;
      }

      final fixed = stripped
          .replaceAll('O', '0')
          .replaceAll('o', '0')
          .replaceAll('I', '1')
          .replaceAll('l', '1')
          .replaceAll('|', '1')
          .replaceAll('S', '5')
          .replaceAll('B', '8')
          .replaceAll('Z', '2');
      if (fixed != stripped) {
        repairs++;
        final suffix = token.substring(stripped.length);
        return '$fixed$suffix';
      }
      return token;
    });
    return (result, repairs);
  }

  static bool _detectHandwrittenSignals({
    required String rawText,
    required int noiseRepairs,
  }) {
    if (noiseRepairs >= 1) return true;
    final lower = rawText.toLowerCase();
    if (rawText.contains('/=') || rawText.contains('/-')) return true;
    if (RegExp(r'\b(?:m\/s|cash\s+sale|rcpt|rct|received\s+from|paid\s+to)\b')
        .hasMatch(lower)) {
      return true;
    }
    if (RegExp(r'\d+\s*@\s*\d').hasMatch(rawText)) return true;
    return false;
  }

  static String? _extractMerchant(List<String> lines) {
    // Pass 1: Explicit handwritten payee / vendor labels (e.g. "Paid to: ..." or "From: ...")
    for (final line in lines.take(10)) {
      final m = RegExp(
        r'^(?:paid\s+to|vendor|supplier|shop|merchant|store|from)\s*[:\-]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(line);
      if (m != null) {
        final candidate = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (candidate.length >= 3 &&
            candidate.length <= 60 &&
            RegExp(r'[A-Za-z]{3,}').hasMatch(candidate)) {
          return candidate;
        }
      }
    }

    // Pass 2: Prominent top header line (skipping receipt titles, dates, receipt numbers, TIN, tel)
    for (final line in lines.take(8)) {
      final compact = line.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (compact.length < 3 || compact.length > 60) continue;
      if (_boilerplateLine.hasMatch(compact)) continue;
      if (_tableHeaderRegex.hasMatch(compact)) continue;
      if (_nonItemLineRegex.hasMatch(compact)) continue;
      // Don't mistake an item line ("Bread & Milk  25,500" or "2kg Sugar @ 4,500") for a merchant
      if (RegExp(r'\s{2,}\d[\d,]*(?:/=|/-)?$').hasMatch(line)) continue;
      if (RegExp(r'(?:@|×|\bx\b)\s*\d').hasMatch(compact.toLowerCase())) {
        continue;
      }
      if (RegExp(r'\d{1,3}(?:,\d{3})+(?:/=|/-)?$').hasMatch(compact)) continue;

      final letters = RegExp(r'[A-Za-z]').allMatches(compact).length;
      if (letters < 3 || letters < compact.length * 0.45) continue;
      return compact;
    }
    return null;
  }

  static String? _extractReceiptNumber(List<String> lines) {
    bool isRejectedValue(String val, String fullLine) {
      final v = val.trim();
      if (v.length < 3 || v.length > 26) return true;
      final lowerLine = fullLine.toLowerCase();
      // Reject phone numbers, TIN numbers, and P.O. Box
      if (lowerLine.contains('tel') ||
          lowerLine.contains('phone') ||
          lowerLine.contains('mobile') ||
          lowerLine.contains('tin') ||
          lowerLine.contains('p.o') ||
          lowerLine.contains('box')) {
        if (!lowerLine.contains('receipt') &&
            !lowerLine.contains('rcpt') &&
            !lowerLine.contains('inv') &&
            !lowerLine.contains('fdn')) {
          return true;
        }
      }
      // Reject pure dates like 14/12/2026 or 2026-12-14
      if (RegExp(r'^\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}$').hasMatch(v) ||
          RegExp(r'^(19|20)\d{2}[-/.]\d{1,2}[-/.]\d{1,2}$').hasMatch(v)) {
        return true;
      }
      // Reject standalone 4-digit years like 2026
      if (RegExp(r'^(19|20)\d{2}$').hasMatch(v)) return true;
      // Reject Ugandan phone numbers (07xxxxxxxx / 2567xxxxxxxx)
      if (RegExp(r'^(?:07\d{8}|2567\d{8})$').hasMatch(v)) return true;
      return false;
    }

    // Pass 1: Specific labeled patterns on a single line (or across a spatial row)
    for (final pattern in _receiptNumberPatterns) {
      for (var i = 0; i < lines.length; i++) {
        // Standalone "No." only accepted in top 12 lines (receipt header area)
        if (pattern == _receiptNumberPatterns.last && i > 12) continue;
        final line = lines[i];
        for (final m in pattern.allMatches(line)) {
          final val = m.group(1)?.trim();
          if (val != null && !isRejectedValue(val, line)) {
            return val;
          }
        }
      }
    }

    // Pass 2: Split-line receipt number ("Receipt No:" on line i, "004821" on line i+1)
    for (var i = 0; i < lines.length - 1; i++) {
      if (!_receiptNumberLabelOnly.hasMatch(lines[i])) continue;
      final next = lines[i + 1].trim();
      final m = RegExp(r'^((?=[A-Z0-9\-\/]*\d)[A-Z0-9][A-Z0-9\-\/]{2,24})$',
              caseSensitive: false)
          .firstMatch(next);
      if (m != null && !isRejectedValue(m.group(1)!, '${lines[i]} $next')) {
        return m.group(1)!.trim();
      }
    }
    return null;
  }

  static int? _extractDiscount(List<String> lines) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      if (!_discountLineRegex.hasMatch(line)) continue;
      final withoutPct = line.replaceAll(RegExp(r'\b\d{1,2}(?:\.\d+)?\s*%'), '');
      final candidate = (i + 1 < lines.length &&
              !_currencyNumberRegex.hasMatch(withoutPct))
          ? '$withoutPct ${lines[i + 1]}'
          : withoutPct;
      final parsed = _lastMoneyInLine(candidate);
      if (parsed != null && parsed.$1 >= 50 && parsed.$1 <= 500000000) {
        return parsed.$1;
      }
    }
    return null;
  }

  static int? _extractTax(List<String> lines) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      final lower = line.toLowerCase();
      if (lower.contains('tax invoice') ||
          lower.contains('tin') ||
          lower.contains('vat reg') ||
          lower.contains('vat no') ||
          lower.contains('vatable') ||
          lower.contains('taxable') ||
          lower.contains('before tax') ||
          lower.contains('incl') ||
          lower.contains('total')) {
        continue;
      }
      if (!_taxLineRegex.hasMatch(line)) continue;
      // Strip percentage like "18%" before extracting amount so 18 isn't parsed as amount
      final withoutPct = line.replaceAll(RegExp(r'\b\d{1,2}(?:\.\d+)?\s*%'), '');
      final candidate = (i + 1 < lines.length &&
              !_currencyNumberRegex.hasMatch(withoutPct))
          ? '$withoutPct ${lines[i + 1]}'
          : withoutPct;
      final parsed = _lastMoneyInLine(candidate);
      if (parsed != null && parsed.$1 >= 50 && parsed.$1 <= 500000000) {
        return parsed.$1;
      }
    }
    return null;
  }

  static int? _extractSubtotal(List<String> lines) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      if (!_subtotalLineRegex.hasMatch(line)) continue;
      final candidate =
          (i + 1 < lines.length && !_currencyNumberRegex.hasMatch(line))
              ? '$line ${lines[i + 1]}'
              : line;
      final parsed = _lastMoneyInLine(candidate);
      if (parsed != null && parsed.$1 > 0 && parsed.$1 <= 5000000000) {
        return parsed.$1;
      }
    }
    return null;
  }

  static (int, String)? _extractLabeledTotal(List<String> lines) {
    int? bestLabeled;
    String bestCurrency = 'UGX';
    int bestPriority = -1;

    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      if (!_totalLineRegex.hasMatch(line)) continue;
      final lower = line.toLowerCase();
      if (lower.contains('change') ||
          lower.contains('qty total') ||
          lower.contains('items total') ||
          (lower.contains('vat') && !lower.contains('total')) ||
          (lower.contains('tax') && !lower.contains('total'))) {
        continue;
      }
      final priority = lower.contains('grand') ||
              lower.contains('payable') ||
              lower.contains('amount due') ||
              lower.contains('total due') ||
              lower.contains('final total') ||
              lower.contains('total paid') ||
              lower.contains('amount paid')
          ? 3
          : lower.contains('sub')
              ? 1
              : 2;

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
    return bestLabeled == null ? null : (bestLabeled, bestCurrency);
  }

  static (int, String)? _extractFallbackAmount(List<String> lines) {
    // Explicit currency-tagged amounts anywhere in text.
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

    // Largest plausible standalone money number (ignoring phone/TIN/years/receipt IDs)
    int? fallbackMax;
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.contains('tel') ||
          lower.contains('phone') ||
          lower.contains('tin') ||
          lower.contains('fdn') ||
          lower.contains('receipt') ||
          lower.contains('rcpt') ||
          lower.contains('invoice') ||
          lower.contains('serial') ||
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

  /// Extracts all purchased line items from printed, tabular, two-line thermal,
  /// and handwritten receipts.
  static List<ExpenseLineItem> _extractLineItems(
    List<String> lines, {
    String? merchant,
    int? knownGrandTotal,
  }) {
    final items = <ExpenseLineItem>[];
    final merchantLower = merchant?.toLowerCase();
    final consumed = <int>{};

    // Pass 1: Two-line thermal supermarket format:
    //   Line i:   "FRESH DAIRY MILK 1L"
    //   Line i+1: "2 x 4,500   9,000"  or  "2.5 kg @ 12,000  30,000"
    final qtyExprOnlyRegex = RegExp(
      r'^(\d+(?:\.\d+)?)\s*([A-Za-z]{1,8})?\s*[xX×*@]\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?(?:\s*[=:]?\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?)?$',
    );

    for (var i = 0; i < lines.length; i++) {
      if (consumed.contains(i)) continue;
      final line = lines[i];

      // Check two-line thermal pair first
      if (i + 1 < lines.length &&
          !consumed.contains(i + 1) &&
          !_isNonItemLine(line, merchantLower) &&
          !_hasTrailingMoney(line)) {
        final nextMatch = qtyExprOnlyRegex.firstMatch(lines[i + 1].trim());
        if (nextMatch != null) {
          final cleanName = _cleanItemName(line);
          final qty = double.tryParse(nextMatch.group(1)!);
          final rawUnit = nextMatch.group(2);
          final unitPrice = _parseNumericToken(nextMatch.group(3)!);
          final explicitTotal = nextMatch.group(4) != null
              ? _parseNumericToken(nextMatch.group(4)!)
              : null;
          if (cleanName != null &&
              qty != null &&
              qty > 0 &&
              unitPrice != null &&
              unitPrice > 0) {
            final resolvedUnitCost = (explicitTotal != null &&
                    explicitTotal > 0 &&
                    ((qty * unitPrice).round() - explicitTotal).abs() <=
                        math.max(50, explicitTotal * 0.03))
                ? unitPrice
                : unitPrice;
            items.add(ExpenseLineItem(
              name: cleanName,
              quantity: qty,
              unit: _normalizeUnit(rawUnit),
              unitCostUgx: resolvedUnitCost,
            ));
            consumed.add(i);
            consumed.add(i + 1);
            continue;
          }
        }
      }

      if (_isNonItemLine(line, merchantLower)) continue;

      final parsed = _parseSingleItemLine(line, knownGrandTotal: knownGrandTotal);
      if (parsed != null) {
        items.add(parsed);
        consumed.add(i);
      }
    }

    return items;
  }

  static bool _isNonItemLine(String line, String? merchantLower) {
    final trimmed = line.trim();
    if (trimmed.length < 3) return true;
    final lower = trimmed.toLowerCase();
    if (merchantLower != null && lower == merchantLower) return true;
    if (_tableHeaderRegex.hasMatch(trimmed)) return true;
    if (_boilerplateLine.hasMatch(trimmed)) return true;
    if (_nonItemLineRegex.hasMatch(trimmed)) return true;
    // Pure date line
    if (_parseDateInString(trimmed) != null &&
        trimmed.replaceAll(RegExp(r'[\d\s/\-.,:]+'), '').length <= 5) {
      return true;
    }
    return false;
  }

  static bool _hasTrailingMoney(String line) {
    return RegExp(
      r'(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)?\s*\d[\d,]*(?:\.\d{1,2})?(?:/=|/-)?$',
      caseSensitive: false,
    ).hasMatch(line.trim());
  }

  static ExpenseLineItem? _parseSingleItemLine(
    String rawLine, {
    int? knownGrandTotal,
  }) {
    // Strip optional leading row index like "1. ", "2) ", "#3 "
    var line = rawLine.replaceFirst(RegExp(r'^(?:#?\d{1,2}[.)]\s+)'), '').trim();
    if (line.isEmpty) return null;

    // Pattern A: Leading Qty [Unit] + Name + @/x + UnitPrice [= Total]
    // e.g. "2kg Sugar @ 4,500 = 9,000" or "5 bags Cement x 34,000 170,000"
    final leadingQtyOp = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(pcs?|pieces?|kgs?|kilos?|g|gm|gms|l|lt|ltrs?|litres?|liters?|packs?|pkts?|pk|box(?:es)?|ctns?|cartons?|bags?|sacks?|hrs?|hours?|days?|trips?|months?|units?|btls?|bottles?|trays?|rolls?|loaves?|bars?|tins?)?\s+(.+?)\s+[xX×*@]\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?(?:\s*[=:\-]?\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (leadingQtyOp != null) {
      final qty = double.tryParse(leadingQtyOp.group(1)!);
      final rawUnit = leadingQtyOp.group(2);
      final name = _cleanItemName(leadingQtyOp.group(3)!);
      final unitPrice = _parseNumericToken(leadingQtyOp.group(4)!);
      if (qty != null &&
          qty > 0 &&
          qty <= 10000 &&
          name != null &&
          unitPrice != null &&
          unitPrice > 0) {
        return ExpenseLineItem(
          name: name,
          quantity: qty,
          unit: _normalizeUnit(rawUnit),
          unitCostUgx: unitPrice,
        );
      }
    }

    // Pattern B: Name + Qty [Unit] + x/×/*/@ + UnitPrice [= Total]
    // e.g. "Sugar 2 kg @ 4,500 9,000", "Soda 3 x 2,000 = 6,000", "Cement 5 bags x 34,000 170,000"
    final inlineQtyOp = RegExp(
      r'^(.+?)\s+(\d+(?:\.\d+)?)\s*(pcs?|pieces?|kgs?|kilos?|g|gm|gms|l|lt|ltrs?|litres?|liters?|packs?|pkts?|pk|box(?:es)?|ctns?|cartons?|bags?|sacks?|hrs?|hours?|days?|trips?|months?|units?|btls?|bottles?|trays?|rolls?|loaves?|bars?|tins?)?\s*[xX×*@]\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?(?:\s*[=:\-]?\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (inlineQtyOp != null) {
      final name = _cleanItemName(inlineQtyOp.group(1)!);
      final qty = double.tryParse(inlineQtyOp.group(2)!);
      final rawUnit = inlineQtyOp.group(3);
      final unitPrice = _parseNumericToken(inlineQtyOp.group(4)!);
      if (name != null &&
          qty != null &&
          qty > 0 &&
          qty <= 10000 &&
          unitPrice != null &&
          unitPrice > 0) {
        return ExpenseLineItem(
          name: name,
          quantity: qty,
          unit: _normalizeUnit(rawUnit),
          unitCostUgx: unitPrice,
        );
      }
    }

    // Pattern C: Tabular 3-numeric columns:
    //   "Cooking Oil 2L   2   25,000   50,000"
    //   "Cement   5 bags   34,000   170,000"
    final tabularNameFirst = RegExp(
      r'^(.+?)\s+(\d+(?:\.\d+)?)\s*(pcs?|pieces?|kgs?|kilos?|g|gm|gms|l|lt|ltrs?|litres?|liters?|packs?|pkts?|pk|box(?:es)?|ctns?|cartons?|bags?|sacks?|hrs?|hours?|days?|trips?|months?|units?)?\s+(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?\s+(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (tabularNameFirst != null) {
      final name = _cleanItemName(tabularNameFirst.group(1)!);
      final qty = double.tryParse(tabularNameFirst.group(2)!);
      final rawUnit = tabularNameFirst.group(3);
      final rate = _parseNumericToken(tabularNameFirst.group(4)!);
      final total = _parseNumericToken(tabularNameFirst.group(5)!);
      if (name != null &&
          qty != null &&
          qty > 0 &&
          qty <= 10000 &&
          rate != null &&
          rate >= 50 &&
          total != null &&
          total >= 50) {
        final expected = (qty * rate).round();
        if ((expected - total).abs() <= math.max(50, total * 0.03)) {
          return ExpenseLineItem(
            name: name,
            quantity: qty,
            unit: _normalizeUnit(rawUnit),
            unitCostUgx: rate,
          );
        }
      }
    }

    // Pattern D: Handwritten invoice book row (Qty first, then Name, then Rate & Total):
    //   "5 bags   Cement Tororo   34,000   170,000"
    //   "2   Cooking Oil 2L   25,000   50,000"
    final qtyFirstTabular = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(pcs?|pieces?|kgs?|kilos?|g|gm|gms|l|lt|ltrs?|litres?|liters?|packs?|pkts?|pk|box(?:es)?|ctns?|cartons?|bags?|sacks?|hrs?|hours?|days?|trips?|months?|units?)?\s+(.+?)\s+(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?\s+(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d[\d,]*(?:\.\d{1,2})?)(?:/=|/-)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (qtyFirstTabular != null) {
      final qty = double.tryParse(qtyFirstTabular.group(1)!);
      final rawUnit = qtyFirstTabular.group(2);
      final name = _cleanItemName(qtyFirstTabular.group(3)!);
      final rate = _parseNumericToken(qtyFirstTabular.group(4)!);
      final total = _parseNumericToken(qtyFirstTabular.group(5)!);
      if (qty != null &&
          qty > 0 &&
          qty <= 10000 &&
          name != null &&
          rate != null &&
          rate >= 50 &&
          total != null &&
          total >= 50) {
        final expected = (qty * rate).round();
        if ((expected - total).abs() <= math.max(50, total * 0.03)) {
          return ExpenseLineItem(
            name: name,
            quantity: qty,
            unit: _normalizeUnit(rawUnit),
            unitCostUgx: rate,
          );
        }
      }
    }

    // Pattern E: Leading Qty [Unit] + Name + Single Line Total
    //   "3kg Tomatoes   12,000/="  or  "2x Bread   11,000"
    final leadingQtyTotal = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(?:[xX×]\s*)?(pcs?|pieces?|kgs?|kilos?|g|gm|gms|l|lt|ltrs?|litres?|liters?|packs?|pkts?|pk|box(?:es)?|ctns?|cartons?|bags?|sacks?|hrs?|hours?|days?|trips?|months?|units?)?\s+([A-Za-z].+?)\s*(?:[-–—:]|\s{2,}|\s+)\s*(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d{3,9})(?:/=|/-)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (leadingQtyTotal != null) {
      final qty = double.tryParse(leadingQtyTotal.group(1)!);
      final rawUnit = leadingQtyTotal.group(2);
      final name = _cleanItemName(leadingQtyTotal.group(3)!);
      final total = _parseNumericToken(leadingQtyTotal.group(4)!);
      if (qty != null &&
          qty > 0 &&
          qty <= 500 &&
          name != null &&
          total != null &&
          total >= 100 &&
          (knownGrandTotal == null || total <= knownGrandTotal)) {
        final unitCost = (total / qty).round();
        if (unitCost > 0) {
          return ExpenseLineItem(
            name: name,
            quantity: qty,
            unit: _normalizeUnit(rawUnit),
            unitCostUgx: unitCost,
          );
        }
      }
    }

    // Pattern F: Simple "Item Name   Amount" or "Item Name - Amount/="
    //   "Bread & Milk         25,500"
    //   "Boda transport - 8,000/="
    final simpleRow = RegExp(
      r'^([A-Za-z][A-Za-z0-9\s&/(),.\-]+?)(?:\s{2,}|\s*[-–—:=]\s*|\s+(?=(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)?\s*\d{1,3}(?:,\d{3})+))(?:(?:UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\s*)?(\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d{3,9})(?:/=|/-)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (simpleRow != null) {
      final name = _cleanItemName(simpleRow.group(1)!);
      final amount = _parseNumericToken(simpleRow.group(2)!);
      if (name != null &&
          amount != null &&
          amount >= 100 &&
          amount <= 500000000 &&
          (knownGrandTotal == null || amount <= knownGrandTotal)) {
        // Skip bare 4-digit years at the end of a non-item line
        if (RegExp(r'^(19|20)\d{2}$').hasMatch(simpleRow.group(2)!.trim())) {
          return null;
        }
        return ExpenseLineItem(
          name: name,
          quantity: 1,
          unit: 'pcs',
          unitCostUgx: amount,
        );
      }
    }

    return null;
  }

  static String? _cleanItemName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[-–—:=*•·]+$'), '')
        .replaceAll(RegExp(r'^[-–—:=*•·]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2 || cleaned.length > 64) return null;
    final letters = RegExp(r'[A-Za-z]').allMatches(cleaned).length;
    if (letters < 2) return null;
    if (_nonItemLineRegex.hasMatch(cleaned)) return null;
    return cleaned;
  }

  static String _normalizeUnit(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'pcs';
    final u = raw.trim().toLowerCase();
    return switch (u) {
      'pc' || 'pcs' || 'piece' || 'pieces' || 'ea' || 'each' => 'pcs',
      'kg' || 'kgs' || 'kilo' || 'kilos' || 'kilogram' || 'kilograms' => 'kg',
      'g' || 'gm' || 'gms' || 'gram' || 'grams' => 'g',
      'l' || 'lt' || 'ltr' || 'ltrs' || 'litre' || 'litres' || 'liter' || 'liters' =>
        'L',
      'pk' ||
      'pkt' ||
      'pkts' ||
      'pack' ||
      'packs' ||
      'packet' ||
      'packets' ||
      'tray' ||
      'trays' ||
      'btl' ||
      'btls' ||
      'bottle' ||
      'bottles' ||
      'roll' ||
      'rolls' ||
      'loaf' ||
      'loaves' ||
      'bar' ||
      'bars' ||
      'tin' ||
      'tins' =>
        'pack',
      'box' || 'boxes' || 'ctn' || 'ctns' || 'carton' || 'cartons' => 'box',
      'bag' || 'bags' || 'sack' || 'sacks' => 'bag',
      'hr' || 'hrs' || 'hour' || 'hours' => 'hrs',
      'day' || 'days' => 'days',
      'trip' || 'trips' => 'trip',
      'month' || 'months' => 'month',
      'unit' || 'units' => 'unit',
      _ => 'pcs',
    };
  }

  static String? _buildDescription({
    required String? merchant,
    required List<ExpenseLineItem> items,
    required String? category,
    required String? ref,
  }) {
    if (items.length >= 2) {
      if (merchant != null) return '$merchant (${items.length} items)';
      return '${items.first.name} + ${items.length - 1} more';
    }
    if (items.length == 1) {
      if (merchant != null) return '${items.first.name} — $merchant';
      return items.first.name;
    }
    if (merchant != null) {
      return category != null ? '$merchant ($category)' : merchant;
    }
    if (ref != null) return 'Receipt $ref';
    return null;
  }

  static OcrTargetKind _classifyTarget(
    String text, {
    required List<ExpenseLineItem> items,
  }) {
    final l = text.toLowerCase();
    // Strong document signals (when no retail line items are present)
    if (items.isEmpty &&
        RegExp(r'certificate\s+of\s+title|land\s+title|insurance\s+policy|motor\s+comprehensive|'
                r'tax\s+clearance|tin\s+certificate|driving\s+permit|passport|national\s+id|'
                r'last\s+will|power\s+of\s+attorney|trust\s+deed|share\s+certificate')
            .hasMatch(l)) {
      return OcrTargetKind.document;
    }
    // Strong income receipt signals (rent collected, dividend, interest credited)
    if (RegExp(r'rent\s+receipt|rental\s+income|received\s+from.+rent|dividend\s+voucher|'
            r'dividend\s+paid|interest\s+credited|salary\s+advice|payslip')
        .hasMatch(l)) {
      return OcrTargetKind.income;
    }
    // Portfolio / bank transfer / SACCO deposit slip signals
    if (items.isEmpty &&
        RegExp(r'deposit\s+slip|sacco\s+deposit|savings\s+contribution|treasury\s+(?:bill|bond)|'
                r'unit\s+trust\s+purchase|loan\s+repayment|wire\s+transfer|rtgs\s+confirmation')
            .hasMatch(l)) {
      return OcrTargetKind.transaction;
    }
    return OcrTargetKind.expense;
  }

  static EventKind _inferEventKind(
    String text, {
    required OcrTargetKind target,
  }) {
    final l = text.toLowerCase();
    if (RegExp(r'\brent\b|\brental\b|\btenant\b').hasMatch(l)) {
      return EventKind.rent;
    }
    if (RegExp(r'\bdividend\b').hasMatch(l)) return EventKind.dividend;
    if (RegExp(r'\binterest\s+credited\b|\binterest\s+earned\b').hasMatch(l)) {
      return EventKind.interest;
    }
    if (RegExp(r'\bura\b|\bincome\s+tax\b|\bstamp\s+duty\b|\btax\s+payment\b')
        .hasMatch(l)) {
      return EventKind.tax;
    }
    if (RegExp(r'\bbank\s+charge\b|\bbrokerage\s+fee\b|\bcommission\b')
        .hasMatch(l)) {
      return EventKind.fee;
    }
    if (RegExp(r'\bdeposit\s+slip\b|\bcontribution\b|\bsacco\s+deposit\b')
        .hasMatch(l)) {
      return EventKind.contribution;
    }
    if (RegExp(r'\bwithdrawal\b|\bcash\s+out\b').hasMatch(l)) {
      return EventKind.withdrawal;
    }
    if (RegExp(r'\brtgs\b|\beft\b|\bwire\s+transfer\b|\bbank\s+transfer\b')
        .hasMatch(l)) {
      return EventKind.transfer;
    }
    if (target == OcrTargetKind.income) return EventKind.contribution;
    return EventKind.expense;
  }

  static String _detectCurrency(String text) {
    final m = RegExp(r'\b(UGX|USH|SHS|USD|EUR|GBP|KES|TZS|RWF)\b',
            caseSensitive: false)
        .firstMatch(text);
    if (m == null) return 'UGX';
    return _normalizeCurrency(m.group(1)!.toUpperCase());
  }

  static (int, String)? _largestAmountInLine(String line) {
    int? maxVal;
    String cur = 'UGX';
    for (final m in _currencyNumberRegex.allMatches(line)) {
      final raw = m.group(2);
      if (raw == null) continue;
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

  static (int, String)? _lastMoneyInLine(String line) {
    (int, String)? last;
    for (final m in _currencyNumberRegex.allMatches(line)) {
      final raw = m.group(2);
      if (raw == null) continue;
      if (RegExp(r'^(19|20)\d{2}$').hasMatch(raw.trim()) &&
          m.group(1) == null &&
          m.group(3) == null) {
        continue;
      }
      final val = _parseNumericToken(raw);
      if (val != null && val > 0 && val <= 5000000000) {
        final rawCur = (m.group(1) ?? m.group(3))?.toUpperCase();
        last = (val, rawCur == null ? 'UGX' : _normalizeCurrency(rawCur));
      }
    }
    return last;
  }

  static int? _parseNumericToken(String token) {
    final normalized = token
        .replaceAll(RegExp(r'(?:/=|/-)+$'), '')
        .replaceAll(RegExp(r'[,\s]'), '');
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
    final dmy =
        RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](20\d{2}|19\d{2}|\d{2})\b')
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

  static String? _inferPaymentMethod(String text) {
    final l = text.toLowerCase();
    if (l.contains('mobile money') ||
        l.contains('momo') ||
        (l.contains('mtn') && (l.contains('pay') || l.contains('money'))) ||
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
    final rules = <String, RegExp>{
      'Food & groceries': RegExp(
        r'\b(?:supermarket|shoprite|carrefour|capital\s+shoppers|quality\s+supermarket|'
        r'grocer(?:y|ies)?|bakery|cafe|coffee|java\s+house|restaurant|kfc|pizza|food|'
        r'milk|bread|rice|meat|sugar|tomato(?:es)?|onion(?:s)?|matooke|posho|flour|'
        r'cooking\s+oil|eggs|chicken|fish|soda|juice|fruit|vegetables?)\b',
      ),
      'Transport': RegExp(
        r'\b(?:shell|totalenergies|total\s+(?:uganda|station|service|fuel)|stabex|rubis|'
        r'fuel|petrol|diesel|uber|bolt|safeboda|boda|parking|garage|tyre|'
        r'service\s+station|transport|taxi|bus\s+fare)\b',
      ),
      'Housing & utilities': RegExp(
        r'\b(?:umeme|uedcl|nwsc|water\s+bill|electricity|yaka|rent|hardware|plumber|'
        r'maintenance|estate|solar|cooking\s+gas|cement|nails|paint|timber|'
        r'iron\s+sheets?|pipes?|bulbs?|wire|padlock)\b',
      ),
      'Healthcare': RegExp(
        r'\b(?:hospital|clinic|pharmacy|chemist|medical|doctor|dental|lab\s+test|'
        r'medicine|drug|health|paracetamol|panadol|syrup|tablets?|consultation)\b',
      ),
      'Education': RegExp(
        r'\b(?:school|tuition|university|college|academy|bookshop|stationery|'
        r'school\s+fees|exercise\s+books?|textbooks?|uniform|ream)\b',
      ),
      'Communications & airtime': RegExp(
        r'\b(?:airtime|data\s+bundle|internet|fiber|wifi|roke|liquid\s+telecom|telecom)\b',
      ),
      'Travel': RegExp(
        r'\b(?:airline|flight|hotel|lodge|resort|airport|booking|travel)\b',
      ),
      'Taxes & fees': RegExp(
        r'\b(?:ura|stamp\s+duty|levy|kcca|license|permit|withholding\s+tax|income\s+tax)\b',
      ),
      'Personal care': RegExp(
        r'\b(?:soap|lotion|toothpaste|tissue|shampoo|salon|barber|cosmetic)\b',
      ),
      'Clothing': RegExp(
        r'\b(?:boutique|clothes|shoes|tailor|fashion|apparel|shirt|trouser|dress)\b',
      ),
      'Entertainment': RegExp(
        r'\b(?:cinema|movie|concert|netflix|spotify|club|gym)\b',
      ),
    };

    String? bestCategory;
    var bestScore = 0;
    for (final entry in rules.entries) {
      final score = entry.value.allMatches(l).length;
      if (score > bestScore) {
        bestScore = score;
        bestCategory = entry.key;
      }
    }
    return bestCategory;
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
