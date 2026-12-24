import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/widgets/collections/collection_catalog_row.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_locked_content.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/theme/app_theme.dart';

/// A collection on the wall of covers: its jacket over its title, author,
/// size and price. A click opens it.
class CollectionCoverCard extends ConsumerWidget {
  const CollectionCoverCard({
    super.key,
    required this.collection,
    required this.onOpen,
    required this.onContextMenu,
  });

  static const double coverWidth = 168;

  /// The jacket, two lines of title, the author and the row with the star.
  static double heightFor(BuildContext context) {
    double line(double size) => MediaQuery.textScalerOf(context).scale(size);
    return coverWidth * 1.4 +
        10 +
        (line(14.5) * 2 * 1.3 + line(13) * 1.3).ceil() +
        math.max(28, line(13) * 1.3) +
        2;
  }

  final Collection collection;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onContextMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final locked = watchCollectionLocked(ref, collection);
    final purchases = ref.watch(collectionPurchaseClientProvider);
    final offer = collectionOfferNote(
      collection,
      owned: collectionIsOwned(collection, watchOwnedCollectionIds(ref)),
      sells: purchases.sells,
      usdPrices: purchases.showsUsdPrices,
    );
    final credit = collectionCredit(collection) ?? '';
    final games = collectionGamesLabel(collection.gameCount);
    final note = TextStyle(
      color: colors.metadata,
      fontSize: 13,
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return DesktopKeyboardAction(
      onPress: onOpen,
      excludeChildFocus: false,
      focusRingRadius: 6,
      label: [
        collection.title,
        if (credit.isNotEmpty) 'by $credit',
        games,
        if (locked) collectionLockReason(collection),
        if (offer != null) offer,
      ].join(', '),
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpen,
          onSecondaryTapUp: (details) => onContextMenu(details.globalPosition),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MotionCard(
                borderRadius: 4,
                child: CollectionJacket(
                  coverUrl: collection.coverUrl,
                  kind: collection.kind,
                  width: coverWidth,
                  alignment: Alignment.bottomLeft,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                collection.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.foreground,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
              if (credit.isNotEmpty)
                Text(
                  credit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: note,
                ),
              Row(
                children: [
                  if (locked) ...[
                    DesktopLockGlyph(
                      reason: collectionLockReason(collection),
                      size: 13,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      [games, if (offer != null) offer].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: note,
                    ),
                  ),
                  CollectionStarButton(collection: collection),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
