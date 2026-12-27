import {
  type Dependencies,
  type Job,
  type Outcome,
  providerError,
  timeout,
} from "./types.ts";

const SCOPE = "https://www.googleapis.com/auth/analytics.edit";
// The two web streams that receive the account id: the web app and the Windows
// app. Google accepts any id for any property, so the property itself is checked.
const STREAMS = ["G-06TRX0SNEF", "G-90H74PKQGD"];
const TOKEN_URL = "https://oauth2.googleapis.com/token";
const base64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_")
    .replaceAll("=", "");

async function assertion(email: string, pem: string): Promise<string> {
  const der = Uint8Array.from(
    atob(pem.replace(/-----[^-]+-----/g, "").replace(/\s/g, "")),
    (char) => char.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const now = Math.floor(Date.now() / 1000);
  const text = new TextEncoder();
  const unsigned = [
    { alg: "RS256", typ: "JWT" },
    { iss: email, scope: SCOPE, aud: TOKEN_URL, iat: now, exp: now + 600 },
  ].map((part) => base64url(text.encode(JSON.stringify(part)))).join(".");
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    text.encode(unsigned),
  );
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

// GA4 Admin API. A service account with Editor on just these properties: it has
// no personal login behind it and no refresh token that can lapse. Google
// confirms receipt only; there is no way to ask whether the deletion is done.
export async function eraseGoogleAnalytics(
  job: Job,
  deps: Dependencies,
): Promise<Outcome> {
  const missing = { state: "error", code: "configuration_missing" } as const;
  const properties = [
    ...new Set(
      (deps.env("GOOGLE_ANALYTICS_PROPERTY_IDS") ?? "").split(",")
        .map((id) => id.trim()).filter(Boolean),
    ),
  ];
  if (
    !properties.length || properties.length > 10 ||
    properties.some((id) => !/^[0-9]+$/.test(id))
  ) return missing;
  let signed: string;
  try {
    const account = JSON.parse(
      deps.env("GOOGLE_ANALYTICS_SERVICE_ACCOUNT") ?? "",
    );
    signed = await assertion(account.client_email, account.private_key);
  } catch {
    return missing;
  }

  const grant = await deps.fetch(TOKEN_URL, {
    method: "POST",
    redirect: "error",
    signal: timeout(),
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: signed,
    }).toString(),
  });
  if (!grant.ok) {
    return grant.status === 400 ? missing : providerError(grant.status);
  }
  const token = (await grant.json())?.access_token;
  if (typeof token !== "string" || !token) return missing;

  const streams = new Set<string>();
  for (const property of properties) {
    const result = await deps.fetch(
      `https://analyticsadmin.googleapis.com/v1beta/properties/${property}/dataStreams?pageSize=200`,
      {
        headers: { Authorization: `Bearer ${token}` },
        redirect: "error",
        signal: timeout(),
      },
    );
    if (!result.ok) {
      return result.status === 404 ? missing : providerError(result.status);
    }
    const ours = ((await result.json())?.dataStreams ?? [])
      .map((stream: { webStreamData?: { measurementId?: string } }) =>
        stream?.webStreamData?.measurementId
      ).filter((id: string) => STREAMS.includes(id));
    if (!ours.length) return { state: "error", code: "wrong_project" };
    ours.forEach((id: string) => streams.add(id));
  }
  if (streams.size !== STREAMS.length) return missing;
  if (job.dry_run) return { state: "dry_run", result: "would_delete" };

  const receipts: string[] = [];
  for (const property of properties) {
    const result = await deps.fetch(
      `https://analyticsadmin.googleapis.com/v1alpha/properties/${property}:submitUserDeletion`,
      {
        method: "POST",
        redirect: "error",
        signal: timeout(),
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ userId: job.user_id }),
      },
    );
    if (result.status === 404) return missing;
    if (!result.ok) return providerError(result.status);
    const time = (await result.json())?.deletionRequestTime;
    if (typeof time !== "string" || !Number.isFinite(Date.parse(time))) {
      return { state: "error", code: "provider_unavailable" };
    }
    receipts.push(`${property}@${time}`);
  }
  return { state: "done", outcome: "accepted", ref: receipts.join(",") };
}
