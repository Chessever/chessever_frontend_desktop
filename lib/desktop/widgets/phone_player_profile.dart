part of 'player_profile_view.dart';

/// Prepare owns the selected source and swipes. It mounts the public
/// player's pages only when the reader is viewing the ChessEver database.
class PhonePrepProfileContent {
  const PhonePrepProfileContent({
    required this.builder,
    required this.section,
    required this.onEvents,
    required this.onBack,
    required this.onOptions,
    required this.accountOnly,
    this.compactHeader = false,
    this.localRatings,
  });

  final Widget Function(
    Widget header,
    Widget overview,
    Widget games,
    Widget events,
    int? totalGames,
  )
  builder;
  final PlayerProfileSection section;
  final VoidCallback onEvents;
  final VoidCallback? onBack;
  final VoidCallback onOptions;
  final bool accountOnly;
  final bool compactHeader;

  /// Downloaded games have their own filters. Never change the public
  /// player's search when the reader taps a rating for a local account.
  final ({
    GameTimeControlFilter selected,
    ValueChanged<GameTimeControlFilter> onSelect,
  })?
  localRatings;
}

/// Keep the player and ratings in view when following a direct link to any
/// section. The same cards still filter games and select the history series.
class _PhonePlayerHeader extends ConsumerWidget {
  const _PhonePlayerHeader(_Header profile, {this.prep})
    : _profile = profile,
      _account = null;

  const _PhonePlayerHeader.account(
    PlayerProfileArgs account,
    PhonePrepProfileContent this.prep,
  ) : _profile = null,
      _account = account;

  final _Header? _profile;
  final PlayerProfileArgs? _account;
  final PhonePrepProfileContent? prep;

