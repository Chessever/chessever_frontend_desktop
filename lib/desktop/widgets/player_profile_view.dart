import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart'
    show desktopWebPlayerPath;
import 'package:chessever/desktop/share/player_profile_card.dart';
import 'package:chessever/desktop/share/share_picture.dart';
import 'package:chessever/desktop/share/share_poster.dart'
    show loadSharePhoto, sharePosterName;
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/utils/unfinished_work.dart';
import 'package:chessever/repository/library/library_game_event.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';

import 'package:chessever/desktop/auth/desktop_access_policy.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/events/phone_event_header.dart'
    show PhoneEventButton;
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_launch_button.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/widgets/phone_profile_performance.dart';
import 'package:chessever/desktop/widgets/player_links_button.dart';
import 'package:chessever/desktop/widgets/player_profile_editorial_views.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/fide_rating_history_service.dart';
import 'package:chessever/desktop/services/memorial_rating_history.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneWebActions;
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/services/position_board.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart'
    show desktopEditorialLinkOpenerProvider;
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/utils/event_game_card_keyboard_navigation.dart';
import 'package:chessever/desktop/widgets/bucketed_layout_builder.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/credited_player_portrait.dart';
import 'package:chessever/desktop/widgets/creator_channel_avatar.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/default_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/desktop/widgets/memorial_player_about_view.dart';
import 'package:chessever/desktop/widgets/list_keyboard_scroll.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart'
    show
        ScrollIdleTimer,
        holdGameCardEvalScrollGate,
        releaseGameCardEvalScrollGate;
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart'
    show rightRailActivePageProvider;
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show
        LiveDesktopGameCard,
        buildTournamentBoardTabArgs,
        openTournamentGameTab;
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/memorial_tree_scope.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/screens/player_profile/tabs/player_events_tab.dart'
    show playerEventCardsProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/country_utils.dart';

import 'package:chessever/utils/number_format_utils.dart';
import 'package:chessever/utils/png_asset.dart';

import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/widgets/player_photo_credit.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

import 'motion_translate.dart';

part 'phone_player_profile.dart';

@visibleForTesting
List<PlayerProfileSection> playerProfileSectionsFor({
  required bool isMemorial,
  bool hasAbout = false,
  bool showNews = false,
}) => [
  if (isMemorial || hasAbout) PlayerProfileSection.about,
  PlayerProfileSection.overview,
  PlayerProfileSection.games,
  if (!isMemorial) ...[
    PlayerProfileSection.events,
    if (showNews) PlayerProfileSection.news,
  ],
];

/// Desktop-native player profile pane.
///
/// The compact identity header keeps profile actions visible while the
/// full-width Overview, Games, and Events tabs use the remaining desktop
/// canvas. Overview follows the public profile hierarchy: three rating cards,
/// performance and colour summaries, openings, and recent events. Official
/// monthly FIDE history is loaded independently so it does not block the
/// profile's first frame.
class PlayerProfileView extends ConsumerStatefulWidget {
  const PlayerProfileView({
    super.key,
    required this.tabId,
    required this.args,
    this.prep,
    this.downloadedDatabaseDetails,
  });

  final String tabId;
  final PlayerProfileArgs args;
  final PhonePrepProfileContent? prep;

  /// Prepare can link to an offline copy without substituting its smaller
  /// sample for the public player's results.
  final Widget? downloadedDatabaseDetails;

  @override
  ConsumerState<PlayerProfileView> createState() => _PlayerProfileViewState();
}

extension on PlayerProfileSection {
  String get label => switch (this) {
    PlayerProfileSection.about => 'About',
    PlayerProfileSection.overview => 'Overview',
    PlayerProfileSection.games => 'Games',
    PlayerProfileSection.events => 'Events',
    PlayerProfileSection.news => 'News',
  };
}

class _PlayerProfileViewState extends ConsumerState<PlayerProfileView> {
  late PlayerProfileDataSource _dataSource;
  String? _gamebasePlayerId;
  bool _isBuildingProfile = false;
  bool _isBuildingTree = false;

  @override
  void initState() {
    super.initState();
    _dataSource = _profileInitialDataSource();
    _gamebasePlayerId = _normalize(widget.args.gamebasePlayerId);
  }

  @override
  void didUpdateWidget(covariant PlayerProfileView old) {
    super.didUpdateWidget(old);
    if (old.args.playerName != widget.args.playerName ||
        old.args.fideId != widget.args.fideId ||
        old.args.memorialSourceIdentity != widget.args.memorialSourceIdentity) {
      setState(() {
        _dataSource = _profileInitialDataSource();
        _gamebasePlayerId = _normalize(widget.args.gamebasePlayerId);
      });
    }
  }

  String? _normalize(String? raw) {
    final t = raw?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  PlayerProfileDataSource _profileInitialDataSource() {
    // Player cards/profiles should always open on TWIC. ChessEver/Supabase
    // remains a backend source for other flows, but this surface must not
    // expose it or default to it.
    return PlayerProfileDataSource.twic;
  }

  PlayerProfileKey _keyFor(PlayerProfileDataSource source) => PlayerProfileKey(
    webTabId: kIsWeb && widget.prep == null ? widget.tabId : null,
    fideId: widget.args.fideId,
    playerName: widget.args.playerName,
    source: source,
    gamebasePlayerId: _gamebasePlayerId,
    memorialSourceIdentity: widget.args.memorialSourceIdentity,
  );

  PlayerProfileSection get _defaultSection =>
      widget.args.memorialSourceIdentity?.trim().isNotEmpty == true
          ? PlayerProfileSection.about
          : PlayerProfileSection.overview;

  void _setTab(PlayerProfileSection next) {
    final sections = ref.read(playerProfileSectionByTabIdProvider);
    if ((sections[widget.tabId] ?? _defaultSection) == next) return;
    ref
        .read(playerProfileSectionByTabIdProvider.notifier)
        .update(
          (current) => <String, PlayerProfileSection>{
            ...current,
            widget.tabId: next,
          },
        );
  }

  Future<PlayerWorkspacePlayer> _ensurePlayerWorkspace(int fideId) async {
    final normalizedFideId = fideId.toString();
    await ref
        .read(playerWorkspaceProvider.notifier)
        .ensurePlayerWorkspaceByFideId(normalizedFideId);
    final workspace = ref
        .read(playerWorkspaceProvider)
        .playerForFideId(normalizedFideId);
    if (workspace == null) {
      throw StateError('The player profile could not be created.');
    }
    return workspace;
  }

  Future<void> _buildChessEverPlayerTree({
    required PlayerProfileKey lookupKey,
    required String? knownPlayerId,
    required String name,
    required String federation,
    required String? title,
    required int? fideId,
    required int? rating,
    required String? sex,
    required GamebaseFilters filters,
  }) async {
    if (_isBuildingProfile || _isBuildingTree) return;
    const access = DesktopAccessContext(
      feature: DesktopFeature.openingTree,
      action: DesktopAction.recompute,
      origin: DesktopDiscoveryOrigin.playerProfile,
    );
    if (!admitDesktopAction(
      ProviderScope.containerOf(context, listen: false),
      access,
      surface: 'player_profile_build_tree',
    )) {
      return;
    }

    final args = widget.args;
    final originTabId = widget.tabId;
    var playerId = knownPlayerId;
    if (playerId == null) {
      // Profiles opened from a FIDE link may still be resolving their Gamebase
      // identity. Reuse the profile's lookup, not a Prepare/source sync.
      setState(() => _isBuildingTree = true);
      try {
        playerId = _normalize(
          await ref.read(twicPlayerIdProvider(lookupKey).future),
        );
      } catch (_) {
        // An unavailable lookup has the same retryable UI as a missing ID.
      } finally {
        if (mounted) setState(() => _isBuildingTree = false);
      }
      if (!mounted ||
          widget.args != args ||
          widget.tabId != originTabId ||
          ref.read(desktopTabsProvider).activeId != originTabId) {
        return;
      }
    }
    if (playerId == null) {
      _showToast(
        'Could not find this player in ChessEver. Try again.',
        error: true,
      );
      return;
    }

    final player = GamebasePlayer(
      id: playerId,
      fideId: fideId?.toString() ?? '',
      name: name,
      gender: switch (sex?.trim().toLowerCase()) {
        'f' || 'female' => PlayerGender.female,
        _ => PlayerGender.male,
      },
      fed: federation,
      title: title,
      ratingClassical: rating,
    );
    const initialFen =
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    final label =
        '${_Header._formatDisplayName(name, federation)} · Opening Tree';
    final tabId = openBoardGameTab(
      ref,
      BoardTabGameArgs(
        pgn: '',
        label: label,
        whiteName: '',
        blackName: '',
        fenSeed: initialFen,
        initialFen: initialFen,
        viewSource: ChessboardView.playerProfile,
        accessContext: access,
      ),
      reuseExisting: false,
    );
    if (tabId.isEmpty) return;
    // A scoped Board with no local index starts the Gamebase build/snapshot
    // provider from Explorer, after opening the tab, just like the phone.
    ref
        .read(boardExplorerScopeByTabIdProvider.notifier)
        .update(
          (scopes) => {
            ...scopes,
            tabId: BoardExplorerScope(player: player, initialFilters: filters),
          },
        );
    ref.read(rightRailActivePageProvider(tabId).notifier).state = 1;
  }

  void _openMemorialOpeningTree({
    required String sourceIdentity,
    required String name,
    required String federation,
    required String? title,
    required int? fideId,
    required int? rating,
  }) {
    final player = GamebasePlayer(
      id: memorialTreeScopeKey(sourceIdentity),
      fideId: fideId != null && fideId > 0 ? fideId.toString() : '',
      name: name,
      gender: PlayerGender.male,
      fed: federation,
      title: title,
      ratingClassical: rating,
    );
    openPositionBoard(
      ProviderScope.containerOf(context, listen: false),
      scope: BoardExplorerScope(player: player),
      label: '${_Header._formatDisplayName(name, federation)} · Opening Tree',
    );
  }

  Future<void> _openOrBuildPlayerWorkspace(int fideId) async {
    if (_isBuildingProfile || _isBuildingTree) return;
    final normalizedFideId = fideId.toString();
    var workspace = ref
        .read(playerWorkspaceProvider)
        .playerForFideId(normalizedFideId);

    if (workspace == null) {
      // Creating a preparation target is Premium: decide at the click, so a
      // free user gets the paywall directly and nothing is created or
      // fetched. Opening prep work that already exists stays free.
      if (!admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        const DesktopAccessContext(
          feature: DesktopFeature.prepare,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.playerProfile,
        ),
        surface: 'player_profile_prepare',
      )) {
        return;
      }
      setState(() => _isBuildingProfile = true);
      try {
        workspace = await _ensurePlayerWorkspace(fideId);
      } catch (error) {
        if (!mounted) return;
        // A denial mid-flight was already presented as a paywall.
        if (error is DesktopPremiumRequiredException) return;
        _showToast(_playerWorkspaceErrorText(error), error: true);
        return;
      } finally {
        if (mounted) setState(() => _isBuildingProfile = false);
      }
    } else {
      await ref
          .read(playerWorkspaceProvider.notifier)
          .selectPlayer(workspace.id);
    }

    if (!mounted) return;
    openPlayerWorkspaceTab(ref, workspace);
  }

  /// This player's page as a link, or their record as a picture.
  void _shareProfile(
    Offset position, {
    required String name,
    required String? title,
    required String federation,
    required int? fideId,
    required _ProfileRatings ratings,
    required PlayerProfileKey activeKey,
    required String? lifespan,
  }) {
    final memorial = widget.args.memorialSourceIdentity?.trim() ?? '';
    final identity =
        memorial.isNotEmpty
            ? widget.args.memorialRouteId?.trim()
            : (fideId ?? 0) > 0
            ? '$fideId'
            : null;
    showSharePictureMenu(
      context,
      position: position,
      hasLink: identity != null && identity.isNotEmpty,
      link:
          () => 'https://chessever.com${desktopWebPlayerPath(name, identity!)}',
      fileName: name,
      placement: WebPlacement.player,
      poster: () async {
        final analytics = _shareAnalytics(activeKey, fideId, name);
        final photo = await loadSharePhoto(
          context,
          memorial.isNotEmpty
              ? memorialPlayerPhotoUrl(
                playerName: name,
                sourceIdentity: memorial,
              )
              : FidePhotoService.getPhotoUrlOrNull(fideId?.toString()),
        );
        return PlayerProfileShareImageCard(
          width: kSharePictureWidth,
          playerName: name,
          title: title,
          countryCode: federation,
          photo: photo,
          standardRating: ratings.classical,
          rapidRating: ratings.rapid,
          blitzRating: ratings.blitz,
          analytics: analytics,
          isMemorial: memorial.isNotEmpty,
          lifespan: lifespan,
        );
      },
    );
  }

  /// The record the Overview shows, when it has loaded.
  PlayerAnalytics? _shareAnalytics(
    PlayerProfileKey activeKey,
    int? fideId,
    String name,
  ) {
    if (activeKey.source == PlayerProfileDataSource.twic) {
      return ref
          .read(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: activeKey,
                scope: TwicStatsScope.allGames,
              ),
            ),
          )
          .valueOrNull;
    }
    final games = ref.read(playerProfileGamesKeyProvider(activeKey)).allGames;
    if (games.isEmpty) return null;
    return ref.read(
      playerAnalyticsProvider(
        PlayerAnalyticsRequest(fideId: fideId, playerName: name, games: games),
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    final args = widget.args;
    final favorites =
        ref.read(favoritePlayersProviderNew).valueOrNull ?? const [];
    final already = favorites.any(
      (player) => favoritePlayerMatchesIdentity(
        player,
        fideId: args.fideId?.toString(),
        playerName: args.playerName.trim(),
        memorialSourceIdentity: args.memorialSourceIdentity,
      ),
    );
    await setDesktopPlayerFavorite(
      context,
      ref,
      favorite: !already,
      playerName: args.playerName,
      fideId: args.fideId?.toString(),
      countryCode: args.federation,
      rating: args.rating,
      title: args.title,
      gamebasePlayerId: args.gamebasePlayerId,
      memorialSourceIdentity: args.memorialSourceIdentity,
      memorialRouteId: args.memorialRouteId,
    );
  }

  void _showToast(String message, {bool error = false}) {
    if (!mounted) return;
    showDesktopToast(context, message, error: error);
  }

  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final prep = widget.prep;
    // A PGN alias or online handle can match a completely different FIDE
    // player. Keep that name out of public lookups, including favorites.
    if (prep != null && prep.accountOnly) {
      return prep.builder(
        _PhonePlayerHeader.account(widget.args, prep),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        null,
      );
    }
    final activeKey = _keyFor(_dataSource);
    final twicLookupKey = _keyFor(PlayerProfileDataSource.twic);
    final activeProfileAsync = ref.watch(
      playerProfileDataKeyProvider(activeKey),
    );
    final activeProfile = activeProfileAsync.valueOrNull;

    final fallbackChessPlayer =
        ref.watch(chessPlayerByFideIdProvider(widget.args.fideId)).valueOrNull;

    final effectiveName =
        (activeProfile?.name.trim().isNotEmpty ?? false)
            ? activeProfile!.name
            : ((fallbackChessPlayer?.name.trim().isNotEmpty ?? false)
                ? fallbackChessPlayer!.name
                : widget.args.playerName);
    final effectiveTitle =
        (activeProfile?.title?.trim().isNotEmpty ?? false)
            ? activeProfile!.title
            : ((widget.args.title?.trim().isNotEmpty ?? false)
                ? widget.args.title
                : ((fallbackChessPlayer?.title?.trim().isNotEmpty ?? false)
                    ? fallbackChessPlayer!.title
                    : widget.args.title));
    final effectiveFederation =
        (activeProfile?.federation?.trim().isNotEmpty ?? false)
            ? activeProfile!.federation
            : ((widget.args.federation?.trim().isNotEmpty ?? false)
                ? widget.args.federation
                : ((fallbackChessPlayer?.country?.trim().isNotEmpty ?? false)
                    ? fallbackChessPlayer!.country
                    : widget.args.federation));
    final activeFideId = activeProfile?.fideId;
    final effectiveFideId =
        activeFideId != null && activeFideId > 0
            ? activeFideId
            : widget.args.fideId;

    final twicSummaryAsync = ref.watch(
      twicProfileSummaryProvider(twicLookupKey),
    );

    final favs = ref.watch(favoritePlayersProviderNew);
    final favoriteFideId = effectiveFideId?.toString();
    final isFavorite = favs.maybeWhen(
      data:
          (players) => players.any(
            (player) => favoritePlayerMatchesIdentity(
              player,
              fideId: favoriteFideId,
              playerName: widget.args.playerName,
              memorialSourceIdentity: widget.args.memorialSourceIdentity,
            ),
          ),
      orElse: () => false,
    );

    final gamesState = ref.watch(playerProfileGamesKeyProvider(activeKey));
    final selectedTab =
        prep?.section ??
        ref.watch<PlayerProfileSection>(
          playerProfileSectionByTabIdProvider.select(
            (sections) => sections[widget.tabId] ?? _defaultSection,
          ),
        );
    final hasActiveFilter = gamesState.hasActiveFilters;
    final isTwicLoading =
        _dataSource == PlayerProfileDataSource.twic && gamesState.isLoading;
    final filteredStatsAsync =
        hasActiveFilter && activeKey.source == PlayerProfileDataSource.twic
            ? ref.watch(
              twicPlayerStatsProvider(
                TwicPlayerStatsRequest(
                  playerKey: activeKey,
                  scope: TwicStatsScope.filtered,
                ),
              ),
            )
            : null;
    final authoritativeGameCount =
        hasActiveFilter
            ? filteredStatsAsync?.valueOrNull?.resultStats.totalGames
            : twicSummaryAsync.valueOrNull?.totalGames;
    final filteredGameCount = playerProfileGameCountForTab(
      gamesState,
      authoritativeTotal: authoritativeGameCount,
    );
    final isGameCountLoading =
        hasActiveFilter
            ? (filteredStatsAsync?.isLoading ?? false)
            : twicSummaryAsync.isLoading && authoritativeGameCount == null;

    final memorialIdentity = widget.args.memorialSourceIdentity?.trim();
    final hasMemorialIdentity = memorialIdentity?.isNotEmpty == true;
    final remembered =
        hasMemorialIdentity
            ? ref
                .watch(memorialPlayerOverviewProvider(memorialIdentity!))
                .valueOrNull
                ?.player
            : null;
    // Peaks for a Memorial player. The profile above goes by FIDE ID, and an
    // old number can be somebody else's today.
    final ratings =
        hasMemorialIdentity
            ? _ProfileRatings(
              classical: remembered?.ratingClassical ?? widget.args.rating,
              rapid: remembered?.ratingRapid,
              blitz: remembered?.ratingBlitz,
            )
            : _ProfileRatings(
              classical: activeProfile?.classicalRating ?? widget.args.rating,
              rapid: activeProfile?.rapidRating,
              blitz: activeProfile?.blitzRating,
            );

    final workspacePlayer = ref.watch(
      playerWorkspaceProvider.select(
        (state) => state.playerForFideId(effectiveFideId?.toString()),
      ),
    );
    final hasFideId = effectiveFideId != null && effectiveFideId > 0;
    final treePlayerId =
        _gamebasePlayerId ??
        _normalize(twicSummaryAsync.valueOrNull?.gamebasePlayerId);
    final editorial =
        !hasMemorialIdentity && hasFideId
            ? ref.watch(playerEditorialProvider(effectiveFideId))
            : null;
    final published = editorial?.valueOrNull;
    final birthday =
        published?.birthYear?.toString() ?? activeProfile?.birthday;

    void selectTimeControl(GameTimeControlFilter timeControl) {
      final next =
          gamesState.filter.timeControl == timeControl
              ? GameTimeControlFilter.all
              : timeControl;
      ref
          .read(playerProfileGamesKeyProvider(activeKey).notifier)
          .mergeFilter(timeControl: next);
    }

    final header = _Header(
      name: effectiveName,
      ratings: ratings,
      currentTimeControl: gamesState.filter.timeControl,
      onSelectTimeControl: selectTimeControl,
      title: effectiveTitle,
      federation: effectiveFederation,
      fideId: effectiveFideId,
      memorialSourceIdentity: widget.args.memorialSourceIdentity,
      birthday: birthday,
      lifespan: memorialLifespan(remembered?.birthDate, remembered?.deathDate),
      totalGames: twicSummaryAsync.valueOrNull?.totalGames,
      isSummaryLoading: twicSummaryAsync.isLoading,
      isFavorite: isFavorite,
      hasFideId: hasFideId,
      hasPlayerWorkspace: workspacePlayer != null,
      isBuildingProfile: _isBuildingProfile,
      isBuildingTree: _isBuildingTree,
      hasBuildTree: treePlayerId != null || hasFideId || hasMemorialIdentity,
      onToggleFavorite: _toggleFavorite,
      onShare:
          (position) => _shareProfile(
            position,
            name: effectiveName,
            title: effectiveTitle,
            federation: effectiveFederation ?? '',
            fideId: effectiveFideId,
            ratings: ratings,
            activeKey: activeKey,
            lifespan: memorialLifespan(
              remembered?.birthDate,
              remembered?.deathDate,
            ),
          ),
      botvinnikContext: botvinnikPlayerScreenContext(
        playerName: effectiveName,
        fideId: effectiveFideId,
        gamebasePlayerId: widget.args.gamebasePlayerId,
        memorialRouteId: widget.args.memorialRouteId,
      ),
      onOpenPlayerWorkspace:
          hasFideId ? () => _openOrBuildPlayerWorkspace(effectiveFideId) : null,
      onBuildTree:
          hasMemorialIdentity
              ? () => _openMemorialOpeningTree(
                sourceIdentity: memorialIdentity!,
                name: effectiveName,
                federation: effectiveFederation ?? '',
                title: effectiveTitle,
                fideId: effectiveFideId,
                rating: ratings.classical,
              )
              : () => _buildChessEverPlayerTree(
                lookupKey: twicLookupKey,
                knownPlayerId: treePlayerId,
                name: effectiveName,
                federation: effectiveFederation ?? '',
                title: effectiveTitle,
                fideId: effectiveFideId,
                rating: ratings.classical,
                sex: activeProfile?.sex,
                filters:
                    gamesState.filter.hasExplorerMappableFilters
                        ? gamesState.filter.toGamebaseFilters()
                        : const GamebaseFilters(),
              ),
    );
    final overview = _AboutBody(
      activeKey: activeKey,
      fideId: effectiveFideId,
      playerName: effectiveName,
      ratings: ratings,
      downloadedDatabaseDetails: widget.downloadedDatabaseDetails,
      currentTimeControl: gamesState.filter.timeControl,
      isActive: prep != null || selectedTab == PlayerProfileSection.overview,
      onSelectTimeControl: selectTimeControl,
      onShowEvents:
          prep?.onEvents ?? () => _setTab(PlayerProfileSection.events),
    );
    final games = _GamesBody(
      tabId: widget.tabId,
      activeKey: activeKey,
      playerName: effectiveName,
      dataSource: _dataSource,
      isActive: selectedTab == PlayerProfileSection.games,
    );
    final events = _EventsBody(
      activeKey: activeKey,
      fideId: effectiveFideId,
      isActive: selectedTab == PlayerProfileSection.events,
    );
    if (prep != null) {
      return prep.builder(
        _PhonePlayerHeader(header, prep: prep),
        overview,
        games,
        events,
        authoritativeGameCount,
      );
    }

    return Container(
      color: context.chessColors.background,
      child: _RightPane(
        header: header,
        overview: overview,
        games: games,
        events: events,
        requestedTab: selectedTab,
        onSelectTab: _setTab,
        hasActiveFilter: hasActiveFilter,
        isTwicLoading: isTwicLoading,
        filteredGameCount: filteredGameCount,
        isGameCountLoading: isGameCountLoading,
        activeKey: activeKey,
        fideId: effectiveFideId,
        playerName: effectiveName,
        playerTitle: effectiveTitle,
        birthday: birthday,
        editorial: editorial,
        memorialSourceIdentity: widget.args.memorialSourceIdentity,
      ),
    );
  }
}

