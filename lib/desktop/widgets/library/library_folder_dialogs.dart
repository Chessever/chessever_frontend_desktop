import 'package:chessever/desktop/auth/web_account.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/theme/app_theme.dart';

/// Result returned by [showLibraryCreateFolderDialog].
class LibraryFolderDraft {
  const LibraryFolderDraft({
    required this.name,
    required this.kind,
    this.parentId,
  });

  final String name;
  final LibraryFolderCreateKind kind;
  final String? parentId;
}

enum LibraryFolderCreateKind { folder, database }

/// Forui-styled dialog to create a folder or database. Mirrors the mobile
/// `showCreateFolderDialog` but adapts the chrome to desktop: floating dialog,
/// FButton actions, no haptics, Esc to cancel, Enter to confirm.
///
/// [availableParents] lists writable root-level folders a database can be
/// nested into. When [lockedParent] is supplied the dialog creates the selected
/// kind directly under that parent.
Future<LibraryFolderDraft?> showLibraryCreateFolderDialog(
  BuildContext context, {
  required List<LibraryFolder> availableParents,
  LibraryFolder? lockedParent,
  LibraryFolderCreateKind kind = LibraryFolderCreateKind.folder,
  bool allowKindSelection = false,
  String? suggestedName,
}) async {
  if (needsWebAccount &&
      (!await requestVisitorGate(
            context,
            VisitorGateAction.createCloudFolder,
          ) ||
          !context.mounted)) {
    return null;
  }
  final isDatabase = kind == LibraryFolderCreateKind.database;
  return showGeneralDialog<LibraryFolderDraft>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'New folder',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder:
        (ctx, _, _) => _LibraryFolderDialog(
          availableParents: availableParents,
          lockedParent: lockedParent,
          kind: kind,
          allowKindSelection: allowKindSelection,
          title:
              allowKindSelection
                  ? (lockedParent == null
                      ? 'New library item'
                      : 'New item in "${lockedParent.name}"')
                  : lockedParent != null
                  ? '${isDatabase ? 'New database' : 'New folder'} in "${lockedParent.name}"'
                  : (isDatabase ? 'New database' : 'New folder'),
          confirmLabel: 'Create',
          initialName: suggestedName,
        ),
    transitionBuilder:
        (ctx, anim, _, child) => _dialogEntrance(anim, child, rise: 0.02),
  );
}

/// Forui-styled rename dialog. Returns the new (trimmed) name or null when
/// the user cancels / submits an unchanged value.
Future<String?> showLibraryRenameFolderDialog(
  BuildContext context, {
  required LibraryFolder folder,
}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Rename folder',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder:
        (ctx, _, _) => _LibraryFolderDialog(
          availableParents: const [],
          lockedParent: null,
          kind: LibraryFolderCreateKind.folder,
          allowKindSelection: false,
          title: 'Rename "${folder.name}"',
          confirmLabel: 'Save',
          initialName: folder.name,
          isRename: true,
        ),
    transitionBuilder:
        (ctx, anim, _, child) => _dialogEntrance(anim, child, rise: 0.02),
  );
}

