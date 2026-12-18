import 'package:chessever/desktop/services/desktop_global_search_intent.dart';
import 'package:chessever/desktop/widgets/library/library_global_search_fallback.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/shell/command_palette.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets('Library fallback opens the normal palette and runs its search', (
    tester,
  ) async {
    final searched = <String>[];
    final catalog = ValueNotifier((ready: true, hasMatches: false));
    addTearDown(catalog.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseCombinedSearchProvider.overrideWith((ref, query) async {
            searched.add(query);
            return EnhancedSearchResult.empty();
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => Actions(
                  actions: {
                    DesktopGlobalSearchIntent:
                        CallbackAction<DesktopGlobalSearchIntent>(
                          onInvoke:
                              (intent) => CommandPalette.show(
                                context,
                                initialQuery: intent.initialQuery,
                                onSelectPane: (_) {},
                                onAction: (_) {},
                              ),
                        ),
                  },
                  child: _Catalog(catalog),
                ),
          ),
        ),
      ),
    );

    const query = '  Capablanca  ';
    await tester.enterText(find.byType(TextField), query);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 249));
    expect(find.byType(CommandPalette), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    final palette = find.byType(CommandPalette);
    expect(palette, findsOneWidget);
    expect(searched, ['Capablanca']);
    final input = tester.widget<TextField>(
      find.descendant(of: palette, matching: find.byType(TextField)),
    );
    expect(input.controller?.text, query);
    expect(input.controller?.selection.baseOffset, query.length);
    expect(input.focusNode?.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Enter immediately forwards only a confirmed Library miss', (
    tester,
  ) async {
    final forwarded = <String>[];
    final catalog = ValueNotifier((ready: false, hasMatches: false));
    addTearDown(catalog.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Actions(
          actions: {
            DesktopGlobalSearchIntent:
                CallbackAction<DesktopGlobalSearchIntent>(
                  onInvoke: (intent) => forwarded.add(intent.initialQuery),
                ),
          },
          child: _Catalog(catalog),
        ),
      ),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, 'Capablanca');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(forwarded, isEmpty, reason: 'Still loading');

    catalog.value = (ready: true, hasMatches: true);
    await tester.pump();
    await tester.tap(field);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(forwarded, isEmpty, reason: 'A Library match stays in Library');

    catalog.value = (ready: true, hasMatches: false);
    await tester.pump();
    await tester.tap(field);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(forwarded, ['Capablanca']);
    await tester.pump(const Duration(milliseconds: 250));
    expect(forwarded, [
      'Capablanca',
    ], reason: 'The timer must not open it twice');
  });

  testWidgets('forwards a settled catalog miss once with the original text', (
    tester,
  ) async {
    final forwarded = <String>[];
    final catalog = ValueNotifier((ready: false, hasMatches: false));
    addTearDown(catalog.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Actions(
          actions: {
            DesktopGlobalSearchIntent:
                CallbackAction<DesktopGlobalSearchIntent>(
                  onInvoke: (intent) => forwarded.add(intent.initialQuery),
                ),
          },
          child: _Catalog(catalog),
        ),
      ),
    );

    final field = find.byType(TextField);
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.enterText(field, '  Rubinstein  ');
    await settle();
    expect(forwarded, isEmpty, reason: 'Catalog is still loading');
    catalog.value = (ready: true, hasMatches: true);
    await settle();
    expect(forwarded, isEmpty, reason: 'Library matches win');

    catalog.value = (ready: true, hasMatches: false);
    await tester.pump();
    await tester.enterText(field, '  Rubinstein games  ');
    await settle();
    expect(forwarded, ['  Rubinstein games  ']);

    final focus = tester.widget<TextField>(field).focusNode!;
    focus.unfocus();
    await settle();
    focus.requestFocus();
    await settle();
    expect(
      forwarded,
      hasLength(1),
      reason: 'Dismissing search must not reopen it',
    );

    await tester.enterText(field, 'Capablanca');
    await tester.pump();
    await tester.enterText(field, '');
    await settle();
    expect(
      forwarded,
      hasLength(1),
      reason: 'Clearing cancels the pending miss',
    );

    await tester.enterText(field, 'Kasparov');
    await tester.pump();
    focus.unfocus();
    await settle();
    expect(
      forwarded,
      hasLength(1),
      reason: 'An inactive field must not open a dialog',
    );
  });

  testWidgets('on the phone a miss waits for the keyboard Search key', (
    tester,
  ) async {
    final forwarded = <String>[];
    final catalog = ValueNotifier((ready: true, hasMatches: false));
    addTearDown(catalog.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Actions(
          actions: {
            DesktopGlobalSearchIntent:
                CallbackAction<DesktopGlobalSearchIntent>(
                  onInvoke: (intent) => forwarded.add(intent.initialQuery),
                ),
          },
          child: _Catalog(catalog, forwardWhileTyping: false),
        ),
      ),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, 'Din');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(forwarded, isEmpty, reason: 'A pause while typing stays here');
    await tester.enterText(field, 'Ding');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(forwarded, ['Ding']);
  });
}

class _Catalog extends HookWidget {
  const _Catalog(this.catalog, {this.forwardWhileTyping = true});

  final ValueNotifier<({bool ready, bool hasMatches})> catalog;
  final bool forwardWhileTyping;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    final focusNode = useFocusNode();
    final query = useState('');
    final submit = useValueNotifier(0);
    final state = useValueListenable(catalog);
    useLibraryGlobalSearchFallback(
      controller: controller,
      focusNode: focusNode,
      query: query.value,
      catalogReady: state.ready,
      hasMatches: state.hasMatches,
      submit: submit,
      forwardWhileTyping: forwardWhileTyping,
    );
    return Scaffold(
      body: DesktopSearchField(
        controller: controller,
        focusNode: focusNode,
        onEditingComplete: () => submit.value++,
        onChanged: (value) => query.value = value,
      ),
    );
  }
}