@visibleForTesting
int playerProfileGameCountForTab(
  PlayerProfileGamesState state, {
  int? authoritativeTotal,
}) {
  if (state.playerKey.source == PlayerProfileDataSource.twic) {
    return authoritativeTotal ?? state.totalCount ?? state.filteredGames.length;
  }
  return state.filteredGames.length;
}

String _playerProfileRouteTitle(String playerName) {
  final player = playerName.trim();
  if (player.isEmpty) return 'Player games';
  return '$player games';
}

String _playerWorkspaceErrorText(Object error) {
  final message = error.toString();
  for (final prefix in const <String>[
    'Bad state: ',
    'Invalid argument(s): ',
    'Invalid argument: ',
    'Exception: ',
  ]) {
    if (message.startsWith(prefix)) return message.substring(prefix.length);
  }
  return message;
}

class _ProfileRatings {
  const _ProfileRatings({this.classical, this.rapid, this.blitz});
  final int? classical;
  final int? rapid;
  final int? blitz;
}

// ---------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.ratings,
    required this.currentTimeControl,
    required this.onSelectTimeControl,
    required this.title,
    required this.federation,
    required this.fideId,
    this.memorialSourceIdentity,
    required this.birthday,
    this.lifespan,
    required this.totalGames,
    required this.isSummaryLoading,
    required this.isFavorite,
    required this.hasFideId,
    required this.hasPlayerWorkspace,
    required this.isBuildingProfile,
    required this.isBuildingTree,
    required this.hasBuildTree,
    required this.onToggleFavorite,
    required this.onOpenPlayerWorkspace,
    required this.onBuildTree,
    required this.onShare,
    required this.botvinnikContext,
  });

  final String name;
  final _ProfileRatings ratings;
  final GameTimeControlFilter currentTimeControl;
  final ValueChanged<GameTimeControlFilter> onSelectTimeControl;
  final String? title;
  final String? federation;
  final int? fideId;
  final String? memorialSourceIdentity;
  final String? birthday;

  /// A Memorial player's years, such as "1943 – 2008".
  final String? lifespan;
  bool get canShowLinks =>
      hasFideId && (memorialSourceIdentity?.trim().isEmpty ?? true);
  final int? totalGames;
  final bool isSummaryLoading;
  final bool isFavorite;
  final bool hasFideId;
  final bool hasPlayerWorkspace;
  final bool isBuildingProfile;
  final bool isBuildingTree;
  final bool hasBuildTree;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onOpenPlayerWorkspace;
  final VoidCallback onBuildTree;

  /// Opens the share menu at the given place.
  final ValueChanged<Offset> onShare;
  final ChatScreenContext botvinnikContext;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) return _PhonePlayerHeader(this);
    final countryCode =
        federation == null ? '' : CountryUtils.toIso2Code(federation!);
    final flag = _federationMark(context, federation);
    final identity = <Widget>[
      _ProfileAvatar(
        fideId: fideId,
        name: name,
        memorialSourceIdentity: memorialSourceIdentity,
        size: 76,
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if ((title ?? '').isNotEmpty) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      color: context.chessColors.accent,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.35,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    _formatDisplayName(name, federation),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.35,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder:
                  (context, constraints) => Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (flag != null)
                        _HeaderMeta(
                          label: federation?.toUpperCase() ?? countryCode,
                          child: flag,
                        ),
                      if (fideId != null && fideId! > 0)
                        _HeaderMeta(label: 'FIDE $fideId'),
                      if (lifespan case final years?)
                        _HeaderMeta(label: years)
                      else if ((birthday ?? '').trim().isNotEmpty)
                        _HeaderMeta(label: 'Born ${birthday!.trim()}'),
                      // The Games tab right below has the count too.
                      if (constraints.maxWidth >= 440)
                        if ((totalGames ?? 0) > 0)
                          _HeaderMeta(
                            label: '${formatCompactCount(totalGames!)} games',
                          )
                        else if (isSummaryLoading)
                          SizedBox.square(
                            dimension: 11,
                            child: DesktopSpinner(
                              strokeWidth: 1.4,
                              valueColor: AlwaysStoppedAnimation(
                                context.chessColors.accent,
                              ),
                            ),
                          ),
                      if (canShowLinks)
                        PlayerLinksButton(
                          name: _formatDisplayName(name, federation),
                          fideId: fideId!,
                        ),
                    ],
                  ),
            ),
          ],
        ),
      ),
    ];
    final actions = <Widget>[
      DesktopFavoriteButton(selected: isFavorite, onPress: onToggleFavorite),
      BotvinnikLaunchButton(
        screenContext: botvinnikContext,
        leadingGap: 8,
        tooltip: 'Ask Botvinnik about this player',
      ),
      const SizedBox(width: 8),
      Builder(builder: (context) => SharePictureButton(onShare: onShare)),
      if (hasFideId) ...[
        const SizedBox(width: 8),
        DesktopHeaderActionButton(
          label: 'Prepare',
          icon: Icons.person_search_outlined,
          onPress: isBuildingTree ? null : onOpenPlayerWorkspace,
          tooltip:
              hasPlayerWorkspace
                  ? 'Open this player in Prep'
                  : 'Create this FIDE player in Prep',
          accented: hasPlayerWorkspace,
          loading: isBuildingProfile,
        ),
      ],
      if (hasBuildTree) ...[
        const SizedBox(width: 8),
        DesktopHeaderActionButton(
          label: 'Build Tree',
          icon: Icons.account_tree_outlined,
          onPress: isBuildingProfile ? null : onBuildTree,
          tooltip: 'Open this player’s opening tree in Explorer',
          loading: isBuildingTree,
        ),
      ],
    ];
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: _profileEdge,
        vertical: 14,
      ),
      decoration: BoxDecoration(color: context.chessColors.background),
      child: BucketedLayoutBuilder<bool>(
        // Beside four actions a narrow pane has no room left for the name.
        bucket: (constraints) => constraints.maxWidth >= 840,
        builder:
            (context, wide) =>
                wide
                    ? Row(
                      children: [
                        ...identity,
                        const SizedBox(width: 16),
                        ...actions,
                      ],
                    )
                    : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: identity),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: actions),
                        ),
                      ],
                    ),
      ),
    );
  }

  /// The federation's flag, or FIDE's logo for FIDE-flagged players.
  static Widget? _federationMark(BuildContext context, String? federation) {
    final countryCode =
        federation == null ? '' : CountryUtils.toIso2Code(federation);
    if (CountryUtils.isWithoutCountry(federation)) {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      return Image.asset(
        PngAsset.fideLogo,
        height: 14,
        width: 20,
        cacheWidth: (20 * ratio).round(),
        cacheHeight: (14 * ratio).round(),
      );
    }
    if (countryCode.isEmpty) return null;
    return FederationFlag(
      federation: countryCode,
      height: 14,
      width: 20,
      borderRadius: BorderRadius.circular(2),
    );
  }

  static String _formatDisplayName(String name, [String? federation]) {
    if (!name.contains(',')) return name;
    final parts = name.split(',');
    if (parts.length == 2) {
      return sharePosterName(name, federation: federation ?? '');
    }
    return [
      parts[1],
      parts[0],
      ...parts.skip(2),
    ].map((part) => part.trim()).where((part) => part.isNotEmpty).join(' ');
  }
}

class _HeaderMeta extends StatelessWidget {
  const _HeaderMeta({required this.label, this.child});

  final String label;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (child != null) ...[child!, const SizedBox(width: 6)],
        Text(
          label,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: isCompactWebLayout(context) ? 11.5 : 13,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Profile avatar and rating overview
// ---------------------------------------------------------------------

final _profilePhoto = FutureProvider.autoDispose.family<String?, int>((
  ref,
  id,
) async {
  final photo = await FidePhotoService.getPhotoUrlOrNull('$id');
  if (photo != null || !await PlayerPhotoCredit.hasReviewedPortrait(id)) {
    return photo;
  }
  return FidePhotoService.reviewedOriginal(id);
});

class _ProfileAvatar extends ConsumerWidget {
  const _ProfileAvatar({
    required this.fideId,
    required this.name,
    this.memorialSourceIdentity,
    required this.size,
  });

  final int? fideId;
  final String name;
  final String? memorialSourceIdentity;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initials = getPlayerInitials(name);
    final resolved =
        (fideId ?? 0) > 0 ? ref.watch(_profilePhoto(fideId!)) : null;
    final url =
        resolved?.valueOrNull ??
        memorialPlayerPhotoUrl(
          playerName: name,
          sourceIdentity: memorialSourceIdentity,
        );
    final id = fideId?.toString();
    final photo = creatorPortraits[id];
    if (id != null &&
        memorialSourceIdentity == null &&
        (photo != null || reviewedYouTubePlayers.contains(id))) {
      final placeholder = PlayerInitialsAvatar(
        initials: initials,
        size: size,
        borderRadius: 10,
      );
      if (resolved?.isLoading == true) {
        return placeholder;
      }
      void openChannel(String href) {
        final open = ProviderScope.containerOf(
          context,
          listen: false,
        ).read(desktopEditorialLinkOpenerProvider);
        unawaited(open(context, Uri.parse(href)));
      }

      if (photo == null) {
        return CreatorChannelAvatar(
          key: ValueKey(id),
          id: id,
          name: name,
          size: size,
          radius: 10,
          storageUrl: url,
          placeholder: placeholder,
          onLink: openChannel,
        );
      }
      return CreditedPlayerPortrait(
        key: ValueKey(id),
        photo: photo,
        name: name,
        storageUrl: url,
        size: size,
        radius: 10,
        placeholder: placeholder,
        onLink: openChannel,
      );
    }
    final avatar = PlayerInitialsAvatar(
      photoUrl: url,
      initials: initials,
      size: size,
      borderRadius: 10,
    );
    if (url == null || url.isEmpty) return avatar;
    final label = _Header._formatDisplayName(name);
    final creditId =
        memorialSourceIdentity == null || memorialSourceIdentity == id
            ? fideId
            : null;
    return DesktopKeyboardAction(
      label: 'Enlarge photo of $label',
      focusRingRadius: 10,
      child: avatar,
      onPress: () {
        final open = ref.read(desktopEditorialLinkOpenerProvider);
        unawaited(
          showDesktopDialog<void>(
            context,
            builder:
                (ctx) => _PlayerPhotoViewer(
                  label: label,
                  url: url,
                  fideId: creditId,
                  onOpen: (uri) => unawaited(open(ctx, uri)),
                ),
          ),
        );
      },
    );
  }
}

class _PlayerPhotoViewer extends StatelessWidget {
  const _PlayerPhotoViewer({
    required this.label,
    required this.url,
    required this.fideId,
    required this.onOpen,
  });

