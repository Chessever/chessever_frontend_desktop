part of '../panes/players_pane.dart';

enum _MemorialSort {
  peak('Peak rating', true),
  rank('Rank', false),
  name('Player name', false),
  born('Birth year', false),
  died('Death year', true),
  peakYear('Peak year', true);

  const _MemorialSort(this.label, this.descending);
  final String label;
  final bool descending;

  Comparable<dynamic>? value(MemorialEntry player) => switch (this) {
    peak => player.peakRating,
    rank => player.rank,
    name => _presentPlayerName(player.name, player.federation).toLowerCase(),
    born => _memorialYear(player.born),
    died => _memorialYear(player.died),
    peakYear => _memorialYear(player.peakDate),
  };
}

int? _memorialYear(String? date) =>
    date == null || date.length < 4 ? null : int.tryParse(date.substring(0, 4));

void _openRankingAttachment(BuildContext context, String path) {
  final uri = Uri.tryParse(path);
  if (uri == null ||
      uri.hasAuthority ||
      uri.hasScheme ||
      !path.startsWith('/')) {
    return;
  }
  unawaited(
    openDesktopAttachment(
      Uri.https('chessever.com', '/').resolveUri(uri),
      ProviderScope.containerOf(context, listen: false),
    ),
  );
}

void _openMemorialSource(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
  unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
}

