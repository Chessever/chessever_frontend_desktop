# Account data synced with the phone

Three features share account data with the phone app (`chessever-frontend`).
The tables and their migrations live in the phone repo; this app owns none of
them. Each sync starts from `DesktopShell`, main window only
(Raw PGN and Toby also run in detached board windows).

## Prep profiles

The Players workspace and its files are local. What defines a profile (name,
own or opponent, its Lichess / Chess.com / ChessEver sources and download
options) is also a row of `public.prep_profiles`, so this app and the phone's
My Prep hold the same profiles. Games are never uploaded; each device
downloads them. Manual PGN and Combined sources stay local.

- The rules are in `lib/desktop/services/prep_cloud_sync.dart`, byte for byte
  the phone's `lib/screens/my_prep/services/prep_cloud_sync.dart`. Change one,
  copy it, and run `test/desktop/prep_cloud_sync_test.dart` in both repos. The
  row's JSON shape is documented at the top of that file; the migration is
  the phone's `supabase/migrations/20261112120000_prep_profiles.sql`.
- This app's side is `lib/desktop/state/prep_profiles_cloud.dart`
  (`prepCloudSyncProvider`). It changes the roster only through
  `addSyncedPlayer`, `updateSyncedPlayer` and `removeSyncedAccount` on
  `PlayerWorkspaceNotifier`. Those skip access and capacity guards because
  they bring over profiles the reader already made; downloading games stays
  behind the guards.
- A profile from the phone arrives connected and not downloaded. The phone's
  own profile is the My Prep pointer (`myPrepPlayerIdProvider`).
- The phone's rolling date ranges read as all dates here and are written back
  untouched unless the reader changes the options here.
- A profile holding only imported PGN files has no row and is never written as
  an empty one. If its row already exists (same id, or the reader's own
  profile from another device) it takes that row's sources and keeps its id
  and files.
- Stop the previous account's sync (`PrepCloudSync.stop`) before starting the
  next and when the shell closes; an in-flight read then applies nothing.
- When writing a row, keep every key you do not understand (download options
  included). Never change a player's id, never delete rows (set
  `deleted_at`), and never sync before `isRosterLoaded`.

## Repertoire

Repertoire (saved openings and positions, the star, the feed's pace, band and
sort) is one list per account across the phone, this app and chessever.com.
The contract is the phone's Repertoire sync contract and migration
`supabase/migrations/20261211120000_repertoire_sync.sql`: tables
`repertoire_entries` and `repertoire_settings`, last write wins on client
`updated_at`, tombstones instead of deletes, and a push subscription the
server derives from the synced rows.

- Merge rules: `lib/desktop/repertoire/repertoire_sync_ledger.dart` (pure,
  tested in `test/desktop/repertoire_sync_ledger_test.dart`). I/O, adoption,
  realtime and timers: `repertoire_sync.dart`.
- Device lists keep the phone's keys and JSON (`my_repertoire_v1:`,
  `my_repertoire_positions_v1:`). Notifiers report saved edits through
  `repertoireLocalChangesProvider`; pulls land through `applySynced`, which
  never reports back.
- A synced account never calls `set_repertoire_alerts`; only a server without
  the sync tables falls back to it.
- The first sign-in on a device adopts the account's and every guest scope's
  entries and drops nothing. An account that was here before does not look
  again: what a visitor picked on the website's Repertoire page is added by
  `keepVisitorOpenings`, within the account's limit.
- Adding several: the opening picker's batch passes `whole` to `applyEdits`,
  so a batch over the free limit saves nothing and asks for Premium first. The
  picker follows the account while it is open.
- Undo of an add passes `undoesAdd`: it removes only the row that add wrote,
  never one another device had saved. A sync with a new add reads the account
  before it pushes, and an entry already there stays as it is.
- A row the server refuses stays on the device, is named in the status and is
  sent again when it changes or the app starts; the other rows and the pull go
  on. A replaced opening's tombstone waits with a refused replacement.
- Entries hold no colour (White or Black), here or on the phone.
- Premium: every Repertoire game is Premium (`repertoireUnionGamesOpen`,
  `repertoireEntryGamesOpen`), including a repertoire of positions only. A
  free reader sees the locked note before any game, and a link naming an
  entry lands on that note. The web paywall offers the ad pass; native
  desktop asks for Premium.
- Repertoire opens from Home's Discovery grid; it has no sidebar row or
  number shortcut. `/app/repertoire?position=<key>&eco=<code>` opens one
  entry.

## Smart Events

A smart event is a set of criteria (level, time control, live or completed,
opening) gathering the games of every current event that matches. Home's
Smart Events row and the smart event pane hold the same smart events as the
phone's My Space, in the phone's two stores.

- Kept in My Space is a pin: a `public.user_space_shortcuts` row, kind
  `smartEvent`, `target_id` the criteria key, `params.request` the favourites
  metadata without `events` and `notificationsEnabled`. Write it exactly as
  the phone's `smartEventSpaceDraft` does
  (`lib/desktop/state/smart_event_space_pins.dart`;
  `test/desktop/smart_event_space_pins_test.dart` holds a phone row). Never
  read or write other kinds. A new pin takes the top `sort_index` across all
  kinds. An edit keeps every other `params` key.
- Starred is the favourites row `smart_event:v2:<criteria>` in
  `user_favorite_events`, which is the phone's push subscription. A star made
  here writes `starAlertsOptIn: false`, because this app cannot ask the
  phone's notification question and the phone reads an unanswered ask as no.
  A row that already has an answer keeps it.
- Pin and star are independent (`lib/desktop/state/smart_event_keep.dart`).
  A new star also pins; unstarring never unpins and unpinning never unstars.
- A pin whose stored criteria differ from its `target_id` (an ECO union from
  the phone's Repertoire) is not shown, since it would open the wrong games.
- Names and levels come from
  `lib/screens/group_event/smart_event/smart_event_tiers.dart`, shared with
  the phone (Super GM 2700, GM 2500, IM 2400, FM 2300, CM 2200; floors, no
  ceilings). The event filter's "Under 2400" is named by its ceiling.
- The card (`desktop_smart_event_card.dart`, `smart_event_plate.dart`) text
  is `smartEventCardFace`, the phone's rule. A level or opening never claims
  an event count, because membership cannot see a game's rating or opening.
- The For You event filter makes a draft card; kept criteria show only their
  kept card. In the browser a signed-out visitor sees the draft, and a star or
  pin asks for an account first.

## Raw PGN and Toby switches

Both are columns of `user_engine_settings`, kept in step by
`lib/desktop/state/account_bool_sync.dart`. The device holds one copy whoever
is signed in, so `account_bool_device_record.dart` stores which account that
copy belongs to. Push a value only for the account that chose it: another
reader's value, or one chosen signed out, gives way to the account's own value
or the default.