/// Confirmation dialog for deleting a folder. Returns `true` on confirm.
/// Every nested folder/database and game inside is hard-deleted. The copy below
/// must communicate that.
Future<bool> showLibraryDeleteFolderConfirmation(
  BuildContext context, {
  required LibraryFolder folder,
}) async {
  final confirmed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Delete folder',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder:
        (ctx, _, _) => FTheme(
          data: ctx.chessColors.forui,
          child: Center(
            child: Container(
              width: 420,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                color: ctx.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ctx.chessColors.divider),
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
                  Row(
                    children: [
                      Icon(
                        Icons.delete_forever_outlined,
                        color: ctx.chessColors.destructive,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Delete "${folder.name}"?',
                          style: TextStyle(
                            color: ctx.chessColors.foreground,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'This permanently deletes the folder, all subfolders, '
                    'databases, and every game inside them. This cannot be '
                    'undone.',
                    style: TextStyle(
                      color: ctx.chessColors.secondary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      DesktopDialogButton(
                        label: 'Cancel',
                        onPress: () => Navigator.of(ctx).pop(false),
                      ),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        label: 'Delete',
                        tone: DesktopDialogButtonTone.danger,
                        onPress: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
  );
  return confirmed == true;
}

class _LibraryFolderDialog extends StatefulWidget {
  const _LibraryFolderDialog({
    required this.availableParents,
    required this.lockedParent,
    required this.kind,
    required this.allowKindSelection,
    required this.title,
    required this.confirmLabel,
    this.initialName,
    this.isRename = false,
  });

  final List<LibraryFolder> availableParents;
  final LibraryFolder? lockedParent;
  final LibraryFolderCreateKind kind;
  final bool allowKindSelection;
  final String title;
  final String confirmLabel;
  final String? initialName;
  final bool isRename;

  @override
  State<_LibraryFolderDialog> createState() => _LibraryFolderDialogState();
}

class _LibraryFolderDialogState extends State<_LibraryFolderDialog> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late LibraryFolderCreateKind _kind;
  String? _selectedParentId;
  bool _attemptedSubmit = false;
  bool _didSubmit = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName ?? '');
    _focusNode = FocusNode();
    _kind = widget.kind;
    if (widget.lockedParent != null) {
      _selectedParentId = widget.lockedParent!.id;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _controller.selection = TextSelection.fromPosition(
        TextPosition(offset: _controller.text.length),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_didSubmit) return;
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _attemptedSubmit = true);
      return;
    }
    if (widget.isRename) {
      if (name == widget.initialName?.trim()) {
        _didSubmit = true;
        Navigator.of(context).pop();
        return;
      }
      _didSubmit = true;
      Navigator.of(context).pop(name);
      return;
    }
    final parentId =
        widget.lockedParent?.id ??
        (_kind == LibraryFolderCreateKind.database
            ? _selectedParentId ??
                (widget.availableParents.isEmpty
                    ? null
                    : widget.availableParents.first.id)
            : null);
    if (_kind == LibraryFolderCreateKind.database && parentId == null) {
      setState(() => _attemptedSubmit = true);
      return;
    }
    _didSubmit = true;
    Navigator.of(
      context,
    ).pop(LibraryFolderDraft(name: name, kind: _kind, parentId: parentId));
  }

  void _cancel() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final canShowParentSelector =
        !widget.isRename &&
        widget.lockedParent == null &&
        _kind == LibraryFolderCreateKind.database;
    final canShowKindSelector = !widget.isRename && widget.allowKindSelection;

    return FTheme(
      data: context.chessColors.forui,
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            width: 460,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.chessColors.divider),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Focus(
              autofocus: true,
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.escape) {
                  _cancel();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.isRename
                            ? Icons.edit_outlined
                            : (_kind == LibraryFolderCreateKind.database
                                ? Icons.storage_rounded
                                : Icons.create_new_folder_outlined),
                        size: 18,
                        color: context.chessColors.accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (canShowKindSelector) ...[
                    _TypeSelector(
                      kind: _kind,
                      onChanged:
                          (kind) => setState(() {
                            _kind = kind;
                            if (kind == LibraryFolderCreateKind.database &&
                                _selectedParentId == null &&
                                widget.availableParents.isNotEmpty) {
                              _selectedParentId =
                                  widget.availableParents.first.id;
                            }
                          }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (canShowParentSelector) ...[
                    if (widget.availableParents.isEmpty)
                      Text(
                        'No folders yet. Create a folder first to nest a '
                        'database under it.',
                        style: TextStyle(
                          color: context.chessColors.destructive,
                          fontSize: 12,
                        ),
                      )
                    else
                      _ParentSelector(
                        parents: widget.availableParents,
                        selectedId:
                            _selectedParentId ??
                            (widget.availableParents.isEmpty
                                ? null
                                : widget.availableParents.first.id),
                        onChanged:
                            (id) => setState(() => _selectedParentId = id),
                      ),
                    const SizedBox(height: 12),
                  ],
                  _NameField(
                    controller: _controller,
                    focusNode: _focusNode,
                    hasError:
                        _attemptedSubmit && _controller.text.trim().isEmpty,
                    onSubmitted: (_) => _confirm(),
                    onChanged: (_) {
                      if (_attemptedSubmit) setState(() {});
                    },
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      DesktopDialogButton(label: 'Cancel', onPress: _cancel),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        label: widget.confirmLabel,
                        tone: DesktopDialogButtonTone.primary,
                        onPress: _confirm,
                      ),
                    ],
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

class _TypeSelector extends StatelessWidget {
  const _TypeSelector({required this.kind, required this.onChanged});

  final LibraryFolderCreateKind kind;
  final ValueChanged<LibraryFolderCreateKind> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: _segment(
              context,
              'Folder',
              kind == LibraryFolderCreateKind.folder,
              () => onChanged(LibraryFolderCreateKind.folder),
            ),
          ),
          Expanded(
            child: _segment(
              context,
              'Database',
              kind == LibraryFolderCreateKind.database,
              () => onChanged(LibraryFolderCreateKind.database),
            ),
          ),
        ],
      ),
    );
  }

  Widget _segment(
    BuildContext context,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? context.chessColors.panel : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border:
              selected ? Border.all(color: context.chessColors.divider) : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color:
                selected
                    ? context.chessColors.foreground
                    : context.chessColors.secondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ParentSelector extends StatelessWidget {
  const _ParentSelector({
    required this.parents,
    required this.selectedId,
    required this.onChanged,
  });

  final List<LibraryFolder> parents;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Parent folder',
          style: TextStyle(
            color: context.chessColors.muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 6),
        FTheme(
          data: context.chessColors.forui,
          child: FSelect<String>.rich(
            key: ValueKey(selectedId),
            initialValue: selectedId,
            format: (value) => _parentName(value),
            onChange: onChanged,
            children: [
              for (final parent in parents)
                FSelectItem<String>(
                  title: Text(parent.name, overflow: TextOverflow.ellipsis),
                  value: parent.id,
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _parentName(String id) {
    for (final parent in parents) {
      if (parent.id == id) return parent.name;
    }
    return '';
  }
}

class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    required this.focusNode,
    required this.hasError,
    required this.onSubmitted,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasError;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Name',
          style: TextStyle(
            color: context.chessColors.muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: context.chessColors.hover,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color:
                  hasError
                      ? context.chessColors.destructive
                      : context.chessColors.divider,
            ),
          ),
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            maxLength: 60,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 13,
            ),
            cursorColor: context.chessColors.accent,
            decoration: InputDecoration(
              hintText: 'e.g. Caro-Kann prep',
              hintStyle: TextStyle(
                color: context.chessColors.muted,
                fontSize: 13,
              ),
              border: InputBorder.none,
              isCollapsed: true,
              counterText: '',
              contentPadding: EdgeInsets.symmetric(vertical: 10),
            ),
            onChanged: onChanged,
            onSubmitted: onSubmitted,
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Text(
            'Name cannot be empty.',
            style: TextStyle(
              color: context.chessColors.destructive,
              fontSize: 11,
            ),
          ),
        ],
      ],
    );
  }
}

/// Dialog entrance: a fade plus a short rise of [rise] x the route height
/// (the same distance the old `SlideTransition` covered). The rise goes
/// through [MotionTranslate], so the slow sub-pixel tail of the ease glides
/// instead of stepping the dialog's text a pixel at a time; once settled the
/// dialog paints as crisp vectors with no filter layer.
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