  final String label;
  final String url;
  final int? fideId;
  final ValueChanged<Uri> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final full = PlayerPhotoCredit.fullSizeUrl(url);
    Widget image(String src) => Image.network(
      src,
      semanticLabel: label,
      fit: BoxFit.contain,
      width: double.infinity,
      height: double.infinity,
      errorBuilder:
          (_, _, _) =>
              src == url
                  ? Center(
                    child: Text(
                      'Photo unavailable',
                      style: TextStyle(color: colors.secondary),
                    ),
                  )
                  : image(url),
    );
    return SafeArea(
      minimum: const EdgeInsets.all(16),
      child: Center(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final side = math.min(
              560.0,
              math.min(
                bounds.maxWidth,
                math.max(170.0, bounds.maxHeight - 128),
              ),
            );
            return SingleChildScrollView(
              child: Container(
                width: side,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.panel,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 1,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          InteractiveViewer(maxScale: 4, child: image(full)),
                          Positioned(
                            right: 10,
                            top: 10,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.panel,
                                shape: BoxShape.circle,
                              ),
                              child: DesktopDialogIconButton(
                                tooltip: 'Close photo',
                                icon: Icons.close_rounded,
                                onPress: () => Navigator.of(context).pop(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colors.foreground,
                              fontSize: 17,
                            ),
                          ),
                          PlayerPhotoCredit(
                            fideId: fideId,
                            photoUrl: url,
                            color: colors.secondary,
                            linkColor: colors.accent,
                            onOpen: onOpen,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RatingOverviewRow extends StatelessWidget {
  const _RatingOverviewRow({
    required this.ratings,
    required this.history,
    required this.historyLoading,
    required this.selected,
    required this.onSelect,
    this.isMemorial = false,
  });

  /// Today's ratings, or a Memorial player's peaks.
  final _ProfileRatings ratings;
  final FideRatingHistory? history;
  final bool historyLoading;
  final bool isMemorial;
  final GameTimeControlFilter selected;
  final ValueChanged<GameTimeControlFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final gap = SizedBox(width: isCompactWebLayout(context) ? 6 : 10);
    return Row(
      children: [
        _card(
          type: FideRatingHistoryType.classical,
          label: 'Classical',
          asset: PngAsset.classicalIcon,
          rating: ratings.classical,
          accent: context.chessColors.accent,
          filter: GameTimeControlFilter.classical,
        ),
        gap,
        _card(
          type: FideRatingHistoryType.rapid,
          label: 'Rapid',
          asset: PngAsset.rapidIcon,
          rating: ratings.rapid,
          accent: const Color(0xFFF4B942),
          filter: GameTimeControlFilter.rapid,
        ),
        gap,
        _card(
          type: FideRatingHistoryType.blitz,
          label: 'Blitz',
          asset: PngAsset.blitzIcon,
          rating: ratings.blitz,
          accent: const Color(0xFFD16DF0),
          filter: GameTimeControlFilter.blitz,
        ),
      ],
    );
  }

  Widget _card({
    required FideRatingHistoryType type,
    required String label,
    required String asset,
    required int? rating,
    required Color accent,
    required GameTimeControlFilter filter,
  }) {
    // A finished career has a peak and a whole curve, not a last year.
    final recent = isMemorial ? null : history?.cardTrend(type);
    final career = isMemorial ? history?.seriesFor(type) : null;
    final peak = (rating ?? 0) > 0 ? rating : null;
    final peakPoint =
        career?.where((point) => point.rating == peak).firstOrNull;
    return Expanded(
      child: _OverviewRatingCard(
        label: label,
        asset: asset,
        value: isMemorial ? peak : recent?.current ?? rating,
        games: recent?.games,
        change: recent?.change,
        trend: career ?? recent?.series ?? const [],
        historyLoading: historyLoading,
        ratedNote:
            !isMemorial
                ? 'Current FIDE rating'
                : peakPoint == null
                ? 'Peak rating'
                : 'Peak · ${_ratingMonthLabel(peakPoint.month)}',
        accent: accent,
        selected: selected == filter,
        onTap: () => onSelect(filter),
      ),
    );
  }
}

class _OverviewRatingCard extends StatefulWidget {
  const _OverviewRatingCard({
    required this.label,
    required this.asset,
    required this.value,
    required this.games,
    required this.change,
    required this.trend,
    required this.historyLoading,
    required this.ratedNote,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String asset;
  final int? value;
  final int? games;
  final int? change;
  final List<FideRatingHistoryPoint> trend;
  final bool historyLoading;

  /// Under a rating that has no count of games to show.
  final String ratedNote;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_OverviewRatingCard> createState() => _OverviewRatingCardState();
}

class _OverviewRatingCardState extends State<_OverviewRatingCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) return _PhoneRatingCard(widget);
    final selected = widget.selected;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DesktopTooltip(
            message:
                selected
                    ? 'Clear ${widget.label.toLowerCase()} filter'
                    : 'Filter games by ${widget.label.toLowerCase()}',
            child: SingleMotionBuilder(
              value: _hover ? 1.008 : 1.0,
              motion: DesktopMotion.hover,
              builder:
                  (context, scale, child) =>
                      MotionScale(scale: scale, child: child),
              // Fill and border ride the same hover spring as the scale
              // (dx = hover, dy = selected) instead of a separate 140 ms
              // tween, so the hover reads as one motion. The 0.2 px of
              // extra selected border is taken back out of the padding so
              // the content never shifts while the border width blends.
              child: MotionBuilder<Offset>(
                value: Offset(_hover ? 1.0 : 0.0, selected ? 1.0 : 0.0),
                motion: DesktopMotion.hover,
                converter: MotionConverter.offset,
                builder: (context, v, child) {
                  final h = v.dx.clamp(0.0, 1.0);
                  final s = v.dy.clamp(0.0, 1.0);
                  final extraBorder = 0.2 * s;
                  return Container(
                    height: _grown(context, 112),
                    padding: EdgeInsets.fromLTRB(
                      16 - extraBorder,
                      14 - extraBorder,
                      14 - extraBorder,
                      13 - extraBorder,
                    ),
                    decoration: BoxDecoration(
                      color: Color.lerp(
                        Color.lerp(
                          context.chessColors.panel,
                          context.chessColors.hover,
                          h,
                        ),
                        context.chessColors.accent.withValues(alpha: 0.12),
                        s,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color:
                            Color.lerp(
                              Color.lerp(
                                context.chessColors.divider,
                                context.chessColors.accent.withValues(
                                  alpha: 0.3,
                                ),
                                h,
                              ),
                              context.chessColors.accent.withValues(
                                alpha: 0.62,
                              ),
                              s,
                            )!,
                        width: 1 + extraBorder,
                      ),
                    ),
                    child: child,
                  );
                },
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Image.asset(
                                widget.asset,
                                color: context.chessColors.tempoAssetTint(
                                  widget.asset,
                                ),
                                width: 14,
                                height: 14,
                                cacheWidth:
                                    (14 *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .round(),
                                cacheHeight:
                                    (14 *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .round(),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                widget.label,
                                style: TextStyle(
                                  color:
                                      selected
                                          ? context.chessColors.accent
                                          : context.chessColors.secondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  widget.value?.toString() ?? '—',
                                  style: TextStyle(
                                    color:
                                        widget.value == null
                                            ? context.chessColors.muted
                                            : context.chessColors.foreground,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    height: 1,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (widget.change case final change?) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    _signedRatingChange(change),
                                    style: TextStyle(
                                      color: _ratingTrendColor(
                                        context,
                                        change,
                                        widget.accent,
                                      ),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 7),
                          _RatingCardFootnote(
                            rated: widget.value != null,
                            ratedNote: widget.ratedNote,
                            games: widget.games,
                            historyLoading: widget.historyLoading,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 4,
                      child: SizedBox(
                        height: 58,
                        child:
                            widget.historyLoading && widget.trend.isEmpty
                                ? Center(
                                  child: SizedBox.square(
                                    dimension: 16,
                                    child: DesktopSpinner(
                                      strokeWidth: 1.8,
                                      color: widget.accent,
                                    ),
                                  ),
                                )
                                : widget.trend.length < 2
                                ? null
                                : _InteractiveRatingSparkline(
                                  points: widget.trend,
                                  color: _ratingTrendColor(
                                    context,
                                    widget.change,
                                    widget.accent,
                                  ),
                                ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RatingCardFootnote extends StatelessWidget {
  const _RatingCardFootnote({
    required this.rated,
    required this.ratedNote,
    required this.games,
    required this.historyLoading,
  });

  final bool rated;
  final String ratedNote;
  final int? games;
  final bool historyLoading;

  @override
  Widget build(BuildContext context) {
    final games = this.games;
    return Text(
      historyLoading
          ? 'Loading history…'
          : !rated
          ? 'Not rated'
          : games == null
          ? ratedNote
          : '${formatCompactCount(games)} '
              '${games == 1 ? 'game' : 'games'} · past year',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.metadata,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// "+53", "−6" with a real minus sign, or "±0".
String _signedRatingChange(int change) => switch (change) {
  > 0 => '+$change',
  0 => '±0',
  _ => '−${-change}',
};

Color _ratingTrendColor(BuildContext context, int? change, Color accent) {
  if (change == null || change == 0) return accent;
  if (change > 0) return context.chessColors.statusGreen;
  return context.chessColors.error;
}

class _InteractiveRatingSparkline extends StatefulWidget {
  const _InteractiveRatingSparkline({
    required this.points,
    required this.color,
  });

  final List<FideRatingHistoryPoint> points;
  final Color color;

  @override
  State<_InteractiveRatingSparkline> createState() =>
      _InteractiveRatingSparklineState();
}

class _InteractiveRatingSparklineState
    extends State<_InteractiveRatingSparkline> {
  int? _hoveredIndex;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MouseRegion(
          onExit: (_) {
            if (_hoveredIndex != null) setState(() => _hoveredIndex = null);
          },
          onHover: (event) {
            const inset = 4.0;
            final plotWidth = constraints.maxWidth - inset * 2;
            if (plotWidth <= 0) return;
            final next = closestRatingPointIndex(
              event.localPosition.dx,
              inset,
              constraints.maxWidth - inset,
              widget.points.length,
            );
            if (next != _hoveredIndex) setState(() => _hoveredIndex = next);
          },
          child: CustomPaint(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            painter: _RatingSparklinePainter(
              palette: context.chessColors,
              points: widget.points,
              color: widget.color,
              hoveredIndex: _hoveredIndex,
            ),
          ),
        );
      },
    );
  }
}

class _RatingSparklinePainter extends CustomPainter {
  final ChessColors palette;
  const _RatingSparklinePainter({
    required this.palette,
    required this.points,
    required this.color,
    required this.hoveredIndex,
  });

  final List<FideRatingHistoryPoint> points;
  final Color color;
  final int? hoveredIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || points.length < 2) return;
    final values = points.map((point) => point.rating).toList(growable: false);
    final minValue = values.reduce((a, b) => a < b ? a : b).toDouble();
    final maxValue = values.reduce((a, b) => a > b ? a : b).toDouble();
    final spread = (maxValue - minValue).abs();
    final ratingPadding = spread < 40 ? 8.0 : spread * 0.16;
    final domainMin = minValue - ratingPadding;
    final domainSpread = spread + ratingPadding * 2;
    const horizontalInset = 4.0;
    const verticalInset = 5.0;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x =
          horizontalInset +
          (size.width - horizontalInset * 2) * i / (values.length - 1);
      final normalized = (values[i].toDouble() - domainMin) / domainSpread;
      final y =
          size.height -
          verticalInset -
          normalized * (size.height - verticalInset * 2);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final plotEnd = size.width - horizontalInset;
    canvas.drawPath(
      Path.from(path)
        ..lineTo(plotEnd, size.height)
        ..lineTo(horizontalInset, size.height)
        ..close(),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.2), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    if (hoveredIndex == null) {
      final normalized = (values.last.toDouble() - domainMin) / domainSpread;
      canvas.drawCircle(
        Offset(
          plotEnd,
          size.height -
              verticalInset -
              normalized * (size.height - verticalInset * 2),
        ),
        3,
        Paint()..color = color,
      );
    }

    final hover = hoveredIndex;
    if (hover != null && hover >= 0 && hover < points.length) {
      final x =
          horizontalInset +
          (size.width - horizontalInset * 2) * hover / (points.length - 1);
      final normalized =
          (points[hover].rating.toDouble() - domainMin) / domainSpread;
      final y =
          size.height -
          verticalInset -
          normalized * (size.height - verticalInset * 2);
      final point = Offset(x, y);
      canvas.drawLine(
        Offset(x, verticalInset),
        Offset(x, size.height - verticalInset),
        Paint()
          ..color = palette.foreground.withValues(alpha: 0.16)
          ..strokeWidth = 0.8,
      );
      canvas.drawCircle(
        point,
        5,
        Paint()..color = palette.background.withValues(alpha: 0.94),
      );
      canvas.drawCircle(point, 2.8, Paint()..color = color);
      _paintRatingTooltip(
        palette,
        canvas,
        Rect.fromLTRB(0, 0, size.width, size.height),
        point,
        points[hover],
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RatingSparklinePainter oldDelegate) {
    if (oldDelegate.palette != palette) return true;
    return oldDelegate.color != color ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.points != points;
  }
}

enum _RatingHistoryRange {
  oneYear(12, '1Y'),
  twoYears(24, '2Y'),
  threeYears(36, '3Y'),
  all(null, 'All');

  const _RatingHistoryRange(this.months, this.label);

  final int? months;
  final String label;
}

class _RatingHistoryPanel extends StatefulWidget {
  const _RatingHistoryPanel({
    required this.history,
    required this.loading,
    required this.initialTimeControl,
    this.memorial = false,
    this.fill = false,
  });

  final FideRatingHistory? history;
  final bool loading;
  final GameTimeControlFilter initialTimeControl;

  /// A finished career: the whole curve, with no recent years to pick and no
  /// current rating.
  final bool memorial;

  /// Take the height of the panel beside it instead of a fixed one.
  final bool fill;

  @override
  State<_RatingHistoryPanel> createState() => _RatingHistoryPanelState();
}

class _RatingHistoryPanelState extends State<_RatingHistoryPanel> {
  late FideRatingHistoryType _type;
  _RatingHistoryRange _range = _RatingHistoryRange.all;

  @override
  void initState() {
    super.initState();
    _type = _historyTypeForFilter(widget.initialTimeControl);
  }

  @override
  void didUpdateWidget(covariant _RatingHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTimeControl != widget.initialTimeControl &&
        widget.initialTimeControl != GameTimeControlFilter.all) {
      _type = _historyTypeForFilter(widget.initialTimeControl);
    }
  }

  /// A phone has no peak cards above the chart.
  Widget _phonePeak(
    BuildContext context,
    List<FideRatingHistoryPoint> series,
    Color accent,
  ) {
    if (series.isEmpty) return const SizedBox.shrink();
    final peak = series.reduce((a, b) => b.rating > a.rating ? b : a);
    return FittedBox(
      alignment: Alignment.centerRight,
      fit: BoxFit.scaleDown,
      child: Text.rich(
        TextSpan(
          text: 'Peak ',
          children: [
            TextSpan(
              text: '${peak.rating}',
              style: TextStyle(color: accent, fontWeight: FontWeight.w800),
            ),
            TextSpan(text: ' · ${_ratingMonthLabel(peak.month)}'),
          ],
        ),
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final series =
        widget.history?.chartSeries(_type, months: _range.months) ?? const [];
    final accent = _ratingHistoryAccent(context.chessColors, _type);
    final current =
        series.isEmpty || widget.memorial ? null : series.last.rating;
    final phone = isCompactWebLayout(context);
    final landscape = phone && MediaQuery.sizeOf(context).width >= 640;

    return Container(
      height:
          widget.fill
              ? null
              : !phone
              ? 292
              : landscape
              ? 174
              : 222,
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: BucketedLayoutBuilder<bool>(
        bucket: (constraints) => constraints.maxWidth >= 760,
        builder: (context, wide) {
          final formats = SizedBox(
            width: phone ? double.infinity : 286,
            child: DesktopSegmentedTabs<FideRatingHistoryType>(
              tabs: const [
                DesktopSegmentedTab(
                  value: FideRatingHistoryType.classical,
                  label: 'Classical',
                ),
                DesktopSegmentedTab(
                  value: FideRatingHistoryType.rapid,
                  label: 'Rapid',
                ),
                DesktopSegmentedTab(
                  value: FideRatingHistoryType.blitz,
                  label: 'Blitz',
                ),
              ],
              selected: _type,
              expand: true,
              onChanged: (value) => setState(() => _type = value),
            ),
          );
          final ranges = SizedBox(
            width: phone ? double.infinity : 226,
            child: DesktopSegmentedTabs<_RatingHistoryRange>(
              tabs: [
                for (final range in _RatingHistoryRange.values)
                  DesktopSegmentedTab(value: range, label: range.label),
              ],
              selected: _range,
              expand: true,
              onChanged: (value) => setState(() => _range = value),
            ),
          );
          final controls = [
            formats,
            if (!widget.memorial) ...[const SizedBox(width: 8), ranges],
          ];
          final title = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Rating history',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                    ),
                  ),
                  if (!phone && current != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      '$current',
                      style: TextStyle(
                        color: accent,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              if (!phone) ...[
                const SizedBox(height: 2),
                Text(
                  widget.memorial
                      ? 'Published FIDE ratings'
                      : 'Monthly FIDE ratings',
                  style: TextStyle(
                    color: context.chessColors.metadata,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          );
          final header =
              landscape
                  ? Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: title,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(flex: 5, child: formats),
                      if (!widget.memorial) ...[
                        const SizedBox(width: 8),
                        Expanded(flex: 4, child: ranges),
                      ],
                    ],
                  )
                  : phone
                  ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: FittedBox(
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.scaleDown,
                              child: title,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 7,
                            child:
                                widget.memorial
                                    ? _phonePeak(context, series, accent)
                                    : ranges,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      formats,
                    ],
                  )
                  : wide
                  ? Row(children: [title, const Spacer(), ...controls])
                  : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 8),
                      DesktopScrollHost(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: controls),
                        ),
                      ),
                    ],
                  );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 10),
              Expanded(
                child:
                    widget.loading
                        ? Center(
                          child: SizedBox.square(
                            dimension: 18,
                            child: DesktopSpinner(
                              strokeWidth: 1.8,
                              color: accent,
                            ),
                          ),
                        )
                        : series.length < 2
                        ? Center(
                          child: Text(
                            'Rating history is unavailable for this format.',
                            style: TextStyle(
                              color: context.chessColors.metadata,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        )
                        : _InteractiveRatingHistoryChart(
                          points: series,
                          color: accent,
                        ),
              ),
            ],
          );
        },
      ),
    );
  }
}

FideRatingHistoryType _historyTypeForFilter(GameTimeControlFilter filter) {
  switch (filter) {
    case GameTimeControlFilter.rapid:
      return FideRatingHistoryType.rapid;
    case GameTimeControlFilter.blitz:
      return FideRatingHistoryType.blitz;
    case GameTimeControlFilter.classical:
    case GameTimeControlFilter.all:
      return FideRatingHistoryType.classical;
  }
}

Color _ratingHistoryAccent(ChessColors colors, FideRatingHistoryType type) {
  switch (type) {
    case FideRatingHistoryType.classical:
      return colors.accent;
    case FideRatingHistoryType.rapid:
      return colors.isLight ? colors.highlight : const Color(0xFFF4B942);
    case FideRatingHistoryType.blitz:
      return colors.isLight ? const Color(0xFF763294) : const Color(0xFFD16DF0);
  }
}

class _InteractiveRatingHistoryChart extends StatefulWidget {
  const _InteractiveRatingHistoryChart({
    required this.points,
    required this.color,
  });

  final List<FideRatingHistoryPoint> points;
  final Color color;

  @override
  State<_InteractiveRatingHistoryChart> createState() =>
      _InteractiveRatingHistoryChartState();
}

class _InteractiveRatingHistoryChartState
    extends State<_InteractiveRatingHistoryChart> {
  int? _hoveredIndex;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final phone = isCompactWebLayout(context);
        void highlight(double x) {
          const plotLeft = 46.0;
          final plotRight = constraints.maxWidth - 10;
          final next =
              x < plotLeft || x > plotRight
                  ? null
                  : closestRatingPointIndex(
                    x,
                    plotLeft,
                    plotRight,
                    widget.points.length,
                  );
          if (next != _hoveredIndex) setState(() => _hoveredIndex = next);
        }

        final chart = MouseRegion(
          onExit: (_) {
            if (_hoveredIndex != null) setState(() => _hoveredIndex = null);
          },
          onHover: (event) => highlight(event.localPosition.dx),
          child: CustomPaint(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            painter: _RatingHistoryChartPainter(
              palette: context.chessColors,
              fontFamily: DefaultTextStyle.of(context).style.fontFamily,
              points: widget.points,
              color: widget.color,
              hoveredIndex: _hoveredIndex,
            ),
          ),
        );
        if (!phone) return chart;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => highlight(details.localPosition.dx),
          child: chart,
        );
      },
    );
  }
}

@visibleForTesting
int closestRatingPointIndex(
  double x,
  double plotLeft,
  double plotRight,
  int pointCount,
) {
  if (pointCount <= 1 || plotRight <= plotLeft) return 0;
  final ratio = ((x - plotLeft) / (plotRight - plotLeft)).clamp(0.0, 1.0);
  return (ratio * (pointCount - 1)).round();
}

/// Round ratings for the chart's grid lines between [low] and [high], at most
/// [most] intervals apart.
List<int> _ratingChartTicks(double low, double high, int most) {
  final step = const [
    5, 10, 20, 25, 50, 100, 200, 250, 500, //
  ].firstWhere((step) => (high - low) / step <= most, orElse: () => 1000);
  return [
    for (var value = (low / step).ceil() * step; value <= high; value += step)
      value,
  ];
}

class _RatingHistoryChartPainter extends CustomPainter {
  final ChessColors palette;
  const _RatingHistoryChartPainter({
    required this.palette,
    required this.fontFamily,
    required this.points,
    required this.color,
    required this.hoveredIndex,
  });

  final String? fontFamily;
  final List<FideRatingHistoryPoint> points;
  final Color color;
  final int? hoveredIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width < 100 || size.height < 80) return;

    final ratings = points.map((point) => point.rating).toList(growable: false);
    final minRating = ratings.reduce((a, b) => a < b ? a : b).toDouble();
    final maxRating = ratings.reduce((a, b) => a > b ? a : b).toDouble();
    final spread = (maxRating - minRating).abs();
    final padding = spread < 40 ? 12.0 : spread * 0.1;
    final domainMin = minRating - padding;
    final domainMax = maxRating + padding;
    final domainSpread = domainMax - domainMin;
    final plot = Rect.fromLTRB(46, 8, size.width - 10, size.height - 25);
    final gridPaint =
        Paint()
          ..color = palette.divider.withValues(alpha: 0.72)
          ..strokeWidth = 0.8;
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, gridPaint);

    for (final value in _ratingChartTicks(
      domainMin,
      domainMax,
      (plot.height / 40).round().clamp(3, 6),
    )) {
      final y = plot.bottom - plot.height * (value - domainMin) / domainSpread;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      _paintChartLabel(
        canvas,
        '$value',
        Offset(plot.left - 8, y),
        color: palette.metadata,
        fontFamily: fontFamily,
        alignRight: true,
        centerVertically: true,
      );
    }

    final line = Path();
    for (var index = 0; index < points.length; index++) {
      final x = plot.left + plot.width * index / (points.length - 1);
      final normalized = (points[index].rating - domainMin) / domainSpread;
      final y = plot.bottom - plot.height * normalized;
      if (index == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    final area =
        Path.from(line)
          ..lineTo(plot.right, plot.bottom)
          ..lineTo(plot.left, plot.bottom)
          ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.24),
            color.withValues(alpha: 0.015),
          ],
        ).createShader(plot),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    final spansSeveralYears =
        points.last.month.year - points.first.month.year >= 3;
    if (spansSeveralYears) {
      // A year stands under its January, not under the nearest third.
      final januaries = [
        for (final (index, point) in points.indexed)
          if (point.month.month == 1) index,
      ];
      final every = (januaries.length * 44 / plot.width).ceil();
      for (var i = 0; i < januaries.length; i += every < 1 ? 1 : every) {
        final x = plot.left + plot.width * januaries[i] / (points.length - 1);
        _paintChartLabel(
          canvas,
          '${points[januaries[i]].month.year}',
          Offset(x, plot.bottom + 8),
          color: palette.metadata,
          fontFamily: fontFamily,
          centerHorizontally: x < plot.right - 14,
          alignRight: x >= plot.right - 14,
        );
      }
    } else {
      final labelIndexes =
          <int>{
              0,
              ((points.length - 1) / 3).round(),
              ((points.length - 1) * 2 / 3).round(),
              points.length - 1,
            }.toList()
            ..sort();
      for (var label = 0; label < labelIndexes.length; label++) {
        final pointIndex = labelIndexes[label];
        final x = plot.left + plot.width * pointIndex / (points.length - 1);
        _paintChartLabel(
          canvas,
          _ratingMonthLabel(points[pointIndex].month),
          Offset(x, plot.bottom + 8),
          color: palette.metadata,
          fontFamily: fontFamily,
          centerHorizontally: label > 0 && label < labelIndexes.length - 1,
          alignRight: label == labelIndexes.length - 1,
        );
      }
    }

    final last = Offset(
      plot.right,
      plot.bottom -
          plot.height * (points.last.rating - domainMin) / domainSpread,
    );
    canvas.drawCircle(
      last,
      6.2,
      Paint()
        ..color = color.withValues(alpha: 0.22)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(last, 3.4, Paint()..color = color);

    final hover = hoveredIndex;
    if (hover != null && hover >= 0 && hover < points.length) {
      final point = points[hover];
      final pointOffset = Offset(
        plot.left + plot.width * hover / (points.length - 1),
        plot.bottom - plot.height * (point.rating - domainMin) / domainSpread,
      );
      canvas.drawLine(
        Offset(pointOffset.dx, plot.top),
        Offset(pointOffset.dx, plot.bottom),
        Paint()
          ..color = palette.foreground.withValues(alpha: 0.18)
          ..strokeWidth = 0.9,
      );
      canvas.drawCircle(
        pointOffset,
        6,
        Paint()..color = palette.background.withValues(alpha: 0.92),
      );
      canvas.drawCircle(pointOffset, 3.5, Paint()..color = color);
      _paintRatingTooltip(
        palette,
        canvas,
        plot,
        pointOffset,
        point,
        fontFamily: fontFamily,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RatingHistoryChartPainter oldDelegate) {
    if (oldDelegate.palette != palette) return true;
    return oldDelegate.fontFamily != fontFamily ||
        oldDelegate.color != color ||
        oldDelegate.points != points ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}

void _paintRatingTooltip(
  ChessColors palette,
  Canvas canvas,
  Rect plot,
  Offset point,
  FideRatingHistoryPoint rating, {
  String? fontFamily,
}) {
  final textPainter = TextPainter(
    text: TextSpan(
      style: TextStyle(fontFamily: fontFamily),
      children: [
        TextSpan(
          text: _ratingMonthLabel(rating.month),
          style: TextStyle(
            color: palette.secondary,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
        TextSpan(
          text: '   ${rating.rating}',
          style: TextStyle(
            color: palette.foreground,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final tooltipSize = Size(textPainter.width + 16, textPainter.height + 12);
  var left = point.dx + 10;
  if (left + tooltipSize.width > plot.right) {
    left = point.dx - tooltipSize.width - 10;
  }
  final top =
      (point.dy - tooltipSize.height - 9)
          .clamp(plot.top, plot.bottom - tooltipSize.height)
          .toDouble();
  final rect = Rect.fromLTWH(left, top, tooltipSize.width, tooltipSize.height);
  final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));
  canvas.drawRRect(rrect, Paint()..color = palette.hover);
  canvas.drawRRect(
    rrect,
    Paint()
      ..color = palette.foreground.withValues(alpha: 0.16)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke,
  );
  textPainter.paint(canvas, Offset(left + 8, top + 6));
}

void _paintChartLabel(
  Canvas canvas,
  String text,
  Offset anchor, {
  required Color color,
  String? fontFamily,
  bool alignRight = false,
  bool centerHorizontally = false,
  bool centerVertically = false,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: fontFamily,
        color: color,
        fontSize: 10.5,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  var dx = anchor.dx;
  var dy = anchor.dy;
  if (alignRight) dx -= painter.width;
  if (centerHorizontally) dx -= painter.width / 2;
  if (centerVertically) dy -= painter.height / 2;
  painter.paint(canvas, Offset(dx, dy));
}

String _ratingMonthLabel(DateTime month) {
  const labels = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${labels[month.month - 1]} ${month.year}';
}

// ---------------------------------------------------------------------
// Right pane (tabs + body)
// ---------------------------------------------------------------------

/// The profile's header and tab strip above the selected section. On
/// desktop the header folds into a [CollapsedHeaderBar] (player, tabs and
/// the favorite) while the section's list scrolls. The phone keeps its
/// header in place: its rating cards filter the games and pick the history
/// series, so they stay in view.
class _RightPane extends ConsumerWidget {
  const _RightPane({
    required this.header,
    required this.overview,
    required this.games,
    required this.events,
    required this.requestedTab,
    required this.onSelectTab,
    required this.hasActiveFilter,
    required this.isTwicLoading,
    required this.filteredGameCount,
    required this.isGameCountLoading,
    required this.activeKey,
    required this.fideId,
    required this.playerName,
    required this.playerTitle,
    required this.birthday,
    required this.editorial,
    required this.memorialSourceIdentity,
  });

  final _Header header;
  final Widget overview;
  final Widget games;
  final Widget events;
  final PlayerProfileSection requestedTab;
  final ValueChanged<PlayerProfileSection> onSelectTab;
  final bool hasActiveFilter;
  final bool isTwicLoading;
  final int filteredGameCount;
  final bool isGameCountLoading;
  final PlayerProfileKey activeKey;
  final int? fideId;
  final String playerName;
  final String? playerTitle;
  final String? birthday;
  final AsyncValue<PlayerEditorial>? editorial;
  final String? memorialSourceIdentity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memorialIdentity = memorialSourceIdentity?.trim();
    final isMemorial = memorialIdentity?.isNotEmpty == true;
    final id = fideId;
    final publication = editorial?.valueOrNull;
    final biography = publication?.about;
    final newsCount = publication?.newsCount ?? 0;
    final sections = playerProfileSectionsFor(
      isMemorial: isMemorial,
      hasAbout:
          biography != null ||
          requestedTab == PlayerProfileSection.about &&
              (editorial?.isLoading == true || editorial?.hasError == true),
      showNews:
          newsCount > 0 ||
          (publication != null && publication.news == null) ||
          (editorial != null && requestedTab == PlayerProfileSection.news),
    );
    final currentTab =
        sections.contains(requestedTab)
            ? requestedTab
            : isMemorial
            ? PlayerProfileSection.about
            : PlayerProfileSection.overview;

    void retryEditorial() {
      if (id != null) ref.invalidate(playerEditorialProvider(id));
    }

    _TabStrip tabStrip({bool inBar = false}) => _TabStrip(
      current: currentTab,
      onSelect: onSelectTab,
      gameCount: filteredGameCount,
      gameCountLoading: isGameCountLoading,
      hasActiveFilter: hasActiveFilter,
      newsCount: newsCount,
      sections: sections,
      inBar: inBar,
    );

    final phone = isCompactWebLayout(context);
    return CollapsingHeaderLayout(
      enabled: !phone,
      resetKey: currentTab,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Divider(height: 1, thickness: 1, color: context.chessColors.divider),
          tabStrip(),
        ],
      ),
      collapsedBar:
          phone
              ? null
              : _ProfileCollapsedBar(
                profile: header,
                tabs: tabStrip(inBar: true),
              ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IndicatorBar(
            hasActiveFilter: hasActiveFilter,
            isLoading: isTwicLoading,
          ),
          Expanded(
            child: PersistentIndexedStack(
              index: sections.indexOf(currentTab),
              sizing: StackFit.expand,
              children: [
                for (final section in sections)
                  KeyedSubtree(
                    key: ValueKey(section),
                    child: switch (section) {
                      PlayerProfileSection.about =>
                        isMemorial
                            ? MemorialPlayerAboutView(
                              sourceIdentity: memorialIdentity!,
                              playerName: playerName,
                            )
                            : biography != null
                            ? PlayerBiographyView(
                              biography: biography,
                              title: playerTitle,
                              birthday: birthday,
                              peakClassical: publication?.peakClassical,
                            )
                            : PlayerEditorialStatus(
                              loading: editorial?.isLoading == true,
                              message: 'Could not load the player biography.',
                              onRetry: retryEditorial,
                            ),
                      PlayerProfileSection.overview => overview,
                      PlayerProfileSection.games => games,
                      PlayerProfileSection.events => events,
                      PlayerProfileSection.news => PlayerRelatedNewsView(
                        playerName: _Header._formatDisplayName(playerName),
                        editorial: editorial!,
                        onRetry: retryEditorial,
                      ),
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The desktop profile header folded to one line: the player, the section
/// tabs and the favorite. The rest is one click away.
class _ProfileCollapsedBar extends StatelessWidget {
  const _ProfileCollapsedBar({required this.profile, required this.tabs});

  final _Header profile;
  final Widget tabs;

  @override
  Widget build(BuildContext context) {
    final flag = _Header._federationMark(context, profile.federation);
    final title = profile.title?.trim() ?? '';
    return CollapsedHeaderBar(
      title: _Header._formatDisplayName(profile.name, profile.federation),
      revealLabel: 'Show player details',
      titleMaxWidth: 300,
      leading:
          flag == null && title.isEmpty
              ? null
              : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (flag != null) flag,
                  if (flag != null && title.isNotEmpty)
                    const SizedBox(width: 8),
                  if (title.isNotEmpty)
                    Text(
                      title,
                      style: TextStyle(
                        color: context.chessColors.accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.25,
                      ),
                    ),
                ],
              ),
      navigation: tabs,
      scrollNavigation: false,
      trailingMinWidth: 720,
      trailing: [
        DesktopFavoriteButton(
          selected: profile.isFavorite,
          onPress: profile.onToggleFavorite,
        ),
      ],
    );
  }
}

/// The desktop profile's side edge: the header, the tab labels and the
/// Games search row all start on it.
const double _profileEdge = PageGrid.gutter;

/// A desktop tab's label inset inside its underline.
const double _tabLabelInset = 14;

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.current,
    required this.onSelect,
    required this.gameCount,
    required this.gameCountLoading,
    required this.hasActiveFilter,
    required this.newsCount,
    required this.sections,
    this.inBar = false,
  });
  final PlayerProfileSection current;
  final ValueChanged<PlayerProfileSection> onSelect;
  final int gameCount;
  final bool gameCountLoading;
  final bool hasActiveFilter;
  final int newsCount;
  final List<PlayerProfileSection> sections;

  /// Laid out inside the folded header bar, which brings its own border and
  /// padding.
  final bool inBar;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) {
      return Row(
        children: [
          for (final section in sections)
            Expanded(
              flex: section == PlayerProfileSection.overview ? 13 : 10,
              child: Semantics(
                selected: section == current,
                button: true,
                child: _TabUnderlineItem(
                  label: section.label,
                  badge:
                      sections.length > 3 ||
                              section != PlayerProfileSection.games
                          ? null
                          : gameCountLoading
                          ? '…'
                          : formatCompactCount(gameCount),
                  emphasizeBadge: hasActiveFilter,
                  selected: section == current,
                  onTap: () => onSelect(section),
                ),
              ),
            ),
        ],
      );
    }
    return Container(
      decoration:
          inBar
              ? null
              : BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: context.chessColors.divider),
                ),
              ),
      // Each tab pads its label by [_tabLabelInset], so the first label
      // starts on the profile header's edge.
      padding: EdgeInsets.symmetric(
        horizontal: inBar ? 0 : _profileEdge - _tabLabelInset,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final section in sections)
              _TabUnderlineItem(
                label: section.label,
                badge: switch (section) {
                  PlayerProfileSection.games =>
                    gameCountLoading ? '…' : formatCompactCount(gameCount),
                  PlayerProfileSection.news when newsCount > 0 =>
                    formatCompactCount(newsCount),
                  _ => null,
                },
                emphasizeBadge:
                    section == PlayerProfileSection.games && hasActiveFilter,
                selected: section == current,
                onTap: () => onSelect(section),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabUnderlineItem extends StatefulWidget {
  const _TabUnderlineItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
    this.emphasizeBadge = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final bool emphasizeBadge;

  @override
  State<_TabUnderlineItem> createState() => _TabUnderlineItemState();
}

class _TabUnderlineItemState extends State<_TabUnderlineItem> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hover) {
            setState(() => _hover = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hover) {
            setState(() => _hover = true);
          }
        },
        onExit: (_) {
          if (_hover || _pressed) {
            setState(() {
              _hover = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: SingleMotionBuilder(
            value: _pressed ? -1.5 : (_hover ? -0.5 : 0.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, dy, child) =>
                    MotionTranslate(offset: Offset(0, dy), child: child),
            // The label colour fades on the same hover spring as the
            // lift instead of snapping 70% -> 100% white under a glide.
            child: SingleMotionBuilder(
              value: _hover ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, h, _) {
                final fg =
                    selected
                        ? context.chessColors.accent
                        : Color.lerp(
                          context.chessColors.secondary,
                          context.chessColors.foreground,
                          h.clamp(0.0, 1.0),
                        )!;
                return _tabUnderlineBody(selected, fg);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabUnderlineBody(bool selected, Color fg) {
    final phone = isCompactWebLayout(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: phone ? 3 : _tabLabelInset,
        vertical: 12,
      ),
      height: phone ? 44 : null,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: selected ? context.chessColors.accent : Colors.transparent,
            width: 2,
          ),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                letterSpacing: 0.1,
              ),
            ),
            if (widget.badge != null) ...[
              const SizedBox(width: 7),
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minWidth: 24),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color:
                      widget.emphasizeBadge
                          ? context.chessColors.accent.withValues(alpha: 0.14)
                          : context.chessColors.foreground.withValues(
                            alpha: 0.055,
                          ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        widget.emphasizeBadge
                            ? context.chessColors.accent.withValues(alpha: 0.32)
                            : context.chessColors.divider,
                  ),
                ),
                child: Text(
                  widget.badge!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color:
                        widget.emphasizeBadge
                            ? context.chessColors.accent
                            : context.chessColors.secondary,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IndicatorBar extends StatelessWidget {
  const _IndicatorBar({required this.hasActiveFilter, required this.isLoading});

  final bool hasActiveFilter;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    if (!hasActiveFilter && !isLoading) return const SizedBox(height: 2);
    if (isLoading) {
      return SizedBox(
        height: 2,
        child: DesktopLinearProgress(
          backgroundColor: Color(0x33B36F00),
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        ),
      );
    }
    return Container(
      height: 2,
      color: context.chessColors.accent.withValues(alpha: 0.7),
    );
  }
}

// ---------------------------------------------------------------------
// About body
// ---------------------------------------------------------------------

class _AboutBody extends ConsumerWidget {
  const _AboutBody({
    required this.activeKey,
    required this.fideId,
    required this.playerName,
    required this.ratings,
    required this.downloadedDatabaseDetails,
    required this.currentTimeControl,
    required this.isActive,
    required this.onSelectTimeControl,
    required this.onShowEvents,
  });

  final PlayerProfileKey activeKey;
  final int? fideId;
  final String playerName;
  final _ProfileRatings ratings;
  final Widget? downloadedDatabaseDetails;
  final GameTimeControlFilter currentTimeControl;
  final bool isActive;
  final ValueChanged<GameTimeControlFilter> onSelectTimeControl;
  final VoidCallback onShowEvents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerProfileGamesKeyProvider(activeKey));
    final isTwic = activeKey.source == PlayerProfileDataSource.twic;
    final analyticsAsync =
        isTwic
            ? ref.watch(
              twicPlayerStatsProvider(
                TwicPlayerStatsRequest(
                  playerKey: activeKey,
                  scope: TwicStatsScope.allGames,
                ),
              ),
            )
            : AsyncValue<PlayerAnalytics?>.data(
              state.allGames.isEmpty
                  ? null
                  : ref.watch(
                    playerAnalyticsProvider(
                      PlayerAnalyticsRequest(
                        fideId: fideId,
                        playerName: playerName,
                        games: state.allGames,
                      ),
                    ),
                  ),
            );
    final analytics = analyticsAsync.valueOrNull;
    final phone = isCompactWebLayout(context);
    final memorialIdentity = activeKey.memorialSourceIdentity?.trim() ?? '';
    final isMemorial = memorialIdentity.isNotEmpty;
    // Tabs build before they open, and a Memorial profile opens on About:
    // its ratings wait until somebody comes here.
    final AsyncValue<FideRatingHistory?>? historyAsync =
        isMemorial
            ? isActive
                ? ref.watch(memorialRatingHistoryProvider(memorialIdentity))
                : null
            : fideId != null && fideId! > 0
            ? ref.watch(fideRatingHistoryProvider(fideId!))
            : null;

    Widget details;
    if (analytics != null) {
      details = _OverviewDashboard(
        analytics: analytics,
        ratingHistory: historyAsync?.valueOrNull,
        ratingHistoryLoading: historyAsync?.isLoading ?? false,
        isMemorial: isMemorial,
        currentTimeControl: currentTimeControl,
        selectedResult: state.playerResultFilter,
        selectedColor: state.filter.color,
        selectedEco: state.filter.eco,
        // A Memorial player has no Events tab to go on to.
        recentEventsPanel:
            isMemorial
                ? null
                : _RecentEventsPanel(
                  activeKey: activeKey,
                  fideId: fideId,
                  onShowAll: onShowEvents,
                ),
        onSelectResult: (filter) {
          final next =
              state.playerResultFilter == filter
                  ? PlayerResultFilter.all
                  : filter;
          ref
              .read(playerProfileGamesKeyProvider(activeKey).notifier)
              .mergeFilter(playerResultFilter: next);
        },
        onSelectColor: (color) {
          final next =
              state.filter.color == color ? GameColorFilter.all : color;
          ref
              .read(playerProfileGamesKeyProvider(activeKey).notifier)
              .mergeFilter(
                color: next,
                eco: next == GameColorFilter.all ? null : GameEcoFilter.all,
              );
        },
        onSelectEco: (eco) {
          final current = state.filter.eco.code?.toUpperCase();
          final next =
              current == eco.toUpperCase()
                  ? GameEcoFilter.all
                  : GameEcoFilter.forCode(eco);
          ref
              .read(playerProfileGamesKeyProvider(activeKey).notifier)
              .mergeFilter(eco: next);
        },
      );
    } else if (analyticsAsync.hasError ||
        (state.error != null && state.allGames.isEmpty)) {
      details = _OverviewStatusPanel(
        message:
            analyticsAsync.hasError
                ? analyticsAsync.error.toString()
                : state.error!,
        isError: true,
      );
    } else if (analyticsAsync.isLoading || state.isLoading) {
      details = const _OverviewStatusPanel(
        message: 'Loading player statistics…',
        isLoading: true,
      );
    } else {
      details = const _OverviewStatusPanel(
        message: 'No completed games are available for this overview yet.',
      );
    }

    return DesktopScrollHost(
      child: SingleChildScrollView(
        physics: const DesktopScrollPhysics(),
        padding:
            phone
                ? const EdgeInsets.fromLTRB(20, 12, 20, 76)
                : PageGrid.sides(context, top: 16, bottom: 24, phone: 20),
        child: PlayerProfileStrayClickGuard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!phone) ...[
                _RatingOverviewRow(
                  ratings: ratings,
                  history: historyAsync?.valueOrNull,
                  historyLoading: historyAsync?.isLoading ?? false,
                  selected: currentTimeControl,
                  onSelect: onSelectTimeControl,
                  isMemorial: isMemorial,
                ),
                const SizedBox(height: 14),
              ],
              // Some Memorial players have ratings on file and no games.
              if (analytics == null &&
                  (phone || isMemorial && !analyticsAsync.isLoading) &&
                  historyAsync?.valueOrNull != null) ...[
                _RatingHistoryPanel(
                  history: historyAsync!.valueOrNull,
                  loading: false,
                  initialTimeControl: currentTimeControl,
                  memorial: isMemorial,
                ),
                const SizedBox(height: 12),
              ],
              details,
              if (phone && downloadedDatabaseDetails != null) ...[
                const SizedBox(height: 16),
                downloadedDatabaseDetails!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ignores pointer input briefly after the Overview mounts.
///
/// Search results open a profile on a single click, so the second click of a
/// double-click lands on the freshly opened Overview, right where the centred
/// search palette was: the middle rating card. That silently turned on the
/// Rapid filter (Trello #1409). The guard outlasts a double-click's gap and is
/// too short for a deliberate click to notice.
@visibleForTesting
class PlayerProfileStrayClickGuard extends StatefulWidget {
  const PlayerProfileStrayClickGuard({super.key, required this.child});

  static const Duration settleDuration = Duration(milliseconds: 400);

  final Widget child;

  @override
  State<PlayerProfileStrayClickGuard> createState() =>
      _PlayerProfileStrayClickGuardState();
}

class _PlayerProfileStrayClickGuardState
    extends State<PlayerProfileStrayClickGuard> {
  Timer? _settle;
  bool _settling = true;

  @override
  void initState() {
    super.initState();
    _settle = Timer(PlayerProfileStrayClickGuard.settleDuration, () {
      if (mounted) setState(() => _settling = false);
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(ignoring: _settling, child: widget.child);
}

class _OverviewStatusPanel extends StatelessWidget {
  const _OverviewStatusPanel({
    required this.message,
    this.isError = false,
    this.isLoading = false,
  });

  final String message;
  final bool isError;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 112,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color:
              isError
                  ? context.chessColors.error.withValues(alpha: 0.42)
                  : context.chessColors.divider,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isError)
            Icon(
              Icons.error_outline_rounded,
              size: 17,
              color: context.chessColors.error,
            )
          else if (isLoading)
            SizedBox(
              width: 14,
              height: 14,
              child: DesktopSpinner(
                strokeWidth: 1.6,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            )
          else
            Icon(
              Icons.info_outline_rounded,
              size: 17,
              color: context.chessColors.muted,
            ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color:
                    isError
                        ? context.chessColors.error
                        : context.chessColors.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewDashboard extends StatelessWidget {
  const _OverviewDashboard({
    required this.analytics,
    required this.ratingHistory,
    required this.ratingHistoryLoading,
    required this.isMemorial,
    required this.currentTimeControl,
    required this.selectedResult,
    required this.selectedColor,
    required this.selectedEco,
    required this.recentEventsPanel,
    required this.onSelectResult,
    required this.onSelectColor,
    required this.onSelectEco,
  });

  final PlayerAnalytics analytics;
  final FideRatingHistory? ratingHistory;
  final bool ratingHistoryLoading;
  final bool isMemorial;
  final GameTimeControlFilter currentTimeControl;
  final PlayerResultFilter selectedResult;
  final GameColorFilter selectedColor;
  final GameEcoFilter selectedEco;
  final Widget? recentEventsPanel;
  final ValueChanged<PlayerResultFilter> onSelectResult;
  final ValueChanged<GameColorFilter> onSelectColor;
  final ValueChanged<String> onSelectEco;

  Widget _phonePerformance() {
    final results = analytics.resultStats;
    final sides = analytics.colorStats;
    return PhoneProfilePerformance(
      total: PhonePerformanceRecord(
        results.wins,
        results.draws,
        results.losses,
      ),
      white: PhonePerformanceRecord(
        sides.whiteWins,
        sides.whiteDraws,
        sides.whiteLosses,
      ),
      black: PhonePerformanceRecord(
        sides.blackWins,
        sides.blackDraws,
        sides.blackLosses,
      ),
      averageOpponent: analytics.avgOpponentRating,
      selectedOutcome:
          selectedResult == PlayerResultFilter.all ? null : selectedResult.name,
      selectedWhite: switch (selectedColor) {
        GameColorFilter.all => null,
        GameColorFilter.white => true,
        GameColorFilter.black => false,
      },
      onOutcome:
          (value) => onSelectResult(PlayerResultFilter.values.byName(value)),
      onSide:
          (white) => onSelectColor(
            white ? GameColorFilter.white : GameColorFilter.black,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilds only when the wide/narrow breakpoint flips, not on every
    // resize frame.
    return BucketedLayoutBuilder<bool>(
      bucket: (constraints) => constraints.maxWidth >= 1040,
      builder: (context, wide) {
        final chart = _RatingHistoryPanel(
          history: ratingHistory,
          loading: ratingHistoryLoading,
          initialTimeControl: currentTimeControl,
          memorial: isMemorial,
          fill: wide && !isCompactWebLayout(context),
        );
        final openings = _OpeningTable(
          stats: analytics.openingStats,
          selected: selectedEco,
          onSelect: onSelectEco,
        );
        if (isCompactWebLayout(context)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _phonePerformance(),
              if (analytics.recentForm.isNotEmpty) ...[
                const SizedBox(height: 12),
                _RecentFormStrip(form: analytics.recentForm.take(10).toList()),
              ],
              const SizedBox(height: 20),
              chart,
              const SizedBox(height: 12),
              openings,
              if (recentEventsPanel case final events?) ...[
                const SizedBox(height: 12),
                events,
              ],
            ],
          );
        }
        final performance = DesktopPlayerProfileResultSummary(
          stats: analytics.resultStats,
          title: 'Overall performance',
          embedded: true,
          selected: selectedResult,
          avgOpponentRating: analytics.avgOpponentRating,
          recentForm: analytics.recentForm,
          onSelect: onSelectResult,
        );
        final colors = _ColorStatsRow(
          stats: analytics.colorStats,
          selected: selectedColor,
          onSelect: onSelectColor,
        );
        final performanceColumn = Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.chessColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              performance,
              Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: context.chessColors.divider),
              ),
              const _SectionTitle(title: 'Performance by color'),
              const SizedBox(height: 8),
              colors,
            ],
          ),
        );
        final recentEvents = recentEventsPanel;
        // Both rows share one split, so their panels line up.
        const left = 62, right = 38;
        const gap = SizedBox(width: 12);
        Widget stacked(Widget first, Widget second) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 12), second],
        );
        // The chart has no height of its own: it takes the performance
        // panel's, which leaves no hole between the rows.
        final top =
            wide
                ? Stack(
                  children: [
                    Row(
                      children: [
                        const Spacer(flex: left),
                        gap,
                        Expanded(flex: right, child: performanceColumn),
                      ],
                    ),
                    Positioned.fill(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: left, child: chart),
                          gap,
                          const Spacer(flex: right),
                        ],
                      ),
                    ),
                  ],
                )
                : stacked(chart, performanceColumn);
        final lower =
            recentEvents == null
                ? openings
                : wide
                ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: left, child: openings),
                    gap,
                    Expanded(flex: right, child: recentEvents),
                  ],
                )
                : stacked(openings, recentEvents);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [top, const SizedBox(height: 12), lower],
        );
      },
    );
  }
}

// Archive events can have titles as IDs. Only open confirmed broadcasts,
// using the same lookup for Overview, Games and Events.
Map<String, GroupEventCardModel> _profileEventCards(
  WidgetRef ref,
  PlayerProfileKey key,
  int? fideId,
) {
  if (key.source == PlayerProfileDataSource.twic) {
    return ref.watch(playerTwicEventCardsProvider(key)).valueOrNull ?? const {};
  }
  if (fideId == null || fideId <= 0) return const {};
  return ref.watch(playerEventCardsProvider(fideId)).valueOrNull ?? const {};
}

class _RecentEventsPanel extends ConsumerWidget {
  const _RecentEventsPanel({
    required this.activeKey,
    required this.fideId,
    required this.onShowAll,
  });

  final PlayerProfileKey activeKey;
  final int? fideId;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(playerEventsKeyProvider(activeKey));
    final events = result.valueOrNull ?? const [];
    final visible = events.take(4).toList(growable: false);
    final cards = _profileEventCards(ref, activeKey, fideId);
    return _OverviewPanel(
      title: 'Recent tournaments',
      actionLabel: events.isEmpty ? null : 'View all',
      onAction: events.isEmpty ? null : onShowAll,
      child:
          result.isLoading && visible.isEmpty
              ? const _CompactLoadingRow(label: 'Loading tournaments…')
              : visible.isEmpty
              ? const _CompactEmptyRow(label: 'No tournaments on file yet.')
              : Column(
                children: [
                  for (var i = 0; i < visible.length; i++) ...[
                    _RecentEventRow(
                      event: visible[i],
                      onTap: switch (cards[visible[i].tourId]) {
                        final card? => () => setActiveTournament(ref, card),
                        null => null,
                      },
                    ),
                  ],
                ],
              ),
    );
  }
}

class _RecentEventRow extends StatefulWidget {
  const _RecentEventRow({required this.event, required this.onTap});

  final PlayerEventData event;
  final VoidCallback? onTap;

  @override
  State<_RecentEventRow> createState() => _RecentEventRowState();
}

class _RecentEventRowState extends State<_RecentEventRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final games = widget.event.gamesPlayed;
    final score = widget.event.score;
    return ClickCursor(
      enabled: widget.onTap != null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = widget.onTap != null),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            height: _grown(context, 48),
            decoration: BoxDecoration(
              color: context.chessColors.hover.withValues(
                alpha: _hover ? 0.78 : 0,
              ),
              border: Border(
                top: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.event.tourName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatProfileEventDates(
                          widget.event.startDate,
                          widget.event.endDate,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.metadata,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  score == null
                      ? '$games games'
                      : '${_fmtScoreValue(score)}/$games',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                // Keeps the scores in one column when only some events open.
                SizedBox(
                  width: 22,
                  child:
                      widget.onTap == null
                          ? null
                          : Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: context.chessColors.secondary,
                          ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OverviewPanel extends StatelessWidget {
  const _OverviewPanel({
    required this.title,
    required this.child,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 10),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _SectionTitle(title: title)),
              if (actionLabel != null && onAction != null)
                ClickCursor(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onAction,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3,
                      ),
                      child: Text(
                        actionLabel!,
                        style: TextStyle(
                          color: context.chessColors.accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 17),
          child,
        ],
      ),
    );
  }
}

class _CompactLoadingRow extends StatelessWidget {
  const _CompactLoadingRow({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: DesktopSpinner(
              strokeWidth: 1.5,
              valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactEmptyRow extends StatelessWidget {
  const _CompactEmptyRow({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(color: context.chessColors.metadata, fontSize: 12.5),
      ),
    );
  }
}

String _fmtScoreValue(double score) {
  return score == score.roundToDouble()
      ? score.toInt().toString()
      : score.toStringAsFixed(1);
}

String _formatProfileEventDates(DateTime? start, DateTime? end) {
  final dates = eventDatesLabel(start, end);
  return dates.isEmpty ? 'Date unavailable' : dates;
}

class DesktopPlayerProfileResultSummary extends StatelessWidget {
  const DesktopPlayerProfileResultSummary({
    super.key,
    required this.stats,
    required this.selected,
    required this.onSelect,
    this.title = 'Results',
    this.embedded = false,
    this.avgOpponentRating,
    this.recentForm = const [],
  });
  final ResultStatistics stats;
  final PlayerResultFilter selected;
  final ValueChanged<PlayerResultFilter> onSelect;
  final String title;
  final bool embedded;
  final int? avgOpponentRating;
  final List<double> recentForm;

  @override
  Widget build(BuildContext context) {
    final total = stats.totalGames;
    final winPct = total == 0 ? 0.0 : stats.wins / total;
    final drawPct = total == 0 ? 0.0 : stats.draws / total;
    final lossPct = total == 0 ? 0.0 : stats.losses / total;
    final pills = [
      _ResultPill(
        label: 'Won',
        value: stats.wins,
        color: context.chessColors.statusGreen,
        pct: winPct,
        selected: selected == PlayerResultFilter.win,
        onTap: () => onSelect(PlayerResultFilter.win),
      ),
      _ResultPill(
        label: 'Draw',
        value: stats.draws,
        color: context.chessColors.draw,
        pct: drawPct,
        selected: selected == PlayerResultFilter.draw,
        onTap: () => onSelect(PlayerResultFilter.draw),
      ),
      _ResultPill(
        label: 'Lost',
        value: stats.losses,
        color: context.chessColors.error,
        pct: lossPct,
        selected: selected == PlayerResultFilter.loss,
        onTap: () => onSelect(PlayerResultFilter.loss),
      ),
    ];

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(
          title: title,
          subtitle: '${formatCompactCount(total)} completed games',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: pills[0]),
            const SizedBox(width: 8),
            Expanded(child: pills[1]),
            const SizedBox(width: 8),
            Expanded(child: pills[2]),
          ],
        ),
        const SizedBox(height: 12),
        _ProfileResultDistribution(stats: stats),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  if (total > 0)
                    _MicroStat(
                      label: 'Score',
                      value: '${(stats.score * 100).toStringAsFixed(1)}%',
                    ),
                  if ((avgOpponentRating ?? 0) > 0)
                    _MicroStat(
                      label: 'Avg opponent',
                      value: '$avgOpponentRating',
                    ),
                ],
              ),
            ),
            if (recentForm.isNotEmpty && !isCompactWebLayout(context))
              _RecentFormStrip(form: recentForm.take(10).toList()),
          ],
        ),
        if (recentForm.isNotEmpty && isCompactWebLayout(context)) ...[
          const SizedBox(height: 8),
          _RecentFormStrip(form: recentForm.take(10).toList()),
        ],
      ],
    );
    if (embedded) return content;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: content,
    );
  }
}

class _ProfileResultDistribution extends StatelessWidget {
  const _ProfileResultDistribution({required this.stats, this.height = 7});

