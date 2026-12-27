import 'dart:math' as math;

import 'package:chessground/chessground.dart' show PieceSet;
import 'package:dartchess/dartchess.dart' show PieceKind;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/desktop_play_access.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/panes/play_active_game.dart';
import 'package:chessever/desktop/panes/play_events_pane.dart';
import 'package:chessever/desktop/panes/play_profile_pane.dart';
import 'package:chessever/desktop/panes/play_tournaments_pane.dart';
import 'package:chessever/desktop/services/play/play_achievements.dart';
import 'package:chessever/desktop/setup/account_visitor_pages.dart';
import 'package:chessever/desktop/services/play/bot_identity.dart';
import 'package:chessever/desktop/services/play/engine_installer.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/services/play/play_strength.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/state/play_setup.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/play_achievement_badge.dart';
import 'package:chessever/desktop/widgets/play_forui_styles.dart';
import 'package:chessever/desktop/widgets/play_setup_layout.dart';
import 'package:chessever/desktop/widgets/play_strength_control.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/web/web_analytics.dart';

/// Which face of the Play pane is showing — single-game flow vs the
/// engine-tournament browser.
enum PlayPaneTab { single, tournaments, events, profile }

final playPaneTabProvider = StateProvider<PlayPaneTab>(
  (ref) => PlayPaneTab.single,
);

final playPaneTabByTabIdProvider = StateProvider.family<PlayPaneTab, String>(
  (ref, _) => PlayPaneTab.single,
);

/// Entry point for play-vs-bot sessions and the local engine tournament
/// browser.
///
/// Each Play tab owns its own session. While no game is in progress for this
/// tab, the pane shows the setup form. Pressing `Start Game` stores a
/// [PlaySessionArgs] under the tab's id in
/// [playSessionArgsByTabIdProvider], which mounts [PlayActiveGameView] for
/// that tab while leaving other Play tabs untouched. Closing the tab clears
/// the entry and auto-disposes the engine subprocess.
class PlayPane extends ConsumerWidget {
  const PlayPane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Browsing and configuring Play is free. Each start action admits the
    // session before launching an engine; expiry never unmounts a live game.
    ref.listen<List<PlayAchievementId>>(
      playAchievementsProvider.select((state) => state.lastEarned),
      (previous, next) {
        if (next.isEmpty || identical(previous, next)) return;
        _showBadgeClaimOverlay(context, ref, next, tabId: tabId);
      },
    );
    final sessionArgs = ref.watch(
      playSessionArgsByTabIdProvider.select((m) => m[tabId]),
    );
    final sessionActive = sessionArgs != null;
    final showTournamentArena = sessionArgs?.tournamentContext != null;
    final tab = ref.watch(playPaneTabByTabIdProvider(tabId));
    Widget content =
        sessionActive
            ? (showTournamentArena
                ? PlayTournamentsPane(tabId: tabId)
                : PlayActiveGameView(tabId: tabId))
            : switch (tab) {
              PlayPaneTab.single => _PlaySetupScreen(tabId: tabId),
              PlayPaneTab.tournaments => PlayTournamentsPane(tabId: tabId),
              PlayPaneTab.events => const PlayEventsPane(),
              PlayPaneTab.profile => WebAccountSignInPane(
                action: 'open your profile',
                gate: VisitorGateAction.openProfile,
                preview: const ProfileVisitorPage(),
                child: PlayProfilePane(playTabId: tabId),
              ),
            };
    if (sessionActive) {
      return ColoredBox(
        color: context.chessColors.background,
        child: PlaySessionLifecycleListener(tabId: tabId, child: content),
      );
    }
    Widget faces(BuildContext context) => _PlayTopTabs(
      selected: tab,
      onChanged:
          (value) =>
              ref.read(playPaneTabByTabIdProvider(tabId).notifier).state =
                  value,
    );
    // One title row on the page grid for every face: the face's purpose is
    // its subtitle and the faces are its segmented control, so switching
    // faces moves nothing and the title, tabs and content share both edges.
    return ColoredBox(
      color: context.chessColors.background,
      child: LayoutBuilder(
        builder: (context, bounds) {
          // The faces take the toolbar row every page has; a narrow pane wraps
          // them under the title.
          final row =
              !isCompactWebLayout(context) &&
              bounds.maxWidth >= PageGrid.stackTabsBelow;
          return PageScaffold(
            title: 'Play',
            // Folds into the bar while a face scrolls (a short or narrow pane);
            // the Profile face folds its own header instead.
            collapsible: true,
            foldEnabled: tab != PlayPaneTab.profile,
            resetKey: tab,
            subtitle:
                isCompactWebLayout(context)
                    ? null
                    : switch (tab) {
                      PlayPaneTab.single => 'Set up a game against a bot.',
                      PlayPaneTab.tournaments =>
                        'Run a local event against bots, with or without you.',
                      PlayPaneTab.events =>
                        'The events you have run and their results.',
                      PlayPaneTab.profile => 'Your ratings, games and badges.',
                    },
            tabs: row ? null : faces,
            controls: [if (row) Builder(builder: faces)],
            collapsedNavigation: faces,
            // Each face pads its own scroll views with the page inset.
            padBody: false,
            body: content,
          );
        },
      ),
    );
  }
}

