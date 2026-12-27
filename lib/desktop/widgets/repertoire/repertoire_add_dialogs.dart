import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/repertoire/desktop_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';

/// What the reader typed into the position dialog, read either way.
({String? fen, List<String> moves, String? error}) readRepertoirePositionInput(
  String raw,
) {
  final text = raw.trim();
  if (text.isEmpty) return (fen: null, moves: const [], error: null);
  // A FEN has its eight ranks separated by slashes.
  if (text.split(' ').first.split('/').length == 8) {
    try {
      final fen = Chess.fromSetup(Setup.parseFen(text)).fen;
      return (fen: fen, moves: const [], error: null);
    } catch (_) {
      return (
        fen: null,
        moves: const [],
        error: 'That FEN is not a legal position.',
      );
    }
  }
  final tokens = [
    for (final token in text.split(RegExp(r'\s+')))
      if (token.replaceAll(RegExp(r'^\d+\.+'), '') case final san
          when san.isNotEmpty && !RegExp(r'^\d+\.*$').hasMatch(san))
        san,
  ];
  final end = repertoireLineEnd(tokens);
  if (end == null) {
    return (
      fen: null,
      moves: const [],
      error: 'Those moves do not play from the start position.',
    );
  }
  return (fen: end.fen, moves: tokens, error: null);
}

/// A board's position, ready to save under the last named opening on its way.
RepertoirePosition? boardRepertoirePosition(String fen, List<String> moves) {
  final opening = (PhoneRepertoireLine()..load(moves, fen: fen)).label;
  return RepertoirePosition.fromJson({
    'fen': fen,
    'moves': moves,
    'title': opening?.hierarchyLabel ?? 'Saved position',
  });
}

/// Names a position from an existing game, which stays fixed. Resolves to the
/// position to save. Repertoire's own Add Position is
/// `showRepertoireNotationDialog`.
Future<RepertoirePosition?> showRepertoirePositionDialog(
  BuildContext context, {
  required String fen,
  List<String> moves = const [],
}) {
  final compact = isCompactWebLayout(context);
  return showDesktopDialog<RepertoirePosition>(
    context,
    builder: (_) => _PositionDialog(compact: compact, fen: fen, moves: moves),
  );
}

class _PositionDialog extends HookWidget {
  const _PositionDialog({
    required this.compact,
    required this.fen,
    required this.moves,
  });

  final bool compact;
  final String fen;
  final List<String> moves;

  @override
  Widget build(BuildContext context) {
    final line = useMemoized(
      () => PhoneRepertoireLine()..load(moves, fen: fen),
    );
    final title = useTextEditingController();
    final opening = line.label;
    final label = opening?.hierarchyLabel;

    void save() {
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final name = title.text.trim();
      final result = RepertoirePosition.fromJson({
        'fen': fen,
        'moves': moves,
        'title': name.isEmpty ? label ?? 'Saved position' : name,
      });
      if (result != null) Navigator.of(context).pop(result);
    }

    if (!compact) {
      final after = repertoireAfterLine(line.moves);
      final details = [
        if (opening != null) opening.codeLabel,
        if (after != null) after,
      ].join(' · ');
      final fields = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label ?? 'Custom position',
            style: RepertoireType.heading(context),
          ),
          const SizedBox(height: 6),
          Text(
            details.isNotEmpty
                ? details
                : 'Games that reach this position will appear in your repertoire.',
            style: RepertoireType.note(context),
          ),
          const SizedBox(height: 18),
          Text('Position name', style: RepertoireType.body(context)),
          const SizedBox(height: 8),
          RepertoireField(
            key: const ValueKey('repertoire-position-title'),
            controller: title,
            autofocus: true,
            hint: label ?? 'Optional',
            onSubmitted: (_) => save(),
          ),
        ],
      );
      return RepertoireDialogFrame(
        width: 660,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save position to Repertoire',
              style: RepertoireType.title(context),
            ),
            const SizedBox(height: 18),
            Flexible(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final stacked = bounds.maxWidth < 560;
                  final available =
                      stacked ? bounds.maxWidth : bounds.maxWidth - 294;
                  final size = math.min(
                    math.min(available, 256.0),
                    math.max(
                      232.0,
                      bounds.maxHeight - DesktopRepertoireEditor.controlsHeight,
                    ),
                  );
                  final editor = DesktopRepertoireEditor(
                    line: line,
                    size: size,
                    fixed: true,
                    onChanged: () {},
                  );
                  return SingleChildScrollView(
                    child:
                        stacked
                            ? Column(
                              children: [
                                editor,
                                const SizedBox(height: 16),
                                fields,
                              ],
                            )
                            : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                editor,
                                const SizedBox(width: 24),
                                Expanded(child: fields),
                              ],
                            ),
                  );
                },
              ),
            ),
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
                  key: const ValueKey('repertoire-save-position'),
                  label: 'Save position',
                  tone: DesktopDialogButtonTone.primary,
                  onPress: save,
                ),
              ],
            ),
          ],
        ),
      );
    }

    return PhoneRepertoireEditor(
      title: 'Add Position',
      saveLabel: 'Add Position',
      saveKey: 'repertoire-save-position',
      line: line,
      fixed: true,
      position: true,
      onSave: save,
      onChanged: () {},
      note: Text(
        'Games that reach it show up, live ones too.',
        textAlign: TextAlign.center,
        style: RepertoireType.note(context),
      ),
      children: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (label != null) ...[
                  Text(label, style: RepertoireType.heading(context)),
                  const SizedBox(height: 8),
                ],
                RepertoireField(
                  key: const ValueKey('repertoire-position-title'),
                  controller: title,
                  hint: 'Position name (optional)',
                  onSubmitted: (_) => save(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The key a saved position is known by, for a FEN from anywhere.
String repertoireKeyOfFen(String fen) {
  try {
    return repertoirePositionKey(Chess.fromSetup(Setup.parseFen(fen)).fen);
  } catch (_) {
    return repertoirePositionKey(fen);
  }
}
