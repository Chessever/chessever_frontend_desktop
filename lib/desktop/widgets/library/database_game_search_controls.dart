import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/state/database_game_search.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_player_title_chip.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_selector_segment.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';

/// Width of the ChessEver database search field on desktop: the shared
/// search width. Controls keep natural widths there; only phones stretch them.
const double kDatabaseSearchFieldWidth = DesktopButtonMetrics.searchFieldWidth;

/// Width of one field of the Advanced panel's grid.
const double kDatabaseAdvancedFieldWidth = 248;

/// Gap between the Advanced panel's columns.
const double _kGridGap = 16;

/// Width of the Advanced panel: two fields and their gap, plus padding.
const double kDatabaseAdvancedPanelWidth =
    kDatabaseAdvancedFieldWidth * 2 + _kGridGap + 40;

// ---------------------------------------------------------------------------
// Player chips under the plain search box
// ---------------------------------------------------------------------------

/// The players whose name matches the plain search text, best rated first,
/// in one left-aligned row. A tap opens that player's games. Nothing is
/// drawn while the lookup runs, when it fails or finds no one, so the games
/// below never move for it.
class DatabasePlayerChips extends ConsumerWidget {
  const DatabasePlayerChips({
    super.key,
    required this.query,
    required this.onSelect,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 18, 10),
  });

  final String query;
  final ValueChanged<GamebasePlayer> onSelect;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = databasePlayerLookupKey(query);
    if (key == null) return const SizedBox.shrink();
    final players =
        ref.watch(databasePlayerLookupProvider(key)).valueOrNull ??
        const <GamebasePlayer>[];
    if (players.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: SizedBox(
        height: kDesktopSelectorSegmentHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: players.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Center(
                child: Text(
                  'Players',
                  style: TextStyle(
                    color: context.chessColors.metadata,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }
            final player = players[index - 1];
            return DatabasePlayerChip(
              player: DatabaseSearchPlayer.fromGamebase(player),
              tooltip: 'Show ${player.displayName}\'s games',
              onPress: () => onSelect(player),
            );
          },
        ),
      ),
    );
  }
}

/// One player: flag, title, name and rating, in the sidebar button
/// vocabulary. With [onRemove] it carries a remove button.
class DatabasePlayerChip extends StatefulWidget {
  const DatabasePlayerChip({
    super.key,
    required this.player,
    this.onPress,
    this.onRemove,
    this.tooltip,
    this.selected = false,
  });

  final DatabaseSearchPlayer player;
  final VoidCallback? onPress;
  final VoidCallback? onRemove;
  final String? tooltip;
  final bool selected;

  @override
  State<DatabasePlayerChip> createState() => _DatabasePlayerChipState();
}

class _DatabasePlayerChipState extends State<DatabasePlayerChip> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final title = player.title;
    final federation = player.federation;
    final rating = player.rating;
    final active = _hovered || _focused;
    final onPress = widget.onPress;
    Widget chip = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      height: kDesktopSelectorSegmentHeight,
      padding: EdgeInsets.only(
        left: 10,
        right: widget.onRemove == null ? 12 : 4,
      ),
      decoration: BoxDecoration(
        color:
            widget.selected
                ? context.chessColors.accent.withValues(
                  alpha: active ? 0.16 : 0.10,
                )
                : (active && onPress != null
                    ? context.chessColors.hover
                    : null),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              _focused
                  ? context.chessColors.accent.withValues(alpha: 0.75)
                  : widget.selected
                  ? context.chessColors.accent.withValues(alpha: 0.35)
                  : context.chessColors.divider,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (federation != null) ...[
            FederationFlag(
              federation: federation,
              width: 18,
              height: 12,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(width: 7),
          ],
          if (title != null) ...[
            DesktopPlayerTitleChip(title: title, compact: true),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                player.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color:
                      active || widget.selected
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (rating != null && rating > 0) ...[
            const SizedBox(width: 6),
            Text(
              '$rating',
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (widget.onRemove case final onRemove?) ...[
            const SizedBox(width: 2),
            _RemoveButton(label: 'Remove ${player.label}', onPress: onRemove),
          ],
        ],
      ),
    );
    if (onPress != null) {
      chip = FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPress();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onPress,
          child: ExcludeSemantics(child: chip),
        ),
      );
      chip = Semantics(
        container: true,
        button: true,
        label: widget.tooltip ?? player.label,
        onTap: onPress,
        child: chip,
      );
    }
    final tooltip = widget.tooltip;
    return tooltip == null
        ? chip
        : DesktopTooltip(message: tooltip, child: chip);
  }
}

