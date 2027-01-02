import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/services/mobile_store_links.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/store_edition_pages.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';

/// Opens a Settings link the way the website footer does: a root-relative
/// path stays in the app when the app has that page, otherwise it opens in
/// the browser. The Mac App Store edition keeps all of them in the app.
bool _settingsLinkOpensInApp(String href) =>
    href.startsWith('/') &&
    (kIsWeb ||
        isMacAppStore ||
        href == SitePage.live.path ||
        SitePage.landingPages.any((page) => page.path == href));

void openSettingsLink(BuildContext context, String href) {
  final inWebApp = href.startsWith('/');
  if (_settingsLinkOpensInApp(href)) {
    unawaited(
      openDesktopWebLocation(
        Uri.parse(href),
        ProviderScope.containerOf(context, listen: false),
      ),
    );
    return;
  }
  final uri =
      inWebApp
          ? Uri.https('app.chessever.com', '/').resolve(href)
          : Uri.parse(href);
  unawaited(openSitePageInBrowser(context, uri));
}

// ─── Updates ─────────────────────────────────────────────────────────────────

/// Whether this build installs its own updates (website desktop builds).
/// The browser always loads the latest deploy, and the store editions update
/// through their store.
bool get settingsShowsUpdates => !kIsWeb && !isMacAppStore && !isMicrosoftStore;

/// The updater's state, through a seam tests and previews can replace.
final settingsUpdateStateProvider = Provider<DesktopUpdateState>(
  (ref) => ref.watch(desktopUpdateStateProvider),
);

class SettingsUpdatesSection extends HookConsumerWidget {
  const SettingsUpdatesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final development = DesktopBuildIdentity.current.isDevelopment;
    final supported = !development && (hostIsMacOS || hostIsWindows);
    final update = supported ? ref.watch(settingsUpdateStateProvider) : null;
    final version = ref.watch(appVersionProvider).valueOrNull;
    final checking = useState(false);
    final lastCheckedAt = useState<DateTime?>(null);
    final error = useState<String?>(null);
    final notesOpen = useState(false);

    Future<void> check() async {
      if (checking.value) return;
      error.value = null;
      checking.value = true;
      try {
        await DesktopUpdaterService.instance.checkForUpdates();
        // Let the updater publish its state before the spinner drops, so
        // the row does not flash "Up to date" while a callback is pending.
        await Future<void>.delayed(const Duration(seconds: 2));
        lastCheckedAt.value = DateTime.now();
      } catch (e) {
        error.value = '$e';
      } finally {
        if (context.mounted) checking.value = false;
      }
    }

    final status = update?.status ?? DesktopUpdateStatus.idle;
    final ready = update?.isReadyToApply ?? false;
    final installing = status == DesktopUpdateStatus.installing;
    final manual = status == DesktopUpdateStatus.manualDownloadRequired;
    final next = update?.version ?? '';

    final String chip;
    final SettingsChipTone tone;
    final String description;
    Widget? action;
    Widget? secondary;

