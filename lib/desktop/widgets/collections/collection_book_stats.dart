/// A book's readers and sales (partner's Sales tab): reads and stars
/// from gamebase's stats route over a chosen range, and what the book
/// earned from the app's sales RPC. Ranges are partner's presets.
library;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/repository/gamebase/collections/collection_offer.dart';
import 'package:chessever/theme/app_theme.dart';

TextStyle _noteStyle(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 12, height: 1.5);
TextStyle _headingStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 15,
  fontWeight: FontWeight.w600,
);
TextStyle _figureStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 20,
  fontWeight: FontWeight.w600,
);

@immutable
class _Range {
  const _Range(this.label, this.days);
  final String label;
  final int? days;
}

const _ranges = [
  _Range('7 days', 7),
  _Range('30 days', 30),
  _Range('90 days', 90),
  _Range('365 days', 365),
  _Range('All', null),
];

/// YYYY-MM-DD in UTC, as the stats route takes them.
String _day(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

({String from, String to}) _rangeFor(int? days) {
  final now = DateTime.now().toUtc();
  final today = DateTime.utc(now.year, now.month, now.day);
  final to = _day(today.add(const Duration(days: 1)));
  if (days == null) return (from: _day(DateTime.utc(2026)), to: to);
  return (from: _day(today.subtract(Duration(days: days - 1))), to: to);
}

/// Reads, stars and sales for one book over the chosen range.
class CollectionBookStats extends ConsumerStatefulWidget {
  const CollectionBookStats({
    super.key,
    required this.bookId,
    required this.lifetimeViews,
    required this.lifetimeStars,
    required this.enabled,
  });

  final String bookId;
  final int lifetimeViews;
  final int lifetimeStars;
  final bool enabled;

  @override
  ConsumerState<CollectionBookStats> createState() =>
      _CollectionBookStatsState();
}

class _CollectionBookStatsState extends ConsumerState<CollectionBookStats> {
  int _range = 1;
  CollectionStats? _stats;
  CollectionSalesFigures? _sales;
  bool _loading = true;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final range = _rangeFor(_ranges[_range].days);
    setState(() => _loading = true);
    CollectionStats? stats;
    try {
      stats = await ref
          .read(collectionPublisherProvider)
          .stats(widget.bookId, from: range.from, to: range.to);
    } catch (_) {
      stats = null;
    }
    CollectionSalesFigures? sales;
    try {
      sales = await ref
          .read(collectionPublisherProvider)
          .salesFor(
            widget.bookId,
            from: '${range.from}T00:00:00Z',
            to: '${range.to}T00:00:00Z',
          );
    } catch (_) {
      sales = null;
    }
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _sales = sales;
      _loading = false;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final reads = stats?.views ?? stats?.newReaders ?? widget.lifetimeViews;
    final stars =
        stats != null && _hasRange(stats) ? stats.stars : widget.lifetimeStars;
    final days = stats?.days ?? const <CollectionStatsDay>[];
    final shownDays = days.length > 31 ? days.sublist(days.length - 31) : days;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _ranges.length; i++)
              DesktopToolbarPillButton(
                label: _ranges[i].label,
                icon: i == _range ? Icons.check_rounded : Icons.circle_outlined,
                height: 28,
                tone:
                    i == _range
                        ? DesktopToolbarPillTone.primary
                        : DesktopToolbarPillTone.neutral,
                onPress:
                    !widget.enabled || i == _range
                        ? null
                        : () {
                          setState(() => _range = i);
                          _load();
                        },
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (_loading && !_loaded)
          Text('Reading the figures…', style: _noteStyle(context))
        else ...[
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _figure('Reads', '$reads'),
              _figure('Stars', '$stars'),
              _figure('Purchases', '${_sales?.purchases ?? 0}'),
              _figure('Refunds', '${_sales?.refunds ?? 0}'),
              _figure(
                'Gross',
                _sales == null
                    ? '·'
                    : formatCollectionUsd(_sales!.grossUsdCents),
              ),
              _figure(
                'Net after store fees',
                _sales == null ? '·' : formatCollectionUsd(_sales!.netUsdCents),
              ),
            ],
          ),
          if (_sales == null) ...[
            const SizedBox(height: 8),
            Text(
              'Sales figures are not available for this account yet.',
              style: _noteStyle(context),
            ),
          ],
          if (shownDays.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('By day', style: _headingStyle(context)),
            const SizedBox(height: 6),
            for (final day in shownDays.reversed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 110,
                      child: Text(day.date, style: _noteStyle(context)),
                    ),
                    Expanded(
                      child: Text(
                        '${day.views ?? day.newReaders} reads',
                        style: _noteStyle(context),
                      ),
                    ),
                    Text('${day.stars} stars', style: _noteStyle(context)),
                  ],
                ),
              ),
          ],
        ],
      ],
    );
  }

  bool _hasRange(CollectionStats stats) => stats.days.isNotEmpty;

  Widget _figure(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: _figureStyle(context)),
      Text(label, style: _noteStyle(context)),
    ],
  );
}
