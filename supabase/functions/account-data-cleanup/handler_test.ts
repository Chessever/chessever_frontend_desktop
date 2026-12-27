import { createHandler, processJob } from "./handler.ts";
import type { Environment, Fetcher, Job, Outcome } from "./types.ts";

function assert(
  condition: unknown,
  description = "assertion failed",
): asserts condition {
  if (!condition) throw new Error(description);
}
const user = "00000000-0000-4000-8000-000000000001";
const other = "00000000-0000-4000-8000-000000000002";
const job: Job = {
  id: "10000000-0000-4000-8000-000000000001",
  user_id: user,
  lease_token: "20000000-0000-4000-8000-000000000001",
  kind: "storage",
  payload: {
    bucket_id: "profile-avatars",
    path: `${user}/30000000-0000-4000-8000-000000000001.jpg`,
  },
};
const values: Record<string, string> = {
  SUPABASE_URL: "https://example.invalid",
  SUPABASE_SERVICE_ROLE_KEY: "synthetic-service",
  ACCOUNT_CLEANUP_CRON_SECRET: "synthetic-cron",
  ONESIGNAL_APP_ID: "40000000-0000-4000-8000-000000000001",
  ONESIGNAL_REST_API_KEY: "synthetic-onesignal",
  REVENUECAT_ERASURE_API_KEY: "synthetic-revenuecat",
  REVENUECAT_PROJECT_ID: "projtest",
  REVENUECAT_STORE_AND_STRIPE_ONLY: "true",
};
const env: Environment = (name) => values[name];
const failFetch: Fetcher = () => {
  throw new Error("unexpected network");
};
/** Runs one job; `live` lists the ids that still belong to an account. */
async function outcome(
  target: Job,
  options: {
    env: Environment;
    fetch: Fetcher;
    live?: string[];
    noted?: unknown[];
  },
): Promise<Outcome> {
  return await processJob(target, {
    env: options.env,
    fetch: options.fetch,
    conflicts: (_, ids) =>
      Promise.resolve(ids.filter((id) => options.live?.includes(id))),
    noteIdentities: (_, identities) => {
      options.noted?.push(...identities);
      return Promise.resolve();
    },
  });
}
/** Null when finished, else the error code. */
async function run(target: Job, options: { env: Environment; fetch: Fetcher }) {
  const result = await outcome(target, options);
  return result.state === "error" ? result.code : null;
}
const request = (
  token = "synthetic-service",
  body: object = { user_id: user },
) =>
  new Request("https://example.invalid/cleanup", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify(body),
  });

Deno.test("client JWT and absent authentication cannot claim jobs", async () => {
  const handle = createHandler({ env, fetch: failFetch });
  assert((await handle(request("synthetic-client-jwt"))).status === 401);
  assert(
    (await handle(
      new Request("https://example.invalid/cleanup", { method: "POST" }),
    )).status === 401,
  );
});

Deno.test("rejects malformed scope and excessive batches before network", async () => {
  const handle = createHandler({ env, fetch: failFetch });
  for (
    const body of [{ user_id: "../someone" }, { limit: 100 }, { limit: 0 }, {
      user_id: null,
    }, { arbitrary: true }]
  ) {
    assert((await handle(request("synthetic-service", body))).status === 400);
  }
  assert(
    (await handle(new Request("https://example.invalid/cleanup"))).status ===
      405,
  );
});

Deno.test("storage removes exactly one own avatar through the Storage API", async () => {
  let called = false;
  const result = await run(job, {
    env,
    fetch: (url, options) => {
      called = true;
      assert(
        String(url) ===
          "https://example.invalid/storage/v1/object/profile-avatars",
      );
      assert(options?.method === "DELETE");
      assert(options?.redirect === "error");
      assert(
        JSON.stringify(JSON.parse(String(options?.body))) ===
          JSON.stringify({ prefixes: [job.payload.path] }),
      );
      return new Response("[]");
    },
  });
  assert(called && result === null);
});

