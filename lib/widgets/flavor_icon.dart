import 'package:flutter/material.dart';
import '../core/flavors.dart';

/// Reusable widget for displaying an app icon corresponding to a specific [Flavor].
class FlavorIcon extends StatelessWidget {
  final Flavor flavor;
  final double size;
  final double? borderRadius;
  final bool showBorder;

  const FlavorIcon({
    super.key,
    required this.flavor,
    this.size = 28,
    this.borderRadius,
    this.showBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? (size * 0.24).clamp(4.0, 14.0);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: showBorder
            ? Border.all(
                color: flavor.brandColor.withValues(alpha: 0.35),
                width: 1.2,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: flavor.brandColor.withValues(alpha: 0.12),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius > 1 ? radius - 1 : radius),
        child: Image.asset(
          flavor.iconAssetPath,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: flavor.brandColor.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Icon(
              flavor.gemStyle ? Icons.diamond_rounded : Icons.grid_on_rounded,
              size: size * 0.55,
              color: flavor.brandColor,
            ),
          ),
        ),
      ),
    );
  }
}