  final ResultStatistics stats;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (stats.totalGames <= 0) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: context.chessColors.divider,
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stats.wins > 0)
              Expanded(
                flex: stats.wins,
                child: ColoredBox(color: context.chessColors.statusGreen),
              ),
            if (stats.draws > 0)
              Expanded(
                flex: stats.draws,
                child: const ColoredBox(color: Color(0xFF6D7487)),
              ),
            if (stats.losses > 0)
              Expanded(
                flex: stats.losses,
                child: ColoredBox(color: context.chessColors.error),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecentFormStrip extends StatelessWidget {
  const _RecentFormStrip({required this.form});

  final List<double> form;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Form',
          style: TextStyle(
            color: context.chessColors.metadata,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 7),
        for (final result in form) ...[
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color:
                  result >= 0.75
                      ? context.chessColors.statusGreen
                      : (result <= 0.25
                          ? context.chessColors.error
                          : const Color(0xFF747B8D)),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 3),
        ],
      ],
    );
  }
}

class _ResultPill extends StatelessWidget {
  const _ResultPill({
    required this.label,
    required this.value,
    required this.color,
    required this.pct,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final int value;
  final Color color;
  final double pct;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DesktopTooltip(
          message: selected ? 'Clear result filter' : 'Filter games by $label',
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: color.withValues(
                alpha:
                    context.chessColors.isLight
                        ? (selected ? .12 : .06)
                        : (selected ? .2 : .12),
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: color.withValues(alpha: selected ? 0.72 : 0.4),
              ),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(pct * 100).toStringAsFixed(1)}%',
                      style: TextStyle(
                        color: color,
                        fontSize: 18,
                        height: 1,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          formatCompactCount(value),
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorStatsRow extends StatelessWidget {
  const _ColorStatsRow({
    required this.stats,
    required this.selected,
    required this.onSelect,
  });
  final ColorStatistics stats;
  final GameColorFilter selected;
  final ValueChanged<GameColorFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final whiteCard = _ColorCard(
      isWhite: true,
      games: stats.whiteGames,
      wins: stats.whiteWins,
      draws: stats.whiteDraws,
      losses: stats.whiteLosses,
      score: stats.whiteScore,
      selected: selected == GameColorFilter.white,
      onTap: () => onSelect(GameColorFilter.white),
    );
    final blackCard = _ColorCard(
      isWhite: false,
      games: stats.blackGames,
      wins: stats.blackWins,
      draws: stats.blackDraws,
      losses: stats.blackLosses,
      score: stats.blackScore,
      selected: selected == GameColorFilter.black,
      onTap: () => onSelect(GameColorFilter.black),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 520) {
          return Column(
            children: [whiteCard, const SizedBox(height: 10), blackCard],
          );
        }
        return Row(
          children: [
            Expanded(child: whiteCard),
            const SizedBox(width: 10),
            Expanded(child: blackCard),
          ],
        );
      },
    );
  }
}

class _ColorCard extends StatelessWidget {
  const _ColorCard({
    required this.isWhite,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.score,
    required this.selected,
    required this.onTap,
  });

