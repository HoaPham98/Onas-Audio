import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/onas_theme.dart';

/// Prototype-matched Variant A corner radius scrub: keeps the full sheet top
/// radius through the first 75% of the collapse, then scrubs linearly to 0
/// over the final 25% so the sheet docks flush below `EreaderTopChrome`.
double ereaderSheetTopRadiusForCollapse(
  double sheetRadius,
  double collapseProgress,
) {
  final scrub = ((collapseProgress - 0.75) / 0.25).clamp(0.0, 1.0);
  return sheetRadius * (1.0 - scrub);
}

/// Clips the top corners of an E.reader sheet with a smooth 200ms transition
/// so fast mouse-wheel ticks or flings visibly animate `28dp <-> 0dp`.
class EreaderAnimatedSheetClip extends StatelessWidget {
  const EreaderAnimatedSheetClip({
    super.key,
    this.clipKey,
    required this.radius,
    required this.child,
  });

  final Key? clipKey;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: radius),
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, animatedRadius, child) {
        return ClipRRect(
          key: clipKey,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(animatedRadius),
          ),
          child: child,
        );
      },
    );
  }
}

/// Vector-only painter for the signature *E.reader* decorative composition:
/// a solid coral orb, a thin coral ring, and a white inner arc.
class EreaderOrbPainter extends CustomPainter {
  const EreaderOrbPainter({
    this.orbColor = OnasPrimitives.coral500,
    this.ringColor = OnasPrimitives.coral500,
    this.arcColor = OnasPrimitives.arcWhite,
  });

  final Color orbColor;
  final Color ringColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    final shortest = size.shortestSide;
    if (shortest <= 0) return;

    final ringCenter = Offset(size.width * 0.43, size.height * 0.43);
    final ringRadius = shortest * 0.43;
    final ringPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, shortest * 0.008)
      ..isAntiAlias = true;
    canvas.drawCircle(ringCenter, ringRadius, ringPaint);

    final orbCenter = Offset(size.width * 0.59, size.height * 0.56);
    final orbRadius = shortest * 0.34;
    final orbPaint = Paint()
      ..color = orbColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(orbCenter, orbRadius, orbPaint);

    final arcRect = Rect.fromCircle(
      center: orbCenter,
      radius: orbRadius * 0.66,
    );
    final arcPaint = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, shortest * 0.008)
      ..isAntiAlias = true;
    canvas.drawArc(arcRect, -math.pi * 0.92, math.pi * 0.86, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant EreaderOrbPainter oldDelegate) {
    return oldDelegate.orbColor != orbColor ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.arcColor != arcColor;
  }
}

/// Vector-only herringbone zigzag corner badge clipped to a circle.
class HerringboneBadgePainter extends CustomPainter {
  const HerringboneBadgePainter({
    this.strokeColor = OnasPrimitives.patternStroke,
    this.opacity = 0.72,
    this.tileSize = 14,
    this.strokeWidth = 1.3,
  });

  final Color strokeColor;
  final double opacity;
  final double tileSize;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final shortest = size.shortestSide;
    if (shortest <= 0 || tileSize <= 0) return;
    final radius = shortest / 2;
    final clipPath = Path()
      ..addOval(
        Rect.fromCircle(
          center: size.center(Offset.zero),
          radius: radius * 0.975,
        ),
      );
    canvas.save();
    canvas.clipPath(clipPath);

    final paint = Paint()
      ..color = strokeColor.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final half = tileSize / 2;
    for (double y = -tileSize; y < size.height + tileSize; y += tileSize) {
      for (double x = -tileSize; x < size.width + tileSize; x += tileSize) {
        final path = Path()
          ..moveTo(x, y + half)
          ..lineTo(x + half, y)
          ..lineTo(x + tileSize, y + half)
          ..moveTo(x, y + tileSize)
          ..lineTo(x + half, y + half)
          ..lineTo(x + tileSize, y + tileSize);
        canvas.drawPath(path, paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HerringboneBadgePainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.opacity != opacity ||
        oldDelegate.tileSize != tileSize ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

/// Decorative coral orb composition, wrapped in [RepaintBoundary] and hidden
/// from the semantics tree.
class EreaderOrb extends StatelessWidget {
  const EreaderOrb({
    super.key,
    this.size = 160,
    this.orbColor,
    this.ringColor,
    this.arcColor,
  });

  final double size;
  final Color? orbColor;
  final Color? ringColor;
  final Color? arcColor;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: EreaderOrbPainter(
              orbColor: orbColor ?? palette.accent,
              ringColor: ringColor ?? palette.accent,
              arcColor: arcColor ?? OnasPrimitives.arcWhite,
            ),
          ),
        ),
      ),
    );
  }
}

