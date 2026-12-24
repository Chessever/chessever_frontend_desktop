import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/player_search_failed_notice.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/federation_flag.dart';

/// The strongest active players, offered before the reader types. Read once
/// per session and shared by both sides' pickers.
final versusPickerPlayersProvider = FutureProvider<List<ChessPlayer>>(
  (ref) => ref.watch(chessPlayerRepositoryProvider).getTopPlayers(limit: 40),
);

// Recognizable players to pick before the live list arrives, or offline.
const _starterPlayers = [
  ChessPlayer(
    fideid: 4100018,
    name: 'Kasparov, Garry',
    title: 'GM',
    country: 'RUS',
  ),
  ChessPlayer(
    fideid: 1503014,
    name: 'Carlsen, Magnus',
    title: 'GM',
    country: 'NOR',
  ),
  ChessPlayer(
    fideid: 2016192,
    name: 'Nakamura, Hikaru',
    title: 'GM',
    country: 'USA',
  ),
  ChessPlayer(
    fideid: 2020009,
    name: 'Caruana, Fabiano',
    title: 'GM',
    country: 'USA',
  ),
  ChessPlayer(
    fideid: 14205483,
    name: 'Sindarov, Javokhir',
    title: 'GM',
    country: 'UZB',
  ),
];

/// Every FIDE federation, by name, with the historical ones archives still
/// carry (the Soviet Union).
List<VersusSide> versusCountries() {
  return [
    for (final code in {
      ...CountryUtils.fideCodeToCountryName.keys,
      ...VersusSide.historicalFederations.keys,
    })
      VersusSide.country(code),
  ]..sort((a, b) => a.name.compareTo(b.name));
}

/// Asks for one side of a [kind] matchup: a player found by name, or a
/// federation. Null when the reader closes the dialog. [exclude] is the
/// other side, which cannot be picked again; [current] is marked.
Future<VersusSide?> showVersusSidePicker(
  BuildContext context, {
  required VersusKind kind,
  VersusSide? current,
  VersusSide? exclude,
}) {
  final players = kind == VersusKind.players;
  return showGeneralDialog<VersusSide>(
    context: context,
    barrierDismissible: true,
    barrierLabel: players ? 'Choose a player' : 'Choose a country',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder:
        (ctx, _, _) => FTheme(
          data: ctx.chessColors.forui,
          child: Center(
            child: _VersusPickerDialog(
              kind: kind,
              current: current,
              exclude: exclude,
            ),
          ),
        ),
    transitionBuilder: (ctx, anim, _, child) {
      final eased = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: eased,
        child: AnimatedBuilder(
          animation: eased,
          child: child,
          builder:
              (context, child) =>
                  MotionScale(scale: 0.97 + 0.03 * eased.value, child: child),
        ),
      );
    },
  );
}

class _VersusPickerDialog extends ConsumerStatefulWidget {
  const _VersusPickerDialog({
    required this.kind,
    required this.current,
    required this.exclude,
  });

  final VersusKind kind;
  final VersusSide? current;
  final VersusSide? exclude;

  @override
  ConsumerState<_VersusPickerDialog> createState() =>
      _VersusPickerDialogState();
}

class _VersusPickerDialogState extends ConsumerState<_VersusPickerDialog> {
  final TextEditingController _field = TextEditingController();
  final ScrollController _scroll = DesktopScrollController();
  late final FocusNode _fieldFocus = FocusNode(onKeyEvent: _onFieldKey);
  late final List<VersusSide> _countries =
      widget.kind == VersusKind.countries ? versusCountries() : const [];
  Timer? _debounce;
  String _query = '';

  /// The latest player search; an older one that lands later is dropped.
  int _searchId = 0;
  List<ChessPlayer>? _found;

  /// The search failed, wholly or in part, so [_found] may be missing players.
  bool _failed = false;

  /// The rows on show, and the one Up, Down and Enter act on.
  List<_PickerEntry> _rows = const [];
  int _highlight = 0;