Deno.test("storage rejects another account, legal receipts, traversal and wildcard payloads", async () => {
  for (
    const payload of [
      {
        bucket_id: "profile-avatars",
        path: `${other}/30000000-0000-4000-8000-000000000001.jpg`,
      },
      {
        bucket_id: "payout-receipts",
        path: `${user}/30000000-0000-4000-8000-000000000001.jpg`,
      },
      { bucket_id: "profile-avatars", path: `${user}/../other.jpg` },
      { bucket_id: "profile-avatars", path: `${user}/%` },
      {
        bucket_id: "profile-avatars",
        path: `${user}/------------------------------------.jpg`,
      },
    ]
  ) {
    assert(
      await run({ ...job, payload }, { env, fetch: failFetch }) ===
        "invalid_payload",
    );
  }
});

Deno.test("OneSignal uses verified external_id delete and Key authorization", async () => {
  assert(
    await run({ ...job, kind: "onesignal" }, {
      env,
      fetch: (url, options) => {
        assert(
          String(url) ===
            `https://api.onesignal.com/apps/${values.ONESIGNAL_APP_ID}/users/by/external_id/${user}`,
        );
        assert(
          new Headers(options?.headers).get("Authorization") ===
            "Key synthetic-onesignal",
        );
        assert(options?.method === "DELETE");
        return new Response(null, { status: 202 });
      },
    }) === null,
  );
});

Deno.test("Gamebase erasure binds trusted project and queued UID, not job payload", async () => {
  const gamebaseEnv: Environment = (name) =>
    ({
      GAMEBASE_ACCOUNT_ERASURE_SECRET: "synthetic-erasure-secret",
      GAMEBASE_AUTH_PROJECT: "abcdefghijklmnopqrst",
    } as Record<string, string>)[name];
  assert(
    await run({
      ...job,
      kind: "gamebase",
      payload: { auth_project: "another-project", user_id: other },
    }, {
      env: gamebaseEnv,
      fetch: (url, options) => {
        assert(
          url === "https://service.chessever.com/api/internal/account-erasure",
        );
        assert(options?.method === "POST" && options.redirect === "error");
        assert(
          new Headers(options.headers).get("Authorization") ===
            "Bearer synthetic-erasure-secret",
        );
        const body = JSON.parse(String(options.body));
        assert(
          body.user_id === user && body.auth_project === "abcdefghijklmnopqrst",
        );
        return Response.json({ erased: true });
      },
    }) === null,
  );
});

Deno.test("Gamebase 202, 404 and malformed success retain the job for retry", async () => {
  const gamebaseEnv: Environment = (name) =>
    name === "GAMEBASE_AUTH_PROJECT"
      ? "abcdefghijklmnopqrst"
      : name === "GAMEBASE_ACCOUNT_ERASURE_SECRET"
      ? "synthetic-erasure-secret"
      : undefined;
  for (
    const result of [
      Response.json({ erased: false, pending: true }, { status: 202 }),
      new Response(null, { status: 404 }),
      Response.json({}),
    ]
  ) {
    assert(
      await run({ ...job, kind: "gamebase" }, {
        env: gamebaseEnv,
        fetch: () => result,
      }) === "provider_unavailable",
    );
  }
});

Deno.test("drain scopes claims, propagates unguessable lease and reports pending", async () => {
  const calls: string[] = [];
  const handle = createHandler({
    env,
    fetch: (url, options) => {
      const path = new URL(String(url)).pathname;
      calls.push(path);
      const body = options?.body ? JSON.parse(String(options.body)) : {};
      if (path.endsWith("/account_claim_cleanup_jobs")) {
        assert(body.p_user_id === user && body.p_limit === 10);
        return Response.json([job]);
      }
      if (path.endsWith("/account_erasure_conflicts")) {
        return Response.json([]);
      }
      if (path.endsWith("/account_complete_cleanup_job")) {
        assert(body.p_id === job.id && body.p_lease_token === job.lease_token);
        assert(body.p_outcome === "accepted");
        return Response.json(null);
      }
      if (path.endsWith("/account_cleanup_pending")) return Response.json(true);
      if (path === "/storage/v1/object/profile-avatars") {
        return Response.json([]);
      }
      throw new Error("unexpected request");
    },
  });
  const result = await handle(request());
  assert(result.status === 200);
  const body = await result.json();
  assert(body.completed === 1 && body.data_removal_pending === true);
  assert(calls.length === 5);
});

