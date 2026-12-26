import 'package:chessever/desktop/panes/friend_rewards.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the contest names the prize the next friends really bring', () {
    const totals = [9, 7, 6, 5, 5, 4, 2];
    // A tie goes to whoever got there first: 5 would not do, and 6 is 4th.
    expect(nextContestPrize(totals, score: 3, rank: 7), (friends: 3, place: 4));
    expect(nextContestPrize(totals), (friends: 6, place: 4));
    // Open places.
    expect(nextContestPrize(const []), (friends: 1, place: 1));
    expect(nextContestPrize(const [2, 1]), (friends: 1, place: 3));
    // In the top five, the next place up. In 1st there is none.
    expect(nextContestPrize(const [9, 7, 6, 5], score: 5, rank: 4), (
      friends: 2,
      place: 3,
    ));
    expect(nextContestPrize(const [3, 1], score: 8, rank: 1), isNull);
    expect(contestPrizes, hasLength(5));
  });

  test('holiday and discount boundaries match the website', () {
    expect(
      HolidayPhase.at(DateTime.utc(2026, 11, 30, 23, 59)),
      HolidayPhase.before,
    );
    expect(HolidayPhase.at(DateTime.utc(2026, 12)), HolidayPhase.sale);
    expect(
      HolidayPhase.at(DateTime.parse('2026-12-31T23:58:59-06:00')),
      HolidayPhase.sale,
    );
    expect(
      HolidayPhase.at(DateTime.parse('2026-12-31T23:59:00-06:00')),
      HolidayPhase.gift,
    );
    expect(
      HolidayPhase.at(DateTime.parse('2027-01-07T23:59:00-06:00')),
      HolidayPhase.ended,
    );
  });

  test('only plain chessever.com Premium and gift links open in the app', () {
    for (final href in [
      'https://chessever.com/premium',
      'https://chessever.com/gift',
      'https://chessever.com/referrals/year-end',
      'https://www.chessever.com/gift/',
    ]) {
      expect(isInAppHolidayStripLink(Uri.parse(href)), isTrue, reason: href);
    }
    for (final href in [
      'https://chessever.com/premium?promo_code=X',
      'https://chessever.com/pricing',
      'https://example.com/premium',
      'mailto:info@chessever.com',
    ]) {
      expect(isInAppHolidayStripLink(Uri.parse(href)), isFalse, reason: href);
    }
  });

  test('only the legal pages are shown without the strip', () {
    for (final location in [
      '/privacy-policy',
      '/terms-of-use/',
      '/terms-of-use#billing',
      '/privacy-policy?source=store',
      '/app/terms-of-use',
    ]) {
      expect(isHolidayStripFree(location), isTrue, reason: location);
    }
    for (final location in ['/', '/about', '/premium', '/news/terms-of-use']) {
      expect(isHolidayStripFree(location), isFalse, reason: location);
    }
  });

  test('the winter look turns to New Year by date and ends by itself', () {
    // Local times: the look follows the visitor's own calendar.
    expect(newYearLookOn(DateTime(2026, 12, 28, 23, 59)), isFalse);
    expect(newYearLookOn(DateTime(2026, 12, 29)), isTrue);
    expect(newYearLookOn(DateTime(2027, 1, 3)), isTrue);
    expect(seasonLookOn(DateTime(2026, 12, 23)), isTrue);
    final over = DateTime.parse('2027-01-07T23:59:00-06:00');
    expect(seasonLookOn(over), isFalse);
    expect(newYearLookOn(over), isFalse);
  });
}
