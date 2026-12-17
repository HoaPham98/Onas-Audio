import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:onas_app/theme/onas_theme.dart';

double _contrastRatio(Color a, Color b) {
  double lum(Color c) => c.computeLuminance();
  final l1 = math.max(lum(a), lum(b));
  final l2 = math.min(lum(a), lum(b));
  return (l1 + 0.05) / (l2 + 0.05);
}

void main() {
  setUpAll(() {
    // Tests must never fetch fonts from the network.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('OnasPrimitives & semantic layers', () {
    test('exposes documented raw palette, radius, and spacing scales', () {
      expect(OnasPrimitives.cream200, const Color(0xFFF5ECE2));
      expect(OnasPrimitives.charcoal700, const Color(0xFF4A4A4A));
      expect(OnasPrimitives.coral500, const Color(0xFFDF5149));
      expect(OnasPrimitives.ink800, const Color(0xFF3D3D3D));
      expect(OnasPrimitives.ghost300, const Color(0xFFDEC2B8));
      expect(OnasPrimitives.hairlineDark, const Color(0xFF3D3D3D));
      expect(OnasPrimitives.hairlineLight, const Color(0xFF8A8A8A));

      expect(OnasPrimitives.radiusSheet, 28.0);
      expect(OnasPrimitives.radiusCard, 24.0);
      expect(OnasPrimitives.radiusPill, 999.0);
      expect(
        [
          OnasPrimitives.space4,
          OnasPrimitives.space8,
          OnasPrimitives.space12,
          OnasPrimitives.space16,
          OnasPrimitives.space24,
          OnasPrimitives.space32,
        ],
        [4.0, 8.0, 12.0, 16.0, 24.0, 32.0],
      );
    });

    test('maps E.reader Cream and Dark semantic roles to primitive tokens', () {
      const p = OnasPalette.ereaderCream;
      expect(OnasPalette.light, p);
      expect(p.background, OnasPrimitives.cream200);
      expect(p.sheetSurface, OnasPrimitives.charcoal700);
      expect(p.onSheetSurface, OnasPrimitives.inkLight);
      expect(p.foreground, OnasPrimitives.ink800);
      expect(p.accent, OnasPrimitives.coral500);
      expect(p.ghostText, OnasPrimitives.ghost300);
      expect(p.border, OnasPrimitives.ghost300);

      const d = OnasPalette.ereaderDark;
      expect(OnasPalette.dark, d);
      expect(d.background, OnasPrimitives.obsidianCanvas);
      expect(d.surface, OnasPrimitives.obsidianSurface);
      expect(d.sheetSurface, OnasPrimitives.obsidianSurfaceRaised);
      expect(d.onSheetSurface, OnasPrimitives.obsidianInk);
      expect(d.foreground, OnasPrimitives.obsidianInk);
      expect(d.accent, OnasPrimitives.coral500);
    });

    test('resolves font names with legacy migration', () {
      expect(ReaderFontFamily.values.length, 3);
      expect(ReaderFontFamily.beVietnamPro.label, 'Be Vietnam Pro');
      expect(ReaderFontFamily.outfitDmSans.label, 'Outfit + DM Sans');
      expect(ReaderFontFamily.newsreader.label, 'Newsreader');

      expect(
        ReaderFontFamily.fromStoredValue('sans'),
        ReaderFontFamily.beVietnamPro,
      );
      expect(
        ReaderFontFamily.fromStoredValue('serif'),
        ReaderFontFamily.newsreader,
      );
      expect(
        ReaderFontFamily.fromStoredValue('beVietnamPro'),
        ReaderFontFamily.beVietnamPro,
      );
      expect(
        ReaderFontFamily.fromStoredValue('outfitDmSans'),
        ReaderFontFamily.outfitDmSans,
      );
      expect(
        ReaderFontFamily.fromStoredValue('newsreader'),
        ReaderFontFamily.newsreader,
      );
      expect(
        ReaderFontFamily.fromStoredValue('unknown'),
        ReaderFontFamily.beVietnamPro,
      );
      expect(
        ReaderFontFamily.fromStoredValue(null),
        ReaderFontFamily.beVietnamPro,
      );
    });
  });

  group('OnasTheme contrast', () {
    test('E.reader Light and Dark palettes meet >= 4.5:1 text contrast', () {
      for (final p in [OnasPalette.ereaderCream, OnasPalette.ereaderDark]) {
        expect(
          _contrastRatio(p.foreground, p.background),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(p.foreground, p.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(p.onSheetSurface, p.sheetSurface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(p.secondary, p.background),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(p.primary, p.background),
          greaterThanOrEqualTo(4.5),
        );
        expect(_contrastRatio(p.primary, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(p.secondary, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      }
    });

    test('E.reader sheet text and highlight tokens meet >= 4.5:1 in Light and Dark', () {
      for (final theme in [OnasTheme.light(), OnasTheme.dark()]) {
        final tokens = theme.extension<OnasComponentTokens>()!;
        expect(
          _contrastRatio(tokens.readerSheetText, tokens.readerSheetBg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.readerSheetBody, tokens.readerSheetBg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.readerSheetAccent, tokens.readerSheetBg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(
            tokens.readerSheetHighlightFg,
            tokens.readerSheetHighlightBg,
          ),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  group('OnasComponentTokens resolution', () {
    test('E.reader Cream resolves layered charcoal sheet component tokens', () {
      final theme = OnasTheme.light();
      expect(
        theme.extension<OnasThemeExtension>()!.palette,
        OnasPalette.ereaderCream,
      );
      final tokens = theme.extension<OnasComponentTokens>()!;

      expect(tokens.usesEreaderLayout, isTrue);
      expect(tokens.readerSheetRadius, 28.0);
      expect(tokens.readerSheetBg, OnasPrimitives.charcoal700);
      expect(tokens.readerSheetText, OnasPrimitives.inkLight);
      expect(tokens.readerSheetBody, OnasPrimitives.bodyLight);
      expect(tokens.readerSheetAccent, OnasPrimitives.coralPale);
      expect(tokens.readerToolbarDivider, OnasPrimitives.hairlineLight);
      expect(tokens.readerSheetHairline, OnasPrimitives.hairlineLight);
      expect(tokens.readerSheetHighlightBg, OnasPrimitives.coralHighlight);
      expect(tokens.readerSheetHighlightFg, OnasPrimitives.inkLight);
      expect(tokens.audioScrubberTrack, OnasPrimitives.scrubberTrackOnCharcoal);
      expect(tokens.audioScrubberFill, OnasPrimitives.coral500);
      expect(tokens.audioPlayButtonBg, OnasPrimitives.coral500);
      expect(tokens.audioPlayButtonFg, OnasPrimitives.onCoral);
      expect(tokens.chromeHairline, OnasPrimitives.hairlineDark);
    });

    test('E.reader Dark resolves layered obsidian sheet component tokens', () {
      final dark = OnasTheme.dark();
      expect(
        dark.extension<OnasThemeExtension>()!.palette,
        OnasPalette.ereaderDark,
      );
      final darkTokens = dark.extension<OnasComponentTokens>()!;
      expect(darkTokens.usesEreaderLayout, isTrue);
      expect(darkTokens.readerSheetRadius, 28.0);
      expect(darkTokens.readerSheetBg, OnasPalette.ereaderDark.sheetSurface);
      expect(darkTokens.readerSheetText, OnasPalette.ereaderDark.onSheetSurface);
      expect(darkTokens.audioPlayButtonBg, OnasPalette.ereaderDark.accent);
      expect(darkTokens.chromeHairline, OnasPrimitives.obsidianHairline);
    });

    test('component tokens copyWith and lerp preserve contract', () {
      final tokens = OnasTheme.light().extension<OnasComponentTokens>()!;
      final copied = tokens.copyWith(readerSheetRadius: 12.0);
      expect(copied.readerSheetRadius, 12.0);
      expect(copied.readerSheetBg, tokens.readerSheetBg);
      expect(tokens.lerp(copied, 0.25), same(tokens));
      expect(tokens.lerp(copied, 0.75), same(copied));
    });
  });

  group('OnasFontResolver', () {
    test(
      'maps each preset to Vietnamese-friendly UI/display/prose families',
      () {
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.beVietnamPro,
            ReaderTextRole.ui,
          ),
          'Be Vietnam Pro',
        );
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.beVietnamPro,
            ReaderTextRole.display,
          ),
          'Be Vietnam Pro',
        );
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.beVietnamPro,
            ReaderTextRole.prose,
          ),
          'Be Vietnam Pro',
        );

        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.outfitDmSans,
            ReaderTextRole.ui,
          ),
          'DM Sans',
        );
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.outfitDmSans,
            ReaderTextRole.display,
          ),
          'Outfit',
        );
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.outfitDmSans,
            ReaderTextRole.prose,
          ),
          'DM Sans',
        );

        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.newsreader,
            ReaderTextRole.ui,
          ),
          'Be Vietnam Pro',
        );
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.newsreader,
            ReaderTextRole.display,
          ),
          'Be Vietnam Pro',
        );
        expect(
          OnasFontResolver.preferredFamily(
            ReaderFontFamily.newsreader,
            ReaderTextRole.prose,
          ),
          'Newsreader',
        );
      },
    );

    test('returns safe system fallbacks without runtime fetching', () {
      expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
      for (final family in ReaderFontFamily.values) {
        final base = const TextStyle(fontSize: 17, height: 1.6);
        final ui = OnasFontResolver.ui(family, base: base);
        final display = OnasFontResolver.display(family, base: base);
        final prose = OnasFontResolver.prose(family, base: base);

        expect(ui.fontFamily, family.uiFamily);
        expect(display.fontFamily, family.displayFamily);
        expect(prose.fontFamily, family.proseFamily);
        expect(ui.fontSize, 17);
        expect(display.height, 1.6);
        expect(
          ui.fontFamilyFallback,
          containsAll(OnasFontResolver.sansFallback),
        );
        expect(
          display.fontFamilyFallback,
          containsAll(OnasFontResolver.fallbackFor(family.displayFamily)),
        );
        expect(
          prose.fontFamilyFallback,
          containsAll(OnasFontResolver.fallbackFor(family.proseFamily)),
        );
      }
      expect(
        OnasFontResolver.prose(ReaderFontFamily.newsreader).fontFamily,
        'Newsreader',
      );
      expect(
        OnasFontResolver.prose(ReaderFontFamily.newsreader).fontFamilyFallback,
        contains('Georgia'),
      );
    });
  });

  group('ThemeController', () {
    test('defaults to Be Vietnam Pro and persists changes via callbacks', () {
      final modeChanges = <ThemeMode>[];
      final fontChanges = <ReaderFontFamily>[];
      final ctrl = ThemeController(
        onThemeModeChanged: (m) async => modeChanges.add(m),
        onReaderFontFamilyChanged: (f) async => fontChanges.add(f),
      );
      addTearDown(ctrl.dispose);
      var notifications = 0;
      ctrl.addListener(() => notifications++);

      expect(ctrl.readerFontFamily, ReaderFontFamily.beVietnamPro);

      ctrl.setReaderFontFamily(ReaderFontFamily.beVietnamPro);
      expect(notifications, 0);
      ctrl.setReaderFontFamily(ReaderFontFamily.outfitDmSans);
      expect(ctrl.readerFontFamily, ReaderFontFamily.outfitDmSans);
      expect(fontChanges, [ReaderFontFamily.outfitDmSans]);
      ctrl.setReaderFontFamily(ReaderFontFamily.newsreader);
      expect(fontChanges.last, ReaderFontFamily.newsreader);

      ctrl.setThemeMode(ThemeMode.dark);
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(modeChanges, [ThemeMode.dark]);
      expect(notifications, 3);
    });
  });
}
