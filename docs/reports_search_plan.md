<!-- Trello #1535, Phase 1 (desktop + web). Part 2 corrects Part 1; where they disagree, Part 2 wins. Prod numbers come from a read-only audit on 2026-12-21. -->

# Trello #1535 "Filtering for Reports": audit, UI plan and server contract asks

Reports search today is a player-name substring filter that runs on the device over pages already downloaded. Only report type, one UTC day and paging reach the server. The tournament view has no filter set to copy: it offers a search box and a Live toggle, and both run on the device. The full filter set therefore has to come from the `GameFilter` dialog that Library and Collections already use, plus a new database-wide RPC that does not exist yet.

I re-read every load-bearing citation below. The prod counts and query timings come from the db-shape audit; I did not re-run them. Nothing was edited, committed or built.

Desktop paths are relative to ``. Mobile paths are `origin/stable:` in `the phone repo (chessever-frontend)`, marked "M".

## 1. Audit summary

### 1.1 Tournament view: search and filters (wide desktop)

**Search, single tour** (`lib/desktop/widgets/tournament_games_view.dart:726-740`)
- The provider is written at once; the query runs after a 300 ms debounce through `gamesTourScreenProvider.searchGamesEnhanced(q.trim())`. An empty query calls `clearSearch()`.
- The matcher is `_searchGamesWorker` (`lib/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart:165-196`):
  - The whole query is lowercased and treated as one string; it is not split into words.
  - It is compared with each entry of the server-built `game.search` array. Scores: exact 120 (then stop), prefix 100, substring 80.
  - Results are sorted by score and cut to `take(20)` at `:195`, so a search can miss games.
  - There is no accent folding.

**Search, Combined section** (`lib/desktop/state/combined_tournament.dart:180-197`)
- The query is lowercased and split on whitespace.
- Every word must be a substring (AND) of one text built from: both players' name, title, federation and country code, plus the ECO and opening name.
- No accent folding and no cap.

**Live toggle**
- Widget: `DesktopLiveGamesButton(pressed, onPress, height)` (`lib/desktop/widgets/desktop_quick_list_toggles.dart:84-113`). Tooltips: "Show live games only" / "Show all games".
- Wiring: `tournament_games_view.dart:1277-1287`. Live keeps ongoing games only.
- Search and Live combine with AND, except in knockouts, where search ignores Live (tour-filters-desktop audit §4).

**Other states and controls**
- Empty and error: `TournamentGamesEmptyState({liveOnly, roundsScheduled, query, onClearSearch, onShowAll})` (`tournament_games_view.dart:4871-4880`) and `TournamentGamesLoadError(onRetry)`.
- No filter chips, no clear-all, no URL state, no shortcut to focus search.
- Search and Live live in memory only; the tournament URL carries only path, round, `tab` and `combined` (`lib/desktop/services/desktop_web_location.dart:289-310`).

**Phone width** (`isCompactWebLayout`)
- The same `TournamentGamesView` drives it. A floating `PhoneEventListFrame`/`PhoneGlassButton` labelled "Search games" swaps the header for `PhoneEventSearchBar`.
- Live becomes the menu row "Hide finished games" in the `showPhoneEventSheet` ⋮ sheet.
- No filter UI otherwise (tour-filters-phone audit §3-4).

**The full filter model lives elsewhere.**
- `showDesktopGameFilterDialog({context, currentFilter, showFormatFilter, sections})` (`lib/desktop/widgets/desktop_game_filter_dialog.dart:33-57`), with sections `timeControl, rating, eco, finish, result, year, color, format` (`:19-28`).
- Matching is `GameFilter` / `GameFilterHelper.applyFilter`, on the device (`lib/widgets/game_filter/game_filter_model.dart:325-360`, `:529-626`). All checks combine with AND, and its null rules are deliberate:
  - An unknown time control passes (`:563-571`).
  - A null year passes (`:584-588`).
  - Rating uses the average rating against inclusive min/max (`:590-593`).
  - Colour applies only when a FIDE id or name query is known (`:596-623`).
- Time-control enum: `{all, rapid, blitz, classical}`, no bullet (`:131`). Result enum: `{all, whiteWins, blackWins, draw}` (`:7`).
- `EventRailSearch` is the best existing name matcher (`lib/desktop/widgets/event_rail_search.dart:6-58`):
  - lowercases, strips U+0300–036F and folds a fixed Latin table;
  - splits on `[\s,._'’/-]+`;
  - every term must be in one label (AND).

### 1.2 Reports today

**The server query** (`lib/desktop/reports/reports_repository.dart:56-126`) reads `games`. All filters combine with AND:
- `status in ('1-0','0-1','1/2-1/2')` (`:73`, `:130`)
- `pgn like '%[\%eval %'` (`:74`)
- `pgn like '%$24%' OR pgn ilike '%chessever_annotation%'` (`:75`)
- `is_mirror = false` (`:77`)
- Optional type: `report_game_classification @> {"tags":[key]}` (`:78-82`)
- Optional day: `last_move_time >= since` (inclusive, `:83-85`) and `< until` (exclusive, `:86-88`)

**Paging**
- Keyset cursor: `or(lmt.lt.T, and(lmt.eq.T, id.gt.ID), lmt.is.null)`; an undated row continues with `lmt IS NULL AND id > ID` (`:89-104`).
- Order: `last_move_time desc` (nulls last), then `id asc`; `limit 30` (`:108-110`).
- Timeout: `.retry(enabled:false).timeout(10s)` (`:111-113`). This Dart timeout does not cancel the HTTP request.
- The cursor comes from the last raw row, even a dropped one (`:186-192`).

**Checks on the device after each page** (`mapReportRows` `:135-194`)
- `hasSavedGameReport`.
- `reportClassificationBinds`: the tag, `result == status`, and `pgnHash == md5(pgn)` (`:199-213`).
- Missed Chance scramble exclusion.
- Effect: pages can be short or empty while more remain.

**State** (`lib/desktop/reports/reports_providers.dart`)
- `reportsGameTypeProvider` and `reportsDateProvider` are global `StateProvider`s (`:13`, `:16`).
- `reportsPaginationProvider` watches both (`:62-80`). The first-page cache is used only for All with no date (`:68`).
- The notifier turns a day into a UTC window `[d, d+1)` (`:203-218`), dedups by id, and throws if the cursor did not move.
- Client-side re-sort: by UTC day, then average rating with an 1800 fallback, then id (`:85-127`).

