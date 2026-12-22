import 'dart:async';

import 'package:chessever/desktop/state/account_bool_device_record.dart';
import 'package:chessever/desktop/state/account_bool_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One account and one device, which outlives the app's restarts.
class _World {
  bool? account = false;
  bool device = false;
  bool offline = false;
  final writes = <bool>[];
  Completer<bool?>? heldRead;

  AccountBoolSync launch({bool primary = true}) => AccountBoolSync(
    readRemote: (_) async {
      if (offline) throw StateError('offline');
      return heldRead?.future ?? account;
    },
    writeRemote: (_, value) async {
      if (offline) throw StateError('offline');
      writes.add(value);
      account = value;
    },
    readLocal: () => device,
    writeLocal: (value) => device = value,
    defaultValue: false,
    record: AccountBoolDeviceRecord(
      ownerKey: 'owner',
      answeredKey: 'heard',
      primary: primary,
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<(_World, AccountBoolSync)> online() async {
    final world = _World();
    final sync = world.launch()..setUser('ann');
    await sync.idle();
    return (world, sync);
  }

  test('a choice made offline is sent by the next pull, not undone', () async {
    final (world, sync) = await online();
    world.offline = true;
    world.device = true;
    sync.localChanged();
    await sync.idle();
    world.offline = false;
    sync.pullAgain();
    await sync.idle();
    expect(world.device, isTrue);
    expect(world.account, isTrue);
  });

  test('it survives a restart', () async {
    final (world, sync) = await online();
    world.offline = true;
    world.device = true;
    sync.localChanged();
    await sync.idle();
    await pumpEventQueue();
    world.offline = false;
    final next = world.launch()..setUser('ann');
    await next.idle();
    expect((world.device, world.account), (true, true));

    // Told once. A later choice on the phone wins again.
    await pumpEventQueue();
    world.account = false;
    final third = world.launch()..setUser('ann');
    await third.idle();
    expect((world.device, world.account), (false, false));
  });

  test('a flip while the app starts offline is kept too', () async {
    final world = _World()..offline = true;
    final sync = world.launch()..setUser('ann');
    world.device = true;
    sync.localChanged();
    await sync.idle();
    world.offline = false;
    sync.pullAgain();
    await sync.idle();
    expect((world.device, world.account), (true, true));
  });

  test('it is never sent to another account', () async {
    final (world, sync) = await online();
    world.offline = true;
    world.device = true;
    sync.localChanged();
    await sync.idle();
    world.offline = false;
    sync.setUser('bob');
    await sync.idle();
    expect(world.writes, isEmpty);
    expect(world.device, isFalse);
    // Nor does the value Bob left behind go to Ann.
    world.account = true;
    sync.setUser('ann');
    await sync.idle();
    expect(world.writes, isEmpty);
    expect(world.device, isTrue);
  });

  test('a board window leaves an unsent choice to the main window', () async {
    final (world, main) = await online();
    world.offline = true;
    world.device = true;
    main.localChanged();
    await main.idle();
    await pumpEventQueue();
    world.offline = false;
    final board = world.launch(primary: false)..setUser('ann');
    await board.idle();
    expect(world.writes, isEmpty);
    expect(world.device, isTrue);
    main.pullAgain();
    await main.idle();
    expect(world.writes, [true]);
    // From then on the board follows the account like any window.
    world.account = false;
    board.pullAgain();
    await board.idle();
    expect((world.device, world.account), (false, false));
    expect(world.writes, [true]);
  });

  test('a second flip offline is kept after another window sent one', () async {
    final (world, sync) = await online();
    world.offline = true;
    world.device = true;
    sync.localChanged();
    await sync.idle();
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('owner.unsent');
    world.device = false;
    sync.localChanged();
    await sync.idle();
    await pumpEventQueue();
    world
      ..offline = false
      ..account = true;
    final next = world.launch()..setUser('ann');
    await next.idle();
    expect((world.device, world.account), (false, false));
  });

  test(
    'a sent flip after a failed read does not outlive a newer one',
    () async {
      final world = _World()..offline = true;
      final sync = world.launch()..setUser('ann');
      world.device = true;
      sync.localChanged();
      await sync.idle();
      world.offline = false;
      world.device = false;
      sync.localChanged();
      await sync.idle();
      world.account = true;
      sync.pullAgain();
      await sync.idle();
      expect((world.device, world.account), (true, true));
    },
  );

  test('a value chosen signed out never reaches the next account', () async {
    final (world, main) = await online();
    world.account = null;
    // A window nobody is signed in to, opened before Ann took the device.
    final old = world.launch(primary: false)..setUser(null);
    await old.idle();
    main.setUser(null);
    main.setUser('ann');
    await main.idle();
    world.device = true;
    old.localChanged();
    await old.idle();
    await pumpEventQueue();
    final next = world.launch()..setUser('ann');
    await next.idle();
    expect(world.writes, isEmpty);
    expect(world.device, isFalse);
  });

  test('a flip taken from another window is sent even when equal', () async {
    final world =
        _World()
          ..account = true
          ..device = true;
    final sync = world.launch()..setUser('ann');
    await sync.idle();
    // The phone turned it off; a board window, offline, turns it on again.
    world
      ..account = false
      ..offline = true;
    sync.taken();
    await sync.idle();
    world.offline = false;
    sync.pullAgain();
    await sync.idle();
    expect((world.device, world.account), (true, true));
  });

  test('following another window writes nothing', () async {
    final (world, sync) = await online();
    world.heldRead = Completer<bool?>();
    sync.pullAgain();
    await pumpEventQueue();
    sync.mirrored();
    world.device = true;
    // The older answer arrives late.
    world.heldRead!.complete(false);
    await sync.idle();
    expect(world.device, isTrue);
    expect(world.writes, isEmpty);
  });
}