  final bool isWhite;
  final int games;
  final int wins;
  final int draws;
  final int losses;
  final double score;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DesktopTooltip(
          message:
              selected
                  ? 'Clear color filter'
                  : 'Filter games played as ${isWhite ? 'White' : 'Black'}',
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color:
                  selected
                      ? context.chessColors.accent.withValues(alpha: 0.1)
                      : context.chessColors.hover.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color:
                    selected
                        ? context.chessColors.accent.withValues(alpha: 0.48)
                        : context.chessColors.divider,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: isWhite ? Colors.white : Colors.black,
                        shape: BoxShape.circle,
                        // The white disc needs an edge on a light panel too.
                        border:
                            isWhite && !context.chessColors.isLight
                                ? null
                                : Border.all(
                                  color: context.chessColors.foreground
                                      .withValues(alpha: 0.4),
                                ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isWhite ? 'As White' : 'As Black',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${formatCompactCount(games)} games',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.metadata,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text(
                      games == 0 ? '–' : '${(score * 100).round()}%',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _ProfileResultDistribution(
                  stats: ResultStatistics(
                    totalGames: games,
                    wins: wins,
                    draws: draws,
                    losses: losses,
                  ),
                  height: 5,
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    _MicroStat(
                      label: 'Won',
                      value: formatCompactCount(wins),
                      color: context.chessColors.statusGreen,
                    ),
                    _MicroStat(
                      label: 'Draw',
                      value: formatCompactCount(draws),
                      color: context.chessColors.draw,
                    ),
                    _MicroStat(
                      label: 'Lost',
                      value: formatCompactCount(losses),
                      color: context.chessColors.error,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MicroStat extends StatelessWidget {
  const _MicroStat({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: context.chessColors.metadata,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          value,
          style: TextStyle(
            color: color ?? context.chessColors.foreground,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _OpeningTable extends StatelessWidget {
  const _OpeningTable({
    required this.stats,
    required this.selected,
    required this.onSelect,
  });
  final List<OpeningStatistic> stats;
  final GameEcoFilter selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final groups = playerProfileOpeningResultGroups(stats);
    if (groups.best.isEmpty && groups.worst.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: Text(
          'No opening data yet.',
          style: TextStyle(color: context.chessColors.metadata, fontSize: 12.5),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle(
            title: 'Opening results',
            subtitle: 'Among this player’s most played openings',
          ),
          const SizedBox(height: 12),
          BucketedLayoutBuilder<bool>(
            bucket: (constraints) => constraints.maxWidth < 720,
            builder: (context, narrow) {
              final best = _OpeningResultGroup(
                title: 'Best results',
                color: context.chessColors.statusGreen,
                stats: groups.best,
                selected: selected,
                onSelect: onSelect,
              );
              final worst = _OpeningResultGroup(
                title: 'Lowest scores',
                color: context.chessColors.error,
                stats: groups.worst,
                selected: selected,
                onSelect: onSelect,
              );
              if (narrow || groups.worst.isEmpty) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    best,
                    if (groups.worst.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      worst,
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: best),
                  const SizedBox(width: 28),
                  Expanded(child: worst),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

@visibleForTesting
({List<OpeningStatistic> best, List<OpeningStatistic> worst})
playerProfileOpeningResultGroups(
  Iterable<OpeningStatistic> stats, {
  int limit = 4,
}) {
  final known = stats.where(shouldShowPlayerProfileOpening).toList();
  if (known.isEmpty || limit <= 0) return (best: const [], worst: const []);

  final maxCount = known
      .map((stat) => stat.count)
      .reduce((a, b) => a > b ? a : b);
  final proportionalFloor = (maxCount / 10).ceil();
  final sampleFloor = proportionalFloor < 3 ? 3 : proportionalFloor;
  var eligible = known.where((stat) => stat.count >= sampleFloor).toList();
  if (eligible.length < 2) eligible = known;
  eligible.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : b.count.compareTo(a.count);
  });

  final perSide = eligible.length >= limit * 2 ? limit : (eligible.length ~/ 2);
  if (perSide == 0) {
    return (best: [eligible.first], worst: const []);
  }
  return (
    best: eligible.take(perSide).toList(growable: false),
    worst: eligible.reversed.take(perSide).toList(growable: false),
  );
}

@visibleForTesting
bool shouldShowPlayerProfileOpening(OpeningStatistic stat) {
  final eco = stat.eco.trim().toLowerCase();
  final opening = stat.openingName?.trim().toLowerCase() ?? '';
  return eco.isNotEmpty &&
      eco != 'unknown' &&
      !eco.startsWith('unknown') &&
      opening.isNotEmpty &&
      opening != 'unknown' &&
      !opening.startsWith('unknown');
}

class _OpeningResultGroup extends StatelessWidget {
  const _OpeningResultGroup({
    required this.title,
    required this.color,
    required this.stats,
    required this.selected,
    required this.onSelect,
  });

  final String title;
  final Color color;
  final List<OpeningStatistic> stats;
  final GameEcoFilter selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final heading = TextStyle(
      color: context.chessColors.metadata,
      fontSize: 12,
      fontWeight: FontWeight.w500,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: heading.copyWith(
                    color: context.chessColors.secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text('Games and score', style: heading),
            ],
          ),
        ),
        for (final stat in stats)
          _OpeningRow(
            stat: stat,
            selected: selected.code?.toUpperCase() == stat.eco.toUpperCase(),
            onTap: () => onSelect(stat.eco),
          ),
      ],
    );
  }
}

class _OpeningRow extends StatelessWidget {
  const _OpeningRow({
    required this.stat,
    required this.selected,
    required this.onTap,
  });
  final OpeningStatistic stat;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    final scorePct = stat.score;
    final scoreColor =
        scorePct >= 0.55
            ? context.chessColors.statusGreen
            : (scorePct <= 0.45
                ? context.chessColors.error
                : context.chessColors.secondary);
    final name = stat.openingName ?? '—';
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: DesktopTooltip(
            message:
                selected
                    ? 'Clear ${stat.eco} opening filter'
                    : 'Filter games by ${stat.eco} $name',
            child: Container(
              height: _grown(context, 39),
              decoration: BoxDecoration(
                color:
                    selected
                        ? context.chessColors.accent.withValues(alpha: 0.1)
                        : Colors.transparent,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: _grown(context, phone ? 38 : 44),
                    child: Text(
                      stat.eco,
                      style: TextStyle(
                        color: context.chessColors.accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: _grown(context, 36),
                    child: Text(
                      '${stat.count}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: phone ? 36 : 60,
                    child: _OpeningResultBar(stat: stat),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: _grown(context, 36),
                    child: Text(
                      '${(scorePct * 100).toStringAsFixed(0)}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: scoreColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpeningResultBar extends StatelessWidget {
  const _OpeningResultBar({required this.stat});

  final OpeningStatistic stat;

  @override
  Widget build(BuildContext context) {
    if (stat.count <= 0) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: 6,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stat.wins > 0)
              Expanded(
                flex: stat.wins,
                child: ColoredBox(color: context.chessColors.statusGreen),
              ),
            if (stat.draws > 0)
              Expanded(
                flex: stat.draws,
                child: const ColoredBox(color: Color(0xFF6D7487)),
              ),
            if (stat.losses > 0)
              Expanded(
                flex: stat.losses,
                child: ColoredBox(color: context.chessColors.error),
              ),
          ],
        ),
      ),
    );
  }
}

/// A [size] that grows with the reader's text size, so labels stay whole when
/// the browser enlarges text.
double _grown(BuildContext context, double size) =>
    size * math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }
}

/// In landscape a search field and the dock can leave less height than
/// the status text, particularly while the keyboard is visible.
class _ProfileStatus extends StatelessWidget {
  const _ProfileStatus({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child:
        isCompactWebLayout(context)
            ? SingleChildScrollView(primary: false, child: child)
            : child,
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return _ProfileStatus(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 32,
              color: context.chessColors.error,
            ),
            const SizedBox(height: 12),
            Text(
              'Failed to load',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Games body
// ---------------------------------------------------------------------

class _GamesBody extends ConsumerStatefulWidget {
  const _GamesBody({
    required this.tabId,
    required this.activeKey,
    required this.playerName,
    required this.dataSource,
    required this.isActive,
  });

  final String tabId;
  final PlayerProfileKey activeKey;
  final String playerName;
  final PlayerProfileDataSource dataSource;
  final bool isActive;

  @override
  ConsumerState<_GamesBody> createState() => _GamesBodyState();
}

enum _ProfileGamesView { matchups, table, cards }

class _GamesBodyState extends ConsumerState<_GamesBody> {
  final _scrollController = DesktopScrollController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  Timer? _debounce;
  final Set<String> _selectedGameIds = <String>{};
  bool _isLoadingAllPagesForSelection = false;
  _ProfileGamesView _view = _ProfileGamesView.matchups;
  bool _showFilters = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (widget.dataSource != PlayerProfileDataSource.twic) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels < pos.maxScrollExtent - 480) return;
    ref
        .read(playerProfileGamesKeyProvider(widget.activeKey).notifier)
        .loadMore();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      ref
          .read(playerProfileGamesKeyProvider(widget.activeKey).notifier)
          .setSearchQuery(value);
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    _searchFocusNode.unfocus();
    ref
        .read(playerProfileGamesKeyProvider(widget.activeKey).notifier)
        .setSearchQuery('');
  }

  Future<void> _showRowContextMenu({
    required Offset globalPos,
    required GamesTourModel game,
  }) async {
    final canSaveToLibrary = canSaveDesktopGameToLibrary(game);
    final picked = await showDesktopContextMenu<_RowAction>(
      context: context,
      position: globalPos,
      width: 248,
      entries: [
        const DesktopContextMenuItem(
          value: _RowAction.open,
          icon: Icons.open_in_new_rounded,
          label: 'Open game',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.openBackground,
          icon: Icons.tab_unselected_rounded,
          label: 'Open in background',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.openNewWindow,
          icon: Icons.open_in_browser_rounded,
          label: 'Open in new window',
        ),
        if (canSaveToLibrary) ...[
          const DesktopContextMenuDivider(),
          const DesktopContextMenuItem(
            value: _RowAction.saveToLibrary,
            icon: Icons.library_add_outlined,
            label: 'Save to library',
          ),
        ],
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _RowAction.share,
          icon: Icons.share_rounded,
          label: 'Share Game',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.copyShareLink,
          icon: Icons.copy_rounded,
          label: 'Copy share link',
        ),
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _RowAction.openWhiteProfile,
          icon: Icons.person_outline_rounded,
          label: 'Open White profile',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.openBlackProfile,
          icon: Icons.person_2_outlined,
          label: 'Open Black profile',
        ),
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _RowAction.copyId,
          icon: Icons.tag_rounded,
          label: 'Copy game ID',
        ),
      ],
    );
    if (picked == null || !mounted) return;
    final routeGames = _currentRouteGames();
    final routeTitle = _currentRouteTitle();
    final routeGamesContinuation = BoardTabGamesContinuation.playerProfile(
      widget.activeKey,
    );
    // Opens admit themselves (player-profile provenance). Save, share and the
    // share link are content actions on the same provenance; the saved-game
    // quota is decided by the save flow itself.
    final contentAction = switch (picked) {
      _RowAction.saveToLibrary => DesktopAction.save,
      _RowAction.share || _RowAction.copyShareLink => DesktopAction.share,
      _ => null,
    };
    if (contentAction != null) {
      final container = ProviderScope.containerOf(context, listen: false);
      final access = await UnfinishedWork.track(
        () => resolveDesktopGameEventAccess(
          container,
          game: game,
          access: const DesktopAccessContext(
            feature: DesktopFeature.playerProfile,
            action: DesktopAction.share,
            origin: DesktopDiscoveryOrigin.playerProfile,
          ).copyWith(
            action: contentAction,
            quota: DesktopQuota.none,
            additions: 0,
          ),
        ),
      );
      if (!mounted ||
          !await requireDesktopAction(
            container,
            access,
            surface: 'player_profile_context_menu',
          ) ||
          !mounted) {
        return;
      }
    }
    switch (picked) {
      case _RowAction.open:
        await openTournamentGameTab(
          ref,
          game,
          '',
          routeTitle: routeTitle,
          routeGames: routeGames,
          routeGamesContinuation: routeGamesContinuation,
          viewSource: ChessboardView.playerProfile,
        );
      case _RowAction.openBackground:
        await openTournamentGameTab(
          ref,
          game,
          '',
          routeTitle: routeTitle,
          routeGames: routeGames,
          routeGamesContinuation: routeGamesContinuation,
          focus: false,
          reuseExisting: false,
          viewSource: ChessboardView.playerProfile,
        );
      case _RowAction.openNewWindow:
        await openBoardGameWindow(
          ref,
          buildTournamentBoardTabArgs(
            game,
            '',
            routeTitle: routeTitle,
            routeGames: routeGames,
            routeGamesContinuation: routeGamesContinuation,
            viewSource: ChessboardView.playerProfile,
          ),
        );
      case _RowAction.saveToLibrary:
        await saveDesktopGameToLibrary(
          context: context,
          ref: ref,
          game: game,
          sourceLabel: widget.playerName,
        );
      case _RowAction.share:
        await showDesktopGameShareDialog(
          context: context,
          ref: ref,
          game: game,
        );
      case _RowAction.copyShareLink:
        await copyResolvedDesktopGameShareUrl(context, ref: ref, game: game);
      case _RowAction.openWhiteProfile:
        _openContextPlayerProfile(ref, game.whitePlayer);
      case _RowAction.openBlackProfile:
        _openContextPlayerProfile(ref, game.blackPlayer);
      case _RowAction.copyId:
        await Clipboard.setData(ClipboardData(text: game.gameId));
    }
  }

  void _toggleGameSelection(String gameId) {
    if (!ref.read(playerGamesSelectionModeProvider(widget.activeKey))) return;
    setState(() {
      if (!_selectedGameIds.add(gameId)) {
        _selectedGameIds.remove(gameId);
      }
    });
  }

  void _replaceGameSelection(Set<String> gameIds) {
    if (!ref.read(playerGamesSelectionModeProvider(widget.activeKey))) return;
    setState(() {
      _selectedGameIds
        ..clear()
        ..addAll(gameIds);
    });
  }

  Future<void> _selectAllFilteredGames(PlayerProfileGamesState state) async {
    // Selecting every game of a profile (and paging the rest in) is a bulk
    // operation: denied => no page loads.
    final totalCount = state.totalCount ?? state.filteredGames.length;
    if ((!kIsWeb || totalCount > 1) &&
        !admitDesktopAction(
          ProviderScope.containerOf(context, listen: false),
          const DesktopAccessContext(
            feature: DesktopFeature.playerProfile,
            action: DesktopAction.bulkSelect,
            origin: DesktopDiscoveryOrigin.playerProfile,
          ),
          surface: 'player_profile_select_all',
        )) {
      return;
    }
    if (_isLoadingAllPagesForSelection) return;
    if (!mounted) return;

    setState(() => _isLoadingAllPagesForSelection = true);
    try {
      if (widget.dataSource == PlayerProfileDataSource.twic &&
          state.hasMorePages) {
        await ref
            .read(playerProfileGamesKeyProvider(widget.activeKey).notifier)
            .loadAllRemainingPages(maxPages: _resolveBulkMaxPages(state));
      }
      final refreshed = ref.read(
        playerProfileGamesKeyProvider(widget.activeKey),
      );
      final ids = refreshed.filteredGames.map((g) => g.gameId).toSet();
      if (!mounted) return;
      setState(() {
        _selectedGameIds
          ..clear()
          ..addAll(ids);
      });
    } finally {
      if (mounted) setState(() => _isLoadingAllPagesForSelection = false);
    }
  }

  int _resolveBulkMaxPages(PlayerProfileGamesState state) {
    const defaultMaxPages = 250;
    const fallbackPageSize = 60;
    final totalCount = state.totalCount;
    if (totalCount == null || totalCount <= 0) return defaultMaxPages;
    final remaining = totalCount - state.allGames.length;
    if (remaining <= 0) return defaultMaxPages;
    return (remaining / fallbackPageSize)
        .ceil()
        .clamp(defaultMaxPages, 5000)
        .toInt();
  }

  Future<void> _addSelectedToLibrary(PlayerProfileGamesState state) async {
    // Saving profile games is a content action on player-profile provenance
    // (several at once is a bulk operation). The saved-game quota is the save
    // flow's own decision.
    if (_selectedGameIds.isNotEmpty &&
        !admitDesktopAction(
          ProviderScope.containerOf(context, listen: false),
          DesktopAccessContext(
            feature: DesktopFeature.playerProfile,
            action:
                _selectedGameIds.length > 1
                    ? DesktopAction.bulkSelect
                    : DesktopAction.save,
            origin: DesktopDiscoveryOrigin.playerProfile,
            quota: DesktopQuota.none,
            additions: 0,
          ),
          surface: 'player_profile_add_selected',
        )) {
      return;
    }
    final selected = state.filteredGames
        .where((game) => _selectedGameIds.contains(game.gameId))
        .toList(growable: false);
    if (selected.isEmpty) {
      _showToast('Select at least one game.');
      return;
    }
    if (selected.length == 1) {
      final container = ProviderScope.containerOf(context, listen: false);
      final access = await resolveDesktopGameEventAccess(
        container,
        game: selected.single,
        access: const DesktopAccessContext(
          feature: DesktopFeature.playerProfile,
          action: DesktopAction.save,
          origin: DesktopDiscoveryOrigin.playerProfile,
          quota: DesktopQuota.none,
          additions: 0,
        ),
      );
      if (!mounted ||
          !await requireDesktopAction(
            container,
            access,
            surface: 'player_profile_save_game',
          ) ||
          !mounted) {
        return;
      }
    }
    await _saveGamesToLibrary(
      context: context,
      ref: ref,
      games: selected,
      sourceLabel: widget.playerName,
    );
  }

  void _showToast(String message, {bool error = false}) {
    if (!mounted) return;
    showDesktopToast(context, message, error: error);
  }

  List<GamesTourModel> _currentRouteGames() {
    final state = ref.read(playerProfileGamesKeyProvider(widget.activeKey));
    return List<GamesTourModel>.of(state.filteredGames, growable: false);
  }

  String _currentRouteTitle() {
    return _playerProfileRouteTitle(widget.playerName);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerProfileGamesKeyProvider(widget.activeKey));
    final selectionMode = ref.watch(
      playerGamesSelectionModeProvider(widget.activeKey),
    );

    ref.listen<bool>(playerGamesSelectionModeProvider(widget.activeKey), (
      previous,
      next,
    ) {
      if (previous == true && next == false && mounted) {
        setState(() {
          _selectedGameIds.clear();
          _isLoadingAllPagesForSelection = false;
        });
      }
    });

    // Keep the search field controller in sync if the upstream state shifts
    // (e.g. clearFilter from another surface).
    if (!_searchFocusNode.hasFocus &&
        _searchController.text != state.searchQuery) {
      _searchController.value = TextEditingValue(
        text: state.searchQuery,
        selection: TextSelection.collapsed(offset: state.searchQuery.length),
      );
    }

    final phone = isCompactWebLayout(context);
    void selectGames() {
      _selectedGameIds.clear();
      ref
          .read(playerGamesSelectionModeProvider(widget.activeKey).notifier)
          .state = true;
    }

    final matchups = phone && _view == _ProfileGamesView.matchups;
    final table = _PlayerGamesTableToggle(
      selected: !matchups && _view != _ProfileGamesView.cards,
      onTap: () => setState(() => _view = _ProfileGamesView.table),
    );
    final cards = GameViewModeToggle(
      showSelectedState: _view == _ProfileGamesView.cards,
      onSelected: (_) => setState(() => _view = _ProfileGamesView.cards),
    );
    final modes =
        phone
            ? Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _PlayerGamesTableToggle(
                  matchups: true,
                  selected: matchups,
                  onTap:
                      () => setState(() => _view = _ProfileGamesView.matchups),
                ),
                table,
                cards,
              ],
            )
            : Row(
              mainAxisSize: MainAxisSize.min,
              children: [table, const SizedBox(width: 8), cards],
            );

    _PlayerGamesFilterRail filters() {
      final controller = ref.read(
        playerProfileGamesKeyProvider(widget.activeKey).notifier,
      );
      return _PlayerGamesFilterRail(
        modes: phone ? modes : null,
        onDismiss: phone ? () => setState(() => _showFilters = false) : null,
        state: state,
        showFormatFilter: widget.dataSource == PlayerProfileDataSource.twic,
        onFilterChanged: controller.applyFilter,
        onPlayerResultChanged: controller.setPlayerResultFilter,
        onClear: controller.clearFilter,
      );
    }

    if (phone && _showFilters) return filters();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!phone || !selectionMode)
          Padding(
            padding:
                phone
                    ? const EdgeInsets.fromLTRB(12, 8, 12, 8)
                    // On the profile header's edge, as the tabs above it.
                    : const EdgeInsets.fromLTRB(
                      _profileEdge,
                      12,
                      _profileEdge,
                      8,
                    ),
            child: Row(
              children: [
                Expanded(
                  child: DesktopSearchField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    hintText:
                        phone
                            ? 'Find a game'
                            : 'Find a game by event, opponent, or opening',
                    onChanged: _onSearchChanged,
                    onClear: _clearSearch,
                  ),
                ),
                if (!selectionMode) ...[
                  const SizedBox(width: 8),
                  if (phone)
                    DesktopHeaderIconButton(
                      icon: Icons.library_add_outlined,
                      tooltip: 'Save to Library',
                      onPress: selectGames,
                    )
                  else
                    DesktopHeaderActionButton(
                      label: 'Save to Library',
                      icon: Icons.library_add_outlined,
                      tooltip: 'Choose games to save to your library',
                      onPress: selectGames,
                    ),
                ],
                const SizedBox(width: 8),
                _FilterButton(
                  hasActive: state.hasActiveFilters,
                  count: state.activeFilterCount,
                  onTap:
                      () => setState(() {
                        _showFilters = !_showFilters;
                      }),
                  onLongPress:
                      state.hasActiveFilters
                          ? () =>
                              ref
                                  .read(
                                    playerProfileGamesKeyProvider(
                                      widget.activeKey,
                                    ).notifier,
                                  )
                                  .clearFilter()
                          : null,
                ),
                if (!phone) ...[const SizedBox(width: 8), modes],
              ],
            ),
          ),
        if (selectionMode)
          _SelectionToolbar(
            selectedCount: _selectedGameIds.length,
            visibleCount: state.filteredGames.length,
            isLoadingAll: _isLoadingAllPagesForSelection,
            onSelectAll: () => _selectAllFilteredGames(state),
            onAddSelected: () => _addSelectedToLibrary(state),
            onCancel: () {
              ref
                  .read(
                    playerGamesSelectionModeProvider(widget.activeKey).notifier,
                  )
                  .state = false;
            },
          ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildBody(state, selectionMode: selectionMode)),
              if (_showFilters) ...[
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: context.chessColors.divider,
                ),
                // The rail's own scroll must not fold or unfold the
                // profile header: only the games list drives it.
                NotificationListener<ScrollNotification>(
                  onNotification: (_) => true,
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: (_) => true,
                    child: SizedBox(width: 304, child: filters()),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBody(
    PlayerProfileGamesState state, {
    required bool selectionMode,
  }) {
    final isTwicBlocking =
        widget.dataSource == PlayerProfileDataSource.twic && state.isLoading;
    if (isTwicBlocking || (state.isLoading && state.allGames.isEmpty)) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    if (state.error != null && state.allGames.isEmpty) {
      return _ErrorState(message: state.error!);
    }
    if (state.allGames.isEmpty) {
      return _EmptyGames(
        memorial:
            widget.activeKey.memorialSourceIdentity?.trim().isNotEmpty == true,
      );
    }

    final games = state.filteredGames;
    if (games.isEmpty) {
      return const _NoFilterResults();
    }

    if (_view != _ProfileGamesView.cards) {
      return _PlayerGamesDatabaseTable(
        active: widget.isActive,
        phoneMatchups:
            _view == _ProfileGamesView.matchups && isCompactWebLayout(context),
        games: games,
        routeTitle: _currentRouteTitle(),
        routeGamesContinuation: BoardTabGamesContinuation.playerProfile(
          widget.activeKey,
        ),
        controller: _scrollController,
        footer:
            isCompactWebLayout(context)
                ? Padding(
                  padding: const EdgeInsets.only(bottom: 76),
                  child: _twicFooter(state),
                )
                : _twicFooter(state),
        selectionMode: selectionMode,
        selectedIds: _selectedGameIds,
        onToggleSelection: _toggleGameSelection,
        onReplaceSelection: _replaceGameSelection,
        onContext: _showRowContextMenu,
      );
    }

    final viewMode = ref.watch(gamesListViewModeProvider);
    final layout = viewMode.desktopLayout;
    final eventsAsync = ref.watch(playerEventsKeyProvider(widget.activeKey));
    final sections = _buildEventSections(
      games: games,
      eventCards: _profileEventCards(
        ref,
        widget.activeKey,
        widget.activeKey.fideId,
      ),
      events: eventsAsync.valueOrNull ?? const [],
    );

    final countrymanIso2 =
        ref.watch(countryDropdownProvider).valueOrNull?.countryCode;

    return _GroupedGamesList(
      tabId: widget.tabId,
      autofocus: widget.isActive,
      enabled: widget.isActive,
      sections: sections,
      routeTitle: _currentRouteTitle(),
      routeGames: games,
      routeGamesContinuation: BoardTabGamesContinuation.playerProfile(
        widget.activeKey,
      ),
      layout: layout,
      controller: _scrollController,
      onContext: _showRowContextMenu,
      selectionMode: selectionMode,
      selectedIds: _selectedGameIds,
      onToggleSelection: _toggleGameSelection,
      profilePlayerName: widget.playerName,
      profileFederationFallback: countrymanIso2,
      footer: _twicFooter(state),
    );
  }

  List<_PlayerGameEventSection> _buildEventSections({
    required List<GamesTourModel> games,
    required Map<String, GroupEventCardModel> eventCards,
    required List<PlayerEventData> events,
  }) {
    final eventDataById = {for (final event in events) event.tourId: event};
    final grouped = <String, List<GamesTourModel>>{};
    for (final game in games) {
      final key = game.tourId.trim().isNotEmpty ? game.tourId : game.tourSlug;
      grouped.putIfAbsent(key ?? 'unknown', () => <GamesTourModel>[]).add(game);
    }

    return [
      for (final entry in grouped.entries)
        _PlayerGameEventSection(
          tourId: entry.key,
          title: _eventTitle(
            tourId: entry.key,
            games: entry.value,
            card: eventCards[entry.key],
            event: eventDataById[entry.key],
          ),
          card: eventCards[entry.key],
          event: eventDataById[entry.key],
          games: entry.value,
          playerScore:
              eventDataById[entry.key]?.score ??
              _computePlayerScore(entry.value),
          canOpenEvent: eventCards[entry.key] != null,
        ),
    ];
  }

  String _eventTitle({
    required String tourId,
    required List<GamesTourModel> games,
    GroupEventCardModel? card,
    PlayerEventData? event,
  }) {
    final fromCard = card?.title.trim();
    if (fromCard != null && fromCard.isNotEmpty) return fromCard;
    final fromEvent = event?.tourName.trim();
    if (fromEvent != null && fromEvent.isNotEmpty) return fromEvent;
    final fromGame = games.isEmpty ? null : gameEventTitle(games.first);
    return fromGame ?? tourId;
  }

  double _computePlayerScore(List<GamesTourModel> eventGames) {
    double score = 0;
    final fideId = widget.activeKey.fideId;
    final playerName = widget.playerName.trim().toLowerCase();

    for (final game in eventGames) {
      var isWhite = false;
      var isBlack = false;
      if (fideId != null) {
        isWhite = game.whitePlayer.fideId == fideId;
        isBlack = game.blackPlayer.fideId == fideId;
      }
      if (!isWhite && !isBlack && playerName.isNotEmpty) {
        isWhite = game.whitePlayer.name.toLowerCase().contains(playerName);
        isBlack = game.blackPlayer.name.toLowerCase().contains(playerName);
      }
      if (!isWhite && !isBlack) continue;

      if ((isWhite && game.gameStatus == GameStatus.whiteWins) ||
          (isBlack && game.gameStatus == GameStatus.blackWins)) {
        score += 1;
      } else if (game.gameStatus == GameStatus.draw) {
        score += 0.5;
      }
    }
    return score;
  }

  Widget? _twicFooter(PlayerProfileGamesState state) {
    if (widget.dataSource != PlayerProfileDataSource.twic) return null;
    if (state.isLoadingMore) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: DesktopSpinner(
              strokeWidth: 1.6,
              valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            ),
          ),
        ),
      );
    }
    if (state.hasMorePages) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: ClickCursor(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap:
                  () =>
                      ref
                          .read(
                            playerProfileGamesKeyProvider(
                              widget.activeKey,
                            ).notifier,
                          )
                          .loadMore(),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: context.chessColors.divider),
                ),
                child: Text(
                  'Load more',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (state.totalCount != null && state.totalCount! > 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Text(
            'Loaded ${formatCompactCount(state.totalCount!)} games',
            style: TextStyle(color: context.chessColors.muted, fontSize: 11),
          ),
        ),
      );
    }
    return null;
  }
}

