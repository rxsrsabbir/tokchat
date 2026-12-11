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

    final double displaySize = badgeType == 'blue' ? size : size + 2;

    Widget img = Image.asset(
      assetPath,
      width: displaySize,
      height: displaySize,
      fit: BoxFit.contain,
    );

    if (badgeType != 'blue') {
      img = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          1.35, 0, 0, 0, -25,
          0, 1.35, 0, 0, -25,
          0, 0, 1.35, 0, -25,
          1.4, 1.4, 1.4, 0, -60,
        ]),
        child: img,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: img,
    );
  }
}
