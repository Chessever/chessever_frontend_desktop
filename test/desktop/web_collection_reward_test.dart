import 'package:chessever/web/web_collection_reward.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '01020304-0506-0708-090a-0b0c0d0e0f10';
  late CollectionRewardFlow flow;
  late bool current;
  late int shown;
  final signals = <String?>[];
  late String? token;
  late VerifiedWebPass? pass;
  late Map<String, dynamic> response;
  setUp(() {
    flow = CollectionRewardFlow('viewer', polls: 1);
    current = true;
    shown = 0;
    signals.clear();
    token = null;
    pass = null;
    response = {
      'status': 'active',
      'server_now': '2026-12-17T00:00:00Z',
      'expires_at': '2026-12-17T00:10:00Z',
    };
  });
  Future<String> watch({
    bool prepare = true,
    bool switchViewer = false,
    String outcome = 'earned',
  }) => flow.unlock(
    present: (register) async {
      shown++;
      if (prepare) expect(await register('video'), id);
      return outcome;
    },
    current: () => current,
    activate: (value) => pass = value,
    onPending: () {},
    send: (body) async {
      if (body['action'] == 'prepare') {
        token = body['session_token'];
        return {'attempt_id': id};
      }
      signals.add(body['signal']);
      if (switchViewer) current = false;
      expect(body['attempt_id'], id);
      expect(body['session_token'], token);
      return response;
    },
  );
  test(
    'delayed confirmation reuses the attempt and binds the pass to its viewer',
    () async {
      final confirmed = response;
      response = {'status': 'pending'};
      expect(await watch(), 'pending');
      expect(pass, isNull);
      expect(flow.pending, isTrue);
      response = confirmed;
      expect(await watch(), 'earned');
      expect(shown, 1);
      expect(signals, ['earned', 'retry']);
      expect(token, hasLength(43));
      expect(pass!.tokenFor('viewer'), token);
      expect(pass!.tokenFor('other'), isNull);
      expect(pass!.remaining.inSeconds, inInclusiveRange(540, 600));
      expect(flow.pending, isFalse);
    },
  );
  test(
    'close alone checks the server and can recover a verified reward',
    () async {
      expect(await watch(outcome: 'dismissed'), 'earned');
      expect(signals, ['dismissed']);
      expect(pass!.tokenFor('viewer'), token);
    },
  );

  test(
    'close alone never grants a pending attempt or traps the viewer',
    () async {
      response = {'status': 'pending'};
      expect(await watch(outcome: 'dismissed'), 'unconfirmed');
      expect(pass, isNull);
      expect(flow.pending, isFalse);
    },
  );

  for (final failure in [
    'blocked',
    'load_failed',
    'module_failed',
    'offline',
    'timeout',
    'unsupported',
    'no_fill',
  ]) {
    test('propagates $failure without starting a reward', () async {
      expect(await watch(prepare: false, outcome: failure), failure);
      expect(signals, isEmpty);
      expect(flow.pending, isFalse);
      expect(pass, isNull);
    });
  }

  test(
    'failed presentation discards the attempt and allows a fresh ad',
    () async {
      expect(await watch(outcome: 'show_failed'), 'show_failed');
      expect(signals, isEmpty);
      expect(flow.pending, isFalse);
      expect(pass, isNull);
      final failedToken = token;
      expect(await watch(), 'earned');
      expect(shown, 2);
      expect(token, isNot(failedToken));
      expect(signals, ['earned']);
    },
  );

  test('client grant without an attempt cannot unlock', () async {
    expect(await watch(prepare: false), 'unavailable');
    expect(pass, isNull);
  });
  test('account changes while activating discard the reward', () async {
    expect(await watch(switchViewer: true), 'closed');
    expect(pass, isNull);
  });
  test('expired or excessive server windows fail closed', () async {
    for (final minute in ['00', '11']) {
      response['expires_at'] = '2026-12-17T00:$minute:00Z';
      expect(await watch(), 'expired');
      expect(pass, isNull);
    }
  });

  test(
    'disabled rollout preserves local tools only when explicitly allowed',
    () async {
      var local = false;
      Future<String> run(bool tool) => flow.unlock(
        present: (register) async {
          expect(await register('video'), 'local-tool');
          return 'earned';
        },
        current: () => true,
        activate: (value) => pass = value,
        grantLocalTool: tool ? () => local = true : null,
        onPending: () {},
        send: (_) async => {'status': 'disabled'},
      );
      expect(await run(false), 'unavailable');
      expect(local, isFalse);
      expect(await run(true), 'earned');
      expect(local, isTrue);
      expect(pass, isNull);
      expect(flow.pending, isFalse);
    },
  );
}
