/// User-facing copy for desktop access decisions.
///
/// Keyed off [DesktopAccessReason.code], never a free-form feature string, so
/// every surface that hits the same rule says the same specific thing. Pure:
/// no widgets, no providers, fully unit-testable.
///
/// Copy rules: name the specific feature or the specific exhausted limit, no
/// em dashes, say less.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/services/toby/toby_label.dart';

@immutable
class DesktopPaywallCopy {
  const DesktopPaywallCopy({
    required this.title,
    this.body = '',
    this.planTitle,
    this.planDetail,
    this.capacityLine,
  });

  /// Short, names the locked thing.
  final String title;

  /// Explanation for a locked view or an account prompt.
  final String body;

  /// Where the plans themselves are visible, lead with the action they
  /// unlock. Only add a line for a restriction or a general plan overview.
  final String? planTitle;
  final String? planDetail;

  /// "10 of 10 saved games used" for quota decisions, else null.
  final String? capacityLine;
}

/// What Premium adds. Reports and storage are UNLIMITED; Botvinnik is a
/// larger DAILY allowance, not unlimited. Keep the two distinct.
const List<String> desktopPremiumIncludes = <String>[
  'Unlimited game reports, saved games, databases and favorite players',
  'Full games from Countrymen, player profiles and the ChessEver database',
  'Explorer past move 10, by player and for set-up positions',
  'Prep, opening trees and engine tournaments',
  'A larger daily Botvinnik allowance',
];

String _plural(int count, String singular, [String? plural]) =>
    count == 1 ? singular : (plural ?? '${singular}s');

String? desktopCapacityLine(DesktopQuotaCapacity? capacity) {
  if (capacity == null) return null;
  final used = capacity.used;
  final limit = capacity.limit;
  switch (capacity.quota) {
    case DesktopQuota.favoritePlayers:
      return '$used of $limit favorite ${_plural(limit, 'player')} used';
    case DesktopQuota.cloudDatabases:
      return '$used of $limit ${_plural(limit, 'database')} used';
    case DesktopQuota.cloudSavedGames:
      return '$used of $limit saved ${_plural(limit, 'game')} used';
    case DesktopQuota.gameReportsPerUtcDay:
      return '$used of $limit free ${_plural(limit, 'report')} used';
    case DesktopQuota.none:
      return null;
  }
}

/// Copy for [decision]. [context] refines paid-source copy (which source)
/// and is optional.
DesktopPaywallCopy desktopPaywallCopyFor(
  DesktopAccessDecision decision, {
  DesktopAccessContext? context,
}) {
  final capacityLine = desktopCapacityLine(decision.capacity);
  switch (decision.outcome) {
    case DesktopAccess.allowed:
      return const DesktopPaywallCopy(
        title: 'Premium is active',
        body: 'You can continue where you left off.',
      );
    case DesktopAccess.checking:
      return const DesktopPaywallCopy(
        title: 'Checking your membership',
        body: 'This usually takes a moment.',
      );
    case DesktopAccess.temporarilyUnavailable:
      return _unavailableCopy(decision.reason, capacityLine);
    case DesktopAccess.accountRequired:
      return decision.reason == DesktopAccessReason.accountRequiredForBotvinnik
          ? const DesktopPaywallCopy(
            title: 'Sign in to talk to Botvinnik',
            body:
                'Botvinnik needs an account so your conversations and daily '
                'allowance follow you across devices.',
          )
          : const DesktopPaywallCopy(
            title: 'Sign in to purchase Premium',
            body:
                'Premium is tied to your account, so it works on every device '
                'you sign in to. Your guest work stays on this computer.',
          );
    case DesktopAccess.premiumRequired:
    case DesktopAccess.quotaExceeded:
      return _premiumCopy(decision.reason, context, capacityLine);
  }
}

DesktopPaywallCopy _unavailableCopy(
  DesktopAccessReason reason,
  String? capacityLine,
) {
  switch (reason) {
    case DesktopAccessReason.usageUnknown:
      return DesktopPaywallCopy(
        title: 'Could not check your free allowance',
        body: 'Nothing was changed. Check your connection and retry.',
        capacityLine: capacityLine,
      );
    case DesktopAccessReason.contentDateUnknown:
      return const DesktopPaywallCopy(
        title: 'Could not read when this game was liked',
        body: 'Nothing was changed. Retry in a moment.',
      );
    case DesktopAccessReason.explorerDepthUnknown:
      return const DesktopPaywallCopy(
        title: 'Could not read this position',
        body: 'Nothing was changed. Retry in a moment.',
      );
    case DesktopAccessReason.staleEntitlement:
      return const DesktopPaywallCopy(
        title: 'Your account changed',
        body: 'Start the action again from where you left off.',
      );
    default:
      return DesktopPaywallCopy(
        title: 'Membership could not be verified',
        // Only a refused add or save (a quota decision) has anything to
        // reassure about; search and the explorer changed nothing.
        body:
            capacityLine == null
                ? 'Check your connection, then retry.'
                : 'Nothing was changed. Check your connection, then retry.',
        capacityLine: capacityLine,
      );
  }
}

