import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Available Light theme presets so users can pick between Warm Paper Ivory,
/// Paperwhite Stone, and the signature *E.reader Cream* layered palette.
enum OnasLightPreset {
  ivoryOnSand('Warm Paper (Ivory)'),
  tonalStone('Paperwhite Stone'),
  ereaderCream('E.reader Cream');

  const OnasLightPreset(this.label);
  final String label;

  /// Resolves persisted names, falling back to [ivoryOnSand] for unknown input.
  static OnasLightPreset fromStoredValue(String? raw) {
    for (final preset in values) {
      if (preset.name == raw) return preset;
    }
    return ivoryOnSand;
  }
}

/// Primitive token layer: raw palette values, radii, and spacing.
///
/// Widgets should never reference raw hex values directly; they consume the
/// semantic [OnasPalette] or component [OnasComponentTokens] layers instead.
abstract final class OnasPrimitives {
  // *E.reader* raw palette.
  static const Color cream200 = Color(0xFFF5ECE2);
  static const Color cream510 = Color(0xFFFBF4EB);
  static const Color charcoal700 = Color(0xFF4A4A4A);
  static const Color coral500 = Color(0xFFDF5149);
  static const Color ink800 = Color(0xFF3D3D3D);
  static const Color inkLight = Color(0xFFF5F2EE);
  static const Color bodyLight = Color(0xFFD6D3CF);
  static const Color ghost300 = Color(0xFFDEC2B8);
  static const Color hairlineDark = Color(0xFF3D3D3D);
  static const Color hairlineLight = Color(0xFF8A8A8A);
  static const Color coralPale = Color(0xFFFFB4AB);
  static const Color coralDeep = Color(0xFFA33D34);
  static const Color coralHighlight = Color(0xFF744C4A);
  static const Color accentSoftCream = Color(0xFFF3D9D3);
  static const Color onCoral = Color(0xFF171717);
  static const Color patternStroke = Color(0xFF858585);
  static const Color arcWhite = Color(0xB8FFFFFF);
  static const Color scrubberTrackOnCharcoal = Color(0x59F5F2EE);
  static const Color white = Color(0xFFFFFFFF);
  static const Color warmMuted = Color(0xFF6B6257);

  // Warm Paper & Paperwhite Stone raw palette.
  static const Color warmCanvas = Color(0xFFF7F2E7);
  static const Color warmSurface = Color(0xFFFDFBF7);
  static const Color warmBorder = Color(0xFFE6DEC8);
  static const Color warmForeground = Color(0xFF1C1917);
  static const Color warmSecondary = Color(0xFF7C2D12);
  static const Color warmAccent = Color(0xFF9A4407);
  static const Color warmDestructive = Color(0xFFB91C1C);
  static const Color warmAccentSoft = Color(0xFFEFE4CE);
  static const Color warmSuccess = Color(0xFF166534);
  static const Color warmInfo = Color(0xFF1D4ED8);
  static const Color warmWarning = Color(0xFF9A3412);
  static const Color warmControlOutline = Color(0xFF78716C);

  static const Color stoneCanvas = Color(0xFFFAF7F2);
  static const Color stoneSurface = Color(0xFFF2ECE1);
  static const Color stoneBorder = Color(0xFFE2D9C8);
  static const Color stoneForeground = Color(0xFF1F1B16);
  static const Color stoneMuted = Color(0xFF635B50);
  static const Color stoneAccentSoft = Color(0xFFE8DEC8);

  // Low-Glare Slate raw palette.
  static const Color slateCanvas = Color(0xFF0F1419);
  static const Color slateSurface = Color(0xFF171F27);
  static const Color slateSurfaceRaised = Color(0xFF1E293B);
  static const Color slateBorder = Color(0xFF26323E);
  static const Color slateForeground = Color(0xFFF1F5F9);
  static const Color slateMuted = Color(0xFF94A3B8);
  static const Color slateSecondary = Color(0xFFFCD34D);
  static const Color slateAccent = Color(0xFFF59E0B);
  static const Color slateOnAccent = Color(0xFF0F172A);
  static const Color slateDestructive = Color(0xFFF87171);
  static const Color slateAccentSoft = Color(0xFF2B2111);
  static const Color slateSuccess = Color(0xFF4ADE80);
  static const Color slateInfo = Color(0xFF60A5FA);
  static const Color slateWarning = Color(0xFFFB923C);
  static const Color slateErrorText = Color(0xFFFCA5A5);
  static const Color slateControlOutline = Color(0xFF64748B);

