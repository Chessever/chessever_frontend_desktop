import { createGamebaseProxyHandler } from "./handler.ts";

function equal(actual: unknown, expected: unknown) {
  if (actual !== expected) {
    throw new Error(`Expected ${expected}; got ${actual}`);
  }
}

const env: Record<string, string> = {
  GAMEBASE_CLIENT_ANON_KEY: "public",
  GAMEBASE_API_KEY: "server",
  GAMEBASE_API_BASE: "https://upstream.test",
};

const userToken = `Bearer e30.${
  btoa(JSON.stringify({ sub: "account-a" })).replaceAll("=", "")
}.signature`;

type Upstream = (input: string, init: RequestInit) => Promise<Response>;

function proxy(upstream: Upstream, extraEnv: Record<string, string> = {}) {
  return createGamebaseProxyHandler({
    env: (name) => extraEnv[name] ?? env[name],
    fetch: upstream,
  });
}

function nextMove(signal?: AbortSignal): Request {
  return new Request(
    "https://edge.test/functions/v1/gamebase-proxy/api/next-move",
    {
      method: "POST",
      headers: {
        apikey: "public",
        authorization: userToken,
        "content-type": "application/json",
      },
      body: JSON.stringify({ version: 2, session: "panel-0001", moves: [] }),
      signal,
    },
  );
}

/** An upstream that answers only when told to, and records its signal. */
function heldUpstream() {
  let signal: AbortSignal | undefined;
  let called!: () => void;
  const reached = new Promise<void>((resolve) => called = resolve);
  const upstream: Upstream = (_input, init) => {
    signal = init.signal ?? undefined;
    called();
    return new Promise<Response>((_resolve, reject) => {
      signal?.addEventListener(
        "abort",
        () => reject(new DOMException("aborted", "AbortError")),
      );
    });
  };
  return { upstream, reached, signal: () => signal };
}

Deno.test("preflights may be reused for ten minutes", async () => {
  const response = await proxy(() => {
    throw new Error("a preflight never reaches the service");
  })(
    new Request(
      "https://edge.test/functions/v1/gamebase-proxy/api/next-move",
      { method: "OPTIONS" },
    ),
  );
  equal(response.status, 204);
  equal(response.headers.get("access-control-max-age"), "600");
  const exposed = response.headers.get("access-control-expose-headers") ?? "";
  equal(/\bRetry-After\b/i.test(exposed), true);
  equal(/X-Prediction-Cache/i.test(exposed), false);
});

Deno.test("next move relays Retry-After and keeps cache hits private", async () => {
  const response = await proxy(() =>
    Promise.resolve(
      new Response(JSON.stringify({ status: "pending", reason: "queued" }), {
        status: 202,
        headers: {
          "content-type": "application/json",
          "retry-after": "1",
          "x-prediction-cache": "hit",
        },
      }),
    )
  )(nextMove());
  equal(response.status, 202);
  equal(response.headers.get("retry-after"), "1");
  equal(response.headers.has("x-prediction-cache"), false);
  equal(response.headers.has("access-control-max-age"), false);
  equal(response.headers.get("cache-control"), "private, no-store");
  equal((await response.json()).reason, "queued");
});

Deno.test("Toby's player fields pass through, and stay off until switched on", async () => {
  const body = JSON.stringify({
    version: 2,
    game: { whiteFideId: "1503014", date: "2027-01-02" },
  });
  for (const on of [false, true]) {
    let sent: unknown;
    const response = await proxy((_url, init) => {
      sent = init.body;
      return Promise.resolve(new Response("{}"));
    }, on ? { TOBY_PLAYER_FIELDS: "on" } : {})(
      new Request(nextMove(), { body }),
    );
    equal(sent, body);
    equal(response.headers.get("x-toby-player-fields"), on ? "on" : null);
  }
});

