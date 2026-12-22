import 'dart:async';
import 'dart:io';

import 'package:chessever/web/boot_timings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a step is timed when it is ready, not when the boot reads it',
    () async {
      var clock = 0;
      final timings = BootTimings(() => clock);
      final supabase = Completer<bool>();
      final ready = timings.recordWhenReady('supabase', supabase.future);

      clock = 80;
      supabase.complete(true);
      await pumpEventQueue();
      clock = 2500;
      timings.record('sqlite');

      expect(await ready, isTrue);
      expect(timings.values, {'supabase': 80, 'sqlite': 2500});
    },
  );

  test('a step that is not ready reports no time', () async {
    final timings = BootTimings(() => 5);
    expect(
      await timings.recordWhenReady('supabase', Future.value(false)),
      isFalse,
    );
    expect(timings.values, isEmpty);
  });

  // web_boot.dart only compiles for the browser, so its wiring is read here:
  // the time must come from the init itself, not from a later line.
  test('the web boot times Supabase from its own init', () {
    final boot = File('lib/web/web_boot.dart').readAsStringSync();
    expect(
      boot,
      matches(
        RegExp(
          r"recordWhenReady\(\s*'supabase',\s*DesktopSupabaseInit\.initialize\(\)",
        ),
      ),
    );
    expect("'supabase'".allMatches(boot), hasLength(1));
  });
}