    if (development) {
      chip = 'Development build';
      tone = SettingsChipTone.neutral;
      description =
          'Updates are off, so this build never replaces your installed '
          'ChessEver.';
    } else if (!supported) {
      chip = 'Manual';
      tone = SettingsChipTone.neutral;
      description =
          'Automatic updates aren’t available here. Download new versions '
          'from chessever.com.';
      action = SettingsButton(
        label: 'Download page',
        trailingIcon: Icons.open_in_new_rounded,
        onPress:
            () => unawaited(DesktopUpdaterService.instance.openDownloadPage()),
      );
    } else if (installing) {
      chip = 'Installing';
      tone = SettingsChipTone.neutral;
      description = 'ChessEver quits, installs $next and opens again.';
    } else if (manual) {
      chip = 'Couldn’t update';
      tone = SettingsChipTone.problem;
      description =
          update?.errorMessage ??
          'The update could not finish safely. Download the latest version '
              'from the website.';
      action = SettingsButton(
        label: 'Download page',
        tone: SettingsButtonTone.primary,
        trailingIcon: Icons.open_in_new_rounded,
        onPress:
            () => unawaited(DesktopUpdaterService.instance.openDownloadPage()),
      );
      secondary = SettingsLinkButton(
        label: checking.value ? 'Retrying…' : 'Retry',
        onPress: checking.value ? null : () => unawaited(check()),
      );
    } else if (ready) {
      chip = 'Ready to install';
      tone = SettingsChipTone.positive;
      description =
          'Version $next is downloaded. Installing restarts ChessEver.';
      action = SettingsButton(
        label: 'Install and restart',
        tone: SettingsButtonTone.primary,
        icon: Icons.download_done_rounded,
        onPress: () => unawaited(DesktopUpdaterService.instance.applyUpdate()),
      );
    } else if (status == DesktopUpdateStatus.available) {
      chip = 'Downloading';
      tone = SettingsChipTone.neutral;
      description =
          'Version $next is downloading in the background. Keep working; '
          'you will be asked once it is ready.';
    } else if (status == DesktopUpdateStatus.retrying) {
      chip = 'Retrying';
      tone = SettingsChipTone.neutral;
      final attempt =
          update == null || update.maxRetryAttempts == 0
              ? ''
              : ' Attempt ${update.retryAttempt} of ${update.maxRetryAttempts}.';
      description = 'The last attempt failed and will be retried.$attempt';
      action = SettingsButton(
        label: 'Retry now',
        onPress: checking.value ? null : () => unawaited(check()),
      );
    } else if (checking.value || status == DesktopUpdateStatus.checking) {
      chip = 'Checking';
      tone = SettingsChipTone.neutral;
      description = 'Asking for the latest version…';
    } else if (status == DesktopUpdateStatus.error) {
      chip = 'Check failed';
      tone = SettingsChipTone.problem;
      description =
          update?.errorMessage ??
          'The update server could not be reached. Check your connection.';
      action = SettingsButton(
        label: 'Try again',
        onPress: () => unawaited(check()),
      );
    } else {
      chip = 'Up to date';
      tone = SettingsChipTone.positive;
      description =
          lastCheckedAt.value == null
              ? 'ChessEver checks for new versions on its own.'
              : 'Checked at ${_hhmm(lastCheckedAt.value!)}.';
      action = SettingsButton(
        label: 'Check now',
        onPress: () => unawaited(check()),
      );
    }

    final notes = update?.releaseNotes ?? '';
    final hasNotes =
        notes.isNotEmpty && (ready || status == DesktopUpdateStatus.available);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader(
          icon: Icons.system_update_alt_outlined,
          title: 'Updates',
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              label: version == null ? 'ChessEver' : 'ChessEver $version',
              caption: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    SettingsStatusChip(label: chip, tone: tone),
                    Text(
                      description,
                      style: kSettingsDescriptionStyle(context),
                    ),
                    if (error.value != null)
                      Text(
                        error.value!,
                        style: TextStyle(
                          color: context.chessColors.danger,
                          fontSize: 12.5,
                        ),
                      ),
                  ],
                ),
              ),
              trailing:
                  action == null && secondary == null
                      ? null
                      : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (secondary != null) ...[
                            secondary,
                            const SizedBox(width: 8),
                          ],
                          if (action != null) action,
                        ],
                      ),
            ),
            if (hasNotes)
              SettingsRow(
                label: 'What’s new in $next',
                onTap: () => notesOpen.value = !notesOpen.value,
                trailing: AnimatedRotation(
                  turns: notesOpen.value ? 0.25 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: context.chessColors.tertiary,
                  ),
                ),
              ),
            // Outside the row's tap target, so selecting or scrolling the
            // notes never folds them, and screen readers reach the text.
            if (hasNotes && notesOpen.value)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      notes,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

String _hhmm(DateTime when) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(when.hour)}:${two(when.minute)}';
}

// ─── About ───────────────────────────────────────────────────────────────────

class SettingsAboutSection extends ConsumerWidget {
  const SettingsAboutSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).valueOrNull;
    final system = [
      settingsSystemName(hostOperatingSystem),
      if (!kIsWeb) '$hostProcessorCount cores',
    ].join(' · ');
    final versionText = version == null ? '—' : version.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader(
          icon: Icons.info_outline_rounded,
          title: 'About',
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Version',
              stacked: false,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    versionText,
                    style: TextStyle(
                      color: context.chessColors.hint,
                      fontSize: 13,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SettingsLinkButton(
                    label: 'Copy',
                    onPress: () {
                      unawaited(
                        Clipboard.setData(
                          ClipboardData(
                            text: 'ChessEver $versionText · $system',
                          ),
                        ),
                      );
                      showDesktopToast(context, 'Version copied');
                    },
                  ),
                ],
              ),
            ),
            SettingsRow(
              label: 'System',
              stacked: false,
              trailing: Text(
                system,
                textAlign: TextAlign.right,
                style: TextStyle(color: context.chessColors.hint, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const SettingsImportantLinks(),
      ],
    );
  }
}

/// A readable name for `Platform.operatingSystem` ('web' in the browser).
String settingsSystemName(String os) => switch (os) {
  'macos' => 'macOS',
  'windows' => 'Windows',
  'linux' => 'Linux',
  'web' => 'Web browser',
  _ => os,
};

