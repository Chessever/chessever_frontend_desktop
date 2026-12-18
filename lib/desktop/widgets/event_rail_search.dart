import 'package:flutter/material.dart';

import 'package:chessever/theme/app_theme.dart';

/// Text matching for event navigation, not player identity reconciliation.
class EventRailSearch {
  EventRailSearch(String query)
    : _terms =
          _fold(
            query,
          ).split(_wordBreak).where((part) => part.isNotEmpty).toList();

  final List<String> _terms;
  bool get isEmpty => _terms.isEmpty;

  bool matches(String? label) {
    if (isEmpty) return true;
    if (label == null || label.isEmpty) return false;
    final text = _fold(label);
    return _terms.every(text.contains);
  }

  static final _wordBreak = RegExp(r"[\s,._'’/-]+");
  static final _accentMarks = RegExp(r'[\u0300-\u036f]');
  static const _groups = <String, String>{
    'àáâãäåāăą': 'a',
    'æ': 'ae',
    'çćĉċč': 'c',
    'ďđð': 'd',
    'èéêëēĕėęě': 'e',
    'ĝğġģ': 'g',
    'ĥħ': 'h',
    'ìíîïĩīĭįı': 'i',
    'ĵ': 'j',
    'ķ': 'k',
    'ĺļľŀł': 'l',
    'ñńņň': 'n',
    'òóôõöøōŏő': 'o',
    'œ': 'oe',
    'ŕŗř': 'r',
    'śŝşš': 's',
    'ß': 'ss',
    'ţťŧț': 't',
    'ùúûüũūŭůűų': 'u',
    'ŵ': 'w',
    'ýÿŷ': 'y',
    'źżž': 'z',
  };
  static final _foldedLetters = {
    for (final group in _groups.entries)
      for (final letter in group.key.split('')) letter: group.value,
  };
  static final _accented = RegExp('[${_groups.keys.join()}]');

  static String _fold(String text) => text
      .toLowerCase()
      .replaceAll(_accentMarks, '')
      .replaceAllMapped(_accented, (m) => _foldedLetters[m[0]]!);
}

class EventRailSearchMessage extends StatelessWidget {
  const EventRailSearchMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: context.chessColors.secondary, fontSize: 12),
      ),
    ),
  );
}
