import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Standardized LonyoGang Heritage brand palette, semantic tokens, typography,
/// spacing, and Material 3 theme. All presentation code should reference tokens
/// from [LG] rather than hardcoding hex values or ad-hoc [Colors].
class LG {
  LG._();

  // ── Brand Core (Theme 1 — Granary Navy, Heritage Gold & Institutional Sage)
  static const navy = Color(0xFF102D3F);
  static const navyDark = Color(0xFF0C2738);
  static const gold = Color(0xFFB58A3A);
  static const goldDeep = Color(0xFF8F6A26); // AA accessible gold text on light
  static const goldLight = Color(0xFFD8B064); // AAA warm gold on dark navy
  static const sage = Color(0xFF62816B);

  // ── Surfaces & Borders (Calm Stone-Mist Canvas + Elevated Pure White) ────
  static const canvas = Color(0xFFF4F6F5);
  static const white = Color(0xFFFFFFFF);
  static const surfaceSubtle = Color(0xFFEEF2F0);
  static const line = Color(0xFFE7ECE9);
  static const lineStrong = Color(0xFFD2DBD6);
  static const navySoft = Color(0xFFEBF0F3);

  // Soft institutional brand tints (subtle 6–8% washes, WCAG AA+ compliant).
  static const sageSoft = Color(0xFFEDF3EF);
  static const sageLine = Color(0xFFCDE0D3);
  static const goldSoft = Color(0xFFF8F3E8);
  static const goldLine = Color(0xFFE6D6B5);
  static const negativeSoft = Color(0xFFFAF0EF);

  // ── Ink & Contrast Hierarchy (WCAG AA+) ───────────────────────────────────
  static const ink = navy;
  static const muted = Color(0xFF5A6B74);
  static const subtle = Color(0xFF83929A);
  static const onDark = Color(0xFFFFFFFF);
  static const onDarkMuted = Color(0xFFB8C7CE);
  static const onDarkLine = Color(0xFF234256);

  // ── Semantic Status & Chart Sequence ──────────────────────────────────────
  static const positive = Color(0xFF2E6F4E);
  static const negative = Color(0xFFAB4E46);
  static const warning = Color(0xFF946B1E);
  static const chartPalette = <Color>[
    navy,
    sage,
    gold,
    Color(0xFF7D929C),
  ];

  // ── Geometry & Typography Helpers ─────────────────────────────────────────
  static const uiFont = 'Inter';
  static const displayFont = 'Manrope';
  static const r = 0.0;
  static const rHero = 0.0;
  static const rControl = 0.0;
  static const rTag = 0.0;
  static const hPad = 20.0;
  static const tabular = <FontFeature>[FontFeature.tabularFigures()];

