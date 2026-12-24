part of 'friend_rewards.dart';

bool get contestWebEnabled =>
    kIsWeb && Uri.base.queryParameters['embedded'] != '1';

final _start = DateTime.utc(2026, 12, 24, 20, 37, 25);
final _end = DateTime.utc(2027, 1, 5);

DateTime _useClock({bool countdown = false}) {
  final now = useState(DateTime.now().toUtc());
  useEffect(() {
    void tick() => now.value = DateTime.now().toUtc();
    Timer? timer;
    void schedule() {
      final current = DateTime.now().toUtc();
      if (!current.isBefore(_end)) return;
      timer = Timer(
        countdown ? const Duration(seconds: 1) : _end.difference(current),
        () {
          tick();
          schedule();
        },
      );
    }

    schedule();
    final listener = AppLifecycleListener(onResume: tick);
    return () {
      timer?.cancel();
      listener.dispose();
    };
  }, [countdown]);
  return now.value;
}

class _ContestBanner extends HookConsumerWidget {
  const _ContestBanner();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final closed = !_useClock().isBefore(_end);
    return SettingsRow(
      leading: Icon(
        Icons.emoji_events_rounded,
        color: context.chessColors.accent,
      ),
      label:
          closed ? 'Year-end referral results' : 'Win a free year of ChessEver',
      description:
          closed
              ? 'View the final leaderboard'
              : 'Year-end referral contest · Dec 24 – Jan 4 UTC',
      trailing: const SettingsValueChevron(),
      onTap:
          () => ref
              .read(desktopTabsProvider.notifier)
              .open(TabKind.referralContest, reuseExisting: true),
    );
  }
}

typedef _BoardQuery = ({String owner, int page});
final _standings = FutureProvider.autoDispose
    .family<Map<String, dynamic>, _BoardQuery>((ref, q) async {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != q.owner) {
        throw StateError('Account changed');
      }
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
      return await client.rpc(
            'year_end_leaderboard',
            params: {'p_page': q.page},
          )
          as Map<String, dynamic>;
    });

