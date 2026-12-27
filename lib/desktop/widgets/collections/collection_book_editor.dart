/// Editing one of the publisher's own books (partner's book editor):
/// details and cover, how readers get it and who may copy the PGN
/// (the same offer fields the Library publish dialog uses), the section
/// tree, PGN import, readers and sales, and the review lifecycle:
/// submit, unpublish, archive, restore.
///
/// Any details, cover, contents or import change sends a published book
/// back to review; copy-rules and per-game changes apply at once and keep
/// it published (the offer fields save those on their own).
library;

import 'dart:async' show unawaited;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/collection_offer_publisher.dart';
import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/services/library_book_publication.dart';
import 'package:chessever/desktop/widgets/collections/collection_admin_review_view.dart'
    show collectionWaitingLabel;
import 'package:chessever/desktop/widgets/collections/collection_book_import.dart';
import 'package:chessever/desktop/widgets/collections/collection_book_stats.dart';
import 'package:chessever/desktop/widgets/collections/collection_sections_editor.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/collection_offer_fields.dart';
import 'package:chessever/desktop/widgets/library/cover_crop_dialog.dart';
import 'package:chessever/theme/app_theme.dart';

TextStyle _noteStyle(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 12, height: 1.5);
TextStyle _headingStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 15,
  fontWeight: FontWeight.w600,
);

/// Opens the editor for [bookId]. Answers whether anything changed, so
/// the own-books or review list can be read again.
Future<bool> showCollectionBookEditor(
  BuildContext context, {
  required String bookId,
  bool isSuperadmin = false,
}) async {
  final changed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Edit collection',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder:
        (dialogContext, _, _) => FTheme(
          data: dialogContext.chessColors.forui,
          child: _CollectionBookEditor(
            bookId: bookId,
            isSuperadmin: isSuperadmin,
          ),
        ),
  );
  return changed ?? false;
}

class _CoAuthorRow {
  _CoAuthorRow({String name = '', String about = '', this.loaded})
    : name = TextEditingController(text: name),
      about = TextEditingController(text: about);

  final TextEditingController name;
  final TextEditingController about;

  /// The credited author this row was loaded from, so a save keeps their
  /// account link and credit exactly as they stood.
  final BookAuthor? loaded;

  void dispose() {
    name.dispose();
    about.dispose();
  }
}

class _CollectionBookEditor extends ConsumerStatefulWidget {
  const _CollectionBookEditor({
    required this.bookId,
    this.isSuperadmin = false,
  });

  final String bookId;
  final bool isSuperadmin;

  @override
  ConsumerState<_CollectionBookEditor> createState() =>
      _CollectionBookEditorState();
}

class _CollectionBookEditorState extends ConsumerState<_CollectionBookEditor> {
  final _title = TextEditingController();
  final _subtitle = TextEditingController();
  final _author = TextEditingController();
  final _authorAbout = TextEditingController();
  final _authorLinks = TextEditingController();
  final _year = TextEditingController();
  final _about = TextEditingController();
  final _publisher = TextEditingController();
  final _foreword = TextEditingController();
  final _slug = TextEditingController();
  final _annotator = TextEditingController();
  final _reviewNote = TextEditingController();
  final List<_CoAuthorRow> _coAuthors = [];

  PublisherBookDetail? _detail;
  bool _loading = true;
  bool _busy = false;
  bool _coverBusy = false;
  bool _photoBusy = false;
  bool _changed = false;
  String? _error;
  String? _notice;
  bool _confirmUnpublish = false;
  bool _confirmArchive = false;
  bool _confirmRemoveCover = false;
  bool _confirmRemovePhoto = false;
  bool _sendingBack = false;
  String? _reviewNoteError;
  bool _gamesOpen = false;
  bool _gamesLoading = false;
  List<CollectionGameCopyRow> _games = const [];
  int _gamesTotal = 0;
  String? _gamesError;
  String? _expandedGameId;
  final Map<String, String> _gamePgns = {};
  String? _loadingPgnId;
  String? _pgnError;
  Uint8List? _coverPreview;
  Uint8List? _photoPreview;