**Search** (`lib/desktop/panes/desktop_reports_pane.dart`)
- `_query` is widget state (`:75`, `:116-131`).
- Matching (`:200-222`): `'${white.name} ${black.name}'.toLowerCase().contains(query.toLowerCase())`.
  - Case-insensitive, but no accent folding and no word split, so "magnus carlsen" does not find "Carlsen, Magnus".
  - The substring can span the space between White's and Black's names.
  - Player names only.
- **It covers only loaded pages.** `_scheduleLoadCheck` (`:181-198`) loads more when the filtered `_days` is empty or the reader is within 900 px of the end (`:43`).
  - A search with no hits downloads every report, 30 rows with full PGN at a time (about 81k rows, roughly 2,700 requests).
  - A search with hits stops loading once the screen fills, so older hits stay hidden.
  - The final message admits this: "Every loaded report was searched by player name" (`:441`).
- The search is not debounced, not in the URL and not sent to the server.

**Other places that depend on loaded pages**
- The wide `_DayHeader` count is the loaded count (`:575`).
- The "Today" label builds a UTC date from the local `now` (`:601`), so it can be off by one day near midnight.
- Keyboard scope id is `'reports-$tabId-${type}'` (`:488`). Enter opens `allShown`, the loaded cards only (`:493`).

**Paywall**
- The list has no gate.
- Opening a card goes through `requireDesktopAction(kReportsViewAccessContext)` (`lib/desktop/reports/reports_open.dart:23-28`, `:46-51`).
- In the browser it always requires Premium (`lib/desktop/auth/desktop_access_decision.dart:350-352`). Native desktop keeps the lifetime allowance.

**Global search shortcut**
- The shell maps Cmd+F and Ctrl+F to `DesktopGlobalSearchIntent` (`lib/desktop/shell/desktop_shell.dart:801-804`) and re-applies them after pane keymaps (`:939-948`).
- `handleDesktopShellSearchKeyEvent` handles **any F with Ctrl or Meta, Shift included** (`:1739-1757`). The reserved set is defined at `:1806-1812`.
- So Reports must not bind Cmd/Ctrl+F or Cmd/Ctrl+Shift+F.

### 1.3 Desktop vs mobile Reports

| Area | Mobile (M) | Desktop / web |
|---|---|---|
| Server query | Same predicates, order and cursor (M `lib/screens/for_you/discovery/data/discovery_repository.dart:281-329`) | `reports_repository.dart:66-113`; omits `lichess_id` (`:230-231`) |
| Timeout | `retry(requestTimeout:10s)`, which cancels the request | `Future.timeout(10s)`, which leaves the request running (`:113`) |
| Search | `'${w} ${b}'.toLowerCase().contains(q)`, loaded pages only (M `reports_screen.dart:58-61`, `:180-190`) | Identical matcher (`desktop_reports_pane.dart:200-222`) |
| Filters | None. M `test/reports_search_test.dart:285-293` asserts "Reports has no filters" | Type plus a date taken only from a link; "Show all dates" pill (`:250-268`, `:381-405`) |
| Type and date state | `StateProvider.autoDispose`, set through overrides | Global providers, stored in Back/Forward history (`desktop_web_location.dart:529-530`, `:664-667`) |
| Incoming link | Strict: `/app/reports/<all\|key\|retired>`, only `date`, strict date, repeated or empty keys rejected (M `lib/services/app_destination.dart:195-201`, `:372-386`, `:576-581`) | Lenient: `fromKey` trims and lowercases, `DateTime.tryParse`, other keys ignored (`desktop_web_navigation.dart:372-383`) |
| Share | Long press, `reportsShareUri` | Phone width only (`phone_reports.dart:4-47`); wide has no share |
| Paywall | Every open needs Premium | Web needs Premium; native keeps the allowance |
| Day count | Date only | Wide shows the loaded count (`:575`) |

### 1.4 Reports web URL today

**Write** (`desktop_web_location.dart:357-369`): `/app/reports` or `/app/reports/<key>`, plus `?date=YYYY-MM-DD`. All plus a day is written `/app/reports?date=…`, which the phone rejects (M `app_destination.dart:236`, `:373`).

**Read** (`desktop_web_navigation.dart:372-383`)
- Type: `ReportGameType.fromKey` (case-insensitive; unknown or retired keys open All).
- Date: lenient `DateTime.tryParse`, truncated to a UTC day.
- Every other key is ignored.

**History**
- Every change inside Reports replaces the history entry (`desktop_web_location.dart:815`).
- Reports is not in `_usesCanonicalPath` (`lib/web/web_url_sync.dart:185-192`). The arrival address is therefore pinned verbatim (`:345-354`), so invalid keys stay in the address bar.

**Model to follow:** `DatabaseGameSearch.toQueryParameters` / `fromQueryParameters` (`lib/desktop/state/database_game_search.dart:281-334`):
- each key is validated on its own;
- defaults are omitted;
- `queryKey` gives a stable key (`:336-344`).

---

## 2. UI plan

### 2.1 State model (shared, pure Dart)

Add `ReportsQuery` (new `lib/desktop/reports/reports_query.dart`) as an immutable value with `==` and `queryKey`. Fields:
- `type`: one `ReportGameType`, or a multi-select set, depending on open question Q5
- `q`: text, trimmed, at most 100 runes
- `fideId`: chosen player, `int?`
- `color`: `{any, white, black}`, only valid with a player
- `result`: a set of `{white, black, draw}`, or player-relative `{win, loss, draw}` when a player is set
- `tc`: a set of `{standard, rapid, blitz}`
- `eco`: a normalized grammar string
- `eloMin`, `eloMax`
- `from`, `to`: inclusive UTC days
- `date`: one UTC day, the legacy share form

How it wires in:
- `ReportsQuery` replaces the pane's `_query`. It sits beside or replaces `reportsGameTypeProvider` / `reportsDateProvider` as one `reportsQueryProvider`.
- `reportsPaginationProvider` watches it. The first-page cache is used only when the query `isDefault`.
- The file is shared byte for byte with the phone, the same rule as `consultation_pairs.dart`.

**Can be built before the RPC exists:** the value object, the URL codec, the providers, all widgets, the debounce, the chips, every state and every test against a fake repository.

### 2.2 Wide desktop layout (`PageScaffold`, `desktop_reports_pane.dart:313-363`)

