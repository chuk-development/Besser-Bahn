import 'package:flutter/material.dart';
import 'app_colors.dart';

class AppTheme {
  AppTheme._();

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.dbRed,
      brightness: Brightness.light,
    );
    return _buildTheme(colorScheme);
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.dbRed,
      brightness: Brightness.dark,
    );
    return _buildTheme(_calmContainers(colorScheme));
  }

  /// Pure-black OLED dark theme with clearly stepped surface containers and
  /// crisp borders/fills so cards, nested inputs and modals stay legible.
  static ThemeData amoled() {
    final base = ColorScheme.fromSeed(
      seedColor: AppColors.dbRed,
      brightness: Brightness.dark,
    );
    final amoledScheme = _calmContainers(
      base.copyWith(
        surface: Colors.black,
        surfaceDim: Colors.black,
        surfaceBright: const Color(0xFF2E2E2E),
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF0D0D0D),
        surfaceContainer: const Color(0xFF121212),
        surfaceContainerHigh: const Color(0xFF1A1A1A),
        surfaceContainerHighest: const Color(0xFF2A2A2A),
        outlineVariant: const Color(0xFF4A4443),
      ),
    );
    final theme = _buildTheme(amoledScheme);
    return theme.copyWith(
      scaffoldBackgroundColor: Colors.black,
      cardTheme: theme.cardTheme.copyWith(
        color: amoledScheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: amoledScheme.outlineVariant.withAlpha(130)),
        ),
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        fillColor: amoledScheme.surfaceContainerHighest.withAlpha(190),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: amoledScheme.outlineVariant.withAlpha(110),
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: amoledScheme.surfaceContainerHigh,
        modalBackgroundColor: amoledScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: amoledScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: amoledScheme.outlineVariant.withAlpha(120)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: amoledScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: amoledScheme.outlineVariant.withAlpha(120)),
        ),
      ),
    );
  }

  /// Dark mode reads louder than light from the same recipe: Material's tonal
  /// containers keep their full chroma against a dark surface, so every tinted
  /// card, chip and notice pulls at once and nothing looks more important than
  /// anything else (#38 — "im Light Mode schick, im Dark Mode unruhig").
  ///
  /// Blend only the *area* colours a third of the way back into the surface.
  /// The accents that carry meaning — primary, error, the MessageCard's rule
  /// and title — keep their colour, so the hierarchy gets louder, not quieter:
  /// a cancelled train still shouts, a standing notice no longer does.
  static ColorScheme _calmContainers(ColorScheme s) {
    Color calm(Color c) => Color.alphaBlend(c.withAlpha(158), s.surface);
    return s.copyWith(
      primaryContainer: calm(s.primaryContainer),
      secondaryContainer: calm(s.secondaryContainer),
      tertiaryContainer: calm(s.tertiaryContainer),
      errorContainer: calm(s.errorContainer),
    );
  }

  static ThemeData _buildTheme(ColorScheme colorScheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant.withAlpha(80)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withAlpha(80),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      // No navigationBarTheme: the bottom bar is no longer Material's
      // NavigationBar but chuk_ui's floating glass bar, which reads this
      // ColorScheme through lib/widgets/app_nav_bar.dart.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
