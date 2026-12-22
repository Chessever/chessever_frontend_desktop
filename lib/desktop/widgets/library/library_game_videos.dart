import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:forui/forui.dart';
import '../desktop_dialog_button.dart';
import '../desktop_linear_progress.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'youtube_video_fields.dart';

/// Edits publication metadata only; a private source game is never rewritten.
class LibraryGameVideos extends ConsumerStatefulWidget {
  const LibraryGameVideos({
    super.key,
    required this.folderId,
    required this.value,
    required this.onChanged,
    this.languages = const {},
    required this.onLanguagesChanged,
    this.enabled = true,
  });
  final String folderId;
  final Map<String, String> value;
  final Map<String, String> languages;
  final ValueChanged<Map<String, String>> onLanguagesChanged;
  final ValueChanged<Map<String, String>> onChanged;
  final bool enabled;
  @override
  ConsumerState<LibraryGameVideos> createState() => _LibraryGameVideosState();
}

class _LibraryGameVideosState extends ConsumerState<LibraryGameVideos> {
  Future<List<({String id, String title})>>? _games;
  String? _editing;
  final _opened = <String>{};
  final _languages = <String, TextEditingController>{};
  @override
  void didUpdateWidget(covariant LibraryGameVideos oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A save can change a language from outside (a removed video loses its
    // own). What the reader is typing already matches and is left alone.
    for (final MapEntry(key: game, value: controller) in _languages.entries) {
      final language = widget.languages[game] ?? '';
      if (language != (oldWidget.languages[game] ?? '') &&
          language != controller.text.trim()) {
        // The field may rebuild its form, which is building now.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) controller.text = language;
        });
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _languages.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int _limit = 20;
  void _load() => setState(
    () =>
        _games = ref
            .read(libraryRepositoryProvider)
            .getPublicationGameLabels(widget.folderId),
  );
  Widget _button(String label, VoidCallback onPress) => Align(
    alignment: Alignment.centerLeft,
    child: FButton(
      style: desktopDialogButtonStyle(
        context,
        tone: DesktopDialogButtonTone.ghost,
      ),
      onPress: widget.enabled ? onPress : null,
      child: Expanded(child: Text(label)),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _button('Game videos (optional)', _load),
      if (_games != null)
        FutureBuilder<List<({String id, String title})>>(
          future: _games,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Could not load the games. Your saved links are kept.',
                  ),
                  _button('Retry', _load),
                ],
              );
            }
            if (!snapshot.hasData) return const DesktopLinearProgress();
            final games = snapshot.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (games.isEmpty)
                  const Text('Add a game to this folder to attach a video.'),
                for (final game in games.take(_limit))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _button(
                          '${game.title}${widget.value.containsKey(game.id) ? ' · Video attached' : ''}',
                          () => setState(() {
                            _opened.add(game.id);
                            _editing = _editing == game.id ? null : game.id;
                          }),
                        ),
                        // Preserve fields while another game is edited, including invalid drafts.
                        if (_opened.contains(game.id))
                          Offstage(
                            offstage: _editing != game.id,
                            child: Column(
                              children: [
                                FTextFormField(
                                  key: ValueKey('language-${game.id}'),
                                  controller: _languages.putIfAbsent(
                                    game.id,
                                    () => TextEditingController(
                                      text: widget.languages[game.id] ?? '',
                                    ),
                                  ),
                                  enabled: widget.enabled,
                                  label: const Text(
                                    'Spoken language (optional)',
                                  ),
                                  validator:
                                      (v) =>
                                          v == null ||
                                                  v.isEmpty ||
                                                  RegExp(
                                                    r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$',
                                                  ).hasMatch(v.trim())
                                              ? null
                                              : 'Use a language code such as en.',
                                  onChange: (v) {
                                    if (v.trim() ==
                                        (widget.languages[game.id] ?? '')) {
                                      return;
                                    }
                                    final next = Map<String, String>.of(
                                      widget.languages,
                                    );
                                    if (v.trim().isEmpty) {
                                      next.remove(game.id);
                                    } else {
                                      next[game.id] = v.trim();
                                    }
                                    widget.onLanguagesChanged(next);
                                  },
                                ),
                                YoutubeVideoFields(
                                  key: ValueKey(game.id),
                                  value: widget.value[game.id] ?? '',
                                  enabled: widget.enabled,
                                  onChanged: (url) {
                                    final next = Map<String, String>.of(
                                      widget.value,
                                    );
                                    if (url.isEmpty) {
                                      next.remove(game.id);
                                    } else {
                                      next[game.id] = url;
                                    }
                                    widget.onChanged(next);
                                  },
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                if (games.length > _limit)
                  _button(
                    'Show more games',
                    () => setState(() => _limit += 20),
                  ),
              ],
            );
          },
        ),
      const SizedBox(height: 16),
    ],
  );
}