/// Every footer destination of the website, in four labelled columns.
class SettingsImportantLinks extends StatelessWidget {
  const SettingsImportantLinks({super.key});

  static const _downloadsTitle = 'Get the app';

  static final groups = <(String, List<(String, String)>)>[
    (
      'ChessEver',
      [
        ('About', '/about'),
        ('FAQ', '/faq'),
        ('News', '/news'),
        ('Rankings', '/rankings'),
        ('Events', '/events'),
        (SitePage.live.label, SitePage.live.path),
        ('Chess.com Events', '/events/chesscom'),
        ('Chess Creators', '/watch/creators'),
        ('Learn', '/learn'),
        ('Premium', '/premium'),
        ('Gift Premium', '/gift'),
        ('ChessEver website', 'https://chessever.com'),
      ],
    ),
    (
      'Compare and explore',
      [
        ('Followchess alternative', '/followchess-alternative'),
        ('ChessBase alternative', '/chessbase-alternative'),
        ('ChessEver on every platform', '/apps'),
        for (final page in SitePage.landingPages) (page.label, page.path),
      ],
    ),
    (
      _downloadsTitle,
      [
        ('iOS', mobileAppStoreUrl),
        ('Android', mobileGooglePlayUrl),
        ('macOS', '/apps#desktop'),
        (
          'Windows',
          'https://chessever.com/updates/desktop/downloads/Chessever-Setup.exe',
        ),
        (
          'Linux',
          'https://chessever.com/updates/desktop/downloads/Chessever.deb',
        ),
        (
          'Chrome',
          'https://chromewebstore.google.com/detail/chessever-live-chess-widg/cneomfgfblehbmdohdbicidnohnkafdf',
        ),
        (
          'ChatGPT',
          'https://chatgpt.com/plugins/plugin_asdk_app_6abc911628dc8191a4e94a53d8d37f3c',
        ),
      ],
    ),
    (
      'Community and legal',
      [
        ('X', 'https://x.com/chesseverapp'),
        ('YouTube', 'https://www.youtube.com/channel/UCCUf6cM0bguhTJzgFsx0H7g'),
        ('Discord', 'https://discord.gg/XA3rSgadJR'),
        ('GitHub', 'https://github.com/orgs/ChessEver'),
        ('Contact', 'mailto:info@chessever.com'),
        ('Privacy policy', '/privacy-policy'),
        ('Terms of use', '/terms-of-use'),
      ],
    ),
  ];

  /// The store edition sells no gifts, offers no other downloads and does not
  /// open the website.
  static List<(String, List<(String, String)>)> get shownGroups =>
      !kIsWeb && isMicrosoftStore
          ? [
            for (final (title, links) in groups)
              if (title != _downloadsTitle)
                (
                  title,
                  [
                    for (final link in links)
                      if (!microsoftStoreHidesHref(link.$2)) link,
                  ],
                ),
          ]
          : kIsWeb || !isMacAppStore
          ? groups
          : [
            for (final (title, links) in groups)
              if (title != _downloadsTitle)
                (
                  title,
                  [
                    for (final link in links)
                      if (link.$2 != SitePage.gift.path &&
                          !storeEditionHidesHref(link.$2) &&
                          (link.$2.startsWith('/') ||
                              !isBlockedInStoreEdition(Uri.parse(link.$2))))
                        link,
                  ],
                ),
          ];

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                constraints.maxWidth >= 640
                    ? 4
                    : constraints.maxWidth >= 340
                    ? 2
                    : 1;
            const gap = 16.0;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 18,
              children: [
                for (final (title, links) in shownGroups)
                  SizedBox(
                    width: width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            title,
                            style: TextStyle(
                              color: context.chessColors.hint,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final (label, href) in links)
                          _FooterLink(label: label, href: href),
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

class _FooterLink extends StatefulWidget {
  const _FooterLink({required this.label, required this.href});
  final String label;
  final String href;

  @override
  State<_FooterLink> createState() => _FooterLinkState();
}

class _FooterLinkState extends State<_FooterLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final external = !_settingsLinkOpensInApp(widget.href);
    void open() => openSettingsLink(context, widget.href);
    return DesktopKeyboardAction(
      onPress: open,
      label: widget.label,
      focusRingRadius: 4,
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: open,
            child: SizedBox(
              height: 28,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            _hovered
                                ? context.chessColors.foreground
                                : context.chessColors.secondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (external) ...[
                    const SizedBox(width: 4),
                    AnimatedOpacity(
                      opacity: _hovered ? 1 : 0,
                      duration: const Duration(milliseconds: 120),
                      child: Icon(
                        Icons.north_east_rounded,
                        size: 12,
                        color: context.chessColors.secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