Deno.test("video search forwards the member and keeps the answer private", async () => {
  const searchUrl =
    "https://edge.test/functions/v1/gamebase-proxy/api/collections/videos/search";
  const body = JSON.stringify({ q: "Gukesh Sindarov" });
  let calls = 0;
  const handle = proxy((url, init) => {
    calls++;
    equal(url, "https://upstream.test/api/collections/videos/search");
    equal(init.method, "POST");
    const headers = new Headers(init.headers);
    equal(headers.get("authorization"), userToken);
    equal(headers.get("x-api-key"), "server");
    equal(init.body, body);
    return Promise.resolve(new Response("{}"));
  });

  const signedOut = await handle(new Request(searchUrl, {
    method: "POST",
    headers: { apikey: "public" },
    body,
  }));
  equal(signedOut.status, 401);
  equal(calls, 0);

  const member = await handle(new Request(searchUrl, {
    method: "POST",
    headers: { apikey: "public", authorization: userToken },
    body,
  }));
  equal(member.status, 200);
  equal(member.headers.get("cache-control"), "private, no-store");
  equal(calls, 1);
});

Deno.test("a caller hanging up during a long poll aborts the upstream request", async () => {
  const held = heldUpstream();
  const caller = new AbortController();
  const answer = proxy(held.upstream)(nextMove(caller.signal));
  await held.reached;
  equal(held.signal()?.aborted, false);

  caller.abort();
  const response = await answer;
  equal(held.signal()?.aborted, true);
  equal(response.status, 502);
});

Deno.test("a caller hanging up mid-body aborts the upstream request", async () => {
  let signal: AbortSignal | undefined;
  const caller = new AbortController();
  const response = await proxy((_input, init) => {
    signal = init.signal ?? undefined;
    return Promise.resolve(
      new Response(
        new ReadableStream<Uint8Array>({
          start(controller) {
            controller.enqueue(new TextEncoder().encode("{"));
          },
        }),
        { status: 200, headers: { "content-type": "application/json" } },
      ),
    );
  })(nextMove(caller.signal));
  const reader = response.body!.getReader();
  await reader.read();

  caller.abort();
  equal(signal?.aborted, true);
  await reader.cancel();
});

Deno.test("an answer is relayed as the upstream body, with no step in between", async () => {
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(new TextEncoder().encode('{"stage":"final"}'));
      controller.close();
    },
  });
  const response = await proxy(() =>
    Promise.resolve(
      new Response(body, {
        status: 200,
        headers: { "content-type": "application/json" },
      }),
    )
  )(nextMove());
  equal(response.body, body);
  equal((await response.json()).stage, "final");
});

Deno.test("an empty answer is relayed empty", async () => {
  const response = await proxy(() =>
    Promise.resolve(new Response(null, { status: 204 }))
  )(nextMove());
  equal(response.status, 204);
  equal(response.body, null);
});

Deno.test("an author's offer is PATCHed upstream with its body, as the member", async () => {
  const id = "11111111-2222-4333-8444-555555555555";
  const body = JSON.stringify({
    access: "premium_or_paid",
    priceTier: 1,
    premiumPriceTier: null,
  });
  let seen: { url: string; method?: string; body?: string; auth?: string } = {
    url: "",
  };
  const handle = proxy((input, init) => {
    seen = {
      url: input,
      method: init.method,
      body: typeof init.body === "string" ? init.body : undefined,
      auth: new Headers(init.headers).get("authorization") ?? undefined,
    };
    return Promise.resolve(new Response('{"status":"success","data":{}}', {
      status: 200,
      headers: { "content-type": "application/json" },
    }));
  });
  const url =
    `https://edge.test/functions/v1/gamebase-proxy/api/superadmin/collections/${id}`;
  const anonymous = await handle(new Request(url, {
    method: "PATCH",
    headers: { apikey: "public", authorization: "Bearer public" },
    body,
  }));
  equal(anonymous.status, 401);
  const response = await handle(new Request(url, {
    method: "PATCH",
    headers: {
      apikey: "public",
      authorization: userToken,
      "content-type": "application/json",
    },
    body,
  }));
  equal(response.status, 200);
  equal(seen.method, "PATCH");
  equal(seen.url, `https://upstream.test/api/superadmin/collections/${id}`);
  equal(seen.body, body);
  equal(seen.auth, userToken);
  equal(response.headers.get("cache-control"), "private, no-store");
  const preflight = await handle(new Request(url, { method: "OPTIONS" }));
  equal(
    /\bPATCH\b/.test(
      preflight.headers.get("access-control-allow-methods") ?? "",
    ),
    true,
  );
});

