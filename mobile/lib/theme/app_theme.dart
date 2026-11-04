import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/assignment.dart';

/// DueToday design system: a paper planner. Black ink on near-white paper,
/// each course a solid pastel tile, flat surfaces with no shadows, and two
/// bundled typefaces: Big Shoulders Display for headings (the planner's
/// printed headers) and Instrument Sans for everything else.
///
/// Both fonts are bundled (pubspec.yaml `fonts:`), so they render offline,
/// every FontWeight maps to a real font file, and nothing is fetched at
/// runtime.
const String fontFamily = 'InstrumentSans';
const String displayFontFamily = 'BigShouldersDisplay';

/// Semantic colors not covered by [ColorScheme]. Read with `context.colors`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.border,
    required this.fieldFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.ink,
    required this.onInk,
    required this.urgent,
    required this.warning,
    required this.success,
    required this.today,
    required this.urgentText,
    required this.warningText,
    required this.successText,
    required this.todayText,
  });

  /// The page.
  final Color background;

  /// Sheets, dialogs, and menus that sit above the page.
  final Color surface;

  /// 1px rules between rows and around quiet controls.
  final Color border;

  /// Soft fill behind text fields, unselected day chips, and tonal controls.
  final Color fieldFill;
  final Color textPrimary;
  final Color textSecondary;

  /// The one strong color: primary buttons, selected chips, the FAB.
  /// Black on paper, white in dark mode.
  final Color ink;
  final Color onInk;

  /// Overdue / due within 24 hours.
  final Color urgent;

  /// Due within a few days.
  final Color warning;
  final Color success;

  /// Due later today.
  final Color today;

  /// Text-safe versions of the status colors (4.5:1 or better on the page and
  /// on every course tile). The plain ones above are for dots and fills.
  final Color urgentText;
  final Color warningText;
  final Color successText;
  final Color todayText;

  static const light = AppColors(
    background: Color(0xFFFBFBF9),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE4E4E0),
    fieldFill: Color(0xFFF0F0EC),
    textPrimary: Color(0xFF000000),
    textSecondary: Color(0xFF5C5C57),
    ink: Color(0xFF000000),
    onInk: Color(0xFFFFFFFF),
    urgent: Color(0xFFD62B1F),
    warning: Color(0xFFE8A100),
    success: Color(0xFF1F8A4C),
    today: Color(0xFFFF6A3D),
    urgentText: Color(0xFFB3241A),
    warningText: Color(0xFF7A5000),
    successText: Color(0xFF136B39),
    todayText: Color(0xFF9E3412),
  );

  static const dark = AppColors(
    background: Color(0xFF000000),
    surface: Color(0xFF181817),
    border: Color(0xFF2C2C2A),
    fieldFill: Color(0xFF1F1F1D),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFA3A39C),
    ink: Color(0xFFFFFFFF),
    onInk: Color(0xFF000000),
    urgent: Color(0xFFFF6B5E),
    warning: Color(0xFFFFC845),
    success: Color(0xFF5FD08A),
    today: Color(0xFFFF8A65),
    urgentText: Color(0xFFFF8A80),
    warningText: Color(0xFFFFD36B),
    successText: Color(0xFF7FDDA2),
    todayText: Color(0xFFFFA284),
  );

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? border,
    Color? fieldFill,
    Color? textPrimary,
    Color? textSecondary,
    Color? ink,
    Color? onInk,
    Color? urgent,
    Color? warning,
    Color? success,
    Color? today,
    Color? urgentText,
    Color? warningText,
    Color? successText,
    Color? todayText,
  }) {
    return AppColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      border: border ?? this.border,
      fieldFill: fieldFill ?? this.fieldFill,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      ink: ink ?? this.ink,
      onInk: onInk ?? this.onInk,
      urgent: urgent ?? this.urgent,
      warning: warning ?? this.warning,
      success: success ?? this.success,
      today: today ?? this.today,
      urgentText: urgentText ?? this.urgentText,
      warningText: warningText ?? this.warningText,
      successText: successText ?? this.successText,
      todayText: todayText ?? this.todayText,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      border: Color.lerp(border, other.border, t)!,
      fieldFill: Color.lerp(fieldFill, other.fieldFill, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      urgent: Color.lerp(urgent, other.urgent, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      success: Color.lerp(success, other.success, t)!,
      today: Color.lerp(today, other.today, t)!,
      urgentText: Color.lerp(urgentText, other.urgentText, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
      successText: Color.lerp(successText, other.successText, t)!,
      todayText: Color.lerp(todayText, other.todayText, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  /// Falls back to the matching palette when a widget is shown under a theme
  /// without [AppColors] (tests, embedded previews).
  AppColors get colors {
    final theme = Theme.of(this);
    return theme.extension<AppColors>() ?? (theme.brightness == Brightness.dark ? AppColors.dark : AppColors.light);
  }
}

/// Shared geometry.
class AppRadius {
  AppRadius._();

  static const double card = 22;
  static const double sheet = 28;
  static const double field = 14;
  static const BorderRadius cardAll = BorderRadius.all(Radius.circular(card));
}

/// Widest a screen's content column gets, so tiles and forms don't stretch
/// edge to edge on tablets, foldables, or a phone in landscape.
const double contentMaxWidth = 640;

/// Centers [child] in a column at most [contentMaxWidth] wide.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: child,
        ),
      );
}

/// Red fill for FilledButtons that delete or discard something.
ButtonStyle destructiveButtonStyle(BuildContext context) {
  final c = context.colors;
  return FilledButton.styleFrom(backgroundColor: c.urgentText, foregroundColor: c.onInk);
}

// ---------------------------------------------------------------------------
// Course colors
// ---------------------------------------------------------------------------

/// Course tile fills: pastel paper, read with black ink. The order is the
/// stored `Course.colorIndex`, so slots keep their meaning across releases.
const List<Color> courseColors = [
  Color(0xFFCFE3FF), // blue
  Color(0xFFBFEBD3), // mint
  Color(0xFFFFD3EC), // pink
  Color(0xFFFFE9A8), // butter
  Color(0xFFC6EEF2), // sky
  Color(0xFFE2F2B5), // lime
  Color(0xFFFFD9C7), // peach
  Color(0xFFEDE3D3), // sand
];

/// Saturated partner of each pastel: dots on the page, and the dark-mode tint.
const List<Color> _courseDeep = [
  Color(0xFF2F6FDB),
  Color(0xFF239A5F),
  Color(0xFFD63B93),
  Color(0xFFB08300),
  Color(0xFF1C93A3),
  Color(0xFF6E9A10),
  Color(0xFFE0602B),
  Color(0xFF8C6F45),
];

Color courseColor(int index) => courseColors[index % courseColors.length];

/// Fill, text, and dot colors for a course in the given theme. Tiles are
/// pastel with black ink in both themes (dimmed a little at night), so a
/// course looks the same everywhere and tile contents never change color.
({Color fill, Color ink, Color dot}) courseTile(int index, Brightness brightness) {
  final pastel = courseColors[index % courseColors.length];
  final deep = _courseDeep[index % _courseDeep.length];
  return brightness == Brightness.dark
      ? (fill: Color.lerp(pastel, Colors.black, 0.16)!, ink: Colors.black, dot: pastel)
      : (fill: pastel, ink: Colors.black, dot: deep);
}

/// Red for flags and overdue tags drawn on a pastel tile (5:1 or better on
/// every tile fill, light or dimmed).
const Color onTileUrgent = Color(0xFFB3241A);

/// Stable color slot for a course code (FNV-1a), so "CSC 3380" gets the same
/// tint on every device. Users can still pick another color per course.
int courseColorIndexFor(String courseCode) {
  var hash = 0x811c9dc5;
  for (final unit in courseCode.toUpperCase().codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash % courseColors.length;
}

({Color background, Color foreground, String label}) priorityStyle(Priority priority, BuildContext context) {
  final c = context.colors;
  return switch (priority) {
    Priority.high => (background: c.urgent.withValues(alpha: 0.12), foreground: c.urgentText, label: 'High'),
    Priority.medium => (background: c.warning.withValues(alpha: 0.18), foreground: c.warningText, label: 'Medium'),
    Priority.low => (background: c.fieldFill, foreground: c.textSecondary, label: 'Low'),
  };
}

// ---------------------------------------------------------------------------
// Theme
// ---------------------------------------------------------------------------

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final c = dark ? AppColors.dark : AppColors.light;

  final scheme = ColorScheme.fromSeed(seedColor: c.ink, brightness: brightness).copyWith(
    primary: c.ink,
    onPrimary: c.onInk,
    primaryContainer: c.fieldFill,
    onPrimaryContainer: c.textPrimary,
    secondary: c.textSecondary,
    secondaryContainer: c.fieldFill,
    onSecondaryContainer: c.textPrimary,
    tertiary: c.warning,
    error: c.urgentText,
    onError: c.onInk,
    errorContainer: dark ? const Color(0xFF3A1210) : const Color(0xFFFDE4E1),
    onErrorContainer: dark ? const Color(0xFFFFC9C3) : const Color(0xFF7A1810),
    surface: c.surface,
    onSurface: c.textPrimary,
    onSurfaceVariant: c.textSecondary,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surface,
    surfaceContainerHighest: c.fieldFill,
    surfaceTint: Colors.transparent,
    outline: dark ? const Color(0xFF4A4A46) : const Color(0xFFBDBDB7),
    outlineVariant: c.border,
    inverseSurface: c.ink,
    onInverseSurface: c.onInk,
    inversePrimary: c.onInk,
  );

  final text = _textTheme(brightness, c);
  const pill = StadiumBorder();
  // Underline borders (with no visible line until focus) keep the floating
  // label inside the filled field instead of on its top edge.
  final fieldRadius = BorderRadius.circular(AppRadius.field);
  InputBorder field([BorderSide side = BorderSide.none]) =>
      UnderlineInputBorder(borderRadius: fieldRadius, borderSide: side);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: fontFamily,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    textTheme: text,
    extensions: [c],
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarThemeData(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: c.textPrimary,
      centerTitle: false,
      titleTextStyle: text.headlineSmall,
      // A transparent bar can't infer icon contrast; set it per theme.
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: c.background,
        systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
    ),
    // Flat: no shadow, no outline. A card is a block of color on the page.
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: c.fieldFill,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardAll),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.fieldFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: field(),
      enabledBorder: field(),
      disabledBorder: field(),
      focusedBorder: field(BorderSide(color: c.ink, width: 2)),
      errorBorder: field(BorderSide(color: c.urgentText)),
      focusedErrorBorder: field(BorderSide(color: c.urgentText, width: 2)),
      labelStyle: text.bodyMedium?.copyWith(color: c.textSecondary),
      floatingLabelStyle: text.labelMedium?.copyWith(color: c.textPrimary),
      hintStyle: text.bodyMedium?.copyWith(color: c.textSecondary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.ink,
        foregroundColor: c.onInk,
        disabledBackgroundColor: c.fieldFill,
        disabledForegroundColor: c.textSecondary,
        shape: pill,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.ink, width: 1.2),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: pill,
        foregroundColor: c.textPrimary,
        textStyle: text.labelLarge?.copyWith(decoration: TextDecoration.underline),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.textPrimary)),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.ink : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.onInk : c.textPrimary,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.onInk : c.textPrimary,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.ink, width: 1.2)),
        textStyle: WidgetStatePropertyAll(text.labelLarge),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: StadiumBorder(side: BorderSide(color: c.border)),
      side: BorderSide(color: c.border, width: 1.2),
      backgroundColor: Colors.transparent,
      selectedColor: c.ink,
      labelStyle: text.labelLarge?.copyWith(color: c.textPrimary),
      secondaryLabelStyle: text.labelLarge?.copyWith(color: c.onInk),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      showCheckmark: false,
      elevation: 0,
      pressElevation: 0,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      side: BorderSide(color: c.ink, width: 1.8),
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.ink : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(c.onInk),
      splashRadius: 18,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.onInk : c.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.ink : c.fieldFill,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.ink : c.border,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.ink,
      foregroundColor: c.onInk,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: pill,
      extendedTextStyle: text.labelLarge?.copyWith(fontSize: 15),
      extendedPadding: const EdgeInsets.symmetric(horizontal: 24),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      modalBackgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: c.textSecondary.withValues(alpha: 0.4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sheet)),
      titleTextStyle: text.headlineSmall,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.ink, width: 1.2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.onInk),
      actionTextColor: dark ? courseColors[0] : courseColors[3],
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      iconColor: c.textPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.ink, linearTrackColor: c.border),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sheet)),
      headerHeadlineStyle: text.displaySmall,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sheet)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: SharedAxisPageTransitionsBuilder(
          transitionType: SharedAxisTransitionType.horizontal,
        ),
      },
    ),
  );
}

