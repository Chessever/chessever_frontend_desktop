import { loadAvatars } from "./avatars.mjs";

const ttl = 6 * 3600 * 1000;
let cached: { data: unknown; until: number } | undefined;
let pending: Promise<unknown> | undefined;
let retryAfter = 0;
const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Cache-Control": "no-store",
};

// This public read accepts only the project's client keys. The gateway
// no longer accepts legacy anon JWTs as bearer tokens on this project.
async function isProjectClient(req: Request) {
  const supplied = req.headers.get("apikey");
  if (!supplied) return false;
  const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") || "{}");
  if (
    supplied === Deno.env.get("SUPABASE_ANON_KEY") ||
    Object.values(keys).includes(supplied)
  )
    return true;
  // During client key rotation the REST gateway is authoritative. Only
  // check against the public registry, never forward a user's session.
  if (!supplied.startsWith("eyJ") || supplied.length > 1024) return false;
  try {
    const endpoint = new URL(
      "/rest/v1/creator_channels?select=channel_id&limit=1",
      Deno.env.get("SUPABASE_URL"),
    );
    const response = await fetch(endpoint, {
      method: "HEAD",
      headers: { apikey: supplied },
      redirect: "error",
      signal: AbortSignal.timeout(4000),
    });
    return response.ok;
  } catch {
    return false;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  if (req.method !== "GET") return new Response(null, { status: 405, headers });
  if (!(await isProjectClient(req)))
    return new Response(null, { status: 401, headers });
  if (cached && cached.until > Date.now())
    return Response.json(cached.data, { headers });
  if (retryAfter > Date.now())
    return new Response(null, { headers, status: 503 });
  try {
    pending ??= loadAvatars({
      base: Deno.env.get("SUPABASE_URL")!,
      anon: Deno.env.get("SUPABASE_ANON_KEY")!,
      key: Deno.env.get("YOUTUBE_API_KEY"),
    })
      .then((data) => {
        cached = { data, until: Date.now() + ttl };
        return data;
      })
      .finally(() => {
        pending = undefined;
      });
    return Response.json(await pending, { headers });
  } catch (e) {
    retryAfter = Date.now() + 60000;
    const code =
      e instanceof Error &&
      ["unconfigured", "registry", "provider"].includes(e.message)
        ? e.message
        : "unavailable";
    return Response.json({ error: code }, { status: 503, headers });
  }
});
