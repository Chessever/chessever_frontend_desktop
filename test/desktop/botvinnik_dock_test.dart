import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/chat/chat_references.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/botvinnik_reference_router.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart';
import 'package:flutter_test/flutter_test.dart';

/// Copy under test uses no-break spaces to control wrapping; compare words.
String _words(String? text) => (text ?? '').replaceAll('\u00A0', ' ');

void main() {
  group('allowance copy', () {
    test('the exhausted notice says when sending opens, time kept whole', () {
      final now = DateTime(2026, 9, 12, 10);
      final free = botvinnikComposerNotice(
        ChatComposerAccess.exhausted,
        ChatQuotaStatus(
          limit: 37,
          used: 37,
          remaining: 0,
          isPremium: false,
          resetsAt: DateTime(2026, 9, 12, 23, 30),
        ),
        now,
      );
      expect(
        _words(free),
        'You have used all 37 messages for today. '
        'Sending opens again at 23:30.',
      );
      expect(free, contains('at\u00A023:30.'));
      expect(
        _words(botvinnikSendingOpensAgain(DateTime(2026, 9, 13, 0, 0), now)),
        'Sending opens again tomorrow at 00:00.',
      );
      expect(
        _words(botvinnikSendingOpensAgain(DateTime(2026, 9, 20, 9), now)),
        'Sending opens again on Sep 20.',
      );
    });

    test('reset labels read in local time', () {
      final now = DateTime(2026, 9, 12, 10);
      expect(
        botvinnikResetLabel(DateTime(2026, 9, 12, 23, 30), now),
        'Resets 23:30',
      );
      expect(
        botvinnikResetLabel(DateTime(2026, 9, 13, 0, 0), now),
        'Resets tomorrow 00:00',
      );
    });
  });

  group('launch contexts', () {
    test('tournament launch carries event and selected tour', () {
      final context = botvinnikTournamentScreenContext(
        eventId: 'group-1',
        eventName: 'Norway Chess 2026',
        tournamentId: 'tour-open',
        tournamentName: 'Open',
      );
      expect(context.toJson(), {
        'schemaVersion': 1,
        'screen': 'tournament',
        'eventId': 'group-1',
        'eventName': 'Norway Chess 2026',
        'tournamentId': 'tour-open',
        'tournamentName': 'Open',
      });
      expect(
        botvinnikTournamentScreenContext(
          eventId: 'group-1',
          eventName: 'Norway Chess 2026',
          tournamentId: '',
          tournamentName: ' ',
        ).toJson(),
        isNot(contains('tournamentId')),
      );
    });

    test('player launch prefers FIDE, then gamebase, then memorial id', () {
      expect(
        botvinnikPlayerScreenContext(
          playerName: 'Carlsen, Magnus',
          fideId: 1503014,
          gamebasePlayerId: 'gb-9',
        ).playerId,
        '1503014',
      );
      expect(
        botvinnikPlayerScreenContext(
          playerName: 'Tal, Mikhail',
          fideId: 0,
          gamebasePlayerId: 'gb-9',
          memorialRouteId: 'tal',
        ).playerId,
        'gb-9',
      );
      expect(
        botvinnikPlayerScreenContext(
          playerName: 'Tal, Mikhail',
          memorialRouteId: 'tal',
        ).playerId,
        'tal',
      );
    });

    test('a tournament launch names the event, then the category', () {
      String? subject(String? tournamentName) => botvinnikContextSubject(
        botvinnikTournamentScreenContext(
          eventId: 'group-1',
          eventName: 'Norway Chess 2026',
          tournamentId: tournamentName == null ? null : 'tour-1',
          tournamentName: tournamentName,
        ),
      );
      expect(subject('Norway Chess 2026 | Women'), 'Norway Chess 2026, Women');
      expect(subject('Open'), 'Norway Chess 2026, Open');
      expect(subject('Norway Chess 2026'), 'Norway Chess 2026');
      expect(subject(null), 'Norway Chess 2026');
    });
  });

  group('gates', () {
    test('suggestion rows never promise a send the account cannot make', () {
      expect(
        botvinnikSuggestionAction(ChatComposerAccess.enabled),
        BotvinnikSuggestionAction.send,
      );
      // Signed out keeps the prompt as a draft for after sign-in.
      expect(
        botvinnikSuggestionAction(ChatComposerAccess.signedOut),
        BotvinnikSuggestionAction.send,
      );
      expect(
        botvinnikSuggestionAction(ChatComposerAccess.upgradeRequired),
        BotvinnikSuggestionAction.openPlans,
      );
      expect(
        botvinnikSuggestionAction(ChatComposerAccess.exhausted),
        BotvinnikSuggestionAction.disabled,
      );
    });
  });

  group('references', () {
    test('coordinator links for game, event, tournament and round', () {
      expect(
        botvinnikReferenceDeepLink(
          const ChatReference(type: 'game', id: 'g1', label: 'A vs B'),
        ).toString(),
        'https://chessever.com/games/g1',
      );
      expect(
        botvinnikReferenceDeepLink(
          const ChatReference(type: 'event', id: 'e1', label: 'Event'),
        ).toString(),
        'https://chessever.com/broadcast/e1',
      );
      expect(
        botvinnikReferenceDeepLink(
          const ChatReference(type: 'tournament', id: 't1', label: 'Open'),
        ).toString(),
        'https://chessever.com/broadcast/t1',
      );
      expect(
        botvinnikReferenceDeepLink(
          const ChatReference(
            type: 'round',
            id: 'r1',
            label: 'Round 1',
            tourId: 't1',
          ),
        ).toString(),
        'https://chessever.com/broadcast/t1',
      );
      expect(
        botvinnikReferenceDeepLink(
          const ChatReference(type: 'round', id: 'r1', label: 'Round 1'),
        ),
        isNull,
      );
    });

    test('openings stay plain text until a destination is plugged in', () {
      const opening = ChatReference(type: 'opening', id: 'B14', label: 'B14');
      expect(const DesktopBotvinnikReferenceRouter().canOpen(opening), isFalse);

      final withSmartEvents = DesktopBotvinnikReferenceRouter(
        openingOpener: (ref, code) async {},
      );
      expect(withSmartEvents.canOpen(opening), isTrue);
      expect(
        withSmartEvents.canOpen(
          const ChatReference(type: 'opening', id: 'b14', label: 'b14'),
        ),
        isTrue,
      );
      for (final id in ['B1', 'BB14']) {
        expect(
          withSmartEvents.canOpen(
            ChatReference(type: 'opening', id: id, label: id),
          ),
          isFalse,
        );
      }
    });

    test('an unroutable reference is not linkified', () {
      const references = [
        ChatReference(type: 'opening', id: 'B14', label: 'Caro-Kann'),
      ];
      const router = DesktopBotvinnikReferenceRouter();
      final openable = references.where(router.canOpen).toList();
      final result = integrateChatReferences('The Caro-Kann held.', openable);
      expect(result.markdown, 'The Caro-Kann held.');
    });
  });

  group('shell registration', () {
    test('dock width stays inside its bounds and open asks for focus', () {
      final notifier = BotvinnikDockNotifier();
      addTearDown(notifier.dispose);
      notifier.setWidth(10);
      expect(notifier.state.width, kBotvinnikDockMinWidth);
      notifier.setWidth(5000);
      expect(notifier.state.width, kBotvinnikDockMaxWidth);
      final before = notifier.state.focusRequest;
      notifier.open();
      expect(notifier.state.open, isTrue);
      expect(notifier.state.focusRequest, before + 1);
    });
  });
}