**Controls row, left to right**
1. `_ReportTypeTabs`: keep as is.
2. **`DesktopGameFilterButton(filter, onPress, activeCountOverride)`**: accent count badge and the tooltip "N active game filters". It opens `showDesktopGameFilterDialog(sections: {timeControl, rating, eco, result, color})` and edits a draft that applies on Apply. That is the dialog's existing behaviour, so there is no per-keystroke server load.
3. `GameViewModeToggle`.
4. Refresh (`DesktopSegmentIconButton`).
5. `search:`: **`DesktopSearchField`** (the same class as the tournament Games tab).
   - Hint: "Search players, FIDE ID or event". It must state exactly what the server matches.

**Dialog gaps to fix in the shared dialog, so every surface benefits**
- **Bullet:** `GameTimeControlFilter` has no bullet (`game_filter_model.dart:131`). That matches the FIDE three-list rule, so map classical to `standard`.
- **ECO ranges:** `EcoCodeInputFormatter` blocks ranges and lists. Widen it to the `_ecoPattern` grammar (`database_game_search.dart:91-96`).
- **Year vs date range:** Year is meaningless for reports (they span July to December 2026). Leave Year out, and add a `dateRange` section built from the existing range primitives.
- **Keyboard:** `_FilterChipButton` is a `GestureDetector` and cannot be reached by keyboard. Make it focusable.
- **Colour:** show Colour only when a player is chosen (FIDE id). Otherwise grey it out with the hint "Pick a player first".
- **Mobile parity:** the phone `GameFilter` set is wider (finish, online, tournament type). Leave those out for Reports unless the RPC supports them; see Q4.

**Player picker**
- Typing in search calls `playerSearchProvider` (2 characters minimum, 180 ms; the pattern of `DesktopExplorerFilters` in `desktop_explorer_filters.dart:680-760`). It offers "Player: Carlsen, Magnus (1503014)" suggestions.
- Choosing one sets `fideId` and turns into a chip; the text query is cleared.
- Free text stays a name, event or opening search.

**Active-filter chip row** under the toolbar, in the slot the date pill already uses (`:383-405`, `:388`)
- One **`DesktopToolbarPillButton(tone: primary, icon: FIcons.x, tooltip: 'Remove <filter>')`** per active value, each wrapped in `DesktopKeyboardAction`. This is the same primitive as `DesktopLiveGamesButton` and the existing `reports_clear_date` pill.
- Chip labels: "Player: Carlsen, Magnus · White", "Rapid, Blitz", "Avg 2400–2700", "ECO B90–B99", "White wins", "Oct 1 – Oct 31".
- **`ClearDesktopGameFiltersButton`** ("Clear all") appears when 2 or more chips are active. It clears q, player, every filter and the date, and keeps the type (the type is a tab, not a chip).
- The folded bar (`collapsedTrailing`, `:350-361`) keeps `_CollapsedReportType` plus one "N filters" pill. Its ✕ clears all.

**Debounce**
- 300 ms after typing pauses, matching `_runSearch`. Enter commits at once.
- 1 character: no server query (a 1-letter substring matches nearly everything).
- Digits only, 4 to 10 of them: treat as a FIDE id.
- A new query supersedes the old one through the notifier's `_request` counter. The previous results stay on screen at reduced opacity until the first page arrives, the same idea as `_lastStableGrouped`.

**States, replacing `:405-455`**

| State | What shows |
|---|---|
| Initial load | `_Spinner` |
| Re-query | Stale list kept, plus a busy indicator on the toolbar Refresh button |
| No results | "No reports match …" with the active chips summarised, and **Clear search** and/or **Clear filters**. Layout follows `TournamentGamesEmptyState`, whose `liveOnly` copy does not fit Reports, so keep `_Message` |
| Error | `_Message` with Retry |
| Type filter unavailable | Keep "Show all reports" |
| Search RPC missing (PGRST202 or 42883) | "Search isn't available yet", with **Clear search and filters**. Never fall back to searching loaded pages |
| End of list | `_ListEnd` "No more reports". With any filter active: "End of results" |

- Remove the "Looking through older reports" message and the rule that keeps loading while nothing matches (`:191-195`).
- Day header count: show it only if the RPC returns per-day counts (Q8). Otherwise drop it, as phone width already does (`phone_reports.dart:151-152`).

**Keyboard**
- Do not bind Cmd/Ctrl+F or Cmd/Ctrl+Shift+F; the shell owns all of them (`desktop_shell.dart:1739-1757`, `:1806-1812`).
- Search is reached by Tab, or the folded bar's search button (`PageScaffold.searchFocus`).
- Optionally add `/` to focus search when no text field has focus. No pane uses `/` today (grep found no `LogicalKeyboardKey.slash`).
- Escape clears the field (`desktop_search_field.dart:143`). The chips are keyboard actions.
- `DesktopGameKeyboardFocus.scopeId` must include `query.queryKey` (`:488`), so a new query resets the selection.
- Regression test: global search opens from inside the Reports search field and the filter dialog.

**Paywall**
- Browsing, searching and filtering stay free, as the list is today.
- Opening a card keeps `requireDesktopAction` (web: Premium).
- The board's previous/next must page through the server query instead of the loaded `allShown`: pass a continuation (`routeGamesContinuation`, `tournament_games_view.dart:3447`) that calls the same RPC with the cursor.

### 2.3 Phone-width web (`PhoneDiscoveryPage`, `desktop_reports_pane.dart:282-310`)

- **Search:** keep the floating "Search reports" glass button and the `PhoneEventSearchBar` swap. This already matches the event Games tab. Use the same debounce and the same player suggestions, shown as a list under the field.
- **Filter button:** `searchTrailing: PhoneEventButton(label: 'Filters', icon: Icon(FIcons.slidersHorizontal))`, accent-coloured when active. This is the Library pattern (`lib/desktop/panes/phone_library_games.dart`, `PhoneEventButton` + `slidersHorizontal` + `searchTrailing: filters`).
  - It opens the same `showDesktopGameFilterDialog`, which does not adapt to compact widths, or a `showPhoneEventSheet` body as Likes does (`phone_my_likes.dart:44-86`).
  - Pick the sheet for phone; the dialog section widgets are reused inside it.
- **`controls`:** `_ReportTypeChips`, then a horizontal scrolling row of the same 44 px `DesktopToolbarPillButton` chips (the date pill already does this, `:250-268`), ending in "Clear all".
- `resetKey` (`PhoneDiscoveryPage.resetKey`) = `query.queryKey`.
- **Share:** `_showReportShare` (`phone_reports.dart:4-47`) must build its link from `reportsQueryUri`, so a shared link carries the filters.

