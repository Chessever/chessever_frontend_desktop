part of 'player_workspace_pane.dart';

/// The profile, game filters and navigation belong to the same workspace
/// at every width. On phones Sources temporarily replaces the profile.
class _PrepLayout extends StatelessWidget {
  const _PrepLayout({
    super.key,
    required this.tabId,
    required this.profile,
    required this.embedded,
  });
  final _PlayerWorkspaceMain profile;
  final String? tabId;
  _PlayerSourceRail get sources => profile.sources;
  final bool embedded;
  VoidCallback? get onLocalBack => profile.onLocalBack;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) return _PhonePrepProfile(layout: this);
    return profile;
  }
}

class _PhonePrepProfile extends ConsumerStatefulWidget {
  const _PhonePrepProfile({required this.layout});
  final _PrepLayout layout;
  @override
  ConsumerState<_PhonePrepProfile> createState() => _PhonePrepProfileState();
}

class _PhonePrepProfileState extends ConsumerState<_PhonePrepProfile> {
  _PlayerWorkspaceMain get profile => widget.layout.profile;
  PlayerWorkspacePlayer get player => profile.player;
  bool get _sources => profile.selectedTab == PrepareTab.accounts;
  bool get _tree => profile.selectedTab == PrepareTab.buildTree;
  int? get _fideId {
    if (widget.layout.embedded) return null;
    final id = int.tryParse(player.fideId ?? '');
    return id != null && id > 0 ? id : null;
  }

  PrepareTab? _returnTo;
  PrepareTab? _treeReturn;
  final _visited = <PlayerProfileSection>{};
  PlayerProfileSection _section = PlayerProfileSection.overview;
  String? _path;
  String? _event;
  bool _asking = false;
  bool _folded = false;

  @override
  void initState() {
    super.initState();
    _path = _viewPath();
    _rememberSection();
  }

  /// The source this page's address names, if it has local games here.
  String? _viewPath() {
    final view = ref.read(prepareViewByTabIdProvider)[profile.viewId];
    return view == null || view.playerId != player.id
        ? null
        : prepareSourceKeys(player)[view.source];
  }

  void _rememberSection() {
    if (_tree || _sources) return;
    _section =
        profile.selectedTab == PrepareTab.games
            ? PlayerProfileSection.games
            : PlayerProfileSection.overview;
    _visited.add(_section);
    _folded = false;
  }

  @override
  void didUpdateWidget(_PhonePrepProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.layout.profile;
    if (profile.gamesFilterNonce != old.gamesFilterNonce) {
      _path = _viewPath();
      _event = null;
    }
    if (_fideId == null && _section == PlayerProfileSection.events) {
      _section = PlayerProfileSection.overview;
    }
    if (profile.selectedTab == old.selectedTab) return;
    if (_sources) {
      _returnTo = old.selectedTab;
    } else if (_tree) {
      if (old.selectedTab != PrepareTab.accounts) {
        _treeReturn = old.selectedTab;
      }
    } else if (_section != PlayerProfileSection.events ||
        (old.selectedTab != PrepareTab.accounts &&
            old.selectedTab != PrepareTab.buildTree)) {
      _rememberSection();
    }
  }

  Future<void> _pick(PrepareTab tab) async {
    if (_asking) return;
    _asking = true;
    final from = profile.selectedTab;
    try {
      if (!await showDesktopPremiumPaywall(
        context,
        accessContext: webPrepContentAccess,
        surface: 'prep_${tab.name}',
      )) {
        return;
      }
      if (mounted && profile.selectedTab == from) profile.onTabChanged(tab);
    } finally {
      _asking = false;
    }
  }

  void _showSection(PlayerProfileSection section) {
    if (section == _section) return;
    DirectScreenScope.leave(context, ref);
    setState(() {
      _visited.add(section);
      _section = section;
      _folded = false;
    });
    if (section != PlayerProfileSection.events) {
      profile.onTabChanged(
        section == PlayerProfileSection.games
            ? PrepareTab.games
            : PrepareTab.overview,
      );
    }
  }

