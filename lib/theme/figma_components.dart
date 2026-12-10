import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'figma_design_tokens.dart';

/// Production-ready Reusable Component Library built from Figma Specs.
class FigmaButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isFullWidth;
  final bool isGradient;
  final bool isOutlined;

  const FigmaButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.isLoading = false,
    this.isFullWidth = true,
    this.isGradient = true,
    this.isOutlined = false,
  });

  @override
  Widget build(BuildContext context) {
    Widget childRow = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading) ...[
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
          ),
          const SizedBox(width: 8),
        ] else if (icon != null) ...[
          Icon(icon, size: 18, color: isOutlined ? AppColors.primary : Colors.white),
          const SizedBox(width: 8),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: isOutlined ? AppColors.primary : Colors.white,
          ),
        ),
      ],
    );

    if (isOutlined) {
      return OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: AppColors.primary, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: FigmaTokens.borderRadiusMedium),
        ),
        onPressed: isLoading ? null : onPressed,
        child: childRow,
      );
    }

    Widget container = Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        gradient: isGradient ? FigmaTokens.brandGradient : null,
        color: isGradient ? null : AppColors.primary,
        borderRadius: FigmaTokens.borderRadiusMedium,
        boxShadow: onPressed != null ? FigmaTokens.shadowBrand : null,
      ),
      child: childRow,
    );

    return InkWell(
      borderRadius: FigmaTokens.borderRadiusMedium,
      onTap: isLoading ? null : onPressed,
      child: isFullWidth ? SizedBox(width: double.infinity, child: Center(child: container)) : container,
    );
  }
}

/// Figma Surface Card Component
class FigmaCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final bool hasBorder;

  const FigmaCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.hasBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: FigmaTokens.borderRadiusLarge,
        border: hasBorder
            ? Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.35))
            : null,
        boxShadow: FigmaTokens.shadowSoft,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: FigmaTokens.borderRadiusLarge,
        child: InkWell(
          borderRadius: FigmaTokens.borderRadiusLarge,
          onTap: onTap,
          child: Padding(
            padding: padding ?? const EdgeInsets.all(FigmaTokens.space16),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Figma Profile Avatar with Gradient Ring & Online Badge
class FigmaAvatar extends StatelessWidget {
  final String? url;
  final String name;
  final double radius;
  final bool isOnline;

  const FigmaAvatar({
    super.key,
    this.url,
    required this.name,
    this.radius = 24,
    this.isOnline = false,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';
    final hasUrl = url != null && url!.trim().isNotEmpty;

    final fallback = Text(
      initial,
      style: TextStyle(
        color: AppColors.primary,
        fontWeight: FontWeight.bold,
        fontSize: radius * 0.8,
      ),
    );

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        Container(
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(
            gradient: FigmaTokens.brandGradient,
            shape: BoxShape.circle,
          ),
          child: CircleAvatar(
            radius: radius,
            backgroundColor: Theme.of(context).cardColor,
            child: hasUrl
                ? ClipOval(
                    child: Image.network(
                      url!.trim(),
                      width: radius * 2,
                      height: radius * 2,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => fallback,
                    ),
                  )
                : fallback,
          ),
        ),
        if (isOnline)
          Positioned(
            right: 2,
            bottom: 2,
            child: Container(
              width: radius * 0.5,
              height: radius * 0.5,
              decoration: BoxDecoration(
                color: AppColors.onlineGreen,
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).cardColor, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}
