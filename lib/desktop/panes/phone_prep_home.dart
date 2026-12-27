part of 'player_workspace_pane.dart';

/// Profiles and the player directory share the workspace's existing creation
/// and navigation callbacks. Looking at a candidate never creates a profile.
class _PhonePrepHome extends HookWidget {
  const _PhonePrepHome({required this.home});
  final _PlayerLibraryHome home;

  @override
  Widget build(BuildContext context) {
    final tab = useState(0);
    final expanded = useState(<String>{});
    final search = useTextEditingController();
    final players = [...home.players]
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    return PhoneDiscoveryPage(
      title: 'Prepare',
      tabs: const ['Profiles', 'Players'],
      selected: tab.value,
      onSelected: (next) {
        if (next != tab.value) {
          FocusManager.instance.primaryFocus?.unfocus();
          tab.value = next;
        }
      },
      controls:
          home.error == null
              ? null
              : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _LibraryErrorBanner(message: home.error!),
              ),
      pageBuilder: (context, index) {
        if (index == 1) {
          return _PhonePrepPlayers(
            home: home,
            search: search,
            active: tab.value == 1 && home.isActive,
          );
        }
        if (players.isEmpty) {
          return _PhonePrepEmpty(onAdd: home.onAddPlayer);
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            ListView.builder(
              key: const PageStorageKey('prep_profiles'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              itemCount: players.length,
              itemBuilder: (context, index) {
                final player = players[index];
                final name = playerWorkspaceDisplayName(player);
                final open = expanded.value.contains(player.id);
                final accounts = playerWorkspaceListAccounts(player);
                void onTap() => home.onOpenPlayer(player.id);
                return _PrepHomeRow(
                  key: ValueKey(player.id),
                  name: name,
                  profile: player,
                  onTap: onTap,
                  trailing: [
                    if (accounts.isNotEmpty)
                      PhoneEventButton(
                        label: open ? 'Hide sources' : 'Show sources',
                        icon: AnimatedRotation(
                          turns: open ? .5 : 0,
                          duration: const Duration(milliseconds: 170),
                          child: const Icon(FIcons.chevronDown, size: 19),
                        ),
                        onPress: () {
                          final ids = {...expanded.value};
                          if (!ids.remove(player.id)) ids.add(player.id);
                          expanded.value = ids;
                        },
                      ),
                    PhoneEventButton(
                      label: 'Actions for $name',
                      icon: const Icon(FIcons.ellipsisVertical, size: 19),
                      onPress:
                          () => showPhoneEventSheet(context, [
                            PhoneEventAction(
                              icon: FIcons.userRound,
                              label: 'Open profile',
                              onPress: onTap,
                            ),
                            PhoneEventAction(
                              icon: FIcons.pencil,
                              label: 'Rename',
                              onPress: () => home.onRenamePlayer(player),
                            ),
                            PhoneEventAction(
                              icon: FIcons.trash2,
                              label: 'Remove player',
                              onPress: () => home.onRemovePlayer(player),
                            ),
                          ]),
                    ),
                  ],
                  expanded: open && accounts.isNotEmpty ? accounts : const [],
                );
              },
            ),
            PositionedDirectional(
              end: 16,
              bottom: 16,
              child: _PrepAddButton(onAdd: home.onAddPlayer),
            ),
          ],
        );
      },
    );
  }
}

class _PrepAddButton extends StatelessWidget {
  const _PrepAddButton({required this.onAdd, this.empty = false});
  final VoidCallback onAdd;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(empty ? 12 : 28);
    return DesktopTappable(
      key: ValueKey(empty ? 'prep_add_empty' : 'prep_add_floating'),
      semanticsLabel: 'Add player',
      onPress: onAdd,
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.foreground,
          borderRadius: radius,
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child:
            empty
                ? Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        FIcons.plus,
                        color: context.chessColors.background,
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Add player',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.chessColors.background,
                        ),
                      ),
                    ],
                  ),
                )
                : SizedBox.square(
                  dimension: 54,
                  child: Icon(
                    FIcons.plus,
                    size: 27,
                    color: context.chessColors.background,
                  ),
                ),
      ),
    );
  }
}

class _PhonePrepEmpty extends StatelessWidget {
  const _PhonePrepEmpty({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 48, 24, 48),
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final source in playerWorkspaceSourceRailOrder)
            if (source != PlayerWorkspaceSource.combined)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: PlayerSourceMark(source: source, size: 44),
              ),
        ],
      ),
      const SizedBox(height: 24),
      Text(
        'Prepare for your next opponent',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Find a player on ChessEver or add them by name. Connect Lichess and Chess.com accounts or import a PGN from their profile.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 14,
          height: 1.43,
        ),
      ),
      const SizedBox(height: 24),
      Center(child: _PrepAddButton(onAdd: onAdd, empty: true)),
    ],
  );
}

