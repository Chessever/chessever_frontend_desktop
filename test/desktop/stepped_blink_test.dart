import 'package:chessever/desktop/widgets/stepped_blink.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _interval = Duration(milliseconds: 800);

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

Widget _dot({bool enabled = true}) => SteppedBlink(
  interval: _interval,
  enabled: enabled,
  child: const SizedBox.square(
    dimension: 10,
    child: ColoredBox(color: Colors.red),
  ),
);

RenderSteppedBlink _blink(WidgetTester tester) =>
    tester.renderObject<RenderSteppedBlink>(
      find.byType(SteppedBlink, skipOffstage: false),
    );

int? _alpha(WidgetTester tester) =>
    (_blink(tester).debugLayer! as OpacityLayer).alpha;

void main() {
  testWidgets('flips once per interval, one frame per step', (tester) async {
    var frames = 0;
    tester.binding.addPersistentFrameCallback((_) => frames++);
    await tester.pumpWidget(_host(Center(child: _dot())));
    await tester.pump();
    expect(_blink(tester).isDim, isFalse);
    expect(_alpha(tester), 255);
    expect(_blink(tester).isStepBooked, isTrue);

    // Between steps nothing asks for a frame.
    frames = 0;
    for (var i = 0; i < 49; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(frames, 0);
    expect(_blink(tester).isDim, isFalse);

    // The step at 800 ms draws one frame and books the next.
    await tester.pump(const Duration(milliseconds: 16));
    expect(frames, 1);
    expect(_blink(tester).isDim, isTrue);
    expect(_alpha(tester), Color.getAlphaFromOpacity(0.35));
    expect(_blink(tester).isStepBooked, isTrue);

    await tester.pump(_interval);
    expect(frames, 2);
    expect(_blink(tester).isDim, isFalse);
    expect(_alpha(tester), 255);
  });

  testWidgets('an offstage blink books nothing, and resumes on show', (
    tester,
  ) async {
    Widget build({required bool offstage}) =>
        _host(Offstage(offstage: offstage, child: Center(child: _dot())));

    await tester.pumpWidget(build(offstage: true));
    await tester.pump(_interval);
    await tester.pump(_interval);
    expect(_blink(tester).isStepBooked, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(build(offstage: false));
    expect(_blink(tester).isStepBooked, isTrue);
  });

  testWidgets('a blink built in the cache extent but not painted stops', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 300,
          child: ListView(
            controller: controller,
            children: [
              SizedBox(height: 40, child: Center(child: _dot())),
              for (var i = 0; i < 20; i++) const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
    expect(_blink(tester).isStepBooked, isTrue);

    // Above the viewport, still inside the default 250 px cache extent.
    controller.jumpTo(100);
    await tester.pump();
    expect(find.byType(SteppedBlink, skipOffstage: false), findsOneWidget);
    // The step booked by its last paint runs once, finds it unpainted, and
    // books nothing more.
    await tester.pump(_interval);
    await tester.pump();
    expect(_blink(tester).isStepBooked, isFalse);
    await tester.pump(_interval);
    expect(tester.binding.hasScheduledFrame, isFalse);

    controller.jumpTo(0);
    await tester.pump();
    expect(_blink(tester).isStepBooked, isTrue);
  });

  testWidgets('disabled, it rests at full opacity and books nothing', (
    tester,
  ) async {
    await tester.pumpWidget(_host(Center(child: _dot())));
    await tester.pump(_interval);
    expect(_blink(tester).isDim, isTrue);

    await tester.pumpWidget(_host(Center(child: _dot(enabled: false))));
    expect(_blink(tester).isDim, isFalse);
    expect(_alpha(tester), 255);
    expect(_blink(tester).isStepBooked, isFalse);
    await tester.pump(_interval);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
