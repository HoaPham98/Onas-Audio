import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/layout/onas_adaptive_layout.dart';
import 'package:onas_app/theme/onas_theme.dart';

double _contrastRatio(Color a, Color b) {
  double lum(Color c) => c.computeLuminance();
  final l1 = math.max(lum(a), lum(b));
  final l2 = math.min(lum(a), lum(b));
  return (l1 + 0.05) / (l2 + 0.05);
}

void main() {
  group('OnasTheme & ThemeController', () {
    test('all light presets and dark palette meet >= 4.5:1 contrast', () {
      for (final preset in OnasLightPreset.values) {
        final p = OnasPalette.forLightPreset(preset);
        expect(
          _contrastRatio(p.foreground, p.background),
          greaterThanOrEqualTo(4.5),
          reason: '${preset.label} foreground/background contrast',
        );
        expect(
          _contrastRatio(p.foreground, p.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${preset.label} foreground/surface contrast',
        );
        expect(
          _contrastRatio(p.onAccent, p.accent),
          greaterThanOrEqualTo(4.5),
          reason: '${preset.label} onAccent/accent contrast',
        );
      }
      expect(
        _contrastRatio(
          OnasPalette.dark.foreground,
          OnasPalette.dark.background,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(OnasPalette.dark.foreground, OnasPalette.dark.surface),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('ThemeController updates ThemeMode and OnasLightPreset', () {
      final ctrl = ThemeController(initialMode: ThemeMode.system);
      var notifications = 0;
      ctrl.addListener(() => notifications++);

      ctrl.setThemeMode(ThemeMode.system);
      expect(notifications, 0);

      ctrl.setThemeMode(ThemeMode.dark);
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(notifications, 1);

      ctrl.setLightPreset(OnasLightPreset.tonalStone, activateLight: true);
      expect(ctrl.lightPreset, OnasLightPreset.tonalStone);
      expect(ctrl.themeMode, ThemeMode.light);
      expect(notifications, 2);
    });
  });

  group('OnasAdaptiveSpec & OnasTwoPane', () {
    test('resolves compact, medium, expanded, and short-landscape', () {
      final compact = OnasAdaptiveSpec.resolve(
        constraints: const BoxConstraints.tightFor(width: 375, height: 812),
        displayFeatures: const [],
      );
      expect(compact.sizeClass, OnasWindowSizeClass.compact);
      expect(compact.isShortLandscape, isFalse);

      final shortLandscape = OnasAdaptiveSpec.resolve(
        constraints: const BoxConstraints.tightFor(width: 812, height: 375),
        displayFeatures: const [],
      );
      expect(shortLandscape.sizeClass, OnasWindowSizeClass.medium);
      expect(shortLandscape.isShortLandscape, isTrue);

      final expanded = OnasAdaptiveSpec.resolve(
        constraints: const BoxConstraints.tightFor(width: 1440, height: 900),
        displayFeatures: const [],
      );
      expect(expanded.sizeClass, OnasWindowSizeClass.expanded);
      expect(expanded.isExpanded, isTrue);
    });

    test('detects vertical flat hinge and horizontal half-opened hinge', () {
      const verticalHinge = DisplayFeature(
        bounds: Rect.fromLTWH(410, 0, 20, 900),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      final flatSpec = OnasAdaptiveSpec.resolve(
        constraints: const BoxConstraints.tightFor(width: 840, height: 900),
        displayFeatures: const [verticalHinge],
      );
      expect(flatSpec.verticalHinge, isNotNull);
      expect(flatSpec.isTabletop, isFalse);

      const tabletopHinge = DisplayFeature(
        bounds: Rect.fromLTWH(0, 440, 840, 20),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      );
      final tabletopSpec = OnasAdaptiveSpec.resolve(
        constraints: const BoxConstraints.tightFor(width: 840, height: 900),
        displayFeatures: const [tabletopHinge],
      );
      expect(tabletopSpec.isTabletop, isTrue);
      expect(tabletopSpec.horizontalHalfOpenedHinge, isNotNull);
    });

    testWidgets('OnasTwoPane splits around vertical hinge bounds', (
      tester,
    ) async {
      const hinge = DisplayFeature(
        bounds: Rect.fromLTWH(380, 0, 24, 800),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      final spec = OnasAdaptiveSpec.resolve(
        constraints: const BoxConstraints.tightFor(width: 800, height: 800),
        displayFeatures: const [hinge],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 800,
            child: OnasTwoPane(
              spec: spec,
              startPane: const Text('LEFT'),
              endPane: const Text('RIGHT'),
            ),
          ),
        ),
      );

      final leftRect = tester.getRect(find.text('LEFT'));
      final rightRect = tester.getRect(find.text('RIGHT'));
      expect(leftRect.right, lessThanOrEqualTo(380));
      expect(rightRect.left, greaterThanOrEqualTo(404));
    });
  });
}
