import 'dart:async';

import 'package:flutter/widgets.dart';

/// Shows the sidebar offer until the website's Stripe promotion expires.
class WebBlackFridayOffer extends StatefulWidget {
  const WebBlackFridayOffer({
    super.key,
    required this.builder,
    this.now = DateTime.now,
  });

  static final endsAt = DateTime.utc(2026, 12, 2, 5, 59);

  final Widget Function(bool active) builder;
  final DateTime Function() now;

  @override
  State<WebBlackFridayOffer> createState() => _WebBlackFridayOfferState();
}

class _WebBlackFridayOfferState extends State<WebBlackFridayOffer> {
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    final remaining = WebBlackFridayOffer.endsAt.difference(widget.now());
    if (remaining > Duration.zero) {
      _expiry = Timer(remaining, () => setState(() {}));
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(widget.now().isBefore(WebBlackFridayOffer.endsAt));
}
