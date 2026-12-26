part of 'friend_rewards.dart';

bool get contestWebEnabled =>
    kIsWeb && Uri.base.queryParameters['embedded'] != '1';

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
        countdown ? const Duration(minutes: 1) : _end.difference(current),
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
          closed ? 'Year-end referral results' : 'Win up to a year of Premium',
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

/// Without an [owner] it is what a signed-out visitor sees.
typedef _BoardQuery = ({String? owner, int page});
final _standings = FutureProvider.autoDispose
    .family<Map<String, dynamic>, _BoardQuery>((ref, q) async {
      // Set first, so a failed read is tried again too.
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
      final client = Supabase.instance.client;
      if (q.owner != null && client.auth.currentUser?.id != q.owner) {
        throw StateError('Account changed');
      }
      return await client.rpc(
            'year_end_leaderboard',
            params: {'p_page': q.page},
          )
          as Map<String, dynamic>;
    });

/// Free Premium for 1st to 5th place.
const contestPrizes = ['1 year', '9 months', '6 months', '3 months', '1 month'];

String _nth(int n) =>
    '$n${n % 100 >= 11 && n % 100 <= 13 ? 'th' : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        }}';

String _friends(int n) => n == 1 ? '1 friend' : '$n friends';

/// The next prize within reach: how many more friends it takes and the place
/// they bring. Null in 1st place.
///
/// [others] are the other players' totals, highest first. A tie goes to
/// whoever got there first, so passing someone takes one friend more than
/// they have.
({int friends, int place})? nextContestPrize(
  List<int> others, {
  int score = 0,
  int? rank,
}) {
  if (rank == 1) return null;
  final above = rank != null && rank <= 5 ? rank - 2 : 4;
  final target = (above < others.length ? others[above] : 0) + 1;
  return (
    friends: target - score,
    place: others.where((other) => other >= target).length + 1,
  );
}

class ReferralContest extends HookConsumerWidget {
  const ReferralContest({super.key, this.visitor = false});
  final bool visitor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = _useOwner();
    final closed = !_useClock().isBefore(_end);
    final page = useState(1);
    // Everyone sees the leaderboard, signed in or not.
    final reader = visitor ? null : owner;
    final first = (owner: reader, page: 1);
    final shown = (owner: reader, page: page.value);
    if (reader == null) {
      return ContestView(
        visitor: visitor,
        closed: closed,
        top: ref.watch(_standings(first)),
        board: ref.watch(_standings(shown)),
        onPage: (value) => page.value = value,
        onRetry: () => ref.invalidate(_standings),
      );
    }
    final summary = (owner: reader, view: 'summary', offset: 0);
    final friends = (owner: reader, view: 'referrals', offset: 0);
    return ContestView(
      closed: closed,
      account: ref.watch(_dashboard(summary)),
      friends: ref.watch(_dashboard(friends)),
      top: ref.watch(_standings(first)),
      board: ref.watch(_standings(shown)),
      onPage: (value) => page.value = value,
      onRetry: () {
        ref.invalidate(_dashboard);
        ref.invalidate(_standings);
      },
      onInvited: () => refreshFriendRewards(ref),
    );
  }
}

/// The contest page for what the server answered so far. Without an
/// [account] it is the visitor's page, or asks for a verified account.
class ContestView extends HookConsumerWidget {
  const ContestView({
    super.key,
    this.visitor = false,
    required this.closed,
    this.account,
    this.friends,
    this.top,
    this.board,
    this.onPage,
    this.onRetry,
    this.onInvited,
  });

  final bool visitor;
  final bool closed;
  final AsyncValue<Map<String, dynamic>>? account;
  final AsyncValue<Map<String, dynamic>>? friends;

  /// The leaderboard's first page, for the street and the player's place.
  final AsyncValue<Map<String, dynamic>>? top;

  /// The page of the leaderboard the player reads.
  final AsyncValue<Map<String, dynamic>>? board;
  final ValueChanged<int>? onPage;
  final VoidCallback? onRetry;
  final VoidCallback? onInvited;

  static const _white = Color(0xFFE3EEF4);
  static const _quiet = Color(0xFFB9C6CF);
  static const _lamp = Color(0xFFFFD9A0);

