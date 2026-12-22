import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/shell/phone_web_home.dart';

import 'package:chessever/desktop/auth/web_auth_return_destination.dart';
import 'package:chessever/desktop/auth/web_sign_in_preview_data.dart';
import 'package:chessever/desktop/auth/web_sign_in_preview_gate.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPremiumSerif);

  test('every phone browsing workspace has one navigation owner', () {
    PhoneDockSection? section(
      TabKind kind, {
      bool home = false,
      bool chat = false,
      bool keyboard = false,
      bool playing = false,
    }) => phoneWorkspaceDockSection(
      kind,
      homeVisible: home,
      playing: playing,
      chatVisible: chat,
      keyboardVisible: keyboard,
    );
    for (final kind in TabKind.values) {
      expect(
        section(kind),
        kind == TabKind.board ? isNull : isNotNull,
        reason: kind.name,
      );
      expect(section(kind, home: true), isNull, reason: kind.name);
      expect(section(kind, chat: true), isNull, reason: kind.name);
      expect(section(kind, keyboard: true), isNull, reason: kind.name);
    }
    expect(section(TabKind.play, playing: true), isNull);
    expect(section(TabKind.tournamentDetail), PhoneDockSection.events);
    expect(section(TabKind.eventDetail), PhoneDockSection.events);
    expect(section(TabKind.userProfile), PhoneDockSection.profile);
    expect(section(TabKind.rankings), PhoneDockSection.other);
  });

  test('public Likes preview keeps one real tab without a Home work tab', () {
    final tabs = publicSignInPreviewTabsState(
      WebSignInPreviewLocation.fromUri(Uri.parse('/app/likes/week')),
    );
    expect(tabs.tabs, hasLength(1));
    expect(tabs.tabs.single.kind, TabKind.likes);
    expect(tabs.active?.kind, TabKind.likes);
    expect(tabs.isHomeVisible, isFalse);
  });
  test('public Home preview never manufactures a work tab', () {
    final tabs = publicSignInPreviewTabsState(
      WebSignInPreviewLocation.fromUri(Uri.parse('/')),
    );
    expect(tabs.tabs, isEmpty);
    expect(tabs.isHomeVisible, isTrue);
  });

  test('Home returns preserve filters and drop credentials', () {
    expect(
      safeWebAuthReturnDestination(Uri.parse('/home?tab=for-you&code=x')),
      '/',
    );
    expect(
      safeWebAuthReturnDestination(Uri.parse('/?tab=current&video=1&code=x')),
      '/?tab=current&video=1',
    );
  });

  test('Home and disabled legacy destinations use the Home preview', () {
    for (final kind in [
      TabKind.tournaments,
      TabKind.calendar,
      TabKind.howToUse,
    ]) {
      final location = WebSignInPreviewLocation.fromKind(kind);
      expect(location.title, 'Home', reason: kind.name);
      expect(location.kind, 'events', reason: kind.name);
    }
    for (final path in [
      '/',
      '/home',
      '/calendar/2026-11/example',
      '/how-to-use',
    ]) {
      final location = WebSignInPreviewLocation.fromUri(Uri.parse(path));
      expect(location.title, 'Home', reason: path);
      expect(location.kind, 'events', reason: path);
    }
    for (final path in ['/broadcast', '/calendar']) {
      final location = WebSignInPreviewLocation.fromUri(Uri.parse(path));
      expect(location.title, 'Events', reason: path);
      expect(location.kind, 'events', reason: path);
    }
  });

  test(
    'every shell kind and canonical entry route has a preview presentation',
    () {
      for (final kind in TabKind.values) {
        expect(
          WebSignInPreviewLocation.fromKind(kind).title,
          isNotEmpty,
          reason: kind.name,
        );
        expect(
          WebSignInPreviewLocation.fromUri(
            Uri.parse(desktopWebBasePath(kind)),
          ).title,
          isNotEmpty,
          reason: kind.name,
        );
      }
      expect(
        WebSignInPreviewLocation.fromUri(Uri.parse('/app/likes/week')).kind,
        'likes',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/games/XLoP8967?ply=1'),
        ).kind,
        'board',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/games/search?collection=gm'),
        ).kind,
        'games',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/databases/private-id'),
        ).kind,
        'library',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/broadcast/settings'),
        ).title,
        'Settings',
      );
      expect(
        WebSignInPreviewLocation.fromUri(Uri.parse('/analysis?editor=1')).title,
        'Board Editor',
      );
    },
  );

  test('sign-in returns to the selected event or directory on either mount', () {
    for (final prefix in ['', '/webapp']) {
      for (final destination in [
        '$prefix/events/cup/games?edition=2026&tour=open&round=R1&tab=standings&combined=1',
        '$prefix/events?filter=fide&status=past&q=London&date=2026-11-08&page=2',
      ]) {
        final url = Uri.parse(
          'https://chessever.com$destination&code=discard&access_token=discard'
          '&redirect=https://example.com#discard',
        );
        final saved = safeWebAuthReturnDestination(url);
        expect(saved, destination);
        // The OAuth callback validates the saved browser path a second time.
        expect(safeWebAuthReturnDestination(Uri.parse(saved!)), destination);
      }
    }
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('/events/cup/games?page=2&status=past&tab=standings'),
      ),
      '/events/cup/games?tab=standings',
    );
    expect(
      safeWebAuthReturnDestination(Uri.parse('/events?tour=open')),
      '/events',
    );
    expect(
      safeWebAuthReturnDestination(Uri.parse('/events-other?round=R1')),
      '/events-other',
    );
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('/events/cup/about?edition=2026&round=R1&combined=1'),
      ),
      '/events/cup/about?edition=2026',
    );
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('/events/cup/unknown?edition=2026&tour=open'),
      ),
      '/events/cup/unknown',
    );
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('//example.com/events?filter=all'),
      ),
      isNull,
    );
  });

  test(
    'return destination preserves app state without storing OAuth credentials',
    () {
      expect(
        safeWebAuthReturnDestination(
          Uri.parse(
            'https://app.chessever.com/games/XLoP8967?ply=1&flip=1&code=secret&access_token=secret#refresh_token=secret',
          ),
        ),
        '/games/XLoP8967?ply=1&flip=1',
      );
      expect(
        safeWebAuthReturnDestination(Uri.parse('/app/likes/week')),
        '/app/likes/week',
      );
      expect(
        safeWebAuthReturnDestination(Uri.parse('//another-host/path')),
        isNull,
      );
      expect(
        safeWebAuthReturnDestination(Uri.parse('javascript:alert(1)')),
        isNull,
      );
      expect(safeWebAuthReturnDestination(Uri.parse('relative/path')), isNull);
    },
  );

  test('bundled preview contains only bounded genuine public-card fields', () {
    final raw =
        jsonDecode(
              File('assets/web_preview/public_preview.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final data = WebSignInPreviewData.fromJson(raw);
    expect(data.capturedAt, isNotNull);
    const fields = {
      'gameId',
      'rank',
      'likes',
      'fen',
      'whiteName',
      'blackName',
      'whiteTitle',
      'blackTitle',
      'whiteFederation',
      'blackFederation',
      'whiteRating',
      'blackRating',
      'result',
      'event',
      'date',
    };
    for (final period in const ['today', 'week', 'month', 'year']) {
      final rows = (raw['likes'] as Map)[period] as List;
      expect(rows.length, inInclusiveRange(1, 12));
      expect(data.games(period).length, rows.length);
      for (final row in rows.cast<Map>()) {
        expect(row.keys.toSet().difference(fields), isEmpty);
        expect(
          row['likes'],
          isNull,
          reason: 'This sample must never fabricate ranking counts.',
        );
        expect(row['rank'], isNull);
      }
      for (final game in data.games(period)) {
        expect(game.card.canResolveRemoteFen, isFalse);
      }
    }
  });
}