class _SelectionToolbar extends StatelessWidget {
  const _SelectionToolbar({
    required this.selectedCount,
    required this.visibleCount,
    required this.isLoadingAll,
    required this.onSelectAll,
    required this.onAddSelected,
    required this.onCancel,
  });

  final int selectedCount;
  final int visibleCount;
  final bool isLoadingAll;
  final VoidCallback onSelectAll;
  final VoidCallback onAddSelected;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '$selectedCount selected',
                style: TextStyle(color: context.chessColors.foreground),
              ),
            ),
            DesktopDialogIconButton(
              tooltip: 'Select filtered games',
              icon: Icons.select_all_rounded,
              onPress: isLoadingAll ? null : onSelectAll,
            ),
            DesktopDialogIconButton(
              tooltip: 'Save selected games',
              icon: Icons.library_add_outlined,
              onPress: selectedCount == 0 ? null : onAddSelected,
            ),
            DesktopDialogIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Cancel selection',
              onPress: onCancel,
            ),
          ],
        ),
      );
    }
    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        margin: PageGrid.sides(context, bottom: 10, phone: 20),
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: context.chessColors.accent.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.checklist_rounded,
              size: 16,
              color: context.chessColors.accent.withValues(alpha: 0.95),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                selectedCount == 0
                    ? 'Choose games to save'
                    : '$selectedCount selected',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            DesktopDialogButton(
              label:
                  isLoadingAll
                      ? 'Selecting...'
                      : 'Select filtered (${formatCompactCount(visibleCount)})',
              onPress: isLoadingAll ? null : onSelectAll,
              prefix:
                  isLoadingAll
                      ? SizedBox(
                        width: 12,
                        height: 12,
                        child: DesktopSpinner(
                          strokeWidth: 1.6,
                          valueColor: AlwaysStoppedAnimation(
                            context.chessColors.accent,
                          ),
                        ),
                      )
                      : const Icon(Icons.select_all_rounded),
            ),
            const SizedBox(width: 8),
            DesktopDialogButton(
              label: 'Add selected',
              tone: DesktopDialogButtonTone.primary,
              icon: Icons.library_add_outlined,
              onPress: selectedCount == 0 ? null : onAddSelected,
            ),
            const SizedBox(width: 8),
            DesktopDialogIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Cancel selection',
              onPress: onCancel,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerGamesFilterRail extends StatelessWidget {
  const _PlayerGamesFilterRail({
    this.modes,
    this.onDismiss,
    required this.state,
    required this.showFormatFilter,
    required this.onFilterChanged,
    required this.onPlayerResultChanged,
    required this.onClear,
  });

  final PlayerProfileGamesState state;
  final Widget? modes;
  final VoidCallback? onDismiss;
  final bool showFormatFilter;
  final ValueChanged<GameFilter> onFilterChanged;
  final ValueChanged<PlayerResultFilter> onPlayerResultChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final filter = state.filter;
    return FTheme(
      data: context.chessColors.forui,
      child: ColoredBox(
        color: context.chessColors.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 15,
                    color: context.chessColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Filters',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (state.hasActiveFilters) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: context.chessColors.error.withValues(
                          alpha: 0.14,
                        ),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: context.chessColors.error.withValues(
                            alpha: 0.32,
                          ),
                        ),
                      ),
                      child: Text(
                        '${state.activeFilterCount}',
                        style: TextStyle(
                          color: context.chessColors.error,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (state.hasActiveFilters)
                    FButton(
                      style: FButtonStyle.ghost(),
                      onPress: onClear,
                      child: const Text('Clear'),
                    ),
                  if (onDismiss != null)
                    FButton(onPress: onDismiss, child: const Text('Done')),
                ],
              ),
            ),
            const FDivider(),
            Expanded(
              child: DesktopScrollHost(
                child: SingleChildScrollView(
                  physics: const DesktopScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    14,
                    14,
                    14,
                    modes == null ? 24 : 76,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (modes != null) ...[
                        _RailSection(title: 'View', child: modes!),
                        const SizedBox(height: 16),
                      ],
                      _RailSection(
                        title: 'Played as',
                        child: DesktopSegmentedTabs<GameColorFilter>(
                          wrap: true,
                          selected: filter.color,
                          onChanged:
                              (v) => onFilterChanged(
                                filter.copyWith(
                                  color: v,
                                  eco:
                                      v == GameColorFilter.all
                                          ? null
                                          : GameEcoFilter.all,
                                ),
                              ),
                          tabs: const [
                            DesktopSegmentedTab(
                              value: GameColorFilter.all,
                              label: 'All',
                              icon: Icons.all_inclusive_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: GameColorFilter.white,
                              label: 'White',
                              icon: Icons.circle,
                            ),
                            DesktopSegmentedTab(
                              value: GameColorFilter.black,
                              label: 'Black',
                              icon: Icons.circle_outlined,
                            ),
                          ],
                        ),
                      ),
                      _RailSection(
                        title: 'Time control',
                        child: DesktopSegmentedTabs<GameTimeControlFilter>(
                          wrap: true,
                          selected: filter.timeControl,
                          onChanged:
                              (v) => onFilterChanged(
                                filter.copyWith(timeControl: v),
                              ),
                          tabs: const [
                            DesktopSegmentedTab(
                              value: GameTimeControlFilter.all,
                              label: 'All',
                              icon: Icons.all_inclusive_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: GameTimeControlFilter.classical,
                              label: 'Classical',
                              icon: Icons.hourglass_top_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: GameTimeControlFilter.rapid,
                              label: 'Rapid',
                              icon: Icons.timer_outlined,
                            ),
                            DesktopSegmentedTab(
                              value: GameTimeControlFilter.blitz,
                              label: 'Blitz',
                              icon: Icons.bolt_rounded,
                            ),
                          ],
                        ),
                      ),
                      if (showFormatFilter)
                        _RailSection(
                          title: 'Format',
                          child: DesktopSegmentedTabs<GameOnlineFilter>(
                            wrap: true,
                            selected: filter.online,
                            onChanged:
                                (v) =>
                                    onFilterChanged(filter.copyWith(online: v)),
                            tabs: const [
                              DesktopSegmentedTab(
                                value: GameOnlineFilter.all,
                                label: 'All',
                                icon: Icons.all_inclusive_rounded,
                              ),
                              DesktopSegmentedTab(
                                value: GameOnlineFilter.online,
                                label: 'Online',
                                icon: Icons.language_rounded,
                              ),
                              DesktopSegmentedTab(
                                value: GameOnlineFilter.otb,
                                label: 'OTB',
                                icon: Icons.event_seat_outlined,
                              ),
                            ],
                          ),
                        ),
                      _RailSection(
                        title: 'Player result',
                        child: DesktopSegmentedTabs<PlayerResultFilter>(
                          wrap: true,
                          selected: state.playerResultFilter,
                          onChanged: onPlayerResultChanged,
                          tabs: const [
                            DesktopSegmentedTab(
                              value: PlayerResultFilter.all,
                              label: 'All',
                              icon: Icons.all_inclusive_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: PlayerResultFilter.win,
                              label: 'Wins',
                              icon: Icons.trending_up_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: PlayerResultFilter.draw,
                              label: 'Draws',
                              icon: Icons.drag_handle_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: PlayerResultFilter.loss,
                              label: 'Losses',
                              icon: Icons.trending_down_rounded,
                            ),
                          ],
                        ),
                      ),
                      _RailSection(
                        title: 'Game result',
                        child: DesktopSegmentedTabs<GameResultFilter>(
                          wrap: true,
                          selected: filter.result,
                          onChanged:
                              (v) =>
                                  onFilterChanged(filter.copyWith(result: v)),
                          tabs: const [
                            DesktopSegmentedTab(
                              value: GameResultFilter.all,
                              label: 'All',
                              icon: Icons.all_inclusive_rounded,
                            ),
                            DesktopSegmentedTab(
                              value: GameResultFilter.whiteWins,
                              label: '1-0',
                              icon: Icons.flag_outlined,
                            ),
                            DesktopSegmentedTab(
                              value: GameResultFilter.draw,
                              label: '½',
                              icon: Icons.handshake_outlined,
                            ),
                            DesktopSegmentedTab(
                              value: GameResultFilter.blackWins,
                              label: '0-1',
                              icon: Icons.flag_rounded,
                            ),
                          ],
                        ),
                      ),
                      _RailSection(
                        title: 'Opening',
                        child: _EcoFilterField(
                          value: filter.eco,
                          onChanged:
                              (eco) =>
                                  onFilterChanged(filter.copyWith(eco: eco)),
                        ),
                      ),
                      _RailSection(
                        title: 'Year',
                        child: _NumberRangeFields(
                          start: filter.minYear,
                          end: filter.maxYear,
                          minValue: GameFilter.absoluteMinYear,
                          maxValue: DateTime.now().year,
                          defaultStart: GameFilter.defaultMinYear,
                          defaultEnd: DateTime.now().year,
                          startHint: 'From',
                          endHint: 'To',
                          onChanged:
                              (start, end) => onFilterChanged(
                                filter.copyWith(minYear: start, maxYear: end),
                              ),
                        ),
                      ),
                      _RailSection(
                        title: 'Rating',
                        child: _NumberRangeFields(
                          start: filter.minRating,
                          end: filter.maxRating,
                          minValue: GameFilter.absoluteMinRating,
                          maxValue: GameFilter.absoluteMaxRating,
                          defaultStart: GameFilter.defaultMinRating,
                          defaultEnd: GameFilter.absoluteMaxRating,
                          startHint: 'Min',
                          endHint: 'Max',
                          onChanged:
                              (start, end) => onFilterChanged(
                                filter.copyWith(
                                  minRating: start,
                                  maxRating: end,
                                ),
                              ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${formatCompactCount(state.filteredGames.length)} games match current filters',
                        style: TextStyle(
                          color: context.chessColors.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailSection extends StatelessWidget {
  const _RailSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _EcoFilterField extends StatefulWidget {
  const _EcoFilterField({required this.value, required this.onChanged});

  final GameEcoFilter value;
  final ValueChanged<GameEcoFilter> onChanged;

  @override
  State<_EcoFilterField> createState() => _EcoFilterFieldState();
}

class _EcoFilterFieldState extends State<_EcoFilterField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value.code ?? '');
  }

  @override
  void didUpdateWidget(covariant _EcoFilterField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.value.code ?? '';
    if (_controller.text.toUpperCase() != next.toUpperCase()) {
      _controller.text = next;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    final value = raw.trim().toUpperCase();
    if (value.isEmpty) {
      widget.onChanged(GameEcoFilter.all);
      return;
    }
    if (RegExp(r'^[A-E][0-9]{0,2}$').hasMatch(value)) {
      widget.onChanged(GameEcoFilter.forCode(value));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FTextField(
          controller: _controller,
          hint: 'A00-E99 or category',
          onChange: _onChanged,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Ea-e0-9]')),
            LengthLimitingTextInputFormatter(3),
          ],
        ),
        if (!widget.value.isAll) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: FButton(
              style: FButtonStyle.ghost(),
              onPress: () {
                _controller.clear();
                widget.onChanged(GameEcoFilter.all);
              },
              child: const Text('Clear opening'),
            ),
          ),
        ],
      ],
    );
  }
}

class _NumberRangeFields extends StatefulWidget {
  const _NumberRangeFields({
    required this.start,
    required this.end,
    required this.minValue,
    required this.maxValue,
    required this.defaultStart,
    required this.defaultEnd,
    required this.startHint,
    required this.endHint,
    required this.onChanged,
  });

  final int start;
  final int end;
  final int minValue;
  final int maxValue;
  final int defaultStart;
  final int defaultEnd;
  final String startHint;
  final String endHint;
  final void Function(int start, int end) onChanged;

  @override
  State<_NumberRangeFields> createState() => _NumberRangeFieldsState();
}

class _NumberRangeFieldsState extends State<_NumberRangeFields> {
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  late final FocusNode _startFocusNode;
  late final FocusNode _endFocusNode;

  @override
  void initState() {
    super.initState();
    _startController = TextEditingController(text: widget.start.toString());
    _endController = TextEditingController(text: widget.end.toString());
    _startFocusNode = FocusNode();
    _endFocusNode = FocusNode();
    _startFocusNode.addListener(_handleStartFocusChanged);
    _endFocusNode.addListener(_handleEndFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _NumberRangeFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(_startController, widget.start, _startFocusNode);
    _syncController(_endController, widget.end, _endFocusNode);
  }

  void _syncController(
    TextEditingController controller,
    int value,
    FocusNode focusNode,
  ) {
    if (focusNode.hasFocus) return;
    final next = value.toString();
    if (controller.text != next) {
      controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  @override
  void dispose() {
    _startFocusNode.removeListener(_handleStartFocusChanged);
    _endFocusNode.removeListener(_handleEndFocusChanged);
    _startFocusNode.dispose();
    _endFocusNode.dispose();
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  void _handleStartFocusChanged() {
    if (!_startFocusNode.hasFocus) _commit();
  }

  void _handleEndFocusChanged() {
    if (!_endFocusNode.hasFocus) _commit();
  }

  void _commit() {
    var start = int.tryParse(_startController.text) ?? widget.defaultStart;
    var end = int.tryParse(_endController.text) ?? widget.defaultEnd;
    start = start.clamp(widget.minValue, widget.maxValue).toInt();
    end = end.clamp(widget.minValue, widget.maxValue).toInt();
    if (start > end) {
      final tmp = start;
      start = end;
      end = tmp;
    }
    _startController.text = start.toString();
    _endController.text = end.toString();
    widget.onChanged(start, end);
  }

  void _reset() {
    _startController.text = widget.defaultStart.toString();
    _endController.text = widget.defaultEnd.toString();
    widget.onChanged(widget.defaultStart, widget.defaultEnd);
  }

  @override
  Widget build(BuildContext context) {
    final isDefault =
        widget.start == widget.defaultStart && widget.end == widget.defaultEnd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FTextField(
                controller: _startController,
                focusNode: _startFocusNode,
                hint: widget.startHint,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmit: (_) => _commit(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FTextField(
                controller: _endController,
                focusNode: _endFocusNode,
                hint: widget.endHint,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmit: (_) => _commit(),
              ),
            ),
          ],
        ),
        if (!isDefault) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: FButton(
              style: FButtonStyle.ghost(),
              onPress: _reset,
              child: const Text('Reset range'),
            ),
          ),
        ],
      ],
    );
  }
}