  void _signIn(BuildContext context) => showVisitorGateSheet(
    context,
    VisitorGateAction.openProfile,
    title: 'Get your invite link',
    message: 'Sign in to get your link and your place on the leaderboard.',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final data = top?.valueOrNull;
    final rows = (data?['rows'] as List? ?? const []).cast<Map>();
    final mine = data?['mine'] as Map?;
    final published = data?['published'] == true;
    final winners =
        published
            ? (data?['winners'] as List? ?? const []).cast<Map>()
            : rows.take(5).toList();
    final housed = winners.any((row) => row['mine'] == true);

    StreetHouse house(int i) {
      final place = _nth(i + 1), prize = contestPrizes[i];
      if (data == null) {
        return StreetHouse(place: place, prize: prize, name: '$place place');
      }
      if (i >= winners.length) {
        return StreetHouse(
          place: place,
          prize: prize,
          name: closed ? 'No one' : 'Open',
          detail: '$place place',
          lit: false,
        );
      }
      final row = winners[i];
      final me = row['mine'] == true;
      return StreetHouse(
        place: place,
        prize: prize,
        name: me ? 'You' : '${row['handle']}',
        detail: _friends(row['score'] as int),
        mine: me,
      );
    }

    final outside =
        closed || housed
            ? null
            : visitor || account == null
            ? 'Not in yet'
            : mine != null
            ? _friends(mine['score'] as int)
            : data != null
            ? 'No friends yet'
            : '';

    return ColoredBox(
      color: colors.background,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final wide = width >= ContestStreet.wideFrom;
          final content = width >= 1688 ? 1420.0 : 1160.0;
          final inset =
              wide
                  ? ((width - content) / 2).clamp(
                    width >= 1128 ? 40.0 : 32.0,
                    double.infinity,
                  )
                  : 16.0;
          final title = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PremiumHeadline(
                published ? 'Five players won' : 'Five players win',
                second: 'up to a year of Premium.',
                size:
                    wide
                        ? (width * .0484).clamp(44, 66)
                        : (width * .102).clamp(32, 46),
                color: Colors.white,
                emphasis: _lamp,
              ),
              SizedBox(height: wide ? 12 : 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  published
                      ? 'They brought the most chess friends to ChessEver.'
                      : closed
                      ? 'The contest has ended. Thank you to everyone who '
                          'brought a friend.'
                      : 'Bring the most chess friends to ChessEver by '
                          'January\u00a04.',
                  style: TextStyle(
                    color: _white,
                    fontSize: wide ? 18 : 16,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          );
          final action = _action(context, wide, rows, mine, housed, published);
          final words =
              wide
                  ? Padding(
                    padding: EdgeInsets.fromLTRB(inset, 44, inset, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: 28),
                        SizedBox(
                          width: width >= 1128 ? 430 : 380,
                          child: action,
                        ),
                      ],
                    ),
                  )
                  : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: action,
                        ),
                      ],
                    ),
                  );

          final unscored = data != null && rows.isEmpty && !closed;
          final left = [
            ..._leaderboard(context),
            if (!closed && (account == null || unscored)) ...[
              const SizedBox(height: 36),
              ..._howToWin(context),
            ],
          ];
          final right = [
            if (account != null && !closed) ..._yourFriends(context, ref),
            ..._rules(context),
          ];
          return DesktopScrollHost(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                ContestStreet(
                  width: width,
                  houses: [for (var i = 0; i < 5; i++) house(i)],
                  outside: outside,
                  fireworks: published,
                  words: words,
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    wide ? 44 : 28,
                    inset,
                    100,
                  ),
                  child:
                      wide
                          ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _column(left)),
                              SizedBox(width: width >= 1128 ? 64 : 44),
                              Expanded(child: _column(right)),
                            ],
                          )
                          : _column([
                            ...left,
                            const SizedBox(height: 36),
                            ...right,
                            if (!closed) ...[
                              const SizedBox(height: 10),
                              if (visitor)
                                _LampButton(
                                  label: 'Get my invite link',
                                  onPress: () => _signIn(context),
                                )
                              else if (account?.valueOrNull?['code']
                                  case final String code)
                                _LampButton(
                                  label: 'Send to a friend',
                                  icon: Icons.ios_share_rounded,
                                  onPress: () => _shareInvite(context, code),
                                ),
                            ],
                          ]),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );

  /// The one thing to do, beside the headline: get the link, or send it.
  Widget _action(
    BuildContext context,
    bool wide,
    List<Map> rows,
    Map? mine,
    bool housed,
    bool published,
  ) {
    Widget line(String text) => Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 17,
        height: 1.45,
        fontWeight: FontWeight.w600,
      ),
    );
    Widget small(String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        text,
        style: const TextStyle(color: _quiet, fontSize: 14, height: 1.45),
      ),
    );
    if (closed) {
      final score = mine?['score'] as int? ?? 0;
      final (title, note) =
          published && housed
              ? (
                'You came ${_nth(mine!['rank'] as int)}. You won '
                    '${contestPrizes[(mine['rank'] as int) - 1].replaceFirst(' ', '\u00a0')} of Premium.',
                'We add it to your account. Any Premium time you have already '
                    'paid for is kept.',
              )
              : published
              ? (
                score == 0
                    ? 'Thank you for playing.'
                    : 'Thank you for playing. You brought ${_friends(score)}.',
                'The points you earned stay in your account.',
              )
              : (
                mine == null
                    ? 'The contest has ended.'
                    : 'You are ${_nth(mine['rank'] as int)} for now.',
                'We are checking the results. The winners are named on '
                    'January\u00a05.',
              );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PremiumHeadline(title, size: 34, color: Colors.white),
          small(note),
        ],
      );
    }
    if (visitor) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _TimeLeft(),
          const SizedBox(height: 4),
          _LampButton(
            label: 'Get my invite link',
            height: 56,
            onPress: () => _signIn(context),
          ),
          small(
            'The account is free. Each new friend who joins counts as one.',
          ),
        ],
      );
    }
    final account = this.account;
    if (account == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _TimeLeft(),
          line('Sign in with a verified account to compete.'),
        ],
      );
    }
    final summary = account.valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _TimeLeft(),
        line(top?.valueOrNull == null ? ' ' : _goal(rows, mine)),
        const SizedBox(height: 12),
        if (summary?['code'] case final String code)
          _InviteBar(
            code: code,
            mail: summary?['sending'] == true,
            wide: wide,
            onInvited: onInvited,
          )
        else if (account.hasError)
          _LampButton(label: 'Load my link again', onPress: onRetry)
        else if (summary == null)
          const _LinkBox(link: 'Loading your link…')
        else
          small('Invite links are not available for this account yet.'),
      ],
    );
  }

  static String _goal(List<Map> rows, Map? mine) {
    final rank = mine?['rank'] as int?;
    final next = nextContestPrize(
      [
        for (final row in rows)
          if (row['mine'] != true) row['score'] as int,
      ],
      score: mine?['score'] as int? ?? 0,
      rank: rank,
    );
    if (next == null) return 'You are 1st: 1\u00a0year\u00a0free. Stay ahead.';
    final count = next.friends == 1 ? 'One' : '${next.friends}';
    final prize = contestPrizes[next.place - 1].replaceFirst(' ', '\u00a0');
    return '${rank != null && rank <= 5 ? 'You are ${_nth(rank)}. ' : ''}'
        '$count${mine == null ? '' : ' more'} '
        'friend${next.friends == 1 ? '' : 's'} and you are '
        '${_nth(next.place)}: $prize\u00a0free.';
  }

  List<Widget> _leaderboard(BuildContext context) {
    final colors = context.chessColors;
    final board = this.board ?? const AsyncLoading<Map<String, dynamic>>();
    final data = board.valueOrNull;
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 14),
      child: Text(
        text,
        style: TextStyle(color: colors.secondary, fontSize: 15),
      ),
    );
    // The places nobody holds yet, so the list always shows all five prizes.
    List<Widget> open(int from, [String name = 'Open']) => [
      for (var i = from; i < 5; i++) _LeaderRow.open(i + 1, name),
    ];
    if (data == null) {
      return [
        _heading(context, 'Leaderboard'),
        if (board.hasError)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Could not load the leaderboard',
                    style: TextStyle(color: colors.foreground, fontSize: 16),
                  ),
                  DesktopDialogButton(label: 'Retry', onPress: onRetry),
                ],
              ),
            ),
          )
        else ...[
          note('Loading…'),
          const _LeaderRow.head(),
          ...open(0, ''),
        ],
      ];
    }
    final published = data['published'] == true;
    final rows = (data['rows'] as List).cast<Map>();
    final current = data['page'] as int;
    final pages = ((data['total'] as int) + 24) ~/ 25;
    return [
      _heading(context, 'Leaderboard'),
      note(
        published
            ? 'Final'
            : closed
            ? 'Being checked'
            : rows.isEmpty
            ? 'Nobody has scored yet. One friend puts you in 1st place.'
            : 'Updated every minute',
      ),
      if (rows.isEmpty && closed)
        Text(
          'No qualifying referrals.',
          style: TextStyle(color: colors.foreground, fontSize: 16),
        )
      else
        const _LeaderRow.head(),
      for (final row in rows) ...[
        _LeaderRow(row),
        if (row['rank'] == 5)
          Container(
            color: const Color(0xFFF2B65C),
            padding: const EdgeInsets.symmetric(vertical: 5),
            alignment: Alignment.center,
            child: Text(
              published ? 'These five won Premium' : 'The top five win',
              style: const TextStyle(
                color: Color(0xFF1A1206),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
      if (!closed && current == 1) ...open(rows.length),
      if (pages > 1)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              DesktopDialogButton(
                label: 'Previous',
                onPress: current > 1 ? () => onPage?.call(current - 1) : null,
              ),
              Text(
                'Page $current of $pages',
                style: TextStyle(color: colors.secondary, fontSize: 15),
              ),
              DesktopDialogButton(
                label: 'Next',
                onPress:
                    current < pages ? () => onPage?.call(current + 1) : null,
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _howToWin(BuildContext context) => [
    _heading(context, 'How to win'),
    const SizedBox(height: 16),
    ..._facts(context, const [
      ('Send your link', 'By message, by email or in your club’s group chat.'),
      (
        'Your friend joins',
        'They open a free account and confirm their email.',
      ),
      (
        'Finish in the top five',
        'Each place has its own prize. First place wins a year.',
      ),
    ]),
  ];

  List<Widget> _rules(BuildContext context) => [
    _heading(context, 'The rules'),
    const SizedBox(height: 16),
    ..._facts(context, const [
      (
        'The prizes',
        'Free Premium: 1\u00a0year for 1st place, 9\u00a0months for 2nd, '
            '6\u00a0months for 3rd, 3\u00a0months for 4th and 1\u00a0month '
            'for 5th. We check the results and name the winners on '
            'January\u00a05.',
      ),
      (
        'Who counts',
        'New friends who confirm their account from December 24, 20:37 UTC '
            'to the end of January\u00a04 UTC. Each counts once, and can take '
            'a few minutes to show.',
      ),
      (
        'Whose friend is it',
        'The last invite link your friend used in the 30 days before joining. '
            'With no link, the first email invitation.',
      ),
      ('If two players tie', 'Whoever got there first is ahead.'),
    ]),
  ];

  /// Who joined and who is still only invited, newest first.
  List<Widget> _yourFriends(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final rows = (friends?.valueOrNull?['rows'] as List?)?.cast<Map>();
    if (rows == null) return const [];
    final edge = BoxDecoration(
      border: Border(top: BorderSide(color: colors.divider)),
    );
    return [
      _heading(context, 'Your friends'),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        Container(
          decoration: edge,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Your friends show up here when they join.',
            style: TextStyle(color: colors.secondary, fontSize: 16),
          ),
        ),
      for (final row in rows.take(6))
        Container(
          decoration: edge,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Text(
                  '${row['label']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.foreground, fontSize: 16),
                ),
              ),
              if (row['status'] == 'joined')
                Icon(Icons.check_rounded, size: 18, color: colors.positive),
              Text(
                switch (row['status']) {
                  'joined' => 'Joined',
                  'expired' => 'Expired',
                  _ => 'Invited',
                },
                style: TextStyle(
                  color:
                      row['status'] == 'joined'
                          ? colors.positive
                          : colors.secondary,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      if (rows.length > 6)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: DesktopDialogButton(
              label: 'See all',
              onPress:
                  () => ref
                      .read(desktopTabsProvider.notifier)
                      .open(TabKind.referrals, reuseExisting: true),
            ),
          ),
        ),
      const SizedBox(height: 36),
    ];
  }

  static Widget _heading(BuildContext context, String text) =>
      PremiumHeadline(text, size: 36, color: context.chessColors.foreground);

  static List<Widget> _facts(
    BuildContext context,
    List<(String, String)> facts,
  ) => [
    for (final (title, text) in facts)
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(
              title,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Text(
                text,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 16,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
  ];
}

/// "10 days left   Ends Jan 4, 6:00 PM your time". The contest ends with
/// January 4 in UTC, which is a different hour, or day, for most players.
class _TimeLeft extends HookWidget {
  const _TimeLeft();

  @override
  Widget build(BuildContext context) {
    final left = _end.difference(_useClock(countdown: true));
    String count(int n, String unit) => '$n $unit${n == 1 ? '' : 's'} left';
    return Wrap(
      spacing: 14,
      children: [
        Text(
          left.inDays > 0
              ? count(left.inDays, 'day')
              : left.inHours > 0
              ? count(left.inHours, 'hour')
              : count(left.inMinutes, 'minute'),
          style: const TextStyle(
            color: ContestView._lamp,
            fontSize: 15,
            height: 1.6,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          'Ends ${DateFormat('MMM d, h:mm a').format(_end.toLocal())} '
          'your time',
          style: const TextStyle(
            color: ContestView._quiet,
            fontSize: 15,
            height: 1.6,
          ),
        ),
      ],
    );
  }
}

const _inviteText =
    'I follow chess tournaments on ChessEver. The account is free. Join me:';

/// The phone's own share menu, or a copied link where there is none.
Future<void> _shareInvite(BuildContext context, String code) async {
  final link = 'https://chessever.com/r/$code';
  final box = context.findRenderObject() as RenderBox?;
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: '$_inviteText $link',
        mailToFallbackEnabled: false,
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) showDesktopToast(context, 'Link copied');
  }
}

/// The link, and the ways to send it.
class _InviteBar extends HookWidget {
  const _InviteBar({
    required this.code,
    required this.mail,
    required this.wide,
    required this.onInvited,
  });

  final String code;

  /// Whether ChessEver emails invitations at the moment.
  final bool mail;
  final bool wide;
  final VoidCallback? onInvited;

  @override
  Widget build(BuildContext context) {
    final mailing = useState(false);
    final link = 'https://chessever.com/r/$code';
    final targets = <(String, String, Uri)>[
      (
        'WhatsApp',
        _whatsApp,
        Uri.https('wa.me', '/', {'text': '$_inviteText $link'}),
      ),
      (
        'Telegram',
        _telegram,
        Uri.https('t.me', '/share/url', {'url': link, 'text': _inviteText}),
      ),
      (
        'X',
        _x,
        Uri.https('x.com', '/intent/post', {'url': link, 'text': _inviteText}),
      ),
    ];
    final mailButton = DesktopTooltip(
      message: 'Email',
      child: _Tap(
        label: 'Invite by email',
        height: wide ? 46 : 52,
        onPress: () => mailing.value = true,
        child: const Icon(Icons.mail_outline_rounded, size: 20),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _LinkBox(link: 'chessever.com/r/$code', copy: link, lit: wide),
        if (mailing.value)
          _MailForm(onClose: () => mailing.value = false, onInvited: onInvited)
        else if (wide)
          Row(
            spacing: 8,
            children: [
              for (final (name, glyph, uri) in targets)
                Expanded(
                  child: DesktopTooltip(
                    message: name,
                    child: _Tap(
                      label: 'Send by $name',
                      height: 46,
                      onPress: () => unawaited(launchDesktopWebUrl(uri)),
                      child: SvgPicture.string(
                        '<svg xmlns="http://www.w3.org/2000/svg" '
                        'viewBox="0 0 24 24"><path fill="#fff" d="$glyph"/>'
                        '</svg>',
                        width: 20,
                        height: 20,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              if (mail) Expanded(child: mailButton),
            ],
          )
        else
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _LampButton(
                  label: 'Send to a friend',
                  icon: Icons.ios_share_rounded,
                  onPress: () => _shareInvite(context, code),
                ),
              ),
              if (mail) SizedBox(width: 52, child: mailButton),
            ],
          ),
      ],
    );
  }
}

/// The white field with the link and its Copy button.
class _LinkBox extends HookWidget {
  const _LinkBox({required this.link, this.copy, this.lit = true});
  final String link;
  final String? copy;

  /// Whether Copy is the page's main button. On a phone that is Send.
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final copied = useState(false);
    useEffect(() {
      if (!copied.value) return null;
      return Timer(
        const Duration(seconds: 2),
        () => copied.value = false,
      ).cancel;
    }, [copied.value]);
    return Container(
      height: 60,
      padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              link,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF14212A),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (copy case final copy?)
            _LampButton(
              label: copied.value ? 'Copied' : 'Copy',
              icon: copied.value ? Icons.check_rounded : Icons.copy_rounded,
              height: 48,
              fill: lit ? null : const Color(0xFFE6EBEE),
              onPress: () async {
                await Clipboard.setData(ClipboardData(text: copy));
                if (context.mounted) copied.value = true;
              },
            ),
        ],
      ),
    );
  }
}

class _MailForm extends HookWidget {
  const _MailForm({required this.onClose, required this.onInvited});
  final VoidCallback onClose;
  final VoidCallback? onInvited;

  @override
  Widget build(BuildContext context) {
    final email = useTextEditingController();
    final busy = useState(false);
    Future<void> send() async {
      if (busy.value) return;
      busy.value = true;
      final (sent, message) = await _inviteByEmail(email.text);
      if (!context.mounted) return;
      busy.value = false;
      showDesktopToast(context, message, error: !sent);
      if (!sent) return;
      onInvited?.call();
      onClose();
    }

    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Theme(
            data: ThemeData.dark(),
            child: TextField(
              controller: email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              onSubmitted: (_) => send(),
              style: const TextStyle(color: Colors.white, fontSize: 16),
              decoration: InputDecoration(
                hintText: 'Friend’s email',
                hintStyle: const TextStyle(color: ContestView._quiet),
                filled: true,
                fillColor: const Color(0xFF0A1116),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0x59FFFFFF)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(
                    color: Color(0xFFF2B65C),
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
        ),
        _LampButton(
          label: busy.value ? 'Sending…' : 'Send',
          height: 48,
          fill: Colors.white,
          onPress: busy.value ? null : send,
        ),
        SizedBox(
          width: 48,
          child: _Tap(
            label: 'Close',
            height: 48,
            onPress: onClose,
            child: const Icon(Icons.close_rounded, size: 20),
          ),
        ),
      ],
    );
  }
}

/// The lamp-lit button of the season's pages.
class _LampButton extends StatelessWidget {
  const _LampButton({
    required this.label,
    required this.onPress,
    this.icon,
    this.height = 52,
    this.fill,
  });

  final String label;
  final VoidCallback? onPress;
  final IconData? icon;
  final double height;
  final Color? fill;

  @override
  Widget build(BuildContext context) => _Tap(
    label: label,
    height: height,
    fill: fill ?? const Color(0xFFF2B65C),
    hover: fill == null ? const Color(0xFFFFD08A) : const Color(0xFFD6DEE3),
    onPress: onPress,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        spacing: 9,
        children: [
          if (icon != null)
            Icon(icon, size: 20, color: const Color(0xFF1A1206)),
          Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              color: Color(0xFF1A1206),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Tap extends HookWidget {
  const _Tap({
    required this.label,
    required this.height,
    required this.onPress,
    required this.child,
    this.fill = const Color(0x14FFFFFF),
    this.hover = const Color(0x2BFFFFFF),
  });

  final String label;
  final double height;
  final VoidCallback? onPress;
  final Widget child;
  final Color fill;
  final Color hover;

  @override
  Widget build(BuildContext context) {
    final over = useState(false);
    return MouseRegion(
      cursor:
          onPress == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => over.value = true,
      onExit: (_) => over.value = false,
      child: DesktopKeyboardAction(
        label: label,
        focusRingRadius: 10,
        onPress: onPress,
        child: Container(
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: over.value && onPress != null ? hover : fill,
            borderRadius: BorderRadius.circular(10),
          ),
          child: IconTheme.merge(
            data: const IconThemeData(color: Colors.white),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _LeaderRow extends StatelessWidget {
  const _LeaderRow(Map this.row);
  const _LeaderRow.head() : row = null;
  _LeaderRow.open(int rank, String name) : row = {'rank': rank, 'open': name};
  final Map? row;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final r = row;
    final rank = r?['rank'] as int?;
    final mine = r?['mine'] == true;
    final top = rank != null && rank <= 5;
    final open = r?['open'] as String?;
    return Semantics(
      container: true,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: r == null ? 8 : 12),
        decoration: BoxDecoration(
          border:
              r == null || rank == 6
                  ? null
                  : Border(top: BorderSide(color: colors.divider)),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color:
                mine
                    ? colors.accent
                    : r == null || open != null
                    ? colors.secondary
                    : colors.foreground,
            fontSize: r == null ? 14 : 16,
            height: 1.45,
            fontWeight:
                mine || top && open == null ? FontWeight.w700 : FontWeight.w400,
          ),
          child: Row(
            children: [
              SizedBox(width: 52, child: Text(r == null ? 'Place' : '$rank')),
              Expanded(
                child: Text(
                  r == null
                      ? 'Player'
                      : open ?? '${r['handle']}${mine ? ' (you)' : ''}',
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 82,
                child: Text(
                  r == null
                      ? 'Prize'
                      : top
                      ? contestPrizes[rank - 1]
                      : '',
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  r == null
                      ? 'Friends'
                      : open != null
                      ? ''
                      : '${r['score']}',
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Brand glyphs on a 24-unit grid.
const _whatsApp =
    'M12.04 2c-5.46 0-9.91 4.45-9.91 9.91 0 1.75.46 3.45 1.32 4.95L2.05'
    ' 22l5.25-1.38a9.87 9.87 0 0 0 4.74 1.21c5.46 0 9.91-4.45 9.91-9.91'
    ' 0-2.65-1.03-5.14-2.9-7.01A9.82 9.82 0 0 0 12.04 2zm0 18.15a8.2 8.'
    '2 0 0 1-4.19-1.15l-.3-.18-3.12.82.83-3.04-.2-.31a8.18 8.18 0 0 1-1'
    '.26-4.38c0-4.54 3.7-8.24 8.24-8.24 2.2 0 4.27.86 5.82 2.42a8.18 8.'
    '18 0 0 1 2.41 5.83c.02 4.54-3.68 8.23-8.23 8.23zm4.52-6.16c-.25-.1'
    '2-1.47-.72-1.69-.81-.23-.08-.39-.12-.56.12-.17.25-.64.81-.78.97-.1'
    '4.17-.29.19-.54.06-.25-.12-1.05-.39-1.99-1.23-.74-.66-1.23-1.47-1.'
    '38-1.72-.14-.25-.02-.38.11-.51.11-.11.25-.29.37-.43s.17-.25.25-.41'
    'c.08-.17.04-.31-.02-.43s-.56-1.34-.76-1.84c-.2-.48-.41-.42-.56-.43'
    'h-.48c-.17 0-.43.06-.66.31-.22.25-.86.85-.86 2.07 0 1.22.89 2.4 1.'
    '01 2.56.12.17 1.75 2.67 4.23 3.74.59.26 1.05.41 1.41.52.59.19 1.13'
    '.16 1.56.1.48-.07 1.47-.6 1.67-1.18.21-.58.21-1.07.14-1.18s-.22-.1'
    '6-.47-.28z';
const _telegram =
    'M9.78 18.65l.28-4.23 7.68-6.92c.34-.31-.07-.46-.52-.19L7.74 13.3 3'
    '.64 12c-.88-.25-.89-.86.2-1.3l15.97-6.16c.73-.33 1.43.18 1.15 1.3l'
    '-2.72 12.81c-.19.91-.74 1.13-1.5.71L12.6 16.3l-1.99 1.93c-.23.23-.'
    '42.42-.83.42z';
const _x =
    'M18.24 2.25h3.31l-7.23 8.26 8.5 11.24h-6.65l-5.21-6.82-5.97 6.82H1'
    '.68l7.73-8.84L1.25 2.25h6.83l4.71 6.23zm-1.16 17.52h1.83L7.08 4.13'
    'H5.12z';