class _RemoveButton extends StatefulWidget {
  const _RemoveButton({required this.label, required this.onPress});

  final String label;
  final VoidCallback onPress;

  @override
  State<_RemoveButton> createState() => _RemoveButtonState();
}

class _RemoveButtonState extends State<_RemoveButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused;
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onPress,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPress();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onPress,
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? context.chessColors.hover : null,
              borderRadius: BorderRadius.circular(6),
              border:
                  _focused
                      ? Border.all(
                        color: context.chessColors.accent.withValues(
                          alpha: 0.75,
                        ),
                      )
                      : null,
            ),
            child: Icon(
              Icons.close_rounded,
              size: 14,
              color:
                  active
                      ? context.chessColors.foreground
                      : context.chessColors.metadata,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Active search: removable chips and the score line
// ---------------------------------------------------------------------------

/// An active advanced search as removable chips, left-aligned, with the
/// pair's score line under them when the search has an opponent.
///
/// A search reopened from its address knows only player ids; this looks
/// their names up once and writes them back through [onChanged], which
/// changes no query and reloads nothing.
class DatabaseGameSearchSummary extends HookConsumerWidget {
  const DatabaseGameSearchSummary({
    super.key,
    required this.search,
    required this.onChanged,
    this.onNamesResolved,
    this.score,
    this.scoreIsPartial = false,
    this.showVariants = false,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 18, 10),
  });

  final DatabaseGameSearch search;
  final ValueChanged<DatabaseGameSearch> onChanged;

  /// Takes the same search with the players' names looked up (a search
  /// reopened from its address). Changes no query, so it must not reset
  /// the list the way [onChanged] may; defaults to [onChanged].
  final ValueChanged<DatabaseGameSearch>? onNamesResolved;

  /// Player A's score against the opponent over the games loaded so far.
  final DatabaseSearchScore? score;

  /// True while more of the pair's games remain to load.
  final bool scoreIsPartial;

  /// Offers All, Standard and Chess960: the pair has played both.
  final bool showVariants;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = search.player;
    if (player == null) return const SizedBox.shrink();
    final opponent = search.opponent;
    final playerLookup =
        player.isResolved
            ? null
            : ref
                .watch(databaseSearchPlayerByIdProvider(player.id))
                .valueOrNull;
    final opponentLookup =
        opponent == null || opponent.isResolved
            ? null
            : ref
                .watch(databaseSearchPlayerByIdProvider(opponent.id))
                .valueOrNull;
    useEffect(() {
      if (playerLookup == null && opponentLookup == null) return null;
      var next = search;
      if (playerLookup != null && playerLookup.id == player.id) {
        next = next.copyWith(
          player: DatabaseSearchPlayer.fromGamebase(playerLookup),
        );
      }
      if (opponentLookup != null && opponentLookup.id == opponent?.id) {
        next = next.copyWith(
          opponent: DatabaseSearchPlayer.fromGamebase(opponentLookup),
        );
      }
      if (next != search) {
        final resolved = onNamesResolved ?? onChanged;
        scheduleMicrotask(() => resolved(next));
      }
      return null;
    }, [playerLookup, opponentLookup, search]);

    final chips = databaseSearchChips(search);
    final score = this.score;
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final chip in chips)
                if (chip.field == DatabaseSearchField.player)
                  DatabasePlayerChip(
                    player: player,
                    selected: true,
                    onRemove: () => onChanged(DatabaseGameSearch.empty),
                  )
                else if (chip.field == DatabaseSearchField.opponent &&
                    opponent != null)
                  DatabasePlayerChip(
                    player: DatabaseSearchPlayer(
                      id: opponent.id,
                      name: 'vs ${opponent.label}',
                      title: opponent.title,
                      federation: opponent.federation,
                      rating: opponent.rating,
                    ),
                    onRemove:
                        () => onChanged(
                          databaseSearchWithout(search, chip.field),
                        ),
                  )
                else
                  _FilterChip(
                    label: chip.label,
                    onRemove:
                        () => onChanged(
                          databaseSearchWithout(search, chip.field),
                        ),
                  ),
              if (showVariants)
                _VariantChoice(
                  selected: search.variant,
                  onChanged:
                      (variant) => onChanged(search.copyWith(variant: variant)),
                ),
              DesktopToolbarPillButton(
                label: 'Clear',
                icon: Icons.close_rounded,
                height: kDesktopSelectorSegmentHeight,
                tooltip: 'Back to searching by name',
                onPress: () => onChanged(DatabaseGameSearch.empty),
              ),
            ],
          ),
          if (opponent != null && score != null && score.games > 0) ...[
            const SizedBox(height: 10),
            DatabaseSearchScoreLine(
              player: player.label,
              opponent: opponent.label,
              score: score,
              partial: scoreIsPartial,
            ),
          ],
        ],
      ),
    );
  }
}

