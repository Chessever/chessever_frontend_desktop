/// "How readers get it": the author's offer and copy rules in the publish
/// dialog (CONTRACT §11). Every mode (free, Premium, free with Premium or
/// bought, sold, sold with an exclusive Premium price), a price from the
/// ladder, and who may copy or save the games and how much of a game a copy
/// holds. Saved on its own through the console route for this collection,
/// because Library publication never writes these (§2.5).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/collection_offer_publisher.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/repository/gamebase/collections/collection_price_ladder.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/theme/app_theme.dart';

/// What readers see for [settings], in the console's words: "Free",
/// "Premium", "\$9.99, free with Premium", "Sold, \$29.99",
/// "Sold, \$29.99 (\$19.99 with Premium)".
String collectionOfferSummary(CollectionOfferSettings settings) {
  String? price(int? tier) =>
      isCollectionLadderTier(tier) ? collectionTierLabel(tier!) : null;
  final full = price(settings.sentPriceTier);
  final member = price(settings.sentPremiumPriceTier);
  return switch (settings.mode) {
    CollectionMode.free => 'Free',
    CollectionMode.premium => 'Premium',
    CollectionMode.premiumOrPaid =>
      full == null ? 'Free with Premium' : '$full, free with Premium',
    CollectionMode.paid => full == null ? 'Sold' : 'Sold, $full',
    CollectionMode.paidDiscount =>
      full == null
          ? 'Sold'
          : member == null
          ? 'Sold, $full'
          : 'Sold, $full ($member with Premium)',
  };
}

/// What a buyer, a Premium member and a free reader may take off the board
/// under [rules], in one line for the author.
String collectionCopySummary(CollectionCopyRules rules) {
  // The §12 top switch first: while restricted, the stored groups decide
  // nothing yet.
  if (!rules.isOpen) return 'Nobody can copy the PGN. It stays in ChessEver.';
  if (rules.isPerGame) return 'Each game decides who may copy it.';
  final groups = rules.copy;
  final who = [
    if (groups.free) 'free readers',
    if (groups.premium) 'Premium members',
    if (groups.buyers) 'buyers',
  ];
  if (who.isEmpty) return 'Nobody can copy the PGN. It stays in ChessEver.';
  final names =
      who.length == 1
          ? who.first
          : '${who.sublist(0, who.length - 1).join(', ')} and ${who.last}';
  final what =
      rules.analysis == CollectionCopyLevel.moves
          ? 'the moves only'
          : 'the PGN with its analysis';
  return '${names[0].toUpperCase()}${names.substring(1)} can copy $what.';
}

/// Called after a save with what the console now holds, and whether the
/// mode or a price changed (a published book then went back to review).
typedef CollectionOfferSaved =
    void Function(CollectionOfferSettings settings, bool offerChanged);

class CollectionOfferFields extends ConsumerStatefulWidget {
  const CollectionOfferFields({
    super.key,
    required this.bookId,
    this.enabled = true,
    this.onSaved,
  });

  /// The collection the folder became. Null until its details were saved.
  final String? bookId;
  final bool enabled;
  final CollectionOfferSaved? onSaved;

  @override
  ConsumerState<CollectionOfferFields> createState() =>
      _CollectionOfferFieldsState();
}

class _CollectionOfferFieldsState extends ConsumerState<CollectionOfferFields> {
  CollectionOfferSettings? _saved;
  CollectionOfferSettings? _draft;
  bool _loading = false;
  bool _saving = false;
  String? _loadError;
  bool _blocked = false;
  String? _error;
  String? _notice;

