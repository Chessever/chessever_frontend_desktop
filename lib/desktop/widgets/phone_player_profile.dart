part of 'player_profile_view.dart';

/// Keep the player and ratings in view when following a direct link to any
/// section. The same cards still filter games and select the history series.
class _PhonePlayerHeader extends ConsumerWidget {
  const _PhonePlayerHeader(this.profile);

  final _Header profile;

  Future<void> _showActions(BuildContext anchor) async {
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
      ],
    );
    if (anchor.mounted) action?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history =
        profile.hasFideId &&
                (profile.memorialSourceIdentity ?? '').trim().isEmpty
            ? ref.watch(fideRatingHistoryProvider(profile.fideId!))
            : null;
    final back = PhoneWebActions.maybeOf(context)?.onBack;
    final title = profile.title?.trim() ?? '';
    final federation = profile.federation?.trim() ?? '';
    final birthday = profile.birthday?.trim() ?? '';
    final busy = profile.isBuildingProfile || profile.isBuildingTree;
    final name = _Header._formatDisplayName(profile.name);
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
                              color: kPrimaryColor,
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
                              color: kWhiteColor,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            PhoneEventButton(
              label:
                  profile.isFavorite
                      ? 'Remove favorite player'
                      : 'Favorite this player',
              icon: Icon(
                profile.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: profile.isFavorite ? kRedColor : kWhiteColor,
              ),
              onPress: profile.onToggleFavorite,
            ),
            if (busy)
              const SizedBox.square(
                dimension: 44,
                child: Center(child: DesktopSpinner(strokeWidth: 2)),
              )
            else if (profile.hasFideId || profile.hasBuildTree)
              Builder(
                builder:
                    (anchor) => PhoneEventButton(
                      label: 'Player actions',
                      icon: const Icon(Icons.more_horiz_rounded),
                      onPress: () => _showActions(anchor),
                    ),
              ),
          ],
        ),
        if (profile.hasFideId ||
            birthday.isNotEmpty ||
            profile.accounts.isNotEmpty)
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
                if (birthday.isNotEmpty) _HeaderMeta(label: 'Born $birthday'),
                if (profile.accounts.isNotEmpty)
                  PlayerLinksButton(name: name, accounts: profile.accounts),
              ],
            ),
          ),
      ],
    );
    return FTheme(
      data: FThemes.zinc.dark,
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
                    selected: profile.currentTimeControl,
                    onSelect: profile.onSelectTimeControl,
                  ),
                ),
              ],
            ),
          );
          if (sideBySide) {
            return Row(
              children: [Expanded(child: identity), Expanded(child: ratings)],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [identity, ratings],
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
                    : kBlack2Color,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: card.selected ? card.accent : kDividerColor,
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
                        style: const TextStyle(
                          fontSize: 11,
                          color: kWhiteColor70,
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
                      color: card.selected ? card.accent : kWhiteColor,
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