  // Radius scale.
  static const double radiusSheet = 28.0;
  static const double radiusCard = 24.0;
  static const double radiusPill = 999.0;
  static const double radiusControl = 12.0;

  // Spacing scale: 4 / 8 / 12 / 16 / 24 / 32.
  static const double space4 = 4.0;
  static const double space8 = 8.0;
  static const double space12 = 12.0;
  static const double space16 = 16.0;
  static const double space24 = 24.0;
  static const double space32 = 32.0;
}

/// Semantic token layer mapping [OnasPrimitives] to UI roles.
@immutable
class OnasPalette {
  const OnasPalette({
    required this.background,
    required this.surface,
    required this.sheetSurface,
    required this.onSheetSurface,
    required this.border,
    required this.foreground,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.onAccent,
    required this.destructive,
    required this.accentSoft,
    required this.ghostText,
    required this.success,
    required this.info,
    required this.warning,
    required this.errorText,
  });

  final Color background;
  final Color surface;

  /// Primary layered sheet surface (`#4A4A4A` charcoal in *E.reader*).
  final Color sheetSurface;

  /// High-emphasis text/icon color rendered on [sheetSurface].
  final Color onSheetSurface;

  final Color border;
  final Color foreground;
  final Color primary;
  final Color secondary;
  final Color accent;
  final Color onAccent;
  final Color destructive;
  final Color accentSoft;

  /// Decorative ghost numerals / low-emphasis ornamental text.
  final Color ghostText;

  final Color success;
  final Color info;
  final Color warning;
  final Color errorText;

  /// Ivory-on-Sand warm paper light palette (default): soft parchment canvas
  /// with warm ivory cards (avoids harsh pure white on yellow).
  static const ivoryOnSand = OnasPalette(
    background: OnasPrimitives.warmCanvas,
    surface: OnasPrimitives.warmSurface,
    sheetSurface: OnasPrimitives.warmSurface,
    onSheetSurface: OnasPrimitives.warmForeground,
    border: OnasPrimitives.warmBorder,
    foreground: OnasPrimitives.warmForeground,
    primary: OnasPrimitives.warmMuted,
    secondary: OnasPrimitives.warmSecondary,
    accent: OnasPrimitives.warmAccent,
    onAccent: OnasPrimitives.white,
    destructive: OnasPrimitives.warmDestructive,
    accentSoft: OnasPrimitives.warmAccentSoft,
    ghostText: OnasPrimitives.warmMuted,
    success: OnasPrimitives.warmSuccess,
    info: OnasPrimitives.warmInfo,
    warning: OnasPrimitives.warmWarning,
    errorText: OnasPrimitives.warmDestructive,
  );

  /// Paperwhite Stone tonal light palette: warm alabaster canvas with subtly
  /// deeper warm stone cards (Apple Books / Material tonal surface style).
  static const tonalStone = OnasPalette(
    background: OnasPrimitives.stoneCanvas,
    surface: OnasPrimitives.stoneSurface,
    sheetSurface: OnasPrimitives.stoneSurface,
    onSheetSurface: OnasPrimitives.stoneForeground,
    border: OnasPrimitives.stoneBorder,
    foreground: OnasPrimitives.stoneForeground,
    primary: OnasPrimitives.stoneMuted,
    secondary: OnasPrimitives.warmSecondary,
    accent: OnasPrimitives.warmAccent,
    onAccent: OnasPrimitives.white,
    destructive: OnasPrimitives.warmDestructive,
    accentSoft: OnasPrimitives.stoneAccentSoft,
    ghostText: OnasPrimitives.stoneMuted,
    success: OnasPrimitives.warmSuccess,
    info: OnasPrimitives.warmInfo,
    warning: OnasPrimitives.warmWarning,
    errorText: OnasPrimitives.warmDestructive,
  );