/// All, Standard or Chess960, in plain text with a tint on the chosen one.
class _VariantChoice extends StatelessWidget {
  const _VariantChoice({required this.selected, required this.onChanged});

  final DatabaseSearchVariant selected;
  final ValueChanged<DatabaseSearchVariant> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final variant in DatabaseSearchVariant.values)
        DesktopSelectorSegment(
          key: ValueKey('database-variant-${variant.name}'),
          label: switch (variant) {
            DatabaseSearchVariant.all => 'All',
            DatabaseSearchVariant.standard => 'Standard',
            DatabaseSearchVariant.chess960 => 'Chess960',
          },
          selected: variant == selected,
          outlined: false,
          onTap: () => onChanged(variant),
        ),
    ],
  );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: kDesktopSelectorSegmentHeight,
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          _RemoveButton(label: 'Remove $label', onPress: onRemove),
        ],
      ),
    );
  }
}

/// "Karpov 21 · 148 draws · 28 Kasparov · 197 games".
class DatabaseSearchScoreLine extends StatelessWidget {
  const DatabaseSearchScoreLine({
    super.key,
    required this.player,
    required this.opponent,
    required this.score,
    this.partial = false,
  });

  final String player;
  final String opponent;
  final DatabaseSearchScore score;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final nameStyle = TextStyle(
      color: context.chessColors.foreground,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    final numberStyle = TextStyle(
      color: context.chessColors.foreground,
      fontSize: 15,
      fontWeight: FontWeight.w800,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final mutedStyle = TextStyle(
      color: context.chessColors.metadata,
      fontSize: 12,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Semantics(
      label:
          '$player ${score.wins} wins, ${score.draws} draws, '
          '$opponent ${score.losses} wins, over ${score.games} games',
      child: ExcludeSemantics(
        child: Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(player, style: nameStyle),
            Text('${score.wins}', style: numberStyle),
            Text('–', style: mutedStyle),
            Text('${score.draws}', style: numberStyle),
            Text('–', style: mutedStyle),
            Text('${score.losses}', style: numberStyle),
            Text(opponent, style: nameStyle),
            Text(
              '${partial ? 'first ' : ''}${score.games} game'
              '${score.games == 1 ? '' : 's'} · wins – draws – wins',
              style: mutedStyle,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The Advanced control and its panel
// ---------------------------------------------------------------------------

/// "Advanced" beside the search field. On desktop it opens the panel in a
/// popover under the button; with [compact] (phones) it opens it in a modal
/// whose fields fill its width.
class DatabaseAdvancedSearchButton extends StatefulWidget {
  const DatabaseAdvancedSearchButton({
    super.key,
    required this.search,
    required this.onApply,
    this.compact = false,
  });

  final DatabaseGameSearch search;
  final ValueChanged<DatabaseGameSearch> onApply;
  final bool compact;

  @override
  State<DatabaseAdvancedSearchButton> createState() =>
      _DatabaseAdvancedSearchButtonState();
}

class _DatabaseAdvancedSearchButtonState
    extends State<DatabaseAdvancedSearchButton>
    with SingleTickerProviderStateMixin {
  late final FPopoverController _controller = FPopoverController(vsync: this);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openModal() async {
    final next = await showDesktopModal<DatabaseGameSearch>(
      context,
      title: 'Advanced search',
      maxWidth: kDatabaseAdvancedPanelWidth,
      builder:
          (context) => DatabaseAdvancedSearchPanel(
            initial: widget.search,
            compact: true,
            onApply: (search) => Navigator.of(context).pop(search),
            onCancel: () => Navigator.of(context).pop(),
          ),
    );
    if (next != null && mounted) widget.onApply(next);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.search.isActive;
    final count = databaseSearchChips(widget.search).length;
    if (widget.compact) {
      // Phones: the header's icon button, so the search field keeps its room.
      return PhoneEventButton(
        label: 'Advanced search',
        icon: Badge.count(
          count: count,
          isLabelVisible: active,
          backgroundColor: context.chessColors.accent,
          textColor: context.chessColors.background,
          child: Icon(
            Icons.manage_search_rounded,
            color: active ? context.chessColors.accent : null,
          ),
        ),
        onPress: () => unawaited(_openModal()),
      );
    }
    final trigger = DesktopToolbarPillButton(
      label: active ? 'Advanced · $count' : 'Advanced',
      icon: Icons.manage_search_rounded,
      tone:
          active
              ? DesktopToolbarPillTone.primary
              : DesktopToolbarPillTone.neutral,
      tooltip: 'Search by player, opponent, year, event, result or opening',
      onPress: _controller.toggle,
    );
    return FPopover(
      controller: _controller,
      popoverAnchor: Alignment.topLeft,
      childAnchor: Alignment.bottomLeft,
      popoverBuilder:
          (context, _) => SizedBox(
            width: kDatabaseAdvancedPanelWidth,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.chessColors.divider),
              ),
              child: DatabaseAdvancedSearchPanel(
                initial: widget.search,
                onApply: (search) {
                  unawaited(_controller.hide());
                  widget.onApply(search);
                },
                onCancel: () => unawaited(_controller.hide()),
              ),
            ),
          ),
      child: trigger,
    );
  }
}

/// The Advanced fields in a grid of fixed-width fields: Player and
/// Opponent, colour, years and event, result, ECO or opening, time control.
/// Search applies them; it needs a player.
class DatabaseAdvancedSearchPanel extends HookWidget {
  const DatabaseAdvancedSearchPanel({
    super.key,
    required this.initial,
    required this.onApply,
    required this.onCancel,
    this.compact = false,
  });

  final DatabaseGameSearch initial;
  final ValueChanged<DatabaseGameSearch> onApply;
  final VoidCallback onCancel;

  /// Phones: one column whose fields fill the width.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final draft = useState(initial);
    final yearFrom = useTextEditingController(
      text: initial.yearFrom?.toString() ?? '',
    );
    final yearTo = useTextEditingController(
      text: initial.yearTo?.toString() ?? '',
    );
    final event = useTextEditingController(text: initial.event);
    final eco = useTextEditingController(text: initial.eco);

    DatabaseGameSearch collect() {
      int? year(TextEditingController controller) {
        final value = int.tryParse(controller.text.trim());
        if (value == null ||
            value < DatabaseGameSearch.minYear ||
            value > DatabaseGameSearch.maxYear) {
          return null;
        }
        return value;
      }

      return DatabaseGameSearch(
        player: draft.value.player,
        opponent: draft.value.opponent,
        color: draft.value.color,
        yearFrom: year(yearFrom),
        yearTo: year(yearTo),
        event: event.text,
        result: draft.value.result,
        eco: eco.text,
        timeControl: draft.value.timeControl,
        // Another pair starts with all of its games.
        variant:
            draft.value.player?.id == initial.player?.id &&
                    draft.value.opponent?.id == initial.opponent?.id
                ? initial.variant
                : DatabaseSearchVariant.all,
      ).normalized();
    }

    final canSearch = draft.value.player != null;
    void submit() {
      if (!canSearch) return;
      onApply(collect());
    }

    void reset() {
      draft.value = DatabaseGameSearch.empty;
      yearFrom.clear();
      yearTo.clear();
      event.clear();
      eco.clear();
    }

    final search = draft.value;
    final playerName = search.player?.label ?? 'Player';
    final opponentName = search.opponent?.label ?? 'Opponent';

    return LayoutBuilder(
      builder: (context, constraints) {
        final fieldWidth =
            compact
                ? constraints.maxWidth.isFinite
                    ? constraints.maxWidth - 40
                    : kDatabaseAdvancedFieldWidth
                : kDatabaseAdvancedFieldWidth;
        Widget field(String label, Widget child, {double? width}) => SizedBox(
          width: width ?? fieldWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: _labelStyle(context)),
              const SizedBox(height: 6),
              child,
            ],
          ),
        );
        Widget segments<T>(
          List<T> values,
          T selected,
          String Function(T) label,
          ValueChanged<T> onPick,
        ) => Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final value in values)
              DesktopSelectorSegment(
                label: label(value),
                selected: value == selected,
                onTap: () => onPick(value),
              ),
          ],
        );
        final rowWidth = compact ? fieldWidth : fieldWidth * 2 + _kGridGap;

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): onCancel,
          },
          child: FocusTraversalGroup(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!compact) ...[
                    Text(
                      'Advanced search',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Every game of a player, or of two players against '
                      'each other.',
                      style: TextStyle(
                        color: context.chessColors.metadata,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Wrap(
                    spacing: _kGridGap,
                    runSpacing: 14,
                    children: [
                      field(
                        'Player',
                        DatabasePlayerPicker(
                          key: const ValueKey('advanced-player'),
                          value: search.player,
                          hintText: 'e.g. Karpov',
                          width: fieldWidth,
                          excludeId: search.opponent?.id,
                          onChanged:
                              (player) =>
                                  draft.value = DatabaseGameSearch(
                                    player: player,
                                    opponent: search.opponent,
                                    color: search.color,
                                    result: search.result,
                                    timeControl: search.timeControl,
                                  ),
                        ),
                      ),
                      field(
                        'Opponent',
                        DatabasePlayerPicker(
                          key: const ValueKey('advanced-opponent'),
                          value: search.opponent,
                          hintText: 'Any opponent',
                          width: fieldWidth,
                          excludeId: search.player?.id,
                          onChanged:
                              (player) =>
                                  draft.value =
                                      player == null
                                          ? search.copyWith(clearOpponent: true)
                                          : search.copyWith(opponent: player),
                        ),
                      ),
                      field(
                        '$playerName plays',
                        segments(
                          DatabaseSearchColor.values,
                          search.color,
                          (value) => switch (value) {
                            DatabaseSearchColor.any => 'Either colour',
                            DatabaseSearchColor.white => 'White',
                            DatabaseSearchColor.black => 'Black',
                          },
                          (value) =>
                              draft.value = search.copyWith(color: value),
                        ),
                        width: rowWidth,
                      ),
                      field(
                        'Years',
                        Row(
                          children: [
                            Expanded(
                              child: _PanelTextField(
                                key: const ValueKey('advanced-year-from'),
                                controller: yearFrom,
                                hint: 'From',
                                digitsOnly: true,
                                onSubmit: submit,
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Text('–', style: _labelStyle(context)),
                            ),
                            Expanded(
                              child: _PanelTextField(
                                key: const ValueKey('advanced-year-to'),
                                controller: yearTo,
                                hint: 'To',
                                digitsOnly: true,
                                onSubmit: submit,
                              ),
                            ),
                          ],
                        ),
                      ),
                      field(
                        'Event',
                        _PanelTextField(
                          key: const ValueKey('advanced-event'),
                          controller: event,
                          hint: 'e.g. Linares',
                          onSubmit: submit,
                        ),
                      ),
                      field(
                        'Result',
                        segments(
                          DatabaseSearchResult.values,
                          search.result,
                          (value) => switch (value) {
                            DatabaseSearchResult.any => 'Any',
                            DatabaseSearchResult.playerWins =>
                              '$playerName wins',
                            DatabaseSearchResult.opponentWins =>
                              '$opponentName wins',
                            DatabaseSearchResult.draw => 'Draw',
                            DatabaseSearchResult.decisive => 'Decisive',
                          },
                          (value) =>
                              draft.value = search.copyWith(result: value),
                        ),
                        width: rowWidth,
                      ),
                      field(
                        'ECO or opening',
                        _PanelTextField(
                          key: const ValueKey('advanced-eco'),
                          controller: eco,
                          hint: 'B90, D30-D42 or Najdorf',
                          onSubmit: submit,
                        ),
                      ),
                      field(
                        'Time control',
                        segments(
                          DatabaseSearchTimeControl.values,
                          search.timeControl,
                          (value) =>
                              value == DatabaseSearchTimeControl.any
                                  ? 'Any'
                                  : databaseSearchTimeControlLabel(value),
                          (value) =>
                              draft.value = search.copyWith(timeControl: value),
                        ),
                        width: rowWidth,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: rowWidth,
                    child: Row(
                      children: [
                        DesktopToolbarPillButton(
                          label: 'Reset',
                          icon: Icons.restart_alt_rounded,
                          onPress: reset,
                        ),
                        const Spacer(),
                        DesktopToolbarPillButton(
                          label: 'Cancel',
                          icon: Icons.close_rounded,
                          onPress: onCancel,
                        ),
                        const SizedBox(width: 8),
                        DesktopToolbarPillButton(
                          key: const ValueKey('advanced-search-submit'),
                          label: 'Search',
                          icon: Icons.search_rounded,
                          tone: DesktopToolbarPillTone.primary,
                          tooltip: canSearch ? null : 'Pick a player first',
                          onPress: canSearch ? submit : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

TextStyle _labelStyle(BuildContext context) => TextStyle(
  color: context.chessColors.metadata,
  fontSize: 12,
  fontWeight: FontWeight.w600,
);

class _PanelTextField extends StatelessWidget {
  const _PanelTextField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmit,
    this.digitsOnly = false,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSubmit;
  final bool digitsOnly;

  @override
  Widget build(BuildContext context) {
    return FTextField(
      controller: controller,
      hint: hint,
      autocorrect: false,
      keyboardType: digitsOnly ? TextInputType.number : TextInputType.text,
      inputFormatters: [
        if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(digitsOnly ? 4 : 80),
      ],
      onSubmit: (_) => onSubmit(),
    );
  }
}

/// Picks one Gamebase player by name (`GET /api/player?name=`, best rated
/// first). Shows the pick as a chip with a remove button.
class DatabasePlayerPicker extends HookConsumerWidget {
  const DatabasePlayerPicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.width,
    this.hintText = 'Search a player',
    this.excludeId,
  });

  final DatabaseSearchPlayer? value;
  final ValueChanged<DatabaseSearchPlayer?> onChanged;
  final double width;
  final String hintText;

  /// A player already picked in the other field, left out of the list.
  final String? excludeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final text = useState('');
    final debounce = useRef<Timer?>(null);
    useEffect(() => () => debounce.value?.cancel(), const []);

    final picked = value;
    if (picked != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: DatabasePlayerChip(
          player: picked,
          selected: true,
          onRemove: () {
            controller.clear();
            text.value = '';
            onChanged(null);
          },
        ),
      );
    }

    final key = databasePlayerLookupKey(text.value);
    final lookup =
        key == null ? null : ref.watch(databasePlayerLookupProvider(key));
    final players = (lookup?.valueOrNull ?? const <GamebasePlayer>[])
        .where((player) => player.id != excludeId)
        .take(5)
        .toList(growable: false);

    void pick(GamebasePlayer player) {
      debounce.value?.cancel();
      onChanged(DatabaseSearchPlayer.fromGamebase(player));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DesktopSearchField(
          controller: controller,
          hintText: hintText,
          maxWidth: width,
          onChanged: (raw) {
            debounce.value?.cancel();
            debounce.value = Timer(
              const Duration(milliseconds: 280),
              () => text.value = raw,
            );
          },
          onClear: () {
            debounce.value?.cancel();
            controller.clear();
            text.value = '';
          },
          onEditingComplete: () {
            if (players.isNotEmpty) pick(players.first);
          },
        ),
        if (lookup != null && lookup.isLoading && players.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 8, left: 4),
            child: Text('Searching…', style: _labelStyle(context)),
          )
        else if (lookup != null && !lookup.isLoading && players.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 8, left: 4),
            child: Text('No player found', style: _labelStyle(context)),
          ),
        if (players.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final player in players)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: DatabasePlayerChip(
                player: DatabaseSearchPlayer.fromGamebase(player),
                onPress: () => pick(player),
              ),
            ),
        ],
      ],
    );
  }
}
