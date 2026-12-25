import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_name_lookup.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/theme/app_theme.dart';

/// The Reports-specific filter dialog (Trello #1535): report types, player,
/// colour, result, time control, ECO, rating, federation, titles, event and
/// dates.
/// Returns the applied query, or null when cancelled.
Future<ReportsQuery?> showReportsFilterDialog({
  required BuildContext context,
  required ReportsQuery current,
  bool phone = false,
}) {
  if (phone) {
    return showDesktopBottomSheet<ReportsQuery>(
      context: context,
      mainAxisMaxRatio: .92,
      builder:
          (ctx) => FTheme(
            data: ctx.chessColors.forui,
            child: ColoredBox(
              color: ctx.chessColors.panel,
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: MediaQuery.sizeOf(ctx).height * .86,
                  child: ReportsFilterForm(
                    initial: current,
                    phone: true,
                    onClose: () => Navigator.of(ctx).maybePop(),
                  ),
                ),
              ),
            ),
          ),
    );
  }
  return showGeneralDialog<ReportsQuery>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Report filters',
    barrierColor: Colors.black.withValues(alpha: 0.56),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder:
        (ctx, _, _) => FTheme(
          data: ctx.chessColors.forui,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430, maxHeight: 660),
              child: Material(
                color: ctx.chessColors.panel,
                borderRadius: BorderRadius.circular(8),
                clipBehavior: Clip.antiAlias,
                child: ReportsFilterForm(
                  initial: current,
                  onClose: () => Navigator.of(ctx).maybePop(),
                ),
              ),
            ),
          ),
        ),
    transitionBuilder:
        (ctx, anim, _, child) => _dialogEntrance(anim, child, rise: 0.018),
  );
}

class ReportsFilterForm extends ConsumerStatefulWidget {
  const ReportsFilterForm({
    super.key,
    required this.initial,
    required this.onClose,
    this.phone = false,
  });

  final ReportsQuery initial;
  final VoidCallback onClose;
  final bool phone;

  @override
  ConsumerState<ReportsFilterForm> createState() => _ReportsFilterFormState();
}

class _ReportsFilterFormState extends ConsumerState<ReportsFilterForm> {
  late ReportsQuery _draft;
  late final TextEditingController _eco;
  late final TextEditingController _min;
  late final TextEditingController _max;

  /// The rating basis as chosen. It joins the query with the two bounds on
  /// Apply: the query keeps a basis only with a bound, and checks min ≤ max
  /// only on whole numbers, so neither may run while the reader types.
  late String _basis;
  late final TextEditingController _fed;
  late final TextEditingController _title;
  late final TextEditingController _from;
  late final TextEditingController _to;
  bool _showErrors = false;

  /// The event whose tours are being read, and the last pick's failure.
  String? _pickingEventId;
  String? _eventError;
  int _eventPick = 0;