### 2.4 Web URL and deep links

**Path**
- `/app/reports` when the query is entirely default.
- Otherwise `/app/reports/<type.key|all>?…`. Always writing `all` with a query fixes the bare `/app/reports?date=` form.

**Query keys** in a fixed order, omitted at their defaults, never empty, never repeated (the phone rejects repeats, M `app_destination.dart:195-196`), lists comma-joined:

| Key | Meaning | Parse rule; invalid value |
|---|---|---|
| `q` | Trimmed text, at most 100 runes | Blank is omitted |
| `player` | Positive FIDE id | Must match `^\d{1,10}$` and be > 0; else dropped |
| `color` | `white` or `black` | Kept only with `player` |
| `result` | `white,black,draw` (absolute) or `win,loss,draw` (only with `player`) | Unknown words dropped; all three selected = omitted |
| `tc` | `standard,rapid,blitz`; `classical` accepted as an alias of `standard` | All three = omitted |
| `eco` | `_ecoPattern` grammar, uppercased, whitespace stripped | Non-matching value dropped |
| `elo` | `lo-hi`, either end open (as in `web_event_filters.dart:36-45`) | Clamped 0–3500, no rounding to 50, swapped if reversed |
| `from`, `to` | Inclusive UTC days | Strict `_validDate` (regex plus ISO round-trip, M `:576-581`); swapped if reversed; ignored when `date` is set |
| `date` | Legacy single day | Same strict check |
| `types` | Only if the type becomes multi-select (Q5) | — |

**Round-trip**
- `parseReportsQuery(Uri)` and `reportsQueryUri(ReportsQuery)` are pure Dart, and `parse(uri(x)) == x`.
- Each key is validated on its own; one invalid key never voids the others. Unknown keys are dropped.
- The type key: decide one rule shared by both apps. Recommendation: case-insensitive, and unknown or retired keys open All, as desktop does today. The phone must relax its exact match to agree.

**Wiring**
- Write: `desktop_web_location.dart:357-369`.
- Read: `desktop_web_navigation.dart:372-383`.
- Back/Forward capture and restore: `:529-530`, `:664-667`.
- Keep "replace, don't push" for Reports (`:815`). Write `q` only after the debounce, so history is not churned on each keystroke.
- Add Reports to `_usesCanonicalPath` (`web_url_sync.dart:185-192`), so arrival rewrites to the normalized address.

**Desktop OS links:** `desktop_attachment_location.dart:100` already keeps the query, and the link flows into the same parser. Add tests next to `test/desktop/desktop_attachment_location_test.dart:234-259`.

**Phone:** extend M `app_destination.dart:372-386` from `only({'date'})` to the new key set, through the shared parser. Older phone builds will open filtered links as the in-app web page.

**Optional:** widen `web_worker/page_ssr.js:96` to `[a-z0-9_-]+` so underscore type keys get share metadata. Do not forward the filter keys to SSR.

### 2.5 Build order

1. **Before the RPC exists:**
   - `ReportsQuery` plus the codec and tests;
   - providers;
   - chips, dialog sections, the phone sheet and debounce;
   - URL wiring and canonical rewrite;
   - states;
   - fake-repository widget tests.

   Until the RPC exists, the new controls stay hidden behind a capability probe (PGRST202 means hide them). Type and date keep working.
2. **When the RPC lands:**
   - swap `ReportsRepository.fetchPage` to the RPC;
   - delete the search-paging loop;
   - add the board continuation;
   - run the verification matrix.

---

## 3. Contract asks for the shared server RPC

**Name:** `search_report_games`. `STABLE`, `SECURITY INVOKER`, executable by `anon` and `authenticated`.

**Return shape:** prefer **`RETURNS SETOF games`**. Then PostgREST embedding (`tours!games_tour_id_fkey(...)`, `group_broadcasts!...`) and the existing column list (`reports_repository.dart:232-266`) keep working through `.rpc(...).select(...)`. Otherwise every column must be returned flat.

### 3.1 Parameters

**All are optional. Null means the filter is off. Every active filter combines with AND.**

| Param | Type | Semantics |
|---|---|---|
| `p_q` | text | Fold with lower + accent fold. Use the same table as `EventRailSearch._groups` (`event_rail_search.dart:22-51`) plus a combining-mark strip, as an `IMMUTABLE` SQL function, because `unaccent` is not installed. Tokenize on `[\s,._'’/-]+` and drop empty tokens. **A game matches if every token is a substring of the folded White name, or every token is in the folded Black name**, which makes "Last, First" order irrelevant. Optionally, every token in the folded event or section name (Q2). Do not allow tokens split across White and Black; or define the "A vs B" syntax explicitly (Q2). Fewer than 2 characters in total means no filter. Not `games.search @>`: per the db-shape audit, `search` is `[name, white, black]` whole strings, so `@>` is whole-element equality |
| `p_fide_id` | bigint | `player_fide_ids @> ARRAY[p_fide_id]`. This catches every spelling of one person (250 ids appear under more than one name) |
| `p_color` | text `white\|black` | Needs `p_fide_id`: that player's FIDE id is on that side (`(players->0->>'fideId')::bigint = p_fide_id` for White). Error if given without `p_fide_id` |
| `p_results` | text[] ⊆ `{'1-0','0-1','1/2-1/2'}` | OR within the set (`status = ANY`). Decide whether legacy `½-½` maps to `1/2-1/2` (Q1) |
| `p_player_results` | text[] ⊆ `{win,loss,draw}` | Needs `p_fide_id`; relative to the side that player is on. Mutually exclusive with `p_results` |
| `p_tc` | text[] ⊆ `{standard,rapid,blitz}` | OR. The pool must be the section rule `resolveTourFidePool(declared: info->>'fideTC'/'fideTc', clockText: info->>'tc', eventLabel: group_broadcasts.time_control, sectionName: tours.name)` (`lib/utils/fide_time_control_pool.dart:95-118`), never the event label alone. Ask for a stored `tours.fide_pool` text column, filled by the shared rule, so SQL never re-implements it. A game with no tour row never matches an active TC filter |
| `p_rating_min`, `p_rating_max` | int | Inclusive. Basis: the **average** used by the sort, `effectiveAverageGameRating`: each rating that is null or ≤ 0 counts as 1800, then the mean rounded half up (`reports_providers.dart:117-127`). This keeps chips consistent with card order. An alternative is to expose `player_max_rating` (indexed) as a second basis, `p_rating_basis` (Q6) |
| `p_eco` | text[] of `lo-hi` pairs | Normalized on the client from the `_ecoPattern` grammar. `B` → `B00-B99`, `B9` → `B90-B99`, `B90` → `B90-B90`. Inclusive text comparison `eco BETWEEN lo AND hi`. OR across pairs. Null ECO never matches an active ECO filter (11.6% of reports have none) |
| `p_from`, `p_to` | date | Inclusive UTC days: `last_move_time >= p_from::timestamptz AT TIME ZONE 'UTC'` and `< (p_to + 1)` at UTC midnight. Any bound excludes null `last_move_time`, matching today's day filter. `p_from > p_to` is an error, not an empty result |
| `p_types` | text[] | Each key from `ReportGameType` (`deadlock` is retired and rejected). OR across keys (`report_game_classification->'tags' ?\| p_types`, or `@>` per key). **The binding check moves to the server**: `->>'result' = status AND ->>'pgnHash' = md5(pgn)` (today `reportClassificationBinds`, `reports_repository.dart:199-213`), so pages are never short |
| Always on | — | `is_mirror = false`; the status set; both PGN predicates (identical to `:73-77`) |
| `p_after_time`, `p_after_id`, `p_after_null` | timestamptz, text, bool | Keyset cursor with today's exact semantics (`:89-104`) |
| `p_limit` | int | Default 30, clamp 1–100 |

