import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';

/// Flag size for [DesktopConsultationPairName] and
/// [DesktopConsultationPairLines]. Each surface passes the size its plain
/// player flag already has.
@immutable
class ConsultationPairFlagSize {
  const ConsultationPairFlagSize({
    required this.width,
    required this.height,
    this.radius = 2,
  });

  final double width;
  final double height;
  final double radius;
}

/// Gap after a member's flag and after a member's title.
const double _kFlagGap = 5;
const double _kTitleGap = 4;

/// Space on each side of the "&" between two members.
const double _kJoinerGap = 5;

/// One consultation pair on one line: each member with their own flag and
/// title, joined by a quiet "&".
///
/// [full] tries full names first ("GM Nihal Sarin & Etan Ilfeld") and falls
/// back to short names ("GM Sarin & Ilfeld") when they do not fit. When even
/// short names overflow, the LAST member's name is clipped first, ending in
/// one period like the desktop's plain compact names, so the first member
/// stays whole and the partner never vanishes behind an ellipsis.
///
/// [onTapMember], when set, makes each member (flag, title and name) its own
/// tap target. Screen readers read [ConsultationPair.fullLabel].
class DesktopConsultationPairName extends StatelessWidget {
  const DesktopConsultationPairName({
    super.key,
    required this.pair,
    required this.style,
    this.titleStyle,
    this.flag,
    this.full = false,
    this.alignEnd = false,
    this.onTapMember,
  });

  final ConsultationPair pair;

  /// The style the surface draws a plain player's name in.
  final TextStyle style;

  /// The style the surface draws a plain player's title in; null hides
  /// titles, as on a surface that shows none.
  final TextStyle? titleStyle;

  /// The flag size the surface draws for a plain player; null hides flags.
  final ConsultationPairFlagSize? flag;

  /// Full names when they fit (roomy bars), else short names.
  final bool full;

  /// Right-aligned surfaces (the trailing block of a face-off card).
  final bool alignEnd;

  final ValueChanged<ConsultationPairMember>? onTapMember;

  /// Whether [pair] fits [maxWidth] with every member's short name whole,
  /// drawn with these [style], [titleStyle] and [flag]. For a slot that
  /// sheds flags, then titles, before it clips a name.
  static bool fitsShortNames(
    BuildContext context, {
    required ConsultationPair pair,
    required TextStyle style,
    TextStyle? titleStyle,
    ConsultationPairFlagSize? flag,
    required double maxWidth,
  }) {
    if (!maxWidth.isFinite) return true;
    final base = DefaultTextStyle.of(context).style;
    final drawn = base.merge(style);
    final drawnTitle = titleStyle == null ? null : base.merge(titleStyle);
    final joinerStyle = drawn.copyWith(
      color: (drawn.color ?? const Color(0xFFFFFFFF)).withValues(alpha: 0.55),
      fontWeight: FontWeight.w500,
    );
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text, TextStyle textStyle) {
      if (text.isEmpty) return 0;
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        maxLines: 1,
        textDirection: direction,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble();
    }

