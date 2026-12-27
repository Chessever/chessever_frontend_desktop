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
  const known = deps.env("AMPLITUDE_KNOWN_USER_ID");
  if (!key || !secret || !known) {
    return { state: "error", code: "configuration_missing" };
  }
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

  // Searching is a separate, read-only call. It also takes id prefixes, so only
  // an exact match counts.
  const search = async (id: string) => {
    const result = await deps.fetch(
      `https://amplitude.com/api/2/usersearch?user=${encodeURIComponent(id)}`,
      { headers, signal: timeout(), redirect: "error" },
    );
    if (!result.ok) return result;
    const matches = (await result.json())?.matches;
    if (!Array.isArray(matches)) throw new Error("unexpected_search");
    return matches.filter((match) => match?.user_id === id)
      .map((match) => String(match.amplitude_id));
  };
  const control = await search(known);
  if (control instanceof Response) return providerError(control.status);
  if (!control.length) return { state: "error", code: "wrong_project" };
  const found = await search(job.user_id);
  if (found instanceof Response) return providerError(found.status);
  if (!found.length) {
    return job.dry_run
      ? { state: "dry_run", result: "not_found" }
      : { state: "done", outcome: "not_found" };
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
  // Finished only once Amplitude reports every one of these as done.
  const ids = [...new Set([...amplitudeIds(await result.json()), ...found])]
    .filter((id) => /^\d+$/.test(id));
  return { state: "submitted", ref: ids.join(","), checkAfter: 86_400 };
}