  bool get _frozen => _detail?.isArchived ?? false;
  bool get _isSuperadmin =>
      widget.isSuperadmin ||
      (ref.read(publisherIdentityProvider).valueOrNull?.isSuperadmin ?? false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _title,
      _subtitle,
      _author,
      _authorAbout,
      _authorLinks,
      _year,
      _about,
      _publisher,
      _foreword,
      _slug,
      _annotator,
      _reviewNote,
    ]) {
      controller.dispose();
    }
    for (final row in _coAuthors) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final detail = await ref
          .read(collectionPublisherProvider)
          .loadBook(widget.bookId);
      if (!mounted) return;
      setState(() {
        _applyDetail(detail);
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _words(e);
      });
    }
  }

  void _applyDetail(PublisherBookDetail detail) {
    _detail = detail;
    final m = detail.metadata;
    void set(TextEditingController c, String value) {
      c.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }

    set(_title, m.title);
    set(_subtitle, m.subtitle);
    set(_author, m.author);
    set(_authorAbout, m.authorAbout ?? '');
    set(_authorLinks, authorChannelLines(m.authorLinks ?? const {}));
    set(_year, m.publishedYear?.toString() ?? '');
    set(_about, m.about);
    set(_publisher, m.publisher);
    set(_foreword, m.foreword);
    set(_slug, m.slug ?? '');
    set(_annotator, m.annotator ?? '');
    for (final row in _coAuthors) {
      row.dispose();
    }
    _coAuthors
      ..clear()
      ..addAll([
        for (final author in m.coAuthors)
          _CoAuthorRow(
            name: author.name,
            about: author.about ?? '',
            loaded: author,
          ),
      ]);
    _coverPreview = null;
    _photoPreview = null;
    _confirmUnpublish = false;
    _confirmArchive = false;
    _confirmRemoveCover = false;
    _confirmRemovePhoto = false;
    if (!detail.inReview) {
      _sendingBack = false;
      _reviewNoteError = null;
    }
  }

  String _words(Object e) =>
      e is CollectionPublisherException
          ? e.message
          : 'Could not reach ChessEver. Your details are kept here. Retry when connected.';

  String _t(TextEditingController c) => c.text.trim();

  String? _nullableOf(String value) => value.isEmpty ? null : value;

  /// The metadata diff a Save sends, or null with [_error] set when the
  /// form itself is wrong. Empty when nothing changed.
  Map<String, Object?>? _diff() {
    final detail = _detail;
    if (detail == null) return null;
    final before = detail.metadata;
    final body = <String, Object?>{};

    void put(String key, String now, String old) {
      if (now != old) body[key] = _nullableOf(now);
    }

    if (_t(_title).isEmpty) {
      _error = 'Enter a collection title.';
      return null;
    }
    put('title', _t(_title), before.title.trim());
    put('subtitle', _t(_subtitle), before.subtitle.trim());
    put('about', _t(_about), before.about.trim());
    put('foreword', _t(_foreword), before.foreword.trim());
    put('publisher', _t(_publisher), before.publisher.trim());
    if (before.annotator != null || _t(_annotator).isNotEmpty) {
      put('annotator', _t(_annotator), (before.annotator ?? '').trim());
    }
    final slugNow = _t(_slug);
    if (slugNow != (before.slug ?? '').trim()) {
      if (slugNow.isNotEmpty &&
          !RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(slugNow)) {
        _error = 'Use lowercase letters, numbers and hyphens for the link.';
        return null;
      }
      body['slug'] = _nullableOf(slugNow);
    }
    final yearText = _t(_year);
    final year = yearText.isEmpty ? null : int.tryParse(yearText);
    if (yearText.isNotEmpty &&
        (year == null || year < 1000 || year > DateTime.now().year + 1)) {
      _error = 'Enter a four-digit year.';
      return null;
    }
    if (year != before.publishedYear) body['publishedYear'] = year;

    // Author channels, with the Library dialog's send rule.
    if (before.authorLinks != null || _t(_authorLinks).isNotEmpty) {
      final parsed = parseAuthorChannelLines(_authorLinks.text);
      if (parsed.error != null) {
        _error = parsed.error;
        return null;
      }
      final now = {
        for (final entry in parsed.links.entries)
          entry.key.key: entry.value.toString(),
      };
      final old = {
        for (final entry in (before.authorLinks ?? const {}).entries)
          entry.key.key: entry.value.toString(),
      };
      if (now.toString() != old.toString()) body['authorLinks'] = now;
    }

    final coNames = [
      for (final row in _coAuthors)
        if (row.name.text.trim().isNotEmpty) row,
    ];
    final sendAuthors = coNames.isNotEmpty || before.sendAuthorList;
    if (sendAuthors && _t(_author).isEmpty && coNames.isNotEmpty) {
      _error = 'Name the first author before adding more.';
      return null;
    }
    if (sendAuthors) {
      // The whole list replaces the single author fields server-side
      // (partner folds them the same way). Each row keeps the credit and
      // account link it was loaded with.
      final firstLoaded =
          before.authors.isNotEmpty ? before.authors.first : null;
      final names = <Map<String, Object?>>[];
      if (_t(_author).isNotEmpty) {
        final entry = <String, Object?>{'name': _t(_author)};
        if (_t(_authorAbout).isNotEmpty) entry['about'] = _t(_authorAbout);
        if (firstLoaded != null &&
            firstLoaded.hasAccountLink &&
            _t(_author) == (firstLoaded.name).trim()) {
          entry['credit'] = AuthorCredit.self.wire;
          entry['userId'] = firstLoaded.userId;
          entry['authProject'] = firstLoaded.authProject;
        }
        names.add(entry);
      }
      for (final row in coNames) {
        final entry = <String, Object?>{'name': row.name.text.trim()};
        if (row.about.text.trim().isNotEmpty) {
          entry['about'] = row.about.text.trim();
        }
        final loaded = row.loaded;
        if (loaded != null && loaded.credit != null) {
          entry['credit'] = loaded.credit!.wire;
        }
        if (loaded != null && loaded.hasAccountLink) {
          entry['userId'] = loaded.userId;
          entry['authProject'] = loaded.authProject;
        }
        names.add(entry);
      }
      if (names.isNotEmpty) {
        body['authors'] = names;
        body.remove('author');
        body.remove('authorAbout');
        return body;
      }
    }
    put('author', _t(_author), before.author.trim());
    if (before.authorAbout != null || _t(_authorAbout).isNotEmpty) {
      put('authorAbout', _t(_authorAbout), (before.authorAbout ?? '').trim());
    }
    return body;
  }

  bool get _hasUnsavedDetails {
    if (_detail == null) return false;
    final savedError = _error;
    _error = null;
    final diff = _diff();
    _error = savedError;
    return (diff?.isNotEmpty ?? false);
  }

  Future<void> _saveDetails() async {
    if (_busy || _frozen) return;
    setState(() => _error = null);
    final diff = _diff();
    if (diff == null) {
      setState(() {});
      return;
    }
    if (diff.isEmpty) {
      setState(() => _notice = 'Nothing to save.');
      return;
    }
    final wasPublished = _detail?.isPublished ?? false;
    setState(() => _busy = true);
    try {
      final saved = await ref
          .read(collectionPublisherProvider)
          .patchBook(widget.bookId, diff);
      if (!mounted) return;
      setState(() {
        _applyDetail(saved);
        _busy = false;
        _changed = true;
        _notice =
            wasPublished && !_isSuperadmin
                ? 'Saved. ChessEver reviews the change before readers see it again.'
                : 'Collection saved.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _words(e);
      });
    }
  }

  Future<void> _lifecycle(
    Future<PublisherBookDetail> Function(CollectionPublisher publisher) run, {
    required String done,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final saved = await run(ref.read(collectionPublisherProvider));
      if (!mounted) return;
      setState(() {
        _applyDetail(saved);
        _busy = false;
        _changed = true;
        _notice = done;
      });
    } catch (e) {
      if (!mounted) return;
      final stale = e is CollectionPublisherException && e.statusCode == 409;
      if (stale) {
        try {
          final fresh = await ref
              .read(collectionPublisherProvider)
              .loadBook(widget.bookId);
          if (mounted) {
            setState(() {
              _applyDetail(fresh);
              _busy = false;
              _changed = true;
              _error = _words(e);
            });
            return;
          }
        } catch (_) {
          // Fall through and surface the conflict error directly.
        }
      }
      setState(() {
        _busy = false;
        _error = _words(e);
      });
    }
  }

  Future<void> _approveAndPublish(PublisherBookDetail detail) => _lifecycle(
    (p) => p.publishBook(
      widget.bookId,
      ifUpdatedAt: detail.inReview ? detail.updatedAt : null,
      ifPending: detail.inReview,
    ),
    done:
        detail.inReview
            ? 'Approved and published. Readers can now see this collection.'
            : 'Published. Readers can now see this collection.',
  );

  Future<void> _submitRequestChanges() async {
    final text = _reviewNote.text.trim();
    if (text.isEmpty) {
      setState(() => _reviewNoteError = 'Say what needs to change.');
      return;
    }
    setState(() => _reviewNoteError = null);
    await _lifecycle(
      (p) => p.requestChanges(widget.bookId, note: text),
      done:
          'Sent back to the author with your note. It is a private draft again.',
    );
    if (!mounted) return;
    if (_error == null) {
      _reviewNote.clear();
      setState(() => _sendingBack = false);
    }
  }

  Future<void> _loadGames({bool more = false}) async {
    if (_gamesLoading) return;
    setState(() {
      _gamesLoading = true;
      _gamesError = null;
    });
    try {
      final page = await ref
          .read(collectionPublisherProvider)
          .listBookGames(
            widget.bookId,
            limit: 25,
            offset: more ? _games.length : 0,
          );
      if (!mounted) return;
      setState(() {
        _games = more ? [..._games, ...page.items] : page.items;
        _gamesTotal = page.total;
        _gamesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gamesLoading = false;
        _gamesError = _words(e);
      });
    }
  }

  Future<void> _toggleGamePgn(String gameId) async {
    if (_expandedGameId == gameId) {
      setState(() {
        _expandedGameId = null;
        _pgnError = null;
      });
      return;
    }
    setState(() {
      _expandedGameId = gameId;
      _pgnError = null;
    });
    if (_gamePgns.containsKey(gameId)) return;
    setState(() => _loadingPgnId = gameId);
    try {
      final pgn = await ref
          .read(collectionPublisherProvider)
          .getGamePgn(widget.bookId, gameId);
      if (!mounted) return;
      setState(() {
        _gamePgns[gameId] = pgn;
        if (_loadingPgnId == gameId) _loadingPgnId = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_loadingPgnId == gameId) _loadingPgnId = null;
        _pgnError = _words(e);
      });
    }
  }

  Future<void> _reloadAfterContentChange(String notice) async {
    try {
      final saved = await ref
          .read(collectionPublisherProvider)
          .loadBook(widget.bookId);
      if (!mounted) return;
      setState(() {
        _applyDetail(saved);
        _changed = true;
        _notice = notice;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _words(e));
    }
  }

  Future<void> _pickCover() async {
    if (_busy || _coverBusy || _frozen) return;
    final Uint8List? image;
    try {
      image = await ref.read(collectionCoverPickerProvider)(context);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (image == null || !mounted) return;
    final wasPublished = _detail?.isPublished ?? false;
    setState(() {
      _coverBusy = true;
      _coverPreview = image;
      _error = null;
    });
    try {
      await ref
          .read(collectionPublisherProvider)
          .uploadCover(widget.bookId, image);
      if (!mounted) return;
      setState(() => _coverBusy = false);
      await _reloadAfterContentChange(
        wasPublished && !_isSuperadmin
            ? 'Cover saved. The collection is back in review until ChessEver approves it.'
            : 'Cover saved.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _coverBusy = false;
        _coverPreview = null;
        _error = _words(e);
      });
    }
  }

  Future<void> _removeCover() async {
    if (_busy || _coverBusy || _frozen) return;
    setState(() => _coverBusy = true);
    try {
      await ref.read(collectionPublisherProvider).removeCover(widget.bookId);
      if (!mounted) return;
      setState(() => _coverBusy = false);
      await _reloadAfterContentChange('Cover removed.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _coverBusy = false;
        _error = _words(e);
      });
    }
  }

  Future<void> _pickAuthorPhoto() async {
    if (_busy || _photoBusy || _frozen) return;
    final Uint8List? image;
    try {
      image = await ref.read(authorPhotoPickerProvider)(context);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (image == null || !mounted) return;
    final wasPublished = _detail?.isPublished ?? false;
    setState(() {
      _photoBusy = true;
      _photoPreview = image;
      _error = null;
    });
    try {
      await ref
          .read(collectionPublisherProvider)
          .uploadAuthorPhoto(widget.bookId, image);
      if (!mounted) return;
      setState(() => _photoBusy = false);
      await _reloadAfterContentChange(
        wasPublished && !_isSuperadmin
            ? 'Author photo saved. The collection is back in review until ChessEver approves it.'
            : 'Author photo saved.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _photoBusy = false;
        _photoPreview = null;
        _error = _words(e);
      });
    }
  }

  Future<void> _removeAuthorPhoto() async {
    if (_busy || _photoBusy || _frozen) return;
    setState(() => _photoBusy = true);
    try {
      await ref
          .read(collectionPublisherProvider)
          .removeAuthorPhoto(widget.bookId);
      if (!mounted) return;
      setState(() => _photoBusy = false);
      await _reloadAfterContentChange('Author photo removed.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _photoBusy = false;
        _error = _words(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch identity so superadmin controls appear as soon as /me resolves.
    final isSuperadmin =
        widget.isSuperadmin ||
        (ref.watch(publisherIdentityProvider).valueOrNull?.isSuperadmin ??
            false);
    final size = MediaQuery.sizeOf(context);
    final detail = _detail;
    return PopScope(
      canPop: !_busy && !_coverBusy && !_photoBusy,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_busy) Navigator.of(context).pop(_changed);
          },
        },
        child: Focus(
          autofocus: true,
          child: FDialog.raw(
            semanticsLabel:
                isSuperadmin && (detail?.inReview ?? false)
                    ? 'Review collection'
                    : 'Edit collection',
            constraints: BoxConstraints(
              maxWidth: 960,
              maxHeight: size.height - 48,
            ),
            builder:
                (context, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 22, 28, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              detail == null
                                  ? 'Edit collection'
                                  : isSuperadmin && detail.inReview
                                  ? 'Review submission'
                                  : detail.isPublished
                                  ? 'Edit collection'
                                  : 'Publish collection',
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DesktopHeaderActionButton(
                            label: 'Close',
                            icon: Icons.close_rounded,
                            onPress:
                                _busy
                                    ? null
                                    : () => Navigator.of(context).pop(_changed),
                          ),
                        ],
                      ),
                    ),
                    if (_loading)
                      Padding(
                        padding: EdgeInsets.fromLTRB(28, 8, 28, 40),
                        child: Text(
                          'Loading collection details…',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                          ),
                        ),
                      )
                    else if (detail == null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _error ?? 'Could not load this collection.',
                              style: TextStyle(
                                color: context.chessColors.error,
                                fontSize: 13,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            DesktopDialogButton(
                              label: 'Retry',
                              onPress: () {
                                setState(() => _loading = true);
                                _load();
                              },
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Expanded(
                        child: DesktopScrollHost(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(28, 4, 28, 24),
                            child: _body(detail),
                          ),
                        ),
                      ),
                      _footer(detail),
                    ],
                  ],
                ),
          ),
        ),
      ),
    );
  }

  Widget _body(PublisherBookDetail detail) {
    final own = detail.ownBook;
    final staff = _isSuperadmin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (staff) ...[
          _staffReviewPanel(detail),
          const SizedBox(height: 14),
        ] else ...[
          Text(own.stageLine, style: _headingStyle(context)),
          if (detail.changesRequested && detail.review.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(detail.review.note, style: _noteStyle(context)),
          ],
          const SizedBox(height: 10),
        ],
        _lifecycleRow(detail, staff: staff),
        if (_confirmUnpublish)
          _confirmRow(
            'Remove this collection from Collections? Your saved collection details will remain.',
            'Unpublish',
            () => _lifecycle(
              (p) => p.unpublishBook(widget.bookId),
              done: 'Collection unpublished.',
            ),
            () => setState(() => _confirmUnpublish = false),
          ),
        if (_confirmArchive)
          _confirmRow(
            'Archive this collection? It leaves Collections and cannot be submitted again until it is restored.',
            'Archive',
            () => _lifecycle(
              (p) => p.archiveBook(widget.bookId),
              done: 'Collection archived.',
            ),
            () => setState(() => _confirmArchive = false),
          ),
        const SizedBox(height: 18),
        Text('Details', style: _headingStyle(context)),
        const SizedBox(height: 4),
        Text(
          staff
              ? 'Edit metadata directly. As a superadmin, saving changes on a published collection keeps it live.'
              : 'Everything is needed to submit unless marked Optional. Saving '
                  'a change to a published collection takes it out of Collections '
                  'until ChessEver approves it again.',
          style: _noteStyle(context),
        ),
        const SizedBox(height: 14),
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
        _field('Author', _author, hint: 'e.g. Magnus Carlsen', limit: 80),
        _field(
          'About the author',
          _authorAbout,
          hint:
              'e.g. International Master and coach from Baku, writing about endgames since 2015.',
          limit: 4000,
          lines: 3,
          optional: true,
        ),
        _field(
          'Author’s channels',
          _authorLinks,
          hint: 'youtube.com/@yourchannel\nlichess.org/@/yourname',
          limit: 2700,
          lines: 2,
          optional: true,
          denySpaces: true,
        ),
        _coAuthorsSection(),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: _field(
            'Year',
            _year,
            hint: 'e.g. ${DateTime.now().year}',
            limit: 4,
            optional: true,
            digitsOnly: true,
          ),
        ),
        _field(
          'Description',
          _about,
          hint: 'What’s inside, who it’s for, and what readers will take away.',
          limit: 20000,
          lines: 4,
        ),
        _field(
          'Publisher',
          _publisher,
          hint: 'Publisher name',
          limit: 200,
          optional: true,
        ),
        _field(
          'Foreword',
          _foreword,
          hint: 'Introduce this collection and how to use it.',
          limit: 50000,
          lines: 5,
          optional: true,
        ),
        _field(
          'Link',
          _slug,
          hint: 'my-collection',
          limit: 120,
          optional: true,
        ),
        _field(
          'Annotator',
          _annotator,
          hint: 'Annotator name',
          limit: 300,
          optional: true,
        ),
        _coverSection(detail),
        const SizedBox(height: 6),
        CollectionOfferFields(
          key: ValueKey(detail.collection.contentVersion),
          bookId: widget.bookId,
          enabled: !_busy && !_frozen,
          onSaved: (settings, offerChanged) {
            if (offerChanged && !_hasUnsavedDetails) {
              unawaited(
                _reloadAfterContentChange(
                  _isSuperadmin
                      ? 'Offer and pricing saved.'
                      : 'Saved. ChessEver reviews the new offer before readers see it again.',
                ),
              );
            }
          },
        ),
        const SizedBox(height: 22),
        Text('Contents', style: _headingStyle(context)),
        const SizedBox(height: 10),
        CollectionSectionsEditor(
          key: ValueKey(
            'sections-${detail.collection.contentVersion}-${detail.collection.updatedAt}',
          ),
          sections: detail.collection.sections,
          unsortedCount: detail.collection.unsortedCount,
          enabled: !_busy && !_frozen,
          onSave: (sections, deleteIds) async {
            final wasPublished = detail.isPublished;
            await ref
                .read(collectionPublisherProvider)
                .saveSections(
                  widget.bookId,
                  sections: sections,
                  deleteIds: deleteIds,
                );
            await _reloadAfterContentChange(
              wasPublished && !_isSuperadmin
                  ? 'Contents saved. The collection is back in review until ChessEver approves it.'
                  : 'Contents saved.',
            );
          },
        ),
        const SizedBox(height: 18),
        CollectionBookImport(
          bookId: widget.bookId,
          gameCount: detail.collection.gameCount,
          enabled: !_busy && !_frozen,
          onImported: () async {
            await _reloadAfterContentChange(
              detail.isPublished && !_isSuperadmin
                  ? 'Imported. The collection is back in review until ChessEver approves it.'
                  : 'Imported.',
            );
          },
        ),
        if (detail.collection.gameCount > 0) ...[
          const SizedBox(height: 22),
          _gamesPreviewSection(detail),
        ],
        const SizedBox(height: 22),
        Text('Readers and sales', style: _headingStyle(context)),
        const SizedBox(height: 10),
        CollectionBookStats(
          bookId: widget.bookId,
          lifetimeViews: detail.collection.viewCount,
          lifetimeStars: detail.collection.starCount,
          enabled: !_busy,
        ),
      ],
    );
  }

  Widget _confirmRow(
    String question,
    String confirmLabel,
    VoidCallback onConfirm,
    VoidCallback onCancel,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(question, style: _noteStyle(context)),
          const SizedBox(height: 8),
          Row(
            children: [
              DesktopDialogButton(
                label: confirmLabel,
                tone: DesktopDialogButtonTone.danger,
                onPress: _busy ? null : onConfirm,
              ),
              const SizedBox(width: 8),
              DesktopDialogButton(
                label: 'Cancel',
                tone: DesktopDialogButtonTone.ghost,
                onPress: _busy ? null : onCancel,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _staffReviewPanel(PublisherBookDetail detail) {
    final issues = detail.publicationIssues;
    final offer = detail.offer;
    final canApprove = !_busy && !_hasUnsavedDetails && issues.isEmpty;
    final accent =
        detail.inReview
            ? context.chessColors.accent
            : detail.changesRequested
            ? context.chessColors.error
            : detail.isPublished
            ? context.chessColors.success
            : context.chessColors.divider;
    final subtitle =
        detail.inReview
            ? [
              if (detail.createdBy?.trim().isNotEmpty ?? false)
                'Submitted by ${detail.createdBy!.trim()}',
              collectionWaitingLabel(detail.review.submittedAt),
            ].join(' · ')
            : detail.isPublished
            ? [
              'Live in Collections',
              if (detail.publishedBy?.trim().isNotEmpty ?? false)
                'approved by ${detail.publishedBy!.trim()}',
            ].join(' · ')
            : detail.ownBook.stageLine;

    return Container(
      key: const ValueKey('superadmin-review-panel'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color:
            detail.inReview
                ? context.chessColors.accent.withValues(alpha: 0.08)
                : context.chessColors.foreground.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color:
              detail.inReview
                  ? accent.withValues(alpha: 0.35)
                  : context.chessColors.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                detail.inReview
                    ? Icons.fact_check_outlined
                    : detail.isPublished
                    ? Icons.check_circle_outline_rounded
                    : detail.changesRequested
                    ? Icons.edit_note_rounded
                    : Icons.menu_book_outlined,
                size: 18,
                color:
                    detail.inReview ||
                            detail.isPublished ||
                            detail.changesRequested
                        ? accent
                        : context.chessColors.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.inReview
                          ? 'Pending review · Superadmin decision'
                          : 'Superadmin · ${detail.ownBook.statusLabel}',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: _noteStyle(context)),
                  ],
                ),
              ),
            ],
          ),
          if (offer != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.chessColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'What readers get',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Access & price: ${collectionOfferSummary(offer)} · '
                    '${detail.collection.gameCount} '
                    '${detail.collection.gameCount == 1 ? 'game' : 'games'}',
                    style: _noteStyle(context),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'PGN policy: ${collectionCopySummary(offer.copyRules)}',
                    style: _noteStyle(context),
                  ),
                ],
              ),
            ),
          ],
          if (detail.changesRequested && detail.review.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: context.chessColors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: context.chessColors.error.withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sent back to author',
                    style: TextStyle(
                      color: context.chessColors.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(detail.review.note, style: _noteStyle(context)),
                ],
              ),
            ),
          ],
          if (!detail.isPublished && issues.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Before publishing, add ${issues.join(', ')} in Details.',
              style: TextStyle(color: context.chessColors.error, fontSize: 12),
            ),
          ],
          if (!detail.isPublished && detail.collection.gameCount == 0) ...[
            const SizedBox(height: 6),
            Text(
              'Heads up: this collection has 0 games imported yet.',
              style: _noteStyle(context),
            ),
          ],
          if (detail.inReview) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DesktopToolbarPillButton(
                  key: const ValueKey('superadmin-approve-button'),
                  label: 'Approve & publish',
                  icon: Icons.check_circle_outline_rounded,
                  height: 30,
                  tone: DesktopToolbarPillTone.primary,
                  onPress: canApprove ? () => _approveAndPublish(detail) : null,
                  tooltip:
                      _hasUnsavedDetails
                          ? 'Save your edits in Details first'
                          : issues.isNotEmpty
                          ? 'Add ${issues.join(', ')} first'
                          : 'Approve this submission and publish it to Collections',
                ),
                DesktopToolbarPillButton(
                  key: const ValueKey('superadmin-request-changes-button'),
                  label: _sendingBack ? 'Cancel note' : 'Request changes',
                  icon: Icons.edit_note_rounded,
                  height: 30,
                  onPress:
                      _busy
                          ? null
                          : () => setState(() {
                            _sendingBack = !_sendingBack;
                            _reviewNoteError = null;
                          }),
                ),
              ],
            ),
            if (_sendingBack) ...[
              const SizedBox(height: 12),
              FTextFormField(
                key: const ValueKey('superadmin-review-note-field'),
                controller: _reviewNote,
                enabled: !_busy,
                label: const Text('What needs to change'),
                hint:
                    'The author reads this note next to their collection and can edit and resubmit.',
                maxLines: 3,
                minLines: 3,
                maxLength: 1000,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                onChange: (_) {
                  if (_reviewNoteError != null) {
                    setState(() => _reviewNoteError = null);
                  } else {
                    setState(() {});
                  }
                },
              ),
              if (_reviewNoteError != null) ...[
                const SizedBox(height: 4),
                Text(
                  _reviewNoteError!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  DesktopDialogButton(
                    key: const ValueKey('superadmin-send-back-confirm'),
                    label: 'Send back to author',
                    tone: DesktopDialogButtonTone.danger,
                    onPress: _busy ? null : _submitRequestChanges,
                  ),
                  const SizedBox(width: 8),
                  DesktopDialogButton(
                    label: 'Cancel',
                    tone: DesktopDialogButtonTone.ghost,
                    onPress:
                        _busy
                            ? null
                            : () => setState(() {
                              _sendingBack = false;
                              _reviewNoteError = null;
                            }),
                  ),
                  const Spacer(),
                  Text(
                    '${_reviewNote.text.length} / 1000',
                    style: _noteStyle(context),
                  ),
                ],
              ),
            ],
          ] else if (!detail.isPublished && !detail.isArchived) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DesktopToolbarPillButton(
                  key: const ValueKey('superadmin-publish-draft-button'),
                  label: 'Publish collection',
                  icon: Icons.publish_rounded,
                  height: 30,
                  tone: DesktopToolbarPillTone.primary,
                  onPress: canApprove ? () => _approveAndPublish(detail) : null,
                  tooltip:
                      _hasUnsavedDetails
                          ? 'Save your edits in Details first'
                          : issues.isNotEmpty
                          ? 'Add ${issues.join(', ')} first'
                          : 'Publish this draft directly to Collections',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _gamesPreviewSection(PublisherBookDetail detail) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: context.chessColors.foreground.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Games preview (${detail.collection.gameCount})',
                      style: _headingStyle(context),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Inspect games and their PGN annotations before publishing.',
                      style: _noteStyle(context),
                    ),
                  ],
                ),
              ),
              DesktopToolbarPillButton(
                label: _gamesOpen ? 'Hide games' : 'Inspect games',
                icon:
                    _gamesOpen
                        ? Icons.expand_less_rounded
                        : Icons.visibility_outlined,
                height: 30,
                onPress: () {
                  final next = !_gamesOpen;
                  setState(() => _gamesOpen = next);
                  if (next && _games.isEmpty && !_gamesLoading) {
                    unawaited(_loadGames());
                  }
                },
              ),
            ],
          ),
          if (_gamesOpen) ...[
            const SizedBox(height: 12),
            if (_gamesLoading && _games.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Loading games…', style: _noteStyle(context)),
              )
            else if (_gamesError != null && _games.isEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _gamesError!,
                    style: TextStyle(
                      color: context.chessColors.error,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DesktopToolbarPillButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    height: 28,
                    onPress: () => unawaited(_loadGames()),
                  ),
                ],
              )
            else ...[
              for (final row in _games) ...[
                _gamePreviewRow(row),
                Divider(
                  height: 1,
                  color: context.chessColors.foreground.withValues(alpha: 0.06),
                ),
              ],
              if (_games.length < _gamesTotal) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: DesktopToolbarPillButton(
                    label:
                        _gamesLoading
                            ? 'Loading…'
                            : 'Show more (${_gamesTotal - _games.length} left)',
                    icon: Icons.expand_more_rounded,
                    height: 28,
                    busy: _gamesLoading,
                    onPress:
                        _gamesLoading
                            ? null
                            : () => unawaited(_loadGames(more: true)),
                  ),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }

  Widget _gamePreviewRow(CollectionGameCopyRow row) {
    final card = row.card;
    final expanded = _expandedGameId == row.id;
    final pgn = _gamePgns[row.id];
    final loadingPgn = _loadingPgnId == row.id;
    final title = '${card.white.name} vs ${card.black.name}';
    final meta = [
      if (card.result.trim().isNotEmpty) card.result.trim(),
      if (card.eco?.trim().isNotEmpty ?? false) card.eco!.trim(),
      if (card.event?.trim().isNotEmpty ?? false) card.event!.trim(),
      if (card.playedOn != null) '${card.playedOn!.year}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _noteStyle(context),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DesktopToolbarPillButton(
                label: expanded ? 'Hide PGN' : 'View PGN',
                icon: expanded ? Icons.expand_less_rounded : Icons.code_rounded,
                height: 26,
                onPress: () => unawaited(_toggleGamePgn(row.id)),
              ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.chessColors.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: context.chessColors.divider),
              ),
              child:
                  loadingPgn
                      ? Text('Loading PGN…', style: _noteStyle(context))
                      : _pgnError != null && pgn == null
                      ? Text(
                        _pgnError!,
                        style: TextStyle(
                          color: context.chessColors.error,
                          fontSize: 12,
                        ),
                      )
                      : SelectableText(
                        (pgn ?? '').trim().isEmpty ? '(Empty PGN)' : pgn!,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 11.5,
                          height: 1.45,
                          fontFamily: 'monospace',
                        ),
                      ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _lifecycleRow(PublisherBookDetail detail, {required bool staff}) {
    final canSubmit =
        !detail.isArchived &&
        !detail.isPublished &&
        !detail.inReview &&
        !_hasUnsavedDetails;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (!staff &&
            !detail.isArchived &&
            !detail.isPublished &&
            !detail.inReview)
          DesktopToolbarPillButton(
            label:
                detail.changesRequested ? 'Submit again' : 'Submit for review',
            icon: Icons.send_outlined,
            height: 30,
            tone: DesktopToolbarPillTone.primary,
            onPress: _busy || !canSubmit ? null : _submit,
            tooltip:
                _hasUnsavedDetails
                    ? 'Save the details first'
                    : 'Send this collection to ChessEver for approval',
          ),
        if (!staff && detail.inReview) const _InReviewLine(),
        if (detail.isPublished)
          DesktopToolbarPillButton(
            label: 'Unpublish collection',
            icon: Icons.visibility_off_outlined,
            height: 30,
            onPress:
                _busy || _confirmUnpublish
                    ? null
                    : () => setState(() {
                      _confirmUnpublish = true;
                      _confirmArchive = false;
                    }),
          ),
        if (detail.isArchived)
          DesktopToolbarPillButton(
            label: 'Restore collection',
            icon: Icons.restore_outlined,
            height: 30,
            tone: DesktopToolbarPillTone.primary,
            onPress:
                _busy
                    ? null
                    : () => _lifecycle(
                      (p) => p.restoreBook(widget.bookId),
                      done: 'Collection restored as a private draft.',
                    ),
          )
        else
          DesktopToolbarPillButton(
            label: 'Archive collection',
            icon: Icons.archive_outlined,
            height: 30,
            onPress:
                _busy || _confirmArchive
                    ? null
                    : () => setState(() {
                      _confirmArchive = true;
                      _confirmUnpublish = false;
                    }),
          ),
      ],
    );
  }

  Future<void> _submit() => _lifecycle(
    (p) => p.submitBook(widget.bookId),
    done: 'Submitted for ChessEver approval.',
  );

  Widget _coAuthorsSection() {
    const maxAuthors = 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_coAuthors.isNotEmpty) ...[
          Text('More authors', style: _headingStyle(context)),
          const SizedBox(height: 10),
        ],
        for (var i = 0; i < _coAuthors.length; i++) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  'Author ${i + 2}',
                  _coAuthors[i].name,
                  hint: 'Author name',
                  limit: 80,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 28),
                child: DesktopHeaderActionButton(
                  label: 'Remove this author',
                  icon: Icons.close_rounded,
                  onPress:
                      _frozen
                          ? null
                          : () => setState(() {
                            final removed = _coAuthors.removeAt(i);
                            removed.dispose();
                          }),
                ),
              ),
            ],
          ),
          _field(
            'About this author',
            _coAuthors[i].about,
            hint: 'A few lines about this author.',
            limit: 4000,
            lines: 2,
            optional: true,
          ),
        ],
        if (_coAuthors.length + 1 < maxAuthors)
          Align(
            alignment: Alignment.centerLeft,
            child: DesktopToolbarPillButton(
              label: 'Add an author',
              icon: Icons.add_rounded,
              height: 30,
              onPress:
                  _busy || _frozen
                      ? null
                      : () => setState(() => _coAuthors.add(_CoAuthorRow())),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _coverSection(PublisherBookDetail detail) {
    final coverUrl = detail.metadata.coverUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Cover', style: _headingStyle(context)),
            SizedBox(width: 6),
            Text('Optional', style: _noteStyle(context)),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Shown on the collection card and page. You frame it as a 2:3 portrait after choosing.',
          style: _noteStyle(context),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_coverPreview != null)
              Image.memory(_coverPreview!, height: 150, fit: BoxFit.cover)
            else if (coverUrl.trim().isNotEmpty)
              CachedNetworkImage(
                imageUrl: coverUrl,
                height: 150,
                fit: BoxFit.cover,
                placeholder:
                    (_, _) => const SizedBox(
                      height: 150,
                      width: 100,
                      child: Center(child: DesktopSpinner()),
                    ),
                errorWidget:
                    (_, _, _) => const SizedBox(height: 150, width: 100),
                imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
              )
            else
              const SizedBox(height: 150, width: 100),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DesktopToolbarPillButton(
                    label:
                        _coverBusy
                            ? 'Saving cover…'
                            : coverUrl.trim().isEmpty && _coverPreview == null
                            ? 'Choose cover'
                            : 'Replace cover',
                    icon: Icons.image_outlined,
                    height: 30,
                    busy: _coverBusy,
                    onPress: _busy || _coverBusy || _frozen ? null : _pickCover,
                  ),
                  if (coverUrl.trim().isNotEmpty || _coverPreview != null) ...[
                    const SizedBox(height: 8),
                    if (_confirmRemoveCover)
                      _confirmRow(
                        'Remove this cover?',
                        'Remove cover',
                        _removeCover,
                        () => setState(() => _confirmRemoveCover = false),
                      )
                    else
                      DesktopToolbarPillButton(
                        label: 'Remove cover',
                        icon: Icons.close_rounded,
                        height: 30,
                        onPress:
                            _busy || _coverBusy || _frozen
                                ? null
                                : () =>
                                    setState(() => _confirmRemoveCover = true),
                      ),
                  ],
                  if (detail.isPublished) ...[
                    const SizedBox(height: 8),
                    Text(
                      'A new cover goes to ChessEver for review.',
                      style: _noteStyle(context),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _authorPhotoControls(detail),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _authorPhotoControls(PublisherBookDetail detail) {
    final photoUrl = detail.metadata.authorPhotoUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Author photo', style: _headingStyle(context)),
            SizedBox(width: 6),
            Text('Optional', style: _noteStyle(context)),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'A square photo of the author, shown with their name in Collections.',
          style: _noteStyle(context),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            if (_photoPreview != null)
              ClipOval(
                child: Image.memory(
                  _photoPreview!,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                ),
              )
            else if (photoUrl.trim().isNotEmpty)
              ClipOval(
                child: CachedNetworkImage(
                  imageUrl: photoUrl,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  errorWidget:
                      (_, _, _) => const SizedBox.square(dimension: 56),
                  imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                ),
              ),
            const SizedBox(width: 12),
            DesktopToolbarPillButton(
              label:
                  _photoBusy
                      ? 'Saving photo…'
                      : photoUrl.trim().isEmpty && _photoPreview == null
                      ? 'Choose photo'
                      : 'Replace photo',
              icon: Icons.person_outline_rounded,
              height: 30,
              busy: _photoBusy,
              onPress: _busy || _photoBusy || _frozen ? null : _pickAuthorPhoto,
            ),
          ],
        ),
        if (photoUrl.trim().isNotEmpty || _photoPreview != null) ...[
          const SizedBox(height: 8),
          if (_confirmRemovePhoto)
            _confirmRow(
              'Remove this author photo?',
              'Remove photo',
              _removeAuthorPhoto,
              () => setState(() => _confirmRemovePhoto = false),
            )
          else
            DesktopToolbarPillButton(
              label: 'Remove photo',
              icon: Icons.close_rounded,
              height: 30,
              onPress:
                  _busy || _photoBusy || _frozen
                      ? null
                      : () => setState(() => _confirmRemovePhoto = true),
            ),
        ],
      ],
    );
  }

  Widget _footer(PublisherBookDetail detail) {
    final message = _error ?? _notice;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: context.chessColors.foreground.withValues(alpha: 0.06),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child:
                _busy
                    ? DesktopLinearProgress(
                      minHeight: 2,
                      color: context.chessColors.accent,
                      backgroundColor: context.chessColors.accent.withValues(
                        alpha: 0.12,
                      ),
                    )
                    : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_busy || message != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _busy ? 'Saving…' : message!,
                      style: TextStyle(
                        color:
                            !_busy && _error != null
                                ? context.chessColors.error
                                : context.chessColors.secondary,
                        fontSize: 13,
                        height: 18 / 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    DesktopDialogButton(
                      label: 'Close',
                      tone: DesktopDialogButtonTone.ghost,
                      onPress:
                          _busy
                              ? null
                              : () => Navigator.of(context).pop(_changed),
                    ),
                    const SizedBox(width: 8),
                    DesktopDialogButton(
                      label: _busy ? 'Saving…' : 'Save details',
                      tone: DesktopDialogButtonTone.primary,
                      onPress: _busy || _frozen ? null : _saveDetails,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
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
    bool digitsOnly = false,
    bool denySpaces = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FTextFormField(
        controller: controller,
        enabled: !_busy && !_frozen,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (optional) ...[
              const SizedBox(width: 6),
              Text('Optional', style: _noteStyle(context)),
            ],
          ],
        ),
        hint: hint,
        maxLines: lines,
        minLines: lines == 1 ? 1 : lines,
        maxLength: limit,
        maxLengthEnforcement: MaxLengthEnforcement.enforced,
        counterBuilder: (_, current, max, focused) => const SizedBox.shrink(),
        keyboardType:
            digitsOnly
                ? TextInputType.number
                : lines > 1
                ? TextInputType.multiline
                : TextInputType.text,
        inputFormatters: [
          if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
          if (denySpaces) FilteringTextInputFormatter.deny(RegExp(r'[ \t]')),
        ],
        textCapitalization:
            digitsOnly || denySpaces
                ? TextCapitalization.none
                : TextCapitalization.sentences,
        onChange: (_) => setState(() {}),
      ),
    );
  }
}

/// A quiet line where the lifecycle actions would be: this collection is
/// with ChessEver, and there is nothing to press.
class _InReviewLine extends StatelessWidget {
  const _InReviewLine();

  @override
  Widget build(BuildContext context) =>
      Text('Waiting for ChessEver approval', style: _noteStyle(context));
}
