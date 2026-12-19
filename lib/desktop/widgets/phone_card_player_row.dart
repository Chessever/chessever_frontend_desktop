import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_game_points.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/match_play_color_mark.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';

// The web app's Inter has wider numerals and initials than Android's Roboto.
// At a 176px tile this fits the same surname, initial, rating and clock.
const _gridTypeSize = 9.5;

/// The phone app's single player line above and below a board preview.
/// The caller decides the side at the top, including flipped or match boards.
class PhoneCardPlayerRow extends StatelessWidget {
  const PhoneCardPlayerRow({
    super.key,
    required this.data,
    required this.isWhite,
    required this.grid,
    required this.showEvaluationBar,
    this.locked = false,
    this.pinned = false,
    this.listPreview = false,
    this.labelBuilder,
  });

  // Only tournament and feed previews reserve a larger player link.
  // The individual game and its peek keep their existing geometry.
  static double listHeight(bool grid) => grid ? 34 : 28;
  static const gridHeight = 20.0;
  static const fullHeight = 20.0;
  static const gridGaugeWidth = 10.0;
  static const fullGaugeWidth = 20.0;

  final GameCardData data;
  final bool isWhite;
  final bool grid;
  final bool showEvaluationBar;
  final bool locked;
  final bool pinned;
  final bool listPreview;
  final Widget Function(Widget label)? labelBuilder;

