import 'package:flutter/material.dart';

/// Centralized Design System & Theme configuration.
///
/// Palette specification (Coastal Blue & Deep Navy Travel Theme):
/// - Background: Soft blue-grey off-white #F8FAFC
/// - Primary coastal blue: #0284C7 (Used for primary actions, selected states, highlights)
/// - Primary coastal navy: #0F1E36 / #0A1526 (Used for rich headings & hero containers)
/// - Secondary accent sand: #F59E0B (Used sparingly for warmth & ratings)
/// - Muted sky: #E0F2FE (Used for subtle container/chip backgrounds)
/// - Primary text: Deep navy #0F172A
/// - Secondary text: Muted slate #475569
/// - Card & surface background: Pure white #FFFFFF
/// - Border color: Soft blue-grey #E2E8F0
class AppTheme {
  // ── Coastal Blue Travel Palette ──────────────────────────────
  static const Color coastalNavy = Color(0xFF0F1E36);
  static const Color coastalNavyDark = Color(0xFF0A1526);
  static const Color coastalBlue = Color(0xFF0284C7);
  static const Color coastalBlueDark = Color(0xFF0369A1);
  static const Color coastalBlueLight = Color(0xFFE0F2FE);
  static const Color coastalSand = Color(0xFFF59E0B);
  static const Color surfaceBlueGrey = Color(0xFFF8FAFC);
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color borderBlueGrey = Color(0xFFE2E8F0);
  static const Color borderBlueGreyLight = Color(0xFFF1F5F9);
  static const Color textCoastalPrimary = Color(0xFF0F172A);
  static const Color textCoastalSecondary = Color(0xFF475569);
  static const Color textCoastalMuted = Color(0xFF94A3B8);

  // ── Backward-Compatibility Palette Aliases ───────────────────
  // Maps previous purple/violet references directly to coastal blue
  static const Color primaryViolet = coastalBlue;
  static const Color primaryVioletDark = coastalNavyDark;
  static const Color primaryVioletLight = coastalBlueDark;

  static const Color secondaryViolet = coastalBlueLight;
  static const Color mutedLavender = coastalBlueLight;
  static const Color subtleAccent = Color(0xFFF0F9FF);

  static const Color background = surfaceBlueGrey;
  static const Color surfaceWhite = cardSurface;
  static const Color border = borderBlueGrey;
  static const Color borderLight = borderBlueGreyLight;

  static const Color textPrimary = textCoastalPrimary;
  static const Color textSecondary = textCoastalSecondary;
  static const Color textMuted = textCoastalMuted;

  static const Color primaryTeal = coastalBlue;
  static const Color primaryTealDark = coastalBlueDark;
  static const Color primaryTealLight = coastalBlueLight;

  static const Color secondaryAmber = coastalSand;
  static const Color secondaryAmberLight = Color(0xFFFEF3C7);
  static const Color secondaryAmberDark = Color(0xFFB45309);

  static const Color backgroundSlate = surfaceBlueGrey;
  static const Color borderSlate = borderBlueGrey;
  static const Color borderSlateLight = borderBlueGreyLight;

  static const Color textSlatePrimary = textCoastalPrimary;
  static const Color textSlateSecondary = textCoastalSecondary;
  static const Color textSlateMuted = textCoastalMuted;

  // ── Transport Mode Colors ─────────────────────────────────────
  static const Color modeWalk = Color(0xFF16A34A);
  static const Color modeWalkLight = Color(0xFFDCFCE7);
  static const Color modeWalkBorder = Color(0xFF86EFAC);

  static const Color modeTransit = Color(0xFF0284C7);
  static const Color modeTransitLight = Color(0xFFE0F2FE);
  static const Color modeTransitBorder = Color(0xFFBAE6FD);

  static const Color modeCab = Color(0xFFF97316);
  static const Color modeCabLight = Color(0xFFFFEDD5);
  static const Color modeCabBorder = Color(0xFFFDBA74);

  // ── Coordinated Day Color Palette ─────────────────────────────
  static const List<Color> dayColors = [
    Color(0xFF0284C7), // Coastal Cerulean (Day 1)
    Color(0xFF0F766E), // Deep Sea Teal (Day 2)
    Color(0xFF1D4ED8), // Marine Cobalt (Day 3)
    Color(0xFFD97706), // Warm Amber Sand (Day 4)
    Color(0xFF059669), // Coastal Emerald (Day 5)
    Color(0xFFE11D48), // Coral Rose (Day 6)
  ];

  static Color getDayColor(int dayNum) {
    var effectiveDay = dayNum;
    if (effectiveDay < 1) effectiveDay = 1;
    return dayColors[(effectiveDay - 1) % dayColors.length];
  }

