import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show loadPremiumSerif;
import 'package:chessever/theme/app_theme.dart';

/// The card the receiver opens, written as the buyer types. A printed thing:
/// white card stock with the picture on it, the same in both themes.
/// chessever.com/gift/claim and /gift/sent draw it with the same measures
/// (GiftCard.tsx in the website).
class GiftCard extends StatefulWidget {
  const GiftCard({
    super.key,
    required this.front,
    required this.to,
    required this.message,
    required this.from,
    required this.idea,
  });

  final GiftCardFront front;
  final String to;
  final String message;
  final String from;

  /// Stands in, faded, until there is a message.
  final String idea;

  static const _paper = Color(0xFFF7F9FA);
  static const _ink = Color(0xFF16232B);

  /// Unwritten words: still 4.5:1 on the paper.
  static const _faded = Color(0xFF66757F);

  /// The pictures are 288x216 art pixels.
  static const _artWidth = 288.0;

  /// The widest card with whole device pixels in its picture that fits
  /// [available], picture and margins together.
  static double widthFor(double available, double ratio) {
    final scale = math.max(
      1,
      ((available - 2 * marginFor(available)) / _artWidth * ratio).floor(),
    );
    return _artWidth * scale / ratio + 2 * marginFor(available);
  }

  static double marginFor(double available) => available < 480 ? 14 : 20;

  @override
  State<GiftCard> createState() => _GiftCardState();
}

class _GiftCardState extends State<GiftCard> {
  @override
  void initState() {
    super.initState();
    unawaited(loadPremiumSerif());
  }

  @override
  Widget build(BuildContext context) {
    final to = widget.to.trim();
    final from = widget.from.trim();
    final message = widget.message.trim();
    final light = context.chessColors.isLight;
    return LayoutBuilder(
      builder: (context, box) {
        final margin = GiftCard.marginFor(box.maxWidth);
        final width = math.min(
          box.maxWidth,
          GiftCard.widthFor(
            box.maxWidth,
            MediaQuery.devicePixelRatioOf(context),
          ),
        );
        final small = width < 480;
        TextStyle hand(double size, {bool written = true}) => TextStyle(
          fontFamily: 'InstrumentSerif',
          fontFamilyFallback: const ['Geist'],
          fontSize: small ? size * .88 : size,
          height: 1.28,
          color: written ? GiftCard._ink : GiftCard._faded,
        );
        return Align(
          alignment: small ? Alignment.topCenter : Alignment.topLeft,
          child: Semantics(
            container: true,
            label: 'The card they open',
            child: Container(
              width: width,
              padding: EdgeInsets.all(margin),
              decoration: BoxDecoration(
                color: GiftCard._paper,
                borderRadius: BorderRadius.circular(3),
                boxShadow: [
                  BoxShadow(
                    color:
                        light
                            ? const Color(0x2416232B)
                            : const Color(0x80000000),
                    blurRadius: 18,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              // Drawn over the paper, so the picture keeps whole pixels.
              foregroundDecoration:
                  light
                      ? BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: const Color(0xFFD3DEE5)),
                      )
                      : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 4 / 3,
                    child: AnimatedSwitcher(
                      duration:
                          MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                      layoutBuilder:
                          (current, previous) => Stack(
                            fit: StackFit.expand,
                            children: [
                              ...previous,
                              if (current != null) current,
                            ],
                          ),
                      child: Image.asset(
                        key: ValueKey(widget.front),
                        switch (widget.front) {
                          GiftCardFront.christmas =>
                            'assets/site_pages/gift-front-christmas.png',
                          GiftCardFront.newYear =>
                            'assets/site_pages/gift-front-new-year.png',
                          GiftCardFront.king =>
                            'assets/site_pages/gift-front-king.png',
                        },
                        fit: BoxFit.fill,
                        filterQuality:
                            widget.front == GiftCardFront.king
                                ? FilterQuality.medium
                                : FilterQuality.none,
                        semanticLabel: switch (widget.front) {
                          GiftCardFront.christmas =>
                            'Christmas at the chess café, presents at the door',
                          GiftCardFront.newYear =>
                            'Fireworks over the chess square',
                          GiftCardFront.king => 'A chess king drawn in dots',
                        },
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, small ? 18 : 24, 4, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          to.isEmpty ? 'Dear friend,' : 'Dear $to,',
                          style: hand(30, written: to.isNotEmpty),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          message.isEmpty ? widget.idea : message,
                          style: hand(24, written: message.isNotEmpty),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          from.isEmpty ? 'Your name' : from,
                          textAlign: TextAlign.end,
                          style: hand(
                            28,
                            written: from.isNotEmpty,
                          ).copyWith(fontStyle: FontStyle.italic),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'A year of ChessEver Premium',
                          style: TextStyle(
                            color: GiftCard._ink,
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
