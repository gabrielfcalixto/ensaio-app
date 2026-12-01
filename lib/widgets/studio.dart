import 'package:flutter/material.dart';

class StudioPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const StudioPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class StudioIcon extends StatelessWidget {
  final Color color;
  final IconData icon;
  final double size;
  final bool filled;

  const StudioIcon({
    super.key,
    required this.color,
    required this.icon,
    this.size = 42,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? color : color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(size * 0.27),
        ),
        child: Icon(
          icon,
          size: size * 0.53,
          color: filled ? Theme.of(context).colorScheme.onPrimary : color,
        ),
      );
}
