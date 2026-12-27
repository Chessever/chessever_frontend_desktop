// Rollout, provider contracts and backlog: ../../deployment/ACCOUNT_ERASURE.md.
// Never log requests, identifiers, upstream bodies, headers, or exception text.
import { eraseAmplitude } from "./amplitude.ts";
import { eraseAppsFlyer } from "./appsflyer.ts";
import { eraseGoogleAnalytics } from "./google_analytics.ts";
import { eraseRevenueCat } from "./revenuecat.ts";
import {
  type Dependencies,
  type Environment,
  type ErrorCode,
  type Fetcher,
  type Job,
  type Outcome,
  timeout,
} from "./types.ts";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function equalSecret(a: string, b: string): boolean {
  const left = new TextEncoder().encode(a);
  const right = new TextEncoder().encode(b);
  let difference = left.length ^ right.length;
  for (let index = 0; index < Math.max(left.length, right.length); index++) {
    difference |= (left[index] ?? 0) ^ (right[index] ?? 0);
  }
  return difference === 0;
}

function response(body: object, status = 200): Response {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

async function ensureDeleted(
  url: string,
  headers: Record<string, string>,
  deps: Pick<Dependencies, "fetch">,
  body?: object,
): Promise<ErrorCode | null> {
  const result = await deps.fetch(url, {
    method: "DELETE",
    headers,
    signal: timeout(),
    redirect: "error",
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
  // Documented provider idempotence: an already absent profile/object is removed.
  if (result.ok || result.status === 404) return null;
  if (result.status === 429) return "rate_limited";
  if (result.status === 401 || result.status === 403) {
    return "configuration_missing";
  }
  return "provider_unavailable";
}

export async function processJob(
  claimed: Job,
  deps: Dependencies,
): Promise<Outcome> {
  const job = { ...claimed, dry_run: claimed.dry_run !== false };
  if (
    !uuid.test(job.user_id) || !uuid.test(job.id) || !uuid.test(job.lease_token)
  ) return { state: "error", code: "invalid_payload" };
  // Checked for every provider right before the request, not only when queued.
  if (
    !job.submitted_at &&
    (await deps.conflicts(job.user_id, [job.user_id])).length
  ) return { state: "error", code: "account_active" };
  switch (job.kind) {
    case "revenuecat":
      return await eraseRevenueCat(job, deps);
    case "ga4":
      return await eraseGoogleAnalytics(job, deps);
    case "appsflyer":
      return await eraseAppsFlyer(job, deps);
    case "amplitude":
      return await eraseAmplitude(job, deps);
  }
  if (job.dry_run) return { state: "dry_run", result: "would_delete" };
  const code = await eraseDirectly(job, deps);
  return code
    ? { state: "error", code }
    : { state: "done", outcome: "accepted" };
}

async function eraseDirectly(
  job: Job,
  deps: Dependencies,
): Promise<ErrorCode | null> {
  if (job.kind === "gamebase") {
    const secret = deps.env("GAMEBASE_ACCOUNT_ERASURE_SECRET");
    const project = deps.env("GAMEBASE_AUTH_PROJECT");
    const endpoint = deps.env("GAMEBASE_ACCOUNT_ERASURE_URL") ??
      "https://service.chessever.com/api/internal/account-erasure";
    if (!secret || !project || !/^[a-z0-9]{20}$/.test(project)) {
      return "configuration_missing";
    }
    const url = new URL(endpoint);
    if (
      url.protocol !== "https:" || url.username || url.password || url.search ||
      url.hash ||
      url.pathname !== "/api/internal/account-erasure"
    ) return "configuration_missing";
    const result = await deps.fetch(endpoint, {
      method: "POST",
      redirect: "error",
      signal: timeout(),
      headers: {
        Authorization: `Bearer ${secret}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ auth_project: project, user_id: job.user_id }),
    });
    if (result.status === 429) return "rate_limited";
    if (result.status === 401 || result.status === 403) {
      return "configuration_missing";
    }
    if (result.status !== 200) return "provider_unavailable";
    const body = await result.json();
    return body?.erased === true ? null : "provider_unavailable";
  }
  if (job.kind === "storage") {
    const { bucket_id: bucket, path } = job.payload;
    // No arbitrary bucket, URL, wildcard, prefix, traversal, or another user's file.
    if (
      bucket !== "profile-avatars" || typeof path !== "string" ||
      !new RegExp(`^${job.user_id}/[0-9a-f-]{36}\\.jpg$`, "i").test(path) ||
      !uuid.test(path.split("/")[1].slice(0, -4))
    ) return "invalid_payload";
    const base = deps.env("SUPABASE_URL");
    const key = deps.env("SUPABASE_SERVICE_ROLE_KEY");
    if (!base || !key) return "configuration_missing";
    return await ensureDeleted(
      `${base.replace(/\/$/, "")}/storage/v1/object/profile-avatars`,
      {
        Authorization: `Bearer ${key}`,
        apikey: key,
        "Content-Type": "application/json",
      },
      deps,
      { prefixes: [path] },
    );
  }
  if (job.kind === "onesignal") {
    const app = deps.env("ONESIGNAL_APP_ID");
    const key = deps.env("ONESIGNAL_REST_API_KEY");
    if (!app || !key) return "configuration_missing";
    if (!uuid.test(app)) return "configuration_missing";
    return await ensureDeleted(
      `https://api.onesignal.com/apps/${app}/users/by/external_id/${job.user_id}`,
      {
        Authorization: `Key ${key}`,
        "Content-Type": "application/json",
      },
      deps,
    );
  }
  return "invalid_payload";
}

export function createHandler(
  deps: { env: Environment; fetch: Fetcher },
): (request: Request) => Promise<Response> {
  return async (request) => {
    if (request.method !== "POST") {
      return response({ error: "method_not_allowed" }, 405);
    }
    const serviceKey = deps.env("SUPABASE_SERVICE_ROLE_KEY");
    const cronSecret = deps.env("ACCOUNT_CLEANUP_CRON_SECRET");
    const authorization =
      request.headers.get("Authorization")?.match(/^Bearer (\S+)$/)?.[1] ?? "";
    if (
      !authorization ||
      !((serviceKey && equalSecret(authorization, serviceKey)) ||
        (cronSecret && equalSecret(authorization, cronSecret)))
    ) return response({ error: "unauthorized" }, 401);
    const base = deps.env("SUPABASE_URL");
    if (!base || !serviceKey) {
      return response({ error: "configuration_missing" }, 503);
    }
    try {
      if (Number(request.headers.get("content-length")) > 1024) {
        return response({ error: "invalid_request" }, 400);
      }
      const raw = await request.text();
      if (new TextEncoder().encode(raw).length > 1024) {
        return response({ error: "invalid_request" }, 400);
      }
      const body = raw ? JSON.parse(raw) : {};
      if (
        !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).some((key) => !["user_id", "limit"].includes(key)) ||
        (body.user_id !== undefined &&
          (typeof body.user_id !== "string" || !uuid.test(body.user_id))) ||
        (body.limit !== undefined &&
          (!Number.isInteger(body.limit) || body.limit < 1 || body.limit > 10))
      ) {
        return response({ error: "invalid_request" }, 400);
      }
      const rpc = async (name: string, payload: object) => {
        const result = await deps.fetch(
          `${base.replace(/\/$/, "")}/rest/v1/rpc/${name}`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${serviceKey}`,
              apikey: serviceKey,
              "Content-Type": "application/json",
            },
            body: JSON.stringify(payload),
            signal: timeout(),
            redirect: "error",
          },
        );
        if (!result.ok) throw new Error("rpc_failed");
        const text = await result.text();
        return text ? JSON.parse(text) : null;
      };
      // Up to ten parallel 8s jobs fit inside the 2min lease and function budget.
      const jobs: Job[] = await rpc("account_claim_cleanup_jobs", {
        p_user_id: body.user_id ?? null,
        p_limit: body.limit ?? 10,
      });
      if (!Array.isArray(jobs) || jobs.length > 10) {
        throw new Error("invalid_jobs");
      }
      let completed = 0;
      await Promise.all(jobs.map(async (job) => {
        let result: Outcome;
        try {
          result = await processJob(job, {
            ...deps,
            conflicts: async (userId, ids) => {
              const found = await rpc("account_erasure_conflicts", {
                p_user_id: userId,
                p_ids: ids,
              });
              if (!Array.isArray(found)) throw new Error("conflicts_unknown");
              return found;
            },
            noteIdentities: (target, identities) =>
              rpc("account_note_identities", {
                p_id: target.id,
                p_lease_token: target.lease_token,
                p_identities: identities,
              }),
          });
        } catch {
          result = { state: "error", code: "request_failed" };
        }
        const lease = { p_id: job.id, p_lease_token: job.lease_token };
        if (result.state === "done") {
          await rpc("account_complete_cleanup_job", {
            ...lease,
            p_outcome: result.outcome,
            p_provider_ref: result.ref ?? null,
          });
          completed++;
        } else if (result.state === "submitted") {
          await rpc("account_submit_cleanup_job", {
            ...lease,
            p_provider_ref: result.ref ?? null,
            p_check_after_seconds: result.checkAfter,
          });
        } else if (result.state === "dry_run") {
          await rpc("account_dry_run_cleanup_job", {
            ...lease,
            p_result: result.result,
          });
        } else {
          await rpc("account_finish_cleanup_job", {
            ...lease,
            p_success: false,
            p_error_code: result.code,
          });
        }
      }));
      const pending = body.user_id
        ? await rpc("account_cleanup_pending", { p_user_id: body.user_id })
        : undefined;
      return response({
        processed: jobs.length,
        completed,
        ...(pending !== undefined ? { data_removal_pending: pending } : {}),
      });
    } catch {
      // Failed acknowledgement leaves the lease/job intact for the next cron run.
      return response({
        error: "cleanup_unavailable",
        data_removal_pending: true,
      }, 503);
    }
  };
}