  void _changeSource(String path) {
    if (!mounted || _path == path) return;
    setState(() {
      _path = path;
      _event = null;
      _folded = false;
    });
    // The public profile and an account with no games have no key: null.
    updatePrepareView(
      ref.read(prepareViewByTabIdProvider.notifier),
      profile.viewId,
      player.id,
      (view) => view.withSource(prepareSourceKeyForPath(player, path)),
    );
    profile.onGamesFilterChanged(LocalChessGameFilter.empty);
  }

  void _options() {
    final layout = widget.layout;
    showPhoneEventSheet(context, [
      PhoneEventAction(
        label: 'Sources',
        icon: Icons.link_rounded,
        onPress: profile.onGoToAccounts,
      ),
      PhoneEventAction(
        label: 'Add source',
        icon: FIcons.plus,
        onPress: () => _phoneSourceChoices(context, layout.sources),
      ),
      PhoneEventAction(
        label: 'Build Tree',
        icon: Icons.account_tree_outlined,
        onPress: () => _pick(PrepareTab.buildTree),
      ),
      if (layout.embedded)
        PhoneEventAction(
          label: 'Use another prep profile',
          icon: Icons.swap_horiz_rounded,
          onPress:
              () =>
                  unawaited(ref.read(myPrepPlayerIdProvider.notifier).unlink()),
        )
      else ...[
        PhoneEventAction(
          label: 'Rename profile',
          icon: Icons.edit_outlined,
          onPress: () => _showRenamePlayerDialog(context, ref, player),
        ),
        PhoneEventAction(
          label: 'Remove profile',
          icon: Icons.delete_outline,
          onPress: () => _confirmRemovePlayer(context, ref, player),
        ),
      ],
    ]);
  }

  VoidCallback? get _back =>
      widget.layout.embedded
          ? null
          : widget.layout.onLocalBack ??
              PhoneWebActions.maybeOf(context)?.onBack ??
              () => ref.read(desktopTabsProvider.notifier).showHome();