class ReferralContest extends HookConsumerWidget {
  const ReferralContest({super.key, this.visitor = false});
  final bool visitor;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = _useOwner();
    final colors = context.chessColors;
    return ColoredBox(
      color: colors.background,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _PrizeHeader(),
                  const SizedBox(height: 20),
                  if (visitor)
                    DesktopDialogButton(
                      label: 'Sign in to view the leaderboard',
                      tone: DesktopDialogButtonTone.primary,
                      onPress:
                          () => showVisitorGateSheet(
                            context,
                            VisitorGateAction.openProfile,
                            title: 'ChessEver referral contest',
                            message:
                                'Sign in to see your referral link, verified referrals and rank.',
                          ),
                    )
                  else if (owner == null)
                    const SettingsRow(
                      label: 'Sign in with a verified account to compete.',
                    )
                  else
                    _Board(key: ValueKey(owner), owner: owner),
                  const SizedBox(height: 24),
                  const SettingsGroup(
                    children: [
                      SettingsRow(
                        label: 'How referrals count',
                        description:
                            'Each new friend who verifies from December 24, 2026 at 20:37:25 UTC through January 4, 2027 UTC counts once, even if they registered earlier. Verification can take a few minutes to appear.',
                      ),
                      SettingsRow(
                        label: 'Who gets credit?',
                        description:
                            'The last referral link used in the 30 days before signup gets credit. Otherwise the first matching email invitation in that period counts. Each successful referral earns 100 points.',
                      ),
                      SettingsRow(
                        label: 'Ties and review',
                        description:
                            'If counts match, the player who reached that total first ranks higher. We review referrals before confirming winners on January 5.',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrizeHeader extends HookWidget {
  const _PrizeHeader();
  @override
  Widget build(BuildContext context) {
    final now = _useClock(countdown: true);
    final upcoming = now.isBefore(_start);
    final left = (upcoming ? _start : _end).difference(now);
    final closed = !now.isBefore(_end);
    const gold = Color(0xffffdb88);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xff112c39), Color(0xff195650)],
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              Icon(Icons.emoji_events_rounded, size: 32, color: gold),
              Text(
                'YEAR-END REFERRAL CONTEST',
                style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                  color: gold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            closed ? 'Year-end standings' : 'Win a year of ChessEver',
            style: const TextStyle(
              fontSize: 30,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          if (!closed) ...[
            const Text(
              'Refer friends to compete. Share your link or invite them by email. Each friend who verifies a new account earns you one referral and 100 points.',
              style: TextStyle(color: Colors.white, fontSize: 16, height: 1.45),
            ),
            const SizedBox(height: 10),
          ],
          const Text(
            'The top 5 referrers each win a free annual subscription. Winners announced January 5 after review.',
            style: TextStyle(color: Colors.white, fontSize: 16, height: 1.45),
          ),
          const SizedBox(height: 18),
          Text(
            closed
                ? 'Closed January 5, 2027 · 00:00 UTC'
                : '${upcoming ? 'Starts' : 'Ends'} in ${left.inDays}d ${left.inHours % 24}h ${left.inMinutes % 60}m ${left.inSeconds % 60}s  ·  Dec 24 – Jan 4 UTC',
            style: const TextStyle(color: gold, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

// Preview only. Never merge these rows into the server totals or winners.
const _examples = [
  ('knight_owl', 2),
  ('quiet_gambit', 2),
  ('rook_runner', 2),
  ('bishop_pair', 2),
  ('pawn_pilot', 1),
  ('castle_early', 1),
  ('tempo_seeker', 1),
  ('file_opener', 1),
  ('last_rank', 1),
];

class _Board extends HookConsumerWidget {
  const _Board({super.key, required this.owner});
  final String owner;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = useState(1);
    final provider = _standings((owner: owner, page: page.value));
    void refresh() => ref.invalidate(provider);
    final colors = context.chessColors;
    final closed = !_useClock().isBefore(_end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!closed) ...[
          _data(
            ref,
            (owner: owner, view: 'summary', offset: 0),
            (summary) => SettingsGroup(
              children: [
                _LinkRow(code: summary['code'] as String),
                if (summary['sending'] == true)
                  _Invite(onSent: () => refreshFriendRewards(ref)),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        ref
            .watch(provider)
            .when(
              loading: () => const SettingsRow(label: 'Loading standings…'),
              error:
                  (_, __) => SettingsRow(
                    label: 'Could not load standings',
                    trailing: DesktopDialogButton(
                      label: 'Retry',
                      onPress: refresh,
                    ),
                  ),
              data: (data) {
                final mine = data['mine'] as Map?;
                final published = data['published'] == true;
                final current = data['page'] as int;
                final total = data['total'] as int;
                final pages = (total + 24) ~/ 25;
                final updated =
                    DateTime.parse(data['updated'] as String).toUtc();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (published) ...[
                      const SettingsSectionHeader(
                        icon: Icons.emoji_events_rounded,
                        title: 'Confirmed winners',
                      ),
                      SettingsGroup(
                        children: [
                          for (final row in data['winners'] as List)
                            _Standing(row, winner: true),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ] else if (closed)
                      const SettingsRow(
                        label: 'Results under review',
                        description:
                            'The standings are provisional until the winners are approved.',
                      ),
                    SettingsGroup(
                      children: [
                        SettingsRow(
                          label: 'Your verified referrals',
                          trailing: Text(
                            "${mine?['score'] ?? 0}",
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        SettingsRow(
                          label: 'Your rank',
                          trailing: Text(
                            mine == null
                                ? 'Unranked'
                                : "#${mine['rank']} of $total",
                            style: TextStyle(
                              color: colors.foreground,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            published ? 'Final standings' : 'Leaderboard',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: colors.foreground,
                            ),
                          ),
                        ),
                        DesktopDialogIconButton(
                          icon: Icons.refresh_rounded,
                          tooltip: 'Refresh standings',
                          onPress: refresh,
                        ),
                      ],
                    ),
                    Text(
                      'Updated ${DateFormat('MMM d, HH:mm').format(updated)} UTC',
                      style: TextStyle(color: colors.secondary),
                    ),
                    const SizedBox(height: 12),
                    SettingsGroup(
                      children: [
                        if (total == 0 && !closed && !published) ...[
                          const SettingsRow(
                            label: 'Sample leaderboard',
                            description:
                                'These fictional players disappear when the first qualifying referral arrives. They cannot win prizes.',
                          ),
                          const _Standing(null),
                          for (final (index, example) in _examples.indexed)
                            _Standing({
                              'rank': index + 1,
                              'handle': example.$1,
                              'score': example.$2,
                            }),
                        ] else if (total == 0)
                          const SettingsRow(
                            label: 'No qualifying referrals yet',
                          )
                        else ...[
                          const _Standing(null),
                          for (final row in data['rows'] as List)
                            _Standing(
                              row,
                              winner: published && row['rank'] <= 5,
                            ),
                        ],
                      ],
                    ),
                    if (pages > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            DesktopDialogButton(
                              label: 'Previous',
                              onPress:
                                  current > 1
                                      ? () => page.value = current - 1
                                      : null,
                            ),
                            Text(
                              '$current / $pages',
                              style: TextStyle(color: colors.foreground),
                            ),
                            DesktopDialogButton(
                              label: 'Next',
                              onPress:
                                  current < pages
                                      ? () => page.value = current + 1
                                      : null,
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
      ],
    );
  }
}

class _Standing extends StatelessWidget {
  const _Standing(this.row, {this.winner = false});
  final Map? row;
  final bool winner;
  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final r = row;
    final mine = r?['mine'] == true;
    return Container(
      color: mine ? colors.accent.withValues(alpha: .12) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: DefaultTextStyle(
        style: TextStyle(
          color: mine ? colors.accent : colors.foreground,
          fontSize: 14,
          fontWeight:
              mine || r == null || winner ? FontWeight.bold : FontWeight.w500,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 54,
              child: Text(r == null ? 'Rank' : "#${r['rank']}"),
            ),
            if (winner)
              const Icon(
                Icons.emoji_events_rounded,
                color: Color(0xffcf992c),
                size: 18,
              ),
            Expanded(
              child: Text(
                r == null
                    ? 'Username'
                    : "@${r['handle']}${mine ? ' (you)' : ''}",
              ),
            ),
            Text(r == null ? 'Referrals' : "${r['score']}"),
          ],
        ),
      ),
    );
  }
}
