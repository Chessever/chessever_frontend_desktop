# Paid collections

A collection is free, Premium, or sold (`premium_or_paid`, `paid`,
`paid_discount`). The binding contract is the phone repo's
`docs/collections-marketplace/CONTRACT.md` (`chessever-frontend`); section
numbers below refer to it.

- `premium_or_paid` (§11.1) is a sold mode Premium also opens
  (`CollectionMode.premiumReads`). A Premium member reads it and never sees
  the buy dialog: `showCollectionPurchaseDialog` re-reads the collection
  instead, and so does a `409 premium_included` or a status with
  `premium_eligible`. Others get "Buy for $X" and "Get Premium, read free".
  Labels read "$X, free with Premium". The lock treats it like Premium until
  the server's verdict arrives.
- The author's offer is the "How readers get it" block of the publish dialog
  (`collection_offer_fields.dart`), saved through
  `GET`/`PATCH /api/superadmin/collections/:id`
  (`collection_offer_publisher.dart`). Sold modes are listed only while the
  console says `paidEnabled`. The offer triple is sent only when the mode or
  a price changes, which sends a live book back to review (the dialog says
  so); a copy-only change keeps it published. Price ladder:
  `collection_price_ladder.dart` (40 tiers, $9.99 to $399.99).
- The buy dialog (§11.6) is one layout for Stripe and the Mac App Store
  (`_PurchaseLayout`). A locked collection lists its game cards (no PGN) when
  the server shows them; a tap opens the dialog.
- Every collections read sends `offers=<channel>`
  (`collection_offers_channel.dart` via `GamebaseRepository`): `stripe` in
  the browser and website downloads, `mac_app_store` in the store edition
  (check `kIsWeb` first). Gamebase hides paid collections for
  `mac_app_store` until that channel is in its `COLLECTION_SALES_CHANNELS`
  (§9). A row with no `offer` reads as before.
- The lock is `isCollectionLocked`. Free is open. Owned (detail `owned`, or
  `ownedCollectionIdsProvider`) is open in every mode. A paid collection opens
  only on the server's explicit `contentLocked: false`; Premium never opens
  it, and a missing verdict stays locked.
- Buying (Stripe) is `showCollectionPurchaseDialog` against the
  `collection-purchase` edge function (`collection_purchase_client.dart`).
  `checkout` returns a `https://checkout.stripe.com` page or nothing. Desktop
  opens it in the browser (`return_to` `desktop`, or `desktop-dev` for
  non-release builds), polls `confirm` every 3 s for up to 3 min while the
  dialog is open, and handles `<urlScheme>://billing/collection-success` and
  `/collection-cancel` in `desktop_main.dart`. The browser returns to
  `/collections/<slug>?purchase=…`, read and stripped in `web_boot.dart`
  before `WebUrlSync` starts.
- Only the server's `confirm` answer unlocks or celebrates. A return link
  carries a session id and nothing else that counts.
- Premium is only the `Chessever Subscription` entitlement
  (`subscribe_state.dart`); a collection purchase carries no entitlement.
- Mac App Store edition (§9) buys through Apple, never Stripe:
  `StoreCollectionPurchaseView`, the store's `priceString` only (no dollar
  figure anywhere: `collectionChannelShowsUsd`), and the phone's flow in
  `store_collection_purchase.dart`: `status`, `intent` (channel
  `mac_app_store`), the `mac_col_…` product via
  `MacAppStoreBilling.purchaseCollection` (never the Premium `purchase`), the
  persisted pair (`CollectionPurchaseLedger`), `claim` at 1, 2, 4, 8, 16 s,
  then the celebration. `storeCollectionPurchaseRecoveryProvider` runs once
  per permanent account and asks the server only for a persisted pair or an
  unconfirmed `mac_col_` transaction. It reads the RevenueCat SDK only when
  this Mac has bought a collection for the account or the SDK is already set
  up (`CollectionStore.sdkReady`), because reading it configures RevenueCat.
  `checkout` and `confirm` throw in the store edition; `intent`, `claim` and
  `reconcile` throw everywhere else.
- Copy and save rules (§8): a detail's `canCopy` and `canSave` allow only when
  explicitly `true`. `openCollectionGame` puts them on the board args
  (`allowGameCopy`, `allowGameSave`), which travel through copies, the rail
  and detached windows. The board reads `offersGameCopy` (Copy PGN, Save PGN
  to file, PGN in Share, rail copy) and `offersGameSave` (Like, Save to
  library). Null keeps the old rule: everything but a collection game.
- What a copy holds (§10): each game's level (`full`, `moves`, `none`) is the
  card's `copy`, else `copyRules.analysis`, else `full`, carried per game id
  in `gameCopyLevels`. `none` turns copy and save off. At `moves`, everything
  leaving the board goes through `collectionCopyPgn` / `movesOnlyPgn`
  (`lib/repository/gamebase/collections/collection_copy_pgn.dart`); the board
  keeps the full analysis. Desktop reads games with `include=pgn`, never the
  `/pgn` route, so `X-Collection-Copy` is not read here.
