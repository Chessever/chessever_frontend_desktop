# Browser app analytics

The Flutter document in `web/index.html` loads GA4 **G-06TRX0SNEF** once on
eligible HTTPS visits to chessever.com, including the legacy /webapp/ mount.
The retired app.chessever.com redirects to chessever.com before Flutter loads.
The legacy-app.chessever.com and uat.app.chessever.com Workers are behind Cloudflare
Access. Even after Access sign-in these hosts load no GA tag or event hooks. The Next.js receipt page keeps its own tag.
Browser analytics is separate from native Firebase and the Windows relay.

## Signed-in journeys

Once the auth gate sees a signed-in session it sets the reserved GA4
`user_id` to the lowercase hex SHA-256 of the UTF-8 string
`chessever:web:ga4:v1:<lowercase auth UUID>`. A restored session, login or
account change applies to subsequent events. Initial HTML views before
restoration are sent without an ID and never replayed. Sign-out, disposal
and guest sessions clear the setting with null. No lookup table or new
browser storage is used. The namespace is public. Anyone who knows an
account UUID can reproduce its pseudonym, so treat IDs as personal data.

For authorized support only, run this parameterized query in a trusted
admin context with the account email bound as $1. Keep results private.

```sql
select encode(sha256(convert_to('chessever:web:ga4:v1:' || id::text, 'UTF8')), 'hex')
from auth.users
where lower(email) = lower($1) and not is_anonymous and deleted_at is null;
```

Compare the result with User ID in Tag Assistant on an eligible signed-in
event. In GA4 Explore → User explorer, use Effective user ID with a reporting
identity that includes User-ID. Processing and privacy thresholds may limit
visibility. Never register the ID as a custom dimension or send an email,
email hash or raw account UUID. Prior sessions cannot be backfilled.

## Pages and privacy

The bootstrap counts one initial `page_view`, including a server-rendered
preview. `WebUrlSync` then signals committed navigation and Back/Forward.
Startup stamping, duplicate notifications, news slug corrections, automatic
event redirects and moving or flipping on the same board do not count again.
Switching tabs or selecting a different game or player can count even when
the virtual page name stays the same. Local comparison keys never enter GA.

The page name is also the destination. Examples include `home`,
`home_current`, `home_past`, `home_upcoming`, `event_games`, `event_standings`,
`game`, `analysis`, `opening_explorer`, `player_overview`, `collection_games`,
`article`, `premium` and `gift`. Static names use underscores for separators.
Unknown paths map to `other`. Virtual locations use only the mount root and
fixed page name. Titles are fixed, and the referrer is empty. Do not treat
these virtual paths as share links.

- Only explicitly listed parameter names qualify: choices made in the app
  (`tab`, `tour`, `round`, `scope`, player-page filters) and campaign tags
  (`utm_*`, `gclid`, `fbclid`). Their values stay local; only the fixed page
  name is sent, and a value the page name does not need is dropped.
- Any other name suppresses tracking, as do fragments and values with other
  encoding than a space. That covers sign-in codes, claim ids (`friend`),
  typed text (`q`, `event`, `player`, `fen`) and names nobody has listed yet.
  Add a name only when it can never hold a person, a code or typed text.
- A blocked arrival never loads the tag on that document, even if Flutter
  subsequently removes parameters. Eligibility applies to the URL delivered
  to the browser after server redirects. The Worker can already strip some
  campaign parameters before serving HTML. No analytics code rewrites URLs.
- Recheck each event for the URL, Global Privacy Control, Do Not Track and
  `ga-disable-G-06TRX0SNEF`. No generic DOM click, form or history collection.
  No raw URLs, search terms, raw IDs, names, PGN/FEN, payment fields, account
  attributes, timestamps from accounts or exception strings in payloads.
- The app uses the `ce_web` cookie prefix, host scope and the current mount
  path. Advertising consent defaults to denied. Signals, personalization,
  campaign fields and URL passthrough remain disabled.

