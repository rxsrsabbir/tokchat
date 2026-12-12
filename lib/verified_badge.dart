import 'package:flutter/material.dart';

class VerifiedBadge extends StatelessWidget {
  final String? badgeType;
  final double size;

  const VerifiedBadge({Key? key, this.badgeType, this.size = 18}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    String? assetPath;
    if (badgeType == 'owner') {
      assetPath = 'badge_owner.png';
    } else if (badgeType == 'blue') {
      assetPath = 'badge_blue.png';
    } else if (badgeType == 'queen') {
      assetPath = 'badge_queen.png';
    } else if (badgeType == 'queen_t') {
      assetPath = 'badge_queen_t.png';
    }

    if (assetPath == null) return const SizedBox.shrink();

    final double displaySize = badgeType == 'blue' ? size : size + 3;

    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Image.asset(
        assetPath,
        width: displaySize,
        height: displaySize,
        fit: BoxFit.contain,
      ),
    );
  }
}