class _PrepHomeRow extends ConsumerWidget {
  const _PrepHomeRow({
    super.key,
    required this.name,
    this.profile,
    this.candidate,
    required this.onTap,
    required this.trailing,
    this.expanded = const [],
    this.pending = false,
  });

  final String name;
  final PlayerWorkspacePlayer? profile;
  final _PrepCandidate? candidate;
  final VoidCallback? onTap;
  final List<Widget> trailing;
  final List<PlayerWorkspaceAccount> expanded;
  final bool pending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = profile;
    final accounts =
        p == null
            ? const <PlayerWorkspaceAccount>[]
            : playerWorkspaceListAccounts(p);
    final sources =
        p == null
            ? {PlayerWorkspaceSource.chessever}
            : {for (final account in accounts) account.source};
    final fide = int.tryParse(p?.fideId ?? candidate?.fide ?? '');
    final photo =
        fide == null ? null : ref.watch(playerPhotoProvider(fide)).valueOrNull;
    final country = p?.country ?? candidate?.country;
    final rating =
        p == null ? candidate?.rating : _playerPrimaryRating(p)?.value;
    final sync = ref.watch(
      playerWorkspaceProvider.select(
        (state) =>
            accounts
                .map(
                  (account) =>
                      _operationForAccount(state.operations, account)?.message,
                )
                .whereType<String>()
                .firstOrNull,
      ),
    );
    final error = accounts.any((a) => a.error?.trim().isNotEmpty == true);
    final count = p?.totalGames ?? 0;
    final status =
        pending
            ? 'Adding…'
            : sync ??
                (p == null
                    ? (fide == null ? 'ChessEver' : 'FIDE $fide')
                    : error
                    ? 'Check sources'
                    : accounts.isEmpty
                    ? 'No sources attached'
                    : count == 0 && p.lastSyncAtMs == null
                    ? 'Ready to download'
                    : '${_formatInt(count)} ${count == 1 ? 'game' : 'games'}');
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DesktopTappable(
                  onPress: onTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 12, 0, 12),
                    child: Row(
                      children: [
                        PlayerInitialsAvatar(
                          initials: _initials(name),
                          photoUrl:
                              photo?.trim().isNotEmpty == true
                                  ? photo
                                  : p?.bestAvatarUrl,
                          title: p?.title ?? candidate?.title,
                          size: 56,
                          borderRadius: 10,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if ((country ?? '').isNotEmpty ||
                                  (rating ?? 0) > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if ((country ?? '').isNotEmpty) ...[
                                          FederationFlag(
                                            federation: country,
                                            width: 18,
                                            height: 12,
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        if ((rating ?? 0) > 0)
                                          Text(
                                            '$rating',
                                            style: TextStyle(
                                              color:
                                                  context.chessColors.secondary,
                                              fontSize: 13,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  for (final source in sources)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: PlayerSourceMark(
                                        source: source,
                                        size: 14,
                                      ),
                                    ),
                                  Expanded(
                                    child: Text(
                                      status,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color:
                                            error && sync == null
                                                ? context.chessColors.error
                                                : context.chessColors.secondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ...trailing,
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final account in expanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 8, 8),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.chessColors.panel,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            PlayerSourceMark(source: account.source, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                account.sourceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                account.gameCount > 0
                                    ? '${_formatInt(account.gameCount)} ${account.gameCount == 1 ? 'game' : 'games'}'
                                    : 'Not downloaded',
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: context.chessColors.secondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (expanded.isNotEmpty)
                  DesktopTappable(
                    onPress: onTap,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(10, 7, 10, 18),
                      child: Text(
                        'Open profile',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: context.chessColors.accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A ranking or favorite identifies a person by FIDE ID. Only a Gamebase
/// search result carries the ChessEver source ID needed to attach games.
typedef _PrepCandidate =
    ({
      String fide,
      String name,
      String? country,
      String? title,
      int? rating,
      GamebasePlayer? indexed,
    });

final _prepRankedPlayers = FutureProvider.autoDispose.family(
  (ref, String? cursor) => ref
      .watch(rankingsReaderProvider)
      .players(
        (
          category:
              rankingCategory(RankingList.classical, RankingGroup.open).slug,
          country: null,
          list: RankingList.classical,
          all: false,
        ),
        cursor: cursor,
        limit: 40,
      ),
);

/// Keyed by query so changing the search cancels the debounce and drops
/// a previous response. Access is checked again by the workspace notifier.
final _prepPlayerSearch = FutureProvider.autoDispose.family((
  ref,
  String query,
) async {
  final result = Completer<List<GamebasePlayer>>();
  final timer = Timer(const Duration(milliseconds: 240), () {
    result.complete(
      ref.read(playerWorkspaceProvider.notifier).searchChessEverPlayers(query),
    );
  });
  ref.onDispose(timer.cancel);
  return result.future;
});

class _PhonePrepPlayers extends HookConsumerWidget {
  const _PhonePrepPlayers({
    required this.home,
    required this.search,
    required this.active,
  });

  final _PlayerLibraryHome home;
  final TextEditingController search;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = useValueListenable(search).text.trim();
    final scroll = useScrollController();
    final busy = useState<String?>(null);
    final problem = useState<String?>(null);
    final cursors = useState(<String?>[null]);
    final access = ref.watch(
      desktopAccessDecisionProvider(_prepareCreateAccess),
    );
    final allowed = active && access.isAllowed;
    final candidates = <_PrepCandidate>[];
    final favorites =
        allowed ? ref.watch(favoritePlayersProviderNew).valueOrNull : null;
    final following = <String>{
      if (favorites != null)
        for (final favorite in favorites)
          if (int.tryParse(favorite.fideId ?? '') case final id? when id > 0)
            '$id',
    };
    final saved = <PlayerWorkspacePlayer>[];
    final seen = <String>{};
    String? next;
    bool searching = false;
    VoidCallback? retry;

    void changed(String value) {
      if (scroll.hasClients) scroll.jumpTo(0);
      problem.value = null;
      if (value.isNotEmpty && cursors.value.length > 1) cursors.value = [null];
    }

    if (query.isNotEmpty) {
      for (final p in home.players) {
        if (_matchesPlayerQuery(p, query)) {
          saved.add(p);
          if (p.fideId case final fide?) seen.add(fide);
        }
      }
      if (allowed && query.length >= 2) {
        final results = ref.watch(_prepPlayerSearch(query));
        searching = results.isLoading;
        if (results.hasError) {
          retry = () => ref.invalidate(_prepPlayerSearch(query));
        }
        for (final item in results.valueOrNull ?? const <GamebasePlayer>[]) {
          if (item.fideId.isNotEmpty && !seen.add(item.fideId)) continue;
          candidates.add((
            fide: item.fideId,
            name: item.displayName,
            title: item.title,
            country: item.fed,
            rating: item.ratingClassical,
            indexed: item,
          ));
        }
      }
    } else if (allowed) {
      if (favorites != null) {
        for (final item in favorites) {
          final id = int.tryParse(item.fideId ?? '');
          if (id == null || id <= 0 || !seen.add('$id')) continue;
          final meta = item.metadata;
          candidates.add((
            fide: '$id',
            name: item.playerName,
            title: meta['title']?.toString(),
            country: (meta['country'] ?? meta['fed'])?.toString(),
            rating: int.tryParse('${meta['rating']}'),
            indexed: null,
          ));
        }
      }
      for (final cursor in cursors.value) {
        final page = ref.watch(_prepRankedPlayers(cursor));
        searching = page.isLoading;
        if (page.hasError) {
          retry = () => ref.invalidate(_prepRankedPlayers(cursor));
          break;
        }
        final result = page.valueOrNull;
        if (result == null) break;
        next = result.nextCursor;
        for (final p in result.players) {
          if (p.id <= 0 || !seen.add('${p.id}')) continue;
          candidates.add((
            fide: '${p.id}',
            name: p.name,
            country: p.federation,
            title: p.title,
            rating: p.classical,
            indexed: null,
          ));
        }
      }
    }

    final container = ProviderScope.containerOf(context, listen: false);
    Future<void> add(_PrepCandidate? item) async {
      if (!context.mounted ||
          busy.value != null ||
          !active ||
          !admitDesktopAction(
            container,
            _prepareCreateAccess,
            surface: 'prepare_add_player',
          )) {
        return;
      }
      final identity = ref.read(desktopEntitlementProvider);
      final selected = ref.read(desktopTabsProvider).activeId;
      busy.value = item?.fide ?? '';
      problem.value = null;
      try {
        GamebasePlayer? indexed = item?.indexed;
        if (item != null && indexed == null) {
          indexed = await ref
              .read(playerWorkspaceRepositoryProvider)
              .findChessEverPlayerByFideId(
                ref.read(gamebaseRepositoryProvider),
                item.fide,
              );
          if (!context.mounted ||
              selected != ref.read(desktopTabsProvider).activeId ||
              identity != ref.read(desktopEntitlementProvider) ||
              !readDesktopAccess(ref.read, _prepareCreateAccess).isAllowed) {
            return;
          }
          if (indexed == null || indexed.fideId.trim() != item.fide) {
            problem.value =
                'Could not find this player in ChessEver. Search by name or add a manual player.';
            return;
          }
        }
        await home.onAddFromSearch(query, indexed);
      } on DesktopPremiumRequiredException {
        // The existing workspace guard presents the paywall.
      } catch (error) {
        if (context.mounted) problem.value = _stageErrorText(error);
      } finally {
        if (context.mounted) busy.value = null;
      }
    }

    void choose(_PrepCandidate item) {
      FocusManager.instance.primaryFocus?.unfocus();
      showPhoneEventSheet(context, [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
          child: Text(
            item.name,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
          ),
        ),
        if (item.fide.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
            child: Text(
              'FIDE ${item.fide}',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
          ),
        PhoneEventAction(
          label: 'Add & connect',
          icon: FIcons.userPlus,
          onPress: () => add(item),
        ),
        PhoneEventAction(label: 'Cancel', icon: FIcons.x, onPress: () {}),
      ]);
    }

    Widget candidateRow(_PrepCandidate item) {
      final existing = ref
          .read(playerWorkspaceProvider)
          .playerForFideId(item.fide);
      void tap() =>
          existing == null ? choose(item) : home.onOpenPlayer(existing.id);
      return _PrepHomeRow(
        name:
            existing == null ? item.name : playerWorkspaceDisplayName(existing),
        profile: existing,
        candidate: item,
        pending: busy.value == item.fide,
        onTap: busy.value == null ? tap : null,
        trailing: [
          if (following.contains(item.fide))
            Icon(
              Icons.favorite_rounded,
              color: context.chessColors.error,
              size: 17,
              semanticLabel: 'Favorite',
            ),
          PhoneEventButton(
            label: existing == null ? 'Add ${item.name}' : 'In Profiles',
            icon: Icon(
              existing == null ? FIcons.plus : FIcons.check,
              size: 20,
              color:
                  existing == null
                      ? context.chessColors.foreground
                      : context.chessColors.accent,
            ),
            onPress: () {
              if (busy.value == null) tap();
            },
          ),
        ],
      );
    }

    final canLoad =
        next != null &&
        !cursors.value.contains(next) &&
        !searching &&
        retry == null;
    final count = saved.length + candidates.length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: DesktopSearchField(
            controller: search,
            hintText: 'Search players',
            onChanged: changed,
          ),
        ),
        if (problem.value case final error?)
          Padding(
            padding: const EdgeInsets.all(12),
            child: _LibraryErrorBanner(message: error),
          ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 350 &&
                  canLoad &&
                  n is ScrollUpdateNotification &&
                  !cursors.value.contains(next)) {
                cursors.value = [...cursors.value, next];
              }
              return false;
            },
            child: ListView.builder(
              controller: scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 72),
              itemCount: count + 1,
              itemBuilder: (context, index) {
                if (index < saved.length) {
                  final p = saved[index];
                  return _PrepHomeRow(
                    name: playerWorkspaceDisplayName(p),
                    profile: p,
                    onTap: () => home.onOpenPlayer(p.id),
                    trailing: [
                      PhoneEventButton(
                        label: 'In Profiles',
                        icon: Icon(
                          FIcons.check,
                          size: 20,
                          color: context.chessColors.accent,
                        ),
                        onPress: () => home.onOpenPlayer(p.id),
                      ),
                    ],
                  );
                }
                if (index < count) {
                  return candidateRow(candidates[index - saved.length]);
                }
                if (!access.isAllowed) {
                  return DesktopAccessLockedSurface(
                    decision: access,
                    accessContext: _prepareCreateAccess,
                    surface: 'prepare_library_player_search',
                  );
                }
                if (searching || !active) {
                  return Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: DesktopSpinner(color: context.chessColors.accent),
                    ),
                  );
                }
                return Column(
                  children: [
                    if (retry != null)
                      _PrepDirectoryAction(
                        label: 'Could not load players. Retry',
                        onPress: retry,
                      )
                    else if (canLoad)
                      _PrepDirectoryAction(
                        label: 'More players',
                        onPress: () => cursors.value = [...cursors.value, next],
                      )
                    else if (count == 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 24, bottom: 8),
                        child: Text(
                          query.length == 1
                              ? 'Enter at least two characters to search ChessEver.'
                              : 'No players found',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (query.isNotEmpty)
                      _PrepDirectoryAction(
                        label: 'Create manual player',
                        onPress: busy.value == null ? () => add(null) : null,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _PrepDirectoryAction extends StatelessWidget {
  const _PrepDirectoryAction({required this.label, required this.onPress});
  final String label;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    onPress: onPress,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.chessColors.accent,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}
