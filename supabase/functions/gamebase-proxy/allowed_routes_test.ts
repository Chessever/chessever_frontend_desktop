import { deepStrictEqual as assertEquals } from "node:assert/strict";
import {
  bearerNamesAccount,
  isAllowedGamebaseProxyRoute,
  matchGamebaseProxyRoute,
} from "./allowed_routes.ts";

Deno.test("allows reviewed memorial reads", () => {
  assertEquals(
    isAllowedGamebaseProxyRoute("GET", "/api/player/memorial"),
    true,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute(
      "GET",
      "/api/player/memorial/memorial%3Amemorial-e03cdf6af47b368c/games",
    ),
    true,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute(
      "GET",
      "/api/player/memorial/2000016/games",
    ),
    true,
  );
});

Deno.test("memorial permission remains read-only and single-player scoped", () => {
  assertEquals(
    isAllowedGamebaseProxyRoute(
      "POST",
      "/api/player/memorial/memorial%3Amemorial-e03cdf6af47b368c/games",
    ),
    false,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute(
      "GET",
      "/api/player/memorial/memorial%3Amemorial-e03cdf6af47b368c/games/delete",
    ),
    false,
  );
});

Deno.test("keeps existing regular-player routes available", () => {
  assertEquals(isAllowedGamebaseProxyRoute("GET", "/api/player/2000016"), true);
  assertEquals(
    isAllowedGamebaseProxyRoute("GET", "/api/player/2000016/games"),
    true,
  );
});

Deno.test("mobile proxy migration preserves its scoped reads and account avatar", () => {
  for (
    const path of [
      "/api/miniatures/stats",
      "/api/miniatures/players",
      "/api/event",
      "/api/player/memorial/memorial-id/stats",
      "/api/player/memorial/memorial-id/opening-tree",
      "/api/player/memorial/memorial-id/opening-tree/status",
    ]
  ) assertEquals(isAllowedGamebaseProxyRoute("GET", path), true, path);
  assertEquals(
    isAllowedGamebaseProxyRoute(
      "POST",
      "/api/player/memorial/memorial-id/opening-tree/build",
    ),
    true,
  );
  assertEquals(
    matchGamebaseProxyRoute("POST", "/api/collections/account/avatar")?.member,
    true,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute("POST", "/api/ingest/pgn-games"),
    false,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute("POST", "/api/studies/refresh"),
    false,
  );
});

Deno.test("allows player win-streak reads only", () => {
  assertEquals(isAllowedGamebaseProxyRoute("GET", "/api/streaks"), true);
  assertEquals(
    isAllowedGamebaseProxyRoute("GET", "/api/streaks/1503014"),
    true,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute("POST", "/api/streaks/ingest"),
    false,
  );
  assertEquals(
    isAllowedGamebaseProxyRoute("GET", "/api/streaks/ingest/x"),
    false,
  );
});

const FOLDER = "11111111-2222-4333-8444-555555555555";

Deno.test("book publishing: a member's own folder, as the member", () => {
  const book = `/api/library/folders/${FOLDER}/book`;
  for (const method of ["GET", "PUT", "DELETE"]) {
    assertEquals(matchGamebaseProxyRoute(method, book)?.member, true, method);
  }
  for (const image of ["cover", "author-photo"]) {
    assertEquals(
      matchGamebaseProxyRoute("POST", `${book}/${image}`)?.member,
      true,
    );
    assertEquals(
      matchGamebaseProxyRoute("DELETE", `${book}/${image}`)?.member,
      true,
    );
    // An image is uploaded or removed, never read or replaced in place.
    assertEquals(matchGamebaseProxyRoute("GET", `${book}/${image}`), null);
    assertEquals(matchGamebaseProxyRoute("PUT", `${book}/${image}`), null);
  }
  assertEquals(
    matchGamebaseProxyRoute("GET", "/api/library/authors")?.member,
    true,
  );
  // Reads stay anonymous behind the server key.
  assertEquals(
    matchGamebaseProxyRoute("GET", "/api/streaks")?.member,
    undefined,
  );
});

