import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Universal neutral profile avatar used across the application.
/// Renders the authenticated user's uploaded photo if available,
/// and otherwise displays a clean, neutral silhouette icon (never
/// random emojis or forced default photographs).
class UserAvatarWidget extends StatelessWidget {
  final String? photoUrl;
  final double size;
  final Color? backgroundColor;
  final Color? iconColor;
  final Color? borderColor;
  final double borderWidth;

  const UserAvatarWidget({
    super.key,
    this.photoUrl,
    this.size = 44,
    this.backgroundColor,
    this.iconColor,
    this.borderColor,
    this.borderWidth = 1.4,
  });

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? const Color(0xFF164734);
    final fg = iconColor ?? AppColors.quranGold;
    final hasUrl = photoUrl != null && photoUrl!.trim().isNotEmpty;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        border: borderColor != null
            ? Border.all(color: borderColor!, width: borderWidth)
            : Border.all(
                color: fg.withOpacity(0.45),
                width: borderWidth,
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasUrl
          ? Image.network(
              photoUrl!.trim(),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _buildNeutralSilhouette(fg),
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return _buildNeutralSilhouette(fg);
              },
            )
          : _buildNeutralSilhouette(fg),
    );
  }

  Widget _buildNeutralSilhouette(Color fg) {
    return Center(
      child: Icon(
        Icons.person_rounded,
        size: size * 0.56,
        color: fg,
      ),
    );
  }
}
