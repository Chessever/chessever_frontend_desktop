/// The Contents editor for a publisher's book (partner's sections tree):
/// parts holding chapters, each with a label, number, title and
/// introduction. Every save sends the whole tree
/// (`PUT /api/superadmin/collections/:id/sections`); a deleted section's
/// games fall to Unsorted and its chapters rise to the top level.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/theme/app_theme.dart';

TextStyle _noteStyle(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 12, height: 1.5);
TextStyle _labelStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 13,
  fontWeight: FontWeight.w600,
);

class _SectionRow {
  _SectionRow({
    required this.key,
    required this.isPart,
    required String label,
    this.id,
    this.parentKey,
    this.gameCount = 0,
    String number = '',
    String title = '',
    String intro = '',
  }) : number = TextEditingController(text: number),
       title = TextEditingController(text: title),
       intro = TextEditingController(text: intro) {
    this.label = TextEditingController(text: label);
  }

  /// The existing section id, or a `new-...` client key for one just added.
  final String key;
  final String? id;
  final bool isPart;
  late final TextEditingController label;
  final TextEditingController number;
  final TextEditingController title;
  final TextEditingController intro;
  String? parentKey;
  final int gameCount;

  bool get isNew => id == null;

  void dispose() {
    label.dispose();
    number.dispose();
    title.dispose();
    intro.dispose();
  }
}

/// Edits one book's section tree. The parent reloads the book after
/// [onSave]; give this widget a key that changes then (the book's content
/// version) so the rows are rebuilt from the server's tree.
class CollectionSectionsEditor extends StatefulWidget {
  const CollectionSectionsEditor({
    super.key,
    required this.sections,
    required this.unsortedCount,
    required this.enabled,
    required this.onSave,
  });

  final List<CollectionSection> sections;
  final int unsortedCount;
  final bool enabled;

  /// Sends the whole tree; throws the publisher's words on refusal.
  final Future<void> Function(
    List<Map<String, Object?>> sections,
    List<String> deleteIds,
  )
  onSave;

  @override
  State<CollectionSectionsEditor> createState() =>
      _CollectionSectionsEditorState();
}

class _CollectionSectionsEditorState extends State<CollectionSectionsEditor> {
  final List<_SectionRow> _rows = [];
  final List<String> _deleteIds = [];
  final Set<String> _editing = {};
  bool _saving = false;
  String? _error;
  int _counter = 0;

  @override
  void initState() {
    super.initState();
    for (final section in widget.sections) {
      _rows.add(_rowOf(section, parentKey: null));
      for (final child in section.children) {
        _rows.add(_rowOf(child, parentKey: section.id));
      }
    }
  }

  _SectionRow _rowOf(CollectionSection section, {required String? parentKey}) =>
      _SectionRow(
        key: section.id,
        id: section.id,
        isPart: section.kind == CollectionSectionKind.part,
        label: section.label,
        parentKey: parentKey,
        gameCount: section.gameCount,
        number: section.number ?? '',
        title: section.title ?? '',
        intro: section.intro ?? '',
      );

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  bool get _busy => _saving || !widget.enabled;

  void _add({required bool isPart}) {
    if (_busy) return;
    setState(() {
      final key = 'new-${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
      _rows.add(
        _SectionRow(
          key: key,
          isPart: isPart,
          label: isPart ? 'Part' : 'Chapter',
        ),
      );
      _editing.add(key);
    });
  }

  void _delete(_SectionRow row) {
    if (_busy) return;
    setState(() {
      _rows.remove(row);
      _editing.remove(row.key);
      if (row.isPart) {
        // Its chapters rise to the top level, as the server holds them.
        for (final child in _rows) {
          if (child.parentKey == row.key) child.parentKey = null;
        }
      }
      if (row.id != null) _deleteIds.add(row.id!);
    });
    row.dispose();
  }

  List<_SectionRow> _siblingsOf(_SectionRow row) => [
    for (final candidate in _rows)
      if (candidate.parentKey == row.parentKey) candidate,
  ];

