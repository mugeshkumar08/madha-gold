// lib/theme/app_theme.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  // Gold palette
  static const Color gold100 = Color(0xFFFFF8CC);
  static const Color gold200 = Color(0xFFF9E07F);
  static const Color gold300 = Color(0xFFE5C35D);
  static const Color gold400 = Color(0xFFD4AF37);
  static const Color gold500 = Color(0xFFB8960C);
  static const Color gold600 = Color(0xFF996515);

  // Dark mode
  static const Color bgBase      = Color(0xFF0D0D14);
  static const Color bgCard      = Color(0x0EFFFFFF);
  static const Color bgSurface   = Color(0xFF141420);
  static const Color textPrimary   = Color(0xFFF0EAD6);
  static const Color textSecondary = Color(0x99F0EAD6);
  static const Color textMuted     = Color(0x61F0EAD6);
  static const Color borderGlass   = Color(0x1AFFFFFF);
  static const Color borderGold    = Color(0x59D4AF37);

  // Light mode
  static const Color lBgBase      = Color(0xFFFAF8F0);
  static const Color lBgCard      = Color(0xFFFFFFFF);
  static const Color lBgSurface   = Color(0xFFF3EDD8);
  static const Color lTextPrimary   = Color(0xFF1A1200);
  static const Color lTextSecondary = Color(0xFF5C4D1E);
  static const Color lTextMuted     = Color(0xFF9A8A5A);
  static const Color lBorderGlass   = Color(0x33D4AF37);
  static const Color lBorderGold    = Color(0x88D4AF37);

  // Semantic
  static const Color green = Color(0xFF2BB56D);
  static const Color red   = Color(0xFFE05252);
  static const Color blue  = Color(0xFF66B2FF);
}

class AppTheme {
  static const LinearGradient goldGradient = LinearGradient(
    colors: [AppColors.gold200, AppColors.gold400, AppColors.gold600],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // ---- DARK THEME ----
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.bgBase,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.gold400,
        secondary: AppColors.gold300,
        surface: AppColors.bgSurface,
        onPrimary: Color(0xFF1A1200),
        onSurface: AppColors.textPrimary,
      ),
      textTheme: GoogleFonts.outfitTextTheme(
        const TextTheme(
          displayLarge:   TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800),
          headlineLarge:  TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
          titleLarge:     TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
          bodyLarge:      TextStyle(color: AppColors.textPrimary),
          bodyMedium:     TextStyle(color: AppColors.textSecondary),
          bodySmall:      TextStyle(color: AppColors.textMuted),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xEA090910),
        elevation: 0,
        iconTheme: IconThemeData(color: AppColors.textPrimary),
      ),
      cardTheme: CardThemeData(
        color: AppColors.bgCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.borderGlass, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0x12FFFFFF),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.borderGlass),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.borderGlass),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.gold400, width: 1.5),
        ),
        labelStyle: const TextStyle(color: AppColors.textSecondary),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        prefixIconColor: AppColors.textSecondary,
      ),
      dividerColor: AppColors.borderGlass,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xF0141426),
        contentTextStyle: const TextStyle(color: AppColors.textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---- LIGHT THEME ----
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.lBgBase,
      colorScheme: const ColorScheme.light(
        primary: AppColors.gold500,
        secondary: AppColors.gold400,
        surface: AppColors.lBgSurface,
        onPrimary: Color(0xFF1A1200),
        onSurface: AppColors.lTextPrimary,
      ),
      textTheme: GoogleFonts.outfitTextTheme(
        const TextTheme(
          displayLarge:  TextStyle(color: AppColors.lTextPrimary, fontWeight: FontWeight.w800),
          headlineLarge: TextStyle(color: AppColors.lTextPrimary, fontWeight: FontWeight.w700),
          titleLarge:    TextStyle(color: AppColors.lTextPrimary, fontWeight: FontWeight.w600),
          bodyLarge:     TextStyle(color: AppColors.lTextPrimary),
          bodyMedium:    TextStyle(color: AppColors.lTextSecondary),
          bodySmall:     TextStyle(color: AppColors.lTextMuted),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.lBgBase,
        elevation: 0,
        shadowColor: AppColors.gold400.withOpacity(0.15),
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: AppColors.lTextPrimary),
      ),
      cardTheme: CardThemeData(
        color: AppColors.lBgCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.lBorderGlass, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFFFFBEE),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.lBorderGlass),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.lBorderGlass),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.gold500, width: 1.5),
        ),
        labelStyle: const TextStyle(color: AppColors.lTextSecondary),
        hintStyle: const TextStyle(color: AppColors.lTextMuted),
        prefixIconColor: AppColors.lTextSecondary,
      ),
      dividerColor: AppColors.lBorderGlass,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.lBgSurface,
        contentTextStyle: const TextStyle(color: AppColors.lTextPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
