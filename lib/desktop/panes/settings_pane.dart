import 'package:chessever/desktop/panes/friend_rewards.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/panes/settings/settings_account_sections.dart';
import 'package:chessever/desktop/panes/settings/settings_board_sections.dart';
import 'package:chessever/desktop/panes/settings/settings_system_sections.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/keyboard_shortcuts_section.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/theme/app_theme.dart';

export 'package:chessever/desktop/panes/settings/settings_system_sections.dart'
    show SettingsImportantLinks;

/// The sections of the Settings page, in page order.
enum SettingsSectionId {
  referral('Referral', Icons.person_add_alt_1_outlined),
  appearance('Appearance', Icons.brightness_6_outlined),
  board('Board', Icons.grid_view_rounded),
  sound('Sound', Icons.volume_up_outlined),
  notation('Notation', Icons.format_list_numbered_rounded),
  analysis('Analysis', Icons.insights_outlined),
  pinned('Pinned games', Icons.push_pin_outlined),
  botvinnik('Botvinnik', Icons.forum_outlined),
  account('Account', Icons.person_outline_rounded),
  premium('Premium', Icons.workspace_premium_outlined),
  shortcuts('Shortcuts', Icons.keyboard_outlined),
  updates('Updates', Icons.system_update_alt_outlined),
  about('About', Icons.info_outline_rounded);

  const SettingsSectionId(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Panes at least this wide show the section index beside the page.
const double kSettingsIndexBreakpoint = 960;

/// Panes narrower than this use phone gutters.
const double kSettingsCompactBreakpoint = 700;

const double _kIndexWidth = 184;
const double _kContentMaxWidth = 760;

/// Every preference on one page: the board's look with a live preview, sound,
/// notation, analysis, pinned games, Botvinnik, the account, Premium, every
/// keyboard shortcut, updates and the app's links.
///
/// Each control calls the same notifier method the old pages called, so no
/// stored preference changes key, default or meaning. [initialSection]
/// opens the page at one section (the board ⋯ "Board settings" entry and the
/// `?section=board` link land on [SettingsSectionId.board]).
class SettingsPane extends HookConsumerWidget {
  const SettingsPane({super.key, this.initialSection});

  final SettingsSectionId? initialSection;

  static List<SettingsSectionId> visibleSections() => [
    for (final id in SettingsSectionId.values)
      if ((id != SettingsSectionId.botvinnik || settingsShowsBotvinnik) &&
          (id != SettingsSectionId.updates || settingsShowsUpdates))
        id,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final everySection = useMemoized(visibleSections);
    // Only accounts that have rewards see the section: anyone else would get
    // an entry with nothing behind it.
    final rewards = useRewardsAvailable(ref);
    final sections = [
      for (final id in everySection)
        if (rewards || id != SettingsSectionId.referral) id,
    ];
    final keys = useMemoized(
      () => {for (final id in everySection) id: GlobalKey(debugLabel: id.name)},
    );
    final viewportKey = useMemoized(GlobalKey.new);
    final controller = useDesktopScrollController(debugLabel: 'settings');
    final current = useState(
      sections.contains(initialSection) ? initialSection! : sections.first,
    );
    final scrolled = useState(false);
    final jumping = useRef(false);
    // Each jump gets a number; only the latest one ends the jump, so a
    // second click during an animation keeps the index on its target.
    final jumpGeneration = useRef(0);
    // Height of the band the floating jump control covers on narrow panes.
    final topBand = useRef(0.0);
    // The page opens with the sections that fill the window and adds one more
    // each frame, because building all of them at once made one long frame.
    final built = useState(
      initialSection == null || initialSection == sections.first
          ? 2
          : sections.length,
    );
    useEffect(() {
      if (built.value >= sections.length) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) built.value++;
      });
      return null;
    }, [built.value, sections.length]);
    final sectionNodes = useMemoized(
      () => {
        for (final id in everySection)
          id: FocusNode(debugLabel: 'settings-${id.name}', skipTraversal: true),
      },
    );
    useEffect(
      () => () {
        for (final node in sectionNodes.values) {
          node.dispose();
        }
      },
      const [],
    );