Deno.test("book publishing: console routes require UUIDs and stay scoped", () => {
  const book = `/api/library/folders/${FOLDER}/book`;
  const own = `/api/superadmin/collections/${FOLDER}`;
  const refused: [string, string][] = [
    // Non-UUID ids and unreviewed superadmin mutations stay closed.
    ["POST", "/api/superadmin/collections/c1/publish"],
    ["POST", "/api/superadmin/collections/c1/request-changes"],
    ["DELETE", own],
    ["PUT", own],
    ["PATCH", `${own}/games`],
    ["DELETE", `${own}/games/${FOLDER}`],
    ["GET", "/api/superadmin/collections/c1/games"],
    ["GET", `${own}/games/not-a-uuid/pgn`],
    ["PATCH", "/api/superadmin/collections/c1"],
    ["PATCH", `${own}/`],
    ["PATCH", "/api/admin/collections/c1"],
    ["GET", "/api/superadmin/authors/u1"],
    ["PUT", "/api/superadmin/authors/u1"],
    ["DELETE", "/api/superadmin/authors/u1"],
    ["GET", `${own}/events`],
    ["POST", `${own}/events`],
    ["POST", "/api/library/author"],
    ["POST", book],
    ["PATCH", book],
    ["GET", `${book}/publish`],
    ["PUT", "/api/library/folders/not-a-uuid/book"],
    ["PUT", `/api/library/folders/${FOLDER}/../${FOLDER}/book`],
    ["PUT", `/api/library/folders/${FOLDER}/book/`],
    ["DELETE", "/api/library/authors"],
    ["DELETE", "/api/game/1"],
    ["PUT", "/api/search/query"],
  ];
  for (const [method, path] of refused) {
    assertEquals(
      isAllowedGamebaseProxyRoute(method, path),
      false,
      `${method} ${path}`,
    );
  }
});

Deno.test("collections console and superadmin review routes run as member", () => {
  const own = `/api/superadmin/collections/${FOLDER}`;
  const allowed: [string, string][] = [
    ["GET", "/api/superadmin/me"],
    ["GET", "/api/superadmin/collections"],
    ["POST", "/api/superadmin/collections"],
    ["GET", own],
    ["PATCH", own],
    ["POST", `${own}/submit`],
    ["POST", `${own}/publish`],
    ["POST", `${own}/request-changes`],
    ["POST", `${own}/unpublish`],
    ["POST", `${own}/archive`],
    ["POST", `${own}/restore`],
    ["POST", `${own}/import`],
    ["POST", `${own}/cover`],
    ["DELETE", `${own}/cover`],
    ["POST", `${own}/author-photo`],
    ["DELETE", `${own}/author-photo`],
    ["PUT", `${own}/sections`],
    ["GET", `${own}/games`],
    ["GET", `${own}/games/${FOLDER}/pgn`],
    ["GET", `${own}/stats`],
    ["GET", `${own}/audit`],
  ];
  for (const [method, path] of allowed) {
    assertEquals(
      matchGamebaseProxyRoute(method, path)?.member,
      true,
      `${method} ${path}`,
    );
  }
});

Deno.test("collections: the catalog is the same for everyone", () => {
  const open = [
    "/api/collections/catalog/books",
    "/api/collections/catalog/authors",
    "/api/collections/for-event",
  ];
  for (const path of open) {
    const route = matchGamebaseProxyRoute("GET", path);
    assertEquals(route !== null, true, path);
    assertEquals(route?.viewer, undefined, path);
    assertEquals(route?.member, undefined, path);
  }
});

Deno.test("collections: a book, its games and its players carry the viewer", () => {
  for (
    const path of [
      "/api/collections/my-60-memorable-games",
      "/api/collections/my-60-memorable-games/games",
      "/api/collections/my-60-memorable-games/players",
    ]
  ) {
    const route = matchGamebaseProxyRoute("GET", path);
    assertEquals(route?.viewer, true, path);
    // Reading never needs an account.
    assertEquals(route?.member, undefined, path);
  }
});

Deno.test("collections: a view is anonymous, a star is the member's", () => {
  const view = matchGamebaseProxyRoute(
    "POST",
    "/api/collections/endgames/view",
  );
  assertEquals(view !== null, true);
  assertEquals(view?.member, undefined);
  assertEquals(
    matchGamebaseProxyRoute("PUT", "/api/collections/endgames/star")?.member,
    true,
  );
});

Deno.test("collections: nothing here writes a collection", () => {
  const refused: [string, string][] = [
    ["POST", "/api/collections"],
    ["PUT", "/api/collections/endgames"],
    ["DELETE", "/api/collections/endgames"],
    ["POST", "/api/collections/endgames/games"],
    ["DELETE", "/api/collections/endgames/star"],
    ["GET", "/api/collections/endgames/view"],
    ["GET", "/api/collections/endgames/star"],
    // Single-game PGN export is not something a reader's app asks for.
    ["GET", "/api/collections/endgames/games/g1/pgn"],
    ["GET", "/api/collections/endgames/games/"],
    ["GET", "/api/collections/"],
    ["GET", "/api/collections/a/b/c"],
    // A slug is letters, digits, dashes and underscores, nothing else.
    ["GET", "/api/collections/..%2Fadmin"],
    ["GET", "/api/collections/end%20games"],
    ["GET", "/api/collections/end.games/games"],
    ["GET", "/api/collections/-endgames"],
    ["POST", "/api/collections/end;games/view"],
    ["PUT", `/api/collections/${"a".repeat(161)}/star`],
  ];
  for (const [method, path] of refused) {
    assertEquals(
      isAllowedGamebaseProxyRoute(method, path),
      false,
      `${method} ${path}`,
    );
  }
});

