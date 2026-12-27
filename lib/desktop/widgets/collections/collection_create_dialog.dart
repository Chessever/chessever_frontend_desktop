/// Creating a collection from Collections (partner's "New collection"
/// form): title, subtitle, author and about make an empty draft book;
/// games, cover, pricing and copy rules are set in the editor it opens.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/theme/app_theme.dart';

Future<String?> showCreateCollectionDialog(BuildContext context) =>
    showGeneralDialog<String>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'New collection',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder:
          (dialogContext, _, _) => FTheme(
            data: dialogContext.chessColors.forui,
            child: const _CreateCollectionDialog(),
          ),
    );

class _CreateCollectionDialog extends ConsumerStatefulWidget {
  const _CreateCollectionDialog();

  @override
  ConsumerState<_CreateCollectionDialog> createState() =>
      _CreateCollectionDialogState();
}

class _CreateCollectionDialogState
    extends ConsumerState<_CreateCollectionDialog> {
  final _title = TextEditingController();
  final _subtitle = TextEditingController();
  final _author = TextEditingController();
  final _about = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefillAuthor();
  }

  Future<void> _prefillAuthor() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final remembered = prefs.getString('library_book.last_author') ?? '';
      if (mounted && remembered.isNotEmpty && _author.text.isEmpty) {
        _author.value = TextEditingValue(
          text: remembered,
          selection: TextSelection.collapsed(offset: remembered.length),
        );
      }
    } catch (_) {
      // A missing preference only means no pre-fill.
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _author.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    final title = _title.text.trim();
    final author = _author.text.trim();
    final about = _about.text.trim();
    final problem =
        title.length < 3
            ? 'Enter a collection title.'
            : author.isEmpty
            ? 'Credit the author by name.'
            : about.isEmpty
            ? 'Describe this collection.'
            : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bookId = await ref
          .read(collectionPublisherProvider)
          .createBook(
            title: title,
            subtitle: _subtitle.text.trim(),
            author: author,
            about: about,
          );
      if (!mounted) return;
      Navigator.of(context).pop(bookId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            e is CollectionPublisherException
                ? e.message
                : "Couldn't create this collection. Retry when connected.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return PopScope(
      canPop: !_busy,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_busy) Navigator.of(context).maybePop();
          },
        },
        child: Focus(
          autofocus: true,
          child: FDialog.raw(
            semanticsLabel: 'New collection',
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: size.height - 48,
            ),
            builder:
                (context, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(28, 22, 28, 4),
                      child: Text(
                        'New collection',
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(28, 0, 28, 8),
                      child: Text(
                        'An empty draft. Add games, a cover, pricing and '
                        'copy rules in the editor, then submit it for '
                        'ChessEver approval.',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ),
                    Flexible(
                      child: DesktopScrollHost(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _field(
                                'Title',
                                _title,
                                hint: 'e.g. Carlsen’s Best Endgames',
                                limit: 300,
                              ),
                              _field(
                                'Subtitle',
                                _subtitle,
                                hint: 'e.g. 40 annotated wins, 2013–2023',
                                limit: 300,
                                optional: true,
                              ),
                              _field(
                                'Author',
                                _author,
                                hint: 'e.g. Magnus Carlsen',
                                limit: 80,
                              ),
                              _field(
                                'About',
                                _about,
                                hint:
                                    'What’s inside, who it’s for, and what readers will take away.',
                                limit: 20000,
                                lines: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 0, 28, 4),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: context.chessColors.error,
                            fontSize: 13,
                            height: 18 / 13,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 10, 28, 20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          DesktopDialogButton(
                            label: 'Cancel',
                            tone: DesktopDialogButtonTone.ghost,
                            onPress:
                                _busy
                                    ? null
                                    : () => Navigator.of(context).pop(),
                          ),
                          const SizedBox(width: 8),
                          DesktopDialogButton(
                            label: _busy ? 'Creating…' : 'Create collection',
                            tone: DesktopDialogButtonTone.primary,
                            onPress: _busy ? null : _create,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    required String hint,
    required int limit,
    int lines = 1,
    bool optional = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FTextFormField(
        controller: controller,
        enabled: !_busy,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (optional) ...[
              const SizedBox(width: 6),
              Text(
                'Optional',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
        hint: hint,
        maxLines: lines,
        minLines: lines,
        maxLength: limit,
        maxLengthEnforcement: MaxLengthEnforcement.enforced,
        counterBuilder: (_, current, max, focused) => const SizedBox.shrink(),
      ),
    );
  }
}
