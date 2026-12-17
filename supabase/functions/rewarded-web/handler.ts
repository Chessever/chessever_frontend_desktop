import { parseCallback, verifyCallback } from "./verification.ts";

const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;
const parent = "/23394476328/chessever_rewarded_web_10min";
const paths = new Map([
  [parent, "23411162831"],
  [parent + "/chessever_rewarded_video_10min", "23411604155"],
]);
const headers = {
  "Access-Control-Allow-Origin": "https://chessever.com",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Cache-Control": "no-store",
};
const reply = (status: number, body: unknown = {}) =>
  Response.json(body, { status, headers });
type Services = {
  enabled: boolean;
  canary?: string;
  getUser: (
    jwt: string,
  ) => Promise<{ id: string; is_anonymous?: boolean } | null>;
  key: (id: string) => Promise<string>;
  rpc: (name: string, args: Record<string, unknown>) => Promise<unknown>;
};

export async function handle(req: Request, api: Services) {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  try {
    if (req.method === "GET") {
      // Only signed fields may select a transaction, placement or attempt.
      let params: URLSearchParams;
      let keyId: string;
      try {
        keyId = parseCallback(req.url).params.get("key_id")!;
      } catch {
        return reply(403);
      }
      const pem = await api.key(keyId);
      try {
        params = await verifyCallback(req.url, pem);
      } catch {
        return reply(403);
      }
      const unit = params.get("ad_unit")!;
      const attempt = params.get("custom_data") || params.get("user_id");
      if (
        unit === "1234567890" && params.get("transaction_id") === "123456789"
      ) return reply(200);
      const id = paths.get(unit) ?? [...paths.values()].find((v) => v === unit);
      const ms = Number(params.get("timestamp"));
      if (
        !id || !attempt || !uuid.test(attempt) ||
        (params.has("user_id") && params.get("user_id") !== attempt) ||
        params.get("reward_amount") !== "10" ||
        params.get("reward_item") !== "minutes" ||
        !Number.isSafeInteger(ms) || Math.abs(Date.now() - ms) > 600000
      ) return reply(403);
      const ok = await api.rpc("rewarded_web_confirm", {
        p_attempt: attempt,
        p_transaction: params.get("transaction_id"),
        p_unit: id,
        p_event_ms: ms,
      });
      return reply(ok === true ? 200 : 403);
    }
    if (req.method !== "POST") return reply(405);
    const bearer = req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)
      ?.[1];
    if (!bearer) return reply(401);
    if (Number(req.headers.get("content-length") ?? 0) > 2048) {
      return reply(413);
    }
    const text = await req.text();
    if (text.length > 2048) return reply(413);
    const body = await Promise.resolve().then(() => JSON.parse(text)).catch(
      () => null,
    );
    if (
      typeof body?.session_token !== "string" ||
      !/^[\w-]{43}$/.test(body.session_token)
    ) return reply(400);
    const viewer = await api.getUser(bearer);
    if (!viewer || viewer.is_anonymous !== false || !uuid.test(viewer.id)) {
      return reply(401);
    }
    const user = viewer.id;
    const bytes = await crypto.subtle.digest(
      "SHA-256",
      new TextEncoder().encode(body.session_token),
    );
    const hash = Array.from(
      new Uint8Array(bytes),
      (b) => b.toString(16).padStart(2, "0"),
    ).join("");
    if (body.action === "prepare") {
      if (!api.enabled && api.canary !== user) {
        return reply(200, { status: "disabled" });
      }
      const id = paths.get(body.unit);
      if (!id) return reply(400);
      const attempt = await api.rpc("rewarded_prepare", {
        p_user: user,
        p_hash: hash,
        p_adunit: "web:" + id,
      });
      if (typeof attempt !== "string" || !uuid.test(attempt)) return reply(503);
      return reply(200, { attempt_id: attempt });
    }
    if (
      body.action === "activate" && typeof body.attempt_id === "string" &&
      uuid.test(body.attempt_id)
    ) {
      return reply(
        200,
        await api.rpc("rewarded_activate", {
          p_user: user,
          p_hash: hash,
          p_attempt: body.attempt_id,
        }),
      );
    }
    return reply(400);
  } catch {
    // Never log callback URLs, bearer credentials, or request bodies.
    return reply(503);
  }
}
