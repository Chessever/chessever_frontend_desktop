import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/events/phone_games.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart'
    show tournamentDetailStandingsSearchByTabIdProvider;
import 'package:chessever/desktop/widgets/desktop_search_field.dart';

/// Keep the event header still while the phone list and its search button
/// travel together. Only the detailed table needs sideways scrolling.
class PhoneStandings extends HookConsumerWidget {
  const PhoneStandings({
    super.key,
    required this.tabId,
    required this.isTeamEvent,
    required this.headerBuilder,
    required this.bodyBuilder,
  });

  final String tabId;
  final bool isTeamEvent;
  final Widget Function(Widget menuAction) headerBuilder;
  final Widget Function(String? phoneQuery) bodyBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = tournamentDetailStandingsSearchByTabIdProvider(tabId);
    final query = ref.watch(search);
    final field = useTextEditingController(text: query);
    final focus = useFocusNode();
    final detailed = useState(false);
    final editing = useState(false);
    final searching = !detailed.value && (editing.value || query.isNotEmpty);

    void changeQuery(String text) {
      ref.read(search.notifier).state = text;
    }

    void close() {
      focus.unfocus();
      field.clear();
      editing.value = false;
      changeQuery('');
    }

    if (field.text != query) {
      field.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }

    final header =
        searching
            ? PhoneEventSearchBar(
              closeLabel: 'Close standings search',
              onClose: close,
              field: DesktopSearchField(
                controller: field,
                focusNode: focus,
                hintText:
                    isTeamEvent
                        ? 'Search teams or players'
                        : 'Search players, titles or federations',
                onChanged: (value) {
                  // Clearing a restored query should keep the field open.
                  editing.value = true;
                  changeQuery(value);
                },
              ),
            )
            : headerBuilder(
              PhoneEventAction(
                label: detailed.value ? 'Compact standings' : 'Detailed table',
                icon: detailed.value ? FIcons.list : FIcons.table2,
                onPress: () => detailed.value = !detailed.value,
              ),
            );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: PhoneEventBody(
            child:
                detailed.value
                    ? bodyBuilder(null)
                    : PhoneEventListFrame(
                      searchLabel: 'Search standings',
                      searching: searching,
                      onSearch: () {
                        editing.value = true;
                        focus.requestFocus();
                      },
                      child: bodyBuilder(query),
                    ),
          ),
        ),
      ],
    );
  }
}