/// A restored board can be a broadcast with a different discovery origin.
/// Prefer that origin to the current surface when naming the games.
String _sourceTitle(DesktopAccessContext context) {
  final games = switch (context.origin) {
    DesktopDiscoveryOrigin.favorites => 'past games from Favorites',
    DesktopDiscoveryOrigin.miniatures => 'Miniatures',
    DesktopDiscoveryOrigin.countrymen => 'Countrymen games',
    DesktopDiscoveryOrigin.smartCollection => 'games in smart collections',
    DesktopDiscoveryOrigin.playerProfile => 'games from player profiles',
    DesktopDiscoveryOrigin.twic ||
    DesktopDiscoveryOrigin.gamebase => 'ChessEver games',
    _ => switch (context.feature) {
      DesktopFeature.favorites => 'past games from Favorites',
      DesktopFeature.miniatures => 'Miniatures',
      DesktopFeature.countrymen => 'Countrymen games',
      DesktopFeature.smartCollection => 'games in smart collections',
      DesktopFeature.playerProfile => 'games from player profiles',
      _ => 'ChessEver games',
    },
  };
  final action = switch (context.action) {
    DesktopAction.previewNavigate => 'Step through',
    DesktopAction.fetchPgn || DesktopAction.insertMove => 'Load moves from',
    DesktopAction.copy => 'Copy',
    DesktopAction.save => 'Save',
    DesktopAction.share => 'Share',
    DesktopAction.export => 'Export',
    _ => 'Unlock',
  };
  return '$action $games';
}

