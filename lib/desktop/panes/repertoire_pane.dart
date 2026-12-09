import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart'
    show normalizeSmartEventOpeningCode;
import 'package:chessever/desktop/widgets/desktop_game_card.dart'
    show DesktopCardLayout;
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard;
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';

/// Opening games in Repertoire are Premium, as on the phone; a repertoire of
/// saved positions only is free to read.
const _repertoireAccess = DesktopAccessContext(
  feature: DesktopFeature.prepare,
  action: DesktopAction.recompute,
  origin: DesktopDiscoveryOrigin.localFile,
);

/// The reader's Repertoire: openings and positions they saved, and the recent
/// games matching them. The phone app's My Space › Repertoire, in desktop
/// form. Reads the same server functions (`repertoire_games`,
/// `repertoire_newest_day`, `set_repertoire_alerts`); nothing here invents a
/// second backend, and saved entries stay device-local in the phone's shape.
class RepertoirePane extends ConsumerStatefulWidget {
  const RepertoirePane({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<RepertoirePane> createState() => _RepertoirePaneState();
}

class _RepertoirePaneState extends ConsumerState<RepertoirePane> {
  final _ecoController = TextEditingController();
  final _labelController = TextEditingController();
  final _fenController = TextEditingController();
  final _titleController = TextEditingController();
  final _scrollController = ScrollController();

  String? _message;
  bool _busy = false;
  bool _loadingGames = false;
  bool _loadingOlder = false;
  bool _hasMore = false;
  String? _gamesError;
  String? _loadedForMatchKey;
  final List<({DateTime day, List<GamesTourModel> games})> _days = [];

  @override
  void dispose() {
    _ecoController.dispose();
    _labelController.dispose();
    _fenController.dispose();
    _titleController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<GamesTourModel> _toTourModels(List<Games> games) {
    final models = <GamesTourModel>[];
    for (final game in games) {
      try {
        models.add(GamesTourModel.fromGame(game));
      } catch (_) {
        // A row without two named players cannot be drawn as a card.
      }
    }
    return models;
  }

  Future<void> _loadInitial(RepertoireMatch match) async {
    _loadedForMatchKey = match.toString();
    setState(() {
      _loadingGames = true;
      _gamesError = null;
      _days.clear();
      _hasMore = false;
    });
    try {
      final repository = ref.read(gameRepositoryProvider);
      var day = await repository.getRepertoireNewestDay(match: match);
      var probes = 0;
      while (day != null && probes < 60) {
        probes++;
        final games = await repository.getRepertoireGamesOnDay(
          match: match,
          day: day,
        );
        final models = _toTourModels(games);
        if (models.isNotEmpty) {
          _days.add((day: day, games: models));
          _hasMore = true;
          break;
        }
        day = await repository.getRepertoireNewestDay(
          match: match,
          before: day,
        );
      }
      if (_days.isEmpty) _hasMore = false;
    } catch (_) {
      _gamesError = 'Recent games could not be loaded. Try again.';
    } finally {
      if (mounted) setState(() => _loadingGames = false);
    }
  }

  Future<void> _loadOlder(RepertoireMatch match) async {
    if (_days.isEmpty || _loadingOlder) return;
    setState(() => _loadingOlder = true);
    try {
      final repository = ref.read(gameRepositoryProvider);
      var day = await repository.getRepertoireNewestDay(
        match: match,
        before: _days.last.day,
      );
      var probes = 0;
      while (day != null && probes < 60) {
        probes++;
        final games = await repository.getRepertoireGamesOnDay(
          match: match,
          day: day,
        );
        final models = _toTourModels(games);
        if (models.isNotEmpty) {
          _days.add((day: day, games: models));
          break;
        }
        day = await repository.getRepertoireNewestDay(
          match: match,
          before: day,
        );
      }
      if (!mounted) return;
      setState(() => _hasMore = day != null);
    } catch (_) {
      if (mounted) {
        setState(
          () => _gamesError = 'Older games could not be loaded. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _addOpening({
    required String? account,
    required bool premium,
  }) async {
    final code = normalizeSmartEventOpeningCode(_ecoController.text);
    if (code == null) {
      setState(() => _message = 'Enter a three character ECO code, like B90.');
      return;
    }
    final filter = GameEcoFilter(code: code);
    final label = _labelController.text.trim();
    final selection = OpeningSearchSelection(
      filter: filter,
      hierarchyLabel: label.isEmpty ? (filter.openingName ?? code) : label,
      movePath: const [],
      isAggregate: false,
    );
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = await ref
        .read(myRepertoireProvider(account).notifier)
        .save(selection, premium: premium);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = switch (result) {
        RepertoireSave.saved => null,
        RepertoireSave.duplicate =>
          'That opening is already in your repertoire.',
        RepertoireSave.limit =>
          'Free Repertoire holds $freeRepertoireEntries entries. Premium saves more.',
        RepertoireSave.unavailable => 'Could not save this opening. Try again.',
      };
      if (result == RepertoireSave.saved) {
        _ecoController.clear();
        _labelController.clear();
      }
    });
  }

  Future<void> _addPosition({
    required String? account,
    required bool premium,
  }) async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _message = 'Give the position a name first.');
      return;
    }
    final position = RepertoirePosition.fromJson({
      'fen': _fenController.text.trim(),
      'title': title,
      'moves': const <String>[],
    });
    if (position == null) {
      setState(
        () => _message = 'That FEN could not be read. Check it and try again.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = await ref
        .read(repertoirePositionsProvider(account).notifier)
        .save(position, premium: premium);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = switch (result) {
        PositionSave.saved => null,
        PositionSave.duplicate => 'That position is already saved.',
        PositionSave.limit =>
          'Free Repertoire holds $freeRepertoireEntries entries. Premium saves more.',
        PositionSave.unavailable => 'Could not save this position. Try again.',
      };
      if (result == PositionSave.saved) {
        _fenController.clear();
        _titleController.clear();
      }
    });
  }

