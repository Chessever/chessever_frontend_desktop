import 'dart:convert';

import 'package:crypto/crypto.dart';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// Domain separation, not a secret. Never substitute an email or a username.
String? webAnalyticsId(String? id, {required bool anonymous}) {
  if (anonymous || id == null) return null;
  final canonical = id.toLowerCase();
  if (!_uuid.hasMatch(canonical)) return null;
  return sha256
      .convert(utf8.encode('chessever:web:ga4:v1:$canonical'))
      .toString();
}
