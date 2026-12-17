import { handle } from "./handler.ts";
const project = Deno.env.get("SUPABASE_URL");
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const anon = Deno.env.get("SUPABASE_ANON_KEY");
let keys: { keyId: number; pem: string }[] = [];
let fetched = 0;
async function key(id: string) {
  const find = () => keys.find((k) => String(k.keyId) === id);
  if (
    !keys.length || Date.now() - fetched > 23 * 3600000 ||
    (!find() && Date.now() - fetched > 60000)
  ) {
    const response = await fetch(
      "https://www.gstatic.com/admob/reward/verifier-keys.json",
      { signal: AbortSignal.timeout(5000), redirect: "error" },
    );
    if (!response.ok) throw new Error("key service unavailable");
    keys = (await response.json()).keys;
    fetched = Date.now();
  }
  return find()?.pem ?? "";
}
Deno.serve(async (req) => {
  if (
    project !== "https://oelbsuggrzyqwzmvidju.supabase.co" || !service || !anon
  ) return new Response(null, { status: 503 });
  const response = await handle(req, {
    enabled: Deno.env.get("REWARDED_WEB_ENABLED") === "true",
    canary: Deno.env.get("REWARDED_WEB_CANARY_USER"),
    key,
    async getUser(jwt) {
      const res = await fetch(project + "/auth/v1/user", {
        headers: { apikey: anon, authorization: "Bearer " + jwt },
        signal: AbortSignal.timeout(5000),
        redirect: "error",
      });
      return res.ok ? (await res.json()).id : null;
    },
    async rpc(name, args) {
      const res = await fetch(project + "/rest/v1/rpc/" + name, {
        method: "POST",
        headers: {
          apikey: service,
          authorization: "Bearer " + service,
          "content-type": "application/json",
        },
        body: JSON.stringify(args),
        signal: AbortSignal.timeout(5000),
        redirect: "error",
      });
      if (!res.ok) throw new Error("reward database unavailable");
      return res.json();
    },
  });
  // Only count GET callback outcomes. Rejected query fields are untrusted.
  // Metrics run outside verification and never delay or change a reward.
  if (req.method === "GET") {
    const task = fetch(project + "/rest/v1/rpc/chessever_count_web_callback", {
      method: "POST",
      headers: {
        apikey: service,
        authorization: "Bearer " + service,
        "content-type": "application/json",
      },
      body: JSON.stringify({ code: response.status }),
      signal: AbortSignal.timeout(3000),
      redirect: "error",
    }).then((res) => {
      if (!res.ok) console.warn("Reward callback counter unavailable");
      return res.body?.cancel();
    }).catch(() => console.warn("Reward callback counter unavailable"));
    const runtime =
      (globalThis as { EdgeRuntime?: { waitUntil(t: Promise<unknown>): void } })
        .EdgeRuntime;
    runtime?.waitUntil(task);
  }
  return response;
});