  /// *E.reader Cream*: warm cream canvas layered with a matte charcoal reading
  /// sheet, deep-coral ink, and vector decorative accents.
  static const ereaderCream = OnasPalette(
    background: OnasPrimitives.cream200,
    surface: OnasPrimitives.cream510,
    sheetSurface: OnasPrimitives.charcoal700,
    onSheetSurface: OnasPrimitives.inkLight,
    border: OnasPrimitives.ghost300,
    foreground: OnasPrimitives.ink800,
    primary: OnasPrimitives.warmMuted,
    secondary: OnasPrimitives.coralDeep,
    accent: OnasPrimitives.coral500,
    onAccent: OnasPrimitives.onCoral,
    destructive: OnasPrimitives.warmDestructive,
    accentSoft: OnasPrimitives.accentSoftCream,
    ghostText: OnasPrimitives.ghost300,
    success: OnasPrimitives.warmSuccess,
    info: OnasPrimitives.warmInfo,
    warning: OnasPrimitives.warmWarning,
    errorText: OnasPrimitives.warmDestructive,
  );

  static const light = ivoryOnSand;

  static OnasPalette forLightPreset(OnasLightPreset preset) {
    return switch (preset) {
      OnasLightPreset.ivoryOnSand => ivoryOnSand,
      OnasLightPreset.tonalStone => tonalStone,
      OnasLightPreset.ereaderCream => ereaderCream,
    };
  }

