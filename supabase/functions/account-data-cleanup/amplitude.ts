import {
  type Dependencies,
  type Job,
  type Outcome,
  providerError,
  timeout,
} from "./types.ts";

const ENDPOINT = "https://amplitude.com/api/2/deletions/users";
const day = (time: number) => new Date(time).toISOString().slice(0, 10);

function amplitudeIds(value: unknown): string[] {
  const entries = Array.isArray(value) ? value : [value];
  return entries.flatMap((entry) =>
    Array.isArray(entry?.amplitude_ids)
      ? entry.amplitude_ids.map((id: unknown) =>
        String(
          typeof id === "object" && id
            ? (id as { amplitude_id?: unknown }).amplitude_id
            : id,
        )
      )
      : []
  ).filter((id) => /^\d+$/.test(id));
}

// User Privacy API v1 with the keys of one project; v2 would need an
// organization-wide key. One person per request keeps one proof per person.
// Amplitude deletes within 30 days and mails its admins for every request.
export async function eraseAmplitude(
  job: Job,
  deps: Dependencies,
): Promise<Outcome> {
  const key = deps.env("AMPLITUDE_API_KEY");
  const secret = deps.env("AMPLITUDE_SECRET_KEY");
  if (!key || !secret) return { state: "error", code: "configuration_missing" };
  const headers = {
    Authorization: `Basic ${btoa(`${key}:${secret}`)}`,
    "Content-Type": "application/json",
  };

  if (job.submitted_at) {
    const asked = (job.provider_ref ?? "").split(",").filter(Boolean);
    if (!asked.length) return { state: "error", code: "invalid_payload" };
    const from = Date.parse(job.submitted_at);
    const result = await deps.fetch(
      `${ENDPOINT}?start_day=${day(from)}&end_day=${
        day(from + 45 * 86_400_000)
      }`,
      { headers, signal: timeout(), redirect: "error" },
    );
    if (!result.ok) return providerError(result.status);
    const jobs = await result.json();
    const finished = new Set(
      amplitudeIds(
        (Array.isArray(jobs) ? jobs : []).filter((entry) =>
          String(entry?.status).toLowerCase() === "done"
        ),
      ),
    );
    if (asked.every((id) => finished.has(id))) {
      return { state: "done", outcome: "erased" };
    }
    return Date.now() - from > 45 * 86_400_000
      ? { state: "error", code: "not_confirmed" }
      : { state: "submitted", checkAfter: 86_400 };
  }

  if (job.dry_run) return { state: "dry_run", result: "would_delete" };
  const result = await deps.fetch(ENDPOINT, {
    method: "POST",
    headers,
    signal: timeout(),
    redirect: "error",
    body: JSON.stringify({
      user_ids: [job.user_id],
      requester: "account-erasure",
      ignore_invalid_id: true,
    }),
  });
  if (!result.ok) return providerError(result.status);
  const body = await result.json();
  const ids = [...new Set(amplitudeIds(body))];
  if (ids.length) {
    return { state: "submitted", ref: ids.join(","), checkAfter: 86_400 };
  }
  const unknown = (Array.isArray(body) ? body : [body]).flatMap((entry) =>
    Array.isArray(entry?.invalid_ids) ? entry.invalid_ids.map(String) : []
  );
  return unknown.includes(job.user_id)
    ? { state: "done", outcome: "not_found" }
    : { state: "error", code: "provider_unavailable" };
}