const previewBase = "https://edge.test/functions/v1/gamebase-proxy/api/player/";
function previewToken(overrides: Record<string, unknown> = {}) {
  const claims = {
    sub: "account-a",
    role: "authenticated",
    exp: Math.floor(Date.now() / 1000) + 3600,
    ...overrides,
  };
  return `Bearer e30.${
    btoa(JSON.stringify(claims)).replaceAll("=", "")
  }.signature`;
}
const previewBearer = previewToken();
const appOrigin = "https://app.chessever.com";
const fidePreview = previewBase + "fide/1503014/download-preview";

Deno.test("preview rejects guests, third-party origins and query parameters at the edge", async () => {
  let calls = 0;
  const handle = proxy(() => {
    calls++;
    return Promise.resolve(new Response("{}"));
  });
  for (
    const authorization of [
      "",
      "Bearer public",
      "Bearer bad",
      userToken,
      previewToken({ is_anonymous: true }),
      previewToken({ role: "anon" }),
      previewToken({ exp: 1 }),
    ]
  ) {
    const res = await handle(
      new Request(fidePreview, {
        headers: { apikey: "public", authorization },
      }),
    );
    equal(res.status, 401);
    equal(res.headers.get("access-control-allow-origin"), appOrigin);
    equal(res.headers.get("cache-control"), "private, no-store");
  }
  const headers = { apikey: "public", authorization: previewBearer };
  equal(
    (await handle(
      new Request(fidePreview, {
        headers: { authorization: previewBearer },
      }),
    )).status,
    401,
  );
  for (const origin of ["null", "https://app.chessever.com.example.org"]) {
    for (const method of ["OPTIONS", "GET"]) {
      const res = await handle(
        new Request(fidePreview, {
          method,
          headers: { ...headers, origin },
        }),
      );
      equal(res.status, 403);
      equal(res.headers.has("access-control-allow-origin"), false);
    }
  }
  equal(
    (await handle(new Request(fidePreview + "?extra=1", { headers }))).status,
    400,
  );
  equal(calls, 0);
});

Deno.test("web and native previews relay member identity, private results and retry hints", async () => {
  const handle = proxy((url, init) => {
    const headers = new Headers(init.headers);
    equal(headers.get("authorization"), previewBearer);
    equal(headers.get("x-api-key"), "server");
    equal(init.redirect, "error");
    equal(init.method, "GET");
    if (
      url === "https://upstream.test/api/player/fide/1503014/download-preview"
    ) {
      return Promise.resolve(
        new Response("{}", {
          status: 429,
          headers: { "Retry-After": "9" },
        }),
      );
    }
    equal(
      url,
      "https://upstream.test/api/player/64b9496d-4b09-46e1-9999-8945ae6e65e8/download-preview",
    );
    return Promise.resolve(Response.json({ data: { totalGames: 7 } }));
  });
  const headers = {
    apikey: "public",
    authorization: previewBearer,
    "x-api-key": "caller",
  };
  const preflight = await handle(
    new Request(fidePreview, {
      method: "OPTIONS",
      headers: { origin: appOrigin },
    }),
  );
  equal(preflight.status, 204);
  equal(preflight.headers.get("access-control-allow-origin"), appOrigin);
  equal(preflight.headers.get("access-control-allow-methods"), "GET,OPTIONS");
  const web = await handle(
    new Request(fidePreview, {
      headers: { ...headers, origin: appOrigin },
    }),
  );
  equal(web.status, 429);
  equal(web.headers.get("access-control-allow-origin"), appOrigin);
  equal(web.headers.get("retry-after"), "9");
  equal(web.headers.get("cache-control"), "private, no-store");
  equal(web.headers.get("vary"), "Authorization, Origin");
  const native = await handle(
    new Request(
      previewBase + "64b9496d-4b09-46e1-9999-8945ae6e65e8/download-preview",
      { headers },
    ),
  );
  equal(native.status, 200);
  equal(native.headers.get("cache-control"), "private, no-store");
  equal((await native.json()).data.totalGames, 7);
});