/// Two voices. Display and headline styles are Big Shoulders Display, tall
/// and condensed like a printed planner header; titles, body, and labels are
/// Instrument Sans.
TextTheme _textTheme(Brightness brightness, AppColors c) {
  final base = ThemeData(brightness: brightness)
      .textTheme
      .apply(fontFamily: fontFamily, bodyColor: c.textPrimary, displayColor: c.textPrimary);
  TextStyle? display(TextStyle? s, double size, FontWeight weight, {double height = 1.0}) =>
      s?.copyWith(fontFamily: displayFontFamily, fontSize: size, fontWeight: weight, letterSpacing: 0, height: height);
  return base.copyWith(
    displayLarge: display(base.displayLarge, 84, FontWeight.w900, height: 0.88),
    displayMedium: display(base.displayMedium, 56, FontWeight.w900, height: 0.92),
    displaySmall: display(base.displaySmall, 40, FontWeight.w800),
    headlineMedium: display(base.headlineMedium, 32, FontWeight.w800),
    headlineSmall: display(base.headlineSmall, 28, FontWeight.w800),
    titleLarge: base.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.2),
    titleMedium:
        base.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.1, height: 1.25),
    titleSmall: base.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
    bodyLarge: base.bodyLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w400, height: 1.4),
    bodyMedium: base.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w400, height: 1.4),
    bodySmall:
        base.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: c.textSecondary, height: 1.35),
    labelLarge: base.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0),
    labelMedium: base.labelMedium?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0),
    labelSmall: base.labelSmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.2),
  );
}