  /// Gentle ambient elevation shadow for calm borderless white surfaces.
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0A102D3F),
      blurRadius: 18,
      offset: Offset(0, 6),
    ),
    BoxShadow(
      color: Color(0x05102D3F),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];

  /// Deep executive navy hero panel decoration with soft gradient & shadow.
  static BoxDecoration get heroDecoration => const BoxDecoration(
        borderRadius: BorderRadius.zero,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF102D3F), Color(0xFF173D54)],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x1C102D3F),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      );

  /// Balanced hero currency style (Manrope Bold + tabular figures).
  static TextStyle financialHero({Color color = onDark, double size = 32}) =>
      TextStyle(
        fontFamily: displayFont,
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.6,
        color: color,
        fontFeatures: tabular,
      );

  /// Secondary stat figure style (Manrope Bold + tabular figures).
  static TextStyle financialStat({Color color = ink, double size = 19}) =>
      TextStyle(
        fontFamily: displayFont,
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: -0.3,
        color: color,
        fontFeatures: tabular,
      );

  /// Ledger / list row monetary amount (Inter SemiBold + tabular figures).
  static TextStyle financialCell({Color color = ink, double size = 14.5}) =>
      TextStyle(
        fontFamily: uiFont,
        fontSize: size,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.1,
        color: color,
        fontFeatures: tabular,
      );

  /// Tracked uppercase eyebrow label for hero and statement cards.
  static TextStyle eyebrow({Color color = muted}) => TextStyle(
        fontFamily: uiFont,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        height: 1.25,
        letterSpacing: 0.9,
        color: color,
      );

  static ThemeData get theme {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: uiFont,
    );
    const scheme = ColorScheme.light(
      primary: navy,
      onPrimary: white,
      primaryContainer: surfaceSubtle,
      onPrimaryContainer: navy,
      secondary: sage,
      onSecondary: white,
      secondaryContainer: surfaceSubtle,
      onSecondaryContainer: navy,
      tertiary: gold,
      onTertiary: white,
      surface: white,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerLowest: white,
      surfaceContainerLow: canvas,
      surfaceContainer: surfaceSubtle,
      surfaceContainerHigh: surfaceSubtle,
      surfaceContainerHighest: line,
      outline: lineStrong,
      outlineVariant: line,
      error: negative,
      onError: white,
    );

    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      colorScheme: scheme,
      textTheme: base.textTheme
          .apply(fontFamily: uiFont, bodyColor: ink, displayColor: ink)
          .copyWith(
            displaySmall: const TextStyle(
              fontFamily: displayFont,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 1.16,
              letterSpacing: -0.5,
              color: ink,
            ),
            headlineMedium: const TextStyle(
              fontFamily: displayFont,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              height: 1.22,
              letterSpacing: -0.4,
              color: ink,
            ),
            headlineSmall: const TextStyle(
              fontFamily: displayFont,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.26,
              letterSpacing: -0.25,
              color: ink,
            ),
            titleLarge: const TextStyle(
              fontFamily: displayFont,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.28,
              letterSpacing: -0.2,
              color: ink,
            ),
            titleMedium: const TextStyle(
              fontFamily: displayFont,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.34,
              letterSpacing: -0.1,
              color: ink,
            ),
            titleSmall: const TextStyle(
              fontFamily: uiFont,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              height: 1.38,
              color: ink,
            ),
            bodyLarge: const TextStyle(
              fontFamily: uiFont,
              fontSize: 15.5,
              fontWeight: FontWeight.w400,
              color: ink,
              height: 1.5,
            ),
            bodyMedium: const TextStyle(
              fontFamily: uiFont,
              fontSize: 14.5,
              fontWeight: FontWeight.w400,
              color: ink,
              height: 1.48,
            ),
            bodySmall: const TextStyle(
              fontFamily: uiFont,
              fontSize: 13,
              fontWeight: FontWeight.w400,
              color: muted,
              height: 1.45,
            ),
            labelLarge: const TextStyle(
              fontFamily: uiFont,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              height: 1.35,
              color: ink,
            ),
            labelMedium: const TextStyle(
              fontFamily: uiFont,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              height: 1.3,
              letterSpacing: 0.2,
              color: muted,
            ),
            labelSmall: const TextStyle(
              fontFamily: uiFont,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.25,
              letterSpacing: 0.6,
              color: muted,
            ),
          ),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: white,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        titleTextStyle: TextStyle(
          fontFamily: displayFont,
          fontSize: 17.5,
          fontWeight: FontWeight.w700,
          color: ink,
          letterSpacing: -0.2,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 66,
        indicatorColor: canvas,
        indicatorShape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? gold : muted,
            size: 22,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: uiFont,
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? navy : muted,
          );
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: navy,
        foregroundColor: white,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
      cardTheme: const CardThemeData(
        color: white,
        shadowColor: Color(0x0D102D3F),
        elevation: 1,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surfaceSubtle,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        hintStyle: TextStyle(color: subtle, fontSize: 14),
        labelStyle: TextStyle(
          color: muted,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        floatingLabelStyle: TextStyle(
          color: ink,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.zero,
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.zero,
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: gold, width: 1.5),
          borderRadius: BorderRadius.zero,
        ),
        errorBorder: OutlineInputBorder(
          borderSide: BorderSide(color: negative, width: 1.2),
          borderRadius: BorderRadius.zero,
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderSide: BorderSide(color: negative, width: 1.5),
          borderRadius: BorderRadius.zero,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: navy,
          foregroundColor: white,
          disabledBackgroundColor: line,
          disabledForegroundColor: subtle,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          minimumSize: const Size.fromHeight(52),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          textStyle: const TextStyle(
            fontFamily: uiFont,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.05,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: navy,
          foregroundColor: white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          textStyle: const TextStyle(
            fontFamily: uiFont,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          minimumSize: const Size.fromHeight(50),
          side: const BorderSide(color: line, width: 1),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          textStyle: const TextStyle(
              fontFamily: uiFont, fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: goldDeep,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          textStyle: const TextStyle(
              fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: const ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? white : muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? sage : line,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? sage : white,
        ),
        checkColor: WidgetStateProperty.all(white),
        side: const BorderSide(color: lineStrong, width: 1.4),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: sage,
        linearTrackColor: line,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: white,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: lineStrong,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: white,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shadowColor: Color(0x18102D3F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
      dividerTheme: const DividerThemeData(color: line, space: 1, thickness: 0.8),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: navy,
        contentTextStyle: TextStyle(color: white, fontSize: 13.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
      ),
    );
  }

  static String money(int amount, {bool compact = false}) {
    if (compact && amount.abs() >= 1000000000) {
      return 'UGX ${(amount / 1000000000).toStringAsFixed(2)}B';
    }
    if (compact && amount.abs() >= 1000000) {
      return 'UGX ${(amount / 1000000).toStringAsFixed(1)}M';
    }
    return 'UGX ${NumberFormat('#,##0').format(amount)}';
  }

  static String moneyIn(int amount,
      [String currency = 'UGX', bool compact = false]) {
    if (compact && amount.abs() >= 1000000000) {
      return '$currency ${(amount / 1000000000).toStringAsFixed(2)}B';
    }
    if (compact && amount.abs() >= 1000000) {
      return '$currency ${(amount / 1000000).toStringAsFixed(1)}M';
    }
    return '$currency ${NumberFormat('#,##0').format(amount)}';
  }

  static String date(DateTime date) => DateFormat('dd MMM yyyy').format(date);
}
