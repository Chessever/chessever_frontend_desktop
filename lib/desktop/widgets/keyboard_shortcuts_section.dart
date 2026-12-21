import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/utils/host_platform.dart';

/// The groups the shortcut list is shown in. A UI-only map: bindings, their
/// storage and [BoardActionKey] are untouched. An action missing here (a new
/// enum entry) lands in "More" rather than disappearing.
enum ShortcutGroup {
  moves('Moves and navigation'),
  editing('Editing and annotation'),
  engine('Engine and analysis'),
  games('Games and files'),
  windows('Windows and panels'),
  playHelp('Play help'),
  more('More');

  const ShortcutGroup(this.label);
  final String label;
}

ShortcutGroup shortcutGroupFor(BoardActionKey action) {
  if (action.isPlayHelp) return ShortcutGroup.playHelp;
  return switch (action) {
    BoardActionKey.prevMove ||
    BoardActionKey.nextMove ||
    BoardActionKey.previousNotationLine ||
    BoardActionKey.nextNotationLine ||
    BoardActionKey.firstMove ||
    BoardActionKey.lastMove ||
    BoardActionKey.prevVariation ||
    BoardActionKey.nextVariation ||
    BoardActionKey.goToMoveNumber ||
    BoardActionKey.prevGame ||
    BoardActionKey.nextGame ||
    BoardActionKey.autoReplay ||
    BoardActionKey.flipBoard ||
    BoardActionKey.scrollNotationUp ||
    BoardActionKey.scrollNotationDown => ShortcutGroup.moves,
    BoardActionKey.undoLastEdit ||
    BoardActionKey.commentAfterMove ||
    BoardActionKey.commentBeforeMove ||
    BoardActionKey.makeNextMoveVariation ||
    BoardActionKey.enterNullMove ||
    BoardActionKey.deleteVariation ||
    BoardActionKey.closeVariation ||
    BoardActionKey.cutRemainingMoves ||
    BoardActionKey.cutPreviousMoves ||
    BoardActionKey.clearVariationsAndComments ||
    BoardActionKey.annotateGoodMove ||
    BoardActionKey.annotateBrilliant ||
    BoardActionKey.annotateMistake ||
    BoardActionKey.annotateBlunder ||
    BoardActionKey.annotateInteresting ||
    BoardActionKey.annotateDubious ||
    BoardActionKey.clearAnnotation ||
    BoardActionKey.promoteVariation ||
    BoardActionKey.deleteGraphicCommentary ||
    BoardActionKey.trainingCommentary ||
    BoardActionKey.correspondenceHeader ||
    BoardActionKey.correspondenceMove ||
    BoardActionKey.insertBestVariation => ShortcutGroup.editing,
    BoardActionKey.playEngineMove ||
    BoardActionKey.clearAnalysis ||
    BoardActionKey.toggleEngine ||
    BoardActionKey.increaseEngineLines ||
    BoardActionKey.decreaseEngineLines ||
    BoardActionKey.showThreat ||
    BoardActionKey.calculateNextBestMove ||
    BoardActionKey.openExplorer => ShortcutGroup.engine,
    BoardActionKey.copyPgn ||
    BoardActionKey.pastePgn ||
    BoardActionKey.savePgnFile ||
    BoardActionKey.saveGameToLibrary ||
    BoardActionKey.replaceGame ||
    BoardActionKey.openPositionSetup ||
    BoardActionKey.showEventInfo => ShortcutGroup.games,
    BoardActionKey.openBoardSettings ||
    BoardActionKey.switchNotationView ||
    BoardActionKey.toggleRawPgn ||
    BoardActionKey.rightRailPreviousTab ||
    BoardActionKey.rightRailNextTab ||
    BoardActionKey.rightRailPreviousTable ||
    BoardActionKey.rightRailNextTable ||
    BoardActionKey.rightRailActivateSelection ||
    BoardActionKey.togglePhotosWindow ||
    BoardActionKey.toggleNotationWindow ||
    BoardActionKey.toggleBoardFocus ||
    BoardActionKey.closeWindow => ShortcutGroup.windows,
    _ => ShortcutGroup.more,
  };
}