Deno.test("provider exception is sanitized and failed job is acknowledged for retry", async () => {
  let ack = false;
  const handle = createHandler({
    env,
    fetch: (url, options) => {
      const path = new URL(String(url)).pathname;
      if (path.endsWith("/account_claim_cleanup_jobs")) {
        return Response.json([job]);
      }
      if (path.endsWith("/account_finish_cleanup_job")) {
        const body = JSON.parse(String(options?.body));
        ack = body.p_success === false &&
          body.p_error_code === "request_failed";
        return Response.json(null);
      }
      if (path.endsWith("/account_cleanup_pending")) return Response.json(true);
      throw new Error("sensitive synthetic failure details");
    },
  });
  const result = await handle(request());
  assert(result.status === 200 && ack);
  assert(!(await result.text()).includes("sensitive"));
});

Deno.test("failed lease acknowledgment reports pending and never claims success", async () => {
  const handle = createHandler({
    env,
    fetch: (url) => {
      const path = new URL(String(url)).pathname;
      if (path.endsWith("/account_claim_cleanup_jobs")) {
        return Response.json([job]);
      }
      if (path.endsWith("/account_complete_cleanup_job")) {
        return new Response("private internal error", { status: 500 });
      }
      return Response.json([]);
    },
  });
  const result = await handle(request());
  assert(result.status === 503);
  const text = await result.text();
  assert(
    text.includes('"data_removal_pending":true') && !text.includes("private"),
  );
});

Deno.test("cron secret can drain due work without a caller-supplied identity", async () => {
  const handle = createHandler({
    env,
    fetch: (_url, options) => {
      assert(JSON.parse(String(options?.body)).p_user_id === null);
      return Response.json([]);
    },
  });
  const result = await handle(request("synthetic-cron", {}));
  assert(result.status === 200 && (await result.json()).processed === 0);
});

const device = "1234567890123-1234567";
/** RevenueCat with one customer; records every deletion. */
function revenueCat(
  options: { aliases?: string[]; subscriptions?: object[]; status?: number },
) {
  const deleted: string[] = [];
  const fetch: Fetcher = (url, init) => {
    const path = new URL(url).pathname;
    assert(path.startsWith(`/v2/projects/projtest/customers/${user}`));
    if (options.status) return new Response(null, { status: options.status });
    if (init?.method === "DELETE") {
      deleted.push(path);
      return Response.json({ id: user });
    }
    if (path.endsWith("/aliases")) {
      return Response.json({
        items: (options.aliases ?? [user]).map((id) => ({ id })),
      });
    }
    if (path.endsWith("/subscriptions")) {
      return Response.json({ items: options.subscriptions ?? [] });
    }
    return Response.json({
      id: user,
      last_seen_platform: "iOS",
      attributes: { items: [{ name: "$appsflyerId", value: device }] },
    });
  };
  return { fetch, deleted };
}
const rcJob: Job = { ...job, kind: "revenuecat", payload: {} };

Deno.test("wrong id is never deleted: a live account blocks every provider before any request", async () => {
  for (
    const kind of [
      "revenuecat",
      "ga4",
      "appsflyer",
      "amplitude",
      "onesignal",
      "gamebase",
      "storage",
    ]
  ) {
    const result = await outcome({ ...job, kind }, {
      env: () => "configured",
      fetch: failFetch,
      live: [user],
    });
    assert(
      result.state === "error" && result.code === "account_active",
      kind,
    );
  }
});

Deno.test("wrong id is never deleted: a RevenueCat alias or phone of a live account is kept", async () => {
  const shared = revenueCat({ aliases: [user, other] });
  const result = await outcome(rcJob, {
    env,
    fetch: shared.fetch,
    live: [other],
  });
  assert(
    result.state === "error" && result.code === "shared_with_active_account",
  );
  const phone = await outcome({
    ...job,
    kind: "appsflyer",
    payload: {
      identities: [{ appsflyer_id: device, app_id: "com.chessEver.app" }],
    },
  }, { env: () => "token", fetch: failFetch, live: [device] });
  assert(
    phone.state === "error" && phone.code === "shared_with_active_account",
  );
  assert(shared.deleted.length === 0);
});