DesktopPaywallCopy _premiumCopy(
  DesktopAccessReason reason,
  DesktopAccessContext? context,
  String? capacityLine,
) {
  switch (reason) {
    case DesktopAccessReason.premiumGameReport:
      return const DesktopPaywallCopy(
        planTitle: 'Get unlimited game reports',
        title: 'Game Reports are Premium',
        body: 'Upgrade to create and open Game Reports.',
      );
    case DesktopAccessReason.quotaPrepOwnAccounts:
      return const DesktopPaywallCopy(
        planTitle: 'Connect more accounts',
        title: 'Your three prep accounts are in use',
        body:
            'Upgrade to attach more of your own accounts. Existing accounts stay available.',
      );
    case DesktopAccessReason.quotaPrepOpponents:
      return const DesktopPaywallCopy(
        planTitle: 'Prepare for more opponents',
        title: 'Your free opponent profile is in use',
        body:
            'Upgrade to prepare against more opponents. Your existing profile stays available.',
      );
    case DesktopAccessReason.premiumPgnImport:
      return const DesktopPaywallCopy(
        planTitle: 'Import games from PGN',
        title: 'Importing PGN is Premium',
        body: 'Upgrade to import games from files or your clipboard.',
      );
    case DesktopAccessReason.premiumPgnCopy:
      return const DesktopPaywallCopy(
        // Copy PGN and Save PGN to file share one access decision.
        planTitle: 'Export games as PGN',
        title: 'Exporting PGN is Premium',
        body:
            'Upgrade to copy or save games as PGN. Copying a position as FEN '
            'stays free.',
      );
    case DesktopAccessReason.premiumBoardSplit:
      return const DesktopPaywallCopy(
        planTitle: 'Follow multiple boards at once',
        title: 'Split boards are Premium',
        body:
            'Upgrade to follow up to nine other games beside your board. Opening a game '
            'on its own board stays free.',
      );
    case DesktopAccessReason.premiumHeadToHead:
      return const DesktopPaywallCopy(
        planTitle: 'See head-to-head results',
        title: 'Head to Head is Premium',
        body:
            'Upgrade to see the score of any two players or countries and '
            'every game they played. Choosing them stays free.',
      );
    case DesktopAccessReason.premiumCollectionRead:
      return const DesktopPaywallCopy(
        title: 'Open Premium collections',
        planDetail: 'Separately sold collections are excluded.',
        body:
            'Watch an ad for 10 minutes of access or subscribe. Separately sold collections are excluded.',
      );
    case DesktopAccessReason.premiumCollectionMembership:
      return const DesktopPaywallCopy(
        planTitle: 'Get Premium for collections',
        planDetail: 'Some collections require a separate purchase.',
        title: 'Premium membership',
        body: 'Temporary web ad passes do not apply to this collection.',
      );
    case DesktopAccessReason.premiumTobyPrediction:
      return const DesktopPaywallCopy(
        planTitle: 'Unlock $kTobyFeatureLabel',
        title: '$kTobyFeatureLabel is Premium',
        body:
            'Upgrade to see which moves players at this level are likely to '
            'choose, and how each one tends to end.',
      );
    case DesktopAccessReason.premiumLikes:
      return const DesktopPaywallCopy(
        planTitle: 'Open your liked games',
        title: 'Opening liked games is Premium',
        body: 'Upgrade to open your liked games.',
      );
    case DesktopAccessReason.premiumCommunityLikes:
      return const DesktopPaywallCopy(
        planTitle: 'Open the most liked games',
        title: 'Opening liked games is Premium',
        body:
            'Upgrade to open liked games. Browsing and liking games stay free.',
      );
    case DesktopAccessReason.premiumEventDiscovery:
      return const DesktopPaywallCopy(
        planTitle: 'Open archived games',
        planDetail:
            'Games from live and current events stay free, and so does '
            'browsing past events, rounds and standings.',
        title: 'Opening archived games is Premium',
        body:
            'Get Premium to open games from past events. Games from live and '
            'current events stay free, and so does browsing past events, '
            'rounds and standings.',
      );
    case DesktopAccessReason.premiumPaidSource:
      if (context == null || context.feature == DesktopFeature.purchase) {
        return const DesktopPaywallCopy(
          title: 'Choose your plan',
          planDetail: 'Full games, unlimited reports and advanced Explorer.',
        );
      }
      return DesktopPaywallCopy(title: _sourceTitle(context));
    case DesktopAccessReason.premiumPrepareTarget:
      return const DesktopPaywallCopy(
        planTitle: 'Add a preparation target',
        title: 'Adding preparation targets is Premium',
        body:
            'Players you already prepared stay here to browse, rename, remove '
            'and export.',
      );
    case DesktopAccessReason.premiumPrepareSource:
      return const DesktopPaywallCopy(
        planTitle: 'Sync your preparation games',
        title: 'Downloading and syncing prep games is Premium',
        body:
            'Connecting Lichess, Chess.com or ChessEver sources, refreshing '
            'and reinstalling them needs Premium. Files you already have stay '
            'available.',
      );
    case DesktopAccessReason.premiumPrepareComputed:
      return const DesktopPaywallCopy(
        planTitle: 'Prepare for your opponent',
        title: 'Preparation statistics are Premium',
        body:
            'Computed stats, comparisons, drilldowns and the combined database '
            'need Premium. Your downloaded files are untouched.',
      );
    case DesktopAccessReason.premiumPlay:
      return const DesktopPaywallCopy(
        planTitle: 'Play against engines',
        title: 'Starting games is Premium',
        body:
            'Play against engines and enter tournaments with Premium. Your existing games remain yours.',
      );
    case DesktopAccessReason.premiumEngineTournament:
      return const DesktopPaywallCopy(
        planTitle: 'Run engine tournaments',
        title: 'Starting engine tournaments is Premium',
        body:
            'Results you already ran stay viewable and exportable, and a '
            'running tournament can always be stopped.',
      );
    case DesktopAccessReason.premiumOpeningTreeBuild:
      return const DesktopPaywallCopy(
        planTitle: 'Build opening trees',
        title: 'Building opening trees is Premium',
        body: 'Trees you already built stay on disk to export or remove.',
      );
    case DesktopAccessReason.premiumOpeningTreeExplore:
      return const DesktopPaywallCopy(
        planTitle: 'Explore opening trees',
        title: 'Exploring opening trees is Premium',
        body: 'Tree files stay on disk to export or remove.',
      );
    case DesktopAccessReason.premiumExplorerDepth:
      return const DesktopPaywallCopy(
        planTitle: 'Explore beyond move 10',
        title: 'Explorer statistics past move 10 are Premium',
        body:
            'Every line is free up to move 10. Your own board keeps working '
            'at any depth.',
      );
    case DesktopAccessReason.premiumExplorerPlayerScope:
      return const DesktopPaywallCopy(
        planTitle: 'Explore openings by player',
        title: 'Player-scoped explorer is Premium',
        body:
            'Rating, year, result and time-control filters stay free. '
            'Filtering by player needs Premium.',
      );
    case DesktopAccessReason.premiumExplorerExactPosition:
      return const DesktopPaywallCopy(
        planTitle: 'Explore this position',
        title: 'Explorer for set-up positions is Premium',
        body: 'Games from the starting position are free up to move 10.',
      );
    case DesktopAccessReason.premiumProfileFilterCombination:
      return const DesktopPaywallCopy(
        planTitle: 'Combine game filters',
        title: 'Combining player game filters is Premium',
        body: 'One filter at a time stays free.',
      );
    case DesktopAccessReason.premiumProfileBulkOperation:
      return const DesktopPaywallCopy(
        planTitle: 'Select multiple games',
        title: 'Bulk actions on player games are Premium',
        body: 'Browsing a player\'s games stays free.',
      );
    case DesktopAccessReason.premiumStructuredFilter:
      return const DesktopPaywallCopy(
        planTitle: 'Use advanced filters',
        title: 'Structured database filters are Premium',
        body: 'Text search and tags stay free.',
      );
    case DesktopAccessReason.premiumStructuredSort:
      return const DesktopPaywallCopy(
        planTitle: 'Sort your database',
        title: 'Sorting cloud databases is Premium',
        body: 'The default order and text search stay free.',
      );
    case DesktopAccessReason.premiumMultiKeySort:
      return const DesktopPaywallCopy(
        planTitle: 'Sort by multiple columns',
        title: 'Sorting by more than one column is Premium',
        body: 'Sorting local files by a single column stays free.',
      );
    case DesktopAccessReason.premiumLocalPositionQuery:
      return const DesktopPaywallCopy(
        planTitle: 'Find this position in your files',
        title: 'Position search in local files is Premium',
        body: 'Opening, editing and text search in your files stay free.',
      );
    case DesktopAccessReason.premiumLikesOutsideWindow:
      return const DesktopPaywallCopy(
        planTitle: 'Open older liked games',
        title: 'Likes older than 7 days are Premium',
        body: 'Every like stays in your list to view, tag and remove.',
      );
    case DesktopAccessReason.premiumRepertoireGames:
      return const DesktopPaywallCopy(
        planTitle: 'Open games in your repertoire',
        title: 'Games in Repertoire are Premium',
        body:
            'Your saved openings and positions stay in your list. Premium '
            'opens every game that reaches them.',
      );
    case DesktopAccessReason.premiumRepertoireEntries:
      return const DesktopPaywallCopy(
        planTitle: 'Save unlimited openings',
        title: 'Repertoire holds 4 entries for free',
        body:
            'Premium saves as many openings and positions as you like. '
            'Nothing you saved is removed.',
      );
    case DesktopAccessReason.premiumMiniatureNotToday:
      return const DesktopPaywallCopy(
        planTitle: 'Unlock all Miniatures',
        title: 'Only today\'s Miniatures are free',
        body: 'Earlier, undated and upcoming games need Premium.',
      );
    case DesktopAccessReason.premiumCommunityLikesNotToday:
      return const DesktopPaywallCopy(
        planTitle: 'Open top games from any day',
        title: 'Only today\'s most liked games open free',
        body:
            'Every ranking stays free to browse. Premium opens games from '
            'any week, month, year or earlier day.',
      );
    case DesktopAccessReason.premiumBotvinnikAllowance:
      // Never "unlimited": Botvinnik is a daily allowance set by the server.
      return const DesktopPaywallCopy(
        planTitle: 'Get more daily Botvinnik messages',
        title: 'Botvinnik is part of Premium',
        body:
            'Your plan does not include Botvinnik messages. Premium adds a '
            'daily Botvinnik allowance, and your chats and draft stay here.',
      );
    case DesktopAccessReason.quotaFavoritePlayers:
      return DesktopPaywallCopy(
        planTitle: 'Follow unlimited players',
        title: 'Favorite player limit reached',
        body:
            'Free accounts follow $desktopFreeFavoritePlayers players. '
            'Favorite events stay unlimited.',
        capacityLine: capacityLine,
      );
    case DesktopAccessReason.quotaCloudDatabases:
      return DesktopPaywallCopy(
        planTitle: 'Create unlimited databases',
        title: 'Database limit reached',
        body:
            'Free accounts keep $desktopFreeCloudDatabases cloud databases. '
            'Folders stay unlimited.',
        capacityLine: capacityLine,
      );
    case DesktopAccessReason.quotaCloudSavedGames:
      return DesktopPaywallCopy(
        planTitle: 'Save unlimited games',
        title: 'Saved game limit reached',
        body:
            'Free accounts save $desktopFreeCloudSavedGames games to the '
            'cloud. Likes and local files do not count.',
        capacityLine: capacityLine,
      );
    case DesktopAccessReason.quotaGameReportsPerUtcDay:
      return DesktopPaywallCopy(
        planTitle: 'Get unlimited game reports',
        title: 'Your free game report is used',
        body:
            'Free accounts include one successful game report. Premium adds '
            'unlimited reports.',
        capacityLine: capacityLine,
      );
    default:
      return DesktopPaywallCopy(
        title: 'Choose your plan',
        capacityLine: capacityLine,
      );
  }
}
