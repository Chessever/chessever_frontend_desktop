export type Job = {
  id: string;
  user_id: string;
  kind: string;
  payload: Record<string, unknown>;
  lease_token: string;
  submitted_at?: string | null;
  provider_ref?: string | null;
  /** Set by each claim. Anything but an explicit false means: only look. */
  dry_run?: boolean;
};
export type ErrorCode =
  | "configuration_missing"
  | "provider_unavailable"
  | "rate_limited"
  | "invalid_payload"
  | "request_failed"
  | "account_active"
  | "shared_with_active_account"
  | "subscription_running"
  | "lifetime_purchase"
  | "entitlement_active"
  | "wrong_project"
  | "waiting_for_provider"
  | "not_confirmed";
export type Outcome =
  | { state: "error"; code: ErrorCode }
  | {
    state: "done";
    outcome: "erased" | "accepted" | "not_found" | "no_identifier";
    ref?: string;
  }
  | { state: "submitted"; ref?: string; checkAfter: number }
  | { state: "dry_run"; result: string };
export type Environment = (name: string) => string | undefined;
// A synchronous response is also useful for deterministic, network-free tests.
export type Fetcher = (
  url: string,
  options?: RequestInit,
) => Promise<Response> | Response;
export type Dependencies = {
  env: Environment;
  fetch: Fetcher;
  /** Those of the ids that belong to somebody who still has an account. */
  conflicts: (userId: string, ids: string[]) => Promise<string[]>;
  noteIdentities: (
    job: Job,
    identities: { appsflyer_id: string; app_id: string }[],
  ) => Promise<void>;
};
export const timeout = () => AbortSignal.timeout(8_000);

export function providerError(status: number): Outcome {
  return {
    state: "error",
    code: status === 429
      ? "rate_limited"
      : status === 401 || status === 403
      ? "configuration_missing"
      : status === 400
      ? "request_failed"
      : "provider_unavailable",
  };
}
