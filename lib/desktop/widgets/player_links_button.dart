import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart'
    show paywallPlayer;
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

/// One entry point even for players with multiple accounts on one service.
class PlayerLinksButton extends StatelessWidget {
  const PlayerLinksButton({
    super.key,
    required this.name,
    required this.fideId,
  });

  final String name;
  final int fideId;

  Future<void> _open(BuildContext context, Uri url) async {
    try {
      if (await launchDesktopWebUrl(url)) return;
    } catch (_) {
      // Some platforms throw if no application handles the URL.
    }
    if (context.mounted) {
      showDesktopToast(context, "Couldn't open the player link.", error: true);
    }
  }

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    outlined: true,
    onPress:
        () => showDesktopDialog<void>(
          context,
          builder: (context) => Consumer(builder: _links),
        ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(FIcons.link, size: 14, color: context.chessColors.accent),
          SizedBox(width: 5),
          Text(
            'Links',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.chessColors.accent,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _links(BuildContext context, WidgetRef ref, Widget? child) {
    final identity = ref.watch(desktopAccountIdentityProvider);
    final signedIn = identity.isPermanent && !identity.staleSession;
    final provider = playerLinksProvider((fideId, identity));
    final links = signedIn ? ref.watch(provider) : null;
    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.chessColors.divider),
          ),
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      signedIn ? name : _headline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        color: context.chessColors.foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DesktopTappable(
                    semanticsLabel: 'Close player links',
                    onPress: () => Navigator.of(context).pop(),
                    hoverColor: context.chessColors.hover,
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(
                        FIcons.x,
                        size: 18,
                        color: context.chessColors.secondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child:
                    links == null
                        ? _invitation(context)
                        : links.when(
                          skipLoadingOnRefresh: false,
                          loading:
                              () => const Padding(
                                padding: EdgeInsets.all(24),
                                child: SizedBox.square(
                                  dimension: 22,
                                  child: DesktopSpinner(strokeWidth: 2),
                                ),
                              ),
                          error:
                              (error, _) => _failure(
                                context,
                                error,
                                () => ref.invalidate(provider),
                              ),
                          data:
                              (accounts) => ListView.builder(
                                shrinkWrap: true,
                                primary: false,
                                itemCount: accounts.length,
                                itemBuilder: (context, index) {
                                  final account = accounts[index];
                                  return DesktopTappable(
                                    onPress: () => _open(context, account.url),
                                    hoverColor: context.chessColors.hover,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minHeight: 50,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        border: Border(
                                          top: BorderSide(
                                            color: context.chessColors.divider,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              account.label,
                                              style: TextStyle(
                                                color:
                                                    context
                                                        .chessColors
                                                        .foreground,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Icon(
                                            FIcons.externalLink,
                                            size: 16,
                                            color: context.chessColors.accent,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _headline = "Discover this player's online accounts";
  static const _message =
      'Sign in for free to see Chess.com, Lichess and social media profiles.';

  Widget _invitation(BuildContext context) {
    // ChessEver uses the same provider flow for new and returning members.
    void authenticate(String title) {
      showDesktopAccountSignIn(
        context,
        surface: 'player_links',
        title: title,
        message: _message,
        about: VisitorGateAbout(
          player: paywallPlayer(name: name, fideId: fideId),
        ),
      );
    }

    return _body(context, _message, [
      DesktopDialogButton(
        label: 'Sign in',
        tone: DesktopDialogButtonTone.primary,
        onPress: () => authenticate('Sign in'),
      ),
      DesktopDialogButton(
        label: 'Create free account',
        onPress: () => authenticate('Create free account'),
      ),
    ]);
  }

  Widget _failure(BuildContext context, Object error, VoidCallback retry) =>
      _body(
        context,
        switch (error) {
          PlayerLinksError.limited =>
            'Too many requests. Try again in a minute.',
          PlayerLinksError.unauthorized =>
            'Your session expired. Please sign in again.',
          _ => "Couldn't load player links.",
        },
        [DesktopDialogButton(label: 'Try again', onPress: retry)],
      );

  Widget _body(BuildContext context, String message, List<Widget> actions) =>
      SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: context.chessColors.secondary,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(spacing: 10, runSpacing: 10, children: actions),
          ],
        ),
      );
}

// Key the request by account generation so a late response can never appear
// after sign-out or an account switch, even while the dialog stays open.
final playerLinksProvider = FutureProvider.autoDispose
    .family<List<PlayerPublicAccount>, (int, DesktopAccountIdentity)>((
      ref,
      key,
    ) async {
      final (fideId, identity) = key;
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null ||
          session.user.isAnonymous ||
          session.user.id != identity.userId) {
        throw PlayerLinksError.unauthorized;
      }
      return ref
          .watch(rankingsReaderProvider)
          .playerLinks(fideId, session.accessToken);
    });
