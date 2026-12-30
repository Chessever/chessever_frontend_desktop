part of 'player_workspace_pane.dart';

/// The profile's Games tab. Keep the path, not a list index, so a source
/// finishing its download cannot quietly switch the reader to another account.
class _PhonePrepGames extends HookConsumerWidget {
  const _PhonePrepGames({required this.tab});

  final _GamesTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = _statsSources(context, tab.player);
    final source =
        sources.where((s) => s.path == tab.preferredSourcePath).firstOrNull ??
        sources.firstOrNull;
    final save = useMemoized(LocalChessFilesViewController.new, [
      source?.path,
      tab.filterNonce,
    ]);
    useEffect(() => save.dispose, [save]);
    if (source == null) {
      final manage = tab.onGoToAccounts;
      return manage != null
          ? _PrepNeedsGames(onSources: manage)
          : const Center(child: Text('No games yet'));
    }

    void chooseSource() => showPhoneEventSheet(context, [
      for (final entry in sources)
        PhoneEventAction(
          label: '${entry.description} · ${entry.gameCount}',
          selected: entry.path == source.path,
          onPress: () => tab.onChooseSource?.call(entry.path),
        ),
      if (tab.onGoToAccounts != null)
        PhoneEventAction(
          label: 'Manage sources',
          icon: FIcons.settings,
          onPress: tab.onGoToAccounts!,
        ),
    ]);

    return _EmbeddedLocalGames(
      key: ValueKey((source.path, tab.filterNonce)),
      path: source.path,
      revision: source.gameCount,
      initialFilter: tab.gamesFilter,
      onFilterChanged: tab.onFilterChanged,
      playerFideId: tab.player.fideId,
      playerAliases: _statsAliases(tab.player),
      unclassifiedTimeControl: source.unclassifiedTimeControlCategory,
      controller: save,
      phonePrep: PhonePrepToolbar(
        label: source.label,
        event: tab.event,
        clearEvent: tab.clearEvent,
        online:
            source.kind == PlayerWorkspaceSource.lichess ||
            source.kind == PlayerWorkspaceSource.chesscom,
        chooseSource: chooseSource,
        openDatabase:
            () => openDatabaseWorkspaceTab(
              ref,
              DatabaseWorkspaceArgs.local(
                localPath: source.path,
                title: source.description,
              ),
            ),
      ),
    );
  }
}