## Event dictionary

| Area | Events and interpretation |
| --- | --- |
| Navigation | `navigation_click` for sidebar or phone menu and dock actions, `tab_select` for tab controls and cycling shortcuts, `section_select` for in-page navigation. Use the following `page_view` to see where navigation landed. |
| Search | `search_open` opens the palette, `search_submit` runs a debounced search or immediate keyboard submission, `search_result_select` activates a row, `search_no_results` means the settled palette has no matching rows. |
| Broadcast | `event_select`, `round_select`, `game_select` measure selections. `live_game_view` requires a foreground board marked live. |
| Analysis | `engine_enable` and `engine_disable` measure the toggle. `analysis_start` records a request to resume analysis, without guaranteeing engine output. `explorer_open` counts explorer page views. `game_report_generate` requires a completed report after a running state. |
| Players | `player_select` records a player action, `player_follow` and `player_unfollow` follow successful favorites changes, `ranking_filter` records ranking view or filter changes. |
| Library | `game_save`, `game_like`, `repertoire_save`, `pgn_import` and `pgn_export` follow successful app operations. `collection_open` counts opening a collection, excluding switches between its sections. |
| Sharing | `share_click` opens board sharing or requests a system share. `share_complete` requires a successful system share result. `copy_link`, `copy_pgn` and `copy_fen` measure clipboard success separately. |
| Play | `game_start` records starting a bot session, `rematch` records a replay request, `game_complete` requires a result and excludes aborts. |
| Content | `news_select` measures story selection, `article_open` counts article page views including direct arrivals, `stream_open` measures a Watch stream link. |
| Account | `sign_in_click` starts OAuth. In the initiating window a changed permanent session counts as `sign_up` if its server creation time falls inside the popup flow, otherwise `login`. Clock skew can undercount registrations. Restores and redirected callback documents do not count. `logout` follows successful sign-out. |
| Visitor gates | A signed-out visitor met the one visitor sign-in sheet (`lib/desktop/auth/visitor_gate.dart`). `visitor_gate_view` is a sheet or full-pane preview shown, `visitor_gate_dismiss` is Not now, Esc or the barrier with no account, `visitor_signup_start` is a Google or Apple tap from that gate. `placement` carries the gate's area from its fixed catalog entry (`board`, `event`, `player`, `library`, `news`, `account`, `premium`, `collection`); which action it was is never sent. Completion is the existing `login` or `sign_up`. |
| Visitor nudge | The soft "create a free account" card a signed-out visitor sees over the board after watching three distinct games (`lib/desktop/auth/visitor_nudge.dart`), at most once a day and never again after three closes. `visitor_nudge_view` is the card shown, `visitor_nudge_click` is its Create free account button, which opens the visitor sheet (then `visitor_gate_*` as above). `placement` is always `board`. Closes are not reported. |
| Setup | The website's country and favorite players popup (`lib/desktop/setup/`): `setup_view` is the popup opened, by itself after a sign-up or from the card on Home, `setup_complete` is its picks saved to an account and `setup_dismiss` is the popup closed early. A sign-in from it sends `visitor_signup_start` too. `placement` is always `account`. No country or player is sent. |
| Revenue | `premium_click` includes pricing handoffs, `paywall_view` is a paywall presentation, `plan_select` is a choice, `begin_checkout` is an app checkout attempt and `checkout_error` indicates checkout failure. Premium website checkout is outside this stream. No purchase or revenue is inferred. |
| Rewarded ads | `reward_ad_start` counts a new attempt from the web paywall. See [ad delivery](#ad-delivery) for failure events. |
| Acquisition | `download_click` measures a store or installer link. `promotion_view`, `promotion_click` and `promotion_dismiss` measure the seasonal strip. |
| Reliability | `web_app_ready` fires once after URL initialization and carries the bucketed boot timings below. `feature_error` indicates a guarded web app error and carries no error text. |
| Event loading | `event_first_board` records the first painted game card following an Events selection. `event_board_failed` records an initial event detail failure or timeout. |
| Event request timing | `event_detail_slow` records public detail fetches lasting at least three seconds. `event_detail_wait` flags shorter requests with a long wait outside the event service. |

## Ad delivery

In GA4 Explore, filter Event name to `reward_ad_` and break down Event count
by Browser and Placement (`premium` or `collection`). Checking a pending
reward does not count as another start. A single start can request a video
and then a fallback ad. The reward service first sees a request when an ad
is ready, so failures before that point have no matching server attempt.

| Event | Meaning |
| --- | --- |
| `reward_ad_session_missing` | The paywall could not confirm a signed-in session before loading an ad. |
| `reward_ad_module_failed` | The ChessEver ad player failed to load. |
| `reward_ad_blocked` | A hidden test element suggests ad filtering. |
| `reward_ad_offline` | The browser reported it was offline. |
| `reward_ad_load_failed` | The ad service failed to load or start a request. A network error and filtering can look alike. |
| `reward_ad_timeout` | The shared 15-second deadline passed while waiting for the ad service or an ad. |
| `reward_ad_unsupported` | Google Publisher Tag returned no rewarded slot for this page. |
| `reward_ad_no_fill` | Both the video and fallback slots reported empty. |
| `reward_ad_prepare_failed` | An ad was ready but ChessEver could not prepare the reward in time. |
| `reward_ad_show_failed` | The player could not open the prepared ad. |
| `reward_ad_unavailable` | No more specific failure was available. |

These events follow the existing analytics privacy checks. A browser that
blocks ads may also block GA4. Use the on-screen message in those cases.
Use the reward service's verified grants to count unlocks.

## Country rankings to Premium

Use event-scoped dimensions `entry_source` and `federation_code`, alongside
`page_name`, `source_page` and `device_layout`. Filter to
`entry_source = country_rankings`. The federation is the public FIDE code
of the ranking being read. It comes from the release's federation directory.
An unknown code is omitted. The visitor's saved country is never sent.

| Step | What to count |
| --- | --- |
| Arrived | Unique visitors with a `page_view` for `country` or `country_news`. |
| Chose Games | `tab_select` from the rankings, followed by a `page_view` for `country_games`. Count the view once. Separate visitors who land directly on Games. |
| Selected a game | `game_select` on the card or via the keyboard. A resumed selection emits no second event. |
| Saw the offer | `paywall_view` when the Premium offer appears. Members can open the board directly. |
| Started checkout | `begin_checkout` when a checkout URL is ready for the handoff. |
| Paid | The existing `purchase` on `/thank-you` after server confirmation. Deduplicate by `transaction_id`. Exclude trials and sandbox receipts. |

The first five steps use the Flutter stream (`G-06TRX0SNEF`). The receipt
uses `G-G6VZDPV2BS`. Register the source and federation dimensions for
both streams' reporting properties. The receipt change in
`chessever-web-frontend` adds those fields to an existing event only on a
matching same-tab checkout. A short-lived local checkout digest and buyer
check prevent a later, unrelated payment from inheriting the source.
No game, checkout or account identifier is added to the event.
Blocked storage, missing session information, another tab or a later trial
conversion can leave revenue unattributed.

Use compatible date ranges and compare attributed transactions with
eligible visitors by federation. The streams have separate cookies. Avoid
joining on browser session or counting a return to the game as payment.
For new subscribers, use verified first payments from authorized billing
reporting. A controlled rollout would be needed to estimate incremental lift.

## Boot timings

`web_app_ready` carries how long the boot took, as fixed buckets measured
from navigation start, never as raw numbers. Each range includes its lower
bound: `under_250ms`, `250_to_500ms`, `500ms_to_1s`, `1_to_2s`, `2_to_3s`,
`3_to_5s`, `5_to_10s`, `10_to_20s`, `20_to_60s`. A value of a minute or more
is left out.

- `boot_ttfb`: the document's first byte.
- `boot_first_frame`: Flutter's first frame.
- `boot_routed`: the arrival address routed (the moment of `web_app_ready`).
- `boot_fs`, `boot_sqlite`, `boot_supabase`: when the file store, the app
  database and Supabase were ready, timed from the start of `lib/web/web_boot.dart`.
- `boot_cache`: `warm` when the app's Wasm came from the browser cache,
  otherwise `cold`.

A boot that started in, or went to, a hidden tab sends none of them. Split
by `device_layout` and `boot_cache` when comparing releases. Each needs a
GA4 event-scoped custom dimension of the same name.

## Time to the first board

The Events directory starts a single in-memory browser timer as it opens
the selected event. The app marks arrival of the first usable Games detail
and reports once, after the first foreground game card paints. Rebuilding
the list or updating its URL to Games does not start another timer.
This measures the visitor’s wait within the app. It excludes direct arrivals,
Home shortcuts and the later time to open an individual game.

- `event_first_board` carries `board_ms` from selection to the end of the
  painted frame. When available, `detail_ms` measures the first part of that
  same interval. Subtract it from `board_ms` to estimate additional waiting
  after the event details arrived. The `board_order` dimension is
  `details_first` in that case. If a verified board appears before the
  details, the sample records `board_first` and omits `detail_ms`.
  A later response cannot produce a second board sample.
- `board_delay` groups those durations into `under_1s`, `1_to_2s`, `2_to_3s`,
  `3_to_5s`, `5_to_10s`, `10_to_20s` and `20_to_60s`. Each range includes
  its lower bound. Compare the share in the first two buckets by
  `device_layout` to track the two-second goal.
- `event_board_failed` carries `elapsed_ms` and `failure_kind` of
  `detail_timeout` or `detail_error`. It covers an initial detail failure
  only. It cannot establish a database or network cause.

The timer drops abandoned selections, hidden tabs, non-Games landings and
samples lasting a minute or more. A request without boards may never yield
either event. Use completed samples for speed comparisons and avoid treating
missing samples as failures. The hooks check browser eligibility at each stage.
They exchange fixed signals only. No event, tab, round or game identifiers,
raw timestamps, URLs or error messages are added to the existing analytics
context. Native analytics is unchanged.

## Slow event requests

Where Resource Timing is available, the browser observes foreground fetches
to the same-origin public event detail API. For calls lasting at least 3 and
under 60 seconds with a recorded response start, `event_detail_slow` sends
`elapsed_ms` for the resource, `first_byte_ms` from the start of the fetch to
the first byte, and, when present, `event_api_ms` from the existing
`event-api` Server-Timing header. The last measurement covers the outer
Worker's wait for headers from the event service. For shorter fetches,
`event_detail_wait` sends the same measurements only if the first byte took
at least one second longer than the measured service wait. Both signals
include `edge_cache` only for a reported `hit` or `miss`.

Compare the three intervals within a single observation. A long wait for the
first byte with a short upstream wait warrants checking the rest of the
request path. Browser scheduling, connection setup and time in transit can
all contribute to that difference. No URL, query, raw header text or request ID is sent. A single
visit can generate multiple observations, including retries. A canceled read
that never receives headers can have no usable measurement. An inline
response from the page's initial HTML has no separate fetch to measure.

## GA4 reporting setup

In the app property create event-scoped custom dimensions for `page_name`
(destination or current screen), `source_page` (previous screen on navigation),
`device_layout` (compact or wide), `placement` (control surface), `variant_id`
and `platform` (phone invitation). Consider marking `sign_up`, `begin_checkout` and
`download_click` as key events. Review these funnels in Explorations with
indirect steps so intervening page views are allowed.

1. Home page → event selection → game selection → analysis start.
2. Search open → result selection → player view → follow.
3. Game view → save, share request or copy link. Compare system share
   completions only for supported placements.
4. Premium click → paywall → plan selection → checkout attempt. Separate
   website handoffs from app flows. A default plan may skip selection.
5. App invitation impression → store click by variant and platform.
6. Visitor gate: `visitor_gate_view` → `visitor_signup_start` → `sign_up` or
   `login` (the last step, fired by the existing account result), split by
   `placement`. `visitor_gate_dismiss` against views gives the drop-off.
   `sign_up`/`login` only count popup sign-ins; a redirect sign-in returns to
   the same URL without a completion event.
7. Visitor nudge: `visitor_nudge_view` → `visitor_nudge_click` →
   `visitor_signup_start` → `sign_up` or `login`.
8. Setup: `setup_view` → `setup_complete`, with `setup_dismiss` as the
   drop-off.

For the loading report, use event-scoped dimensions `board_delay`,
`board_order`, `edge_cache` and `failure_kind` and numeric metrics `board_ms`, `detail_ms`, `elapsed_ms`,
`first_byte_ms` and `event_api_ms`.
These reporting definitions require separate setup in the app property.

## Phone app invitation

The phone banner calls a narrow browser hook for `app_cta_impression`,
`app_cta_click` and `app_cta_dismiss`. It accepts only the four message IDs
(`better_in_app`, `favorite_alerts`, `smoother_live_chess`, `never_miss_move`)
and the platform (`ios` or `android`). Placement is always `phone_dock`.
It checks the current URL and opt-outs again for each action. The hook
receives no route, store URL, user details or free-form message text.

Compare clicks divided by impressions per `variant_id` and platform.
A click measures a tap on Get app. It cannot confirm an install. The first
message is random, then each eligible visit advances to the next message
after an impression. Only the previous message ID and reminder deadline
are stored by the banner. Storage restrictions can reset the order.

## Consent precedent and limits

This change keeps the existing basic analytics behavior without adding
a consent UI or asserting an analytics consent grant. Review any consent
requirements separately before release.

GA still uses its standard pseudonymous client/session identifiers and analytics
cookies and may generate standard session/engagement events. This is not
cookieless or anonymous-to-Google telemetry. Google's infrastructure receives
network metadata such as IP address and user agent. No claim that this hides
all personal data from Google is intended. Fixed page fields minimize app
content disclosure, not general browser metadata.

## Required GA4 stream configuration, separate from this patch

The parent operator reports PATCH plus exact GET verification for the **new app
stream only** (`properties/495088649/dataStreams/16274291859`):

- `streamEnabled: false`
- `scrollsEnabled: false`
- `outboundClicksEnabled: false`
- `siteSearchEnabled: false`
- `videoEngagementEnabled: false`
- `fileDownloadsEnabled: false`
- `pageChangesEnabled: false`
- `formInteractionsEnabled: false`

These are enhancedMeasurementSettings. Do not confuse `streamEnabled` here
with disabling the data stream itself: explicit page views remain intentional.
The local code cannot enforce these administrative settings. Verify them again
before any future release and do not enable enhanced measurement without a new
privacy review. Automatic page/history/form/search tracking could read raw URLs
or app content regardless of our explicit page-view payload. No other stream
settings are changed by this patch or its tests.

## Verification and release gaps

Run `node --test test/web/analytics_bootstrap_test.mjs`. These tests execute the
actual inline shipped script in Node VM with instrumented browser APIs and
assert the queued commands/loader, opt-outs, origins, duplicate evaluation and
sensitive-arrival suppression. They make zero Google requests or analytics hits.
They do not substitute for the Google runtime, the Flutter app, real browser
headers/cookies, GA ingestion, or consent/legal approval. GA DebugView/Realtime
and real browser network checks require a separately authorized release or
controlled test plan; do not create production test hits from this suite.

Targeted Flutter tests cover the native no-op, navigation decisions, popup
account classification and search actions. Also run the Worker routing and
SSR tests. Production deployment, stream administration and live GA ingestion
verification require separate authorization.