/// Folds a typed query or a chord label to one spelling, so "cmd z", "⌘Z",
/// "shift cmd f", "⇧⌘F", "ctrl+shift+f" and "Ctrl + Shift + F" compare
/// equal: modifiers become words in one fixed order, then the key.
String normalizeShortcutQuery(String text) {
  var s = text.toLowerCase();
  final mods = <String>{};
  const glyphs = {
    '⌘': 'cmd',
    '⌃': 'ctrl',
    '^': 'ctrl',
    '⌥': 'alt',
    '⇧': 'shift',
  };
  for (final entry in glyphs.entries) {
    if (s.contains(entry.key)) {
      mods.add(entry.value);
      s = s.replaceAll(entry.key, ' ');
    }
  }
  const words = {
    'command': 'cmd',
    'cmd': 'cmd',
    'meta': 'cmd',
    'win': 'cmd',
    'control': 'ctrl',
    'ctrl': 'ctrl',
    'option': 'alt',
    'opt': 'alt',
    'alt': 'alt',
    'shift': 'shift',
  };
  for (final entry in words.entries) {
    final pattern = RegExp('(^|[\\s+])${entry.key}(?=\$|[\\s+])');
    if (pattern.hasMatch(s)) {
      mods.add(entry.value);
      s = s.replaceAll(pattern, ' ');
    }
  }
  const order = ['ctrl', 'alt', 'shift', 'cmd'];
  return [
    for (final mod in order)
      if (mods.contains(mod)) mod,
    s.replaceAll(RegExp(r'[\s+]'), ''),
  ].join();
}

bool _isOverridden(BoardActionKey action, List<KeyChord> chords) {
  final defaults = defaultBoardShortcuts()[action] ?? const <KeyChord>[];
  if (defaults.length != chords.length) return true;
  // Compare as sets: reordering chords is not an override.
  final defaultSet = defaults.toSet();
  for (final chord in chords) {
    if (!defaultSet.contains(chord)) return true;
  }
  return false;
}

/// The Settings page's shortcut editor: every remappable action, always
/// open, grouped, with a filter. State lives in [keyboardShortcutsProvider]
/// (the local [AppDatabase]); this widget only presents and dispatches.
class KeyboardShortcutsSection extends HookConsumerWidget {
  const KeyboardShortcutsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncMap = ref.watch(keyboardShortcutsProvider);
    final query = useState('');
    final changedOnly = useState(false);
    final controller = useTextEditingController();
    final map = asyncMap.valueOrNull;
    final changed =
        map == null
            ? const <BoardActionKey>[]
            : [
              for (final action in BoardActionKey.values)
                if (_isOverridden(action, map.chordsFor(action))) action,
            ];
    final total = BoardActionKey.values.length;

    Future<void> confirmResetAll() async {
      final ok = await showDesktopDialog<bool>(
        context,
        builder:
            (dialogContext) => FDialog(
              title: Text('Reset all $total shortcuts?'),
              body: const Text(
                'Every action goes back to its default keys. Your changes '
                'cannot be restored.',
              ),
              direction: Axis.horizontal,
              actions: [
                DesktopDialogButton(
                  label: 'Cancel',
                  onPress: () => Navigator.of(dialogContext).pop(false),
                ),
                DesktopDialogButton(
                  label: 'Reset all',
                  tone: DesktopDialogButtonTone.danger,
                  onPress: () => Navigator.of(dialogContext).pop(true),
                ),
              ],
            ),
      );
      if (ok == true) {
        await ref.read(keyboardShortcutsProvider.notifier).resetAll();
        changedOnly.value = false;
      }
    }