  /// Low-Glare Slate dark palette designed for comfortable night listening/reading.
  static const dark = OnasPalette(
    background: OnasPrimitives.slateCanvas,
    surface: OnasPrimitives.slateSurface,
    sheetSurface: OnasPrimitives.slateSurface,
    onSheetSurface: OnasPrimitives.slateForeground,
    border: OnasPrimitives.slateBorder,
    foreground: OnasPrimitives.slateForeground,
    primary: OnasPrimitives.slateMuted,
    secondary: OnasPrimitives.slateSecondary,
    accent: OnasPrimitives.slateAccent,
    onAccent: OnasPrimitives.slateOnAccent,
    destructive: OnasPrimitives.slateDestructive,
    accentSoft: OnasPrimitives.slateAccentSoft,
    ghostText: OnasPrimitives.slateMuted,
    success: OnasPrimitives.slateSuccess,
    info: OnasPrimitives.slateInfo,
    warning: OnasPrimitives.slateWarning,
    errorText: OnasPrimitives.slateErrorText,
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

/// Component token layer exposing widget-specific E.reader styling via
/// `Theme.of(context).extension<OnasComponentTokens>()`.
@immutable
class OnasComponentTokens extends ThemeExtension<OnasComponentTokens> {
  const OnasComponentTokens({
    required this.readerSheetRadius,
    required this.readerSheetBg,
    required this.readerSheetText,
    required this.readerSheetBody,
    required this.readerSheetAccent,
    required this.readerSheetHairline,
    required this.readerSheetHighlightBg,
    required this.readerSheetHighlightFg,
    required this.readerToolbarDivider,
    required this.audioScrubberTrack,
    required this.audioScrubberFill,
    required this.audioPlayButtonBg,
    required this.audioPlayButtonFg,
    required this.chromeHairline,
    required this.usesEreaderLayout,
  });

  /// Corner radius of layered reader/book sheets.
  final double readerSheetRadius;

  /// Background of the layered charcoal reading sheet.
  final Color readerSheetBg;

  /// Primary high-emphasis text on [readerSheetBg].
  final Color readerSheetText;

  /// Body prose color on [readerSheetBg].
  final Color readerSheetBody;

  /// Accessible accent used for icons/labels rendered on [readerSheetBg].
  final Color readerSheetAccent;

  /// Hairline divider rendered on [readerSheetBg].
  final Color readerSheetHairline;

  /// Background highlight for the active synced sentence range.
  final Color readerSheetHighlightBg;

  /// Foreground color for the active synced sentence range.
  final Color readerSheetHighlightFg;

  /// Divider under the reader toolbar.
  final Color readerToolbarDivider;

  /// Unfilled track color of the inline audio scrubber.
  final Color audioScrubberTrack;

  /// Played portion of the audio scrubber.
  final Color audioScrubberFill;

  /// Fill of the circular audio play button.
  final Color audioPlayButtonBg;

  /// Glyph color of the circular audio play button.
  final Color audioPlayButtonFg;

  /// Hairline color for the 2-hairline E.reader top chrome.
  final Color chromeHairline;

  /// Whether widgets should adopt the layered *E.reader Cream* presentation.
  final bool usesEreaderLayout;

  factory OnasComponentTokens.forPalette(
    OnasPalette palette, {
    required bool ereaderLayout,
    required bool isDark,
  }) {
    if (ereaderLayout) {
      return OnasComponentTokens(
        readerSheetRadius: OnasPrimitives.radiusSheet,
        readerSheetBg: palette.sheetSurface,
        readerSheetText: palette.onSheetSurface,
        readerSheetBody: OnasPrimitives.bodyLight,
        readerSheetAccent: OnasPrimitives.coralPale,
        readerSheetHairline: OnasPrimitives.hairlineLight,
        readerSheetHighlightBg: OnasPrimitives.coralHighlight,
        readerSheetHighlightFg: OnasPrimitives.inkLight,
        readerToolbarDivider: OnasPrimitives.hairlineLight,
        audioScrubberTrack: OnasPrimitives.scrubberTrackOnCharcoal,
        audioScrubberFill: palette.accent,
        audioPlayButtonBg: palette.accent,
        audioPlayButtonFg: palette.onAccent,
        chromeHairline: OnasPrimitives.hairlineDark,
        usesEreaderLayout: true,
      );
    }
    return OnasComponentTokens(
      readerSheetRadius: OnasPrimitives.radiusCard,
      readerSheetBg: palette.sheetSurface,
      readerSheetText: palette.onSheetSurface,
      readerSheetBody: palette.onSheetSurface,
      readerSheetAccent: palette.accent,
      readerSheetHairline: palette.border,
      readerSheetHighlightBg: palette.accentSoft,
      readerSheetHighlightFg: palette.foreground,
      readerToolbarDivider: palette.border,
      audioScrubberTrack: palette.border,
      audioScrubberFill: palette.accent,
      audioPlayButtonBg: palette.accent,
      audioPlayButtonFg: palette.onAccent,
      chromeHairline: palette.border,
      usesEreaderLayout: false,
    );
  }

  @override
  OnasComponentTokens copyWith({
    double? readerSheetRadius,
    Color? readerSheetBg,
    Color? readerSheetText,
    Color? readerSheetBody,
    Color? readerSheetAccent,
    Color? readerSheetHairline,
    Color? readerSheetHighlightBg,
    Color? readerSheetHighlightFg,
    Color? readerToolbarDivider,
    Color? audioScrubberTrack,
    Color? audioScrubberFill,
    Color? audioPlayButtonBg,
    Color? audioPlayButtonFg,
    Color? chromeHairline,
    bool? usesEreaderLayout,
  }) {
    return OnasComponentTokens(
      readerSheetRadius: readerSheetRadius ?? this.readerSheetRadius,
      readerSheetBg: readerSheetBg ?? this.readerSheetBg,
      readerSheetText: readerSheetText ?? this.readerSheetText,
      readerSheetBody: readerSheetBody ?? this.readerSheetBody,
      readerSheetAccent: readerSheetAccent ?? this.readerSheetAccent,
      readerSheetHairline: readerSheetHairline ?? this.readerSheetHairline,
      readerSheetHighlightBg:
          readerSheetHighlightBg ?? this.readerSheetHighlightBg,
      readerSheetHighlightFg:
          readerSheetHighlightFg ?? this.readerSheetHighlightFg,
      readerToolbarDivider: readerToolbarDivider ?? this.readerToolbarDivider,
      audioScrubberTrack: audioScrubberTrack ?? this.audioScrubberTrack,
      audioScrubberFill: audioScrubberFill ?? this.audioScrubberFill,
      audioPlayButtonBg: audioPlayButtonBg ?? this.audioPlayButtonBg,
      audioPlayButtonFg: audioPlayButtonFg ?? this.audioPlayButtonFg,
      chromeHairline: chromeHairline ?? this.chromeHairline,
      usesEreaderLayout: usesEreaderLayout ?? this.usesEreaderLayout,
    );
  }

  @override
  OnasComponentTokens lerp(
    covariant ThemeExtension<OnasComponentTokens>? other,
    double t,
  ) {
    if (other is! OnasComponentTokens) return this;
    return t < 0.5 ? this : other;
  }

  static OnasComponentTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<OnasComponentTokens>();
    if (ext != null) return ext;
    final brightness = Theme.of(context).brightness;
    return OnasComponentTokens.forPalette(
      OnasThemeExtension.of(context),
      ereaderLayout: false,
      isDark: brightness == Brightness.dark,
    );
  }
}

/// Builds Light and Dark [ThemeData] for Onas with accessible touch targets
/// and tabular numerals helpers.
class OnasTheme {
  const OnasTheme._();

