import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_account.dart'
    show VisitorGateAction, requestVisitorGate, webVisitorProvider;
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_download_button.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_premium_button.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_footer.dart';
import 'package:chessever/desktop/widgets/desktop_update_chip.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_unread_anchor.dart';
import 'package:chessever/repository/authentication/auth_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';

const compactMenuIcon = Icons.menu_rounded;

// Guest upgrades can retain the same user ID. Watch the account status
// directly so the dock also updates on guest-to-member transitions.
final phoneHasAccountProvider = Provider.autoDispose<bool>((ref) {
  final auth = ref.watch(authStateProvider).asData?.value;
  return auth != null &&
      auth.isAuthenticated &&
      auth.user?.isAnonymous == false;
});

/// Single-row navigation for phone browsers. The workspaces and their history
/// still belong to the shared shell.
class CompactWebToolbar extends StatelessWidget {
  const CompactWebToolbar({
    super.key,
    required this.title,
    required this.onBack,
    required this.onSearch,
    required this.onMenu,
  });

  final String title;
  final VoidCallback? onBack;
  final VoidCallback onSearch;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.chessColors.navigationSurface,
      border: Border(
        bottom: BorderSide(color: context.chessColors.navigationEdge),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: [
          if (onBack != null)
            _ToolbarButton(
              icon: Icons.arrow_back_rounded,
              label: 'Back',
              onPress: onBack!,
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 6, right: 8),
              child: Image.asset(
                'assets/pngs/new_app_logo.webp',
                width: 28,
                height: 28,
                cacheWidth:
                    (28 * MediaQuery.devicePixelRatioOf(context)).round(),
                cacheHeight:
                    (28 * MediaQuery.devicePixelRatioOf(context)).round(),
                excludeFromSemantics: true,
              ),
            ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.navigationTitle,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          _ToolbarButton(
            icon: Icons.search_rounded,
            label: 'Search',
            onPress: onSearch,
          ),
          DesktopInboxUnreadAnchor(
            child: _ToolbarButton(
              icon: compactMenuIcon,
              label: 'Menu',
              onPress: onMenu,
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> showCompactWebMenu(
  BuildContext context, {
  bool profile = false,
  VoidCallback? onTodayOptions,
  required DesktopPane? currentPane,
  required DesktopTabsState tabs,
  required ValueChanged<DesktopPane> onOpenPane,
  required ValueChanged<String> onOpenTab,
  required ValueChanged<String> onCloseTab,
  required VoidCallback onProfile,
  required VoidCallback onHelp,
  required VoidCallback onFeedback,
  required VoidCallback onBotvinnik,
}) async {
  final action = await showDesktopDialog<VoidCallback>(
    context,
    builder:
        (dialogContext) => _CompactWebMenu(
          profile: profile,
          onTodayOptions: onTodayOptions,
          currentPane: currentPane,
          tabs: tabs,
          onOpenPane: onOpenPane,
          onOpenTab: onOpenTab,
          onCloseTab: onCloseTab,
          onProfile: onProfile,
          // Runs after the menu closes, over the page the visitor is on.
          onSignIn:
              () => unawaited(
                requestVisitorGate(context, VisitorGateAction.generic),
              ),
          onHelp: onHelp,
          onFeedback: onFeedback,
          onBotvinnik: onBotvinnik,
        ),
  );
  if (context.mounted) action?.call();
}

class _CompactWebMenu extends ConsumerWidget {
  const _CompactWebMenu({
    required this.profile,
    required this.onTodayOptions,
    required this.currentPane,
    required this.tabs,
    required this.onOpenPane,
    required this.onOpenTab,
    required this.onCloseTab,
    required this.onProfile,
    required this.onSignIn,
    required this.onHelp,
    required this.onFeedback,
    required this.onBotvinnik,
  });

  final bool profile;
  final VoidCallback? onTodayOptions;
  final DesktopPane? currentPane;
  final DesktopTabsState tabs;
  final ValueChanged<DesktopPane> onOpenPane;
  final ValueChanged<String> onOpenTab;
  final ValueChanged<String> onCloseTab;
  final VoidCallback onProfile;

  /// What "Sign in" does for a visitor: the visitor sheet in place, never the
  /// profile tab.
  final VoidCallback onSignIn;
  final VoidCallback onHelp;
  final VoidCallback onFeedback;
  final VoidCallback onBotvinnik;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountAction = ref.watch(webVisitorProvider) ? onSignIn : onProfile;
    final showBotvinnik =
        ChatApi.buildEnabled &&
        (ref.watch(botvinnikEnabledProvider).valueOrNull ?? true);
    final subscribed = ref.watch(
      subscriptionProvider.select((subscription) => subscription.isSubscribed),
    );
    final streams = ref.watch(tabStreamSoundProvider);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    void select(VoidCallback action) {
      WebEvent.navigationClick.track(WebPlacement.dock);
      navigator.pop(action);
    }

    void openPage(SitePage page) => select(
      () => unawaited(openDesktopWebLocation(page.webAppUri, container)),
    );

    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            color: context.chessColors.navigationSurface,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            profile && ref.watch(phoneHasAccountProvider)
                                ? 'Profile'
                                : 'Menu',
                            style: _sectionStyle(context),
                          ),
                        ),
                      ),
                      _ToolbarButton(
                        icon: Icons.close_rounded,
                        label: 'Close menu',
                        onPress: () => navigator.pop(),
                      ),
                    ],
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      primary: false,
                      padding: const EdgeInsets.only(bottom: 2),
                      children: [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: DesktopUpdateChip(),
                        ),
                        if (profile) ...[
                          _MenuButton(
                            icon: Icons.account_circle_outlined,
                            label:
                                ref.watch(phoneHasAccountProvider)
                                    ? 'My profile'
                                    : 'Sign in',
                            onPress: () => select(accountAction),
                          ),
                          if (onTodayOptions != null)
                            _MenuButton(
                              icon: Icons.tune_rounded,
                              label: 'Filters and game view',
                              onPress: () => select(onTodayOptions!),
                            ),
                        ],
                        for (final route in desktopSidebarRoutes)
                          if (route.page case final page?)
                            _MenuButton(
                              icon: Icons.people_outline,
                              label: profile ? page.label : route.label,
                              onPress: () => openPage(page),
                            )
                          else if (!profile ||
                              (route.pane != DesktopPane.tournaments &&
                                  route.pane != DesktopPane.events))
                            _MenuButton(
                              icon: route.icon,
                              label: route.label,
                              selected: currentPane == route.pane,
                              onPress:
                                  () => select(() => onOpenPane(route.pane!)),
                            ),
                        _MenuButton(
                          icon: DesktopNavIcons.creators,
                          label: SitePage.watch.label,
                          onPress: () => openPage(SitePage.watch),
                        ),
                        if (!profile && showBotvinnik)
                          _MenuButton(
                            icon: Icons.forum_outlined,
                            label: 'Botvinnik',
                            onPress: () => select(onBotvinnik),
                          ),
                        if (!profile)
                          _MenuButton(
                            icon: Icons.account_circle_outlined,
                            label:
                                ref.watch(phoneHasAccountProvider)
                                    ? 'My profile'
                                    : 'Sign in',
                            onPress: () => select(accountAction),
                          ),
                        _MenuButton(
                          icon: DesktopNavIcons.settings,
                          label: 'Settings',
                          selected: currentPane == DesktopPane.settings,
                          onPress:
                              () => select(
                                () => onOpenPane(DesktopPane.settings),
                              ),
                        ),
                        if (!subscribed)
                          DesktopSidebarPremiumButton(
                            expanded: true,
                            expandedHeight: 44,
                            onPress: () => openPage(SitePage.premium),
                          )
                        else
                          _MenuButton(
                            icon: DesktopNavIcons.premium,
                            label: 'Premium',
                            onPress: () {
                              WebEvent.premiumClick.track(WebPlacement.dock);
                              openPage(SitePage.premium);
                            },
                          ),
                        DesktopSidebarDownloadButton(
                          expanded: true,
                          iconData: Icons.install_mobile_rounded,
                          expandedHeight: 44,
                          onPress: () => openPage(SitePage.mobile),
                        ),
                        if (tabs.tabs.isNotEmpty) ...[
                          const _MenuSection('Open tabs'),
                          for (final tab in tabs.tabs.reversed)
                            Row(
                              children: [
                                Expanded(
                                  child: _MenuButton(
                                    icon: Icons.tab_rounded,
                                    label: tab.title,
                                    selected: tab.id == tabs.activeId,
                                    onPress:
                                        () => select(() => onOpenTab(tab.id)),
                                  ),
                                ),
                                if (streams[tab.id] case final stream?)
                                  _ToolbarButton(
                                    icon:
                                        stream.sound == StreamSound.audible
                                            ? Icons.volume_up_rounded
                                            : Icons.volume_off_rounded,
                                    label:
                                        stream.sound == StreamSound.audible
                                            ? 'Mute stream in ${tab.title}'
                                            : 'Unmute stream in ${tab.title}',
                                    onPress: stream.toggle,
                                  ),
                                if (tab.closable)
                                  _ToolbarButton(
                                    icon: Icons.close_rounded,
                                    label: 'Close ${tab.title}',
                                    onPress:
                                        () => select(() => onCloseTab(tab.id)),
                                  ),
                              ],
                            ),
                        ],
                      ],
                    ),
                  ),
                  Divider(height: 1, color: context.chessColors.navigationEdge),
                  DesktopSidebarFooter(
                    touch: true,
                    onHelp: () => select(onHelp),
                    onFeedback: () => select(onFeedback),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle _sectionStyle(BuildContext context) => TextStyle(
  color: context.chessColors.navigationTitle,
  fontSize: 15,
  fontWeight: FontWeight.w700,
);

class _MenuSection extends StatelessWidget {
  const _MenuSection(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
    child: Semantics(
      header: true,
      child: Text(title, style: _sectionStyle(context)),
    ),
  );
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({
    required this.icon,
    required this.label,
    required this.onPress,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: FButton.raw(
      style: desktopDialogButtonStyle(
        context,
        tone: DesktopDialogButtonTone.ghost,
        padding: EdgeInsets.zero,
      ),
      onPress: onPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Icon(
                icon,
                size: 19,
                color:
                    selected
                        ? context.chessColors.navigationActiveInk
                        : context.chessColors.navigationLabel,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.navigationTitle,
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.label,
    required this.onPress,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    // The icon button is a button of its own and would stay without a name.
    child: Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onPress,
      excludeSemantics: true,
      child: FButton.icon(
        style: desktopDialogIconButtonStyle(context),
        onPress: onPress,
        child: Icon(icon, size: 21),
      ),
    ),
  );
}
