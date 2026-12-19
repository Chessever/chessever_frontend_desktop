import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/theme/app_theme.dart';

/// Saved is the second page of Repertoire. The pane owns opening a line,
/// changes to the saved entries, confirmations and Undo.
class PhoneRepertoireSaved extends StatefulWidget {
  const PhoneRepertoireSaved({
    super.key,
    required this.entries,
    required this.subscribed,
    required this.onSelect,
    required this.onRemove,
    required this.onRemoveMany,
    required this.onAdd,
  });

  final List<RepertoireEntry> entries;
  final bool subscribed;
  final ValueChanged<RepertoireEntry> onSelect;
  final ValueChanged<RepertoireEntry> onRemove;
  final ValueChanged<List<RepertoireEntry>> onRemoveMany;
  final VoidCallback onAdd;

  @override
  State<PhoneRepertoireSaved> createState() => _PhoneRepertoireSavedState();
}

class _PhoneRepertoireSavedState extends State<PhoneRepertoireSaved> {
  Set<String>? _checked;

  @override
  void didUpdateWidget(PhoneRepertoireSaved oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entries.isEmpty) {
      _checked = null;
    } else {
      _checked?.retainAll(widget.entries.map((entry) => entry.id));
    }
  }

  void _more(RepertoireEntry entry) {
    showPhoneEventSheet(context, [
      PhoneEventAction(
        icon: FIcons.externalLink,
        label: 'See games',
        onPress: () => widget.onSelect(entry),
      ),
      if (widget.entries.length > 1)
        PhoneEventAction(
          key: const ValueKey('repertoire_select'),
          icon: FIcons.squareCheck,
          label: 'Select multiple',
          onPress: () => setState(() => _checked = {entry.id}),
        ),
      PhoneEventAction(
        icon: FIcons.trash2,
        label: entry.isOpening ? 'Remove opening' : 'Remove position',
        onPress: () => widget.onRemove(entry),
      ),
    ]);
  }

  Widget _selectionBar(Set<String> checked) {
    final all = checked.length == widget.entries.length;
    Widget button(
      String id,
      String label,
      VoidCallback? action, {
      bool remove = false,
    }) => DesktopTappable(
      key: ValueKey('repertoire_$id'),
      onPress: action,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          label,
          style: RepertoireType.body(context).copyWith(
            color:
                action == null
                    ? context.chessColors.secondary
                    : remove
                    ? context.chessColors.error
                    : context.chessColors.accent,
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          button(
            'select_all',
            all ? 'None' : 'All',
            () => setState(() {
              _checked =
                  all ? {} : {for (final entry in widget.entries) entry.id};
            }),
          ),
          Expanded(
            child: button(
              'remove_checked',
              'Remove ${checked.length}',
              checked.isEmpty
                  ? null
                  : () {
                    final leaving =
                        widget.entries
                            .where((e) => checked.contains(e.id))
                            .toList();
                    setState(() => _checked = null);
                    widget.onRemoveMany(leaving);
                  },
              remove: true,
            ),
          ),
          button('select_done', 'Done', () => setState(() => _checked = null)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) return _Empty(onAdd: widget.onAdd);
    final openings = entries.where((entry) => entry.isOpening).toList();
    final positions = entries.where((entry) => !entry.isOpening).toList();
    final checked = _checked;
    List<Widget> section(String title, List<RepertoireEntry> items) => [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Text(
              title,
              style: RepertoireType.heading(context).copyWith(fontSize: 17),
            ),
            const SizedBox(width: 8),
            Text(
              '${items.length}',
              style: RepertoireType.count(
                context,
              ).copyWith(fontSize: 17, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      for (final entry in items)
        Padding(
          key: ValueKey('repertoire_row:${entry.id}'),
          padding: const EdgeInsets.only(bottom: 12),
          child: _Card(
            entry: entry,
            checked: checked?.contains(entry.id),
            onTap:
                checked == null
                    ? () => widget.onSelect(entry)
                    : () => setState(() {
                      if (!checked.remove(entry.id)) checked.add(entry.id);
                    }),
            onMore: () => _more(entry),
            onRemove: () => widget.onRemove(entry),
          ),
        ),
    ];
    return Column(
      children: [
        if (checked != null) _selectionBar(checked),
        Expanded(
          child: ListView(
            key: const PageStorageKey<String>('repertoire_saved_list'),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              MediaQuery.viewPaddingOf(context).bottom + 120,
            ),
            children: [
              if (openings.isNotEmpty) ...section('Openings', openings),
              if (positions.isNotEmpty) ...[
                if (openings.isNotEmpty) const SizedBox(height: 12),
                ...section('Positions', positions),
              ],
              const SizedBox(height: 8),
              _PrivacyNote(
                freeCount: widget.subscribed ? null : entries.length,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});
  final VoidCallback onAdd;

  static final _example = repertoireLineBoard(
    moves: const ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'],
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.fromLTRB(
      16,
      40,
      16,
      MediaQuery.viewPaddingOf(context).bottom + 120,
    ),
    children: [
      Center(
        child: DesktopTappable(
          semanticsLabel: 'Add to repertoire',
          onPress: onAdd,
          child: RepertoireBoard(
            fen: _example.fen,
            lastMove: _example.lastMove,
            size: 132,
          ),
        ),
      ),
      const SizedBox(height: 24),
      Text(
        'Follow your openings',
        textAlign: TextAlign.center,
        style: RepertoireType.heading(context).copyWith(fontSize: 18),
      ),
      const SizedBox(height: 8),
      Text(
        'Save an opening or a position with +.\nEvery game that reaches it gathers here.',
        textAlign: TextAlign.center,
        style: RepertoireType.note(
          context,
        ).copyWith(fontSize: 14, height: 20 / 14),
      ),
      const SizedBox(height: 16),
      const _PrivacyNote(),
    ],
  );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({this.freeCount});
  final int? freeCount;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const ValueKey('repertoire_privacy_note'),
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
    children: [
      Icon(FIcons.lock, size: 13, color: context.chessColors.secondary),
      Text(
        'Only you can see your repertoire',
        style: RepertoireType.meta(context),
      ),
      if (freeCount case final count?)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('· ', style: RepertoireType.meta(context)),
            Flexible(
              child: Text(
                count > freeRepertoireEntries
                    ? '$count saved, $freeRepertoireEntries free'
                    : '$count of $freeRepertoireEntries free',
                key: const ValueKey('repertoire_free_count'),
                style: RepertoireType.count(
                  context,
                ).copyWith(fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
    ],
  );
}

class _Card extends StatelessWidget {
  const _Card({
    required this.entry,
    required this.checked,
    required this.onTap,
    required this.onMore,
    required this.onRemove,
  });
  final RepertoireEntry entry;
  final bool? checked;
  final VoidCallback onTap;
  final VoidCallback onMore;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final selected = checked == true;
    final radius = BorderRadius.circular(8);
    final boardSize = MediaQuery.sizeOf(context).width < 350 ? 76.0 : 88.0;
    final card = DesktopTappable(
      onPress: onTap,
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color:
              selected
                  ? context.chessColors.accent.withValues(alpha: .12)
                  : context.chessColors.panel,
          borderRadius: radius,
        ),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
              child: RepertoireBoard(
                fen: entry.boardFen,
                lastMove: entry.lastMove,
                size: boardSize,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RepertoireType.body(context).copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                    ),
                  ),
                  if (entry.caption.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      entry.caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: RepertoireType.meta(
                        context,
                      ).copyWith(fontWeight: FontWeight.w500),
                    ),
                  ],
                ],
              ),
            ),
            if (checked == null)
              SizedBox(
                width: 44,
                height: boardSize + 12,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: PhoneEventButton(
                    key: ValueKey('repertoire_more_${entry.id}'),
                    label: 'Actions for ${entry.title}',
                    icon: Icon(
                      FIcons.ellipsisVertical,
                      size: 22,
                      color: context.chessColors.secondary,
                    ),
                    onPress: onMore,
                  ),
                ),
              )
            else
              SizedBox(
                width: 44,
                child: Icon(
                  key: ValueKey('repertoire_check:${entry.id}'),
                  selected ? FIcons.circleCheck : FIcons.circle,
                  color:
                      selected
                          ? context.chessColors.accent
                          : context.chessColors.secondary,
                  size: 22,
                ),
              ),
          ],
        ),
      ),
    );
    if (checked != null) return Semantics(checked: selected, child: card);
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Remove from repertoire'): onRemove,
      },
      child: _RemoveSwipe(
        key: ValueKey('repertoire_remove_${entry.id}'),
        onRemove: onRemove,
        child: GestureDetector(
          onLongPress: onMore,
          onSecondaryTap: onMore,
          child: card,
        ),
      ),
    );
  }
}