  /// Apply was pressed while the picked event was still loading.
  bool _applyAfterPick = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _eco = TextEditingController(text: _draft.eco);
    _min = TextEditingController(text: _draft.ratingMin?.toString() ?? '');
    _max = TextEditingController(text: _draft.ratingMax?.toString() ?? '');
    _basis = _draft.ratingBasis;
    _fed = TextEditingController(text: _draft.feds.join(', '));
    _title = TextEditingController(text: _draft.titles.join(', '));
    _from = TextEditingController(text: _dayText(_draft.dateFrom));
    _to = TextEditingController(text: _dayText(_draft.dateTo));
  }

  @override
  void dispose() {
    _eco.dispose();
    _min.dispose();
    _max.dispose();
    _fed.dispose();
    _title.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  void _set(ReportsQuery query) => setState(() => _draft = query);

  /// The draft with the rating and the dates as typed. Each pair of bounds is
  /// read together from its fields: the query puts a pair in order, so a new
  /// bound may never meet the other's old value while the reader types.
  ReportsQuery get _composed => _draft.copyWith(
    ratingMin: int.tryParse(_min.text.trim()),
    ratingMax: int.tryParse(_max.text.trim()),
    ratingBasis: _basis,
    dateFrom: _parseDayField(_from.text),
    dateTo: _parseDayField(_to.text),
  );

  /// Clears every filter. The search text stays (this form has no search
  /// field to show it was cleared), and so does a single report type, which
  /// is the pane's tab rather than a filter.
  void _clearAll() {
    setState(() {
      _draft = ReportsQuery(
        q: widget.initial.q,
        types: _draft.types.length == 1 ? _draft.types : const [],
      );
      _eventPick++;
      _pickingEventId = null;
      _eventError = null;
      _applyAfterPick = false;
      _eco.clear();
      _min.clear();
      _max.clear();
      _basis = 'average';
      _fed.clear();
      _title.clear();
      _from.clear();
      _to.clear();
      _showErrors = false;
    });
  }

  bool _validate() {
    final ecoOk = reportEcoIsValid(_eco.text);
    final fromOk =
        _parseDayField(_from.text) != null || _from.text.trim().isEmpty;
    final toOk = _parseDayField(_to.text) != null || _to.text.trim().isEmpty;
    final minText = _min.text.trim();
    final maxText = _max.text.trim();
    final ratingOk =
        (minText.isEmpty || int.tryParse(minText) != null) &&
        (maxText.isEmpty || int.tryParse(maxText) != null);
    return ecoOk &&
        fromOk &&
        toOk &&
        ratingOk &&
        reportFedsAreValid(_fed.text) &&
        reportTitlesAreValid(_title.text);
  }

  /// Picks an event: every one of its tours, because `p_tour_ids` filters
  /// by tour and an event's categories are its tours.
  Future<void> _pickEvent(ReportsEventOption event) async {
    final pick = ++_eventPick;
    setState(() {
      _pickingEventId = event.id;
      _eventError = null;
    });
    String? error;
    List<String> tourIds = const [];
    try {
      tourIds = await ref
          .read(reportsNameLookupProvider)
          .tourIdsForEvent(event.id);
      if (tourIds.isEmpty) error = 'This event has no games yet';
    } catch (_) {
      error = "Couldn't load this event";
    }
    if (!mounted || pick != _eventPick) return;
    final apply = _applyAfterPick && error == null;
    setState(() {
      _applyAfterPick = false;
      _pickingEventId = null;
      _eventError = error;
      if (error == null) {
        _draft = _draft.copyWith(tourIds: tourIds, eventName: event.name);
      }
    });
    // Not when the reader is already closing the dialog.
    if (apply && (ModalRoute.of(context)?.isCurrent ?? true)) _apply();
  }

  void _apply() {
    if (!_validate()) {
      setState(() => _showErrors = true);
      return;
    }
    // The event joins the query once its categories are read. Closing now
    // would apply the filters without it.
    if (_pickingEventId != null) {
      setState(() => _applyAfterPick = true);
      return;
    }
    Navigator.of(context).pop(_composed);
  }

  @override
  Widget build(BuildContext context) {
    final active = _composed.activeFilterCount > 0;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titleBar(context, active),
        const FDivider(),
        Flexible(
          child:
              widget.phone
                  ? SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: _sections(context),
                  )
                  : DesktopScrollHost(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
                      child: _sections(context),
                    ),
                  ),
        ),
        _actions(context),
      ],
    );
    return Focus(
      autofocus: !widget.phone,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: content,
    );
  }

  Widget _titleBar(BuildContext context, bool active) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          Icon(
            Icons.tune_outlined,
            size: 14,
            color: context.chessColors.accent,
          ),
          const SizedBox(width: 8),
          Text(
            'Filters',
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          if (active) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: context.chessColors.accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Active',
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
          const Spacer(),
          if (_composed.hasFilters)
            FButton(
              style: FButtonStyle.ghost(),
              onPress: _clearAll,
              child: const Text(
                'Clear all',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          DesktopDialogIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            onPress: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        children: [
          const Spacer(),
          DesktopDialogButton(label: 'Cancel', onPress: widget.onClose),
          const SizedBox(width: 10),
          DesktopDialogButton(
            label: _applyAfterPick ? 'Loading event…' : 'Apply',
            tone: DesktopDialogButtonTone.primary,
            icon: Icons.check_rounded,
            onPress: _applyAfterPick ? null : _apply,
          ),
        ],
      ),
    );
  }

  Widget _sections(BuildContext context) {
    final player = _draft.fideId;
    final playerResults = _draft.playerResults;
    final results = _draft.results;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          title: 'Report types',
          subtitle:
              _draft.types.isEmpty
                  ? 'all types'
                  : '${_draft.types.length} selected',
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final key in kReportTypeKeys)
                _Chip(
                  key: ValueKey('reports_filter_type_$key'),
                  label: ReportGameType.fromKey(key)?.label ?? key,
                  icon: reportGameTypeIcon(ReportGameType.fromKey(key)),
                  selected: _draft.types.contains(key),
                  onTap: () {
                    final next = [..._draft.types];
                    if (!next.remove(key)) next.add(key);
                    _set(_draft.copyWith(types: next));
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Player',
          subtitle: player == null ? 'any player' : 'FIDE $player',
          child: _PlayerField(
            fideId: player,
            playerName: _draft.playerName,
            onPicked: (GamebasePlayer picked) {
              final id = int.tryParse(picked.fideId.trim());
              if (id == null || id <= 0) return;
              _set(
                _draft.copyWith(
                  fideId: id,
                  playerName: picked.name,
                  color: null,
                  playerResults: const [],
                  results: const [],
                ),
              );
            },
            onCleared: () {
              _set(
                _draft.copyWith(
                  fideId: null,
                  playerName: null,
                  color: null,
                  playerResults: const [],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Colour',
          subtitle: player == null ? 'pick a player first' : null,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Chip(
                label: 'Any',
                icon: Icons.apps_rounded,
                selected: _draft.color == null,
                onTap:
                    player == null
                        ? null
                        : () => _set(_draft.copyWith(color: null)),
              ),
              _Chip(
                label: 'White',
                icon: Icons.circle_outlined,
                selected: _draft.color == 'white',
                onTap:
                    player == null
                        ? null
                        : () => _set(_draft.copyWith(color: 'white')),
              ),
              _Chip(
                label: 'Black',
                icon: Icons.circle,
                selected: _draft.color == 'black',
                onTap:
                    player == null
                        ? null
                        : () => _set(_draft.copyWith(color: 'black')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Result',
          subtitle: player != null ? "player's result" : null,
          child:
              player != null
                  ? Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final value in kReportPlayerResultValues)
                        _Chip(
                          label: _playerResultLabel(value),
                          selected: playerResults.contains(value),
                          onTap: () {
                            final next = [...playerResults];
                            if (!next.remove(value)) next.add(value);
                            _set(_draft.copyWith(playerResults: next));
                          },
                        ),
                    ],
                  )
                  : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final value in kReportResultValues)
                        _Chip(
                          label: _resultLabel(value),
                          selected: results.contains(value),
                          onTap: () {
                            final next = [...results];
                            if (!next.remove(value)) next.add(value);
                            _set(_draft.copyWith(results: next));
                          },
                        ),
                    ],
                  ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Time control',
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final value in const ['standard', 'rapid', 'blitz'])
                _Chip(
                  label: _tcLabel(value),
                  selected: _draft.timeControls.contains(value),
                  onTap: () {
                    final next = [..._draft.timeControls];
                    if (!next.remove(value)) next.add(value);
                    _set(_draft.copyWith(timeControls: next));
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'ECO / Opening',
          subtitle:
              _showErrors && !reportEcoIsValid(_eco.text)
                  ? 'invalid ECO'
                  : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final code in const <String?>[
                    null,
                    'A',
                    'B',
                    'C',
                    'D',
                    'E',
                    '?',
                  ])
                    _Chip(
                      label: code ?? 'Any',
                      icon:
                          code == '?'
                              ? Icons.help_outline_rounded
                              : Icons.tag_rounded,
                      selected:
                          code == null
                              ? _eco.text.trim().isEmpty
                              : _eco.text.trim().toUpperCase() == code,
                      onTap: () {
                        final text = code ?? '';
                        _eco.text = text;
                        _eco.selection = TextSelection.collapsed(
                          offset: text.length,
                        );
                        _set(_draft.copyWith(eco: text));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              FTextField(
                controller: _eco,
                hint: 'Code or range, e.g. B90, B2-B9, ?',
                textCapitalization: TextCapitalization.characters,
                onChange: (value) {
                  if (reportEcoIsValid(value)) {
                    _set(_draft.copyWith(eco: value));
                  } else {
                    setState(() {});
                  }
                },
              ),
              if (_showErrors && !reportEcoIsValid(_eco.text))
                const _FieldError(
                  'Use codes, families, ranges or ?, e.g. B90, B2-B9, ?',
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Rating',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _Chip(
                    key: const ValueKey('reports_filter_basis_average'),
                    label: 'Average',
                    selected: _basis == 'average',
                    onTap: () => setState(() => _basis = 'average'),
                  ),
                  _Chip(
                    key: const ValueKey('reports_filter_basis_max'),
                    label: 'Max',
                    selected: _basis == 'max',
                    onTap: () => setState(() => _basis = 'max'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FTextField(
                      key: const ValueKey('reports_filter_rating_min'),
                      controller: _min,
                      hint: 'Min',
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      // Read on Apply with the other bound (see [_composed]).
                      onChange: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FTextField(
                      key: const ValueKey('reports_filter_rating_max'),
                      controller: _max,
                      hint: 'Max',
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChange: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Federation',
          subtitle:
              _showErrors && !reportFedsAreValid(_fed.text)
                  ? 'invalid code'
                  : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FTextField(
                key: const ValueKey('reports_filter_fed'),
                controller: _fed,
                hint: 'Codes, e.g. NOR, USA',
                textCapitalization: TextCapitalization.characters,
                onChange:
                    (value) =>
                        _set(_draft.copyWith(feds: splitReportCodes(value))),
              ),
              if (_showErrors && !reportFedsAreValid(_fed.text))
                const _FieldError(
                  'Use three-letter federation codes, e.g. NOR, USA',
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Title',
          subtitle:
              _showErrors && !reportTitlesAreValid(_title.text)
                  ? 'invalid title'
                  : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FTextField(
                key: const ValueKey('reports_filter_title'),
                controller: _title,
                hint: 'Titles, e.g. GM, IM',
                textCapitalization: TextCapitalization.characters,
                onChange:
                    (value) =>
                        _set(_draft.copyWith(titles: splitReportCodes(value))),
              ),
              if (_showErrors && !reportTitlesAreValid(_title.text))
                const _FieldError('Use titles of letters only, e.g. GM, WIM'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Event',
          subtitle:
              _draft.tourIds.isEmpty
                  ? 'any event'
                  : _draft.tourIds.length == 1
                  ? '1 tour'
                  : '${_draft.tourIds.length} tours',
          child: _EventField(
            tourIds: _draft.tourIds,
            eventName: _draft.eventName,
            pickingId: _pickingEventId,
            error: _eventError,
            onPicked: (event) => unawaited(_pickEvent(event)),
            onCleared: () {
              _eventPick++;
              setState(() {
                _pickingEventId = null;
                _eventError = null;
                _draft = _draft.copyWith(tourIds: const [], eventName: null);
              });
            },
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Dates (UTC)',
          subtitle:
              _showErrors &&
                      ((_from.text.trim().isNotEmpty &&
                              _parseDayField(_from.text) == null) ||
                          (_to.text.trim().isNotEmpty &&
                              _parseDayField(_to.text) == null))
                  ? 'use YYYY-MM-DD'
                  : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FTextField(
                      key: const ValueKey('reports_filter_date_from'),
                      controller: _from,
                      hint: 'From YYYY-MM-DD',
                      // Read on Apply with the other bound (see [_composed]).
                      onChange: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FTextField(
                      key: const ValueKey('reports_filter_date_to'),
                      controller: _to,
                      hint: 'To YYYY-MM-DD',
                      onChange: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              if (_showErrors &&
                  ((_from.text.trim().isNotEmpty &&
                          _parseDayField(_from.text) == null) ||
                      (_to.text.trim().isNotEmpty &&
                          _parseDayField(_to.text) == null)))
                const _FieldError('Dates look like 2026-10-31.'),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlayerField extends HookConsumerWidget {
  const _PlayerField({
    required this.fideId,
    required this.playerName,
    required this.onPicked,
    required this.onCleared,
  });

  final int? fideId;
  final String? playerName;
  final ValueChanged<GamebasePlayer> onPicked;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final query = useState<String>('');
    final debounced = useState<String>('');
    final timer = useRef<Timer?>(null);
    useEffect(() {
      return () {
        timer.value?.cancel();
      };
    }, const []);

    if (fideId != null) {
      final label = playerName?.trim();
      return Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: context.chessColors.accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: context.chessColors.accent.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.person_rounded,
                    size: 14,
                    color: context.chessColors.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label == null || label.isEmpty
                          ? 'Player $fideId'
                          : '$label ($fideId)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _Chip(
            label: 'Remove',
            icon: Icons.close_rounded,
            selected: false,
            onTap: onCleared,
          ),
        ],
      );
    }

    final normalized = query.value.trim();
    final searchable = normalized.length >= 2;
    final isDebouncing = searchable && debounced.value != normalized;
    final results =
        searchable && !isDebouncing
            ? ref.watch(playerSearchProvider(debounced.value))
            : const AsyncValue<List<GamebasePlayer>>.data([]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSearchField(
          controller: controller,
          hintText: 'Search players (min 2 chars)',
          trailing:
              isDebouncing
                  ? SizedBox(
                    width: 12,
                    height: 12,
                    child: DesktopSpinner(
                      strokeWidth: 1.5,
                      valueColor: AlwaysStoppedAnimation(
                        context.chessColors.accent,
                      ),
                    ),
                  )
                  : null,
          onChanged: (value) {
            query.value = value;
            timer.value?.cancel();
            final next = value.trim();
            if (next.length < 2) {
              debounced.value = '';
              return;
            }
            timer.value = Timer(
              const Duration(milliseconds: 180),
              () => debounced.value = next,
            );
          },
          onClear: () {
            timer.value?.cancel();
            debounced.value = '';
            query.value = '';
          },
        ),
        if (searchable)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: context.chessColors.hover,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: context.chessColors.divider),
              ),
              child:
                  isDebouncing
                      ? const _PlayerStatus('Searching players…', loading: true)
                      : results.when(
                        data: (players) {
                          final usable = <GamebasePlayer>[];
                          for (final player in players) {
                            final id = int.tryParse(player.fideId.trim());
                            if (id != null && id > 0) usable.add(player);
                          }
                          if (usable.isEmpty) {
                            return const _PlayerStatus('No players found');
                          }
                          return DesktopScrollHost(
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              physics: const DesktopScrollPhysics(),
                              itemCount: usable.length,
                              separatorBuilder:
                                  (_, __) => Divider(
                                    color: context.chessColors.divider,
                                    height: 1,
                                  ),
                              itemBuilder: (context, index) {
                                final player = usable[index];
                                return FTappable.static(
                                  onPress: () => onPicked(player),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            player.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color:
                                                  context
                                                      .chessColors
                                                      .foreground,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${player.fideId}${player.fed.trim().isEmpty ? '' : ' · ${player.fed.trim()}'}',
                                          style: TextStyle(
                                            color:
                                                context.chessColors.secondary,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                        loading:
                            () => const _PlayerStatus(
                              'Searching players…',
                              loading: true,
                            ),
                        error:
                            (_, __) => const _PlayerStatus(
                              'Player search is unavailable',
                            ),
                      ),
            ),
          ),
      ],
    );
  }
}

/// The event picker: search as you type (two characters or more), pick one
/// event, and the form reads every one of its tours.
class _EventField extends HookConsumerWidget {
  const _EventField({
    required this.tourIds,
    required this.eventName,
    required this.pickingId,
    required this.error,
    required this.onPicked,
    required this.onCleared,
  });

  final List<String> tourIds;
  final String? eventName;
  final String? pickingId;
  final String? error;
  final ValueChanged<ReportsEventOption> onPicked;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final query = useState<String>('');
    final debounced = useState<String>('');
    final timer = useRef<Timer?>(null);
    useEffect(() {
      return () {
        timer.value?.cancel();
      };
    }, const []);

    if (tourIds.isNotEmpty) {
      final label = eventName?.trim();
      return Row(
        children: [
          Expanded(
            child: Container(
              key: const ValueKey('reports_filter_event_selected'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: context.chessColors.accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: context.chessColors.accent.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.emoji_events_outlined,
                    size: 14,
                    color: context.chessColors.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label == null || label.isEmpty ? 'Chosen event' : label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _Chip(
            key: const ValueKey('reports_filter_event_remove'),
            label: 'Remove',
            icon: Icons.close_rounded,
            selected: false,
            onTap: onCleared,
          ),
        ],
      );
    }

    final normalized = query.value.trim();
    final searchable = normalized.length >= 2;
    final isDebouncing = searchable && debounced.value != normalized;
    final results =
        searchable && !isDebouncing
            ? ref.watch(reportsEventSearchProvider(debounced.value))
            : const AsyncValue<List<ReportsEventOption>>.data([]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSearchField(
          key: const ValueKey('reports_filter_event_search'),
          controller: controller,
          hintText: 'Search events (min 2 chars)',
          trailing:
              isDebouncing || pickingId != null
                  ? SizedBox(
                    width: 12,
                    height: 12,
                    child: DesktopSpinner(
                      strokeWidth: 1.5,
                      valueColor: AlwaysStoppedAnimation(
                        context.chessColors.accent,
                      ),
                    ),
                  )
                  : null,
          onChanged: (value) {
            query.value = value;
            timer.value?.cancel();
            final next = value.trim();
            if (next.length < 2) {
              debounced.value = '';
              return;
            }
            timer.value = Timer(
              const Duration(milliseconds: 250),
              () => debounced.value = next,
            );
          },
          onClear: () {
            timer.value?.cancel();
            debounced.value = '';
            query.value = '';
          },
        ),
        if (error != null) _FieldError(error!),
        if (searchable)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: context.chessColors.hover,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: context.chessColors.divider),
              ),
              child:
                  isDebouncing
                      ? const _PlayerStatus('Searching events…', loading: true)
                      : results.when(
                        data: (events) {
                          if (events.isEmpty) {
                            return const _PlayerStatus('No events found');
                          }
                          return DesktopScrollHost(
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              physics: const DesktopScrollPhysics(),
                              itemCount: events.length,
                              separatorBuilder:
                                  (_, __) => Divider(
                                    color: context.chessColors.divider,
                                    height: 1,
                                  ),
                              itemBuilder: (context, index) {
                                final event = events[index];
                                final start = event.dateStart;
                                return FTappable.static(
                                  key: ValueKey(
                                    'reports_filter_event_${event.id}',
                                  ),
                                  semanticsLabel: event.name,
                                  onPress:
                                      pickingId == null
                                          ? () => onPicked(event)
                                          : null,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            event.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color:
                                                  context
                                                      .chessColors
                                                      .foreground,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        if (pickingId == event.id) ...[
                                          const SizedBox(width: 8),
                                          SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: DesktopSpinner(
                                              strokeWidth: 1.5,
                                              valueColor:
                                                  AlwaysStoppedAnimation(
                                                    context.chessColors.accent,
                                                  ),
                                            ),
                                          ),
                                        ] else if (start != null) ...[
                                          const SizedBox(width: 8),
                                          Text(
                                            _dayText(start),
                                            style: TextStyle(
                                              color:
                                                  context.chessColors.secondary,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                        loading:
                            () => const _PlayerStatus(
                              'Searching events…',
                              loading: true,
                            ),
                        error:
                            (_, __) => const _PlayerStatus(
                              'Event search is unavailable',
                            ),
                      ),
            ),
          ),
      ],
    );
  }
}

class _PlayerStatus extends StatelessWidget {
  const _PlayerStatus(this.message, {this.loading = false});
  final String message;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Row(
        children: [
          if (loading) ...[
            SizedBox(
              width: 12,
              height: 12,
              child: DesktopSpinner(
                strokeWidth: 1.5,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Text(
            message,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              title.toUpperCase(),
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
              ),
            ),
            const Spacer(),
            if (subtitle != null)
              Text(
                subtitle!,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 9),
        child,
      ],
    );
  }
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      message,
      style: TextStyle(color: context.chessColors.error, fontSize: 11),
    ),
  );
}

class _Chip extends StatefulWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final selected = widget.selected;
    final accent =
        selected ? context.chessColors.accent : context.chessColors.secondary;
    final border =
        selected
            ? context.chessColors.accent.withValues(alpha: 0.55)
            : (_hovered
                ? context.chessColors.foreground.withValues(alpha: 0.30)
                : context.chessColors.foreground.withValues(alpha: 0.12));
    final bg =
        selected
            ? context.chessColors.accent.withValues(alpha: 0.12)
            : (_hovered
                ? context.chessColors.hover
                : context.chessColors.hover.withValues(alpha: 0.55));
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: FTappable.static(
            selected: selected,
            onPress: widget.onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 12, color: accent),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    widget.label,
                    style: TextStyle(
                      color:
                          selected
                              ? context.chessColors.foreground
                              : context.chessColors.secondary,
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

String _resultLabel(String value) => switch (value) {
  'white' => 'White wins',
  'black' => 'Black wins',
  'draw' => 'Draw',
  _ => value,
};

String _playerResultLabel(String value) => switch (value) {
  'win' => 'Win',
  'draw' => 'Draw',
  'loss' => 'Loss',
  _ => value,
};

String _tcLabel(String value) => switch (value) {
  'standard' => 'Standard',
  'rapid' => 'Rapid',
  'blitz' => 'Blitz',
  _ => value,
};

String _dayText(DateTime? day) {
  if (day == null) return '';
  final utc = day.toUtc();
  return '${utc.year.toString().padLeft(4, '0')}-'
      '${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}';
}

DateTime? _parseDayField(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  final value = DateTime.utc(year, month, day);
  if (value.year != year || value.month != month || value.day != day) {
    return null;
  }
  return value;
}

Widget _dialogEntrance(
  Animation<double> anim,
  Widget child, {
  required double rise,
}) {
  final eased = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
  return FadeTransition(
    opacity: eased,
    child: LayoutBuilder(
      builder:
          (context, constraints) => AnimatedBuilder(
            animation: eased,
            child: child,
            builder:
                (context, child) => MotionTranslate(
                  offset: Offset(
                    0,
                    constraints.maxHeight * rise * (1 - eased.value),
                  ),
                  child: child,
                ),
          ),
    ),
  );
}
