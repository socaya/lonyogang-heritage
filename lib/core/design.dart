import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class LG {
  static const navy = Color(0xFF102D3F);
  static const navyDark = Color(0xFF0C2738);
  static const gold = Color(0xFFB58A3A);
  static const goldSoft = Color(0xFFF3F5F4);
  static const sage = Color(0xFF62816B);
  static const sageSoft = Color(0xFFF3F5F4);
  static const surfaceSubtle = Color(0xFFF3F5F4);
  static const canvas = Color(0xFFF7F8F7);
  static const white = Colors.white;
  static const muted = Color(0xFF607079);
  static const line = Color(0xFFE3E7E5);
  static const negative = Color(0xFFAB4E46);
  static const r = 12.0;
  static const hPad = 20.0;

  static const tabular = [FontFeature.tabularFigures()];

  static ThemeData get theme {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.light);
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      colorScheme: ColorScheme.fromSeed(
          seedColor: navy, primary: navy, secondary: navy, surface: white),
      textTheme: base.textTheme.apply(bodyColor: navy, displayColor: navy).copyWith(
            displaySmall: const TextStyle(
                fontSize: 28, fontWeight: FontWeight.w800, height: 1.12, letterSpacing: -0.7, color: navy),
            headlineMedium: const TextStyle(
                fontSize: 24, fontWeight: FontWeight.w700, height: 1.18, letterSpacing: -0.5, color: navy),
            headlineSmall: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, height: 1.22, letterSpacing: -0.3, color: navy),
            titleLarge: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: navy),
            titleMedium: const TextStyle(
                fontSize: 15.5, fontWeight: FontWeight.w700, color: navy),
            titleSmall: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700, color: navy),
            bodyLarge: const TextStyle(fontSize: 15, color: navy, height: 1.45),
            bodyMedium: const TextStyle(fontSize: 14, color: navy, height: 1.45),
            bodySmall: const TextStyle(fontSize: 12.5, color: muted, height: 1.4),
            labelLarge: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: navy),
          ),
      appBarTheme: const AppBarTheme(
          backgroundColor: canvas,
          foregroundColor: navy,
          centerTitle: false,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleTextStyle: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: navy,
              letterSpacing: -0.2)),
      cardTheme: const CardThemeData(
          color: white,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
              side: BorderSide(color: line, width: 1),
              borderRadius: BorderRadius.all(Radius.circular(r)))),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: white,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          hintStyle: const TextStyle(color: Color(0xFF93A0A6), fontSize: 14),
          labelStyle: const TextStyle(
              color: muted, fontSize: 14, fontWeight: FontWeight.w500),
          floatingLabelStyle: const TextStyle(
              color: navy, fontSize: 12.5, fontWeight: FontWeight.w600),
          border: OutlineInputBorder(
              borderSide: const BorderSide(color: line, width: 1),
              borderRadius: BorderRadius.circular(10)),
          enabledBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: line, width: 1),
              borderRadius: BorderRadius.circular(10)),
          focusedBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: navy, width: 1.4),
              borderRadius: BorderRadius.circular(10)),
          errorBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: negative, width: 1.2),
              borderRadius: BorderRadius.circular(10)),
          focusedErrorBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: negative, width: 1.5),
              borderRadius: BorderRadius.circular(10))),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              backgroundColor: navy,
              foregroundColor: white,
              elevation: 0,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              textStyle: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: navy,
              backgroundColor: white,
              minimumSize: const Size.fromHeight(48),
              side: const BorderSide(color: line, width: 1),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              textStyle: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
              foregroundColor: navy,
              textStyle: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w600))),
      navigationBarTheme: NavigationBarThemeData(
          backgroundColor: white,
          surfaceTintColor: Colors.transparent,
          indicatorColor: const Color(0xFFECEFED),
          height: 66,
          labelTextStyle: WidgetStateProperty.all(const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: navy))),
      dividerTheme: const DividerThemeData(color: line, space: 1, thickness: 1),
      snackBarTheme: SnackBarThemeData(
          backgroundColor: navy,
          contentTextStyle: const TextStyle(color: white, fontSize: 13.5),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10))),
    );
  }
  static String money(int amount,{bool compact=false}) {
    if(compact && amount.abs()>=1000000000) return 'UGX ${(amount/1000000000).toStringAsFixed(2)}B';
    if(compact && amount.abs()>=1000000)return 'UGX ${(amount/1000000).toStringAsFixed(1)}M';
    return 'UGX ${NumberFormat('#,##0').format(amount)}';
  }
  static String date(DateTime date)=>DateFormat('dd MMM yyyy').format(date);
}
