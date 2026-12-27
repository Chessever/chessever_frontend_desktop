import 'dart:convert';

/// One video of a Watch library fixture, in the website's schema 1.
Map<String, Object?> watchVideoJson({
  required String path,
  required String title,
  String language = 'en',
  String languageLabel = 'English',
  String? countryCode = 'GB',
  String provider = 'youtube',
  String url = 'https://www.youtube.com/watch?v=abcdefghijk',
  String? description,
  bool live = false,
  String sessionKey = 'undated',
  String sessionLabel = 'Session date not recorded',
  String? sessionTime,
}) => {
  'path': path,
  'title': title,
  'provider': provider,
  'url': url,
  'language': {
    'code': language,
    'label': languageLabel,
    'countryCode': countryCode,
  },
  'thumbnail': null,
  'description': description,
  'live': live,
  'session': {'key': sessionKey, 'label': sessionLabel, 'time': sessionTime},
  'round': null,
};

/// One event of a Watch library fixture.
Map<String, Object?> watchEventJson({
  required String id,
  required String name,
  required List<Map<String, Object?>> videos,
  String languageContext = 'English',
  String sessionContext = 'Session dates not recorded',
}) => {
  'id': id,
  'name': name,
  'path': '/broadcast/x/$id',
  'image': null,
  'dateStart': null,
  'dateEnd': null,
  'live': videos.any((video) => video['live'] == true),
  'summary': {
    'videoCount': videos.length,
    'languageContext': languageContext,
    'sessionContext': sessionContext,
  },
  'videos': videos,
};

/// The website's `/api/watch/streams` answer.
String watchLibraryJson(
  List<Map<String, Object?>> events, {
  bool partial = false,
  bool stale = false,
  String fetchedAt = '2026-12-18T12:00:00.000Z',
}) => jsonEncode({
  'schema': 1,
  'fetchedAt': fetchedAt,
  'partial': partial,
  'stale': stale,
  'languages': [
    for (final event in events)
      for (final video in event['videos'] as List) (video as Map)['language'],
  ],
  'events': events,
});