// A rightward drag belongs to the Games page. A normal horizontal recognizer
// (including Dismissible) would take it even when only left swipes act.
class _RemoveDrag extends HorizontalDragGestureRecognizer {
  _RemoveDrag()
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
        },
      );
  late double width;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.position.dx >= 24 &&
      event.position.dx <= width - 24 &&
      super.isPointerAllowed(event);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      -globalDistanceMoved > computeHitSlop(pointerDeviceKind, gestureSettings);
}

class _RemoveSwipe extends StatefulWidget {
  const _RemoveSwipe({super.key, required this.child, required this.onRemove});

  final Widget child;
  final VoidCallback onRemove;

  @override
  State<_RemoveSwipe> createState() => _RemoveSwipeState();
}

class _RemoveSwipeState extends State<_RemoveSwipe> {
  double _delta = 0;
  int _pointers = 0;
  bool _cancelled = false;

  void _reset() {
    if (_delta != 0) setState(() => _delta = 0);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Listener(
      onPointerDown: (_) {
        _cancelled = ++_pointers > 1;
        if (_cancelled) _reset();
      },
      onPointerUp: (_) => _pointers--,
      onPointerCancel: (_) {
        _pointers--;
        _cancelled = true;
        _reset();
      },
      child: RawGestureDetector(
        gestures: {
          _RemoveDrag: GestureRecognizerFactoryWithHandlers<_RemoveDrag>(
            _RemoveDrag.new,
            (drag) {
              drag
                ..width = width
                ..dragStartBehavior = DragStartBehavior.down
                ..onUpdate = (details) {
                  if (_cancelled) return;
                  setState(
                    () =>
                        _delta = (_delta + details.delta.dx).clamp(-width, 0.0),
                  );
                }
                ..onCancel = _reset
                ..onEnd = (details) {
                  final remove =
                      !_cancelled &&
                      -_delta >= context.size!.width * .28 &&
                      (details.primaryVelocity ?? 0) <= 0;
                  _reset();
                  if (remove) widget.onRemove();
                };
            },
          ),
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: [
              if (_delta < 0)
                Positioned.fill(
                  child: ColoredBox(
                    color: context.chessColors.error,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: EdgeInsets.only(right: 20),
                        child: Icon(
                          FIcons.trash2,
                          size: 24,
                          color: context.chessColors.background,
                        ),
                      ),
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(_delta, 0),
                child: widget.child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