  /// Bumped whenever the draft is replaced from outside the selects, so
  /// they show the new value.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(CollectionOfferFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookId != widget.bookId) unawaited(_load());
  }

  Future<void> _load() async {
    final id = widget.bookId;
    final publisher = ref.read(collectionOfferPublisherProvider);
    if (id == null || !publisher.isConfigured) return;
    setState(() {
      _loading = true;
      _loadError = null;
      _blocked = false;
    });
    try {
      final settings = await publisher.load(id);
      if (!mounted) return;
      setState(() {
        _saved = settings;
        _draft = settings;
        _generation++;
      });
    } on CollectionOfferException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _blocked = e.notAllowed || e.unavailable;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _loadError =
                "Couldn't load how this collection is offered. Retry when connected.",
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _edit(CollectionOfferSettings next) => setState(() {
    _draft = next;
    _error = null;
    _notice = null;
  });

  /// Applies [change] to the draft as it is now, so two edits before the
  /// next frame never undo each other.
  void _update(
    CollectionOfferSettings Function(CollectionOfferSettings draft) change,
  ) {
    final draft = _draft;
    if (draft != null) _edit(change(draft));
  }

  /// The §12 top switch. Closing it keeps every stored choice (groups,
  /// scope, per-game access) exactly as it was; it only stops readers.
  void _setPgnAccess(CollectionPgnAccess access) => _update(
    (draft) =>
        draft.copyWith(copyRules: draft.copyRules.copyWith(access: access)),
  );

  /// Where an open collection decides who may copy.
  void _setCopyScope(CollectionCopyScope scope) => _update(
    (draft) =>
        draft.copyWith(copyRules: draft.copyRules.copyWith(scope: scope)),
  );

  void _pickMode(CollectionMode mode) {
    final draft = _draft;
    if (draft == null || draft.mode == mode) return;
    var price = draft.priceTier;
    var member = draft.premiumPriceTier;
    if (mode.isPaid && !isCollectionLadderTier(price)) price = null;
    if (mode.hasPremiumPrice &&
        price != null &&
        member != null &&
        member >= price) {
      member = null;
    }
    _edit(
      draft.copyWith(
        mode: mode,
        priceTier: () => price,
        premiumPriceTier: () => member,
      ),
    );
  }

  Future<void> _save() async {
    final id = widget.bookId;
    final before = _saved;
    final after = _draft;
    if (id == null || before == null || after == null || _saving) return;
    final offerChanged = !after.sameOfferAs(before);
    // Only an offer the author changed is checked: a book left on a sold
    // mode while selling is closed still takes new copy rules.
    final problem = offerChanged ? after.problem : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final saved = await ref
          .read(collectionOfferPublisherProvider)
          .save(id, before: before, after: after);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _draft = saved;
        _generation++;
        _notice =
            offerChanged && before.isPublished
                ? 'Saved. ChessEver reviews the new offer before readers see '
                    'it again.'
                : offerChanged
                ? 'Saved. ChessEver reviews it with the collection.'
                : 'Saved. The copy rules apply now.';
      });
      widget.onSaved?.call(saved, offerChanged);
    } on CollectionOfferException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        // The copy rules went through before the offer was refused: they
        // are saved now, and the offer change stays in the draft.
        if (e.copyRulesSaved) {
          _saved = before.copyWith(copyRules: after.copyRules);
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error =
                  "Couldn't save. Your choices are still here. Retry when connected.",
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final publisher = ref.watch(collectionOfferPublisherProvider);
    // A build that cannot reach the console (no account, a test proxy) has
    // nothing to offer here; the rest of the dialog works as before.
    if (!publisher.isConfigured) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('collection-offer-fields'),
      padding: const EdgeInsets.only(top: 8, bottom: 20),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: context.chessColors.foreground.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'How readers get it',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 15,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Who reads it, what it costs, and who may take the PGN off the '
              'board. ChessEver approves every collection before readers see it.',
              style: _hintStyle(context),
            ),
            const SizedBox(height: 14),
            ..._content(),
          ],
        ),
      ),
    );
  }

  List<Widget> _content() {
    if (widget.bookId == null) {
      return [
        Text(
          'Save the collection once to choose how it is offered and who may '
          'copy its games.',
          style: _hintStyle(context),
        ),
      ];
    }
    if (_loading && _draft == null) {
      return [Text('Loading…', style: _hintStyle(context))];
    }
    final draft = _draft;
    final saved = _saved;
    if (draft == null || saved == null) {
      return [
        Text(_loadError ?? '', style: _hintStyle(context)),
        if (!_blocked) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: DesktopDialogButton(
              label: 'Retry',
              onPress: () => unawaited(_load()),
            ),
          ),
        ],
      ];
    }
    final enabled = widget.enabled && !_saving;
    final modes = [
      for (final mode in kCollectionOfferModes)
        if (!mode.isPaid || draft.paidEnabled || saved.mode == mode) mode,
    ];
    final offerChanged = !draft.sameOfferAs(saved);
    final changed = offerChanged || draft.copyRules != saved.copyRules;
    final tiers = collectionLadderTiers;
    final price = draft.priceTier;
    return [
      _Label('Who reads it'),
      const SizedBox(height: 8),
      for (final mode in modes)
        _ChoiceRow(
          key: ValueKey('collection-offer-mode-${mode.apiValue}'),
          title: collectionOfferModeLabel(mode),
          detail: collectionOfferModeDetail(mode),
          selected: draft.mode == mode,
          enabled: enabled && (!mode.isPaid || draft.paidEnabled),
          onSelect: () => _pickMode(mode),
        ),
      if (!draft.paidEnabled) ...[
        const SizedBox(height: 4),
        Text(
          'Selling collections is not open yet. Free and Premium are '
          'available now.',
          key: const ValueKey('collection-offer-paid-closed'),
          style: _hintStyle(context),
        ),
      ],
      if (draft.mode.isPaid) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 200,
              child: FSelect<int>(
                key: ValueKey('collection-offer-price-$_generation'),
                label: const Text('Price'),
                hint: 'Choose a price',
                enabled: enabled,
                initialValue: price,
                onChange: (tier) {
                  if (tier == null) return;
                  _update((draft) {
                    final member = draft.premiumPriceTier;
                    return draft.copyWith(
                      priceTier: () => tier,
                      premiumPriceTier:
                          () => member != null && member < tier ? member : null,
                    );
                  });
                },
                items: {for (final t in tiers) collectionTierLabel(t): t},
              ),
            ),
            if (draft.mode.hasPremiumPrice)
              SizedBox(
                width: 200,
                child: FSelect<int>(
                  key: ValueKey(
                    'collection-offer-premium-price-$_generation-$price',
                  ),
                  label: const Text('Premium price'),
                  hint:
                      price == null ? 'Choose the price first' : 'Lower price',
                  enabled: enabled && price != null && price > 1,
                  initialValue: draft.premiumPriceTier,
                  onChange: (tier) {
                    if (tier == null) return;
                    _update(
                      (draft) => draft.copyWith(premiumPriceTier: () => tier),
                    );
                  },
                  items: {
                    for (final t in tiers)
                      if (price != null && t < price) collectionTierLabel(t): t,
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Prices in US dollars. Buyers keep it for good; a new price applies '
          'to new sales only.',
          style: _hintStyle(context),
        ),
      ],
      const SizedBox(height: 10),
      Text(
        'Readers see: ${collectionOfferSummary(draft)}',
        key: const ValueKey('collection-offer-summary'),
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 20),
      _Label('Copy and save'),
      const SizedBox(height: 4),
      Text(
        'The PGN is what you protect. Choose who may copy or export it, and '
        'who may save the games to their Library.',
        style: _hintStyle(context),
      ),
      const SizedBox(height: 10),
      _Label('PGN access'),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SizedBox(
            width: 220,
            child: _ChoiceRow(
              key: const ValueKey('collection-offer-access-restricted'),
              title: 'Restricted',
              detail:
                  'Nobody but you or ChessEver copies, exports or saves '
                  'the games.',
              selected: !draft.copyRules.isOpen,
              enabled: enabled,
              onSelect: () => _setPgnAccess(CollectionPgnAccess.restricted),
            ),
          ),
          SizedBox(
            width: 220,
            child: _ChoiceRow(
              key: const ValueKey('collection-offer-access-open'),
              title: 'Open',
              detail: 'Choose who may copy and save below.',
              selected: draft.copyRules.isOpen,
              enabled: enabled,
              onSelect: () => _setPgnAccess(CollectionPgnAccess.open),
            ),
          ),
        ],
      ),
      if (draft.copyRules.isOpen) ...[
        const SizedBox(height: 12),
        _Label('Who decides'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 220,
              child: _ChoiceRow(
                key: const ValueKey('collection-offer-scope-collection'),
                title: 'Whole collection',
                detail: 'The copy choices below apply to every game.',
                selected:
                    draft.copyRules.scope == CollectionCopyScope.collection,
                enabled: enabled,
                onSelect: () => _setCopyScope(CollectionCopyScope.collection),
              ),
            ),
            SizedBox(
              width: 220,
              child: _ChoiceRow(
                key: const ValueKey('collection-offer-scope-pergame'),
                title: 'Each game',
                detail: 'Choose who may copy each game below.',
                selected: draft.copyRules.scope == CollectionCopyScope.perGame,
                enabled: enabled,
                onSelect: () => _setCopyScope(CollectionCopyScope.perGame),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      if (!draft.copyRules.isOpen)
        Text(
          'Open the PGN to choose who may copy or save its games.',
          key: const ValueKey('collection-offer-access-closed'),
          style: _hintStyle(context),
        )
      else if (!draft.copyRules.isPerGame)
        _GroupsRow(
          key: const ValueKey('collection-offer-copy'),
          title: 'Copy games',
          groups: draft.copyRules.copy,
          enabled: enabled,
          sold: draft.mode.isPaid,
          onChanged:
              (groups) => _update(
                (draft) => draft.copyWith(
                  copyRules: draft.copyRules.copyWith(copy: groups),
                ),
              ),
        ),
      if (draft.copyRules.isOpen) ...[
        const SizedBox(height: 10),
        _GroupsRow(
          key: const ValueKey('collection-offer-save'),
          title: 'Save to Library',
          groups: draft.copyRules.save,
          enabled: enabled,
          sold: draft.mode.isPaid,
          onChanged:
              (groups) => _update(
                (draft) => draft.copyWith(
                  copyRules: draft.copyRules.copyWith(save: groups),
                ),
              ),
        ),
      ],
      const SizedBox(height: 12),
      _Label('A copy includes'),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final level in const [
            CollectionCopyLevel.full,
            CollectionCopyLevel.moves,
          ])
            SizedBox(
              width: 220,
              child: _ChoiceRow(
                key: ValueKey('collection-offer-analysis-${level.wireName}'),
                title:
                    level == CollectionCopyLevel.full
                        ? 'Moves and analysis'
                        : 'Moves only',
                detail:
                    level == CollectionCopyLevel.full
                        ? 'Comments, variations and marks'
                        : 'No comments, variations or marks',
                selected: draft.copyRules.analysis == level,
                enabled: enabled,
                onSelect:
                    () => _update(
                      (draft) => draft.copyWith(
                        copyRules: draft.copyRules.copyWith(analysis: level),
                      ),
                    ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        collectionCopySummary(draft.copyRules),
        key: const ValueKey('collection-offer-copy-summary'),
        style: _hintStyle(context),
      ),
      const SizedBox(height: 14),
      _GameCopyList(
        bookId: widget.bookId!,
        bookLevel: saved.copyRules.analysis,
        enabled: widget.enabled,
        // Per-game who (CONTRACT §12) only while the draft is open and
        // decides per game; otherwise the stored values are left alone.
        showAccess: draft.copyRules.isPerGame,
      ),
      const SizedBox(height: 16),
      if (offerChanged && saved.isPublished) ...[
        Container(
          key: const ValueKey('collection-offer-review-note'),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: context.chessColors.accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: context.chessColors.accent.withValues(alpha: 0.3),
            ),
          ),
          child: Text(
            'This collection is live. Changing who reads it or its price '
            'takes it out of Collections until ChessEver approves it again. '
            'Buyers keep their copy. Copy and save changes apply at once.',
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (_error != null || _notice != null) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            _error ?? _notice!,
            style: TextStyle(
              color:
                  _error != null
                      ? context.chessColors.error
                      : context.chessColors.secondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
      Align(
        alignment: Alignment.centerRight,
        child: Wrap(
          spacing: 8,
          children: [
            if (changed)
              DesktopDialogButton(
                label: 'Undo changes',
                tone: DesktopDialogButtonTone.ghost,
                onPress:
                    _saving
                        ? null
                        : () => setState(() {
                          _draft = saved;
                          _generation++;
                          _error = null;
                        }),
              ),
            DesktopDialogButton(
              key: const ValueKey('collection-offer-save-button'),
              label:
                  _saving
                      ? 'Saving…'
                      : offerChanged && saved.isPublished
                      ? 'Save and send for review'
                      : 'Save how readers get it',
              tone: DesktopDialogButtonTone.primary,
              onPress:
                  changed && enabled && widget.bookId != null
                      ? () => unawaited(_save())
                      : null,
            ),
          ],
        ),
      ),
    ];
  }
}

TextStyle _hintStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground.withValues(alpha: 0.6),
  fontSize: 12,
  height: 1.5,
);

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: context.chessColors.foreground,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// One choice of a single-choice list: a radio mark, a title and the line
/// that says what it means. The selected row wears the accent tint of a
/// selected sidebar item.
class _ChoiceRow extends StatefulWidget {
  const _ChoiceRow({
    super.key,
    required this.title,
    required this.detail,
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final String title;
  final String detail;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelect;

  @override
  State<_ChoiceRow> createState() => _ChoiceRowState();
}

class _ChoiceRowState extends State<_ChoiceRow> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final enabled = widget.enabled;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        enabled: enabled,
        button: true,
        label: '${widget.title}. ${widget.detail}',
        excludeSemantics: true,
        child: FocusableActionDetector(
          enabled: enabled,
          onShowHoverHighlight: (v) => setState(() => _lit = v),
          onShowFocusHighlight: (v) => setState(() => _lit = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onSelect();
                return null;
              },
            ),
          },
          child: CursorAware(
            mode: CursorMode.hover,
            enabled: enabled,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? widget.onSelect : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color:
                      selected
                          ? context.chessColors.accent.withValues(
                            alpha: _lit ? 0.16 : 0.10,
                          )
                          : _lit && enabled
                          ? context.chessColors.hover
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        selected
                            ? context.chessColors.accent.withValues(alpha: 0.35)
                            : context.chessColors.divider,
                  ),
                ),
                child: Opacity(
                  opacity: enabled ? 1 : 0.45,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          selected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 16,
                          color:
                              selected
                                  ? context.chessColors.accent
                                  : context.chessColors.secondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: TextStyle(
                                color:
                                    selected
                                        ? context.chessColors.accent
                                        : context.chessColors.foreground,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.detail,
                              style: TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Copy games" or "Save to Library": one checkbox per reader group.
class _GroupsRow extends StatelessWidget {
  const _GroupsRow({
    super.key,
    required this.title,
    required this.groups,
    required this.enabled,
    required this.sold,
    required this.onChanged,
  });

  final String title;
  final CollectionActionGroups groups;
  final bool enabled;

  /// Whether the collection has buyers at all.
  final bool sold;
  final ValueChanged<CollectionActionGroups> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget box(String label, bool value, CollectionActionGroups next) =>
        FCheckbox(
          label: Text(label),
          value: value,
          enabled: enabled,
          onChange: (_) => onChanged(next),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            box(
              'Free readers',
              groups.free,
              CollectionActionGroups(
                free: !groups.free,
                premium: groups.premium,
                buyers: groups.buyers,
              ),
            ),
            box(
              'Premium members',
              groups.premium,
              CollectionActionGroups(
                free: groups.free,
                premium: !groups.premium,
                buyers: groups.buyers,
              ),
            ),
            box(
              sold ? 'Buyers' : 'Buyers (only for sold collections)',
              groups.buyers,
              CollectionActionGroups(
                free: groups.free,
                premium: groups.premium,
                buyers: !groups.buyers,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One game's choice in the per-game Copy control (CONTRACT §10.3).
enum CollectionGameCopyChoice {
  /// No entry of its own: the game follows the book's level.
  bookDefault,
  full,
  moves,
  none;

  /// The level written to `gameCopy`; null removes the game's entry.
  CollectionCopyLevel? get level => switch (this) {
    bookDefault => null,
    full => CollectionCopyLevel.full,
    moves => CollectionCopyLevel.moves,
    none => CollectionCopyLevel.none,
  };

  static CollectionGameCopyChoice of(CollectionCopyLevel? override) =>
      switch (override) {
        null => bookDefault,
        CollectionCopyLevel.full => full,
        CollectionCopyLevel.moves => moves,
        CollectionCopyLevel.none => none,
      };
}

/// The console's words for a copy level.
String collectionCopyLevelLabel(CollectionCopyLevel level) => switch (level) {
  CollectionCopyLevel.full => 'Moves and analysis',
  CollectionCopyLevel.moves => 'Moves only',
  CollectionCopyLevel.none => 'Not copyable',
};

/// The console's words for who may copy one game (CONTRACT §12).
String collectionGameAccessLabel(CollectionGameAccess access) =>
    switch (access) {
      CollectionGameAccess.restricted => 'Restricted',
      CollectionGameAccess.buyers => 'Buyers',
      CollectionGameAccess.everyone => 'Everyone',
    };

/// The per-game access options, in order, by their label.
Map<String, CollectionGameAccess> collectionGameAccessChoices() => {
  for (final access in CollectionGameAccess.values)
    collectionGameAccessLabel(access): access,
};

/// The per-game Copy options, in order, by their label: the book default
/// first, naming what it is now ("Book default (Moves only)").
Map<String, CollectionGameCopyChoice> collectionGameCopyChoices(
  CollectionCopyLevel bookLevel,
) => {
  for (final choice in CollectionGameCopyChoice.values)
    collectionGameCopyChoiceLabel(choice, bookLevel): choice,
};

String collectionGameCopyChoiceLabel(
  CollectionGameCopyChoice choice,
  CollectionCopyLevel bookLevel,
) =>
    choice.level == null
        ? 'Book default (${collectionCopyLevelLabel(bookLevel)})'
        : collectionCopyLevelLabel(choice.level!);

/// "Single games": what a copy of each game holds, one game at a time or
/// several at once. Each change is saved at once, in a body holding only
/// `gameCopy`, so a live book stays live (§10.2).
class _GameCopyList extends ConsumerStatefulWidget {
  const _GameCopyList({
    required this.bookId,
    required this.bookLevel,
    required this.enabled,
    this.showAccess = false,
  });

  final String bookId;

  /// The book's own level (`copyRules.analysis`) as saved.
  final CollectionCopyLevel bookLevel;
  final bool enabled;

  /// Whether each game also says who may copy it (CONTRACT §12: the draft
  /// is open and decides per game). While false no access control shows
  /// and no `gameAccess` is ever written from here, so the stored
  /// per-game values ride through unchanged.
  final bool showAccess;

  @override
  ConsumerState<_GameCopyList> createState() => _GameCopyListState();
}

class _GameCopyListState extends ConsumerState<_GameCopyList> {
  List<CollectionGameCopyRow>? _rows;
  final Set<String> _selected = {};
  CollectionGameCopyChoice? _bulk;
  CollectionGameAccess? _bulkAccess;
  bool _loading = false;
  bool _working = false;
  String? _error;
  String? _notice;

  /// Bumped when the rows change from outside a select, so each shows its
  /// game's value again.
  int _generation = 0;

  @override
  void didUpdateWidget(_GameCopyList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookId != widget.bookId) {
      setState(() {
        _rows = null;
        _selected.clear();
        _error = null;
        _notice = null;
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      final rows = await ref
          .read(collectionOfferPublisherProvider)
          .listGames(widget.bookId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _selected.removeWhere((id) => !rows.any((row) => row.id == id));
        _generation++;
      });
    } on CollectionOfferException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = "Couldn't load the games. Retry when connected.",
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _apply(
    Iterable<String> ids,
    CollectionGameCopyChoice choice,
  ) async {
    final targets = ids.toSet();
    if (targets.isEmpty || _working) return;
    setState(() {
      _working = true;
      _error = null;
      _notice = null;
    });
    try {
      await ref
          .read(collectionOfferPublisherProvider)
          .setGameCopy(widget.bookId, targets, choice.level);
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final row in _rows ?? const <CollectionGameCopyRow>[])
            targets.contains(row.id) ? row.withOverride(choice.level) : row,
        ];
        _generation++;
        _notice =
            targets.length == 1
                ? 'Saved. It applies now.'
                : 'Saved for ${targets.length} games. It applies now.';
      });
    } on CollectionOfferException catch (e) {
      if (mounted) _applyFailed(e.message, targets.length);
    } catch (_) {
      if (mounted) {
        _applyFailed(
          "Couldn't save the games' copy. Retry when connected.",
          targets.length,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// Who may copy [ids], saved at once in bodies holding only
  /// `gameAccess`, like [_apply] for the copy level.
  Future<void> _applyAccess(
    Iterable<String> ids,
    CollectionGameAccess access,
  ) async {
    final targets = ids.toSet();
    if (targets.isEmpty || _working) return;
    setState(() {
      _working = true;
      _error = null;
      _notice = null;
    });
    try {
      await ref
          .read(collectionOfferPublisherProvider)
          .setGameAccess(widget.bookId, targets, access);
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final row in _rows ?? const <CollectionGameCopyRow>[])
            targets.contains(row.id) ? row.withAccess(access) : row,
        ];
        _generation++;
        _notice =
            targets.length == 1
                ? 'Saved. It applies now.'
                : 'Saved for ${targets.length} games. It applies now.';
      });
    } on CollectionOfferException catch (e) {
      if (mounted) _applyFailed(e.message, targets.length);
    } catch (_) {
      if (mounted) {
        _applyFailed(
          "Couldn't save who may copy the games. Retry when connected.",
          targets.length,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// A refused save. Over [kCollectionGameCopyMax] games it went in several
  /// requests, and the first may have been saved: the list is read again
  /// (Retry) rather than shown as it was.
  void _applyFailed(String message, int count) {
    setState(() {
      _error = message;
      _generation++;
      if (count > kCollectionGameCopyMax) {
        _rows = null;
        _selected.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final enabled = widget.enabled && !_working;
    final choices = collectionGameCopyChoices(widget.bookLevel);
    return Column(
      key: const ValueKey('collection-game-copy'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Label('Single games'),
        const SizedBox(height: 4),
        Text(
          widget.showAccess
              ? 'A game can hold more or less than the book, and who may '
                  'copy it can be its own too. A game with no choice '
                  'stays restricted.'
              : 'A game can hold more or less than the book: keep one game '
                  'back, or let one go with its analysis. Who may copy '
                  'stays as above.',
          style: _hintStyle(context),
        ),
        const SizedBox(height: 8),
        if (rows == null)
          Align(
            alignment: Alignment.centerLeft,
            child: DesktopDialogButton(
              key: const ValueKey('collection-game-copy-load'),
              label:
                  _loading
                      ? 'Loading…'
                      : _error == null
                      ? 'Choose per game'
                      : 'Retry',
              onPress:
                  widget.enabled && !_loading ? () => unawaited(_load()) : null,
            ),
          )
        else if (rows.isEmpty)
          Text('This collection has no games yet.', style: _hintStyle(context))
        else ...[
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FCheckbox(
                key: const ValueKey('collection-game-copy-all'),
                label: Text(
                  _selected.isEmpty
                      ? 'Select all'
                      : '${_selected.length} selected',
                ),
                value: _selected.length == rows.length,
                enabled: enabled,
                onChange:
                    (all) => setState(() {
                      _selected.clear();
                      if (all) _selected.addAll(rows.map((row) => row.id));
                    }),
              ),
              SizedBox(
                width: 240,
                child: FSelect<CollectionGameCopyChoice>(
                  key: ValueKey('collection-game-copy-bulk-$_generation'),
                  hint: 'Copy for the selected games',
                  enabled: enabled && _selected.isNotEmpty,
                  initialValue: _bulk,
                  onChange: (choice) => setState(() => _bulk = choice),
                  items: choices,
                ),
              ),
              DesktopDialogButton(
                key: const ValueKey('collection-game-copy-apply'),
                label: 'Apply',
                onPress:
                    enabled && _selected.isNotEmpty && _bulk != null
                        ? () => unawaited(_apply(_selected, _bulk!))
                        : null,
              ),
            ],
          ),
          if (widget.showAccess) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: FSelect<CollectionGameAccess>(
                    key: ValueKey('collection-game-access-bulk-$_generation'),
                    hint: 'Who may copy the selected games',
                    enabled: enabled && _selected.isNotEmpty,
                    initialValue: _bulkAccess,
                    onChange: (access) => setState(() => _bulkAccess = access),
                    items: collectionGameAccessChoices(),
                  ),
                ),
                DesktopDialogButton(
                  key: const ValueKey('collection-game-access-apply'),
                  label: 'Apply',
                  onPress:
                      enabled && _selected.isNotEmpty && _bulkAccess != null
                          ? () =>
                              unawaited(_applyAccess(_selected, _bulkAccess!))
                          : null,
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                return _GameCopyRow(
                  key: ValueKey('collection-game-copy-row-${row.id}'),
                  row: row,
                  generation: _generation,
                  bookLevel: widget.bookLevel,
                  choices: choices,
                  selected: _selected.contains(row.id),
                  enabled: enabled,
                  onSelected:
                      (on) => setState(() {
                        if (on) {
                          _selected.add(row.id);
                        } else {
                          _selected.remove(row.id);
                        }
                      }),
                  onChoice: (choice) => unawaited(_apply([row.id], choice)),
                  showAccess: widget.showAccess,
                  onAccess:
                      (access) => unawaited(_applyAccess([row.id], access)),
                );
              },
            ),
          ),
        ],
        if (_error != null || _notice != null) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              _error ?? _notice!,
              style: TextStyle(
                color:
                    _error != null
                        ? context.chessColors.error
                        : context.chessColors.secondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One game: a box to select it, who played, its Copy control, and (while
/// the draft decides per game) who may copy it.
class _GameCopyRow extends StatelessWidget {
  const _GameCopyRow({
    super.key,
    required this.row,
    required this.generation,
    required this.bookLevel,
    required this.choices,
    required this.selected,
    required this.enabled,
    required this.onSelected,
    required this.onChoice,
    this.showAccess = false,
    this.onAccess,
  });

  final CollectionGameCopyRow row;
  final int generation;
  final CollectionCopyLevel bookLevel;
  final Map<String, CollectionGameCopyChoice> choices;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onSelected;
  final ValueChanged<CollectionGameCopyChoice> onChoice;
  final bool showAccess;
  final ValueChanged<CollectionGameAccess>? onAccess;

  @override
  Widget build(BuildContext context) {
    final card = row.card;
    final players = '${card.white.name} - ${card.black.name}';
    final detail = [
      if (card.result.trim().isNotEmpty && card.result != '*') card.result,
      if ((card.event ?? '').trim().isNotEmpty) card.event!.trim(),
    ].join(', ');
    final current = CollectionGameCopyChoice.of(row.copyOverride);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          FCheckbox(
            value: selected,
            enabled: enabled,
            semanticsLabel: 'Select $players',
            onChange: onSelected,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  players,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _hintStyle(context),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 240,
            child: FSelect<CollectionGameCopyChoice>(
              key: ValueKey(
                'collection-game-copy-${row.id}-${current.name}-$generation',
              ),
              hint: 'Copy',
              enabled: enabled,
              initialValue: current,
              onChange: (choice) {
                if (choice != null && choice != current) onChoice(choice);
              },
              items: choices,
            ),
          ),
          if (showAccess) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 200,
              child: FSelect<CollectionGameAccess>(
                key: ValueKey(
                  'collection-game-access-${row.id}-${row.effectiveAccess.name}-$generation',
                ),
                hint: 'Who may copy',
                enabled: enabled,
                initialValue: row.effectiveAccess,
                onChange: (access) {
                  if (access != null && access != row.effectiveAccess) {
                    onAccess?.call(access);
                  }
                },
                items: collectionGameAccessChoices(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
