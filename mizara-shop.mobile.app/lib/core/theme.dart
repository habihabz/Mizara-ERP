import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Brand of the website / online shop: green #07533D, gold #CFA86E, Cormorant Garamond + Jost.
class Brand {
  static const Color green = Color(0xFF07533D);
  static const Color greenDark = Color(0xFF053B2B);
  static const Color greenLight = Color(0xFFE6F0EC);
  static const Color gold = Color(0xFFCFA86E);
  static const Color goldLight = Color(0xFFF6EEDF);
  static const Color ink = Color(0xFF1F2A26);
  static const Color muted = Color(0xFF6B7772);
  static const Color line = Color(0xFFE5E1D8);
  static const Color bg = Color(0xFFFBF9F5);
  static const Color red = Color(0xFFC0392B);
  static const Color ok = Color(0xFF1E8E5A);

  static TextStyle serif({double size = 22, FontWeight weight = FontWeight.w600, Color color = ink}) =>
      GoogleFonts.cormorantGaramond(fontSize: size, fontWeight: weight, color: color, height: 1.15);

  static ThemeData get theme {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: green, primary: green, secondary: gold, surface: Colors.white),
      scaffoldBackgroundColor: bg,
    );
    return base.copyWith(
      textTheme: GoogleFonts.jostTextTheme(base.textTheme).apply(bodyColor: ink, displayColor: ink),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: serif(size: 24),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: green,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: GoogleFonts.jost(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: green,
          minimumSize: const Size(64, 48),
          side: const BorderSide(color: green),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: GoogleFonts.jost(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: green, width: 1.5)),
      ),
      chipTheme: base.chipTheme.copyWith(
        selectedColor: greenLight,
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: greenLight,
        labelTextStyle: WidgetStatePropertyAll(GoogleFonts.jost(fontSize: 12, fontWeight: FontWeight.w500)),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