  Future<void> _showActions(BuildContext anchor, _Header profile) async {
    final box = anchor.findRenderObject() as RenderBox;
    final action = await showDesktopContextMenu<VoidCallback>(
      context: anchor,
      position: box.localToGlobal(Offset(0, box.size.height)),
      width: 190,
      entries: [
        if (profile.hasFideId)
          DesktopContextMenuItem(
            value: profile.onOpenPlayerWorkspace!,
            icon: Icons.person_search_outlined,
            label: 'Prepare',
          ),
        if (profile.hasBuildTree)
          DesktopContextMenuItem(
            value: profile.onBuildTree,
            icon: Icons.account_tree_outlined,
            label: 'Build Tree',
          ),
        DesktopContextMenuItem(
          value:
              () => profile.onShare(
                box.localToGlobal(Offset(0, box.size.height)),
              ),
          icon: Icons.ios_share_rounded,
          label: 'Share',
        ),
      ],
    );
    if (anchor.mounted) action?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = _profile;
    final prep = this.prep;
    final compact = prep?.compactHeader ?? false;
    final history =
        !compact &&
                profile != null &&
                profile.hasFideId &&
                (profile.memorialSourceIdentity ?? '').trim().isEmpty
            ? ref.watch(fideRatingHistoryProvider(profile.fideId!))
            : null;
    final back =
        prep == null ? PhoneWebActions.maybeOf(context)?.onBack : prep.onBack;
    final title = (profile?.title ?? _account?.title)?.trim() ?? '';
    final federation =
        (profile?.federation ?? _account?.federation)?.trim() ?? '';
    final birthday = profile?.birthday?.trim() ?? '';
    final lifespan = profile?.lifespan;
    final name =
        _account?.playerName ?? _Header._formatDisplayName(profile!.name);
    final identity = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (back != null)
              PhoneEventButton(
                label: 'Back',
                icon: const Icon(FIcons.chevronLeft, size: 26),
                onPress: back,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 208;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (federation.isNotEmpty && federation != '?') ...[
                          Padding(
                            padding: EdgeInsets.only(top: narrow ? 3 : 4),
                            child: Semantics(
                              label: federation.toUpperCase(),
                              excludeSemantics: true,
                              child: FederationFlag(
                                federation: federation,
                                width: narrow ? 18 : 20,
                                height: narrow ? 13 : 15,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (title.isNotEmpty) ...[
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: narrow ? 13 : 14,
                              height: 1.5,
                              fontWeight: FontWeight.w800,
                              color: context.chessColors.accent,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            name,
                            style: TextStyle(
                              fontSize: narrow ? 16 : 18,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.25,
                              color: context.chessColors.foreground,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            if (profile != null)
              PhoneEventButton(
                label:
                    profile.isFavorite
                        ? 'Remove favorite player'
                        : 'Favorite this player',
                icon: Icon(
                  profile.isFavorite ? Icons.favorite : Icons.favorite_border,
                  color:
                      profile.isFavorite
                          ? context.chessColors.error
                          : context.chessColors.foreground,
                ),
                onPress: profile.onToggleFavorite,
              ),
            if (prep != null)
              PhoneEventButton(
                label: 'Profile options',
                icon: const Icon(Icons.more_horiz_rounded),
                onPress: prep.onOptions,
              )
            else if (profile != null &&
                (profile.isBuildingProfile || profile.isBuildingTree))
              const SizedBox.square(
                dimension: 44,
                child: Center(child: DesktopSpinner(strokeWidth: 2)),
              )
            else if (profile != null &&
                (profile.hasFideId || profile.hasBuildTree))
              Builder(
                builder:
                    (anchor) => PhoneEventButton(
                      label: 'Player actions',
                      icon: const Icon(Icons.more_horiz_rounded),
                      onPress: () => _showActions(anchor, profile),
                    ),
              ),
          ],
        ),
        if (!compact &&
            profile != null &&
            (profile.hasFideId ||
                birthday.isNotEmpty ||
                lifespan != null ||
                profile.accounts.isNotEmpty))
          Padding(
            padding: EdgeInsets.only(
              left: back == null ? 8 : 48,
              right: 4,
              bottom: 4,
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (profile.hasFideId)
                  _HeaderMeta(label: 'FIDE ID ${profile.fideId}'),
                if (lifespan != null)
                  _HeaderMeta(label: lifespan)
                else if (birthday.isNotEmpty)
                  _HeaderMeta(label: 'Born $birthday'),
                if (profile.accounts.isNotEmpty)
                  PlayerLinksButton(name: name, accounts: profile.accounts),
              ],
            ),
          ),
      ],
    );
    if (compact || profile == null) {
      return FTheme(data: context.chessColors.forui, child: identity);
    }
    return FTheme(
      data: context.chessColors.forui,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sideBySide = constraints.maxWidth >= 560;
          final ratings = Padding(
            padding: EdgeInsets.fromLTRB(12, 4, 12, sideBySide ? 4 : 8),
            child: Row(
              children: [
                _ProfileAvatar(
                  fideId: profile.fideId,
                  name: profile.name,
                  memorialSourceIdentity: profile.memorialSourceIdentity,
                  size: sideBySide && constraints.maxWidth < 640 ? 48 : 66,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _RatingOverviewRow(
                    ratings: profile.ratings,
                    history: history?.valueOrNull,
                    historyLoading: history?.isLoading ?? false,
                    selected:
                        prep?.localRatings?.selected ??
                        profile.currentTimeControl,
                    onSelect:
                        prep?.localRatings?.onSelect ??
                        profile.onSelectTimeControl,
                  ),
                ),
              ],
            ),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sideBySide)
                Row(
                  children: [
                    Expanded(child: identity),
                    Expanded(child: ratings),
                  ],
                )
              else ...[
                identity,
                ratings,
              ],
              if ((profile.fideId ?? 0) > 0 &&
                  (profile.memorialSourceIdentity == null ||
                      profile.memorialSourceIdentity == '${profile.fideId}') &&
                  prep?.accountOnly != true)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _ProfilePhotoCredit(profile.fideId!),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PhoneRatingCard extends StatelessWidget {
  const _PhoneRatingCard(this.card);

  final _OverviewRatingCard card;

  @override
  Widget build(BuildContext context) {
    final value = (card.value ?? 0) > 0 ? '${card.value}' : '–';
    return Semantics(
      button: true,
      selected: card.selected,
      hint:
          card.selected ? 'Clear game filter' : 'Filter games by ${card.label}',
      child: FTappable.static(
        onPress: card.onTap,
        child: Container(
          height: 66,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color:
                card.selected
                    ? card.accent.withValues(alpha: 0.12)
                    : context.chessColors.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: card.selected ? card.accent : context.chessColors.divider,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 17,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TempoIcon(category: card.label, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        card.label,
                        style: TextStyle(
                          fontSize: 11,
                          color: context.chessColors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 25,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: TextStyle(
                      color:
                          card.selected
                              ? card.accent
                              : context.chessColors.foreground,
                      fontSize: 19,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
