import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';

class SiteFidePlayerSearch extends HookConsumerWidget {
  const SiteFidePlayerSearch({super.key, required this.onLink});

  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final input = useListenable(controller).text.trim();
    final debounced = useState('');
    useEffect(() {
      final timer = Timer(const Duration(milliseconds: 250), () {
        debounced.value = input;
      });
      return timer.cancel;
    }, [input]);
    final query = debounced.value;
    final results =
        input == query && query.length >= 3
            ? ref.watch(rankingSearchProvider(query))
            : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        DesktopSearchField(
          controller: controller,
          onChanged: (_) {},
          hintText: 'Search by player name or FIDE ID',
          maxWidth: 420,
        ),
        if (results != null)
          results.when(
            loading: () => const Text('Searching…', style: kSiteBodyStyle),
            error:
                (_, _) => DesktopDialogButton(
                  label: 'Retry player search',
                  onPress: () => ref.invalidate(rankingSearchProvider(query)),
                ),
            data:
                (players) =>
                    players.isEmpty
                        ? const Text(
                          'No matching players.',
                          style: kSiteBodyStyle,
                        )
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 4,
                          children: [
                            for (final player in players) _result(player),
                          ],
                        ),
          ),
      ],
    );
  }

  Widget _result(RankedPlayer player) {
    final href =
        player.profilePath ?? desktopWebPlayerPath(player.name, '${player.id}');
    return SiteLinkRow(
      link: SiteLink(
        label: player.name,
        href: href,
        description: [
          if (player.title case final title?) title,
          if (player.federation case final federation?) federation,
          if (player.classical case final rating?) '$rating classical',
          'FIDE ID ${player.id}',
        ].join(' · '),
      ),
      resolved: Uri.https('chessever.com').resolve(href),
      onLink: onLink,
    );
  }
}