  Widget _header(bool locked) {
    final previous =
        _sources
            ? _returnTo
            : _tree
            ? _treeReturn
            : null;
    final back =
        previous != null && !locked
            ? () => profile.onTabChanged(previous)
            : _back;
    return SizedBox(
      height: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: NavigationToolbar(
          middleSpacing: 4,
          leading:
              back == null
                  ? null
                  : PhoneEventButton(
                    label: 'Back',
                    icon: const Icon(FIcons.chevronLeft, size: 26),
                    onPress: back,
                  ),
          middle: Semantics(
            header: true,
            child: Text(
              _sources
                  ? 'Sources'
                  : _tree
                  ? 'Build Tree'
                  : playerWorkspaceDisplayName(player),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          trailing:
              _sources
                  ? PhoneEventButton(
                    label: 'Add source',
                    icon: const Icon(FIcons.plus),
                    onPress:
                        () =>
                            _phoneSourceChoices(context, widget.layout.sources),
                  )
                  : null,
        ),
      ),
    );
  }

  Widget _treeButton() => DesktopTappable(
    semanticsLabel: 'Build Tree',
    onPress: () => _pick(PrepareTab.buildTree),
    child: Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: context.chessColors.accent.withValues(alpha: .10),
        border: Border.all(
          color: context.chessColors.accent.withValues(alpha: .24),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.account_tree_outlined,
            size: 16,
            color: context.chessColors.accent,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Build Tree',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: context.chessColors.accent,
              ),
            ),
          ),
          Icon(
            FIcons.chevronRight,
            size: 16,
            color: context.chessColors.accent,
          ),
        ],
      ),
    ),
  );

  // A public database and an account awaiting download have no local path.
  // These selector keys never enter the file reader.
  static const _public = 'profile:public';

  Widget _content(
    Widget header,
    Widget overview,
    Widget games,
    Widget events,
    int? totalGames,
    bool short,
    List<PlayerStatsSource> local,
  ) {
    final fide = _fideId != null;
    final sources = [
      ...local.where((s) => s.kind == PlayerWorkspaceSource.combined),
      // The public FIDE profile owns this tab even when there is a saved
      // copy. A download may be older or cover only part of the player's games.
      if (fide)
        PlayerStatsSource(
          label: 'Online',
          description: 'ChessEver database',
          path: _public,
          gameCount: totalGames ?? 0,
          kind: PlayerWorkspaceSource.chessever,
          accent: context.chessColors.accent,
        ),
      for (final s in local)
        if (s.kind != PlayerWorkspaceSource.combined)
          if (!fide || s.kind != PlayerWorkspaceSource.chessever)
            s
          else if (_path == s.path)
            PlayerStatsSource(
              label: 'Saved',
              description: 'Downloaded ChessEver games',
              path: s.path,
              gameCount: s.gameCount,
              kind: s.kind,
              accent: s.accent,
            ),
      for (final account in player.allAccounts)
        if (!(fide && account.source == PlayerWorkspaceSource.chessever) &&
            (account.pgnPath == null || account.gameCount == 0))
          PlayerStatsSource(
            label: account.sourceName,
            description: account.sourceDescription,
            path: 'account:${account.identityKey}',
            gameCount: 0,
            kind: account.source,
            accent: _sourceAccentColor(context, account.source),
          ),
    ];
    final selected =
        sources.where((s) => s.path == _path).firstOrNull ??
        sources.where((s) => s.path == _public).firstOrNull ??
        sources.firstOrNull;
    final path = selected?.path;
    final downloaded = local.where((s) => s.path == path).firstOrNull;
    final sections = {
      PlayerProfileSection.overview: 'About',
      PlayerProfileSection.games: 'Games',
      if (fide) PlayerProfileSection.events: 'Events',
    };
    final tabs = [
      for (final entry in sections.entries)
        PhoneEventTab(
          label: entry.value,
          selected: entry.key == _section,
          open: () => _showSection(entry.key),
        ),
    ];
    Widget page(PlayerProfileSection section) {
      if (section == PlayerProfileSection.events &&
          selected?.kind == PlayerWorkspaceSource.chessever) {
        return events;
      }
      if (path == _public) {
        return section == PlayerProfileSection.games ? games : overview;
      }
      if (downloaded == null) {
        return _PrepNeedsGames(onSources: profile.onGoToAccounts);
      }
      if (section == PlayerProfileSection.events) {
        return _PhonePrepEvents(
          source: downloaded,
          onSources: profile.onGoToAccounts,
          onEvent: (name) {
            _event = name;
            profile.onGamesFilterChanged(LocalChessGameFilter.empty);
            _showSection(PlayerProfileSection.games);
          },
        );
      }
      if (section == PlayerProfileSection.overview) {
        return PlayerStatsDashboard(
          key: ValueKey(downloaded.path),
          sources: [downloaded],
          aliases: _statsAliases(player),
          playerFideId: player.fideId,
          revision: player.lastSyncAtMs ?? player.totalGames,
          onOverviewFilter: profile.onOverviewFilter,
          scope: _watchStatsScope(ref, profile.viewId, player),
          onScope:
              (scope) => _setStatsScope(ref, profile.viewId, player, scope),
          phoneGames: (
            filter: profile.gamesFilter,
            update: profile.onGamesFilterChanged,
          ),
        );
      }
      return _GamesTab(
        event: _event,
        clearEvent: () => setState(() => _event = null),
        player: player,
        gamesFilter: profile.gamesFilter,
        preferredSourcePath: downloaded.path,
        filterNonce: profile.gamesFilterNonce,
        onFilterChanged: profile.onGamesFilterChanged,
        onGoToAccounts: profile.onGoToAccounts,
        onChooseSource: _changeSource,
      );
    }

    final compact = short || _folded;
    // The user's own profile page already shows this name above.
    final named = widget.layout.embedded && _isOwnName(ref, player);
    return PhoneEventSwipe(
      tabs: tabs,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!named) header,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (named)
                  Row(
                    children: [
                      Expanded(child: PhoneEventStrip(tabs: tabs)),
                      PhoneEventButton(
                        label: 'Profile options',
                        icon: const Icon(Icons.more_horiz_rounded),
                        onPress: _options,
                      ),
                    ],
                  )
                else
                  PhoneEventStrip(tabs: tabs),
                if (!compact &&
                    _section != PlayerProfileSection.events &&
                    (_section == PlayerProfileSection.overview || !fide))
                  _treeButton(),
                if (selected != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: PhoneProfileSources(
                      sources: sources,
                      selectedPath: selected.path,
                      onSelect: _changeSource,
                      onManage: profile.onGoToAccounts,
                      collapsed: compact,
                      showCount:
                          _section != PlayerProfileSection.games ||
                          downloaded == null,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (n) {
                if (n.metrics.axis != Axis.vertical ||
                    n.metrics.extentBefore < 0) {
                  return false;
                }
                final next =
                    n.metrics.extentBefore < 8 || (n.scrollDelta ?? 0) < -3
                        ? false
                        : n.metrics.extentBefore > 80 &&
                                (n.scrollDelta ?? 0) > 0 ||
                            _folded;
                if (_folded != next && !short) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _folded != next) {
                      setState(() => _folded = next);
                    }
                  });
                }
                return false;
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (final (i, section) in sections.keys.indexed)
                    PhoneRetainedPage(
                      index: i,
                      selected: section == _section,
                      opened: _visited.contains(section),
                      child: page(section),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sharedProfile() => LayoutBuilder(
    builder: (context, box) {
      final short = box.maxHeight < 475;
      final local = _statsSources(context, player);
      final download =
          local
              .where((s) => s.kind == PlayerWorkspaceSource.chessever)
              .firstOrNull;
      final active =
          local.where((source) => source.path == _path).firstOrNull ??
          (_fideId == null && _path == null ? local.firstOrNull : null);
      final selected = profile.gamesFilter.base.timeControl;
      return PlayerProfileView(
        tabId: widget.layout.tabId ?? player.id,
        args: PlayerProfileArgs(
          playerName: playerWorkspaceDisplayName(player),
          fideId: _fideId,
          title: player.title,
          federation: player.country,
          gamebasePlayerId: player.chesseverPlayerId,
          rating:
              player
                  .account(PlayerWorkspaceSource.chessever)
                  ?.ratings['classical'],
        ),
        downloadedDatabaseDetails:
            _fideId == null || download == null
                ? null
                : DesktopDialogButton(
                  label:
                      'Downloaded games · ${playerSourceGameCountLabel(download.gameCount)}',
                  icon: Icons.download_done_rounded,
                  fillWidth: true,
                  onPress: () => _changeSource(download.path),
                ),
        prep: PhonePrepProfileContent(
          section: _section,
          accountOnly: _fideId == null,
          compactHeader: short || _folded,
          onBack: _back,
          onOptions: _options,
          onEvents: () => _showSection(PlayerProfileSection.events),
          localRatings:
              active == null
                  ? null
                  : (
                    selected: selected,
                    onSelect:
                        (control) => profile.onOverviewFilter(
                          PlayerOverviewFilterRequest(
                            facet: PlayerOverviewFilterFacet.timeControl,
                            timeControlCategory:
                                control == selected ? null : control.name,
                            sourcePath: active.path,
                          ),
                        ),
                  ),
          builder:
              (header, overview, games, events, total) => _content(
                header,
                overview,
                games,
                events,
                total,
                short,
                local,
              ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(
      desktopAccessDecisionProvider(webPrepContentAccess),
    );
    final locked =
        !access.isAllowed && !_previewPrep(context, ref);
    final showRoot = !_tree && !_sources;
    // Access is resolved before the shared profile can watch a games provider.
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!locked &&
            (showRoot ||
                _treeReturn != null ||
                _sources &&
                    _returnTo != null &&
                    _returnTo != PrepareTab.buildTree))
          Offstage(
            offstage: !showRoot,
            child: TickerMode(enabled: showRoot, child: _sharedProfile()),
          ),
        if (locked || !showRoot)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(locked),
              Expanded(
                child:
                    _sources
                        ? widget.layout.sources
                        : !locked
                        ? _BuildTreeTab(
                          player: player,
                          onGoToAccounts: profile.onGoToAccounts,
                        )
                        : Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                DesktopPaywallButton(
                                  label:
                                      access.mayOfferPurchase
                                          ? 'Unlock preparation with Premium'
                                          : 'Check membership',
                                  onPress: () => _pick(profile.selectedTab),
                                ),
                                const SizedBox(height: 14),
                                DesktopDialogButton(
                                  label: 'Sources',
                                  icon: Icons.link_rounded,
                                  onPress: profile.onGoToAccounts,
                                ),
                              ],
                            ),
                          ),
                        ),
              ),
              if (_sources && (_returnTo == null || locked))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                  child: DesktopDialogButton(
                    label: 'Open profile',
                    icon: Icons.person_outline,
                    fillWidth: true,
                    onPress: () => _pick(PrepareTab.overview),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

void _phoneSourceChoices(BuildContext context, _PlayerSourceRail rail) {
  showPhoneEventSheet(context, [
    for (final source in playerWorkspaceSourceRailOrder)
      if (source != PlayerWorkspaceSource.combined &&
          (source.allowsMultipleAccounts ||
              rail.player.accountsFor(source).isEmpty))
        PhoneEventAction(
          label: switch (source) {
            PlayerWorkspaceSource.manual => 'Import PGN',
            PlayerWorkspaceSource.chessever => 'Connect ChessEver player',
            _ => 'Add ${source.label} account',
          },
          icon:
              source == PlayerWorkspaceSource.manual
                  ? Icons.note_add_outlined
                  : Icons.add_link_rounded,
          onPress: () => rail.onAddAccount(source),
        ),
  ]);
}

class _PrepNeedsGames extends StatelessWidget {
  const _PrepNeedsGames({required this.onSources});
  final VoidCallback onSources;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.account_tree_outlined,
            size: 32,
            color: context.chessColors.secondary,
          ),
          const SizedBox(height: 14),
          Text(
            'No games yet',
            style: TextStyle(
              fontSize: 18,
              color: context.chessColors.foreground,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Download games from a connected account or import a PGN file.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: context.chessColors.secondary,
            ),
          ),
          const SizedBox(height: 18),
          DesktopDialogButton(
            label: 'Sources',
            icon: Icons.add_link_rounded,
            tone: DesktopDialogButtonTone.primary,
            onPress: onSources,
          ),
        ],
      ),
    ),
  );
}

