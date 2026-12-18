part of 'repertoire_opening_picker.dart';

const _phoneRowExtent = 56.0;

/// Touch presentation of the same tree, saved markers and ordered selection.
/// The board supplies a possible additional opening while search is closed.
extension _PhoneOpeningView on _RepertoireOpeningPickerState {
  Widget _phonePicker(
    BuildContext context, {
    required VoidCallback changeLine,
    required ValueChanged<OpeningSearchSuggestion> choose,
    required ValueChanged<String> fold,
  }) {
    final searching = _query.trim().isNotEmpty;
    final catalog = searching || !_phoneLine.canUndo;
    final matches = catalog ? null : _phoneLine.matches;
    final chosen = _chosen ?? (matches?.length == 1 ? matches![0] : null);
    final picks = {
      for (final item in _selected.values)
        RepertoireOpening(item.selection).id: item.selection,
    };
    if (!catalog && chosen != null && !_isSaved(chosen)) {
      picks.putIfAbsent(
        RepertoireOpening(chosen.selection).id,
        () => chosen.selection,
      );
    }
    final count = picks.length;
    final over = widget.room != null && count > widget.room!;
    final canSave = count > 0 && !over;
    final label = switch (count) {
      0 when !catalog && (matches?.length ?? 0) > 1 => 'Choose an opening',
      0 => 'Add openings',
      1 => 'Add 1 opening',
      _ => 'Add $count openings',
    };
    final hint =
        searching && !_searching
            ? (_noMatch
                ? 'No openings found'
                : 'Type at least $minimumOpeningSearchCharacters letters')
            : !catalog && matches == null
            ? 'No named opening yet. Keep playing or search.'
            : null;
    final section =
        catalog
            ? searching
                ? 'Openings'
                : 'All openings'
            : _phoneLine.retained
            ? 'Last matching openings'
            : 'Matching openings';
    final resultCount =
        catalog
            ? searching
                ? _rows.where((row) => row.matched).length
                : null
            : matches?.length;
    final cursor = _cursorIndex;
    return Focus(
      focusNode: _treeFocus,
      skipTraversal: true,
      onKeyEvent: catalog && hint == null ? _onKey : null,
      child: PhoneRepertoireEditor(
        title: 'Add Opening',
        line: _phoneLine,
        controller: _scroll,
        saveKey: 'repertoire-save-opening',
        saveLabel: label,
        onChanged: changeLine,
        onSave:
            canSave
                ? () => Navigator.of(context).pop(picks.values.toList())
                : null,
        note:
            _roomFull || over
                ? Text(
                  'The free plan keeps $freeRepertoireEntries entries. Premium keeps any number.',
                  textAlign: TextAlign.center,
                  style: RepertoireType.note(
                    context,
                  ).copyWith(color: context.chessColors.error),
                )
                : null,
        children: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DesktopSearchField(
                    key: _phoneSearch,
                    controller: _field,
                    focusNode: _fieldFocus,
                    hintText: 'Search openings or ECO',
                    onChanged: _onQueryChanged,
                    onEditingComplete: () {
                      _fieldFocus.unfocus();
                      if (searching && _searching && widget.room != 0) {
                        _submit();
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  if (hint != null)
                    Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: RepertoireType.note(context),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            section,
                            style: RepertoireType.heading(
                              context,
                            ).copyWith(fontSize: 16),
                          ),
                        ),
                        if (resultCount != null)
                          Text(
                            '$resultCount',
                            style: RepertoireType.count(context),
                          ),
                      ],
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          if (hint == null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              sliver:
                  catalog
                      ? SliverFixedExtentList.builder(
                        itemExtent: _phoneRowExtent,
                        itemCount: _rows.length,
                        itemBuilder: (_, index) {
                          final row = _rows[index];
                          final letter = row.volume;
                          if (letter != null)
                            return _phoneVolume(context, letter, fold);
                          return _phoneRow(
                            context,
                            row,
                            _treeFocus.hasPrimaryFocus && index == cursor,
                          );
                        },
                      )
                      : SliverList.builder(
                        itemCount: matches!.length,
                        itemBuilder:
                            (_, i) => _phoneMatch(
                              context,
                              matches[i],
                              chosen,
                              choose,
                            ),
                      ),
            ),
        ],
      ),
    );
  }

  Widget _phoneVolume(
    BuildContext context,
    String letter,
    ValueChanged<String> fold,
  ) {
    final name = EcoOpenings.getCategory(letter)?.name ?? letter;
    final expanded = !_collapsedVolumes.contains(letter);
    return DesktopTappable(
      key: ValueKey('repertoire-volume-$letter'),
      onPress: () => fold(letter),
      semanticsLabel: '${expanded ? 'Collapse' : 'Expand'} $name',
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: RepertoireType.body(context).copyWith(fontSize: 15),
            ),
          ),
          Text('${letter}00–${letter}99', style: RepertoireType.count(context)),
          SizedBox.square(
            dimension: 44,
            child: Icon(
              expanded ? FIcons.chevronDown : FIcons.chevronRight,
              size: 18,
              color: context.chessColors.secondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _phoneRow(BuildContext context, _Row row, bool cursor) {
    final item = row.suggestion!;
    final saved = _isSaved(item);
    final ticked = saved || _selected.containsKey(item.id);
    final path = item.hierarchyLabel.split(' › ');
    final title = path.last.isEmpty ? item.fullTitle : path.last;
    final after = repertoireAfterLine(item.movePath);
    final detail =
        saved
            ? 'In Repertoire'
            : !item.isAggregate || (!item.isFamily && row.depth > 0)
            ? (after?.endsWith(title) ?? false)
                ? null
                : after
            : row.depth == 0 && path.length > 1
            ? path.take(path.length - 1).join(' › ')
            : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cursor ? context.chessColors.hover : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: math.min(row.depth, 4) * 16.0),
        child: Row(
          children: [
            Expanded(
              child: DesktopTappable(
                key: ValueKey('repertoire-opening-${item.id}'),
                semanticsLabel: '${item.fullTitle}, ${item.codeLabel}',
                onPress: saved ? null : () => _toggleSelected(item),
                child: Row(
                  children: [
                    FCheckbox(
                      key: ValueKey('repertoire-opening-check-${item.id}'),
                      value: ticked,
                      enabled: !saved,
                      onChange: (_) => _toggleSelected(item),
                      style:
                          (style) => style.copyWith(
                            size: 20,
                            childPadding: EdgeInsets.zero,
                          ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label(
                            title,
                            lead: !_searching || row.matched,
                            saved: saved,
                          ),
                          if (detail != null)
                            Text(
                              detail,
                              style: RepertoireType.meta(context),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(item.codeLabel, style: RepertoireType.count(context)),
                  ],
                ),
              ),
            ),
            if (row.hasChildren)
              PhoneEventButton(
                key: ValueKey('repertoire-opening-toggle-${item.id}'),
                label:
                    '${row.expanded ? 'Collapse' : 'Expand'} ${item.fullTitle}',
                icon: Icon(
                  row.expanded ? FIcons.chevronDown : FIcons.chevronRight,
                  size: 18,
                ),
                onPress: () => _toggleExpanded(row),
              )
            else
              const SizedBox(width: 44),
          ],
        ),
      ),
    );
  }

  Widget _phoneMatch(
    BuildContext context,
    OpeningSearchSuggestion item,
    OpeningSearchSuggestion? chosen,
    ValueChanged<OpeningSearchSuggestion> choose,
  ) {
    final board = repertoireLineBoard(moves: item.movePath);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DesktopTappable(
        key: ValueKey('repertoire-match-${item.id}'),
        onPress: () => choose(item),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              RepertoireBoard(
                fen: board.fen,
                size: 72,
                lastMove: board.lastMove,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.hierarchyLabel,
                      style: RepertoireType.heading(context),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        item.codeLabel,
                        if (repertoireAfterLine(item.movePath)
                            case final after?)
                          after,
                      ].join(' · '),
                      style: RepertoireType.meta(context),
                    ),
                    if (_isSaved(item))
                      Text(
                        'In Repertoire',
                        style: RepertoireType.meta(context),
                      ),
                  ],
                ),
              ),
              if (chosen?.id == item.id && !_isSaved(item))
                Icon(
                  Icons.check_rounded,
                  semanticLabel: 'Selected',
                  size: 20,
                  color: context.chessColors.foreground,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
