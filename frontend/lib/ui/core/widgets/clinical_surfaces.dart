import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Decorative ambient aurora/grid background that adds visual depth without
/// affecting semantics or text contrast.
class ClinicalAmbientBackdrop extends StatelessWidget {
  final Widget child;

  const ClinicalAmbientBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ColoredBox(
      color: tokens.canvasBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _AmbientMeshPainter(
                  glowTeal: tokens.accentGlow.withValues(
                    alpha: isDark ? 0.09 : 0.08,
                  ),
                  glowBlue: const Color(
                    0xFF0284C7,
                  ).withValues(alpha: isDark ? 0.08 : 0.06),
                  gridColor: tokens.subtleBorder.withValues(
                    alpha: isDark ? 0.22 : 0.35,
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _AmbientMeshPainter extends CustomPainter {
  final Color glowTeal;
  final Color glowBlue;
  final Color gridColor;

  const _AmbientMeshPainter({
    required this.glowTeal,
    required this.glowBlue,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final topGlow = Paint()
      ..shader =
          RadialGradient(
            colors: [glowTeal, glowTeal.withValues(alpha: 0)],
          ).createShader(
            Rect.fromCircle(
              center: Offset(size.width * 0.15, size.height * 0.12),
              radius: size.shortestSide * 0.55,
            ),
          );
    canvas.drawRect(Offset.zero & size, topGlow);

    final bottomGlow = Paint()
      ..shader =
          RadialGradient(
            colors: [glowBlue, glowBlue.withValues(alpha: 0)],
          ).createShader(
            Rect.fromCircle(
              center: Offset(size.width * 0.88, size.height * 0.85),
              radius: size.shortestSide * 0.6,
            ),
          );
    canvas.drawRect(Offset.zero & size, bottomGlow);

    // Subtle clinical dot matrix in corners
    final dotPaint = Paint()
      ..color = gridColor
      ..style = PaintingStyle.fill;
    const step = 28.0;
    for (var x = step; x < size.width; x += step) {
      for (var y = step; y < size.height; y += step) {
        if ((x + y) % 56 == 0) {
          canvas.drawCircle(Offset(x, y), 1.0, dotPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientMeshPainter oldDelegate) {
    return oldDelegate.glowTeal != glowTeal ||
        oldDelegate.glowBlue != glowBlue ||
        oldDelegate.gridColor != gridColor;
  }
}

/// Glowing gradient MediAssist emblem with medical pulse motif.
class MediAssistBrandMark extends StatelessWidget {
  final double size;
  final double iconSize;

  const MediAssistBrandMark({super.key, this.size = 48, this.iconSize = 24});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: tokens.heroGradient,
          borderRadius: BorderRadius.circular(size * 0.32),
          boxShadow: [
            BoxShadow(
              color: tokens.heroGradientStart.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Icon(
          Icons.monitor_heart_rounded,
          color: Colors.white,
          size: iconSize,
        ),
      ),
    );
  }
}

/// Accessible 48x48dp Theme Mode cycle button (System -> Light -> Dark).
class ThemeModeCycleButton extends StatelessWidget {
  const ThemeModeCycleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = ThemeModeScope.maybeOf(context);
    if (controller == null) {
      return const SizedBox.shrink();
    }

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: controller,
      builder: (context, mode, _) {
        final (icon, label) = switch (mode) {
          ThemeMode.system => (Icons.brightness_auto_rounded, 'System theme'),
          ThemeMode.light => (Icons.light_mode_rounded, 'Light theme'),
          ThemeMode.dark => (Icons.dark_mode_rounded, 'Dark theme'),
        };
        final tooltip = '$label — tap to switch appearance';
        return IconButton.outlined(
          key: const Key('theme_mode_button'),
          tooltip: tooltip,
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: controller.cycle,
          icon: Icon(icon, size: 20),
        );
      },
    );
  }
}