### 3.2 Order, paging and the "miss no games" guarantees

- **Order:** `ORDER BY last_move_time DESC NULLS LAST, id ASC`.
  - This is deterministic: `id` is the primary key, and ties are real (one timestamp has 150 rows).
  - The client must also `.order()` the same keys, because a function's internal order is not guaranteed to survive PostgREST's wrapping.
- **Eligibility is complete on the server.** Every row returned is a card. The device checks become assertions only.
  - That requires a server-side equivalent of `hasSavedGameReport` (one game; verdict and eval on the same mainline move; `saved_game_report.dart:13-67`) and of the Missed Chance time-scramble exclusion (`missed_chance_topic.dart:91-108`).
  - The ask: a stored eligibility flag, `report_eligible`, plus `report_missed_chance_valid`, written by the report pipeline. If the flags are not stored, "miss no games" can only be defined relative to the server predicates, and short pages remain (Q3).
- **The cursor is the last returned row.** A page shorter than `p_limit` means the end; return an explicit `has_more`, or derive it.
- **No duplicates or skips** for rows whose sort key and eligibility do not change during traversal.
  - New rows newer than the first page do not appear until refresh. That is acceptable, and must be documented.
  - A row whose `last_move_time` or classification changes mid-walk can be skipped or repeated. The client dedups by id (`reports_providers.dart:161`, `:224-229`).
- **Total count:** not in the page call. Optionally a separate `count_report_games(same filters)` returning an exact count, with a timeout fallback to null, plus per-UTC-day counts for the loaded day range if the wide day header keeps its count (Q8).
- **Columns desktop needs:** all of `_reportGameColumns` (`:232-266`), `report_game_classification` always (for story plies, even under All), and the `tours` embed fields `name, avg_elo, info->>tc, info->>fideTC, info->>fideTc, name AS section_name`, plus `group_broadcasts(name, time_control)`. `lichess_id` is optional; the phone uses it.
- **Performance:**
  - Under the `anon` 3 s statement timeout (db-shape audit §2). The client timeout is 10 s and should cancel the request (`retry(requestTimeout:)`, as on mobile).
  - The worst case today is the full partial-index walk: 81k rows, 407 ms warm. It grows by about 25k rows a month.
  - Ask for `is_mirror = false` in the `games_saved_reports_page_idx` predicate, and for an expression index or stored column on the folded White and Black names inside that partial index.

### 3.3 Ground-truth SQL for the verification matrix

The `p_*` names below stand for the RPC's parameters. `fold()` and `fide_pool` are the asked-for server function and column.

```sql
SELECT g.id
FROM games g
LEFT JOIN tours t ON t.id = g.tour_id
WHERE g.status IN ('1-0','0-1','1/2-1/2')
  AND g.pgn LIKE '%[\%eval %'
  AND (g.pgn LIKE '%$24%' OR g.pgn ILIKE '%chessever_annotation%')
  AND g.is_mirror = false
  -- report_eligible / missed-chance flags here once they exist (Q3)
  AND (p_types IS NULL OR (
        g.report_game_classification->'tags' ?| p_types
    AND g.report_game_classification->>'result' = g.status
    AND g.report_game_classification->>'pgnHash' = md5(g.pgn)))
  AND (p_fide_id IS NULL OR g.player_fide_ids @> ARRAY[p_fide_id])
  AND (p_q_tokens IS NULL
       OR (SELECT bool_and(fold(g.player_white) LIKE '%'||tok||'%') FROM unnest(p_q_tokens) tok)
       OR (SELECT bool_and(fold(g.player_black) LIKE '%'||tok||'%') FROM unnest(p_q_tokens) tok))
  AND (p_tc IS NULL OR t.fide_pool = ANY(p_tc))
  AND (p_eco IS NULL OR EXISTS (SELECT 1 FROM unnest(p_eco_lo, p_eco_hi) r(lo,hi) WHERE g.eco BETWEEN r.lo AND r.hi))
  AND (p_rating_min IS NULL OR avg_rating_1800(g.players) >= p_rating_min)
  AND (p_rating_max IS NULL OR avg_rating_1800(g.players) <= p_rating_max)
  AND (p_from IS NULL OR g.last_move_time >= (p_from::timestamp AT TIME ZONE 'UTC'))
  AND (p_to   IS NULL OR g.last_move_time <  ((p_to + 1)::timestamp AT TIME ZONE 'UTC'))
  -- results / colour / player-relative results as specified above
ORDER BY g.last_move_time DESC NULLS LAST, g.id ASC;
```

**The matrix**
- For each filter alone and in pairs, plus a few triples (including name + type + date), concatenate every RPC page at `p_limit` 30 and at 7.
- Assert that the id list equals the ground truth exactly: same set, same order, no duplicates.
- Include these cases:
  - a name that matches nothing (the full walk);
  - the 150-row timestamp tie;
  - null `last_move_time` rows;
  - accent names ("Keßler", "Hellebø", "Bård");
  - "Carlsen, Magnus" vs "magnus carlsen";
  - a FIDE id with variant spellings;
  - a section whose label disagrees with its FIDE time control (7,194 such games);
  - stale classifications (55 stale results, about 0.5% stale hashes).