  Future<void> _setStar({
    required String? account,
    required RepertoireStarChoice choice,
  }) async {
    final saved = await ref
        .read(myRepertoireProvider(account).notifier)
        .setStar(choice);
    if (!mounted) return;
    setState(() {
      _message =
          saved ? null : 'Save an opening and sign in to follow its new games.';
    });
  }

  void _showPlans() {
    unawaited(
      presentDesktopAccessDecision(
        ProviderScope.containerOf(context),
        const DesktopAccessDecision(
          DesktopAccess.premiumRequired,
          DesktopAccessReason.premiumPrepareComputed,
        ),
        context: _repertoireAccess,
        surface: 'repertoire_games',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    final openingsState = ref.watch(myRepertoireProvider(account));
    final positions = ref.watch(repertoirePositionsProvider(account));
    final match = ref.watch(repertoireMatchProvider(account));
    final subscribed = ref.watch(subscriptionProvider).isSubscribed;
    final feedOpen = subscribed || openingsState.openings.isEmpty;
    final matchKey = match.toString();

    if (feedOpen &&
        !match.isEmpty &&
        _loadedForMatchKey != matchKey &&
        !_loadingGames) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadInitial(match));
      });
    }

    return ColoredBox(
      color: kBlack2Color,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 340,
            child: _SavedColumn(
              account: account,
              state: openingsState,
              positions: positions,
              subscribed: subscribed,
              busy: _busy,
              message: _message,
              ecoController: _ecoController,
              labelController: _labelController,
              fenController: _fenController,
              titleController: _titleController,
              onAddOpening:
                  () => _addOpening(account: account, premium: subscribed),
              onAddPosition:
                  () => _addPosition(account: account, premium: subscribed),
              onSetStar: (choice) => _setStar(account: account, choice: choice),
            ),
          ),
          const VerticalDivider(width: 1, color: kDividerColor),
          Expanded(
            child: _GamesFeed(
              matchEmpty: match.isEmpty,
              feedOpen: feedOpen,
              loading: _loadingGames,
              loadingOlder: _loadingOlder,
              hasMore: _hasMore,
              error: _gamesError,
              days: _days,
              scrollController: _scrollController,
              onLoadOlder: () => _loadOlder(match),
              onShowPlans: _showPlans,
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedColumn extends StatelessWidget {
  const _SavedColumn({
    required this.account,
    required this.state,
    required this.positions,
    required this.subscribed,
    required this.busy,
    required this.message,
    required this.ecoController,
    required this.labelController,
    required this.fenController,
    required this.titleController,
    required this.onAddOpening,
    required this.onAddPosition,
    required this.onSetStar,
  });

  final String? account;
  final RepertoireState state;
  final List<RepertoirePosition> positions;
  final bool subscribed;
  final bool busy;
  final String? message;
  final TextEditingController ecoController;
  final TextEditingController labelController;
  final TextEditingController fenController;
  final TextEditingController titleController;
  final VoidCallback onAddOpening;
  final VoidCallback onAddPosition;
  final ValueChanged<RepertoireStarChoice> onSetStar;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const DesktopScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      children: [
        const _SectionTitle('Repertoire'),
        const SizedBox(height: 6),
        const Text(
          'Openings and positions you follow. Recent games that reach them appear here.',
          style: TextStyle(color: kWhiteColor70, fontSize: 13, height: 1.4),
        ),
        if (message != null) ...[
          const SizedBox(height: 12),
          Text(
            message!,
            style: const TextStyle(
              color: kWhiteColor70,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 24),
        const _SectionTitle('Follow new games'),
        const SizedBox(height: 4),
        const Text(
          'Starred openings can announce new games.',
          style: TextStyle(color: kWhiteColor70, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final choice in RepertoireStarChoice.values)
              DesktopToolbarPillButton(
                label: switch (choice) {
                  RepertoireStarChoice.off => 'Off',
                  RepertoireStarChoice.quiet => 'Quiet',
                  RepertoireStarChoice.notify => 'Notify',
                },
                icon: Icons.star_outline_rounded,
                tone:
                    state.star == choice
                        ? DesktopToolbarPillTone.primary
                        : DesktopToolbarPillTone.neutral,
                onPress:
                    state.openings.isEmpty || busy
                        ? null
                        : () => onSetStar(choice),
              ),
          ],
        ),
        const SizedBox(height: 24),
        const _SectionTitle('Openings'),
        const SizedBox(height: 8),
        if (state.openings.isEmpty)
          const Text(
            'No openings saved yet.',
            style: TextStyle(color: kWhiteColor70, fontSize: 13, height: 1.4),
          )
        else
          for (final opening in state.openings)
            _SavedRow(
              title: opening.selection.hierarchyLabel,
              caption: opening.selection.filter.code ?? '',
              onRemove: () => _removeOpening(context, opening.id),
            ),
        const SizedBox(height: 12),
        _Field(controller: ecoController, hint: 'ECO code, like B90'),
        const SizedBox(height: 8),
        _Field(controller: labelController, hint: 'Name (optional)'),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: DesktopToolbarPillButton(
            label: 'Add opening',
            icon: Icons.add_rounded,
            onPress: busy ? null : onAddOpening,
            tooltip: 'Add opening',
          ),
        ),
        const SizedBox(height: 24),
        const _SectionTitle('Positions'),
        const SizedBox(height: 8),
        if (positions.isEmpty)
          const Text(
            'No positions saved yet.',
            style: TextStyle(color: kWhiteColor70, fontSize: 13, height: 1.4),
          )
        else
          for (final position in positions)
            _SavedRow(
              title: position.title,
              caption: position.moves.isEmpty ? '' : position.moves.join(' '),
              onRemove: () => _removePosition(context, position.id),
            ),
        const SizedBox(height: 12),
        _Field(controller: titleController, hint: 'Position name'),
        const SizedBox(height: 8),
        _Field(controller: fenController, hint: 'FEN'),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: DesktopToolbarPillButton(
            label: 'Add position',
            icon: Icons.add_rounded,
            onPress: busy ? null : onAddPosition,
            tooltip: 'Add position',
          ),
        ),
        if (!subscribed) ...[
          const SizedBox(height: 16),
          const Text(
            'Free Repertoire holds $freeRepertoireEntries entries. Premium saves more and opens opening games.',
            style: TextStyle(color: kWhiteColor70, fontSize: 12, height: 1.4),
          ),
        ],
      ],
    );
  }

  Future<void> _removeOpening(BuildContext context, String id) async {
    final container = ProviderScope.containerOf(context);
    await container.read(myRepertoireProvider(account).notifier).remove(id);
  }

  Future<void> _removePosition(BuildContext context, String id) async {
    final container = ProviderScope.containerOf(context);
    await container
        .read(repertoirePositionsProvider(account).notifier)
        .remove(id);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: kWhiteColor,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _SavedRow extends StatefulWidget {
  const _SavedRow({
    required this.title,
    required this.caption,
    required this.onRemove,
  });

  final String title;
  final String caption;
  final VoidCallback onRemove;

  @override
  State<_SavedRow> createState() => _SavedRowState();
}

class _SavedRowState extends State<_SavedRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        decoration: BoxDecoration(
          color: _hovered ? kBlack3Color : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kWhiteColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (widget.caption.isNotEmpty)
                    Text(
                      widget.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kWhiteColor70,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            GestureDetector(
              onTap: widget.onRemove,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: _hovered ? kWhiteColor : kWhiteColor70,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      style: const TextStyle(color: kWhiteColor, fontSize: 13),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: kWhiteColor70, fontSize: 13),
        filled: true,
        fillColor: kBlack3Color,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
    );
  }
}