    Widget headerFor(bool narrow) => SettingsSectionHeader(
      icon: Icons.keyboard_outlined,
      title: 'Keyboard shortcuts',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!narrow)
            Text(
              changed.isEmpty
                  ? '$total actions'
                  : '$total actions · ${changed.length} changed',
              style: TextStyle(
                color: context.chessColors.hint,
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          const SizedBox(width: 8),
          SettingsLinkButton(
            label: 'Reset all…',
            onPress: changed.isEmpty ? null : confirmResetAll,
          ),
        ],
      ),
    );

    final normalized = normalizeShortcutQuery(query.value);
    bool matches(BoardActionKey action, List<KeyChord> chords) {
      if (changedOnly.value && !changed.contains(action)) return false;
      if (normalized.isEmpty) return true;
      final plain = query.value.trim().toLowerCase();
      if (action.label.toLowerCase().contains(plain)) return true;
      if (action.description.toLowerCase().contains(plain)) return true;
      return chords.any(
        (chord) => normalizeShortcutQuery(chord.label).contains(normalized),
      );
    }

    Widget body;
    if (map != null) {
      final groups = <ShortcutGroup, List<BoardActionKey>>{};
      for (final action in BoardActionKey.values) {
        if (!matches(action, map.chordsFor(action))) continue;
        groups.putIfAbsent(shortcutGroupFor(action), () => []).add(action);
      }
      final ordered = [
        for (final group in ShortcutGroup.values)
          if (groups[group] case final actions?) (group, actions),
      ];
      body = LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = constraints.maxWidth >= 700;
          final children = <Widget>[];
          if (normalized.isEmpty && !changedOnly.value) {
            children.add(const _ReservedSearchRow());
          }
          for (final (group, actions) in ordered) {
            children.add(_GroupCaption(group.label, first: children.isEmpty));
            Widget rowFor(BoardActionKey action) => _ShortcutRow(
              action: action,
              chords: map.chordsFor(action),
              bindings: map,
              changed: changed.contains(action),
            );
            if (!twoColumns) {
              children.addAll(actions.map(rowFor));
              continue;
            }
            final half = (actions.length / 2).ceil();
            children.add(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: actions.take(half).map(rowFor).toList(),
                    ),
                  ),
                  Container(width: 1, color: context.chessColors.divider),
                  Expanded(
                    child: Column(
                      children: actions.skip(half).map(rowFor).toList(),
                    ),
                  ),
                ],
              ),
            );
          }
          if (ordered.isEmpty) {
            children.add(
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 28,
                ),
                child: Text(
                  changedOnly.value && normalized.isEmpty
                      ? 'No shortcut has been changed.'
                      : 'No shortcut matches "${query.value}".',
                  textAlign: TextAlign.center,
                  style: kSettingsDescriptionStyle(context),
                ),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
        },
      );
    } else if (asyncMap.hasError) {
      body = Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Shortcuts could not be loaded: ${asyncMap.error}',
          style: TextStyle(color: context.chessColors.danger, fontSize: 12.5),
        ),
      );
    } else {
      body = Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: DesktopSpinner(
              strokeWidth: 2,
              color: context.chessColors.secondary,
            ),
          ),
        ),
      );
    }

    final toolbar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 460;
          final field = _FilterField(
            controller: controller,
            onChanged: (value) => query.value = value,
          );
          final toggle = SettingsSegmented(
            choices: [
              const SettingsChoice('All'),
              SettingsChoice(
                changed.isEmpty ? 'Changed' : 'Changed (${changed.length})',
                enabled: changed.isNotEmpty || changedOnly.value,
              ),
            ],
            selectedIndex: changedOnly.value ? 1 : 0,
            onSelect: (index) => changedOnly.value = index == 1,
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [field, const SizedBox(height: 8), toggle],
            );
          }
          return Row(
            children: [
              SizedBox(width: 260, child: field),
              const Spacer(),
              toggle,
            ],
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder:
              (context, constraints) => headerFor(constraints.maxWidth < 480),
        ),
        Container(
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(kSettingsGroupRadius),
            border: Border.all(color: context.chessColors.divider),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [toolbar, body, const SizedBox(height: 8)],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            'Click + to record a key. Click a key to remove it. Shortcuts are '
            'saved on this device.',
            style: TextStyle(color: context.chessColors.hint, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _FilterField extends StatelessWidget {
  const _FilterField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 15, color: context.chessColors.hint),
          const SizedBox(width: 8),
          Expanded(
            child: Shortcuts(
              // Esc clears instead of leaving the field. Every other chord
              // (global search included) still bubbles to the shell.
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.escape): _ClearIntent(),
              },
              child: Actions(
                actions: {
                  _ClearIntent: CallbackAction<_ClearIntent>(
                    onInvoke: (_) {
                      controller.clear();
                      onChanged('');
                      return null;
                    },
                  ),
                },
                child: TextField(
                  controller: controller,
                  onChanged: onChanged,
                  cursorColor: context.chessColors.accent,
                  cursorHeight: 15,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                  ),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'Filter by action or key',
                    hintStyle: TextStyle(
                      color: context.chessColors.tertiary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClearIntent extends Intent {
  const _ClearIntent();
}

class _GroupCaption extends StatelessWidget {
  const _GroupCaption(this.text, {this.first = false});
  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, first ? 10 : 18, 16, 6),
      decoration:
          first
              ? null
              : BoxDecoration(
                border: Border(
                  top: BorderSide(color: context.chessColors.divider),
                ),
              ),
      child: Text(
        text,
        style: TextStyle(
          color: context.chessColors.hint,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Global search is the shell's, and no action can take its keys. Shown at
/// the top so the reader knows before trying.
class _ReservedSearchRow extends StatelessWidget {
  const _ReservedSearchRow();

  @override
  Widget build(BuildContext context) {
    final mac = keyboardUsesMacModifiers;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Search',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Flexible(
            child: Opacity(
              opacity: 0.7,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 4,
                children: [
                  _Keycap(mac ? '⌘F' : 'Ctrl + F'),
                  _Keycap(mac ? '⇧⌘F' : 'Ctrl + Shift + F'),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Icon(
            Icons.lock_outline_rounded,
            size: 13,
            color: context.chessColors.tertiary,
          ),
          const SizedBox(width: 4),
          Text(
            'Reserved',
            style: TextStyle(color: context.chessColors.tertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _Keycap extends StatelessWidget {
  const _Keycap(this.label, {this.highlight = 0});
  final String label;
  final double highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 24),
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: Color.lerp(
          context.chessColors.hover,
          context.chessColors.danger.withValues(alpha: 0.16),
          highlight,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color:
              Color.lerp(
                context.chessColors.foreground.withValues(alpha: 0.10),
                context.chessColors.danger.withValues(alpha: 0.55),
                highlight,
              )!,
        ),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
          style: TextStyle(
            color: Color.lerp(
              context.chessColors.foreground,
              context.chessColors.danger,
              highlight,
            ),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _ShortcutRow extends ConsumerWidget {
  const _ShortcutRow({
    required this.action,
    required this.chords,
    required this.bindings,
    required this.changed,
  });

  final BoardActionKey action;
  final List<KeyChord> chords;
  final BoardShortcutMap bindings;
  final bool changed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(keyboardShortcutsProvider.notifier);
    Future<void> record() async {
      final chord = await _showChordRecorder(
        context,
        action: action,
        currentBindings: bindings,
      );
      if (chord == null) return;
      await notifier.addChord(action, chord);
    }

    return DesktopTooltip(
      message: action.description,
      hoverEnterDuration: const Duration(milliseconds: 700),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
          child: Row(
            children: [
              SizedBox(
                width: 10,
                child:
                    changed
                        ? Semantics(
                          label: 'Changed',
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: context.chessColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                        : null,
              ),
              Expanded(
                flex: 5,
                child: Text(
                  action.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (chords.isEmpty)
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 2),
                          child: Text(
                            'Not set',
                            style: TextStyle(
                              color: context.chessColors.hint,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      for (final chord in chords)
                        _ChordPill(
                          label: chord.label,
                          onRemove: () => notifier.removeChord(action, chord),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _GhostIcon(
                icon: Icons.add_rounded,
                tooltip: 'Add a key for ${action.label}',
                onPress: record,
              ),
              SizedBox(
                width: 28,
                child:
                    changed
                        ? _GhostIcon(
                          icon: Icons.restart_alt_rounded,
                          tooltip: 'Restore the default',
                          onPress: () => notifier.resetAction(action),
                        )
                        : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChordPill extends StatefulWidget {
  const _ChordPill({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  State<_ChordPill> createState() => _ChordPillState();
}

class _ChordPillState extends State<_ChordPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: 'Remove ${widget.label}',
      child: DesktopKeyboardAction(
        onPress: widget.onRemove,
        label: 'Remove ${widget.label}',
        focusRingRadius: 6,
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onRemove,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _hovered ? 1 : 0),
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                builder: (context, t, _) => _Keycap(widget.label, highlight: t),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GhostIcon extends StatefulWidget {
  const _GhostIcon({
    required this.icon,
    required this.tooltip,
    required this.onPress,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPress;

  @override
  State<_GhostIcon> createState() => _GhostIconState();
}

class _GhostIconState extends State<_GhostIcon> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: widget.tooltip,
      child: DesktopKeyboardAction(
        onPress: widget.onPress,
        label: widget.tooltip,
        focusRingRadius: 6,
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onPress,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color:
                      _hovered ? context.chessColors.hover : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  widget.icon,
                  size: 16,
                  color:
                      _hovered
                          ? context.chessColors.foreground
                          : context.chessColors.hint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal that captures the next keystroke and returns the recorded
/// [KeyChord], or `null` if the user cancels. Surfaces conflict warnings
/// inline so the user knows when their chord steals from another action.
Future<KeyChord?> _showChordRecorder(
  BuildContext context, {
  required BoardActionKey action,
  required BoardShortcutMap currentBindings,
}) {
  return showDesktopDialog<KeyChord>(
    context,
    builder:
        (ctx) => _ChordRecorderDialog(
          action: action,
          currentBindings: currentBindings,
        ),
  );
}

class _ChordRecorderDialog extends StatefulWidget {
  const _ChordRecorderDialog({
    required this.action,
    required this.currentBindings,
  });

  final BoardActionKey action;
  final BoardShortcutMap currentBindings;

  @override
  State<_ChordRecorderDialog> createState() => _ChordRecorderDialogState();
}

class _ChordRecorderDialogState extends State<_ChordRecorderDialog> {
  final FocusNode _focus = FocusNode();
  KeyChord? _captured;
  BoardActionKey? _conflictWith;

  /// A key pressed that opens global search, which nothing may take.
  KeyChord? _reservedSearch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    // Don't accept bare modifier keys — the chord would be empty.
    final key = event.logicalKey;
    if (_isModifier(key)) return KeyEventResult.ignored;

    // Esc cancels the recorder regardless of state.
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }

    final chord = recordedKeyChord(
      key,
      HardwareKeyboard.instance.logicalKeysPressed,
    );
    if (isReservedSearchChord(chord)) {
      setState(() {
        _captured = null;
        _conflictWith = null;
        _reservedSearch = chord;
      });
      return KeyEventResult.handled;
    }
    setState(() {
      _reservedSearch = null;
      _captured = chord;
      final existingAction = widget.currentBindings.actionForChord(chord);
      _conflictWith =
          (existingAction != null && existingAction != widget.action)
              ? existingAction
              : null;
    });
    return KeyEventResult.handled;
  }

  bool _isModifier(LogicalKeyboardKey key) => isShortcutModifierKey(key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Container(
          width: 380,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.chessColors.divider),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Record shortcut for ${widget.action.label}',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Press the keystroke you want to bind. Use Esc to cancel.',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.chessColors.hover,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        _captured == null
                            ? context.chessColors.divider
                            : context.chessColors.accent.withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  _captured?.label ?? 'Listening…',
                  style: TextStyle(
                    color:
                        _captured == null
                            ? context.chessColors.muted
                            : context.chessColors.foreground,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (_reservedSearch != null) ...[
                const SizedBox(height: 12),
                Text(
                  '${_reservedSearch!.label} opens search. Press another key.',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ],
              if (_conflictWith != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: context.chessColors.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: context.chessColors.warning.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 14,
                        color: context.chessColors.warning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Currently bound to "${_conflictWith!.label}". '
                          'Saving will leave both bindings in place — pick a '
                          'different chord if you want to keep them apart.',
                          style: TextStyle(
                            color: context.chessColors.warning,
                            fontSize: 11,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    onPress: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  DesktopDialogButton(
                    label: 'Save',
                    tone: DesktopDialogButtonTone.primary,
                    onPress:
                        _captured == null
                            ? null
                            : () => Navigator.of(context).pop(_captured),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