    var total = 0.0;
    for (var i = 0; i < pair.members.length; i++) {
      final member = pair.members[i];
      if (flag != null) total += flag.width + _kFlagGap;
      final title = member.title;
      if (drawnTitle != null && title != null) {
        total += measure(title, drawnTitle) + _kTitleGap;
      }
      if (i > 0) total += measure('&', joinerStyle) + _kJoinerGap * 2;
      total += measure(member.shortName, drawn);
    }
    return total <= maxWidth;
  }

  @override
  Widget build(BuildContext context) {
    final drawn = DefaultTextStyle.of(context).style.merge(style);
    final drawnTitle =
        titleStyle == null
            ? null
            : DefaultTextStyle.of(context).style.merge(titleStyle);
    final joinerStyle = drawn.copyWith(
      color: (drawn.color ?? const Color(0xFFFFFFFF)).withValues(alpha: 0.55),
      fontWeight: FontWeight.w500,
    );
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);

    double measure(String text, TextStyle textStyle) {
      if (text.isEmpty) return 0;
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        maxLines: 1,
        textDirection: direction,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final members = pair.members;
        // Everything but the names: flags, titles and joiners.
        var fixed = 0.0;
        final titleWidths = <double>[];
        for (var i = 0; i < members.length; i++) {
          final member = members[i];
          if (flag != null) fixed += flag!.width + _kFlagGap;
          final title = member.title;
          final titleWidth =
              drawnTitle == null || title == null
                  ? 0.0
                  : measure(title, drawnTitle);
          titleWidths.add(titleWidth);
          if (titleWidth > 0) fixed += titleWidth + _kTitleGap;
          if (i > 0) fixed += measure('&', joinerStyle) + _kJoinerGap * 2;
        }

        final shortNames = [for (final m in members) m.shortName];
        final candidates = <List<String>>[
          if (full) [for (final m in members) m.name],
          shortNames,
        ];
        final maxWidth = constraints.maxWidth;
        var names = candidates.last;
        List<double?> boxes = List<double?>.filled(members.length, null);
        if (!maxWidth.isFinite) {
          names = candidates.first;
        } else {
          var fitted = false;
          for (final candidate in candidates) {
            final total =
                fixed +
                candidate.fold<double>(0, (sum, n) => sum + measure(n, drawn));
            if (total <= maxWidth) {
              names = candidate;
              fitted = true;
              break;
            }
          }
          if (!fitted &&
              maxWidth - fixed < measure('M.', drawn) * members.length) {
            // Not even a letter of each member beside the flags and titles:
            // one clipped line rather than an overflowing row.
            return Semantics(
              container: true,
              label: pair.fullLabel,
              child: ExcludeSemantics(
                child: Text(
                  pair.shortLabel,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  textAlign: alignEnd ? TextAlign.end : TextAlign.start,
                  style: style,
                ),
              ),
            );
          }
          if (!fitted) {
            // Clip from the last member backwards: each earlier member keeps
            // its whole short name while a later one can still show a letter.
            final widths = [for (final n in shortNames) measure(n, drawn)];
            final minimum = measure('M.', drawn);
            var spare = maxWidth - fixed;
            final clipped = List<String>.of(shortNames);
            boxes = List<double?>.filled(members.length, null);
            // Room each member needs before the ones after it get any.
            for (var i = 0; i < members.length; i++) {
              final laterMinimum = minimum * (members.length - 1 - i);
              final room = math.max(0.0, spare - laterMinimum);
              if (widths[i] <= room) {
                spare -= widths[i];
                continue;
              }
              final cut = _singleDotPrefix(
                shortNames[i],
                room,
                (text) => measure(text, drawn),
              );
              clipped[i] = cut;
              // The last member takes whatever is left; an earlier clipped
              // member takes only what its cut needs.
              final box =
                  i == members.length - 1
                      ? room
                      : math.min(room, measure(cut, drawn));
              boxes[i] = box;
              spare -= box;
            }
            names = clipped;
          }
        }

        // The last member absorbs any rounding the measurement missed, so
        // the row never overflows: its name is the one that gives way.
        final bounded = maxWidth.isFinite;
        final children = <Widget>[];
        for (var i = 0; i < members.length; i++) {
          final member = members[i];
          final isLast = i == members.length - 1;
          if (i > 0) {
            children.add(
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: _kJoinerGap),
                child: ExcludeSemantics(child: Text('&', style: joinerStyle)),
              ),
            );
          }
          final nameText = Text(
            names[i],
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: style,
          );
          final box = boxes[i];
          Widget group = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (flag != null) ...[
                SizedBox(
                  width: flag!.width,
                  height: flag!.height,
                  child: BackfilledFederationFlag(
                    federation: member.fed ?? '',
                    fideId: member.fideId,
                    width: flag!.width,
                    height: flag!.height,
                    borderRadius: BorderRadius.circular(flag!.radius),
                  ),
                ),
                const SizedBox(width: _kFlagGap),
              ],
              if (titleWidths[i] > 0) ...[
                Text(member.title!, maxLines: 1, style: titleStyle),
                const SizedBox(width: _kTitleGap),
              ],
              if (box != null)
                SizedBox(width: box, child: nameText)
              else if (isLast && bounded)
                Flexible(child: nameText)
              else
                nameText,
            ],
          );
          final onTap = onTapMember;
          if (onTap != null) {
            group = Semantics(
              button: true,
              label: member.fullLabel,
              excludeSemantics: true,
              child: ClickCursor(
                child: GestureDetector(
                  key: ValueKey<String>(
                    'consultation-pair-member-${member.fideId ?? member.name}',
                  ),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(member),
                  child: group,
                ),
              ),
            );
          } else {
            group = ExcludeSemantics(child: group);
          }
          children.add(isLast && bounded ? Flexible(child: group) : group);
        }

        return Semantics(
          container: true,
          label: pair.fullLabel,
          child: ClipRect(
            child: Align(
              alignment:
                  alignEnd
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: Row(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        );
      },
    );
  }
}

/// The longest prefix of [text] plus one period that fits [maxWidth]; a lone
/// period when not even one letter does.
String _singleDotPrefix(
  String text,
  double maxWidth,
  double Function(String text) measure,
) {
  final characters = text.characters.toList(growable: false);
  var best = '.';
  for (var length = 1; length < characters.length; length++) {
    final candidate = '${characters.take(length).join()}.';
    if (measure(candidate) > maxWidth) break;
    best = candidate;
  }
  return best;
}

/// One consultation pair with each member on a line of their own, for a
/// slot with the height for two lines (standings identity cell). Every
/// member keeps their own flag and title; a line too long for the slot
/// ellipsizes its own name only.
class DesktopConsultationPairLines extends StatelessWidget {
  const DesktopConsultationPairLines({
    super.key,
    required this.pair,
    required this.style,
    this.titleStyle,
    this.flag,
    this.lineGap = 2,
    this.onTapMember,
  });

  final ConsultationPair pair;
  final TextStyle style;
  final TextStyle? titleStyle;
  final ConsultationPairFlagSize? flag;
  final double lineGap;
  final ValueChanged<ConsultationPairMember>? onTapMember;

  @override
  Widget build(BuildContext context) {
    final lines = <Widget>[];
    for (var i = 0; i < pair.members.length; i++) {
      final member = pair.members[i];
      final title = titleStyle == null ? null : member.title;
      Widget line = Row(
        children: [
          if (flag != null) ...[
            SizedBox(
              width: flag!.width,
              height: flag!.height,
              child: BackfilledFederationFlag(
                federation: member.fed ?? '',
                fideId: member.fideId,
                width: flag!.width,
                height: flag!.height,
                borderRadius: BorderRadius.circular(flag!.radius),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (title != null) ...[
            Text(title, maxLines: 1, style: titleStyle),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              member.name,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      );
      final onTap = onTapMember;
      if (onTap != null) {
        line = Semantics(
          button: true,
          label: member.fullLabel,
          excludeSemantics: true,
          child: ClickCursor(
            child: GestureDetector(
              key: ValueKey<String>(
                'consultation-pair-line-${member.fideId ?? member.name}',
              ),
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(member),
              child: line,
            ),
          ),
        );
      } else {
        line = ExcludeSemantics(child: line);
      }
      if (i > 0) lines.add(SizedBox(height: lineGap));
      lines.add(line);
    }
    return Semantics(
      container: true,
      label: pair.fullLabel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: lines,
      ),
    );
  }
}