Deno.test("RevenueCat keeps a running subscription, and deletes once it has ended", async () => {
  for (
    const subscription of [
      { store: "app_store", status: "active", gives_access: true },
      {
        store: "stripe",
        status: "in_billing_retry",
        gives_access: false,
        auto_renewal_status: "will_renew",
      },
    ]
  ) {
    const running = revenueCat({ subscriptions: [subscription] });
    const result = await outcome(rcJob, { env, fetch: running.fetch });
    assert(result.state === "error" && result.code === "subscription_running");
    assert(running.deleted.length === 0);
  }
  const ended = revenueCat({
    subscriptions: [
      { store: "app_store", status: "expired", gives_access: false },
      { store: "promotional", status: "active", gives_access: true },
    ],
  });
  const noted: unknown[] = [];
  const result = await outcome(rcJob, { env, fetch: ended.fetch, noted });
  assert(result.state === "submitted" && ended.deleted.length === 1);
  // The only place that knows the phone's AppsFlyer id is read before it goes.
  assert(
    JSON.stringify(noted) ===
      JSON.stringify([{ appsflyer_id: device, app_id: "id6752567269" }]),
  );
  const confirmed = await outcome({
    ...rcJob,
    submitted_at: new Date().toISOString(),
  }, { env, fetch: revenueCat({ status: 404 }).fetch });
  assert(confirmed.state === "done" && confirmed.outcome === "erased");
});

Deno.test("a dry run looks but never deletes", async () => {
  const provider = revenueCat({});
  const dry = await outcome({ ...rcJob, dry_run: true }, {
    env,
    fetch: provider.fetch,
  });
  assert(dry.state === "dry_run" && dry.result === "would_delete");
  assert(provider.deleted.length === 0);
  for (const kind of ["amplitude", "appsflyer", "storage", "onesignal"]) {
    const result = await outcome({
      ...job,
      kind,
      dry_run: true,
      payload: {
        identities: [{ appsflyer_id: device, app_id: "id6752567269" }],
      },
    }, { env: () => "configured", fetch: failFetch });
    assert(result.state === "dry_run", kind);
  }
});

Deno.test("a missing key leaves every provider's request waiting", async () => {
  for (const kind of ["revenuecat", "ga4", "amplitude", "onesignal"]) {
    assert(
      await run({ ...job, kind, payload: {} }, {
        env: () => undefined,
        fetch: failFetch,
      }) === "configuration_missing",
      kind,
    );
  }
  assert(
    await run({
      ...job,
      kind: "appsflyer",
      payload: {
        identities: [{ appsflyer_id: device, app_id: "id6752567269" }],
      },
    }, { env: () => undefined, fetch: failFetch }) === "configuration_missing",
  );
});

Deno.test("upstream 429/503 and permission failures produce fixed codes", async () => {
  for (
    const [status, expected] of [[429, "rate_limited"], [
      503,
      "provider_unavailable",
    ], [403, "configuration_missing"]] as const
  ) {
    assert(
      await run(rcJob, { env, fetch: revenueCat({ status }).fetch }) ===
        expected,
    );
  }
});