  static Color getModeColor(String? mode) {
    final m = (mode ?? '').toLowerCase();
    if (m.contains('walk')) return modeWalk;
    if (m.contains('bus') ||
        m.contains('train') ||
        m.contains('metro') ||
        m.contains('subway') ||
        m.contains('rail') ||
        m.contains('transit')) {
      return modeTransit;
    }
    return modeCab;
  }

  static Color getModeLightColor(String? mode) {
    final m = (mode ?? '').toLowerCase();
    if (m.contains('walk')) return modeWalkLight;
    if (m.contains('bus') ||
        m.contains('train') ||
        m.contains('metro') ||
        m.contains('subway') ||
        m.contains('rail') ||
        m.contains('transit')) {
      return modeTransitLight;
    }
    return modeCabLight;
  }

  static Color getModeBorderColor(String? mode) {
    final m = (mode ?? '').toLowerCase();
    if (m.contains('walk')) return modeWalkBorder;
    if (m.contains('bus') ||
        m.contains('train') ||
        m.contains('metro') ||
        m.contains('subway') ||
        m.contains('rail') ||
        m.contains('transit')) {
      return modeTransitBorder;
    }
    return modeCabBorder;
  }

  static String getModeHexColor(String? mode) {
    final m = (mode ?? '').toLowerCase();
    if (m.contains('walk')) return '#16A34A';
    if (m.contains('bus') ||
        m.contains('train') ||
        m.contains('metro') ||
        m.contains('subway') ||
        m.contains('rail') ||
        m.contains('transit')) {
      return '#0284C7';
    }
    return '#F97316';
  }

  // ── Visual Style Helpers ──────────────────────────────────────
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [coastalBlue, coastalNavy],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [coastalNavyDark, coastalBlueDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x0A0F172A), blurRadius: 10, offset: Offset(0, 3)),
  ];

  static const List<BoxShadow> subtleShadow = [
    BoxShadow(color: Color(0x060F172A), blurRadius: 6, offset: Offset(0, 2)),
  ];

  // ── Unified Light ThemeData ──────────────────────────────────
  static ThemeData get lightTheme {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: coastalBlue,
      onPrimary: Colors.white,
      primaryContainer: coastalBlueLight,
      onPrimaryContainer: textCoastalPrimary,
      secondary: coastalSand,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFFEF3C7),
      onSecondaryContainer: textCoastalPrimary,
      surface: cardSurface,
      onSurface: textCoastalPrimary,
      surfaceContainerHighest: surfaceBlueGrey,
      surfaceContainerLow: cardSurface,
      onSurfaceVariant: textCoastalSecondary,
      outline: borderBlueGrey,
      outlineVariant: borderBlueGreyLight,
      error: Color(0xFFDC2626),
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: surfaceBlueGrey,

      // App Bar Theme
      appBarTheme: const AppBarTheme(
        backgroundColor: coastalNavyDark,
        foregroundColor: Colors.white,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Colors.white,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: Colors.white, size: 22),
      ),

      // Text Theme
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: textCoastalPrimary,
          letterSpacing: -0.5,
        ),
        displayMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: textCoastalPrimary,
          letterSpacing: -0.3,
        ),
        displaySmall: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: textCoastalPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: textCoastalPrimary,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: textCoastalPrimary,
        ),
        titleSmall: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textCoastalPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: textCoastalPrimary,
          height: 1.45,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: textCoastalPrimary,
          height: 1.4,
        ),
        bodySmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w400,
          color: textCoastalSecondary,
          height: 1.3,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: textCoastalPrimary,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textCoastalSecondary,
        ),
        labelSmall: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: textCoastalSecondary,
        ),
      ),

      // Card Theme (Crisp white surface with subtle borders & soft depth)
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shadowColor: const Color(0x0C0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderBlueGrey, width: 1),
        ),
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
      ),

      // Elevated Button Theme (Clean primary action)
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: coastalBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),

      // Outlined Button Theme
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: coastalBlue,
          side: const BorderSide(color: borderBlueGrey, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),

      // Text Button Theme
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: coastalBlue,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),

      // Input Decoration Theme
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderBlueGrey),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderBlueGrey),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: coastalBlue, width: 1.6),
        ),
        hintStyle: const TextStyle(
          color: textCoastalMuted,
          fontSize: 13,
          fontWeight: FontWeight.normal,
        ),
        labelStyle: const TextStyle(
          color: textCoastalSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),

      // Floating Action Button Theme
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: coastalBlue,
        foregroundColor: Colors.white,
        elevation: 3,
        extendedPadding: EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        extendedTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),

      // Bottom Navigation Bar Theme
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: cardSurface,
        selectedItemColor: coastalBlue,
        unselectedItemColor: textCoastalMuted,
        elevation: 8,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
      ),

      // Dialog Theme
      dialogTheme: DialogThemeData(
        backgroundColor: cardSurface,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        titleTextStyle: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: textCoastalPrimary,
        ),
      ),

      // Divider Theme
      dividerTheme: const DividerThemeData(
        color: borderBlueGreyLight,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