class _PlayTopTabs extends StatelessWidget {
  const _PlayTopTabs({required this.selected, required this.onChanged});

  final PlayPaneTab selected;
  final ValueChanged<PlayPaneTab> onChanged;

  @override
  Widget build(BuildContext context) {
    const tabs = [
      DesktopSegmentedTab(
        value: PlayPaneTab.single,
        label: 'Single game',
        icon: Icons.sports_esports_outlined,
      ),
      DesktopSegmentedTab(
        value: PlayPaneTab.tournaments,
        label: 'Tournaments',
        icon: Icons.emoji_events_outlined,
      ),
      DesktopSegmentedTab(
        value: PlayPaneTab.events,
        label: 'Events',
        icon: Icons.event_available_outlined,
      ),
      DesktopSegmentedTab(
        value: PlayPaneTab.profile,
        label: 'Profile',
        icon: Icons.military_tech_outlined,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (isCompactWebLayout(context) && constraints.maxWidth < 590) {
          // Give the longer titles more of the row without orphaning a tab.
          return DesktopSegmentFrame(
            height: 46,
            child: Row(
              children: [
                for (final tab in tabs)
                  Expanded(
                    flex: tab.label.length + 4,
                    child: FButton.raw(
                      style: desktopSegmentButtonStyle(
                        context,
                        selected: tab.value == selected,
                      ),
                      selected: tab.value == selected,
                      onPress: () => onChanged(tab.value),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            tab.label,
                            style: TextStyle(
                              color:
                                  tab.value == selected
                                      ? context.chessColors.foreground
                                      : context.chessColors.secondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
        final compact = constraints.maxWidth < 590;
        return DesktopSegmentedTabs<PlayPaneTab>(
          selected: selected,
          onChanged: onChanged,
          tabs: tabs,
          wrap: compact,
          height: compact ? 44 : 38,
        );
      },
    );
  }
}

void _showBadgeClaimOverlay(
  BuildContext context,
  WidgetRef ref,
  List<PlayAchievementId> earned, {
  required String tabId,
}) {
  // A badge earned by a game in a hidden Play tab still gets its overlay,
  // but it must not boom a takeover sound over the Events feed.
  final settings = ref.read(boardSettingsProviderNew).valueOrNull;
  if (shouldPlayTabSound(
    tabId: tabId,
    activeTabId: ref.read(desktopTabsProvider).activeId,
    globallyEnabled: settings?.soundEnabled ?? true,
  )) {
    AudioPlayerService.instance.playSound(SfxType.takeover);
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  late OverlayEntry entry;
  var removed = false;

  Future<void> claim() async {
    if (removed) return;
    removed = true;
    await ref.read(playAchievementsProvider.notifier).claimAchievements(earned);
    ref.invalidate(playUserProfileProvider);
    entry.remove();
  }

  entry = OverlayEntry(
    builder:
        (context) => Positioned.fill(
          child: _AchievementClaimOverlay(earned: earned, onClaim: claim),
        ),
  );
  overlay.insert(entry);
}

class _AchievementClaimOverlay extends StatefulWidget {
  const _AchievementClaimOverlay({required this.earned, required this.onClaim});

  final List<PlayAchievementId> earned;
  final Future<void> Function() onClaim;

  @override
  State<_AchievementClaimOverlay> createState() =>
      _AchievementClaimOverlayState();
}

class _AchievementClaimOverlayState extends State<_AchievementClaimOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _entry = AnimationController.unbounded(
    vsync: this,
  )..animateWith(
    SpringSimulation(
      SpringDescription.withDampingRatio(mass: 1, stiffness: 240, ratio: 0.68),
      0,
      1,
      0,
    ),
  );
  // The burst plays three loops and then rests (its pose at the end of a loop
  // is its pose at the start). Looping until the badge is claimed asked for
  // a full-window frame at the display's refresh rate while the overlay
  // waited for a click.
  late final AnimationController _effects = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat(count: 3);
  bool _claiming = false;

  @override
  void dispose() {
    _entry.dispose();
    _effects.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final definitions = widget.earned
        .map(achievementDefinition)
        .toList(growable: false);
    final primary = definitions.isEmpty ? null : definitions.last;
    if (primary == null) return const SizedBox.shrink();

    // The burst only repaints its own layer; the card listens to the entry
    // spring alone and sits behind a RepaintBoundary, so the 1.8 s effect
    // loop never rebuilds or re-rasterizes the card's text.
    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _claim,
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_entry, _effects]),
                  builder: (context, _) {
                    final t = _entry.value.clamp(0.0, 1.0);
                    return Opacity(
                      opacity: t,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: kBlackColor.withValues(alpha: 0.78),
                        ),
                        child: CustomPaint(
                          painter: _ClaimBurstPainter(
                            accent: primary.color,
                            progress: t,
                            pulse: _effects.value,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Center(
              child: AnimatedBuilder(
                animation: _entry,
                builder: (context, child) {
                  final t = _entry.value.clamp(0.0, 1.0);
                  final scale = 0.86 + t * 0.14;
                  return Opacity(
                    opacity: t,
                    child: MotionTranslate(
                      offset: Offset(0, (1 - t) * 34),
                      // Filtered only while scaling; at rest the card paints
                      // as crisp vectors with no image-filter layer.
                      child: Transform.scale(
                        scale: scale,
                        filterQuality: scale == 1 ? null : FilterQuality.medium,
                        child: child,
                      ),
                    ),
                  );
                },
                child: RepaintBoundary(
                  child: _ClaimCard(
                    definitions: definitions,
                    claiming: _claiming,
                    onClaim: _claim,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _claim() async {
    if (_claiming) return;
    setState(() => _claiming = true);
    await widget.onClaim();
  }
}

class _ClaimCard extends StatelessWidget {
  const _ClaimCard({
    required this.definitions,
    required this.claiming,
    required this.onClaim,
  });

  final List<PlayAchievementDefinition> definitions;
  final bool claiming;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final primary = definitions.last;
    final extras = definitions.take(definitions.length - 1).toList();
    return FTheme(
      data: context.chessColors.forui,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: primary.color.withValues(alpha: 0.70)),
            color: context.chessColors.panel,
            boxShadow: [
              BoxShadow(
                color: primary.color.withValues(alpha: 0.20),
                blurRadius: 54,
                spreadRadius: 4,
              ),
              BoxShadow(
                color: kBlackColor.withValues(alpha: 0.52),
                blurRadius: 40,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Badge earned',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.hint,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < extras.take(4).length; i++)
                      Positioned(
                        left: -118 + i * 42,
                        top: i.isEven ? 14 : 40,
                        child: Opacity(
                          opacity: 0.72,
                          child: Transform.rotate(
                            angle: (i - 1.5) * 0.12,
                            child: PlayAchievementBadgeArt(
                              definition: extras[i],
                              unlocked: true,
                              size: 70,
                            ),
                          ),
                        ),
                      ),
                    Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: primary.color.withValues(alpha: 0.10),
                        border: Border.all(
                          color: primary.color.withValues(alpha: 0.36),
                        ),
                      ),
                    ),
                    PlayAchievementBadgeArt(
                      definition: primary,
                      unlocked: true,
                      size: 126,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                primary.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                definitions.length == 1
                    ? primary.description
                    : '${definitions.length} badges are ready for your cabinet.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              if (extras.isNotEmpty) ...[
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final definition in definitions)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: definition.color.withValues(alpha: 0.12),
                          border: Border.all(
                            color: definition.color.withValues(alpha: 0.42),
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          definition.title,
                          style: TextStyle(
                            color: definition.color,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              Align(
                alignment: Alignment.center,
                child: FButton(
                  style: playPrimaryActionButtonStyle(context),
                  prefix: const Icon(Icons.inventory_2_outlined),
                  onPress: claiming ? null : onClaim,
                  child: Text(
                    claiming
                        ? 'Claiming...'
                        : definitions.length == 1
                        ? 'Claim to cabinet'
                        : 'Claim all to cabinet',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Tap anywhere to claim',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.chessColors.hint, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClaimBurstPainter extends CustomPainter {
  const _ClaimBurstPainter({
    required this.accent,
    required this.progress,
    required this.pulse,
  });

  final Color accent;
  final double progress;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * (0.18 + progress * 0.34);
    final rayPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = accent.withValues(alpha: 0.12 * progress);
    for (var i = 0; i < 32; i++) {
      final angle = (i / 32) * math.pi * 2 + pulse * math.pi * 0.25;
      final start = center + Offset(math.cos(angle), math.sin(angle)) * 82;
      final end =
          center +
          Offset(math.cos(angle), math.sin(angle)) *
              (radius + (i.isEven ? 36 : 12));
      canvas.drawLine(start, end, rayPaint);
    }

    final boardPaint =
        Paint()..color = kWhiteColor.withValues(alpha: 0.025 * progress);
    const square = 58.0;
    for (var y = -square; y < size.height + square; y += square) {
      for (var x = -square; x < size.width + square; x += square) {
        final file = (x / square).floor();
        final rank = (y / square).floor();
        if ((file + rank).isEven) {
          canvas.drawRect(Rect.fromLTWH(x, y, square, square), boardPaint);
        }
      }
    }

    final sparkPaint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < 46; i++) {
      final seed = i * 41.0;
      final angle = (seed % 360) * math.pi / 180 + pulse * math.pi * 2;
      final distance = radius * (0.42 + ((i * 17) % 100) / 120);
      final shimmer = (math.sin((pulse * math.pi * 2) + i) + 1) / 2;
      sparkPaint.color = Color.lerp(
        accent,
        kWhiteColor,
        shimmer,
      )!.withValues(alpha: (0.18 + shimmer * 0.34) * progress);
      final point =
          center + Offset(math.cos(angle), math.sin(angle)) * distance;
      canvas.drawCircle(point, 1.4 + shimmer * 2.2, sparkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ClaimBurstPainter oldDelegate) {
    return oldDelegate.accent != accent ||
        oldDelegate.progress != progress ||
        oldDelegate.pulse != pulse;
  }
}

/// Setup form: time control, engine, engine-specific strength mode, color.
class _PlaySetupScreen extends ConsumerWidget {
  const _PlaySetupScreen({required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(playSetupProvider);
    final notifier = ref.read(playSetupProvider.notifier);
    final hasPreset = config.category != TimeControlCategory.custom;
    return FTheme(
      data: context.chessColors.forui,
      child: PlaySetupPage(
        // Each column still fits three color choices or a bot row at 338px.
        stackBelow: 700,
        left: [
          PlaySetupCard(
            title: 'Time control',
            trailing:
                hasPreset
                    ? Text(
                      '${config.baseSeconds ~/ 60} min'
                      '${config.incrementSeconds == 0 ? ' per side' : ' + ${config.incrementSeconds}s per move'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                      ),
                    )
                    : null,
            child: _TimeControlSection(config: config, notifier: notifier),
          ),
          PlaySetupCard(
            title: 'Color',
            child: _ColorSection(config: config, notifier: notifier),
          ),
        ],
        right: [
          PlaySetupCard(
            title: 'Bot',
            child: _EngineSection(config: config, notifier: notifier),
          ),
        ],
        startBar: _StartBar(config: config, tabId: tabId),
      ),
    );
  }
}

class _TimeControlSection extends StatelessWidget {
  const _TimeControlSection({required this.config, required this.notifier});

  final PlayConfig config;
  final PlaySetupNotifier notifier;

  void _select(TimeControlCategory category) {
    if (category == config.category) return;
    if (category == TimeControlCategory.custom) {
      notifier.setCustomTime(
        baseSeconds: config.baseSeconds,
        incrementSeconds: config.incrementSeconds,
      );
    } else {
      notifier.applyPreset(kTimeControlPresets[category]!.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    final presets = kTimeControlPresets[config.category];
    final phone = isCompactWebLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final category in TimeControlCategory.values)
              Expanded(
                child: _ClockTab(
                  category: category,
                  selected: config.category == category,
                  onTap: () => _select(category),
                ),
              ),
          ],
        ),
        SizedBox(height: phone ? 8 : 14),
        if (presets == null)
          _CustomTimeEditor(config: config, notifier: notifier)
        else
          Row(
            spacing: 8,
            children: [
              for (final preset in presets)
                Expanded(
                  child: _PresetChip(
                    preset: preset,
                    selected:
                        config.baseSeconds == preset.baseSeconds &&
                        config.incrementSeconds == preset.incrementSeconds,
                    onTap: () => notifier.applyPreset(preset),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _ClockTab extends StatelessWidget {
  const _ClockTab({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final TimeControlCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = switch (category) {
      TimeControlCategory.bullet => FIcons.rocket,
      TimeControlCategory.blitz => FIcons.zap,
      TimeControlCategory.rapid => FIcons.timer,
      TimeControlCategory.classical => FIcons.hourglass,
      TimeControlCategory.custom => FIcons.slidersHorizontal,
    };
    final color =
        selected ? context.chessColors.accent : context.chessColors.secondary;
    return FButton.raw(
      selected: selected,
      onPress: onTap,
      style: FButtonStyle.ghost(),
      child: Container(
        padding:
            isCompactWebLayout(context)
                ? const EdgeInsets.fromLTRB(1, 3, 1, 5)
                : const EdgeInsets.fromLTRB(1, 6, 1, 9),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 2,
              color:
                  selected
                      ? context.chessColors.accent
                      : context.chessColors.divider,
            ),
          ),
        ),
        child: Column(
          spacing: 5,
          children: [
            Icon(icon, size: 18, color: color),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                category.displayName,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final TimeControlPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FButton.raw(
      style: _choiceStyle(context, selected),
      selected: selected,
      onPress: onTap,
      child: SizedBox(
        height: isCompactWebLayout(context) ? 44 : 48,
        child: Center(
          child: Text(
            preset.shorthand,
            style: TextStyle(
              color:
                  selected
                      ? context.chessColors.accent
                      : context.chessColors.foreground,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomTimeEditor extends StatelessWidget {
  const _CustomTimeEditor({required this.config, required this.notifier});

  final PlayConfig config;
  final PlaySetupNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final h = config.baseSeconds ~/ 3600;
    final m = (config.baseSeconds % 3600) ~/ 60;
    final s = config.baseSeconds % 60;
    final fields = <Widget>[
      _NumberField(
        label: 'Hours',
        value: h,
        min: 0,
        max: 6,
        onChanged:
            (v) => notifier.setCustomTime(
              baseSeconds: v * 3600 + m * 60 + s,
              incrementSeconds: config.incrementSeconds,
            ),
      ),
      _NumberField(
        label: 'Minutes',
        value: m,
        min: 0,
        max: 59,
        onChanged:
            (v) => notifier.setCustomTime(
              baseSeconds: h * 3600 + v * 60 + s,
              incrementSeconds: config.incrementSeconds,
            ),
      ),
      _NumberField(
        label: 'Seconds',
        value: s,
        min: 0,
        max: 59,
        onChanged:
            (v) => notifier.setCustomTime(
              baseSeconds: h * 3600 + m * 60 + v,
              incrementSeconds: config.incrementSeconds,
            ),
      ),
      _NumberField(
        label: 'Increment (s)',
        value: config.incrementSeconds,
        min: 0,
        max: 180,
        onChanged:
            (v) => notifier.setCustomTime(
              baseSeconds: config.baseSeconds,
              incrementSeconds: v,
            ),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 364 ? 2 : 4;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final field in fields)
              SizedBox(
                width: (constraints.maxWidth - 10 * (columns - 1)) / columns,
                child: field,
              ),
          ],
        );
      },
    );
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value.toString(),
  );

  @override
  void didUpdateWidget(covariant _NumberField old) {
    super.didUpdateWidget(old);
    final current = int.tryParse(_controller.text);
    if (current != widget.value) {
      _controller.text = widget.value.toString();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            color: context.chessColors.hint,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: context.chessColors.hover,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(color: context.chessColors.divider),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(color: context.chessColors.divider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(color: context.chessColors.accent),
            ),
          ),
          onChanged: (raw) {
            final n = int.tryParse(raw);
            if (n == null) return;
            widget.onChanged(n.clamp(widget.min, widget.max));
          },
        ),
      ],
    );
  }
}

class _EngineSection extends StatelessWidget {
  const _EngineSection({required this.config, required this.notifier});

  final PlayConfig config;
  final PlaySetupNotifier notifier;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Keep the two browser engines together, in a stable order as
        // installation state changes on desktop.
        for (final engine in const [
          BotEngineKind.stockfish,
          BotEngineKind.maia,
          BotEngineKind.leela,
        ]) ...[
          _EngineRow(
            engine: engine,
            selected: config.engine == engine,
            onTap: () => notifier.setEngine(engine),
          ),
          if (engine != BotEngineKind.leela) const SizedBox(height: 8),
        ],
        SizedBox(height: isCompactWebLayout(context) ? 12 : 20),
        PlayStrengthControl(
          engine: config.engine,
          value: config.elo,
          onChanged: notifier.setElo,
        ),
      ],
    );
  }
}

class _EngineRow extends ConsumerWidget {
  const _EngineRow({
    required this.engine,
    required this.selected,
    required this.onTap,
  });

  final BotEngineKind engine;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = isCompactWebLayout(context);
    final install = ref.watch(engineInstallProvider(engine));
    final unavailable = install.status == EngineInstallStatus.unsupported;
    final ready = engineReady(install);
    final (icon, accent, description) = switch (engine) {
      BotEngineKind.stockfish => (
        FIcons.cpu,
        context.chessColors.active,
        'Precise play at your chosen Elo',
      ),
      BotEngineKind.maia => (
        FIcons.userRound,
        kWoodBoardMoveDark,
        'Human-like moves and mistakes',
      ),
      BotEngineKind.leela => (
        FIcons.brainCircuit,
        kLightPink,
        'Five distinct playing styles',
      ),
    };
    final tint = unavailable ? context.chessColors.hint : accent;
    final badge = _EngineInstallBadge(
      install: install,
      onInstall:
          () => ref.read(engineInstallProvider(engine).notifier).install(),
    );
    return FButton.raw(
      style: _choiceStyle(context, selected),
      selected: selected,
      onPress: unavailable ? null : onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: phone ? 8 : 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 340;
            final stackBadge = narrow && !ready && !unavailable;
            return Row(
              spacing: 12,
              children: [
                Container(
                  width: phone && narrow ? 28 : 36,
                  height: phone && narrow ? 28 : 36,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    icon,
                    color: tint,
                    size: phone && narrow ? 16 : 20,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        engine.displayName,
                        style: TextStyle(
                          color:
                              unavailable
                                  ? context.chessColors.secondary
                                  : context.chessColors.foreground,
                          fontSize: 14,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (!narrow)
                        Text(
                          description,
                          style: TextStyle(
                            color:
                                unavailable
                                    ? context.chessColors.hint
                                    : context.chessColors.secondary,
                            fontSize: 12,
                            height: 1.3,
                          ),
                        )
                      else if (stackBadge)
                        badge,
                    ],
                  ),
                ),
                if (!stackBadge) badge,
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    color: context.chessColors.accent,
                    size: 18,
                  )
                else if (!unavailable)
                  Icon(
                    Icons.circle_outlined,
                    color: context.chessColors.hint,
                    size: 18,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EngineInstallBadge extends StatelessWidget {
  const _EngineInstallBadge({required this.install, required this.onInstall});

  final EngineInstallState install;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final status = install.status;
    if (status == EngineInstallStatus.notInstalled ||
        status == EngineInstallStatus.failed) {
      final retry = status == EngineInstallStatus.failed;
      return FButton(
        style: playSecondaryActionButtonStyle(
          context,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        ),
        onPress: onInstall,
        mainAxisSize: MainAxisSize.min,
        prefix: Icon(retry ? FIcons.rotateCw : FIcons.download),
        child: Text(retry ? 'Try again' : 'Prepare'),
      );
    }
    final ready = status == EngineInstallStatus.installed;
    final unavailable = status == EngineInstallStatus.unsupported;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (ready)
          Icon(Icons.circle, size: 6, color: context.chessColors.positive),
        Text(
          unavailable ? 'Unavailable' : describeEngineState(install),
          style: TextStyle(
            color:
                unavailable
                    ? context.chessColors.hint
                    : ready
                    ? context.chessColors.secondary
                    : context.chessColors.accent,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _ColorSection extends StatelessWidget {
  const _ColorSection({required this.config, required this.notifier});

  final PlayConfig config;
  final PlaySetupNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    return Row(
      spacing: 8,
      children: [
        for (final choice in const [
          PlayColorChoice.white,
          PlayColorChoice.random,
          PlayColorChoice.black,
        ])
          Expanded(
            child: FButton.raw(
              selected: config.color == choice,
              style: _choiceStyle(context, config.color == choice),
              onPress: () => notifier.setColor(choice),
              child: Padding(
                padding: const EdgeInsets.all(1.5),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: CustomPaint(
                    painter: const _ColorPattern(),
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: phone ? 6 : 9),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: phone ? 2 : 6,
                        children: [
                          _ColorPieces(choice: choice, size: phone ? 32 : 42),
                          Text(
                            choice.displayName,
                            style: TextStyle(
                              color:
                                  config.color == choice
                                      ? context.chessColors.accent
                                      : context.chessColors.foreground,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ColorPieces extends StatelessWidget {
  const _ColorPieces({required this.choice, required this.size});

  final PlayColorChoice choice;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget knight(PieceKind piece) => Image(
      image: PieceSet.cburnettAssets[piece]!,
      width: size,
      height: size,
      excludeFromSemantics: true,
    );
    final white = knight(PieceKind.whiteKnight);
    final black = Transform.flip(
      flipX: true,
      child: knight(PieceKind.blackKnight),
    );
    return switch (choice) {
      PlayColorChoice.white => white,
      PlayColorChoice.black => black,
      PlayColorChoice.random => SizedBox(
        width: size * 1.6,
        height: size,
        child: Stack(
          children: [
            Align(alignment: Alignment.centerRight, child: black),
            Align(alignment: Alignment.centerLeft, child: white),
          ],
        ),
      ),
    };
  }
}

/// The checker pattern fades out behind the label, keeping both knights
/// legible on the same dark surface.
class _ColorPattern extends CustomPainter {
  const _ColorPattern();

  @override
  void paint(Canvas canvas, Size size) {
    final tile = size.height / 4;
    final area = Rect.fromLTWH(0, 0, size.width, 3 * tile);
    final paint =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              kBoardLightDefault.withValues(alpha: 0.15),
              kBoardLightDefault.withValues(alpha: 0),
            ],
          ).createShader(area);
    canvas.drawRect(area, paint);
    for (var y = 0; y < 3; y++) {
      for (var x = y % 2; x * tile < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * tile, y * tile, tile, tile), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ColorPattern oldDelegate) => false;
}

class _StartBar extends ConsumerWidget {
  const _StartBar({required this.config, required this.tabId});

  final PlayConfig config;
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final install = ref.watch(engineInstallProvider(config.engine));
    final canStart = engineReady(install);
    final status = install.status;
    final message = switch (status) {
      EngineInstallStatus.unsupported => 'Choose an available bot to play.',
      EngineInstallStatus.downloading ||
      EngineInstallStatus.verifying => describeEngineState(install),
      EngineInstallStatus.failed =>
        'Could not prepare ${config.engine.displayName}. Try again above.',
      _ => 'Prepare ${config.engine.displayName} above to play.',
    };
    // Tell a browser visitor before the tap that starting a game is Premium.
    // Reads the same decision admitDesktopPlay does; who may play is
    // unchanged, and signed-in viewers and native builds see no marker.
    final premiumStart =
        ref.watch(webVisitorProvider) &&
        desktopPlayStartNeedsPremium(
          readDesktopAccess(ref.watch, desktopPlayAccessContext),
        );
    final opponent =
        config.engine == BotEngineKind.maia
            ? playStrengthLabel(config.engine, config.elo)
            : '${config.engine.displayName} ${playStrengthLabel(config.engine, config.elo)}';
    return PlaySetupStartBar(
      compactSummary:
          '${config.timeControlShorthand}   ·   $opponent   ·   ${config.color.displayName}',
      facts: [
        PlaySetupFact(
          value: config.timeControlShorthand,
          label: config.category.displayName,
          icon: FIcons.clock3,
        ),
        PlaySetupFact(
          value: config.engine.displayName,
          label:
              config.engine == BotEngineKind.maia
                  ? 'Level ${config.elo}'
                  : playStrengthStartSummary(config.engine, config.elo),
          icon: FIcons.bot,
        ),
        PlaySetupFact(
          value: config.color.displayName,
          label: 'Your color',
          icon:
              config.color == PlayColorChoice.random
                  ? FIcons.shuffle
                  : FIcons.userRound,
        ),
      ],
      detail:
          !canStart
              ? message
              : config.hasStartingPositionSeed
              ? 'Starts from the position you chose.'
              : premiumStart
              ? kPlayStartPremiumNote
              : null,
      primaryAction: FButton.raw(
        style: FButtonStyle.primary(
          (style) => style.copyWith(
            decoration: FWidgetStateMap({
              WidgetState.disabled: BoxDecoration(
                color: context.chessColors.hover,
                borderRadius: BorderRadius.circular(8),
              ),
              WidgetState.hovered | WidgetState.pressed: BoxDecoration(
                color: context.chessColors.active,
                borderRadius: BorderRadius.circular(8),
              ),
              WidgetState.any: BoxDecoration(
                color: context.chessColors.accent,
                borderRadius: BorderRadius.circular(8),
              ),
            }),
          ),
        ),
        onPress:
            canStart
                ? () => _startGame(ref, config, install.binaryPath!, tabId)
                : null,
        child: SizedBox(
          height: 46,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              Icon(
                Icons.play_arrow_rounded,
                color:
                    canStart
                        ? context.chessColors.background
                        : context.chessColors.hint,
                size: 22,
              ),
              Text(
                'Play now',
                style: TextStyle(
                  color:
                      canStart
                          ? context.chessColors.background
                          : context.chessColors.hint,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (premiumStart)
                PlayPremiumMark(
                  color:
                      canStart
                          ? context.chessColors.background
                          : context.chessColors.hint,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one-line note under the start bar when starting is Premium.
const String kPlayStartPremiumNote =
    'Playing bots is part of Premium. Setting up a game stays free.';

/// Whether [decision] for [desktopPlayAccessContext] would open the Premium
/// paywall on Play now.
bool desktopPlayStartNeedsPremium(DesktopAccessDecision decision) =>
    decision.outcome == DesktopAccess.premiumRequired ||
    decision.outcome == DesktopAccess.quotaExceeded;

/// A small "Premium" pill inside the Play now button.
class PlayPremiumMark extends StatelessWidget {
  const PlayPremiumMark({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 4),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        Icon(Icons.workspace_premium_rounded, size: 13, color: color),
        Text(
          'Premium',
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ],
    ),
  );
}

FBaseButtonStyle Function(FButtonStyle) _choiceStyle(
  BuildContext context,
  bool selected,
) {
  BoxDecoration decoration({bool hover = false}) => BoxDecoration(
    color:
        selected
            ? context.chessColors.accent.withValues(alpha: hover ? 0.18 : 0.11)
            : hover
            ? context.chessColors.divider
            : context.chessColors.hover,
    border: Border.all(
      color:
          selected
              ? context.chessColors.accent
              : hover
              ? context.chessColors.hint
              : context.chessColors.divider,
      width: selected ? 1.5 : 1,
    ),
    borderRadius: BorderRadius.circular(8),
  );
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.disabled: BoxDecoration(
          color: context.chessColors.panel,
          border: Border.all(color: context.chessColors.divider),
          borderRadius: BorderRadius.circular(8),
        ),
        WidgetState.hovered | WidgetState.pressed: decoration(hover: true),
        WidgetState.any: decoration(),
      }),
    ),
  );
}

void _startGame(
  WidgetRef ref,
  PlayConfig config,
  String binaryPath,
  String tabId,
) {
  if (!admitDesktopPlay(ref)) return;
  WebEvent.gameStart.track(WebPlacement.play);
  // Generate a fresh bot persona for this session — same seed produces the
  // same person if you replay, but each Start spawns a new one.
  final identity = BotIdentityGenerator().next(elo: config.elo);
  final args = PlaySessionArgs(
    config: config,
    engineBinaryPath: binaryPath,
    botIdentity: identity,
  );
  ref
      .read(playSessionArgsByTabIdProvider.notifier)
      .update((m) => <String, PlaySessionArgs>{...m, tabId: args});
  // Fresh game, fresh ink: a previous game's drawings must not bleed into
  // identical positions (the starting position above all).
  ref.read(boardAnnotationsProvider(tabId).notifier).clear();
  ref.read(playSetupProvider.notifier).clearStartingSeed();
}
