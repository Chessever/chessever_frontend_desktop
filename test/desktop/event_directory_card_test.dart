import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 14, 18);
  test('only a fresh Current timeline can nominate an opening tour', () {
    final card = <String, dynamic>{
      'slug': 'winter-open',
      'title': 'Winter Open',
      'state': 'live',
      'groupIds': ['group'],
      'openingTourId': 'open',
    };
    EventCardData parse({
      EventPeriod period = EventPeriod.current,
      String view = 'timeline',
      Map<String, dynamic> overrides = const {},
    }) =>
        EventDirectoryPage.forPeriod(
          {
            'view': view,
            'renderedAt': now.millisecondsSinceEpoch,
            'groups': [
              {
                'title': 'Live now',
                'cards': [
                  {...card, ...overrides},
                ],
              },
            ],
          },
          period,
          now: now,
        ).groups.values.single.single;

    final original = parse();
    expect(original.openingGroupSize, 1);
    expect(parse(overrides: {'openingGroupSize': 2}).openingGroupSize, 2);
    expect(original.openingTourAt(now), 'open');
    expect(original.openingTourAt(now.add(const Duration(minutes: 1))), 'open');
    expect(
      original.openingTourAt(now.add(const Duration(milliseconds: 60001))),
      isNull,
    );
    expect(
      original.openingTourAt(now.subtract(const Duration(milliseconds: 1))),
      isNull,
    );
    for (final other in [
      EventCardData(card),
      parse(period: EventPeriod.past),
      parse(period: EventPeriod.upcoming),
      parse(view: 'legacy'),
      parse(overrides: {'slug': 'tour~winter-open~open'}),
      parse(
        overrides: {
          'groupIds': ['group', null],
        },
      ),
      parse(overrides: {'openingTourId': '../open'}),
      parse(overrides: {'openingTourId': ''}),
      for (final malformed in [null, -1, 0, 1.2, '2'])
        parse(overrides: {'openingGroupSize': malformed}),
    ]) {
      expect(other.openingTourAt(now), isNull);
    }
  });
}