---

## 4. Open questions and risks

1. **Missed draws.** 439 or more report games written `½-½` (status before October 2026) fail the status filter. Include `½-½` in the status set, and normalize result filters to it? The page index predicate would also have to change.
2. **Text search scope.** Players only, or also event, section and opening names? Should "Carlsen Caruana" (tokens split across both names) match? Today `EventRailSearch` says no. The tournament Combined search says yes, because it builds one text from both players.
3. **Device-side eligibility.** `hasSavedGameReport` and the Missed Chance scramble rule run only on the device. Without stored server flags, pages stay short, server counts disagree with what is shown, and "miss no games" holds only relative to the server predicates.
4. **What "the tournament view's filters" means.** The tournament view has only search and Live, and Live is meaningless for finished reports. Confirm the target set: result, colour, time control, rating, ECO, dates, type, player. Leave out finish, online/OTB and tournament type unless the hub wants them.
5. **Type selection.** Single-select (tabs or chips today; selecting the active one again returns to All), or multi-select with OR? It affects the path-segment URL form.
6. **Rating basis.** Average with an unrated player counted as 1800 (consistent with sort and cards), or `player_max_rating` (indexed, 0 when no rating)? Ratings are missing in only 4 report slots, so the difference is mostly conceptual.
7. **Time-control pool.** `resolveTourFidePool` is Dart. The server needs a stored `tours.fide_pool` (who fills it, and is it backfilled?) or a byte-faithful SQL port. The event label alone is wrong for 7,194 games.
8. **Counts.** Total and per-day counts: provide them (cost against the 3 s anon cap), or drop the wide day-header count?
9. **Scale.** The 3 s anon timeout against a full index walk that grows about 25k rows a month. A cold cache was not measured. Ask for indexes: `is_mirror` in the page index, folded-name columns, and per-tag partial indexes for rare tags (`upside_down` has 650 games).
10. **Paywall.** Should filtering or search be Premium on web, or stay free with only opening gated (today's behaviour)?
11. **Phone parity.** M `app_destination.dart` must accept the new keys, the lenient vs strict type and date rules must be unified, and older phone builds will open filtered links in the in-app browser. `ReportsQuery` should be one file shared byte for byte.
12. **Moving rows.** A row can be skipped or repeated when its `last_move_time` or classification changes during traversal. Accept that and document it, or add a snapshot bound such as `p_as_of` on a classification `updated_at`?
13. **Duplicate name spellings.** Name search finds variant spellings only through the FIDE-id picker. Free text alone will miss "Mark Van Der Werf" when searching "van der werf, mark", and that is expected.
14. **Existing bugs to fix along the way.**
    - "Today" / "Yesterday" labels: local date vs UTC (`desktop_reports_pane.dart:601`).
    - All plus a day writes `/app/reports?date=`.
    - Reports arrival addresses are not canonical.
    - `Future.timeout` does not cancel the request.
    - `reportsFirstPageProvider` is never warmed outside Reports, despite its comment.
    - In knockouts, Live does not filter during search.

---

# Part 2: adversarial review of Part 1 (corrections and additions)

Most important first. Desktop paths are relative to ``. "M" means `origin/stable` in `the phone repo (chessever-frontend)`.

## A. Contract errors that would make the server miss games or time out

1. **The `tours.fide_pool` ask breaks the repo's own rule.** AGENTS.md says `ratingPoolForGame` decides a game's list and "Nothing else may decide a game's list".
   - `ratingPoolForGame` (`lib/screens/standings/utils/fide_rating_change.dart:140-171`) checks these before the tour-level `resolveTourFidePool`:
     - the round name and `roundSlug` (`:148-150`);
     - the PGN `TimeControl` tag (`:153-154`);
     - the stage name (`:159`);
     - the ten-minute-flat tag, which turns a standard pool into blitz (`:168-170`).
   - So a tour-level column misfiles rapid or blitz tiebreak games inside a classical knockout tour.
   - `resolveTourFidePool` can also return the raw event label ("bullet" or a raw clock; `fide_time_control_pool.dart:117-118`). The game-level answer has to go through `normalizedRatingPool` (`fide_rating_change.dart:177-178`).
   - **Ask instead for a stored per-game `games.fide_pool`** in {standard, rapid, blitz}, written by a faithful port of `ratingPoolForGame` + `normalizedRatingPool`. It needs the round name from `rounds`, plus the PGN tag.
   - Replace "a game with no tour row never matches" with the `normalizedRatingPool` fallback, which gives `standard`.

2. **Checking the binding on the server with `md5(pgn)` at query time will exceed the 3 s anon cap.**
   - The db-shape audit reports that md5 over all 81k PGNs timed out at 25 s, so roughly ≥0.3 ms per row.
   - A walk with type `one_blunder` (22,627 rows) and a name that matches nothing therefore costs about 7 s of md5 alone. M `discovery_repository.dart:277-280` already notes that production refuses to filter on `report_games_by_type`.
   - Ask for a stored, maintained `report_classification_current bool` (or a stored `pgn_md5`), written whenever the PGN, status or classification changes.

3. **The RPC must be `LANGUAGE sql`, single-statement, `STABLE` and inlinable.**
   - With `RETURNS SETOF games` plus client-side `.order().limit()`, a plpgsql (or non-inlinable) function builds its whole result before PostgREST applies the limit.
   - That means every page would read all matching rows with full PGN, about 81k when unfiltered.
   - State this in §3. Alternatively apply `p_limit` inside the function and forbid an outer reorder.

4. **`p_color` as written can fail the whole query.** `(players->0->>'fideId')::bigint` throws 22P02 on any non-numeric `fideId`.
   - `player_fide_ids` only accepts `^[0-9]+$` (db-shape §1), so such ids exist.
   - Compare as text instead (`players->0->>'fideId' = p_fide_id::text`), or guard with the regex.
   - Also define what happens when the same id is on both sides (db-shape: "De Jong" and "Jakhari" share an id). `p_player_results` is ambiguous there.

5. **The `p_from` formula in the table is wrong; the SQL block is right.**
   - The table says `p_from::timestamptz AT TIME ZONE 'UTC'`. That gives a `timestamp` without time zone, which is compared after a cast through the session time zone.
   - The ground-truth SQL uses `(p_from::timestamp AT TIME ZONE 'UTC')`, which is correct. Make the table match it.

6. **The rating basis must be written in exact SQL.**
   - `effectiveAverageGameRating` is Dart `((w+b)/2).round()`, half away from zero (`reports_providers.dart:117-127`).
   - In SQL it must be `round(((w+b)::numeric)/2)`. `round(double precision)` is platform tie-handling, and `(w+b)/2` truncates.
   - It is not the GameFilter rule. `GameFilterHelper._averageRating` (`lib/widgets/game_filter/game_filter_model.dart:663-673`):
     - prefers the **tour's** `avgElo` (`games_tour_model.dart:172`, "average ELO of the tournament");
     - otherwise uses the single rated side;
     - otherwise returns 0.
   - The plan's §1.1 line "Rating uses the average rating" is wrong for GameFilter. Correct it and justify the deliberate divergence.

7. **The Missed Chance time-scramble rule conflicts with multi-select types (Q5).**
   - The rule applies only when `gameType == missedChance` (`reports_repository.dart:160-169`).
   - Story plies are per type (`:170-177`).
   - `initialFen` and the route title take one type (`reports_open.dart:30-32`, `:66-72`).
   - With OR across types it is undefined whether a game tagged both `missed_chance` and `domination` but scrambled is shown under {missed_chance, domination}. It is also undefined which story ply it opens on.
   - Either answer Q5 as single-select, or specify: the type flag is per tag, and the ply is taken from the first selected type in `kReportGameTypeOrder`.
   - The asked-for `report_missed_chance_valid` flag must be keyed to the classification `version`, because it depends on `report_time_control_bonus.dart` clock parsing (583 lines).

8. **The legacy PostgREST query must stay as a fallback.**
   - The build order swaps `fetchPage` to the RPC. Any backend without the RPC (an older project, staging) would then break the unfiltered All list too, not only search.
   - Specify: default query → legacy table read (or RPC with a PGRST202/42883 fallback to it). Only a non-default query needs the RPC.
   - Today `ReportGameTypesUnavailable` is only raised when `gameType != null` (`reports_repository.dart:117-123`).

9. **Index requests must be additive.** "Ask for `is_mirror = false` in the `games_saved_reports_page_idx` predicate" has to mean a **new** index built `CONCURRENTLY` next to the old one. Older desktop and phone builds run exactly the old predicates. This follows the additive-only data rule.

## B. The model and UI plan cannot be built with the cited widgets

10. **The `GameFilter` dialog cannot represent `ReportsQuery`.**
    - `GameFilter.result`, `.timeControl` and `.color` are single enums (`game_filter_model.dart:333-339`).
    - The dialog renders single-select segments (`desktop_game_filter_dialog.dart:232`, `:287`, `:321`).
    - Rating is a **minimum preset only**, from {2200, 2300, 2400, 2500}, with max hard-coded to 3500 (`:532-544`, `:547`).
    - There are no date or player fields.
    - So the chips "Rapid, Blitz", "Avg 2400–2700" and "white,black" results cannot come out of `showDesktopGameFilterDialog`.
    - Either keep `ReportsQuery` single-select to match the dialog (single TC, single result, a min preset), or plan a Reports-specific forui dialog body. A "fix the shared dialog" that also changes GameFilter semantics would change Library, Collections, Countrymen and Head-to-Head.

11. **Colour is hidden unless `showFormatFilter: true`.**
    - `_shows` drops `color` and `format` when `showFormatFilter` is false (`desktop_game_filter_dialog.dart:184-190`).
    - So `sections: {timeControl, rating, eco, result, color}` with the default `showFormatFilter` never shows Colour. Pass `showFormatFilter: true`.
    - The audit's "`:170-178`" citation is off; the code is at `:184-190`.

12. **Phone-width filter placement is wrong.**
    - `PhoneDiscoveryPage.searchTrailing` is rendered **only inside the open search bar** (`lib/desktop/widgets/phone_discovery.dart:188-207`). Filters would be unreachable until the reader opens search.
    - Collections also lists "Filters (N)" in its ⋮ sheet (`lib/desktop/panes/collections_pane.dart:1945-1958`).
    - Put the Reports filter button in `trailing`, next to `PhoneGameViewButton` (`desktop_reports_pane.dart:288`), or in the `controls` chip row, as well as in `searchTrailing`.
    - The Likes sheet lives at `lib/desktop/widgets/library/my_likes/phone_my_likes.dart:76,326`, not at the `phone_my_likes.dart` path the plan implies.

13. **The board continuation needs a new kind.**
    - `BoardTabGamesContinuation` is a closed enum (`lib/desktop/state/active_board_game.dart:640-690`).
    - A Reports kind needs all of:
      - the enum value and its `signature`;
      - the rail loaders in `event_games_table.dart` (`:1922`, `:2010`, `:2046`, `:5009`);
      - serialization in `lib/desktop/services/desktop_board_window_payload.dart:567`, so detached board windows keep paging.
    - The argument must carry the whole `ReportsQuery`.

14. **The pre-search scroll restore breaks.**
    - `_searchFor` restores the pre-search offset on clear (`desktop_reports_pane.dart:116-131`). With server search, clearing `q` rebuilds the auto-disposed notifier from page 1, so the saved offset points into a list that is no longer loaded.
    - Either keep the unfiltered notifier alive (a family keyed by `queryKey`, with keepAlive for the default key) or drop the restore.
    - Also decide which fold set applies when only filters are active: `_folds` switches on `_query.isEmpty` only (`:86`).

15. **The controller and URL must sync both ways.** `_search` (`:72`) is never written from providers.
    - An arrival link, Back/Forward restore (`desktop_web_location.dart:664-667`) or "Clear all" must push `query.q` into the `TextEditingController`.
    - On phone it must also open the search bar. `PhoneDiscoveryPage` reads `_searching` from `controller.text` only at init and in `didUpdateWidget` (`phone_discovery.dart:70-80`).
    - A `?player=<fideId>` arrival needs a name lookup for its chip: `GamebaseRepository.getPlayers(fideId:)` (`lib/repository/gamebase/gamebase_repository.dart:1317-1328`).
    - Picker suggestions must drop `GamebasePlayer`s whose `fideId` is empty. That field is a `String` (`lib/screens/gamebase/models/gamebase_player.dart:34`).

16. **Superseded requests are never cancelled.** The `_request` counter and `Future.timeout` only ignore late answers (`reports_providers.dart:184`, `:220`; `reports_repository.dart:113`). With debounced typing, several no-hit full walks (407 ms warm, up to 3 s) run at once under anon. The plan must cancel the previous request (`requestTimeout`/abort), not only "fix the timeout" (Q14).

17. **`ReportsQuery` cannot be byte-identical with the phone if it imports `ReportGameType`.**
    - The paths differ: desktop `lib/desktop/reports/report_game_type.dart`, M `lib/screens/for_you/discovery/models/report_game_type.dart`.
    - The byte-for-byte precedents (`consultation_pairs.dart`, `fide_time_control_pool.dart`) import nothing.
    - Hold the type as a validated key string, and keep the codec free of imports.

## C. Search semantics differ from "the tournament view" without justification

18. **Split-across-players matching: the tournament searches say yes.**
    - Desktop single-tour search matches inside `game.search[0]`, the game `name` "White - Black" (db-shape §1; `games_tour_screen_provider.dart:165-196`).
    - Desktop Combined uses one text for both players (`combined_tournament.dart:180-197`).
    - Mobile `searchGamesInList` (M `lib/widgets/search/gameSearch/enhanced_game_search.dart:46-128`) matches all tokens in the `search` terms, which include `name`.
    - So "carlsen caruana" matches in every tournament search. Only `EventRailSearch` says no.
    - The contract's per-side-only rule is a regression against the stated target. Add a match on folded `name`; `idx_games_name_trgm` already exists.

19. **Missing text fields.** Mobile's tournament search also matches:
    - each player's `"name rating title fed"`;
    - ECO;
    - opening name;
    - exact PGN result tokens (M `enhanced_game_search.dart:80-112`).

    Desktop Combined matches title, federation, country code, ECO and opening (`combined_tournament.dart:193-195`). Add these to `p_q`, or record them as deliberate exclusions.

20. **Missing filter: federation.** It is matched by tournament search and standings search (`tournament_standings_view.dart:773-787`), it is the axis of Countrymen, and it is indexed (`player_feds` GIN, 204 values, db-shape §3/§9). Add `p_feds text[]` and a `fed=` URL key. Consider `title` too; db-shape §8 shows 69,710 games with a titled player.

21. **Missing references to the Events directory filters.**
    - `video=1` (event has video), `status` and `EventMonthFilter` (UTC month popover with Clear, `lib/desktop/events/event_month_filter.dart:13-27`) are not mentioned. The last is the concrete primitive for the date-range section, instead of the vague "existing range primitives".
    - Its `elo` is an **event** average, rounded to 50 and clamped to 1000–3200 (`web_event_filters.dart:36-45`). The Reports `elo` reuses the key name with game-average semantics; say so.

22. **The fold table has gaps and the server port is under-specified.**
    - `EventRailSearch._groups` lacks `ș` (U+0219) next to `ş` (`event_rail_search.dart:41`).
    - `_fold` does not NFD-decompose, so the strip of U+0300–036F only catches marks that are already decomposed.
    - Dart `toLowerCase('İ')` differs from Postgres `lower()` under the DB collation.
    - Specify that the server folds both the query and the names with one function, and that the client sends raw text. Add `ș`, `İ`, `ı` and `ẞ` to the matrix.

23. **The search hint names a field the contract may not search.** "Search players, FIDE ID or event" names event, which the contract leaves open (Q2). Make the hint depend on the Q2 answer.

## D. Factual and citation corrections

24. The wide Live pill is wired at `tournament_games_view.dart:1727-1744`. `:1277-1287` is the phone-menu `filter()` callback.

25. GameFilter colour does not require a FIDE id. It falls back to a name substring (`game_filter_model.dart:604-623`). The plan's "only with a player" is stricter, so justify it.

26. The phone parser rejects any value that is empty after trimming or holds control characters (M `app_destination.dart:197-201`). It also rejects `/app/reports` whenever a query is present, because one path segment is accepted only with an empty query (`:236`). "Each key validated on its own" therefore needs the phone parser rewritten, not just its key set extended (`:372-386`). Old phone builds reject the **whole** link.

27. Choose between the `format` and `tc` key precedents. Events use `format=` with `standard` canonical (`web_event_filters.dart:23-28`). `/databases/twic` uses `tc=classical|…` (`database_game_search.dart:299`). There `from`/`to` are years and `player` is a UUID (`:286-298`), unlike the plan's days and FIDE id. State this on purpose, and add `decisive` to `result` as `/databases/twic` has it.

28. The ECO range endpoints are undefined. For `B9-C1`, state that a partial low end pads with 0 and a partial high end pads with 9, and how `+` lists expand.
    - `GameEcoFilter.forCode` turns ranges into `EcoOpenings` family ids (`game_filter_model.dart:178-184`); keep the two consistent.
    - Offer an "unknown ECO" option (`eco IS NULL`, 9,461 games) the way `GameEcoFilter.unknownEcoCode` does (`:167-171`), instead of hard-excluding it.

29. `/` shortcut: use `CharacterActivator('/')`, not `LogicalKeyboardKey.slash`. On non-US layouts `/` is Shift+7.

## E. Required by repo rules but missing from the plan

30. The same change must update:
    - `docs/web_build_feature_parity.md`, the Reports row at `:261`;
    - `docs/agents/deep-linking.md`, a new Reports section next to the `/databases/twic` one (AGENTS.md says to read it before changing link parsing);
    - M `docs/mobile-app-routes.md:125-126, 294-303`.

    Note that `web_build_feature_parity.md:488` says Reports "remains a signed-in workspace tab". On web the RPC would then run as `authenticated` (8 s cap), while native guests run as `anon` (3 s cap).

31. Mobile app UI is out of scope in the plan, but the ticket needs it.
    - The phone Reports screen uses `EventViewSearch` with no `onFilters` (M `reports_screen.dart:105-113`).
    - Collections, Likes, Versus and Smart events wire `onFilters` (M `collections_screen.dart:169`, `my_likes_hub_screen.dart:195`).
    - The M test "Reports has no filters" (`test/reports_search_test.dart:285-293`) must be replaced.
    - M `reports_provider.dart` and `discovery_repository.dart:268-345` must move to the RPC in step with desktop.

32. Wide `PageScaffold.resetKey` is `(gameType, pinnedDay, days.isEmpty)` (`desktop_reports_pane.dart:320`). State whether `queryKey` joins it. Including `q` re-opens the folded header after every debounced query.

33. Opening Reports from Home only opens the tab (`tournaments_pane.dart:386-389`), and the global providers keep the last query. Decide whether filters persist across visits. Leftover filters will now hide most of the list, not just change the type.
