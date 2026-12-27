import {
  type Dependencies,
  type Job,
  type Outcome,
  providerError,
  timeout,
} from "./types.ts";

const ENDPOINT = "https://hq1.appsflyer.com/api/gdpr/v1/opendsr_requests";
const PLATFORM: Record<string, string> = {
  "id6752567269": "ios",
  "com.chessEver.app": "android",
};
type Identity = { appsflyer_id: string; app_id: string };

// The same job and device always give the same request id, so asking again after
// a lost answer cannot open a second request.
async function requestId(job: Job, identity: Identity): Promise<string> {
  const hash = new Uint8Array(
    await crypto.subtle.digest(
      "SHA-256",
      new TextEncoder().encode(
        `${job.id}|${identity.app_id}|${identity.appsflyer_id}`,
      ),
    ),
  ).slice(0, 16);
  hash[6] = (hash[6] & 0x0f) | 0x40;
  hash[8] = (hash[8] & 0x3f) | 0x80;
  const hex = [...hash].map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
  return hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, "$1-$2-$3-$4-$5");
}

// OpenDSR takes one device id per request. AppsFlyer accepts our own account id
// only after login events this app never sent, so it is not used here.
export async function eraseAppsFlyer(
  job: Job,
  deps: Dependencies,
): Promise<Outcome> {
  const raw = job.payload.identities ?? [];
  if (!Array.isArray(raw) || raw.length > 20) {
    return { state: "error", code: "invalid_payload" };
  }
  // An app or id we cannot ask about must not hold up the ones we can.
  const identities = (raw as Identity[]).filter((identity) =>
    /^\d{8,20}-\d{4,25}$/.test(String(identity?.appsflyer_id)) &&
    Object.hasOwn(PLATFORM, String(identity?.app_id))
  );
  const skipped = raw.length - identities.length;
  const note = skipped ? `skipped:${skipped}` : undefined;
  if (!identities.length) {
    return job.dry_run
      ? { state: "dry_run", result: "no_identifier" }
      : { state: "done", outcome: "no_identifier", ref: note };
  }
  const token = deps.env("APPSFLYER_API_TOKEN_V2");
  if (!token) return { state: "error", code: "configuration_missing" };
  const headers = {
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  const requests = await Promise.all(
    identities.map(async (identity) => ({
      identity,
      id: await requestId(job, identity),
    })),
  );

  if (job.submitted_at) {
    let open = false;
    for (const { id } of requests) {
      const result = await deps.fetch(`${ENDPOINT}/${id}`, {
        headers,
        signal: timeout(),
        redirect: "error",
      });
      if (!result.ok) {
        // e214: AppsFlyer does not know this request (any more).
        return /\be214\b/i.test(await result.text())
          ? { state: "error", code: "not_confirmed" }
          : providerError(result.status);
      }
      const status = (await result.json())?.request_status;
      if (status === "completed") continue;
      if (status !== "pending" && status !== "in_progress") {
        return { state: "error", code: "not_confirmed" };
      }
      open = true;
    }
    return open
      ? { state: "submitted", checkAfter: 86_400 }
      : { state: "done", outcome: "erased" };
  }

  // One phone can carry a deleted account and somebody's current one.
  if (
    (await deps.conflicts(
      job.user_id,
      identities.map((identity) => identity.appsflyer_id),
    )).length
  ) {
    return job.dry_run
      ? { state: "dry_run", result: "would_keep:shared_with_active_account" }
      : { state: "error", code: "shared_with_active_account" };
  }
  if (job.dry_run) return { state: "dry_run", result: "would_delete" };
  for (const { identity, id } of requests) {
    const result = await deps.fetch(ENDPOINT, {
      method: "POST",
      headers,
      signal: timeout(),
      redirect: "error",
      body: JSON.stringify({
        subject_request_id: id,
        subject_request_type: "erasure",
        submitted_time: new Date().toISOString().replace(/\.\d+Z$/, "Z"),
        subject_identities: [{
          identity_type: "appsflyer_id",
          identity_value: identity.appsflyer_id,
          identity_format: "raw",
        }],
        property_id: identity.app_id,
        platform: PLATFORM[identity.app_id],
        api_version: "0.1",
      }),
    });
    if (result.ok) continue;
    const text = await result.text();
    if (/\be213\b/i.test(text)) continue; // this very request exists
    // An open request for this device, perhaps for another deleted account:
    // wait for its end, then ask for ours.
    return /\be21[25]\b/i.test(text)
      ? { state: "error", code: "waiting_for_provider" }
      : providerError(result.status);
  }
  return {
    state: "submitted",
    ref: [...requests.map(({ id }) => id), ...(note ? [note] : [])].join(","),
    checkAfter: 86_400,
  };
}
