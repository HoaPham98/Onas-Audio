import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/ereader_chrome.dart';

Future<ByteData> _captureBoundary(WidgetTester tester, Key key) async {
  final data = await tester.runAsync<ByteData?>(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final image = await boundary.toImage(pixelRatio: 1.0);
    try {
      return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      image.dispose();
    }
  });
  expect(data, isNotNull);
  return data!;
}

({int r, int g, int b, int a}) _pixel(ByteData data, int width, int x, int y) {
  final offset = (y * width + x) * 4;
  return (
    r: data.getUint8(offset),
    g: data.getUint8(offset + 1),
    b: data.getUint8(offset + 2),
    a: data.getUint8(offset + 3),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('E.reader decorative painters', () {
    test('shouldRepaint only when visual inputs change', () {
      const orb = EreaderOrbPainter();
      expect(orb.shouldRepaint(const EreaderOrbPainter()), isFalse);
      expect(
        orb.shouldRepaint(
          const EreaderOrbPainter(orbColor: OnasPrimitives.warmAccent),
        ),
        isTrue,
      );
      expect(
        orb.shouldRepaint(
          const EreaderOrbPainter(arcColor: OnasPrimitives.white),
        ),
        isTrue,
      );

      const badge = HerringboneBadgePainter();
      expect(badge.shouldRepaint(const HerringboneBadgePainter()), isFalse);
      expect(
        badge.shouldRepaint(const HerringboneBadgePainter(opacity: 0.5)),
        isTrue,
      );
      expect(
        badge.shouldRepaint(const HerringboneBadgePainter(tileSize: 10)),
        isTrue,
      );
    });

    testWidgets(
      'EreaderOrb renders coral orb pixels behind RepaintBoundary/ExcludeSemantics',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(preset: OnasLightPreset.ereaderCream),
            home: const Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: Key('orbBoundary'),
                  child: EreaderOrb(size: 160),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final orbFinder = find.byType(EreaderOrb);
        expect(orbFinder, findsOneWidget);
        expect(
          find.descendant(
            of: orbFinder,
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: orbFinder,
            matching: find.byType(ExcludeSemantics),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: orbFinder, matching: find.byType(CustomPaint)),
          findsOneWidget,
        );

        final data = await _captureBoundary(tester, const Key('orbBoundary'));
        // Orb center in normalized painter coordinates: (0.59, 0.56) of 160px.
        final center = _pixel(
          data,
          160,
          (160 * 0.59).round(),
          (160 * 0.56).round(),
        );
        expect(center.a, 255);
        expect(center.r, 223);
        expect(center.g, 81);
        expect(center.b, 73);

        var transparentPixels = 0;
        var coloredVariants = <int>{};
        for (var y = 0; y < 160; y++) {
          for (var x = 0; x < 160; x++) {
            final p = _pixel(data, 160, x, y);
            if (p.a == 0) {
              transparentPixels++;
            } else {
              coloredVariants.add((p.r << 16) | (p.g << 8) | p.b);
            }
          }
        }
        expect(transparentPixels, greaterThan(0));
        // Solid coral, translucent white arc, and antialiased ring edges.
        expect(coloredVariants.length, greaterThan(3));
      },
    );

    testWidgets('HerringboneBadge renders clipped circular vector pattern', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: OnasTheme.light(preset: OnasLightPreset.ereaderCream),
          home: const Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: Key('badgeBoundary'),
                child: EreaderHerringboneBadge(size: 80),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final badgeFinder = find.byType(EreaderHerringboneBadge);
      expect(badgeFinder, findsOneWidget);
      expect(
        find.descendant(
          of: badgeFinder,
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: badgeFinder,
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );

      final data = await _captureBoundary(tester, const Key('badgeBoundary'));
      // Circle clip leaves all four corners fully transparent.
      for (final corner in const [(0, 0), (79, 0), (0, 79), (79, 79)]) {
        expect(_pixel(data, 80, corner.$1, corner.$2).a, 0);
      }
      var painted = 0;
      var partialAlpha = 0;
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 80; x++) {
          final p = _pixel(data, 80, x, y);
          if (p.a > 0) painted++;
          if (p.a > 0 && p.a < 255) partialAlpha++;
        }
      }
      // 72% opacity strokes and antialiasing produce partial-alpha pixels.
      expect(painted, greaterThan(500));
      expect(partialAlpha, greaterThan(0));
    });
  });

  group('E.reader 2-hairline top chrome', () {
    testWidgets('renders exactly two hairline rows with vector navigation', (
      tester,
    ) async {
      final selectedTabs = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: OnasTheme.light(preset: OnasLightPreset.ereaderCream),
          home: Scaffold(
            body: EreaderTopChrome(
              primary: Row(
                children: [
                  const EreaderBrand(),
                  const Spacer(),
                  EreaderNavTabs(activeTab: 0, onSelectTab: selectedTabs.add),
                ],
              ),
              secondary: Row(
                children: [
                  IconButton(
                    tooltip: 'Quay lại Thư viện',
                    onPressed: () {},
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const Expanded(child: Text('Chương 1 / 2')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(EreaderTopChrome), findsOneWidget);
      expect(find.byType(EreaderHairline), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey<String>('ereaderChromeHairlinePrimary')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('ereaderChromeHairlineSecondary')),
        findsOneWidget,
      );
      for (final key in const [
        ValueKey<String>('ereaderChromeHairlinePrimary'),
        ValueKey<String>('ereaderChromeHairlineSecondary'),
      ]) {
        expect(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(ExcludeSemantics),
          ),
          findsOneWidget,
        );
        expect(tester.getSize(find.byKey(key)).height, 1.0);
      }

      expect(find.text('Onas.reader'), findsOneWidget);
      expect(find.text('Chương 1 / 2'), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);

      await tester.tap(find.byKey(const Key('ereaderNavReader')));
      await tester.tap(find.byKey(const Key('ereaderNavSettings')));
      await tester.tap(find.byKey(const Key('ereaderNavLibrary')));
      await tester.pump();
      expect(selectedTabs, [1, 2, 0]);

      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('Cài đặt')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('Đọc & Nghe')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('Thư viện')), findsWidgets);
      semantics.dispose();

      // Interactive controls meet the 48dp minimum touch target.
      for (final key in const [
        Key('ereaderNavLibrary'),
        Key('ereaderNavReader'),
        Key('ereaderNavSettings'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('selected nav state and optional secondary row adapt', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: OnasTheme.light(preset: OnasLightPreset.ereaderCream),
          home: const Scaffold(body: EreaderTopChrome(primary: EreaderBrand())),
        ),
      );
      await tester.pump();
      expect(find.byType(EreaderHairline), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('ereaderChromeHairlinePrimary')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