/// Decorative herringbone circular zigzag badge, wrapped in
/// [RepaintBoundary] and excluded from semantics.
class EreaderHerringboneBadge extends StatelessWidget {
  const EreaderHerringboneBadge({
    super.key,
    this.size = 80,
    this.strokeColor,
    this.opacity = 0.72,
    this.tileSize = 14,
    this.strokeWidth = 1.3,
  });

  final double size;
  final Color? strokeColor;
  final double opacity;
  final double tileSize;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = OnasComponentTokens.of(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: HerringboneBadgePainter(
              strokeColor: strokeColor ?? tokens.readerSheetHairline,
              opacity: opacity,
              tileSize: tileSize,
              strokeWidth: strokeWidth,
            ),
          ),
        ),
      ),
    );
  }
}

/// A vector hairline used by the 2-hairline E.reader top chrome.
class EreaderHairline extends StatelessWidget {
  const EreaderHairline({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final lineColor = color ?? OnasComponentTokens.of(context).chromeHairline;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          height: 1,
          width: double.infinity,
          child: ColoredBox(color: lineColor),
        ),
      ),
    );
  }
}

/// Shared E.reader top chrome: a primary brand row and an optional contextual
/// secondary row, each closed by its own hairline (2-hairline chrome).
class EreaderTopChrome extends StatelessWidget {
  const EreaderTopChrome({super.key, required this.primary, this.secondary});

  final Widget primary;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final tokens = OnasComponentTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: primary,
            ),
          ),
          EreaderHairline(
            key: const ValueKey<String>('ereaderChromeHairlinePrimary'),
            color: tokens.chromeHairline,
          ),
          if (secondary != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: secondary!,
              ),
            ),
            EreaderHairline(
              key: const ValueKey<String>('ereaderChromeHairlineSecondary'),
              color: tokens.chromeHairline,
            ),
          ],
        ],
      ),
    );
  }
}

/// `Onas.reader` wordmark rendered with the selected UI font preset.
class EreaderBrand extends StatelessWidget {
  const EreaderBrand({
    super.key,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
    this.label = 'Onas.reader',
  });

  final ReaderFontFamily fontFamily;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final base =
        Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: palette.foreground,
          letterSpacing: -0.1,
        ) ??
        TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: palette.foreground,
        );
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: OnasFontResolver.ui(fontFamily, base: base),
    );
  }
}

/// Compact E.reader top navigation: Library / Read & Listen / Settings.
class EreaderNavTabs extends StatelessWidget {
  const EreaderNavTabs({
    super.key,
    required this.activeTab,
    required this.onSelectTab,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  /// `0 = Library`, `1 = Reader`, `2 = Settings`.
  final int activeTab;
  final ValueChanged<int>? onSelectTab;
  final ReaderFontFamily fontFamily;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final select = onSelectTab;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _EreaderNavLabel(
            key: const Key('ereaderNavLibrary'),
            label: 'Thư viện',
            selected: activeTab == 0,
            fontFamily: fontFamily,
            palette: palette,
            onTap: select == null ? null : () => select(0),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: _EreaderNavLabel(
            key: const Key('ereaderNavReader'),
            label: 'Đọc & Nghe',
            selected: activeTab == 1,
            fontFamily: fontFamily,
            palette: palette,
            onTap: select == null ? null : () => select(1),
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          selected: activeTab == 2,
          enabled: select != null,
          label: 'Cài đặt',
          child: IconButton(
            key: const Key('ereaderNavSettings'),
            tooltip: 'Cài đặt',
            onPressed: select == null ? null : () => select(2),
            color: activeTab == 2 ? palette.secondary : palette.foreground,
            icon: Icon(
              activeTab == 2 ? Icons.settings_rounded : Icons.settings_outlined,
            ),
          ),
        ),
      ],
    );
  }
}

class _EreaderNavLabel extends StatelessWidget {
  const _EreaderNavLabel({
    super.key,
    required this.label,
    required this.selected,
    required this.fontFamily,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final ReaderFontFamily fontFamily;
  final OnasPalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final base =
        Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? palette.secondary : palette.foreground,
        ) ??
        TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? palette.secondary : palette.foreground,
        );
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(OnasPrimitives.radiusControl),
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? palette.secondary : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OnasFontResolver.ui(fontFamily, base: base),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
