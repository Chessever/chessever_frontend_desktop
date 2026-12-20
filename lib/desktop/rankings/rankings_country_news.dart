part of '../panes/players_pane.dart';

class _FederationTabs extends StatelessWidget {
  const _FederationTabs({
    required this.showingNews,
    required this.playersLabel,
    required this.newsLabel,
    required this.onPlayers,
    required this.onNews,
  });

  final bool showingNews;
  final String playersLabel;
  final String newsLabel;
  final VoidCallback onPlayers;
  final VoidCallback onNews;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.bottomLeft,
    children: [
      const Positioned(left: 0, right: 0, bottom: 0, child: _RankingDivider()),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            DesktopRankingsTab(
              label: playersLabel,
              selected: !showingNews,
              onPress: onPlayers,
            ),
            const SizedBox(width: 8),
            DesktopRankingsTab(
              label: newsLabel,
              selected: showingNews,
              onPress: onNews,
            ),
          ],
        ),
      ),
    ],
  );
}

class _FederationNewsPage extends StatelessWidget {
  const _FederationNewsPage({
    super.key,
    required this.header,
    required this.heading,
    required this.countryName,
    required this.news,
    required this.page,
    required this.onPage,
    required this.onRetry,
  });

  final _RankingHeader header;
  final List<Widget> heading;
  final String countryName;
  final AsyncValue<FederationNews> news;
  final int page;
  final ValueChanged<int> onPage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _RankingPageFrame(
    header: header,
    child: Builder(
      // Under the page scaffold, so PageInset is the page's.
      builder:
          (context) => ListView(
            padding: _pageInsets(context, bottom: PageGrid.space6),
            children: [
              _PageContent(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: heading,
                ),
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                runSpacing: 4,
                children: [
                  _Title('News connected to $countryName', small: true),
                  if (news.valueOrNull?.totalCount case final count?)
                    _BodyCopy(
                      "${NumberFormat.decimalPattern('en').format(count)} "
                      "${count == 1 ? 'story' : 'stories'}",
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const _BodyCopy(
                'Published stories connected through represented players, teams, '
                'event hosts, organizers, or direct country context.',
              ),
              const SizedBox(height: 12),
              news.when(
                loading: () => const _Loading(),
                error:
                    (_, _) => _Message(
                      'Could not load federation news.',
                      action: _Action('Retry', onRetry),
                    ),
                data:
                    (result) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (result.items.isEmpty)
                          const _Message('No stories on this page.'),
                        for (final story in result.items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _FederationStoryRow(story),
                          ),
                        if (page > 1 || result.totalCount > result.pageSize)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (page > 1)
                                  _Action('Previous', () => onPage(page - 1)),
                                _BodyCopy('Page $page'),
                                if (page < 9999 &&
                                    page * result.pageSize < result.totalCount)
                                  _Action('Next', () => onPage(page + 1)),
                              ],
                            ),
                          ),
                      ],
                    ),
              ),
              if (isCompactWebLayout(context)) _rankingSearchClearance,
            ],
          ),
    ),
  );
}

class _FederationStoryRow extends StatelessWidget {
  const _FederationStoryRow(this.story);

  final FederationStory story;

  @override
  Widget build(BuildContext context) {
    final site = Uri.https('chessever.com');
    final uri = site.resolve(story.path);
    final image = story.imageUrl == null ? null : site.resolve(story.imageUrl!);
    final link = NewsLink.parse(uri);
    final metadata = [
      if (story.publishedAt case final date?)
        DateFormat.yMMMd('en_US').format(date.toLocal()),
      for (final role in story.roles)
        switch (role) {
          'player' => 'Player',
          'event-host' => 'Event host',
          'organizer' => 'Organizer',
          'subject' => 'Country context',
          'team' => 'Team',
          _ => role,
        },
    ].join(' · ');
    final content = Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: NewsCoverImage(
              url: image?.toString(),
              width: 80,
              height: 52,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  story.title,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (metadata.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  _BodyCopy(metadata),
                ],
              ],
            ),
          ),
          if (link?.id != null)
            Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(
                FIcons.chevronRight,
                size: 16,
                color: context.chessColors.secondary,
              ),
            ),
        ],
      ),
    );
    if (link?.id == null) return _Panel(child: content);
    return DesktopRankingsButton(
      outlined: true,
      onPress:
          () => unawaited(
            openDesktopAttachment(
              uri,
              ProviderScope.containerOf(context, listen: false),
            ),
          ),
      child: content,
    );
  }
}