  bool get _isPlayers => widget.kind == VersusKind.players;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    _fieldFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
    if (query == _query) return;
    _highlight = 0;
    if (!_isPlayers) {
      setState(() => _query = query);
      return;
    }
    _debounce?.cancel();
    final id = ++_searchId;
    setState(() {
      _query = query;
      _found = null;
      _failed = false;
    });
    if (query.isNotEmpty) {
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => _searchPlayers(query, id),
      );
    }
  }

  void _retry() {
    final id = ++_searchId;
    setState(() {
      _found = null;
      _failed = false;
    });
    unawaited(_searchPlayers(_query, id));
  }

  Future<void> _searchPlayers(String query, int id) async {
    final repo = ref.read(chessPlayerRepositoryProvider);
    try {
      final result = await repo.searchPlayersByNameWords(
        query: query,
        limit: 40,
      );
      if (!mounted || id != _searchId) return;
      var found = result.players;
      // A title typed alone ("WGM") or a single letter matches no name word.
      if (found.isEmpty) {
        final title = query.toUpperCase();
        if (_fideTitles.contains(title)) {
          found = await repo.getTopPlayers(limit: 40, titles: [title]);
        } else if (RegExp(r'^[a-zA-Z]$').hasMatch(query)) {
          found = await repo.searchAllPlayers(query: query, limit: 40);
        }
      }
      if (!mounted || id != _searchId) return;
      setState(() {
        _found = found;
        _failed = !result.complete;
      });
    } catch (_) {
      if (!mounted || id != _searchId) return;
      setState(() {
        _found = const [];
        _failed = true;
      });
    }
  }

  void _pick(VersusSide side) => Navigator.of(context).pop(side);

  /// Up and Down walk the rows from the search field; the field keeps focus
  /// so typing goes on narrowing them.
  KeyEventResult _onFieldKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0 || _rows.isEmpty) return KeyEventResult.ignored;
    setState(() => _highlight = (_highlight + step).clamp(0, _rows.length - 1));
    _revealHighlight();
    return KeyEventResult.handled;
  }

  void _revealHighlight() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = _kRowExtent * _highlight;
    final bottom = top + _kRowExtent - position.viewportDimension;
    final target =
        top < position.pixels
            ? top
            : (bottom > position.pixels ? bottom : position.pixels);
    _scroll.jumpTo(target.clamp(0, position.maxScrollExtent));
  }

  void _pickHighlighted() {
    if (_highlight < _rows.length) _pick(_rows[_highlight].side);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 560),
        child: Container(
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.chessColors.divider),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 10, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isPlayers ? 'Choose a player' : 'Choose a country',
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    DesktopDialogIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close',
                      onPress: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const FDivider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                child: FTextField(
                  key: ValueKey('versus_picker_search_${widget.kind.name}'),
                  controller: _field,
                  autofocus: true,
                  focusNode: _fieldFocus,
                  hint: _isPlayers ? 'Search players' : 'Search countries',
                  onChange: _onChanged,
                  onSubmit: (_) => _pickHighlighted(),
                ),
              ),
              Expanded(child: _isPlayers ? _playerList() : _countryList()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playerList() {
    final top = ref.watch(versusPickerPlayersProvider).valueOrNull;
    final suggestions = top == null || top.isEmpty ? _starterPlayers : top;
    final players = _query.isEmpty ? suggestions : _found;
    if (players == null) {
      return Center(
        child: SizedBox.square(
          dimension: 20,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    final rows = [
      for (final p in players)
        if ('${p.fideid}' != widget.exclude?.id)
          _PickerEntry(
            VersusSide.player(
              fideId: p.fideid,
              name: p.name,
              title: p.title,
              rating: p.rating,
              federation: p.country,
            ),
            trailing: p.rating != null && p.rating! > 0 ? '${p.rating}' : null,
          ),
    ];
    if (!_failed) return _list(rows, empty: 'No player found for "$_query"');
    return Column(
      children: [
        PlayerSearchFailedNotice(
          onRetry: _retry,
          padding: const EdgeInsets.fromLTRB(18, 4, 14, 8),
        ),
        Expanded(child: _list(rows, empty: '')),
      ],
    );
  }

  Widget _countryList() {
    final query = _query.toLowerCase();
    final rows = [
      for (final c in _countries)
        if (c.id != widget.exclude?.id &&
            (query.isEmpty ||
                c.name.toLowerCase().contains(query) ||
                c.id.toLowerCase() == query))
          _PickerEntry(c, trailing: c.id),
    ];
    return _list(rows, empty: 'No country found for "$_query"');
  }

  Widget _list(List<_PickerEntry> rows, {required String empty}) {
    _rows = rows;
    if (rows.isEmpty) return _empty(empty);
    final highlight = _highlight.clamp(0, rows.length - 1);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      itemExtent: _kRowExtent,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        final side = row.side;
        return _PickerRow(
          key: ValueKey('versus_pick_${side.kind.name}_${side.id}'),
          federation: side.federation,
          title: side.label,
          trailing: row.trailing,
          selected: side == widget.current,
          highlighted: index == highlight,
          onTap: () => _pick(side),
        );
      },
    );
  }

  Widget _empty(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: context.chessColors.secondary, fontSize: 12.5),
      ),
    ),
  );
}

const _fideTitles = {'GM', 'WGM', 'IM', 'WIM', 'FM', 'WFM', 'CM', 'WCM'};

/// Height of one picker row, fixed so the keyboard highlight can be scrolled
/// into view without measuring.
const double _kRowExtent = 40;

class _PickerEntry {
  const _PickerEntry(this.side, {this.trailing});

  final VersusSide side;
  final String? trailing;
}

class _PickerRow extends StatefulWidget {
  const _PickerRow({
    super.key,
    required this.federation,
    required this.title,
    required this.selected,
    required this.highlighted,
    required this.onTap,
    this.trailing,
  });

  final String? federation;
  final String title;
  final String? trailing;
  final bool selected;

  /// The row Enter picks, walked with Up and Down from the search field.
  final bool highlighted;
  final VoidCallback onTap;

  @override
  State<_PickerRow> createState() => _PickerRowState();
}

class _PickerRowState extends State<_PickerRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.title,
      excludeSemantics: true,
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(vertical: 1),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color:
                    widget.selected
                        ? context.chessColors.accent.withValues(alpha: 0.10)
                        : (_hovered || widget.highlighted
                            ? context.chessColors.hover
                            : Colors.transparent),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color:
                      widget.selected
                          ? context.chessColors.accent.withValues(alpha: 0.35)
                          : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  FederationFlag(
                    federation: widget.federation,
                    width: 28,
                    height: 18,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.trailing != null) ...[
                    const SizedBox(width: 12),
                    Text(
                      widget.trailing!,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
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
}
