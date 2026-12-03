import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';

/// Responsive width breakpoints aligned with Material 3 & Onas UI spec.
enum OnasWindowSizeClass {
  /// Mobile portrait (`< 600dp`).
  compact,

  /// Phone landscape, small tablet, or unfolded square (`600..839dp`).
  medium,

  /// Tablet landscape or desktop (`>= 840dp`).
  expanded,
}

/// Resolved adaptive posture combining viewport dimensions and foldable hinges.
@immutable
class OnasAdaptiveSpec {
  const OnasAdaptiveSpec({
    required this.sizeClass,
    required this.width,
    required this.height,
    required this.isShortLandscape,
    required this.verticalHinge,
    required this.horizontalHalfOpenedHinge,
  });

  final OnasWindowSizeClass sizeClass;
  final double width;
  final double height;
  final bool isShortLandscape;
  final DisplayFeature? verticalHinge;
  final DisplayFeature? horizontalHalfOpenedHinge;

  bool get isCompact => sizeClass == OnasWindowSizeClass.compact;
  bool get isMedium => sizeClass == OnasWindowSizeClass.medium;
  bool get isExpanded => sizeClass == OnasWindowSizeClass.expanded;
  bool get hasVerticalSplit => verticalHinge != null || isExpanded;
  bool get isTabletop => horizontalHalfOpenedHinge != null;

  /// Resolves adaptive layout metrics from [BoxConstraints] and [DisplayFeature]s.
  factory OnasAdaptiveSpec.resolve({
    required BoxConstraints constraints,
    required List<DisplayFeature> displayFeatures,
  }) {
    final width = constraints.maxWidth;
    final height = constraints.maxHeight;

    final sizeClass = width < 600
        ? OnasWindowSizeClass.compact
        : width < 840
        ? OnasWindowSizeClass.medium
        : OnasWindowSizeClass.expanded;

    DisplayFeature? verticalHinge;
    DisplayFeature? horizontalHalfOpenedHinge;

    for (final feature in displayFeatures) {
      final isFoldOrHinge =
          feature.type == DisplayFeatureType.hinge ||
          feature.type == DisplayFeatureType.fold;
      if (!isFoldOrHinge) continue;

      final bounds = feature.bounds;
      final isVertical = bounds.height >= bounds.width && bounds.left > 0;
      final isHorizontal = bounds.width > bounds.height && bounds.top > 0;

      if (isVertical &&
          (feature.state == DisplayFeatureState.postureFlat ||
              feature.state == DisplayFeatureState.unknown)) {
        verticalHinge ??= feature;
      } else if (isHorizontal &&
          feature.state == DisplayFeatureState.postureHalfOpened) {
        horizontalHalfOpenedHinge ??= feature;
      }
    }

    return OnasAdaptiveSpec(
      sizeClass: sizeClass,
      width: width,
      height: height,
      isShortLandscape: width >= 560 && height < 500,
      verticalHinge: verticalHinge,
      horizontalHalfOpenedHinge: horizontalHalfOpenedHinge,
    );
  }
}

/// Renders either a hinge-aware horizontal split, a desktop/tablet Master-Detail
/// split, or a single primary pane on smaller viewports.
class OnasTwoPane extends StatelessWidget {
  const OnasTwoPane({
    super.key,
    required this.spec,
    required this.startPane,
    required this.endPane,
    this.startPaneFraction = 0.36,
    this.minStartPaneWidth = 280,
    this.maxStartPaneWidth = 380,
  });

  final OnasAdaptiveSpec spec;
  final Widget startPane;
  final Widget endPane;
  final double startPaneFraction;
  final double minStartPaneWidth;
  final double maxStartPaneWidth;

  @override
  Widget build(BuildContext context) {
    final hinge = spec.verticalHinge;
    if (hinge != null) {
      return LayoutBuilder(
        builder: (context, paneConstraints) {
          final screenWidth = MediaQuery.sizeOf(context).width;
          final paneWidth = paneConstraints.maxWidth;
          final leftChromeWidth = (screenWidth - paneWidth).clamp(
            0.0,
            screenWidth,
          );
          final leftWidth = (hinge.bounds.left - leftChromeWidth).clamp(
            0.0,
            paneWidth,
          );
          final hingeGap = hinge.bounds.width.clamp(0.0, paneWidth - leftWidth);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: leftWidth, child: startPane),
              SizedBox(width: hingeGap),
              Expanded(child: endPane),
            ],
          );
        },
      );
    }

    if (spec.isExpanded) {
      final computedLeft = (spec.width * startPaneFraction).clamp(
        minStartPaneWidth,
        maxStartPaneWidth,
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: computedLeft, child: startPane),
          const VerticalDivider(width: 1),
          Expanded(child: endPane),
        ],
      );
    }

    return endPane;
  }
}