  static ThemeData light({
    OnasLightPreset preset = OnasLightPreset.ivoryOnSand,
  }) {
    final palette = OnasPalette.forLightPreset(preset);
    return _build(
      Brightness.light,
      palette,
      ereaderLayout: preset == OnasLightPreset.ereaderCream,
    );
  }

  static ThemeData dark() =>
      _build(Brightness.dark, OnasPalette.dark, ereaderLayout: false);

  /// Applies tabular numerals so timers, speed labels, and telemetry never jitter.
  static TextStyle tabular(TextStyle base) {
    return base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  }

  static ThemeData _build(
    Brightness brightness,
    OnasPalette p, {
    required bool ereaderLayout,
  }) {
    final isDark = brightness == Brightness.dark;
    final controlOutline = isDark
        ? OnasPrimitives.slateControlOutline
        : OnasPrimitives.warmControlOutline;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.secondary,
      onSecondary: isDark ? OnasPrimitives.slateOnAccent : OnasPrimitives.white,
      error: p.destructive,
      onError: isDark ? OnasPrimitives.slateOnAccent : OnasPrimitives.white,
      surface: p.surface,
      onSurface: p.foreground,
      surfaceContainerHighest: isDark
          ? OnasPrimitives.slateSurfaceRaised
          : p.accentSoft,
      onSurfaceVariant: p.primary,
      outline: controlOutline,
      outlineVariant: p.border,
    );
    final components = OnasComponentTokens.forPalette(
      p,
      ereaderLayout: ereaderLayout,
      isDark: isDark,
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
      textButtonTheme: ereaderLayout
          ? TextButtonThemeData(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: p.secondary,
              ),
            )
          : null,
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      extensions: [
        OnasThemeExtension(palette: p),
        components,
      ],
    );
  }
}

enum ReaderViewMode { bookPage, focus }

/// Semantic role used when resolving a typography preset for a widget.
enum ReaderTextRole {
  /// UI chrome, labels, and buttons.
  ui,

  /// Display numerals, headings, and geometric titles.
  display,

  /// Long-form reading prose.
  prose,
}

/// User-selectable Vietnamese-optimized typography presets.
enum ReaderFontFamily {
  /// Clean Vietnamese-first geometric sans for UI and reading (default).
  beVietnamPro(
    'Be Vietnam Pro',
    uiFamily: 'Be Vietnam Pro',
    displayFamily: 'Be Vietnam Pro',
    proseFamily: 'Be Vietnam Pro',
  ),

  /// Outfit geometric display numerals/headings paired with DM Sans body/UI.
  outfitDmSans(
    'Outfit + DM Sans',
    uiFamily: 'DM Sans',
    displayFamily: 'Outfit',
    proseFamily: 'DM Sans',
  ),

  /// Be Vietnam Pro UI chrome paired with Newsreader serif reading prose.
  newsreader(
    'Newsreader',
    uiFamily: 'Be Vietnam Pro',
    displayFamily: 'Be Vietnam Pro',
    proseFamily: 'Newsreader',
  );

  const ReaderFontFamily(
    this.label, {
    required this.uiFamily,
    required this.displayFamily,
    required this.proseFamily,
  });

  final String label;

  /// Preferred family for UI chrome and labels.
  final String uiFamily;

