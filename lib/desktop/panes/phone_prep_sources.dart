part of 'player_workspace_pane.dart';

/// Single-column account management. The workspace still owns every change,
/// including source limits, imports, download options and cancellation.
class _PhonePrepSources extends StatelessWidget {
  const _PhonePrepSources({required this.rail, required this.operations});
  final _PlayerSourceRail rail;
  final Map<String, PlayerWorkspaceOperation> operations;

  @override
  Widget build(BuildContext context) {
    final player = rail.player;
    final kinds = playerWorkspaceSourceRailOrder.where(
      (s) => s != PlayerWorkspaceSource.combined,
    );
    final connected = [for (final s in kinds) ...player.accountsFor(s)];
    return ListView(
      key: ValueKey('prep-sources-${player.id}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(
          playerWorkspaceDisplayName(player),
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        for (final a in connected)
          _PhoneSourceCard(
            rail: rail,
            source: a.source,
            account: a,
            operation: _operationForAccount(operations, a),
          ),
        if (connected.isNotEmpty) const SizedBox(height: 8),
        for (final s in kinds)
          if (player.accountsFor(s).isEmpty)
            _PhoneSourceCard(
              rail: rail,
              source: s,
              operation: _operationForSource(operations, s),
            ),
      ],
    );
  }
}

/// The account, PGN and player forms are also used in small landscape
/// viewports. Keep their actions reachable when a keyboard takes up space.
class _PrepDialogBody extends StatelessWidget {
  const _PrepDialogBody({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (!isCompactWebLayout(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: child,
      );
    }
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }
}

class _PrepDialogActions extends StatelessWidget {
  const _PrepDialogActions({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) =>
      isCompactWebLayout(context)
          ? Wrap(
            alignment: WrapAlignment.end,
            runSpacing: 8,
            children: children,
          )
          : Row(mainAxisAlignment: MainAxisAlignment.end, children: children);
}

class _PhoneSourceCard extends StatelessWidget {
  const _PhoneSourceCard({
    required this.rail,
    required this.source,
    this.account,
    this.operation,
  });
  final _PlayerSourceRail rail;
  final PlayerWorkspaceSource source;
  final PlayerWorkspaceAccount? account;
  final PlayerWorkspaceOperation? operation;
  bool get manual => source == PlayerWorkspaceSource.manual;
  bool get online =>
      source == PlayerWorkspaceSource.chesscom ||
      source == PlayerWorkspaceSource.lichess;

  void _settings(BuildContext context, PlayerWorkspaceAccount a) {
    showPhoneEventSheet(context, [
      if (!manual)
        PhoneEventAction(
          label: a.hasDownloadedGames ? 'Sync new games' : 'Download games',
          icon: Icons.download_rounded,
          onPress: () => rail.onSync(a),
        ),
      if (online) ...[
        PhoneEventAction(
          label: 'Edit username',
          icon: Icons.edit_outlined,
          onPress: () => rail.onEditAccount(a),
        ),
      ],
      if (!manual)
        PhoneEventAction(
          label: 'Refresh stats',
          icon: Icons.refresh_rounded,
          onPress: () => rail.onRefreshAccount(a),
        ),
      if (!manual && a.hasDownloadedGames)
        PhoneEventAction(
          label: 'Reinstall source',
          icon: Icons.restart_alt_rounded,
          onPress: () => rail.onReinstall(a),
        ),
      if (source.allowsMultipleAccounts)
        PhoneEventAction(
          label: manual ? 'Import more PGN' : 'Add another username',
          icon: FIcons.plus,
          onPress: () => rail.onAddAccount(source),
        ),
      PhoneEventAction(
        label: manual ? 'Remove PGN' : 'Remove account',
        icon: Icons.link_off_rounded,
        onPress: () => rail.onRemoveAccount(a),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final a = account;
    final connected = a != null && a.isConnected;
    final ready = connected && a.hasDownloadedGames;
    final op = operation;
    final fide = rail.player.fideId;
    final label = manual ? 'PGN file' : source.label;
    final name = connected ? a.sourceName : label;
    final caption =
        ready && name == label
            ? '${_formatInt(a.gameCount)} games'
            : ready
            ? '${manual ? 'PGN' : source.label} · ${playerWorkspaceAccountGamesLabel(a)}'
            : connected
            ? 'Ready to download'
            : manual
            ? 'Import or paste games'
            : 'Connect a player';
    final primary =
        !connected || manual
            ? () => rail.onAddAccount(source)
            : () => rail.onSync(a);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DesktopTappable(
                  semanticsLabel:
                      connected ? 'Settings for $name' : 'Add $label',
                  onPress:
                      op != null
                          ? null
                          : connected
                          ? () => _settings(context, a)
                          : primary,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        _SourceIcon(source: source),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                caption,
                                style: TextStyle(
                                  color: context.chessColors.secondary,
                                  fontSize: 12,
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
              if (op == null) ...[
                if (!ready || !manual)
                  PhoneEventButton(
                    label:
                        !connected
                            ? manual
                                ? 'Import PGN'
                                : 'Connect $label'
                            : ready
                            ? 'Sync $name'
                            : 'Download games',
                    icon: Icon(
                      !connected
                          ? FIcons.plus
                          : ready
                          ? Icons.sync_rounded
                          : Icons.download_rounded,
                      size: 21,
                    ),
                    onPress: primary,
                  ),
                if (connected)
                  PhoneEventButton(
                    label: 'Options for $name',
                    icon: const Icon(FIcons.ellipsisVertical, size: 19),
                    onPress: () => _settings(context, a),
                  ),
              ] else if (a != null)
                PhoneEventButton(
                  label: 'Stop download',
                  icon: Icon(
                    Icons.stop_rounded,
                    color: context.chessColors.error,
                  ),
                  onPress: () => rail.onCancelOperation(a),
                ),
            ],
          ),
          if (!connected && online && fide != null)
            Padding(
              padding: const EdgeInsets.only(left: 38, right: 8),
              child: _KnownAccountOffer(
                fideId: fide,
                source: source,
                showPlaceholder: false,
              ),
            ),
          if (connected && !ready)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _SourcePreviewLines(
                account: a,
                fallback: _sourceGameCountLine(a),
              ),
            ),
          if (ready &&
              op == null &&
              playerWorkspaceShowsIdleDownloadProgress(a))
            _DownloadProgress(account: a),
          if (connected &&
              online &&
              (a.downloadPreferences.isFiltered ||
                  a.downloadPreferences != a.appliedDownloadPreferences))
            Padding(
              padding: const EdgeInsets.fromLTRB(38, 4, 8, 0),
              child: Text(
                a.downloadPreferences.describe(
                  dailyCorrespondence: source == PlayerWorkspaceSource.chesscom,
                ),
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ),
          _SourceImportProgress(
            account: a,
            topGap: 8,
            fallback: op == null ? null : _OperationProgress(operation: op),
          ),
          if (op == null && a?.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Text(
                a!.error!,
                style: TextStyle(
                  color: context.chessColors.error,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