  @override
  Widget build(BuildContext context) {
    final federation = desktopTableDisplayValue(
      isWhite ? data.whiteFederation : data.blackFederation,
    );
    final fideId = isWhite ? data.whiteFideId : data.blackFideId;
    final showClock = PhoneCardClock.hasClock(data, isWhite: isWhite);
    final gaugeWidth = grid ? gridGaugeWidth : fullGaugeWidth;
    final size =
        listPreview ? (grid ? 11.5 : 12.0) : (grid ? _gridTypeSize : 10.0);
    final nameStyle = DefaultTextStyle.of(context).style.copyWith(
      fontSize: size,
      fontWeight: grid ? FontWeight.w600 : FontWeight.w500,
      letterSpacing: grid ? -0.15 : 0,
      height: 1.15,
      color: kWhiteColor,
    );

    final pair = data.pairFor(isWhite: isWhite);
    final Widget label =
        pair != null
            // A consultation pair: every member with their own flag and
            // title, the last member's name the one that gives way.
            ? DesktopConsultationPairName(
              pair: pair,
              style: nameStyle,
              titleStyle: nameStyle.copyWith(
                fontWeight: FontWeight.w600,
                color: locked ? kWhiteColor70 : kLightYellowColor,
              ),
              flag: ConsultationPairFlagSize(
                width: grid ? 16 : 12,
                height: grid ? 12 : 10,
              ),
            )
            : _PlayerLabel(
              grid: grid,
              stackDetails: listPreview && grid,
              federation: federation,
              fideId: fideId,
              name: isWhite ? data.whiteName : data.blackName,
              title: desktopTableDisplayValue(
                isWhite ? data.whiteTitle : data.blackTitle,
              ),
              rating: isWhite ? data.whiteRating : data.blackRating,
              style: nameStyle,
              locked: locked,
            );
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        height:
            listPreview
                ? listHeight(grid)
                : grid
                ? gridHeight
                : fullHeight,
        child: LayoutBuilder(
          builder:
              (context, constraints) => Row(
                children: [
                  if (data.status.isFinished)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .17,
                      ),
                      child: _result(gaugeWidth),
                    )
                  else if (showEvaluationBar &&
                      data.hasStarted &&
                      data.status.isOngoing)
                    SizedBox(width: gaugeWidth),
                  if (data.matchPlayAnchorIsWhite != null) ...[
                    MatchPlayColorMark(isWhite: isWhite),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child:
                        labelBuilder?.call(
                          listPreview ? SizedBox.expand(child: label) : label,
                        ) ??
                        label,
                  ),
                  if (pinned || showClock) const SizedBox(width: 6),
                  if (pinned)
                    SvgPicture.asset(
                      SvgAsset.pin,
                      width: 12,
                      height: 12,
                      semanticsLabel: 'Pinned',
                      colorFilter: const ColorFilter.mode(
                        kpinColor,
                        BlendMode.srcIn,
                      ),
                    ),
                  if (showClock) ...[
                    if (pinned) SizedBox(width: grid ? 3 : 4),
                    // Only an unusually long hour clock on a narrow tile scales.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .42,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: PhoneCardClock(
                          data: data,
                          isWhite: isWhite,
                          grid: grid,
                          fontSize: listPreview ? size : null,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
        ),
      ),
    );
  }

  Widget _result(double gaugeWidth) {
    final label = desktopGamePointsLabel(
      data.status,
      isWhite: isWhite,
      customPoints: isWhite ? data.whiteCustomPoints : data.blackCustomPoints,
    );
    final won =
        data.status == (isWhite ? GameStatus.whiteWins : GameStatus.blackWins);
    final color =
        locked || data.status == GameStatus.draw
            ? kWhiteColor70
            : won
            ? kPrimaryColor
            : kRedColor;
    return SizedBox(
      // Give custom points (e.g. 1½) extra space instead of clipping them.
      width: gaugeWidth + (label.length - 1) * 8,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: TextStyle(
            fontSize: grid ? 13 : 12,
            height: 1,
            letterSpacing: -0.2,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Shared live and final clock for board previews and the compact pairing footer.
class PhoneCardClock extends StatelessWidget {
  const PhoneCardClock({
    super.key,
    required this.data,
    required this.isWhite,
    this.grid = false,
    this.compactPairing = false,
    this.fontSize,
  });

  final GameCardData data;
  final bool isWhite;
  final bool grid;
  final bool compactPairing;
  final double? fontSize;

  static bool hasClock(GameCardData data, {required bool isWhite}) =>
      data.hasStarted &&
      (isWhite
          ? data.whiteClockSeconds != null || data.whiteClockCentiseconds > 0
          : data.blackClockSeconds != null || data.blackClockCentiseconds > 0);

  @override
  Widget build(BuildContext context) {
    if (!hasClock(data, isWhite: isWhite)) return const SizedBox.shrink();
    final onMove =
        data.status.isOngoing &&
        data.activePlayer == (isWhite ? Side.white : Side.black);
    final ticking = onMove && data.lastMoveTime != null;
    final clock = AtomicCountdownText(
      clockSeconds: isWhite ? data.whiteClockSeconds : data.blackClockSeconds,
      clockCentiseconds:
          isWhite ? data.whiteClockCentiseconds : data.blackClockCentiseconds,
      lastMoveTime: data.lastMoveTime,
      isActive: ticking,
      style: TextStyle(
        fontSize:
            fontSize ??
            (compactPairing
                ? 11
                : grid
                ? _gridTypeSize
                : 10),
        fontWeight: grid ? FontWeight.w600 : FontWeight.w500,
        height: 1.15,
        fontFeatures: const [FontFeature.tabularFigures()],
        letterSpacing: grid ? -0.2 : 0,
        color:
            compactPairing && data.status.isFinished
                ? kWhiteColor
                : !onMove
                ? kWhiteColor70
                : compactPairing
                ? kPrimaryColor
                : kWhiteColor,
      ),
    );
    final text = ticking ? RepaintBoundary(child: clock) : clock;
    final pill = Container(
      padding: EdgeInsets.symmetric(horizontal: grid ? 4 : 6, vertical: 1),
      decoration: BoxDecoration(
        color: onMove ? kPrimaryColor.withValues(alpha: 0.12) : null,
        border: Border.all(
          color: kPrimaryColor.withValues(alpha: onMove ? 0.4 : 0),
          width: 0.7,
        ),
        borderRadius: BorderRadius.circular(grid ? 3 : 4),
      ),
      child: compactPairing ? Center(widthFactor: 1, child: text) : text,
    );
    return compactPairing
        ? MediaQuery.withNoTextScaling(child: SizedBox(height: 22, child: pill))
        : pill;
  }
}

/// Keep the same type size across a row of cards. Abbreviate given names
/// before letting the surname fade, reserving room for the rating when possible.
class _PlayerLabel extends StatelessWidget {
  const _PlayerLabel({
    required this.grid,
    required this.stackDetails,
    required this.federation,
    required this.fideId,
    required this.name,
    required this.title,
    required this.rating,
    required this.style,
    required this.locked,
  });

  final bool grid;
  final bool stackDetails;
  final String federation;
  final int? fideId;
  final String name;
  final String title;
  final int rating;
  final TextStyle style;
  final bool locked;

  // Live boards often repaint with exactly the same players. Measure each
  // string once per style, discarding estimates when a web font finishes loading.
  static final _widths = <(String, TextStyle), double>{};
  static bool _watchingFonts = false;

  static double _widthOf(String text, TextStyle style) {
    if (text.isEmpty) return 0;
    if (!_watchingFonts) {
      PaintingBinding.instance.systemFonts.addListener(_widths.clear);
      _watchingFonts = true;
    }
    final key = (text, style);
    final cached = _widths[key];
    if (cached != null) return cached;
    if (_widths.length >= 2048) _widths.clear();
    return _widths[key] = TextPainter.computeWidth(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final parts = desktopCompactPlayerNameParts(name);
    final fullName = parts.name.isEmpty ? 'Unknown' : parts.name;
    final titlePrefix = title.isEmpty ? '' : '$title ';
    final ratingSuffix = rating > 0 ? ' $rating' : '';
    final titleStyle = style.copyWith(
      fontWeight: FontWeight.w600,
      color: locked ? kWhiteColor70 : kLightYellowColor,
    );
    final ratingStyle = style.copyWith(
      color: kWhiteColor70,
      fontWeight: FontWeight.w500,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // A pin, match colour and long clock can leave only a few letters.
        // Both flag sizes (with spacing) use 20 px. Prioritize the surname.
        final showFlag =
            constraints.maxWidth >= 56 &&
            (federation.isNotEmpty || (fideId ?? 0) > 0);
        final available = constraints.maxWidth - (showFlag ? 20 : 0);
        final ratingWidth = _widthOf(ratingSuffix, ratingStyle);
        final titleWidth = _widthOf(titlePrefix, titleStyle);
        final showTitle =
            titlePrefix.isNotEmpty && available - titleWidth >= 30;
        final remaining =
            stackDetails
                ? available
                : available - ratingWidth - (showTitle ? titleWidth : 0);
        var display = fullName;
        final comma = fullName.indexOf(',');
        if (comma > 0 && _widthOf(fullName, style) > remaining) {
          // Feeds can append an alias, e.g. "Yang, Jingyun (ryan)".
          // Keep it in the accessible name, never as a stray "(." initial.
          final givenNames = fullName.substring(comma + 1);
          final initials = (stackDetails
                  ? givenNames.split('(').first
                  : givenNames)
              .split(' ')
              .where((part) => part.isNotEmpty)
              .map((part) => '${part.characters.first}.')
              .join(' ');
          final abbreviated = '${parts.lastName}, $initials';
          display =
              initials.isNotEmpty && _widthOf(abbreviated, style) <= remaining
                  ? abbreviated
                  : parts.lastName;
        }
        final showRating =
            rating > 0 &&
            (remaining >= 30 || _widthOf(display, style) <= remaining);
        return Semantics(
          excludeSemantics: true,
          label: '$titlePrefix$fullName$ratingSuffix',
          child: Row(
            children: [
              if (showFlag) ...[
                BackfilledFederationFlag(
                  federation: federation,
                  fideId: fideId,
                  width: grid ? 16 : 12,
                  height: grid ? 12 : 10,
                  borderRadius: BorderRadius.circular(2),
                ),
                SizedBox(width: grid ? 4 : 8),
              ],
              if (stackDetails)
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        display,
                        style: style,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (title.isNotEmpty || rating > 0)
                        Text.rich(
                          TextSpan(
                            children: [
                              if (title.isNotEmpty)
                                TextSpan(
                                  text: title,
                                  style: titleStyle.copyWith(fontSize: 10),
                                ),
                              if (rating > 0)
                                TextSpan(
                                  text:
                                      title.isEmpty ? '$rating' : ratingSuffix,
                                ),
                            ],
                          ),
                          style: ratingStyle.copyWith(fontSize: 10.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (showTitle)
                          TextSpan(text: titlePrefix, style: titleStyle),
                        TextSpan(text: display),
                      ],
                    ),
                    style: style,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
              if (!stackDetails && showRating)
                Text(
                  ratingSuffix,
                  style: ratingStyle,
                  maxLines: 1,
                  softWrap: false,
                ),
            ],
          ),
        );
      },
    );
  }
}
