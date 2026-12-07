import 'package:flutter/material.dart';

/// Available Warm Paper Light theme palettes so users can pick between
/// soft ivory-on-sand and Apple-Books-style tonal stone surfaces.
enum OnasLightPreset {
  ivoryOnSand('Warm Paper (Ivory)'),
  tonalStone('Paperwhite Stone');

  const OnasLightPreset(this.label);
  final String label;
}

/// Color tokens for Onas Light presets and Dark (*Low-Glare Slate*) theme.
@immutable
class OnasPalette {
  const OnasPalette({
    required this.background,
    required this.surface,
    required this.border,
    required this.foreground,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.onAccent,
    required this.destructive,
    required this.accentSoft,
    required this.success,
    required this.info,
    required this.warning,
    required this.errorText,
  });

  final Color background;
  final Color surface;
  final Color border;
  final Color foreground;
  final Color primary;
  final Color secondary;
  final Color accent;
  final Color onAccent;
  final Color destructive;
  final Color accentSoft;
  final Color success;
  final Color info;
  final Color warning;
  final Color errorText;

  /// Ivory-on-Sand warm paper light palette (default): soft parchment canvas
  /// with warm ivory cards (avoids harsh pure white on yellow).
  static const ivoryOnSand = OnasPalette(
    background: Color(0xFFF7F2E7),
    surface: Color(0xFFFDFBF7),
    border: Color(0xFFE6DEC8),
    foreground: Color(0xFF1C1917),
    primary: Color(0xFF6B6257),
    secondary: Color(0xFF7C2D12),
    accent: Color(0xFF9A4407),
    onAccent: Color(0xFFFFFFFF),
    destructive: Color(0xFFB91C1C),
    accentSoft: Color(0xFFEFE4CE),
    success: Color(0xFF166534),
    info: Color(0xFF1D4ED8),
    warning: Color(0xFF9A3412),
    errorText: Color(0xFFB91C1C),
  );

  /// Paperwhite Stone tonal light palette: warm alabaster canvas with subtly
  /// deeper warm stone cards (Apple Books / Material tonal surface style).
  static const tonalStone = OnasPalette(
    background: Color(0xFFFAF7F2),
    surface: Color(0xFFF2ECE1),
    border: Color(0xFFE2D9C8),
    foreground: Color(0xFF1F1B16),
    primary: Color(0xFF635B50),
    secondary: Color(0xFF7C2D12),
    accent: Color(0xFF9A4407),
    onAccent: Color(0xFFFFFFFF),
    destructive: Color(0xFFB91C1C),
    accentSoft: Color(0xFFE8DEC8),
    success: Color(0xFF166534),
    info: Color(0xFF1D4ED8),
    warning: Color(0xFF9A3412),
    errorText: Color(0xFFB91C1C),
  );

  static const light = ivoryOnSand;

  static OnasPalette forLightPreset(OnasLightPreset preset) {
    return switch (preset) {
      OnasLightPreset.ivoryOnSand => ivoryOnSand,
      OnasLightPreset.tonalStone => tonalStone,
    };
  }

  /// Low-Glare Slate dark palette designed for comfortable night listening/reading.
  static const dark = OnasPalette(
    background: Color(0xFF0F1419),
    surface: Color(0xFF171F27),
    border: Color(0xFF26323E),
    foreground: Color(0xFFF1F5F9),
    primary: Color(0xFF94A3B8),
    secondary: Color(0xFFFCD34D),
    accent: Color(0xFFF59E0B),
    onAccent: Color(0xFF0F172A),
    destructive: Color(0xFFF87171),
    accentSoft: Color(0xFF2B2111),
    success: Color(0xFF4ADE80),
    info: Color(0xFF60A5FA),
    warning: Color(0xFFFB923C),
    errorText: Color(0xFFFCA5A5),
  );
}

/// ThemeExtension exposing [OnasPalette] directly via `Theme.of(context)`.
@immutable
class OnasThemeExtension extends ThemeExtension<OnasThemeExtension> {
  const OnasThemeExtension({required this.palette});

  final OnasPalette palette;

  @override
  OnasThemeExtension copyWith({OnasPalette? palette}) {
    return OnasThemeExtension(palette: palette ?? this.palette);
  }

  @override
  OnasThemeExtension lerp(
    covariant ThemeExtension<OnasThemeExtension>? other,
    double t,
  ) {
    if (other is! OnasThemeExtension) return this;
    return t < 0.5 ? this : other;
  }

  static OnasPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<OnasThemeExtension>();
    if (ext != null) return ext.palette;
    return Theme.of(context).brightness == Brightness.dark
        ? OnasPalette.dark
        : OnasPalette.light;
  }
}

/// Builds Light and Dark [ThemeData] for Onas with accessible touch targets
/// and tabular numerals helpers.
class OnasTheme {
  const OnasTheme._();

