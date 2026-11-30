// How a collection's Stripe Checkout page is opened, and how its return is
// read: the browser leaves for Checkout in the same tab and comes back to
// /collections/<slug>?purchase=…; desktop opens the system browser and comes
// back through a deep link (collection_checkout_return.dart).
export 'package:chessever/web/collection_checkout_page_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/collection_checkout_page_web.dart';
