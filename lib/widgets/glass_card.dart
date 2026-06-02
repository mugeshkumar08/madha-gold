// lib/widgets/glass_card.dart

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? borderRadius;
  final Color? borderColor;
  final Color? backgroundColor;
  final VoidCallback? onTap;
  final bool goldGlow;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius,
    this.borderColor,
    this.backgroundColor,
    this.onTap,
    this.goldGlow = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final br = borderRadius ?? 18.0;

    final bg = backgroundColor ??
        (isDark ? const Color(0x0EFFFFFF) : Colors.white);
    final border = borderColor ??
        (isDark ? AppColors.borderGlass : AppColors.lBorderGlass);

    Widget card = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(br),
        border: Border.all(color: border, width: 1),
        boxShadow: goldGlow
            ? [
                BoxShadow(
                  color: AppColors.gold400.withOpacity(0.14),
                  blurRadius: 28,
                  spreadRadius: -4,
                ),
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.35 : 0.1),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.3 : 0.07),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      padding: padding ?? const EdgeInsets.all(16),
      child: child,
    );

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(br),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(br),
          splashColor: AppColors.gold400.withOpacity(0.1),
          highlightColor: AppColors.gold400.withOpacity(0.05),
          child: card,
        ),
      );
    }
    return card;
  }
}