  static ThemeData light({
    OnasLightPreset preset = OnasLightPreset.ivoryOnSand,
  }) => _build(Brightness.light, OnasPalette.forLightPreset(preset));
  static ThemeData dark() => _build(Brightness.dark, OnasPalette.dark);

  /// Applies tabular numerals so timers, speed labels, and telemetry never jitter.
  static TextStyle tabular(TextStyle base) {
    return base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  }

  static ThemeData _build(Brightness brightness, OnasPalette p) {
    final isDark = brightness == Brightness.dark;
    final controlOutline = isDark
        ? const Color(0xFF64748B)
        : const Color(0xFF78716C);
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.secondary,
      onSecondary: isDark ? const Color(0xFF0F172A) : Colors.white,
      error: p.destructive,
      onError: isDark ? const Color(0xFF0F172A) : Colors.white,
      surface: p.surface,
      onSurface: p.foreground,
      surfaceContainerHighest: isDark
          ? const Color(0xFF1E293B)
          : p.accentSoft,
      onSurfaceVariant: p.primary,
      outline: controlOutline,
      outlineVariant: p.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.background,
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        indicatorColor: p.accentSoft,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(color: selected ? p.accent : p.primary);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.foreground : p.primary,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.surface,
        indicatorColor: p.accentSoft,
        selectedIconTheme: IconThemeData(color: p.accent),
        unselectedIconTheme: IconThemeData(color: p.primary),
        selectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.foreground,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: p.primary,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          side: BorderSide(color: controlOutline),
          foregroundColor: p.foreground,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      extensions: [OnasThemeExtension(palette: p)],
    );
  }
}

enum ReaderViewMode { bookPage, focus }

enum ReaderFontFamily { serif, sans }

/// Manages user-selected [ThemeMode], [OnasLightPreset], and Reader typography.
class ThemeController extends ChangeNotifier {
  ThemeController({
    ThemeMode initialMode = ThemeMode.system,
    OnasLightPreset initialLightPreset = OnasLightPreset.ivoryOnSand,
    ReaderViewMode initialReaderViewMode = ReaderViewMode.bookPage,
    ReaderFontFamily initialReaderFontFamily = ReaderFontFamily.serif,
    double initialReaderFontSize = 18.0,
    this._onThemeModeChanged,
    this._onLightPresetChanged,
    this._onReaderViewModeChanged,
    this._onReaderFontFamilyChanged,
    this._onReaderFontSizeChanged,
  }) : _themeMode = initialMode,
       _lightPreset = initialLightPreset,
       _readerViewMode = initialReaderViewMode,
       _readerFontFamily = initialReaderFontFamily,
       _readerFontSize = initialReaderFontSize.clamp(15.0, 24.0);

  ThemeMode _themeMode;
  OnasLightPreset _lightPreset;
  ReaderViewMode _readerViewMode;
  ReaderFontFamily _readerFontFamily;
  double _readerFontSize;
  final Future<void> Function(ThemeMode)? _onThemeModeChanged;
  final Future<void> Function(OnasLightPreset)? _onLightPresetChanged;
  final Future<void> Function(ReaderViewMode)? _onReaderViewModeChanged;
  final Future<void> Function(ReaderFontFamily)? _onReaderFontFamilyChanged;
  final Future<void> Function(double)? _onReaderFontSizeChanged;

  ThemeMode get themeMode => _themeMode;
  OnasLightPreset get lightPreset => _lightPreset;
  ReaderViewMode get readerViewMode => _readerViewMode;
  ReaderFontFamily get readerFontFamily => _readerFontFamily;
  double get readerFontSize => _readerFontSize;

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    _onThemeModeChanged?.call(mode);
  }

  void setLightPreset(OnasLightPreset preset, {bool activateLight = false}) {
    final modeChanged = activateLight && _themeMode != ThemeMode.light;
    if (_lightPreset == preset && !modeChanged) return;
    _lightPreset = preset;
    if (activateLight) {
      _themeMode = ThemeMode.light;
      _onThemeModeChanged?.call(ThemeMode.light);
    }
    notifyListeners();
    _onLightPresetChanged?.call(preset);
  }

  void setReaderViewMode(ReaderViewMode mode) {
    if (_readerViewMode == mode) return;
    _readerViewMode = mode;
    notifyListeners();
    _onReaderViewModeChanged?.call(mode);
  }

  void setReaderFontFamily(ReaderFontFamily family) {
    if (_readerFontFamily == family) return;
    _readerFontFamily = family;
    notifyListeners();
    _onReaderFontFamilyChanged?.call(family);
  }

  void setReaderFontSize(double size) {
    final clamped = size.clamp(15.0, 24.0);
    if ((_readerFontSize - clamped).abs() < 0.01) return;
    _readerFontSize = clamped;
    notifyListeners();
    _onReaderFontSizeChanged?.call(clamped);
  }
}
