import {
  type Dependencies,
  type Job,
  type Outcome,
  providerError,
  timeout,
} from "./types.ts";

const APPS: Record<string, string> = {
  ios: "id6752567269",
  android: "com.chessEver.app",
};
const RENEWS = [
  "will_renew",
  "has_already_renewed",
  "will_change_product",
  "will_pause",
  "requires_price_increase_consent",
];

// API v2: unlike v1, reading a customer never creates one, and it lists the
// aliases. Deleting a customer never cancels App Store, Play or Stripe billing,
// but it does cancel RevenueCat Billing, so the operator must attest that this
// project does not use that.
export async function eraseRevenueCat(
  job: Job,
  deps: Dependencies,
): Promise<Outcome> {
  const key = deps.env("REVENUECAT_ERASURE_API_KEY");
  const project = deps.env("REVENUECAT_PROJECT_ID");
  if (
    !key || !project || !/^[a-z0-9]+$/i.test(project) ||
    deps.env("REVENUECAT_STORE_AND_STRIPE_ONLY") !== "true"
  ) return { state: "error", code: "configuration_missing" };
  const root = "https://api.revenuecat.com/v2";
  const customer = `/projects/${project}/customers/${job.user_id}`;
  const call = (path: string, method = "GET") =>
    deps.fetch(root + path, {
      method,
      headers: { Authorization: `Bearer ${key}` },
      signal: timeout(),
      redirect: "error",
    });
  // Every page or nothing: a missed alias could be a paying customer.
  const list = async (path: string) => {
    const items: Record<string, unknown>[] = [];
    let after = "";
    for (let page = 0; page < 5; page++) {
      const result = await call(`${path}limit=100${after}`);
      if (!result.ok) return result;
      const body = await result.json();
      if (!Array.isArray(body?.items)) throw new Error("unexpected_list");
      items.push(...body.items);
      if (!body.next_page) return items;
      const last = body.items.at(-1)?.id;
      if (typeof last !== "string") throw new Error("unexpected_page");
      after = `&starting_after=${encodeURIComponent(last)}`;
    }
    throw new Error("too_many_pages");
  };

  if (job.submitted_at) {
    const result = await call(customer);
    if (result.status === 404) return { state: "done", outcome: "erased" };
    if (!result.ok) return providerError(result.status);
    return Date.now() - Date.parse(job.submitted_at) > 7 * 86_400_000
      ? { state: "error", code: "not_confirmed" }
      : { state: "submitted", checkAfter: 6 * 3600 };
  }

  const aliases = await list(`${customer}/aliases?`);
  if (aliases instanceof Response) {
    if (aliases.status !== 404) return providerError(aliases.status);
    await deps.noteIdentities(job, []);
    return job.dry_run
      ? { state: "dry_run", result: "not_found" }
      : { state: "done", outcome: "not_found" };
  }
  const ids = aliases.map((alias) => alias.id);
  if (ids.some((id) => typeof id !== "string")) {
    throw new Error("unexpected_alias");
  }

  const profile = await call(`${customer}?expand=attributes`);
  if (!profile.ok) return providerError(profile.status);
  const body = await profile.json();
  const device = body?.attributes?.items?.find((item: { name?: string }) =>
    item?.name === "$appsflyerId"
  )?.value;
  const app = APPS[String(body?.last_seen_platform ?? "").toLowerCase()];
  await deps.noteIdentities(
    job,
    typeof device === "string" && app
      ? [{ appsflyer_id: device, app_id: app }]
      : [],
  );

  const hold = (code: "shared_with_active_account" | "subscription_running") =>
    job.dry_run
      ? { state: "dry_run", result: `would_keep:${code}` } as const
      : { state: "error", code } as const;
  if (
    (await deps.conflicts(job.user_id, [
      job.user_id,
      String(body?.id ?? job.user_id),
      ...(ids as string[]),
    ])).length
  ) return hold("shared_with_active_account");

  const subscriptions = await list(
    `${customer}/subscriptions?environment=production&`,
  );
  if (subscriptions instanceof Response) {
    return providerError(subscriptions.status);
  }
  if (
    subscriptions.some((item) =>
      item.store !== "promotional" &&
      (item.gives_access === true ||
        (item.status !== "expired" &&
          RENEWS.includes(String(item.auto_renewal_status))))
    )
  ) return hold("subscription_running");

  if (job.dry_run) return { state: "dry_run", result: "would_delete" };
  const result = await call(customer, "DELETE");
  if (result.status === 404) return { state: "done", outcome: "not_found" };
  if (!result.ok) return providerError(result.status);
  return { state: "submitted", checkAfter: 3600 };
}
