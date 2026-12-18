part of 'desktop_reports_pane.dart';

/// A held chip shares the category. Holding a date also pins its UTC day.
void _showReportShare(
  BuildContext context,
  ReportGameType? type, {
  DateTime? date,
}) {
  final day = date?.toUtc().toIso8601String().split('T').first;
  final link =
      Uri.https(
        'chessever.com',
        '/app/reports/${type?.key ?? 'all'}',
        day == null ? null : {'date': day},
      ).toString();
  Future<void> copy() => copyDesktopShareUrl(context, link);
  Future<void> share() async {
    final box = context.findRenderObject() as RenderBox?;
    try {
      await Share.share(
        link,
        subject: [
          'ChessEver Reports',
          reportGameTypeLabel(type),
          if (day != null) day,
        ].join(' · '),
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (_) {
      if (context.mounted) await copy();
    }
  }

  showPhoneEventSheet(context, [
    PhoneEventAction(
      icon: FIcons.share2,
      label: 'Share reports',
      onPress: () => unawaited(share()),
    ),
    PhoneEventAction(
      icon: FIcons.link,
      label: 'Copy link',
      onPress: () => unawaited(copy()),
    ),
  ]);
}

class _ReportTypeChips extends StatefulWidget {
  const _ReportTypeChips({required this.selected, required this.onSelect});
  final ReportGameType? selected;
  final ValueChanged<ReportGameType?> onSelect;

  @override
  State<_ReportTypeChips> createState() => _ReportTypeChipsState();
}

class _ReportTypeChipsState extends State<_ReportTypeChips> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    _revealSelection();
  }

  @override
  void didUpdateWidget(_ReportTypeChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _revealSelection();
  }

  // A shared category can be several widths along the horizontal strip.
  void _revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selected.currentContext;
      if (chip == null) return;
      Scrollable.of(chip, axis: Axis.horizontal).position.ensureVisible(
        chip.findRenderObject()!,
        alignment: 0.5,
        duration:
            MediaQuery.disableAnimationsOf(chip)
                ? Duration.zero
                : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    primary: false,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      spacing: 8,
      children: [for (final type in kReportGameTypeOrder) _chip(type)],
    ),
  );

  Widget _chip(ReportGameType? type) {
    final selected = widget.selected == type;
    final ink =
        selected
            ? context.chessColors.background
            : context.chessColors.foreground;
    return DesktopTooltip(
      key: ValueKey('report_type_${type?.key ?? 'all'}'),
      message:
          type?.description ??
          'Every saved report, including unclassified games.',
      child: FTappable.static(
        selected: selected,
        onPress: () => widget.onSelect(type),
        onLongPress: () => _showReportShare(context, type),
        child: Padding(
          key: selected ? _selected : null,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color:
                  selected
                      ? context.chessColors.foreground
                      : context.chessColors.panel,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              spacing: 7,
              children: [
                Icon(reportGameTypeIcon(type), size: 20, color: ink),
                Text(
                  reportGameTypeLabel(type),
                  softWrap: false,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The server pages through days, so the number of loaded games need not
/// be a complete count. Show only the date beside the fold arrow.
class _PhoneReportDay extends StatelessWidget {
  const _PhoneReportDay({
    required this.label,
    required this.date,
    required this.type,
    required this.expanded,
    required this.onToggle,
  });
  final String label;
  final DateTime? date;
  final ReportGameType? type;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
    child: Semantics(
      expanded: expanded,
      child: FTappable.static(
        onPress: onToggle,
        onLongPress:
            date == null
                ? null
                : () => _showReportShare(context, type, date: date),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: context.chessColors.foreground.withValues(alpha: .1),
            ),
          ),
          child: Row(
            spacing: 12,
            children: [
              Container(
                width: 4,
                height: 20,
                decoration: BoxDecoration(
                  color: context.chessColors.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                color: context.chessColors.foreground.withValues(alpha: .5),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Reports already group the finished games by date. Use the clocks' strip
/// for the time-control mark, event name and ECO code.
Widget _reportPairing(BuildContext context, GamesTourModel game, Widget card) {
  String known(String? raw) {
    final text = raw?.trim() ?? '';
    return text == '?' || text.toLowerCase() == 'unknown' ? '' : text;
  }

  final event = [
    known(game.eventName),
    known(game.tourName),
    known(game.tourSlug).replaceAll(RegExp('[-_]+'), ' '),
    known(game.openingName),
  ].firstWhere((value) => value.isNotEmpty, orElse: () => '');
  final eco = known(game.eco);
  if (event.isEmpty && eco.isEmpty) return card;
  final category = classifyTimeControlCategory(game.timeControl, event: event);
  final style = TextStyle(color: context.chessColors.foreground, fontSize: 12);
  return PhonePairingFooter(
    footer: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          // The native Reports list uses the lightning bolt for bullet too.
          TempoIcon(category: category == 'bullet' ? 'blitz' : category),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              event,
              style: style,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
          if (eco.isNotEmpty) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 60),
              child: Text(
                eco,
                style: style,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ],
        ],
      ),
    ),
    child: card,
  );
}
