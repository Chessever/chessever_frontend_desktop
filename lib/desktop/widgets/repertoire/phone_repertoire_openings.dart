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
    // As on the phone, a board with one named opening offers it without a
    // tap, while nothing else is ticked.
    final auto =
        matches?.length == 1 && !_pending && !_isSaved(matches![0])
            ? matches[0]
            : null;
    final count = _selected.length + (auto == null ? 0 : 1);
    final left = _roomLeft;
    final over = left != null && auto != null && left < 1;
    final canSave = (count > 0 || _removing.isNotEmpty) && !over && !_saving;
    final label =
        auto != null
            ? 'Add 1 opening'
            : !_pending && !catalog && (matches?.length ?? 0) > 1
            ? 'Choose openings'
            : _saveLabel;
    void save() {
      if (auto != null) _selected[_repId(auto)] = auto;
      if (_editable) {
        unawaited(_submit());
      } else {
        Navigator.of(
          context,
        ).pop([for (final item in _selected.values) item.selection]);
      }
    }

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
    // Select all ticks every search match, or every opening the board
    // matches.
    final selectable =
        hint != null
            ? const <OpeningSearchSuggestion>[]
            : catalog
            ? (_searching
                ? _selectableMatches
                : const <OpeningSearchSuggestion>[])
            : [
              for (var i = 0; i < matches!.length; i++)
                if (_canTick(matches[i]) && !_ticked(matches[i])) matches[i],
            ];
    final cursor = _cursorIndex;
    return Focus(
      focusNode: _treeFocus,
      skipTraversal: true,
      onKeyEvent: catalog && hint == null ? _onKey : null,
      child: PhoneRepertoireEditor(
        title: _editable && _saved.isNotEmpty ? 'Edit Openings' : 'Add Opening',
        line: _phoneLine,
        controller: _scroll,
        saveKey: 'repertoire-save-opening',
        saveLabel: label,
        onChanged: changeLine,
        onSave: canSave ? save : null,
        note: _phoneNote(over),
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
                        if (selectable.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          DesktopDialogButton(
                            key: const ValueKey(
                              'repertoire-opening-select-all',
                            ),
                            label: 'Select all',
                            tone: DesktopDialogButtonTone.ghost,
                            onPress:
                                _saving ? null : () => _selectAll(selectable),
                          ),
                        ],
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
                          if (letter != null) {
                            return _phoneVolume(context, letter, fold);
                          }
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
                            (_, i) => _phoneMatch(context, matches[i], choose),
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
    final name = _sectionName(letter);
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
          Text(
            letter == _savedSection
                ? '${_saved.length}'
                : '${letter}00–${letter}99',
            style: RepertoireType.count(context),
          ),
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
    final ticked = _ticked(item);
    final removing = _isRemoving(item);
    final failed = _failedIds.contains(_repId(item));
    final path = item.hierarchyLabel.split(' › ');
    final title = path.last.isEmpty ? item.fullTitle : path.last;
    final after = repertoireAfterLine(item.movePath);
    final detail =
        failed
            ? 'Not saved'
            : removing
            ? 'Will be removed'
            : saved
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
                onPress: _canTick(item) ? () => _toggleSelected(item) : null,
                child: Row(
                  children: [
                    FCheckbox(
                      key: ValueKey('repertoire-opening-check-${item.id}'),
                      value: ticked,
                      enabled: _canTick(item),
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
                            saved: saved && !_editable,
                            struck: removing,
                          ),
                          if (detail != null)
                            Text(
                              detail,
                              style:
                                  failed || removing
                                      ? RepertoireType.meta(context).copyWith(
                                        color: context.chessColors.error,
                                      )
                                      : RepertoireType.meta(context),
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
    ValueChanged<OpeningSearchSuggestion> choose,
  ) {
    final board = repertoireLineBoard(moves: item.movePath);
    final saved = _isSaved(item);
    final ticked = _ticked(item);
    final status = _rowStatus(item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DesktopTappable(
        key: ValueKey('repertoire-match-${item.id}'),
        onPress: _canTick(item) ? () => choose(item) : null,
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
                    if (status != null) status,
                  ],
                ),
              ),
              if (ticked && (!saved || _editable))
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

  /// Above the save button: the last save's result with its Undo, the free
  /// plan's limit, or what is ticked.
  Widget? _phoneNote(bool over) {
    final error = _error;
    if (error != null) {
      return Text(
        error,
        key: const ValueKey('repertoire-opening-error'),
        textAlign: TextAlign.center,
        style: RepertoireType.note(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    if (_roomFull || over) {
      return Text(
        'The free plan keeps $freeRepertoireEntries entries. Premium keeps any number.',
        textAlign: TextAlign.center,
        style: RepertoireType.note(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    final note = _note;
    if (note != null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: RepertoireAddedNote(note)),
          if (_lastRemoved.isNotEmpty) ...[
            const SizedBox(width: 8),
            DesktopDialogButton(
              key: const ValueKey('repertoire-opening-undo'),
              label: 'Undo',
              tone: DesktopDialogButtonTone.ghost,
              onPress: _saving ? null : _undoRemove,
            ),
          ],
        ],
      );
    }
    if (_editable && _pending) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              _pendingText,
              textAlign: TextAlign.center,
              style: RepertoireType.count(context),
            ),
          ),
          const SizedBox(width: 8),
          DesktopDialogButton(
            key: const ValueKey('repertoire-opening-clear'),
            label: 'Clear',
            tone: DesktopDialogButtonTone.ghost,
            onPress: _saving ? null : _clearPending,
          ),
        ],
      );
    }
    return null;
  }
}
