/// Importing a PGN file into a publisher's book (partner's Contents
/// importer): choose a file, read the plan first (nothing is written),
/// then apply it, slice by slice, exactly as checked.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/theme/app_theme.dart';

TextStyle _noteStyle(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 12, height: 1.5);
TextStyle _headingStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 15,
  fontWeight: FontWeight.w600,
);

/// Imports games into one book. [onImported] reloads the book in the
/// editor after a successful apply.
class CollectionBookImport extends ConsumerStatefulWidget {
  const CollectionBookImport({
    super.key,
    required this.bookId,
    required this.gameCount,
    required this.enabled,
    required this.onImported,
  });

  final String bookId;
  final int gameCount;
  final bool enabled;
  final Future<void> Function() onImported;

  @override
  ConsumerState<CollectionBookImport> createState() =>
      _CollectionBookImportState();
}

class _CollectionBookImportState extends ConsumerState<CollectionBookImport> {
  CollectionImportUpload? _upload;
  CollectionImportPlan? _preview;
  String _onExisting = 'update';
  String? _busyLabel;
  String? _error;
  String? _notice;
  bool _open = false;

  bool get _busy => _busyLabel != null || !widget.enabled;

  /// The server analyses one import at a time; a busy answer is retried
  /// quietly rather than shown as a failure (partner does the same).
  Future<T> _withBusyRetry<T>(Future<T> Function() run) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await run();
      } on CollectionPublisherException catch (e) {
        if (e.code != 'analysis_busy' || attempt >= 2) rethrow;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
  }

  String get _errorWords => _error ?? '';

  Future<void> _choose() async {
    if (_busy) return;
    setState(() {
      _error = null;
      _notice = null;
    });
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pgn', 'txt', 'gz'],
      dialogTitle: 'Choose a PGN file to import',
    );
    if (!mounted) return;
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (bytes.isEmpty) {
      setState(
        () => _error = 'This file could not be read. Choose another one.',
      );
      return;
    }
    final CollectionImportUpload upload;
    try {
      upload = prepareCollectionImportUpload(bytes, fileName: file.name);
    } on CollectionPublisherException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() {
      _upload = upload;
      _preview = null;
      _busyLabel = 'Reading the file…';
    });
    await _check();
  }

  Future<void> _check() async {
    final upload = _upload;
    if (upload == null) return;
    try {
      final preview = await _withBusyRetry(
        () => ref
            .read(collectionPublisherProvider)
            .importPreview(widget.bookId, upload, onExisting: _onExisting),
      );
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _busyLabel = null;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyLabel = null;
        _error =
            e is CollectionPublisherException
                ? e.message
                : 'Could not read this file.';
      });
    }
  }

  Future<void> _apply() async {
    final upload = _upload;
    final preview = _preview;
    if (upload == null || preview == null || _busy) return;
    final ranges = preview.applyRanges;
    final List<({int start, int end})?> steps = ranges ?? [null];
    var added = 0, updated = 0, failed = 0;
    setState(() {
      _error = null;
      _notice = null;
    });
    try {
      for (var i = 0; i < steps.length; i++) {
        setState(
          () =>
              _busyLabel =
                  steps.length > 1
                      ? 'Importing part ${i + 1} of ${steps.length}…'
                      : 'Importing…',
        );
        final plan = await _withBusyRetry(
          () => ref
              .read(collectionPublisherProvider)
              .importApply(
                widget.bookId,
                upload,
                onExisting: _onExisting,
                expectPlanHash: i == 0 ? preview.planHash : null,
                range: ranges?[i],
              ),
        );
        added += plan.added;
        updated += plan.updated;
        failed += plan.failed;
      }
      if (!mounted) return;
      setState(() {
        _busyLabel = null;
        _upload = null;
        _preview = null;
        _notice =
            'Imported: $added added'
            '${updated > 0 ? ', $updated updated' : ''}'
            '${failed > 0 ? ', $failed held back' : ''}.';
      });
      await widget.onImported();
    } on CollectionPublisherException catch (e) {
      if (!mounted) return;
      setState(() {
        _busyLabel = null;
        _error =
            e.code == 'plan_changed'
                ? '${e.message} Checking the file again.'
                : e.message;
      });
      if (e.code == 'plan_changed') {
        setState(() => _busyLabel = 'Reading the file…');
        await _check();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busyLabel = null;
        _error = 'Could not import the file.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return Row(
        children: [
          DesktopToolbarPillButton(
            label: 'Import PGN',
            icon: Icons.upload_outlined,
            height: 30,
            onPress: _busy ? null : () => setState(() => _open = true),
          ),
        ],
      );
    }
    final preview = _preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Import PGN', style: _headingStyle(context))),
            if (_upload != null && _busyLabel == null)
              DesktopToolbarPillButton(
                label: 'Choose another file',
                icon: Icons.folder_open_outlined,
                height: 30,
                onPress: _busy ? null : _choose,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'The file is read first and nothing changes. Only what the '
          'check shows is imported.',
          style: _noteStyle(context),
        ),
        const SizedBox(height: 10),
        if (_upload == null)
          DesktopToolbarPillButton(
            label: _busyLabel ?? 'Choose a PGN file',
            icon: Icons.folder_open_outlined,
            height: 30,
            tone: DesktopToolbarPillTone.primary,
            onPress: _busy ? null : _choose,
          )
        else ...[
          Text(_upload!.fileName, style: _noteStyle(context)),
          if (widget.gameCount > 0) ...[
            const SizedBox(height: 10),
            Text('Games already here', style: _headingStyle(context)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _choice('update', 'Update them'),
                _choice('keep', 'Keep them'),
              ],
            ),
          ],
          if (_busyLabel != null) ...[
            const SizedBox(height: 10),
            Text(_busyLabel!, style: _noteStyle(context)),
          ],
          if (preview != null) ...[
            const SizedBox(height: 12),
            Text(
              '${preview.gamesIn} in the file: ${preview.added} added, '
              '${preview.updated} updated, ${preview.unchanged} unchanged'
              '${preview.failed > 0 ? ', ${preview.failed} held back' : ''}.',
              style: _noteStyle(context),
            ),
            for (final issue in preview.issues.take(6))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $issue', style: _noteStyle(context)),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                DesktopToolbarPillButton(
                  label: 'Import',
                  icon: Icons.upload_outlined,
                  height: 30,
                  tone: DesktopToolbarPillTone.primary,
                  onPress: _busy ? null : _apply,
                ),
                const SizedBox(width: 8),
                DesktopToolbarPillButton(
                  label: 'Cancel',
                  icon: Icons.close_rounded,
                  height: 30,
                  onPress:
                      _busy
                          ? null
                          : () => setState(() {
                            _open = false;
                            _upload = null;
                            _preview = null;
                            _error = null;
                          }),
                ),
              ],
            ),
          ],
        ],
        if (_notice != null) ...[
          const SizedBox(height: 10),
          Text(_notice!, style: _noteStyle(context)),
        ],
        if (_errorWords.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            _errorWords,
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

  Widget _choice(String value, String label) {
    final selected = _onExisting == value;
    return DesktopToolbarPillButton(
      label: label,
      icon: selected ? Icons.check_rounded : Icons.circle_outlined,
      height: 28,
      tone:
          selected
              ? DesktopToolbarPillTone.primary
              : DesktopToolbarPillTone.neutral,
      onPress:
          _busy
              ? null
              : () async {
                setState(() {
                  _onExisting = value;
                  _preview = null;
                  _busyLabel = 'Reading the file…';
                });
                await _check();
              },
    );
  }
}