Deno.test("Google Analytics signs in as the service account and asks every property", async () => {
  const pair = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
  const pkcs8 = new Uint8Array(
    await crypto.subtle.exportKey("pkcs8", pair.privateKey),
  );
  const gaEnv: Environment = (name) =>
    name === "GOOGLE_ANALYTICS_PROPERTY_IDS"
      ? "123, 456"
      : name === "GOOGLE_ANALYTICS_SERVICE_ACCOUNT"
      ? JSON.stringify({
        client_email: "erasure@example.invalid",
        private_key: `-----BEGIN PRIVATE KEY-----\n${
          btoa(String.fromCharCode(...pkcs8))
        }\n-----END PRIVATE KEY-----\n`,
      })
      : undefined;
  const asked: string[] = [];
  const answer = (body: object): Fetcher => async (url, init) => {
    if (url === "https://oauth2.googleapis.com/token") {
      const jwt = new URLSearchParams(String(init?.body)).get("assertion")!;
      const [head, claims, signature] = jwt.split(".");
      const bytes = (text: string) =>
        Uint8Array.from(
          atob(text.replaceAll("-", "+").replaceAll("_", "/")),
          (char) => char.charCodeAt(0),
        );
      assert(
        await crypto.subtle.verify(
          "RSASSA-PKCS1-v1_5",
          pair.publicKey,
          bytes(signature),
          new TextEncoder().encode(`${head}.${claims}`),
        ),
      );
      return Response.json({ access_token: "synthetic-access" });
    }
    assert(JSON.parse(String(init?.body)).userId === user);
    asked.push(url);
    return Response.json(body);
  };
  const target = { ...job, kind: "ga4" };
  const done = await outcome(target, {
    env: gaEnv,
    fetch: answer({ deletionRequestTime: "2026-12-27T10:00:00Z" }),
  });
  assert(done.state === "done" && done.outcome === "accepted");
  assert(asked.length === 2 && done.ref?.startsWith("123@2026"));
  assert(
    await run(target, { env: gaEnv, fetch: answer({}) }) ===
      "provider_unavailable",
  );
});

Deno.test("AppsFlyer is asked under one stable request id and only finishes when confirmed", async () => {
  const target: Job = {
    ...job,
    kind: "appsflyer",
    payload: { identities: [{ appsflyer_id: device, app_id: "id6752567269" }] },
  };
  const ids: string[] = [];
  let answer = () => Response.json({}, { status: 201 });
  const post: Fetcher = (_, init) => {
    const body = JSON.parse(String(init?.body));
    assert(body.property_id === "id6752567269");
    assert(body.subject_identities[0].identity_value === device);
    ids.push(body.subject_request_id);
    return answer();
  };
  const configured: Environment = () => "synthetic-token";
  const first = await outcome(target, { env: configured, fetch: post });
  answer = () => new Response("e215: already pending", { status: 400 });
  const again = await outcome(target, { env: configured, fetch: post });
  assert(first.state === "submitted" && again.state === "submitted");
  assert(ids[0] === ids[1] && ids[0][14] === "4");
  for (
    const [status, expected] of [["pending", "submitted"], [
      "completed",
      "done",
    ], ["canceled", "error"]]
  ) {
    const result = await outcome(
      { ...target, submitted_at: new Date().toISOString() },
      {
        env: configured,
        fetch: (url) => {
          assert(url.endsWith(ids[0]));
          return Response.json({ request_status: status });
        },
      },
    );
    assert(result.state === expected, status);
  }
  const none = await outcome({ ...target, payload: {} }, {
    env: configured,
    fetch: failFetch,
  });
  assert(none.state === "done" && none.outcome === "no_identifier");
});

Deno.test("Amplitude waits for its own confirmation and never guesses success", async () => {
  const target: Job = { ...job, kind: "amplitude" };
  const configured: Environment = () => "synthetic-key";
  const ask = (body: object) =>
    outcome(target, {
      env: configured,
      fetch: (_, init) => {
        assert(JSON.parse(String(init?.body)).user_ids.join() === user);
        return Response.json(body);
      },
    });
  const asked = await ask({
    day: "2026-12-30",
    amplitude_ids: [{ amplitude_id: 77 }],
  });
  assert(asked.state === "submitted" && asked.ref === "77");
  const unknown = await ask({ invalid_ids: [user] });
  assert(unknown.state === "done" && unknown.outcome === "not_found");
  assert((await ask({})).state === "error");
  for (
    const [status, expected] of [["staging", "submitted"], ["done", "done"]]
  ) {
    const result = await outcome({
      ...target,
      submitted_at: new Date().toISOString(),
      provider_ref: "77",
    }, {
      env: configured,
      fetch: () =>
        Response.json([{ status, amplitude_ids: [{ amplitude_id: 77 }] }]),
    });
    assert(result.state === expected, status);
  }
});
