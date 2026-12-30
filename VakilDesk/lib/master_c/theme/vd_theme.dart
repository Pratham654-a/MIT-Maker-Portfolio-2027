import 'package:material_ui/material_ui.dart';

/// VakilDesk Master C design tokens.
///
/// The palette is the approved premium lavender-and-white legal intelligence
/// direction. All new screens consume these tokens instead of local colours.
class VdColors {
  const VdColors._();

  static const primary = Color(0xFF6952CE);
  static const deep = Color(0xFF49369D);
  static const secondary = Color(0xFF9078EF);
  static const lavender = Color(0xFFEFEBFF);
  static const lavenderSoft = Color(0xFFF6F3FF);
  static const background = Color(0xFFF8F8FC);
  static const surface = Color(0xFFFFFFFF);
  static const textPrimary = Color(0xFF20203A);
  static const textSecondary = Color(0xFF72728A);
  static const success = Color(0xFF238B68);
  static const successSoft = Color(0xFFE7F5EF);
  static const warning = Color(0xFFC98220);
  static const warningSoft = Color(0xFFFFF3E0);
  static const error = Color(0xFFC9475C);
  static const errorSoft = Color(0xFFFDECEF);
  static const border = Color(0xFFE9E7F2);
  static const disabled = Color(0xFFA5A3B8);
  static const shadow = Color(0x146952CE);
  static const inkMuted = Color(0xff575570);
  static const onPrimary = Color(0xFFFFFFFF);
}

class VdSpace {
  const VdSpace._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
}

class VdRadii {
  const VdRadii._();

  static const double card = 20;
  static const double cardLarge = 24;
  static const double button = 16;
  static const double input = 16;
  static const double chip = 12;
  static const double pill = 999;
}

class VdShadows {
  const VdShadows._();

  static const card = [
    BoxShadow(color: Color(0x0D20203A), blurRadius: 18, offset: Offset(0, 6)),
  ];
  static const soft = [
    BoxShadow(color: Color(0x0A6952CE), blurRadius: 12, offset: Offset(0, 4)),
  ];
}

class VdMotion {
  const VdMotion._();

  /// Transition duration that collapses to zero when the platform requests
  /// reduced motion.
  static Duration of(BuildContext context, [int milliseconds = 200]) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return reduce ? Duration.zero : Duration(milliseconds: milliseconds);
  }
}

class VdTheme {
  const VdTheme._();

  static ThemeData light() {
    final scheme = const ColorScheme(
      brightness: Brightness.light,
      primary: VdColors.primary,
      onPrimary: VdColors.onPrimary,
      primaryContainer: VdColors.lavender,
      onPrimaryContainer: VdColors.deep,
      secondary: VdColors.secondary,
      onSecondary: VdColors.onPrimary,
      secondaryContainer: VdColors.lavenderSoft,
      onSecondaryContainer: VdColors.deep,
      tertiary: VdColors.success,
      onTertiary: VdColors.onPrimary,
      error: VdColors.error,
      onError: VdColors.onPrimary,
      errorContainer: VdColors.errorSoft,
      onErrorContainer: VdColors.error,
      surface: VdColors.surface,
      onSurface: VdColors.textPrimary,
      onSurfaceVariant: VdColors.inkMuted,
      outline: VdColors.border,
      outlineVariant: VdColors.border,
      shadow: VdColors.shadow,
      scrim: Color(0x66000000),
      inverseSurface: VdColors.deep,
      onInverseSurface: VdColors.onPrimary,
      inversePrimary: VdColors.lavender,
      surfaceTint: Colors.transparent,
    );

    final base = ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: VdColors.background,
      canvasColor: VdColors.background,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    final textTheme = base.textTheme
        .apply(
          bodyColor: VdColors.textPrimary,
          displayColor: VdColors.textPrimary,
        )
        .copyWith(
          headlineLarge: base.textTheme.headlineLarge?.copyWith(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: VdColors.textPrimary,
            height: 1.15,
          ),
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: VdColors.textPrimary,
            height: 1.2,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: VdColors.textPrimary,
            height: 1.25,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: VdColors.textPrimary,
            height: 1.3,
          ),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(
            fontSize: 15,
            height: 1.45,
            color: VdColors.textPrimary,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            height: 1.45,
            color: VdColors.inkMuted,
          ),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: VdColors.background,
        foregroundColor: VdColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          fontSize: 20,
        ),
        iconTheme: const IconThemeData(color: VdColors.textPrimary, size: 24),
      ),
      cardTheme: CardThemeData(
        color: VdColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VdRadii.card),
          side: const BorderSide(color: VdColors.border),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: VdColors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: VdColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          color: VdColors.inkMuted,
          fontSize: 14,
        ),
        labelStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          color: VdColors.inkMuted,
        ),
        prefixIconColor: VdColors.inkMuted,
        suffixIconColor: VdColors.inkMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VdRadii.input),
          borderSide: const BorderSide(color: VdColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VdRadii.input),
          borderSide: const BorderSide(color: VdColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VdRadii.input),
          borderSide: const BorderSide(color: VdColors.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VdRadii.input),
          borderSide: const BorderSide(color: VdColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VdRadii.input),
          borderSide: const BorderSide(color: VdColors.error, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: VdColors.primary,
          foregroundColor: VdColors.onPrimary,
          disabledBackgroundColor: VdColors.border,
          disabledForegroundColor: VdColors.inkMuted,
          minimumSize: const Size(48, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VdRadii.button),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: VdColors.primary,
          foregroundColor: VdColors.onPrimary,
          elevation: 0,
          minimumSize: const Size(48, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VdRadii.button),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: VdColors.deep,
          backgroundColor: VdColors.surface,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: const BorderSide(color: VdColors.border),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VdRadii.button),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: VdColors.primary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VdRadii.chip),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: VdColors.textPrimary,
          minimumSize: const Size.square(48),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: VdColors.surface,
        selectedColor: VdColors.primary,
        disabledColor: VdColors.lavenderSoft,
        secondarySelectedColor: VdColors.primary,
        labelStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          color: VdColors.inkMuted,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          color: VdColors.onPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        side: const BorderSide(color: VdColors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VdRadii.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        showCheckmark: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: VdColors.surface,
        indicatorColor: VdColors.lavender,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? VdColors.primary
                : VdColors.inkMuted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected)
                ? VdColors.primary
                : VdColors.inkMuted,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: VdColors.deep,
        contentTextStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          color: VdColors.onPrimary,
          fontSize: 14,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VdRadii.chip),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: VdColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VdRadii.cardLarge),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: VdColors.textPrimary,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: VdColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: VdColors.primary,
        foregroundColor: VdColors.onPrimary,
        elevation: 2,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: VdColors.primary,
        linearTrackColor: VdColors.lavender,
        circularTrackColor: VdColors.lavender,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? VdColors.onPrimary
              : VdColors.surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? VdColors.primary
              : VdColors.border,
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: VdColors.primary,
        textColor: VdColors.textPrimary,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: VdColors.textPrimary,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          fontSize: 13,
          height: 1.35,
          color: VdColors.inkMuted,
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: VdColors.primary,
        unselectedLabelColor: VdColors.inkMuted,
        indicatorColor: VdColors.primary,
        dividerColor: VdColors.border,
        labelStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Nirmala UI', 'Segoe UI Symbol'],
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    );
  }
}
