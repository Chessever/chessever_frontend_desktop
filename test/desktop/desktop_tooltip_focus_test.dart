import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTooltip;

/// forui's `FTooltip` wraps its child in a focusable `Focus` of its own, so
/// every control inside a [DesktopTooltip] took two Tab presses: the first
/// landed on an invisible tooltip node. The wrapper now listens for focus
/// without ever taking it.
void main() {
  final first = FocusNode(debugLabel: 'first');
  final second = FocusNode(debugLabel: 'second');
  final third = FocusNode(debugLabel: 'third');
  tearDownAll(() {
    first.dispose();
    second.dispose();
    third.dispose();
  });

  Widget button(FocusNode node, String label) =>
      TextButton(focusNode: node, onPressed: () {}, child: Text(label));

  Future<List<KeyEvent>> pump(WidgetTester tester) async {
    final escapesAbove = <KeyEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                escapesAbove.add(event);
              }
              return KeyEventResult.ignored;
            },
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DesktopTooltip(
                    message: 'First tip',
                    child: button(first, 'First'),
                  ),
                  DesktopTooltip(
                    message: 'Second tip',
                    child: button(second, 'Second'),
                  ),
                  button(third, 'Third'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return escapesAbove;
  }

  // The tip opens after the 350 ms enter delay, a timer pumpAndSettle alone
  // does not wait for.
  Future<void> settleTip(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  testWidgets('each tooltipped control is one Tab stop', (tester) async {
    await pump(tester);
    await tab(tester);
    expect(FocusManager.instance.primaryFocus, first);
    await tab(tester);
    expect(FocusManager.instance.primaryFocus, second);
    await tab(tester);
    expect(FocusManager.instance.primaryFocus, third);
  });

  testWidgets('a hint on a plain icon is still one Tab stop', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              button(first, 'First'),
              const DesktopTooltip(
                message: 'Opening games are Premium',
                child: Icon(Icons.lock_outline_rounded),
              ),
              button(second, 'Second'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tab(tester);
    expect(FocusManager.instance.primaryFocus, first);
    // The icon cannot take focus, so the tooltip does, once.
    await tab(tester);
    expect(FocusManager.instance.primaryFocus, isNot(first));
    expect(FocusManager.instance.primaryFocus, isNot(second));
    await settleTip(tester);
    expect(find.text('Opening games are Premium'), findsOneWidget);
    await tab(tester);
    expect(FocusManager.instance.primaryFocus, second);
    await tester.pumpAndSettle();
    expect(find.text('Opening games are Premium'), findsNothing);
  });

  testWidgets('keyboard focus opens the tip, and Escape closes it', (
    tester,
  ) async {
    final escapesAbove = await pump(tester);
    await tab(tester);
    await settleTip(tester);
    expect(find.text('First tip'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('First tip'), findsNothing);
    // The open tip took that Escape.
    expect(escapesAbove, isEmpty);

    // With no tip open, Escape goes on to whatever is above (a dialog, the
    // shell) instead of being swallowed by the tooltip.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(escapesAbove, hasLength(1));

    // Moving focus closes one tip and opens the next.
    await tab(tester);
    await settleTip(tester);
    expect(find.text('First tip'), findsNothing);
    expect(find.text('Second tip'), findsOneWidget);
  });

  testWidgets('hover still opens the tip and a press closes it', (
    tester,
  ) async {
    await pump(tester);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.text('Second')));
    await settleTip(tester);
    expect(find.text('Second tip'), findsOneWidget);

    await gesture.down(tester.getCenter(find.text('Second')));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Second tip'), findsNothing);
    // Focus taken by a click does not reopen it.
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Second tip'), findsNothing);
  });

  testWidgets('an empty message adds nothing around the child', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DesktopTooltip(message: '', child: Text('Bare'))),
    );
    expect(find.text('Bare'), findsOneWidget);
    expect(find.byType(FTooltip), findsNothing);
  });
}
