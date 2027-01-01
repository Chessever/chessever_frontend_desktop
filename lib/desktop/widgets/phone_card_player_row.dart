import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/events/event_player_marks.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_game_points.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/match_play_color_mark.dart';
import 'package:chessever/desktop/widgets/player_form_marks.dart';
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
    this.labelBuilder,
  });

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
  final Widget Function(Widget label)? labelBuilder;

  @override
  Widget build(BuildContext context) {
    final federation = desktopTableDisplayValue(
      isWhite ? data.whiteFederation : data.blackFederation,
    );
    final fideId = isWhite ? data.whiteFideId : data.blackFideId;
    final showClock = PhoneCardClock.hasClock(data, isWhite: isWhite);
    final gaugeWidth = grid ? gridGaugeWidth : fullGaugeWidth;
    final nameStyle = DefaultTextStyle.of(context).style.copyWith(
      fontSize: grid ? _gridTypeSize : 10,
      fontWeight: grid ? FontWeight.w600 : FontWeight.w500,
      letterSpacing: grid ? -0.15 : 0,
      height: 1.15,
      color: context.chessColors.foreground,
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
                color:
                    locked
                        ? context.chessColors.secondary
                        : context.chessColors.highlight,
              ),
              flag: ConsultationPairFlagSize(
                width: grid ? 16 : 12,
                height: grid ? 12 : 10,
              ),
            )
            : _PlayerLabel(
              grid: grid,
              federation: federation,
              fideId: fideId,
              name: isWhite ? data.whiteName : data.blackName,
              title: desktopTableDisplayValue(
                isWhite ? data.whiteTitle : data.blackTitle,
              ),
              rating: EventPlayerMarks.ratingOf(
                context,
                gameId: data.id,
                tourId: data.tourId,
                fideId: fideId,
                name: isWhite ? data.whiteName : data.blackName,
                fide: isWhite ? data.whiteRating : data.blackRating,
              ),
              style: nameStyle,
              locked: locked,
              form: EventPlayerMarks.formOf(
                context,
                gameId: data.id,
                fideId: fideId,
                name: isWhite ? data.whiteName : data.blackName,
                lost:
                    data.status ==
                    (isWhite ? GameStatus.blackWins : GameStatus.whiteWins),
              ),
            );
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        height: grid ? gridHeight : fullHeight,
        child: LayoutBuilder(
          builder:
              (context, constraints) => Row(
                children: [
                  if (data.status.isFinished)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .17,
                      ),
                      child: _result(context, gaugeWidth),
                    )
                  else if (showEvaluationBar &&
                      data.hasStarted &&
                      data.status.isOngoing)
                    SizedBox(width: gaugeWidth),
                  if (data.matchPlayAnchorIsWhite != null) ...[
                    MatchPlayColorMark(isWhite: isWhite),
                    const SizedBox(width: 4),
                  ],
                  Expanded(child: labelBuilder?.call(label) ?? label),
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

  Widget _result(BuildContext context, double gaugeWidth) {
    final label = desktopGamePointsLabel(
      data.status,
      isWhite: isWhite,
      customPoints: isWhite ? data.whiteCustomPoints : data.blackCustomPoints,
    );
    final won =
        data.status == (isWhite ? GameStatus.whiteWins : GameStatus.blackWins);
    final color =
        locked || data.status == GameStatus.draw
            ? context.chessColors.secondary
            : won
            ? context.chessColors.accent
            : context.chessColors.error;
    return SizedBox(
      // Give custom points (e.g. 1½) extra space instead of clipping them.
      width: gaugeWidth + (grid ? 2 : 0) + (label.length - 1) * 8,
      child: Padding(
        // The flag starts right after this cell.
        padding: const EdgeInsets.only(right: 3),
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
  });

  final GameCardData data;
  final bool isWhite;
  final bool grid;
  final bool compactPairing;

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
            compactPairing
                ? 11
                : grid
                ? _gridTypeSize
                : 10,
        fontWeight: grid ? FontWeight.w600 : FontWeight.w500,
        height: 1.15,
        fontFeatures: const [FontFeature.tabularFigures()],
        letterSpacing: grid ? -0.2 : 0,
        color:
            compactPairing && data.status.isFinished
                ? context.chessColors.foreground
                : !onMove
                ? context.chessColors.secondary
                : compactPairing
                ? context.chessColors.accent
                : context.chessColors.foreground,
      ),
      lowSeconds:
          data.status.isOngoing ? EventPlayerMarks.lowClockOf(context) : null,
      lowColor: context.chessColors.error,
    );
    final text = ticking ? RepaintBoundary(child: clock) : clock;
    final pill = Container(
      padding: EdgeInsets.symmetric(horizontal: grid ? 4 : 6, vertical: 1),
      decoration: BoxDecoration(
        color:
            onMove ? context.chessColors.accent.withValues(alpha: 0.12) : null,
        border: Border.all(
          color: context.chessColors.accent.withValues(alpha: onMove ? 0.4 : 0),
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
    required this.federation,
    required this.fideId,
    required this.name,
    required this.title,
    required this.rating,
    required this.style,
    required this.locked,
    required this.form,
  });

  final PlayerForm? form;
  final bool grid;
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
      color:
          locked
              ? context.chessColors.secondary
              : context.chessColors.highlight,
    );
    final ratingStyle = style.copyWith(
      color: context.chessColors.secondary,
      fontWeight: FontWeight.w500,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // A pin, match colour and long clock can leave only a few letters.
        // Both flag sizes (with spacing) use 20 px. Prioritize the surname.
        final showFlag =
            constraints.maxWidth >= 56 &&
            (federation.isNotEmpty || (fideId ?? 0) > 0);
        final available =
            constraints.maxWidth -
            (showFlag ? 20 : 0) -
            (form?.pointsAboveRating == null ? 0 : 13) -
            (form?.unbeatenGames == null ? 0 : 13);
        final ratingWidth = _widthOf(ratingSuffix, ratingStyle);
        final titleWidth = _widthOf(titlePrefix, titleStyle);
        final showTitle =
            titlePrefix.isNotEmpty && available - titleWidth >= 30;
        final remaining =
            available - ratingWidth - (showTitle ? titleWidth : 0);
        var display = fullName;
        final comma = fullName.indexOf(',');
        if (comma > 0 && _widthOf(fullName, style) > remaining) {
          final initials = fullName
              .substring(comma + 1)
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
        // Beside a mark the rating yields before the surname loses a letter.
        final showRating =
            rating > 0 &&
            (remaining >= 30 && form == null ||
                _widthOf(display, style) <= remaining);
        final ratingText =
            showRating
                ? Text(
                  ratingSuffix,
                  style: ratingStyle,
                  maxLines: 1,
                  softWrap: false,
                )
                : null;
        return Semantics(
          excludeSemantics: true,
          label:
              '$titlePrefix$fullName$ratingSuffix'
              '${form == null ? '' : ', ${form!.meaning}'}',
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
              if (form case final form?)
                PlayerFormMarks(
                  form: form,
                  size: 12,
                  gap: 1,
                  leading: SizedBox(
                    height: PhoneCardPlayerRow.gridHeight,
                    child: Center(child: ratingText),
                  ),
                )
              else if (ratingText != null)
                ratingText,
            ],
          ),
        );
      },
    );
  }
}