Future<void> _saveGamesToLibrary({
  required BuildContext context,
  required WidgetRef ref,
  required List<GamesTourModel> games,
  required String sourceLabel,
}) async {
  if (games.isEmpty) return;
  if (!context.mounted) return;

  showDesktopToast(
    context,
    'Preparing ${formatCompactCount(games.length)} games…',
  );

  try {
    final chessGames = <ChessGame>[];
    for (final game in games) {
      chessGames.add(await _resolveChessGameForLibrary(ref, game));
    }
    if (!context.mounted) return;

    final outcome = await showLibrarySaveToFolderDialog(
      context: context,
      ref: ref,
      games: chessGames,
      sourceLabel: sourceLabel,
    );
    if (!context.mounted || outcome == null || !outcome.didSave) return;
    showDesktopToast(context, outcome.toToastMessage());
  } catch (e) {
    if (!context.mounted) return;
    showDesktopToast(context, 'Failed to prepare games: $e', error: true);
  }
}

Future<ChessGame> _resolveChessGameForLibrary(
  WidgetRef ref,
  GamesTourModel game,
) async {
  final gameRepository = ref.read(gameRepositoryProvider);
  final gamebaseRepository = ref.read(gamebaseRepositoryProvider);

  String? pgn = game.pgn;
  final hasMoves = pgn != null && pgnHasMoves(pgn);

  if (!hasMoves) {
    try {
      final supabasePgn = await gameRepository.getGamePgn(game.gameId);
      if (supabasePgn != null && pgnHasMoves(supabasePgn)) {
        pgn = supabasePgn;
      }
    } catch (_) {}

    if (pgn == null || !pgnHasMoves(pgn)) {
      final fullGame = await gamebaseRepository.getGameWithPgn(game.gameId);
      if (fullGame?.pgn != null && pgnHasMoves(fullGame!.pgn!)) {
        pgn = fullGame.pgn;
      } else if (fullGame?.data != null) {
        final builtPgn = buildPgnFromGamebaseData(fullGame!.data);
        if (builtPgn != null && pgnHasMoves(builtPgn)) {
          pgn = builtPgn;
        }
      }
    }
  }

  if (pgn == null || pgn.trim().isEmpty || !pgnHasMoves(pgn)) {
    throw Exception('PGN not found for game ${game.gameId}');
  }

  final chessGame = ChessGame.fromPgn(game.gameId, pgn);
  final meta = mergeDesktopGameMetadataForLibrary(
    Map<String, dynamic>.from(chessGame.metadata),
    game,
  );

  final resolvedEvent = _resolveLibraryEventName(
    // A pairing label gives way to the tournament (Trello #1540).
    metadataEvent:
        savedGameTournamentName(meta, tourName: game.tourName) ??
        meta['Event']?.toString(),
    tourSlug: game.tourSlug,
    tourId: game.tourId,
  );
  if (resolvedEvent != null) {
    meta['Event'] = resolvedEvent;
  } else if (_looksLikeOpaqueLibraryEventId(meta['Event']?.toString())) {
    meta.remove('Event');
  }

  return chessGame.copyWith(metadata: meta);
}

String? _resolveLibraryEventName({
  required String? metadataEvent,
  required String? tourSlug,
  required String? tourId,
}) {
  final fromMetadata = metadataEvent?.trim() ?? '';
  if (_isReadableLibraryEventName(fromMetadata)) return fromMetadata;

  final fromSlug = tourSlug?.trim() ?? '';
  if (_isReadableLibraryEventName(fromSlug)) {
    return _humanizeLibrarySlug(fromSlug);
  }

  final fromId = tourId?.trim() ?? '';
  if (_isReadableLibraryEventName(fromId)) return fromId;
  return null;
}

bool _isReadableLibraryEventName(String value) {
  if (value.isEmpty) return false;
  final lower = value.toLowerCase();
  if (lower == 'library' ||
      lower == 'gamebase' ||
      lower == 'opening_explorer') {
    return false;
  }
  return !_looksLikeOpaqueLibraryEventId(value);
}

bool _looksLikeOpaqueLibraryEventId(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return false;
  final uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  if (uuid.hasMatch(text)) return true;
  if (RegExp(r'^[0-9a-f]{24}$', caseSensitive: false).hasMatch(text)) {
    return true;
  }
  return RegExp(r'^[0-9a-f]{12,64}$', caseSensitive: false).hasMatch(text);
}

String _humanizeLibrarySlug(String value) {
  if (!value.contains('-') && !value.contains('_')) return value;
  final words =
      value.split(RegExp(r'[-_]+')).where((s) => s.isNotEmpty).toList();
  if (words.isEmpty) return value;
  return words
      .map((word) {
        final lower = word.toLowerCase();
        return '${lower[0].toUpperCase()}${lower.substring(1)}';
      })
      .join(' ');
}

class _PlayerGamesTableToggle extends StatelessWidget {
  const _PlayerGamesTableToggle({
    required this.selected,
    required this.onTap,
    this.matchups = false,
  });

  final bool selected;
  final VoidCallback onTap;
  final bool matchups;