  /// Preferred family for display numerals and headings.
  final String displayFamily;

  /// Preferred family for reading prose.
  final String proseFamily;

  /// Migrates persisted legacy `'sans'` / `'serif'` values and resolves
  /// current enum names. Unknown values fall back to [beVietnamPro].
  static ReaderFontFamily fromStoredValue(String? raw) {
    switch (raw) {
      case 'sans':
        return ReaderFontFamily.beVietnamPro;
      case 'serif':
        return ReaderFontFamily.newsreader;
    }
    for (final family in values) {
      if (family.name == raw) return family;
    }
    return ReaderFontFamily.beVietnamPro;
  }
}

/// Resolves [ReaderFontFamily] presets via `package:google_fonts` with safe
/// system-font fallbacks when the network or asset is unavailable.
abstract final class OnasFontResolver {
  static const List<String> sansFallback = <String>[
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'Noto Sans',
    'sans-serif',
  ];

  static const List<String> serifFallback = <String>[
    'Georgia',
    'Noto Serif',
    'Times New Roman',
    'serif',
  ];

  /// Returns the preferred family name for [family] in the given [role].
  static String preferredFamily(ReaderFontFamily family, ReaderTextRole role) {
    return switch (role) {
      ReaderTextRole.ui => family.uiFamily,
      ReaderTextRole.display => family.displayFamily,
      ReaderTextRole.prose => family.proseFamily,
    };
  }

  static List<String> fallbackFor(String family) {
    return family == 'Newsreader' ? serifFallback : sansFallback;
  }

  /// Resolves [role] for [family], never throwing if GoogleFonts fails.
  ///
  /// When `GoogleFonts.config.allowRuntimeFetching` is `false` (tests and
  /// explicit offline mode) this returns a system-font fallback style without
  /// triggering any asset/network lookup.
  static TextStyle resolve(
    ReaderFontFamily family,
    ReaderTextRole role, {
    TextStyle? base,
  }) {
    final style = base ?? const TextStyle();
    final preferred = preferredFamily(family, role);
    if (!GoogleFonts.config.allowRuntimeFetching) {
      return _fallbackStyle(style, preferred);
    }
    try {
      final TextStyle? loaded = switch (preferred) {
        'Be Vietnam Pro' => GoogleFonts.beVietnamPro(textStyle: style),
        'Outfit' => GoogleFonts.outfit(textStyle: style),
        'DM Sans' => GoogleFonts.dmSans(textStyle: style),
        'Newsreader' => GoogleFonts.newsreader(textStyle: style),
        _ => null,
      };
      if (loaded != null) {
        return loaded.copyWith(
          fontFamilyFallback: <String>[
            ...?loaded.fontFamilyFallback,
            ...fallbackFor(preferred),
          ],
        );
      }
    } catch (_) {
      // Fall through to the system-font fallback below.
    }
    return _fallbackStyle(style, preferred);
  }

  /// UI chrome/labels style for [family].
  static TextStyle ui(ReaderFontFamily family, {TextStyle? base}) =>
      resolve(family, ReaderTextRole.ui, base: base);

  /// Display numerals/headings style for [family].
  static TextStyle display(ReaderFontFamily family, {TextStyle? base}) =>
      resolve(family, ReaderTextRole.display, base: base);

  /// Long-form reading prose style for [family].
  static TextStyle prose(ReaderFontFamily family, {TextStyle? base}) =>
      resolve(family, ReaderTextRole.prose, base: base);

  static TextStyle _fallbackStyle(TextStyle base, String preferred) {
    return base.copyWith(
      fontFamily: preferred,
      fontFamilyFallback: <String>[...fallbackFor(preferred)],
    );
  }
}

/// Manages user-selected [ThemeMode], [OnasLightPreset], and Reader typography.
class ThemeController extends ChangeNotifier {
  ThemeController({
    ThemeMode initialMode = ThemeMode.system,
    OnasLightPreset initialLightPreset = OnasLightPreset.ivoryOnSand,
    ReaderViewMode initialReaderViewMode = ReaderViewMode.bookPage,
    ReaderFontFamily initialReaderFontFamily = ReaderFontFamily.beVietnamPro,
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
