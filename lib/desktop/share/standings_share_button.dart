import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/team_share_url.dart';
import 'package:chessever/desktop/share/share_picture.dart';
import 'package:chessever/desktop/share/standings_card.dart';
import 'package:chessever/desktop/share/team_standings_card.dart';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Shares the standings on screen: a link to that table, or its picture.
class StandingsShareButton extends ConsumerWidget {
  const StandingsShareButton({super.key, this.table = StandingsTable.players});

  final StandingsTable table;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teams = table == StandingsTable.teams;
    final hasRows =
        teams
            ? ref.watch(
              teamStandingsProvider.select(
                (state) => state.valueOrNull?.isNotEmpty ?? false,
              ),
            )
            : ref.watch(
              playerTourScreenProvider.select(
                (state) => state.valueOrNull?.isNotEmpty ?? false,
              ),
            );
    if (!hasRows) return const SizedBox.shrink();
    return SharePictureButton(
      onShare: (position) {
        final tour = _tour(ref);
        final linked = isDesktopUrlBackedTourIdentity(
          tourId: tour?.id,
          tourSlug: tour?.slug,
        );
        final name = tour?.name.trim() ?? '';
        showSharePictureMenu(
          context,
          position: position,
          placement: WebPlacement.event,
          fileName: '$name standings',
          hasLink: linked,
          link:
              () =>
                  Uri.parse(
                    buildDesktopEventShareUrl(
                      id: tour!.id,
                      title: name,
                      tourId: tour.id,
                      tourSlug: tour.slug,
                    ),
                  ).replace(queryParameters: {'tab': table.linkTab}).toString(),
          poster: () => _poster(context, ref, table, name),
        );
      },
    );
  }

  /// Saves the picture of [table] straight away, for a page whose own menu
  /// already shares the link.
  static Future<void> saveImage(
    BuildContext context,
    WidgetRef ref,
    StandingsTable table,
  ) {
    final name = _tour(ref)?.name.trim() ?? '';
    return exportSharePicture(
      context,
      poster: () => _poster(context, ref, table, name),
      fileName: '$name standings',
      placement: WebPlacement.event,
      save: true,
    );
  }

  static AboutTourModel? _tour(WidgetRef ref) =>
      ref.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel;

  static Future<Widget?> _poster(
    BuildContext context,
    WidgetRef ref,
    StandingsTable table,
    String eventName,
  ) async {
    if (table == StandingsTable.teams) {
      final standings = ref.read(teamStandingsProvider).valueOrNull;
      if (standings == null || standings.isEmpty) return null;
      return TeamStandingsShareImageCard(
        width: kSharePictureWidth,
        eventName: eventName,
        standings: standings,
      );
    }
    final standings = ref.read(playerTourScreenProvider).valueOrNull;
    if (standings == null || standings.isEmpty) return null;
    return StandingsShareImageCard(
      width: kSharePictureWidth,
      eventName: eventName,
      standings: standings,
      photos: await loadStandingsPhotos(context, standings),
    );
  }
}

/// Which table of an event a link opens.
enum StandingsTable {
  teams('standings'),
  players('standings'),

  /// The individual table of a team event.
  teamPlayers('players');

  const StandingsTable(this.linkTab);
  final String linkTab;
}