class _GamesFeed extends StatelessWidget {
  const _GamesFeed({
    required this.matchEmpty,
    required this.feedOpen,
    required this.loading,
    required this.loadingOlder,
    required this.hasMore,
    required this.error,
    required this.days,
    required this.scrollController,
    required this.onLoadOlder,
    required this.onShowPlans,
  });

  final bool matchEmpty;
  final bool feedOpen;
  final bool loading;
  final bool loadingOlder;
  final bool hasMore;
  final String? error;
  final List<({DateTime day, List<GamesTourModel> games})> days;
  final ScrollController scrollController;
  final VoidCallback onLoadOlder;
  final VoidCallback onShowPlans;

  @override
  Widget build(BuildContext context) {
    if (matchEmpty) {
      return const _FeedNote(
        text:
            'Nothing saved yet. Add an opening or a position and its recent games will appear here.',
      );
    }
    if (!feedOpen) {
      return _FeedNote(
        text: 'Opening games in Repertoire are part of Premium.',
        action: DesktopToolbarPillButton(
          label: 'View plans',
          icon: Icons.star_outline_rounded,
          onPress: onShowPlans,
          tooltip: 'View plans',
        ),
      );
    }
    if (loading && days.isEmpty) {
      return const _FeedNote(text: 'Loading recent games.');
    }
    if (error != null && days.isEmpty) {
      return _FeedNote(text: error!);
    }
    if (days.isEmpty) {
      return const _FeedNote(text: 'No recent games match what you saved.');
    }

    final allGames = [for (final day in days) ...day.games];
    final rows = <Object>[];
    for (final day in days) {
      rows.add(day.day);
      rows.addAll(day.games);
    }
    return ListView.builder(
      controller: scrollController,
      physics: const DesktopScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      itemCount: rows.length + (hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= rows.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: DesktopToolbarPillButton(
                label: loadingOlder ? 'Loading' : 'Load older games',
                icon: Icons.history_rounded,
                busy: loadingOlder,
                onPress: loadingOlder ? null : onLoadOlder,
                tooltip: 'Load older games',
              ),
            ),
          );
        }
        final row = rows[index];
        if (row is DateTime) {
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 20, bottom: 10),
            child: Text(
              formatSmartEventDay(row),
              style: const TextStyle(
                color: kWhiteColor70,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }
        final game = row as GamesTourModel;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: LiveDesktopGameCard(
            game: game,
            tournamentTitle:
                game.tourName ?? game.eventName ?? game.openingName ?? '',
            routeTitle: 'Repertoire',
            routeGames: allGames,
            layout: DesktopCardLayout.list,
          ),
        );
      },
    );
  }
}

class _FeedNote extends StatelessWidget {
  const _FeedNote({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: const TextStyle(
              color: kWhiteColor70,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}