class _MemorialPage extends HookConsumerWidget {
  const _MemorialPage({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(memorialCatalogProvider);
    final controller = useTextEditingController();
    final search = useListenable(controller).text.toLowerCase().trim();
    final sort = useState(_MemorialSort.peak);
    final descending = useState(true);
    final sorted = useMemoized(() {
      final matches =
          (catalog.valueOrNull?.players ?? const <MemorialEntry>[]).where((
            player,
          ) {
            final fields =
                [
                  player.name,
                  _presentPlayerName(player.name, player.federation),
                  player.title,
                  player.federation,
                  player.federationName ?? '',
                  player.peakRating?.toString() ?? '',
                ].join(' ').toLowerCase();
            return search.split(RegExp(r'\s+')).every(fields.contains);
          }).toList();
      matches.sort((left, right) {
        final a = sort.value.value(left);
        final b = sort.value.value(right);
        if (a == null && b != null) return 1;
        if (a != null && b == null) return -1;
        final order = a != null && b != null ? a.compareTo(b) : 0;
        return order == 0
            ? left.rank.compareTo(right.rank)
            : descending.value
            ? -order
            : order;
      });
      return matches;
    }, [catalog.valueOrNull, search, sort.value, descending.value]);

    return _RankingPageFrame(
      header: (
        title: 'ChessEver Memorial',
        subtitle: _memorialIntroduction,
        leading: null,
        trail: _trail(navigate),
        tabs: null,
      ),
      child: Builder(
        // Under the page scaffold, so PageInset is the page's.
        builder:
            (context) => LayoutBuilder(
              builder: (context, constraints) {
                final wide =
                    _contentWidth(context, constraints.maxWidth) >= 840;
                return CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: _pageInsets(context),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _PageContent(
                                  child: _MemorialHeader(
                                    catalog: catalog.valueOrNull,
                                  ),
                                ),
                                const SizedBox(height: PageGrid.space6),
                                const _Title(
                                  'Titled players by peak rating',
                                  small: true,
                                ),
                                const SizedBox(height: 6),
                                if (catalog.hasValue)
                                  _BodyCopy(
                                    _labelWithCount(
                                      'Titled players',
                                      sorted.length,
                                    ),
                                  ),
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    DesktopSearchField(
                                      controller: controller,
                                      onChanged: (_) {},
                                      hintText:
                                          'Search names, federations, or ratings',
                                    ),
                                    SizedBox(
                                      width: 160,
                                      child: FSelect<_MemorialSort>(
                                        initialValue: sort.value,
                                        items: {
                                          for (final item
                                              in _MemorialSort.values)
                                            item.label: item,
                                        },
                                        onChange: (value) {
                                          if (value == null ||
                                              value == sort.value) {
                                            return;
                                          }
                                          sort.value = value;
                                          descending.value = value.descending;
                                        },
                                      ),
                                    ),
                                    _Action(
                                      descending.value
                                          ? 'Descending'
                                          : 'Ascending',
                                      () =>
                                          descending.value = !descending.value,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                              ],
                            ),
                          ),
                          DecoratedSliver(
                            decoration: BoxDecoration(
                              color: context.chessColors.panel,
                              border: Border.all(
                                color: context.chessColors.divider,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                SliverToBoxAdapter(
                                  child: _Row(
                                    rank: '#',
                                    label: 'Titled player',
                                    value: 'Peak rating',
                                    extra:
                                        wide
                                            ? const [
                                              'Born',
                                              'Died',
                                              'Peak year',
                                            ]
                                            : null,
                                    header: true,
                                  ),
                                ),
                                if (catalog.isLoading)
                                  const SliverToBoxAdapter(child: _Loading())
                                else if (catalog.hasError)
                                  SliverToBoxAdapter(
                                    child: _Message(
                                      'Could not load the Memorial.',
                                      action: _Action(
                                        'Retry',
                                        () => ref.invalidate(
                                          memorialCatalogProvider,
                                        ),
                                      ),
                                    ),
                                  )
                                else if (sorted.isEmpty)
                                  const SliverToBoxAdapter(
                                    child: _Message(
                                      'No players match your search.',
                                    ),
                                  )
                                else
                                  SliverList.builder(
                                    itemCount: sorted.length,
                                    itemBuilder:
                                        (_, index) => _MemorialRow(
                                          player: sorted[index],
                                          wide: wide,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          SliverToBoxAdapter(
                            child:
                                isCompactWebLayout(context)
                                    ? _rankingSearchClearance
                                    : const SizedBox(height: PageGrid.space6),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

const _memorialIntroduction =
    'Sourced profiles and historical rating records of titled players from the FIDE-rated era.';

class _MemorialHeader extends StatelessWidget {
  const _MemorialHeader({required this.catalog});

  final MemorialCatalog? catalog;

  @override
  Widget build(BuildContext context) {
    final data = catalog;
    final phone = isCompactWebLayout(context);
    final facts = _BodyCopy(
      [
        if (data != null)
          '${data.players.length} titled players · ${math.max(0, data.players.length - data.launchCount)} added since launch',
        'Published rating era: 1967–present',
      ].join('\n'),
    );
    final about = _Panel(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Title('About this Memorial', small: true),
            const SizedBox(height: 8),
            // Wide pages carry the title and introduction on the title row,
            // so the Memorial's facts open this panel.
            if (!phone) ...[facts, const SizedBox(height: 8)],
            const _BodyCopy(
              'Ratings are historical records from the published FIDE rating era. You can submit a missing player, correction, source, photograph, biography, rating record, or PGN.',
            ),
            if (data != null) ...[
              const SizedBox(height: 8),
              _Action(
                'Contribute to the Memorial',
                () => _openMemorialSource(data.contributionUrl),
              ),
            ],
          ],
        ),
      ),
    );
    if (!phone) return about;
    final introduction = _Panel(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Title('ChessEver Memorial'),
            const SizedBox(height: 8),
            const _BodyCopy(_memorialIntroduction),
            const SizedBox(height: 12),
            facts,
          ],
        ),
      ),
    );
    return _RankingGrid(
      columns: 2,
      breakpoint: 820,
      gap: 12,
      children: [introduction, about],
    );
  }
}

class _MemorialRow extends StatelessWidget {
  const _MemorialRow({required this.player, required this.wide});

  final MemorialEntry player;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final born = _memorialYear(player.born)?.toString() ?? '—';
    final died = _memorialYear(player.died)?.toString() ?? '—';
    final peak = _memorialYear(player.peakDate)?.toString() ?? '—';
    final path = player.profilePath;
    final wiki = player.wikipediaUrl;
    final source = player.ratingSourceUrl;
    final federation = player.federationName ?? player.federation;
    final row = _Row(
      rank: player.rank.toString(),
      label: _presentPlayerName(player.name, player.federation),
      title: player.title,
      flag: player.federation,
      subtitle:
          wide
              ? federation
              : '$federation · Born $born · Died $died · Peak $peak',
      value: player.peakRating?.toString() ?? '—',
      extra: wide ? [born, died, peak] : null,
    );
    final interactive =
        path != null
            ? DesktopRankingsButton(
              onPress: () => _openRankingAttachment(context, path),
              child: row,
            )
            : wiki != null
            ? DesktopRankingsButton(
              onPress: () => _openMemorialSource(wiki),
              child: row,
            )
            : row;
    if (wiki == null && source == null) return interactive;
    return GestureDetector(
      onSecondaryTapUp: (event) async {
        final selected = await showDesktopContextMenu<String>(
          context: context,
          position: event.globalPosition,
          entries: [
            if (wiki != null)
              DesktopContextMenuItem(
                value: wiki,
                label: 'Wikipedia',
                icon: FIcons.externalLink,
              ),
            if (source != null)
              DesktopContextMenuItem(
                value: source,
                label: 'Rating source',
                icon: FIcons.externalLink,
              ),
          ],
        );
        if (selected != null) _openMemorialSource(selected);
      },
      child: interactive,
    );
  }
}