class _PhoneTrees extends StatelessWidget {
  const _PhoneTrees({
    required this.side,
    required this.onChanged,
    required this.onSources,
    required this.targets,
  });
  final PlayerBuildTreePreparationSide side;
  final ValueChanged<PlayerBuildTreePreparationSide> onChanged;
  final VoidCallback onSources;
  final List<Widget> targets;
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Opening trees',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: context.chessColors.foreground,
                  fontSize: 17,
                ),
              ),
            ),
            PhoneEventButton(
              label: 'Manage sources',
              icon: const Icon(Icons.link_rounded),
              onPress: onSources,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final option in const [
              PlayerBuildTreePreparationSide.both,
              PlayerBuildTreePreparationSide.white,
              PlayerBuildTreePreparationSide.black,
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Semantics(
                    selected: side == option,
                    child: DesktopTappable(
                      semanticsLabel: option.label,
                      onPress: () => onChanged(option),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minHeight: 42),
                        decoration: BoxDecoration(
                          color:
                              side == option
                                  ? context.chessColors.accent.withValues(
                                    alpha: .13,
                                  )
                                  : context.chessColors.panel,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                side == option
                                    ? context.chessColors.accent.withValues(
                                      alpha: .52,
                                    )
                                    : context.chessColors.divider,
                          ),
                        ),
                        child: Text(
                          option == PlayerBuildTreePreparationSide.both
                              ? 'Both'
                              : _prepSideLabel(option),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color:
                                side == option
                                    ? context.chessColors.accent
                                    : context.chessColors.foreground,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        ...targets,
      ],
    );
  }
}

class _PhoneTreeCard extends StatelessWidget {
  const _PhoneTreeCard({
    required this.source,
    required this.title,
    required this.subtitle,
    required this.action,
  });
  final PlayerWorkspaceSource source;
  final String title, subtitle;
  final Widget action;
  @override
  Widget build(BuildContext context) {
    final info = Row(
      children: [
        _SourceIcon(source: source),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder:
            (context, box) =>
                box.maxWidth < 290 ||
                        MediaQuery.textScalerOf(context).scale(14) > 18
                    ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        info,
                        const SizedBox(height: 12),
                        Align(alignment: Alignment.centerRight, child: action),
                      ],
                    )
                    : Row(
                      children: [
                        Expanded(child: info),
                        const SizedBox(width: 8),
                        action,
                      ],
                    ),
      ),
    );
  }
}
