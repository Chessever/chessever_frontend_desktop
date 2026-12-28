import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/toby/toby_prediction.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart';

const String _positionKey = 'position-after-e4-e5';

TobyTarget _target({String positionKey = _positionKey, int plies = 2}) =>
    TobyTarget.read(
      TobyRequest(
        moves: const ['e2e4', 'e7e5', 'g1f3', 'b8c6'].take(plies).toList(),
        whiteRating: 2650,
        blackRating: 2610,
        timeControl: '40/5400+30:1800+30',
        category: 'Classical',
      ),
      positionKey: positionKey,
    );

/// Lets a test swap the view's target, as the board does on a move.
final _targetNotifier = ValueNotifier<TobyTarget>(_target());

void main() {
  setUp(() {
    tobyReadingCache.clear();
    _targetNotifier.value = _target();
  });

  test('resolveTobyTarget reads only a readable, settled, foreground '
      'position', () {
    TobyRequest request() => TobyRequest(moves: const ['e2e4']);
    TobyTarget resolve({
      bool foreground = true,
      bool previewing = false,
      bool gameOver = false,
      String? variant,
      bool castlingBlocks = false,
      bool startIsKnown = true,
    }) => resolveTobyTarget(
      foreground: foreground,
      previewing: previewing,
      gameOver: gameOver,
      variant: variant,
      positionKey: 'fen',
      startIsKnown: startIsKnown,
      request: () => castlingBlocks ? null : request(),
    );

    expect(resolve().request, isNotNull);
    expect(resolve().positionKey, 'fen');
    expect(resolve(variant: 'Standard').request, isNotNull);
    expect(resolve(variant: 'Chess960').request, isNotNull);
    expect(resolve(startIsKnown: false).idle, TobyIdleReason.variant);
    expect(resolve(castlingBlocks: true).idle, TobyIdleReason.castling);
    expect(resolve(variant: 'Atomic').idle, TobyIdleReason.variant);
    expect(resolve(previewing: true).idle, TobyIdleReason.preview);
    expect(resolve(gameOver: true).idle, TobyIdleReason.gameOver);
    expect(resolve(foreground: false).idle, TobyIdleReason.background);
  });
}