  @override
  Widget build(BuildContext context) {
    final color =
        selected ? context.chessColors.accent : context.chessColors.secondary;
    final label = matchups ? 'Matchups' : 'Table';
    return DesktopTooltip(
      message:
          matchups
              ? (selected ? 'Matchups view is active' : 'Show matchups')
              : (selected
                  ? 'Database table view is active'
                  : 'Show sortable database table view'),
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color:
                  selected
                      ? context.chessColors.accent.withValues(alpha: 0.14)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color:
                    selected
                        ? context.chessColors.accent.withValues(alpha: 0.42)
                        : context.chessColors.divider,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  matchups
                      ? Icons.view_agenda_outlined
                      : Icons.table_rows_rounded,
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerGamesDatabaseTable extends ConsumerStatefulWidget {
  const _PlayerGamesDatabaseTable({
    required this.active,
    required this.phoneMatchups,
    required this.games,
    required this.routeTitle,
    required this.routeGamesContinuation,
    required this.controller,
    required this.selectionMode,
    required this.selectedIds,
    required this.onToggleSelection,
    required this.onReplaceSelection,
    required this.onContext,
    this.footer,
  });

  final bool active;
  final bool phoneMatchups;
  final List<GamesTourModel> games;
  final String routeTitle;
  final BoardTabGamesContinuation? routeGamesContinuation;
  final ScrollController controller;
  final bool selectionMode;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<Set<String>> onReplaceSelection;
  final Future<void> Function({
    required Offset globalPos,
    required GamesTourModel game,
  })
  onContext;
  final Widget? footer;

  @override
  ConsumerState<_PlayerGamesDatabaseTable> createState() =>
      _PlayerGamesDatabaseTableState();
}

class _PlayerGamesDatabaseTableState
    extends ConsumerState<_PlayerGamesDatabaseTable> {
  @override
  Widget build(BuildContext context) {
    return DefaultGamesTable(
      active: widget.active,
      phoneMatchups: widget.phoneMatchups,
      games: widget.games,
      controller: widget.controller,
      routeTitle: widget.routeTitle,
      routeGames: widget.games,
      routeGamesContinuation: widget.routeGamesContinuation,
      selectionMode: widget.selectionMode,
      selectedIds: widget.selectedIds,
      onToggleSelection: widget.onToggleSelection,
      onReplaceSelection: widget.onReplaceSelection,
      onContext: widget.onContext,
      footer: widget.footer,
      rowKeyPrefix: 'player-game-table',
      hiddenColumnIds: const {'round', 'site'},
    );
  }
}

class _PlayerGameEventSection {
  const _PlayerGameEventSection({
    required this.tourId,
    required this.title,
    required this.card,
    required this.event,
    required this.games,
    required this.playerScore,
    required this.canOpenEvent,
  });

  final String tourId;
  final String title;
  final GroupEventCardModel? card;
  final PlayerEventData? event;
  final List<GamesTourModel> games;
  final double playerScore;
  final bool canOpenEvent;
}

class _GroupedGamesList extends ConsumerStatefulWidget {
  const _GroupedGamesList({
    required this.tabId,
    required this.autofocus,
    required this.enabled,
    required this.sections,
    required this.routeTitle,
    required this.routeGames,
    required this.routeGamesContinuation,
    required this.layout,
    required this.controller,
    required this.onContext,
    required this.selectionMode,
    required this.selectedIds,
    required this.onToggleSelection,
    required this.profilePlayerName,
    required this.profileFederationFallback,
    this.footer,
  });

  final String tabId;
  final bool autofocus;
  final bool enabled;
  final List<_PlayerGameEventSection> sections;
  final String routeTitle;
  final List<GamesTourModel> routeGames;
  final BoardTabGamesContinuation? routeGamesContinuation;
  final DesktopCardLayout layout;
  final ScrollController controller;
  final Future<void> Function({
    required Offset globalPos,
    required GamesTourModel game,
  })
  onContext;
  final bool selectionMode;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelection;
  final String profilePlayerName;
  final String? profileFederationFallback;
  final Widget? footer;

  @override
  ConsumerState<_GroupedGamesList> createState() => _GroupedGamesListState();
}

class _GroupedGamesListState extends ConsumerState<_GroupedGamesList> {
  static const Duration _scrollIdleDelay = Duration(milliseconds: 180);

  late final FocusNode _focusNode = FocusNode(
    debugLabel: 'PlayerProfileEventGameCards',
  );
  final Map<int, GlobalKey> _sectionKeys = <int, GlobalKey>{};
  final Map<String, GlobalKey> _gameKeys = <String, GlobalKey>{};
  late final ScrollIdleTimer _scrollIdleTimer = ScrollIdleTimer(
    _scrollIdleDelay,
    _markLiveCardsIdle,
  );
  EventGameCardFocus? _focus;
  bool _liveCardsPausedForScroll = false;

  // Captured once (see TournamentGamesView): freeze the pause reason so a
  // changing widget.tabId can't strand a stale reason in the global pause set.
  late final String _liveCardsPauseReason =
      'desktop_player_profile_scroll_${widget.tabId}';

  late final StateController<Set<String>> _liveCardsPauseReasonsController;

  @override
  void initState() {
    super.initState();
    // Read once: dispose() releases the pause, and `ref` throws there
    // (CHESSEVER-24Q).
    _liveCardsPauseReasonsController = ref.read(
      liveGameCardsPauseReasonsProvider.notifier,
    );
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant _GroupedGamesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
    if (!oldWidget.enabled && widget.enabled && widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
    final focus = _focus;
    if (focus != null && focus.eventIndex >= widget.sections.length) {
      _focus = null;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    _scrollIdleTimer.cancel();
    releaseGameCardEvalScrollGate(this);
    final controller = _liveCardsPauseReasonsController;
    if (_liveCardsPausedForScroll) {
      _liveCardsPausedForScroll = false;
      scheduleMicrotask(() {
        if (controller.mounted) {
          setLiveGameCardsPausedWithNotifier(
            controller,
            reason: _liveCardsPauseReason,
            paused: false,
          );
        }
      });
    }
    _focusNode.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.controller.hasClients) return;
    _markLiveCardsScrolling();
  }

  void _markLiveCardsScrolling() {
    _setLiveCardsPausedForScroll(true);
    holdGameCardEvalScrollGate(this);
    _scrollIdleTimer.ping();
  }

  void _markLiveCardsIdle() {
    if (!mounted) return;
    releaseGameCardEvalScrollGate(this);
    _setLiveCardsPausedForScroll(false);
  }

  void _setLiveCardsPausedForScroll(bool paused) {
    if (_liveCardsPausedForScroll == paused) return;
    _liveCardsPausedForScroll = paused;
    setLiveGameCardsPausedWithNotifier(
      _liveCardsPauseReasonsController,
      reason: _liveCardsPauseReason,
      paused: paused,
    );
  }

  GlobalKey _sectionKey(int index) {
    return _sectionKeys.putIfAbsent(
      index,
      () => GlobalKey(debugLabel: 'player-profile-event-games-$index'),
    );
  }

  GlobalKey _gameKey(int sectionIndex, int gameIndex) {
    final key = '$sectionIndex:$gameIndex';
    return _gameKeys.putIfAbsent(
      key,
      () => GlobalKey(debugLabel: 'player-profile-event-game-$key'),
    );
  }

  int _gameColumnCountForSection(int _) {
    if (widget.layout != DesktopCardLayout.grid) return 1;
    final availableWidth =
        ((context.size?.width ?? 600.0) - 40)
            .clamp(0.0, double.infinity)
            .toDouble();
    return (availableWidth / 280).floor().clamp(2, 5).toInt();
  }

  void _scrollBy(double delta) {
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final next = (controller.offset + delta).clamp(
      controller.position.minScrollExtent,
      controller.position.maxScrollExtent,
    );
    controller.animateTo(
      next,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!widget.enabled) return KeyEventResult.ignored;
    if (widget.sections.isEmpty) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.pageUp) {
      if (widget.controller.hasClients) {
        final delta = widget.controller.position.viewportDimension * 0.9;
        _scrollBy(key == LogicalKeyboardKey.pageDown ? delta : -delta);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _activateFocus();
      return KeyEventResult.handled;
    }

    final isMoveKey =
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end;
    if (!isMoveKey) return KeyEventResult.ignored;

    final next = moveEventGameCardFocus(
      current: _focus,
      key: key,
      eventCount: widget.sections.length,
      gameCountForEvent: (index) => widget.sections[index].games.length,
      gameLayout:
          widget.layout == DesktopCardLayout.grid
              ? EventGameCardNavigationLayout.grid
              : EventGameCardNavigationLayout.verticalList,
      gameColumnCountForEvent: _gameColumnCountForSection,
    );
    if (next == null) return KeyEventResult.ignored;
    setState(() => _focus = next);
    _ensureFocusVisible(next);
    return KeyEventResult.handled;
  }

  void _activateFocus() {
    final focus = _focus;
    if (focus == null || focus.eventIndex >= widget.sections.length) return;
    final section = widget.sections[focus.eventIndex];
    if (focus.isEvent) {
      final card = section.card;
      if (section.canOpenEvent && card != null) {
        setActiveTournament(ref, card);
      }
      return;
    }
    if (section.games.isEmpty) return;
    final gameIndex =
        focus.gameIndex.clamp(0, section.games.length - 1).toInt();
    final title = section.card?.title ?? section.title;
    openTournamentGameTab(
      ref,
      section.games[gameIndex],
      title,
      routeTitle: widget.routeTitle,
      routeGames: widget.routeGames,
      routeGamesContinuation: widget.routeGamesContinuation,
      viewSource: ChessboardView.playerProfile,
    );
  }

  void _ensureFocusVisible(EventGameCardFocus focus) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final key =
          focus.isGame
              ? _gameKeys['${focus.eventIndex}:${focus.gameIndex}']
              : _sectionKeys[focus.eventIndex];
      final ctx = key?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final streamingEnabled =
        widget.enabled &&
        ref.watch(
          desktopTabsProvider.select((state) => state.activeId == widget.tabId),
        );
    final cardStreamingEnabled = streamingEnabled;
    return Focus(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      canRequestFocus: true,
      onKeyEvent: _handleKey,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: (_) {
          if (!_focusNode.hasFocus) _focusNode.requestFocus();
        },
        child: CustomScrollView(
          controller: widget.controller,
          physics: const DesktopScrollPhysics(),
          slivers: [
            SliverPadding(
              padding:
                  isCompactWebLayout(context)
                      ? const EdgeInsets.fromLTRB(12, 4, 12, 76)
                      : PageGrid.sides(context, top: 4, bottom: 16, phone: 20),
              sliver: SliverMainAxisGroup(
                slivers: [
                  for (var index = 0; index < widget.sections.length; index++)
                    ..._buildSectionSlivers(
                      index: index,
                      section: widget.sections[index],
                      isLast: index == widget.sections.length - 1,
                      cardStreamingEnabled: cardStreamingEnabled,
                    ),
                  if (widget.footer != null)
                    SliverToBoxAdapter(child: widget.footer!),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSectionSlivers({
    required int index,
    required _PlayerGameEventSection section,
    required bool isLast,
    required bool cardStreamingEnabled,
  }) {
    final selected = _focus?.eventIndex == index ? _focus : null;
    final selectedGameIndex =
        selected?.isGame == true ? selected!.gameIndex : null;
    final title = section.card?.title ?? section.title;
    return [
      SliverToBoxAdapter(
        child: KeyedSubtree(
          key: _sectionKey(index),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _PlayerGamesEventHeader(
              section: section,
              selected: selected?.isEvent ?? false,
            ),
          ),
        ),
      ),
      DesktopGameCardsSliverFlow(
        layout: widget.layout,
        padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
        itemCount: section.games.length,
        itemBuilder: (context, gameIndex) {
          final game = section.games[gameIndex];
          return KeyedSubtree(
            key: _gameKey(index, gameIndex),
            child: _ContextGameCard(
              game: game,
              tournamentTitle: title,
              routeTitle: widget.routeTitle,
              routeGames: widget.routeGames,
              routeGamesContinuation: widget.routeGamesContinuation,
              layout: widget.layout,
              onContext: widget.onContext,
              selectionMode: widget.selectionMode,
              selected:
                  widget.selectedIds.contains(game.gameId) ||
                  selectedGameIndex == gameIndex,
              onToggleSelection: widget.onToggleSelection,
              profilePlayerName: widget.profilePlayerName,
              profileFederationFallback: widget.profileFederationFallback,
              streamingEnabled: cardStreamingEnabled,
            ),
          );
        },
      ),
    ];
  }
}

class _ContextGameCard extends StatelessWidget {
  const _ContextGameCard({
    required this.game,
    required this.tournamentTitle,
    required this.routeTitle,
    required this.routeGames,
    required this.routeGamesContinuation,
    required this.layout,
    required this.onContext,
    required this.selectionMode,
    required this.selected,
    required this.onToggleSelection,
    required this.profilePlayerName,
    required this.profileFederationFallback,
    required this.streamingEnabled,
  });

  final GamesTourModel game;
  final String tournamentTitle;
  final String routeTitle;
  final List<GamesTourModel> routeGames;
  final BoardTabGamesContinuation? routeGamesContinuation;
  final DesktopCardLayout layout;
  final Future<void> Function({
    required Offset globalPos,
    required GamesTourModel game,
  })
  onContext;
  final bool selectionMode;
  final bool selected;
  final ValueChanged<String> onToggleSelection;
  final String profilePlayerName;
  final String? profileFederationFallback;
  final bool streamingEnabled;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color:
                  selected
                      ? context.chessColors.accent.withValues(alpha: 0.85)
                      : Colors.transparent,
              width: 1.5,
            ),
            boxShadow:
                selected
                    ? [
                      BoxShadow(
                        color: context.chessColors.accent.withValues(
                          alpha: 0.18,
                        ),
                        blurRadius: 16,
                      ),
                    ]
                    : null,
          ),
          child: Listener(
            onPointerDown: (event) {
              if (event.buttons & kSecondaryMouseButton != 0) {
                onContext(globalPos: event.position, game: game);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap:
                  selectionMode ? () => onToggleSelection(game.gameId) : null,
              child: LiveDesktopGameCard(
                game: game,
                tournamentTitle: tournamentTitle,
                routeTitle: routeTitle,
                routeGames: routeGames,
                routeGamesContinuation: routeGamesContinuation,
                layout: layout,
                viewSource: ChessboardView.playerProfile,
                enableContextMenu: false,
                federationFallbackForName: profilePlayerName,
                federationFallback: profileFederationFallback,
                streamingEnabled: streamingEnabled,
              ),
            ),
          ),
        ),
        if (selectionMode)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => onToggleSelection(game.gameId),
            ),
          ),
        if (selectionMode)
          Positioned(
            top: -6,
            right: -6,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color:
                    selected
                        ? context.chessColors.accent
                        : context.chessColors.panel,
                shape: BoxShape.circle,
                border: Border.all(
                  color:
                      selected
                          ? context.chessColors.foreground
                          : context.chessColors.foreground.withValues(
                            alpha: 0.28,
                          ),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Icon(
                selected
                    ? Icons.check_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 14,
                color:
                    selected
                        ? context.chessColors.background
                        : context.chessColors.foreground,
              ),
            ),
          ),
      ],
    );
  }
}

class _PlayerGamesEventHeader extends ConsumerStatefulWidget {
  const _PlayerGamesEventHeader({
    required this.section,
    required this.selected,
  });

  final _PlayerGameEventSection section;
  final bool selected;

  @override
  ConsumerState<_PlayerGamesEventHeader> createState() =>
      _PlayerGamesEventHeaderState();
}

class _PlayerGamesEventHeaderState
    extends ConsumerState<_PlayerGamesEventHeader> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final card = section.card;
    final event = section.event;
    final scoreText =
        '${_formatScore(section.playerScore)}/${section.games.length}';
    final dates = _formatDateRange(
      event?.startDate ?? card?.startDate,
      event?.endDate ?? card?.endDate,
    );
    final timeControl =
        (card?.timeControl.trim().isNotEmpty ?? false)
            ? card!.timeControl
            : (event?.dominantTimeControl ?? '');
    final canOpen = section.canOpenEvent && card != null;
    final color =
        card == null
            ? context.chessColors.accent
            : _eventStatusColor(context, card);

    return ClickCursor(
      enabled: canOpen,
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hover) {
            setState(() => _hover = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hover) {
            setState(() => _hover = true);
          }
        },
        onExit: (_) {
          if (_hover || _pressed) {
            setState(() {
              _hover = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canOpen ? () => setActiveTournament(ref, card) : null,
          onTapDown: canOpen ? (_) => setState(() => _pressed = true) : null,
          onTapUp: canOpen ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: canOpen ? () => setState(() => _pressed = false) : null,
          child: SingleMotionBuilder(
            value: _pressed ? 0.992 : (_hover && canOpen ? 1.003 : 1.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, scale, child) =>
                    MotionScale(scale: scale, child: child),
            // Fill, border and selection glow ride the hover spring the
            // scale uses (dx = hover, dy = selected) so the card changes
            // as one motion instead of a 120 ms tween beside a spring.
            child: MotionBuilder<Offset>(
              value: Offset(
                _hover && canOpen ? 1.0 : 0.0,
                widget.selected ? 1.0 : 0.0,
              ),
              motion: DesktopMotion.hover,
              converter: MotionConverter.offset,
              builder: (context, v, child) {
                final h = v.dx.clamp(0.0, 1.0);
                final s = v.dy.clamp(0.0, 1.0);
                return Container(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      context.chessColors.panel,
                      context.chessColors.hover,
                      h > s ? h : s,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color:
                          Color.lerp(
                            Color.lerp(
                              context.chessColors.divider,
                              color.withValues(alpha: 0.5),
                              h,
                            ),
                            context.chessColors.accent,
                            s,
                          )!,
                    ),
                    boxShadow:
                        s > 0
                            ? [
                              BoxShadow(
                                color: context.chessColors.accent.withValues(
                                  alpha: 0.16 * s,
                                ),
                                blurRadius: 16,
                              ),
                            ]
                            : null,
                  ),
                  child: child,
                );
              },
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          section.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (dates != null) ...[
                              Flexible(
                                child: Text(
                                  dates,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.chessColors.muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Text(
                              '${section.games.length} game${section.games.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                color: context.chessColors.muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (timeControl.trim().isNotEmpty) ...[
                              const SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  timeControl.trim().toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.chessColors.accent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: color.withValues(alpha: 0.32)),
                    ),
                    child: Text(
                      scoreText,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (canOpen) ...[
                    const SizedBox(width: 10),
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 15,
                      color: context.chessColors.secondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Color _eventStatusColor(
    BuildContext context,
    GroupEventCardModel card,
  ) {
    return switch (card.tourEventCategory) {
      // Live is the shared Live colour; Upcoming steps aside to secondary.
      TourEventCategory.live => liveIndicatorColor(context),
      TourEventCategory.ongoing => context.chessColors.statusGreen,
      TourEventCategory.upcoming => context.chessColors.secondary,
      TourEventCategory.completed => context.chessColors.muted,
    };
  }
}

String _formatScore(double score) {
  if (score == score.truncateToDouble()) return score.toInt().toString();
  return score.toStringAsFixed(1);
}

String? _formatDateRange(DateTime? start, DateTime? end) {
  if (start == null && end == null) return null;
  String fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  if (start != null && end != null) {
    if (start.year == end.year &&
        start.month == end.month &&
        start.day == end.day) {
      return fmt(start);
    }
    return '${fmt(start)} - ${fmt(end)}';
  }
  return fmt(start ?? end!);
}

class _FilterButton extends StatefulWidget {
  const _FilterButton({
    required this.hasActive,
    required this.count,
    required this.onTap,
    this.onLongPress,
  });

  final bool hasActive;
  final int count;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_FilterButton> createState() => _FilterButtonState();
}

class _FilterButtonState extends State<_FilterButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color =
        widget.hasActive
            ? context.chessColors.error
            : context.chessColors.secondary;
    return DesktopTooltip(
      message:
          widget.hasActive
              ? '${widget.count} active filter${widget.count == 1 ? '' : 's'} · click to open/close, long-press to clear'
              : isCompactWebLayout(context)
              ? 'Filters and view'
              : 'Filters are shown in the right rail',
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color:
                    widget.hasActive
                        ? context.chessColors.error.withValues(alpha: 0.12)
                        : (_hover
                            ? context.chessColors.hover
                            : Colors.transparent),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color:
                      widget.hasActive
                          ? context.chessColors.error.withValues(alpha: 0.45)
                          : context.chessColors.divider,
                ),
              ),
              alignment: Alignment.center,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Icon(Icons.tune_rounded, size: 16, color: color),
                  if (widget.hasActive)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: context.chessColors.error,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${widget.count}',
                          style: TextStyle(
                            color: context.chessColors.background,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _RowAction {
  open,
  openBackground,
  openNewWindow,
  saveToLibrary,
  share,
  copyShareLink,
  openWhiteProfile,
  openBlackProfile,
  copyId,
}

void _openContextPlayerProfile(WidgetRef ref, PlayerCard player) {
  final name = player.name.trim();
  if (name.isEmpty) return;
  openPlayerProfile(
    ref,
    PlayerProfileArgs(
      playerName: name,
      fideId: player.fideId,
      title: player.title.trim().isEmpty ? null : player.title.trim(),
      federation:
          player.federation.trim().isNotEmpty
              ? player.federation.trim()
              : (player.countryCode.trim().isEmpty
                  ? null
                  : player.countryCode.trim()),
      rating: player.rating > 0 ? player.rating : null,
      gamebasePlayerId: player.gamebasePlayerId,
    ),
  );
}

class _EmptyGames extends StatelessWidget {
  const _EmptyGames({required this.memorial});

  /// The player has died, so no new games are coming.
  final bool memorial;

  @override
  Widget build(BuildContext context) {
    return _ProfileStatus(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.sports_esports_outlined,
              size: 32,
              color: context.chessColors.muted,
            ),
            SizedBox(height: 12),
            Text(
              memorial
                  ? 'We don’t have this player’s games yet'
                  : 'No games to relive — yet',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            SizedBox(height: 6),
            Text(
              memorial
                  ? 'When we add them, they will appear here.'
                  : 'As soon as this player sits down at the board, their games will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoFilterResults extends StatelessWidget {
  const _NoFilterResults();

  @override
  Widget build(BuildContext context) {
    return _ProfileStatus(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.filter_alt_off_outlined,
              size: 32,
              color: context.chessColors.muted,
            ),
            SizedBox(height: 12),
            Text(
              'Nothing matches that lens',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Loosen the filters or clear your search to widen the horizon.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Events body
// ---------------------------------------------------------------------

class _EventsBody extends ConsumerStatefulWidget {
  const _EventsBody({
    required this.activeKey,
    required this.fideId,
    required this.isActive,
  });

  final PlayerProfileKey activeKey;
  final int? fideId;
  final bool isActive;

  @override
  ConsumerState<_EventsBody> createState() => _EventsBodyState();
}

class _EventsBodyState extends ConsumerState<_EventsBody> {
  final _scrollController = DesktopScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eventsAsync = ref.watch(playerEventsKeyProvider(widget.activeKey));
    final cards = _profileEventCards(ref, widget.activeKey, widget.fideId);

    return eventsAsync.when(
      loading:
          () => Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: DesktopSpinner(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
          ),
      error: (e, _) => _ErrorState(message: e.toString()),
      data: (events) {
        if (events.isEmpty) return const _EmptyEvents();
        return ListKeyboardScrollFocus(
          controller: _scrollController,
          autofocus: widget.isActive,
          enabled: widget.isActive,
          child: ListView.separated(
            controller: _scrollController,
            physics: const DesktopScrollPhysics(),
            padding:
                isCompactWebLayout(context)
                    ? const EdgeInsets.fromLTRB(12, 12, 12, 76)
                    : PageGrid.sides(context, top: 12, bottom: 24, phone: 20),
            itemCount: events.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final event = events[index];
              final card = cards[event.tourId];
              return _EventRow(
                event: event,
                card: card,
                onTap:
                    card == null ? null : () => setActiveTournament(ref, card),
              );
            },
          ),
        );
      },
    );
  }
}

class _EmptyEvents extends StatelessWidget {
  const _EmptyEvents();

  @override
  Widget build(BuildContext context) {
    return _ProfileStatus(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_note_outlined,
              size: 32,
              color: context.chessColors.muted,
            ),
            SizedBox(height: 12),
            Text(
              'No events on file',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'When this player joins a broadcast tournament, it shows up here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventRow extends StatefulWidget {
  const _EventRow({required this.event, required this.card, this.onTap});

  final PlayerEventData event;
  final GroupEventCardModel? card;
  final VoidCallback? onTap;

  @override
  State<_EventRow> createState() => _EventRowState();
}

class _EventRowState extends State<_EventRow> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final score = event.score ?? 0;
    final games = event.gamesPlayed;
    final hasResult = games > 0;
    final pct = hasResult ? score / games : 0.0;
    final scoreColor =
        hasResult
            ? (pct >= 0.55
                ? context.chessColors.statusGreen
                : (pct <= 0.45
                    ? context.chessColors.error
                    : context.chessColors.muted))
            : context.chessColors.muted;
    final scoreText = hasResult ? '${_fmtScore(score)}/$games' : '–';
    final dates = _fmtDateRange(event.startDate, event.endDate);
    final tc = (event.dominantTimeControl ?? '').trim();

    return ClickCursor(
      enabled: widget.onTap != null,
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hover) {
            setState(() => _hover = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hover) {
            setState(() => _hover = true);
          }
        },
        onExit: (_) {
          if (_hover || _pressed) {
            setState(() {
              _hover = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: SingleMotionBuilder(
            value: _pressed ? 0.985 : (_hover ? 1.005 : 1.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, scale, child) =>
                    MotionScale(scale: scale, child: child),
            // Fill and border fade on the same hover spring as the scale
            // instead of a separate 120 ms tween.
            child: SingleMotionBuilder(
              value: _hover ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, hv, child) {
                final h = hv.clamp(0.0, 1.0);
                return Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      context.chessColors.panel,
                      context.chessColors.hover,
                      h,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color:
                          Color.lerp(
                            context.chessColors.divider,
                            context.chessColors.accent.withValues(alpha: 0.4),
                            h,
                          )!,
                    ),
                  ),
                  child: child,
                );
              },
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.tourName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (dates != null) ...[
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 11,
                                color: context.chessColors.muted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                dates,
                                style: TextStyle(
                                  color: context.chessColors.muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Icon(
                              Icons.sports_esports_outlined,
                              size: 11,
                              color: context.chessColors.muted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$games game${games == 1 ? '' : 's'}',
                              style: TextStyle(
                                color: context.chessColors.muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (tc.isNotEmpty) ...[
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: context.chessColors.accent.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Text(
                                  tc.toUpperCase(),
                                  style: TextStyle(
                                    color: context.chessColors.accent,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scoreColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: scoreColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      scoreText,
                      style: TextStyle(
                        color: scoreColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (widget.onTap != null) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: context.chessColors.secondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _fmtScore(double s) {
    if (s == s.truncateToDouble()) return s.toInt().toString();
    return s.toStringAsFixed(1);
  }

  String? _fmtDateRange(DateTime? start, DateTime? end) {
    if (start == null && end == null) return null;
    String fmt(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (start != null && end != null) {
      if (start.year == end.year &&
          start.month == end.month &&
          start.day == end.day) {
        return fmt(start);
      }
      return '${fmt(start)} → ${fmt(end)}';
    }
    return fmt(start ?? end!);
  }
}