function token(payload: Record<string, unknown>): string {
  const part = (value: unknown) =>
    btoa(JSON.stringify(value)).replace(/\+/g, "-").replace(/\//g, "_")
      .replace(/=+$/, "");
  return `Bearer ${part({ alg: "HS256", typ: "JWT" })}.${part(payload)}.sig`;
}

Deno.test("collections: only a token that names an account is the viewer", () => {
  assertEquals(
    bearerNamesAccount(token({ sub: "user-1", role: "authenticated" })),
    true,
  );
  // The app's public key: a role, nobody behind it.
  assertEquals(
    bearerNamesAccount(token({ role: "anon", iss: "supabase" })),
    false,
  );
  assertEquals(bearerNamesAccount(token({ sub: "" })), false);
  assertEquals(bearerNamesAccount(token({ sub: 7 })), false);
  assertEquals(bearerNamesAccount("Bearer not-a-token"), false);
  assertEquals(bearerNamesAccount("Bearer a.%%%.c"), false);
  assertEquals(bearerNamesAccount("Basic abc"), false);
  assertEquals(bearerNamesAccount(""), false);
});

Deno.test("mobile opening metadata stays anonymous and published games carry the viewer", () => {
  for (
    const path of [
      "/api/collections",
      "/api/collections/openings",
      "/api/collections/for-opening",
      "/api/collections/endgames/openings",
    ]
  ) {
    assertEquals(isAllowedGamebaseProxyRoute("GET", path), true, path);
    assertEquals(matchGamebaseProxyRoute("GET", path)?.viewer, undefined);
  }
  assertEquals(
    matchGamebaseProxyRoute("GET", "/api/collections/games")?.viewer,
    true,
  );
});

Deno.test("game analysis videos: members search, submit and check, review stays closed", () => {
  assertEquals(
    matchGamebaseProxyRoute("POST", "/api/collections/game-videos")?.viewer,
    true,
  );
  for (
    const [method, path] of [
      ["GET", "/api/collections/videos/mine"],
      ["PUT", "/api/collections/video-authors/follow"],
      ["POST", "/api/collections/videos"],
      ["POST", "/api/collections/videos/eligibility"],
      ["POST", "/api/collections/videos/search"],
      ["PUT", "/api/collections/videos/0b6c6c1e-2f4a-4b7e-9d1a-3c5e7f9a1b2c"],
    ] as const
  ) {
    assertEquals(matchGamebaseProxyRoute(method, path)?.member, true, path);
  }
  for (
    const [method, path] of [
      [
        "DELETE",
        "/api/collections/videos/0b6c6c1e-2f4a-4b7e-9d1a-3c5e7f9a1b2c",
      ],
      ["PUT", "/api/collections/videos/not-a-uuid"],
      ["GET", "/api/collections/videos/search"],
      ["POST", "/api/collections/videos/search/other"],
      ["PATCH", "/api/superadmin/game-videos/x"],
      ["GET", "/api/superadmin/game-videos"],
      ["POST", "/api/superadmin/game-videos"],
    ] as const
  ) {
    assertEquals(isAllowedGamebaseProxyRoute(method, path), false, path);
  }
});

Deno.test("next move predictions accept POST and forward an optional viewer", () => {
  assertEquals(matchGamebaseProxyRoute("POST", "/api/next-move")?.viewer, true);
  assertEquals(matchGamebaseProxyRoute("POST", "/api/next-move")?.member, undefined);
  assertEquals(isAllowedGamebaseProxyRoute("GET", "/api/next-move"), false);
  assertEquals(isAllowedGamebaseProxyRoute("POST", "/api/next-move/admin"), false);
  assertEquals(matchGamebaseProxyRoute("POST", "/api/toby-performance")?.viewer, true);
  assertEquals(matchGamebaseProxyRoute("POST", "/api/toby-performance")?.member, undefined);
  assertEquals(isAllowedGamebaseProxyRoute("GET", "/api/toby-performance"), false);
  assertEquals(isAllowedGamebaseProxyRoute("POST", "/api/toby-performance/admin"), false);
});

Deno.test("only UUID and numeric FIDE previews are GET member routes", () => {
  for (const id of ["64b9496d-4b09-46e1-9999-8945ae6e65e8", "fide/1503014"]) {
    const path = `/api/player/${id}/download-preview`;
    assertEquals(matchGamebaseProxyRoute("GET", path)?.member, true);
    for (const method of ["HEAD", "POST", "PUT", "PATCH", "DELETE"]) {
      assertEquals(matchGamebaseProxyRoute(method, path), null);
    }
    assertEquals(matchGamebaseProxyRoute("GET", path + "/more"), null);
  }
  for (
    const id of [
      "invalid",
      "fide/0",
      "fide/000000",
      "fide/12345678901",
      "fide/1503014%2Fextra",
      "lichess/username",
      "chesscom/username",
    ]
  ) {
    assertEquals(
      matchGamebaseProxyRoute("GET", `/api/player/${id}/download-preview`),
      null,
    );
  }
});