    double? topOf(SettingsSectionId id) {
      final box = keys[id]?.currentContext?.findRenderObject() as RenderBox?;
      final viewport =
          viewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || viewport == null || !box.attached) return null;
      return box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    }

    void spy() {
      if (!controller.hasClients) return;
      scrolled.value = controller.offset > 72;
      if (jumping.value) return;
      final position = controller.position;
      var next = sections.first;
      if (position.pixels >= position.maxScrollExtent - 4 &&
          position.maxScrollExtent > 0) {
        next = sections.last;
      } else {
        for (final id in sections) {
          final top = topOf(id);
          if (top != null && top <= 120) next = id;
        }
      }
      if (next != current.value) current.value = next;
    }

    Future<void> jumpTo(SettingsSectionId id, {bool animate = true}) async {
      if (built.value < sections.length) {
        built.value = sections.length;
        await WidgetsBinding.instance.endOfFrame;
        if (!context.mounted) return;
      }
      if (!controller.hasClients) return;
      final top = topOf(id);
      if (top == null) return;
      final position = controller.position;
      final target = (controller.offset + top - 16 - topBand.value).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      current.value = id;
      jumping.value = true;
      final generation = ++jumpGeneration.value;
      try {
        if (!animate || MediaQuery.disableAnimationsOf(context)) {
          controller.jumpTo(target);
        } else {
          await controller.animateTo(
            target,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
          );
        }
      } finally {
        if (generation == jumpGeneration.value) jumping.value = false;
      }
      if (!animate || generation != jumpGeneration.value) return;
      // Move keyboard focus to the section's first control, so Tab goes on
      // from there rather than from the index.
      final first =
          sectionNodes[id]?.traversalDescendants
              .where((node) => node.canRequestFocus && !node.skipTraversal)
              .firstOrNull;
      first?.requestFocus();
    }

    useEffect(() {
      controller.addListener(spy);
      return () => controller.removeListener(spy);
    }, [controller, rewards]);

    // The section arrives above the others once the server has answered. At
    // the top it simply opens the page; further down, what the reader is
    // looking at stays where it is.
    final hadRewards = useRef(rewards);
    useEffect(() {
      if (hadRewards.value == rewards) return null;
      hadRewards.value = rewards;
      if (!rewards) {
        if (current.value == SettingsSectionId.referral) {
          current.value = sections.first;
        }
        return null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !controller.hasClients) return;
        final added =
            keys[SettingsSectionId.referral]?.currentContext?.size?.height;
        if (controller.offset > 0 && added != null) {
          controller.jumpTo(controller.offset + added);
        } else {
          spy();
        }
      });
      return null;
    }, [rewards]);

    useEffect(() {
      final target = initialSection;
      if (target == null || target == sections.first) return null;
      // Sections above the target first lay out as placeholders while the
      // device settings load; jump once they hold their real height.
      Future<void> settle() async {
        try {
          await Future.wait([
            ref.read(boardSettingsProviderNew.future),
            ref.read(engineSettingsProviderNew.future),
          ]);
        } catch (_) {}
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) unawaited(jumpTo(target, animate: false));
        });
      }

      unawaited(settle());
      return null;
    }, const []);

    Widget sectionBody(SettingsSectionId id) => switch (id) {
      SettingsSectionId.referral => const RewardSummary(),
      SettingsSectionId.appearance => const _AppearanceSection(),
      SettingsSectionId.board => const SettingsBoardSection(),
      SettingsSectionId.sound => const SettingsSoundSection(),
      SettingsSectionId.notation => const SettingsNotationSection(),
      SettingsSectionId.analysis => const SettingsAnalysisSection(),
      SettingsSectionId.pinned => const SettingsLiveEventsSection(),
      SettingsSectionId.botvinnik => const SettingsBotvinnikSection(),
      SettingsSectionId.account => const SettingsAccountSection(),
      SettingsSectionId.premium => const SettingsPremiumSection(),
      SettingsSectionId.shortcuts => const KeyboardShortcutsSection(),
      SettingsSectionId.updates => const SettingsUpdatesSection(),
      SettingsSectionId.about => const SettingsAboutSection(),
    };

    // A phone has no keyboard to bind: its page leaves the shortcut editor
    // out (desktop and a wide browser keep it), and the section jump sits
    // in its own band above the page instead of floating over the text.
    final phone = isCompactWebLayout(context);
    final shown = [
      for (final id in sections)
        if (!phone || id != SettingsSectionId.shortcuts) id,
    ];

    return ColoredBox(
      color: context.chessColors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final wide = width >= kSettingsIndexBreakpoint;
          final compact = width < kSettingsCompactBreakpoint;
          // The page grid's edge; a form keeps a short measure from there.
          final gutter = compact ? 16.0 : PageGrid.gutter;
          final docked = phone && !wide;
          topBand.value = wide || docked ? 0 : 48;

          final page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!wide)
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 20),
                  child: Text(
                    'Settings',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: compact ? 22 : 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
              for (final id in shown.take(built.value))
                Padding(
                  key: keys[id],
                  padding: const EdgeInsets.only(bottom: 44),
                  child: Focus(
                    focusNode: sectionNodes[id],
                    canRequestFocus: false,
                    child: FocusTraversalGroup(child: sectionBody(id)),
                  ),
                ),
              // Room for the floating Botvinnik launcher.
              const SizedBox(height: 52),
            ],
          );

          final scroll = DesktopScrollHost(
            child: SingleChildScrollView(
              key: viewportKey,
              controller: controller,
              physics: const DesktopScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                wide ? 40 : gutter,
                wide ? 0 : (compact ? 20 : 28),
                gutter,
                32,
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: _kContentMaxWidth,
                  ),
                  child: page,
                ),
              ),
            ),
          );

          if (wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(inset: gutter, title: 'Settings'),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: gutter),
                      SizedBox(
                        width: _kIndexWidth,
                        child: _SettingsIndex(
                          sections: shown,
                          current: current.value,
                          onSelect: (id) => unawaited(jumpTo(id)),
                        ),
                      ),
                      Expanded(child: scroll),
                    ],
                  ),
                ),
              ],
            );
          }
          if (docked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 50,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: context.chessColors.divider),
                    ),
                  ),
                  child: _JumpPill(
                    visible: true,
                    sections: shown,
                    current: current.value,
                    onSelect: (id) => unawaited(jumpTo(id)),
                  ),
                ),
                Expanded(child: scroll),
              ],
            );
          }
          return Stack(
            children: [
              Positioned.fill(child: scroll),
              Positioned(
                top: 10,
                left: compact ? 0 : null,
                right: compact ? 0 : gutter,
                child: Align(
                  alignment: compact ? Alignment.topCenter : Alignment.topRight,
                  child: _JumpPill(
                    visible: scrolled.value,
                    sections: shown,
                    current: current.value,
                    onSelect: (id) => unawaited(jumpTo(id)),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The section index beside the page on wide panes. It never scrolls and
/// takes no height from the page. The current section is marked with a
/// neutral fill so it never competes with the app sidebar's selection.
class _SettingsIndex extends ConsumerWidget {
  const _SettingsIndex({
    required this.sections,
    required this.current,
    required this.onSelect,
  });

  final List<SettingsSectionId> sections;
  final SettingsSectionId current;
  final ValueChanged<SettingsSectionId> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).valueOrNull;
    return FocusTraversalGroup(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final id in sections)
                      _IndexItem(
                        id: id,
                        selected: id == current,
                        onTap: () => onSelect(id),
                      ),
                  ],
                ),
              ),
            ),
            if (version != null)
              Padding(
                padding: const EdgeInsets.only(left: 10, top: 12),
                child: Text(
                  'ChessEver $version',
                  style: TextStyle(
                    color: context.chessColors.tertiary,
                    fontSize: 11.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IndexItem extends StatefulWidget {
  const _IndexItem({
    required this.id,
    required this.selected,
    required this.onTap,
  });

  final SettingsSectionId id;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_IndexItem> createState() => _IndexItemState();
}

class _IndexItemState extends State<_IndexItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final fill =
        selected
            ? context.chessColors.hover
            : (_hovered
                ? context.chessColors.hover.withValues(alpha: 0.6)
                : Colors.transparent);
    final fg =
        selected || _hovered
            ? context.chessColors.foreground
            : context.chessColors.secondary;
    return Semantics(
      selected: selected,
      child: DesktopKeyboardAction(
        onPress: widget.onTap,
        label: widget.id.label,
        focusRingRadius: 8,
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: 34,
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.id.icon,
                      size: 16,
                      color:
                          selected
                              ? context.chessColors.foreground
                              : context.chessColors.hint,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.id.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg,
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// On narrower panes the index folds into one small floating control that
/// appears once the title has scrolled away: the current section's name,
/// opening the list of sections.
class _JumpPill extends StatelessWidget {
  const _JumpPill({
    required this.visible,
    required this.sections,
    required this.current,
    required this.onSelect,
  });

  final bool visible;
  final List<SettingsSectionId> sections;
  final SettingsSectionId current;
  final ValueChanged<SettingsSectionId> onSelect;

  @override
  Widget build(BuildContext context) {
    // Hidden, it is out of the pointer, focus and screen-reader order.
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, -0.2),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: FTheme(
                data: context.chessColors.forui,
                child: FPopover(
                  semanticsLabel: 'Settings sections',
                  // Focus moves into the menu when it opens, so Escape (the
                  // popover's own binding) closes it.
                  autofocus: true,
                  popoverAnchor: Alignment.topCenter,
                  childAnchor: Alignment.bottomCenter,
                  popoverBuilder:
                      (context, popover) => Container(
                        width: 220,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: context.chessColors.panel,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: context.chessColors.divider,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final id in sections)
                              _IndexItem(
                                id: id,
                                selected: id == current,
                                onTap: () {
                                  popover.hide();
                                  onSelect(id);
                                },
                              ),
                          ],
                        ),
                      ),
                  builder:
                      (context, popover, _) => DesktopKeyboardAction(
                        onPress: popover.toggle,
                        label: 'Jump to a section. Now: ${current.label}',
                        focusRingRadius: 8,
                        child: ClickCursor(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: popover.toggle,
                            child: Container(
                              height: 34,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: context.chessColors.hover.withValues(
                                  alpha: 0.96,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: context.chessColors.divider,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    current.icon,
                                    size: 15,
                                    color: context.chessColors.foreground,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    current.label,
                                    style: TextStyle(
                                      color: context.chessColors.foreground,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.unfold_more_rounded,
                                    size: 15,
                                    color: context.chessColors.hint,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader(
          icon: Icons.brightness_6_outlined,
          title: 'Appearance',
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Theme',
              description:
                  'Choose how ChessEver looks without changing your chessboard.',
              trailing: LayoutBuilder(
                builder: (context, constraints) {
                  // Keep all three options together on phones. Allow wrapping
                  // when larger system text needs its natural width.
                  final compact = constraints.maxWidth < 360;
                  return SettingsSegmented(
                    expand:
                        compact &&
                        constraints.maxWidth >= 248 &&
                        MediaQuery.textScalerOf(context).scale(13) <= 13,
                    choices: [
                      for (final option in ThemeMode.values)
                        if (compact && option == ThemeMode.system)
                          const SettingsChoice('System')
                        else
                          SettingsChoice(
                            option.label,
                            icon: compact ? null : option.icon,
                          ),
                    ],
                    selectedIndex: mode.index,
                    onSelect:
                        (index) => ref
                            .read(themeModeProvider.notifier)
                            .select(ThemeMode.values[index]),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