  void _move(_SectionRow row, int delta) {
    if (_busy) return;
    final siblings = _siblingsOf(row);
    final at = siblings.indexOf(row);
    final to = at + delta;
    if (at < 0 || to < 0 || to >= siblings.length) return;
    setState(() {
      final other = siblings[to];
      final rowAt = _rows.indexOf(row);
      final otherAt = _rows.indexOf(other);
      _rows[rowAt] = other;
      _rows[otherAt] = row;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    for (final row in _rows) {
      if (row.label.text.trim().isEmpty) {
        setState(() => _error = 'Every section needs a label.');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    String? textOf(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    final sections = <Map<String, Object?>>[];
    final siblingIndex = <String?, int>{};
    for (final row in _rows) {
      final parent = row.parentKey;
      final order = siblingIndex[parent] ?? 0;
      siblingIndex[parent] = order + 1;
      final parentRow =
          parent == null
              ? null
              : _rows.where((r) => r.key == parent).firstOrNull;
      sections.add({
        if (row.id != null) 'id': row.id,
        if (row.isNew) 'clientKey': row.key,
        if (!row.isPart && parentRow != null && parentRow.id != null)
          'parentId': parentRow.id,
        if (!row.isPart && parentRow != null && parentRow.isNew)
          'parentClientKey': parentRow.key,
        'kind': row.isPart ? 'part' : 'chapter',
        'label': row.label.text.trim(),
        if (textOf(row.number) case final number?) 'number': number,
        if (textOf(row.title) case final title?) 'title': title,
        if (textOf(row.intro) case final intro?) 'intro': intro,
        'orderIndex': order,
      });
    }
    try {
      await widget.onSave(sections, _deleteIds);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editing.clear();
        _deleteIds.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final row in _rows)
        if (row.isPart) row,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            DesktopToolbarPillButton(
              label: 'Add part',
              icon: Icons.add_rounded,
              height: 30,
              onPress: _busy ? null : () => _add(isPart: true),
            ),
            DesktopToolbarPillButton(
              label: 'Add chapter',
              icon: Icons.add_rounded,
              height: 30,
              onPress: _busy ? null : () => _add(isPart: false),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Parts hold chapters. A section deleted here leaves its games '
          'in Unsorted. Saving the contents sends a published collection '
          'back to review.',
          style: _noteStyle(context),
        ),
        const SizedBox(height: 12),
        if (_rows.isEmpty)
          Text(
            'No sections yet. Import a PGN, or add a part or a chapter.',
            style: _noteStyle(context),
          )
        else
          for (final row in _rows) _row(row, parts),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Text(
                'Unsorted · ${widget.unsortedCount} '
                '${widget.unsortedCount == 1 ? 'game' : 'games'}',
                style: _noteStyle(context),
              ),
              const Spacer(),
              DesktopToolbarPillButton(
                label: _saving ? 'Saving…' : 'Save contents',
                icon: Icons.check_rounded,
                height: 30,
                tone: DesktopToolbarPillTone.primary,
                onPress: _busy ? null : _save,
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(
              color: context.chessColors.error,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(_SectionRow row, List<_SectionRow> parts) {
    final siblings = _siblingsOf(row);
    final position = siblings.indexOf(row);
    final editing = _editing.contains(row.key);
    final indent = !row.isPart && row.parentKey != null ? 28.0 : 0.0;
    return Padding(
      padding: EdgeInsets.only(left: indent, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            '${row.isPart ? 'Part' : 'Chapter'} · '
                            '${row.label.text.trim().isEmpty ? '…' : row.label.text.trim()}',
                        style: _labelStyle(context),
                      ),
                      if (row.title.text.trim().isNotEmpty &&
                          row.title.text.trim() != row.label.text.trim()) ...[
                        const TextSpan(text: '  '),
                        TextSpan(
                          text: row.title.text.trim(),
                          style: _noteStyle(context),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('${row.gameCount} games', style: _noteStyle(context)),
              const SizedBox(width: 6),
              DesktopTooltip(
                message: 'Move up',
                child: DesktopHeaderIconButton(
                  icon: Icons.arrow_upward_rounded,
                  tooltip: 'Move up',
                  onPress:
                      _busy || position <= 0 ? () {} : () => _move(row, -1),
                ),
              ),
              DesktopTooltip(
                message: 'Move down',
                child: DesktopHeaderIconButton(
                  icon: Icons.arrow_downward_rounded,
                  tooltip: 'Move down',
                  onPress:
                      _busy || position < 0 || position >= siblings.length - 1
                          ? () {}
                          : () => _move(row, 1),
                ),
              ),
              DesktopTooltip(
                message: editing ? 'Close' : 'Edit',
                child: DesktopHeaderIconButton(
                  icon: editing ? Icons.close_rounded : Icons.edit_outlined,
                  tooltip: editing ? 'Close' : 'Edit',
                  onPress:
                      _busy
                          ? () {}
                          : () => setState(() {
                            if (editing) {
                              _editing.remove(row.key);
                            } else {
                              _editing.add(row.key);
                            }
                          }),
                ),
              ),
              DesktopTooltip(
                message: 'Delete section',
                child: DesktopHeaderIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Delete section',
                  onPress: _busy ? () {} : () => _delete(row),
                ),
              ),
            ],
          ),
          if (editing) _editForm(row, parts),
        ],
      ),
    );
  }

  Widget _editForm(_SectionRow row, List<_SectionRow> parts) {
    final canNest = !row.isPart && parts.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field('Label', row.label, limit: 200),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _field('Number', row.number, limit: 40)),
              const SizedBox(width: 12),
              Expanded(child: _field('Title', row.title, limit: 300)),
            ],
          ),
          if (canNest) ...[
            const SizedBox(height: 10),
            Text('In part', style: _labelStyle(context)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _parentChoice(row, null, 'No part'),
                for (final part in parts)
                  if (part.key != row.key)
                    _parentChoice(
                      row,
                      part.key,
                      part.label.text.trim().isEmpty
                          ? 'Part'
                          : part.label.text.trim(),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          _field(
            'Introduction',
            row.intro,
            help: 'Shown before the section’s games.',
            lines: 3,
            limit: 20000,
          ),
        ],
      ),
    );
  }

  Widget _parentChoice(_SectionRow row, String? parentKey, String label) {
    final selected = row.parentKey == parentKey;
    return DesktopToolbarPillButton(
      label: label,
      icon: selected ? Icons.check_rounded : Icons.circle_outlined,
      height: 28,
      tone:
          selected
              ? DesktopToolbarPillTone.primary
              : DesktopToolbarPillTone.neutral,
      onPress: _busy ? null : () => setState(() => row.parentKey = parentKey),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? help,
    int lines = 1,
    required int limit,
  }) {
    return FTextFormField(
      controller: controller,
      enabled: !_busy,
      label: Text(label),
      description: help == null ? null : Text(help, style: _noteStyle(context)),
      maxLines: lines,
      minLines: lines,
      maxLength: limit,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      counterBuilder: (_, current, max, focused) => const SizedBox.shrink(),
      onChange: (_) => setState(() {}),
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
