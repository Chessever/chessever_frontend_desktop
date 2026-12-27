import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/chat/chat_references.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('selects the chat deployment that matches the Supabase environment', () {
    expect(
      resolveChatApiBaseUrl(
        configuredUrl: '',
        supabaseUrl: 'https://odmekzlfunfocvedqusl.supabase.co',
      ),
      'https://chessever-chat-test.young-sun-69a8.workers.dev',
    );
    expect(
      resolveChatApiBaseUrl(
        configuredUrl: '',
        supabaseUrl: 'https://oelbsuggrzyqwzmvidju.supabase.co',
      ),
      'https://chessever-chat.young-sun-69a8.workers.dev',
    );
  });

  test('builds versioned client metadata for tailored app help', () {
    const context = ChatClientContext(
      platform: 'android',
      surface: 'mobile',
      formFactor: 'phone',
      appVersion: '34.7.28',
      buildNumber: '3369',
    );

    expect(context.toJson(), {
      'schemaVersion': 1,
      'platform': 'android',
      'surface': 'mobile',
      'formFactor': 'phone',
      'appVersion': '34.7.28',
      'buildNumber': '3369',
      'capabilities': ['app-help-v1', 'event-navigation-v1'],
    });
    debugIsMacAppStoreOverride = true;
    addTearDown(() => debugIsMacAppStoreOverride = null);
    expect(context.toJson()['capabilities'], contains('mac-app-store-v1'));
    expect(chatSurfaceForPlatform('web'), 'web');
    expect(chatSurfaceForPlatform('macos'), 'desktop');
    expect(
      chatFormFactor(surface: 'web', viewportWidth: 390, shortestSide: 390),
      'phone',
    );
    expect(
      chatFormFactor(surface: 'web', viewportWidth: 1440, shortestSide: 900),
      'desktop',
    );
  });

  test('distinguishes the browser app shell from website chat', () {
    const context = ChatClientContext(
      platform: 'web',
      surface: 'web',
      formFactor: 'desktop',
    );
    expect(context.toJson()['capabilities'], contains('desktop-shell-v1'));
    expect(context.toJson()['platform'], 'web');
    expect(context.toJson()['surface'], 'web');
  });

  test('restores the tournament conversation when it is still available', () {
    final conversations = [
      ChatConversation(
        id: 'latest',
        title: 'Latest chat',
        locale: 'en',
        updatedAt: DateTime.utc(2026, 8, 24),
      ),
      ChatConversation(
        id: 'tournament-chat',
        title: 'Tournament chat',
        locale: 'en',
        updatedAt: DateTime.utc(2026, 8, 23),
      ),
    ];

    expect(
      chatConversationForOpen(conversations, 'tournament-chat').id,
      'tournament-chat',
    );
    expect(chatConversationForOpen(conversations, 'missing').id, 'latest');
  });

  test(
    'normalizes unsupported HTML breaks without breaking markdown tables',
    () {
      expect(
        normalizeChatMarkdown('| Round 1 | Game A<br>Game B<br/>Game C |'),
        '| Round 1 | Game A; Game B; Game C |',
      );
      expect(normalizeChatMarkdown('First<br />Second'), 'First\nSecond');
    },
  );

  test('only permits secure external chat source links', () {
    expect(
      safeChatSourceUri('https://handbook.fide.com/chapter/D0201')?.host,
      'handbook.fide.com',
    );
    expect(safeChatSourceUri('http://example.com'), isNull);
    expect(safeChatSourceUri('javascript:alert(1)'), isNull);
    expect(safeChatSourceUri('not a url'), isNull);
  });

  test('groups tournament links with their games and keeps pending links', () {
    const references = [
      ChatReference(type: 'tournament', id: 'tour-1', label: 'Tournament 1'),
      ChatReference(type: 'tournament', id: 'tour-2', label: 'Tournament 2'),
      ChatReference(
        type: 'game',
        id: 'game-2',
        label: 'Game 2',
        tourId: 'tour-2',
      ),
      ChatReference(type: 'round', id: 'round-1', label: 'Round 1'),
      ChatReference(
        type: 'game',
        id: 'game-1',
        label: 'Game 1',
        tourId: 'tour-1',
      ),
      ChatReference(type: 'event', id: 'event-1', label: 'Pending event'),
    ];

    final groups = structureChatReferences(references);
    expect(
      groups.map((group) => group.map((reference) => reference.id).toList()),
      [
        ['tour-1', 'game-1'],
        ['tour-2', 'game-2'],
        ['round-1', 'event-1'],
      ],
    );
  });

  test('integrates verified tournament and game references into prose', () {
    const references = [
      ChatReference(
        type: 'tournament',
        id: 'tour-7',
        label: 'Norway Chess 2026',
      ),
      ChatReference(
        type: 'round',
        id: 'round-4',
        label: 'Round 4',
        tourId: 'tour-7',
      ),
      ChatReference(type: 'game', id: 'game/9', label: 'White vs Black'),
      ChatReference(type: 'event', id: 'unused', label: 'Unused Event'),
    ];

    final result = integrateChatReferences(
      'Norway Chess 2026 was won in Round 4. White – Black decided it.',
      references,
    );

    expect(
      result.markdown,
      '[Norway Chess 2026](chessever://reference?type=tournament&id=tour-7) '
      'was won in '
      '[Round 4](chessever://reference?type=round&id=round-4). '
      '[White – Black](chessever://reference?type=game&id=game%2F9) '
      'decided it.',
    );
    expect(
      result.linkedReferences.map((reference) => reference.id),
      unorderedEquals(['tour-7', 'round-4', 'game/9']),
    );
    expect(
      chatReferenceForHref(
        'chessever://reference?type=game&id=game%2F9',
        references,
      )?.id,
      'game/9',
    );
  });

  test('does not replace labels already inside markdown links or code', () {
    const references = [
      ChatReference(
        type: 'tournament',
        id: 'tour-7',
        label: 'Norway Chess 2026',
      ),
    ];
    final result = integrateChatReferences(
      '[Norway Chess 2026](https://example.com) and `Norway Chess 2026`',
      references,
    );

    expect(
      result.markdown,
      '[Norway Chess 2026](https://example.com) and `Norway Chess 2026`',
    );
    expect(result.linkedReferences, isEmpty);
  });

  test('links player aliases across name order and apostrophe variants', () {
    const references = [
      ChatReference(
        type: 'player',
        id: '36083534',
        label: 'Maurizzi, MarcAndria',
      ),
    ];
    for (final modelName in ["Marc'Andria Maurizzi", 'Marc’Andria Maurizzi']) {
      final result = integrateChatReferences(
        '$modelName leads with 2/2 points.',
        references,
      );

      expect(
        result.markdown,
        '[$modelName](chessever://reference?type=player&id=36083534) '
        'leads with 2/2 points.',
      );
    }
  });

  test(
    'links conservative player punctuation, accent, and initial aliases',
    () {
      const references = [
        ChatReference(
          type: 'player',
          id: '1',
          label: 'Vachier-Lagrave, Maxime',
        ),
        ChatReference(type: 'player', id: '2', label: 'Rapport, Richárd'),
        ChatReference(
          type: 'player',
          id: '3',
          label: 'Chithambaram, Aravindh VR.',
        ),
      ];
      final result = integrateChatReferences(
        'Maxime\u00a0Vachier Lagrave, Richard Rapport, and '
        'Aravindh V.R. Chithambaram.',
        references,
      );

      expect(
        result.markdown,
        '[Maxime\u00a0Vachier Lagrave]'
        '(chessever://reference?type=player&id=1), '
        '[Richard Rapport](chessever://reference?type=player&id=2), and '
        '[Aravindh V.R. Chithambaram]'
        '(chessever://reference?type=player&id=3).',
      );
    },
  );

  test('links repeated aliases but not substrings of longer names', () {
    const references = [ChatReference(type: 'player', id: '4', label: 'Ann')];
    final result = integrateChatReferences(
      'Anna played Ann. Ann won.',
      references,
    );

    expect(
      result.markdown,
      'Anna played [Ann](chessever://reference?type=player&id=4). '
      '[Ann](chessever://reference?type=player&id=4) won.',
    );
    expect(result.linkedReferences.single.id, '4');
  });

  test('creates a compact conversation title from the first question', () {
    expect(
      chatTitleFromQuestion('  Which   events were played last month?  '),
      'Which events were played last month?',
    );

    final longTitle = chatTitleFromQuestion(List.filled(80, 'ख').join());
    expect(longTitle.runes.length, 60);
    expect(longTitle, endsWith('…'));
  });
}
