import { handle } from "./handler.ts";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";

const keys = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
const pem = keys.publicKey.export({ format: "pem", type: "spki" }).toString();
const id = "ceb5917c-3285-42c4-b834-062cc5f63cf8";
const user = "ce70de50-15ff-45ca-8567-a9123857feef";
const url = "https://example.org/rewarded-web";
const parent = "/23394476328/chessever_rewarded_web_10min";
const video = parent + "/chessever_rewarded_video_10min";
function fixture() {
  const calls: { name: string; args: Record<string, unknown> }[] = [];
  const api = {
    enabled: true,
    canary: "",
    getUser: (jwt: string) =>
      Promise.resolve(
        jwt === "viewer"
          ? { id: user, is_anonymous: false }
          : jwt === "anonymous"
          ? { id: user, is_anonymous: true }
          : jwt === "unknown"
          ? { id: user }
          : null,
      ),
    key: (k: string) => Promise.resolve(k === "1" ? pem : ""),
    rpc: (name: string, args: Record<string, unknown>) => {
      calls.push({ name, args });
      return Promise.resolve(
        name === "rewarded_web_confirm"
          ? true
          : name === "rewarded_prepare"
          ? id
          : { status: "pending" },
      );
    },
  };
  return { api, calls };
}
function signed(change: Record<string, string> = {}, literalPath = false) {
  const query = new URLSearchParams({
    ad_unit: "23411604155",
    custom_data: id,
    user_id: id,
    transaction_id: "test-1",
    reward_amount: "10",
    reward_item: "minutes",
    timestamp: String(Date.now()),
    ...change,
  }).toString();
  const signature = sign(
    "sha256",
    new TextEncoder().encode(literalPath ? query.replace(/%2F/g, "/") : query),
    keys.privateKey,
  ).toString("base64url");
  return url + "?" + query + "&signature=" + signature + "&key_id=1";
}
Deno.test("signed video and mixed callbacks verify only the bound opaque attempt", async () => {
  const { api, calls } = fixture();
  for (const ad_unit of ["23411604155", parent]) {
    assert.equal(
      (await handle(new Request(signed({ ad_unit })), api)).status,
      200,
    );
  }
  assert.deepEqual(
    calls.map((c) => [c.name, c.args.p_unit, c.args.p_attempt]),
    [
      ["rewarded_web_confirm", "23411604155", id],
      ["rewarded_web_confirm", "23411162831", id],
    ],
  );
});
Deno.test("tampering, duplicate fields, wrong key, mismatched identity, wrong reward, old and unrelated ads fail closed", async () => {
  const { api, calls } = fixture();
  const valid = signed();
  for (
    const bad of [
      valid.replace("test-1", "fake"),
      valid + "&ad_unit=23411604155",
      valid.replace("key_id=1", "key_id=2"),
      signed({ user_id: user }),
      signed({ custom_data: "invalid" }),
      signed({ reward_amount: "20" }),
      signed({ ad_unit: "other" }),
      signed({ timestamp: "100" }),
    ]
  ) {
    assert.equal((await handle(new Request(bad), api)).status, 403);
  }
  assert.equal(calls.length, 0);
});
Deno.test("preparation uses Auth identity and hashed session, activation cannot attest", async () => {
  const { api, calls } = fixture();
  const token = "a".repeat(43);
  const post = (action: string, unit = video, jwt = "viewer") =>
    handle(
      new Request(url, {
        method: "POST",
        headers: { authorization: "Bearer " + jwt },
        body: JSON.stringify({
          action,
          unit,
          attempt_id: id,
          session_token: token,
          user_id: id,
        }),
      }),
      api,
    );
  assert.equal((await post("prepare", video, "guest")).status, 401);
  for (const jwt of ["anonymous", "unknown"]) {
    for (const action of ["prepare", "activate"]) {
      assert.equal((await post(action, video, jwt)).status, 401);
    }
  }
  assert.equal(calls.length, 0);
  assert.equal((await post("prepare", "wrong")).status, 400);
  assert.equal((await post("verify")).status, 400);
  api.enabled = false;
  assert.deepEqual(await (await post("prepare")).json(), {
    status: "disabled",
  });
  api.canary = id;
  assert.deepEqual(await (await post("prepare")).json(), {
    status: "disabled",
  });
  api.canary = user;
  assert.equal(calls.length, 0);
  assert.deepEqual(await (await post("prepare")).json(), { attempt_id: id });
  assert.equal(calls[0].args.p_user, user);
  assert.equal(calls[0].args.p_adunit, "web:23411604155");
  assert.match(String(calls[0].args.p_hash), /^[0-9a-f]{64}$/);
  assert.deepEqual(await (await post("activate")).json(), {
    status: "pending",
  });
  assert.equal(calls[1].name, "rewarded_activate");
  assert.equal(calls[1].args.p_hash, calls[0].args.p_hash);
  assert.ok(!JSON.stringify(calls).includes(token));
});

Deno.test("Google console signs literal reward spaces and never grants access", async () => {
  const { api, calls } = fixture();
  const content =
    "ad_unit=1234567890&reward_amount=10&reward_item=Premium minutes&timestamp=123&transaction_id=123456789";
  const signature = sign(
    "sha256",
    new TextEncoder().encode(content),
    keys.privateKey,
  ).toString("base64url");
  for (const space of ["%20", "+"]) {
    const sample = url + "?" + content.replace(" ", space) + "&signature=" +
      signature + "&key_id=1";
    assert.equal((await handle(new Request(sample), api)).status, 200);
    assert.equal(
      (await handle(new Request(sample.replace("10&", "20&")), api)).status,
      403,
    );
  }
  assert.equal(calls.length, 0);
});

Deno.test("web SSV signs literal unit paths but transports encoded slashes", async () => {
  const { api, calls } = fixture();
  for (const ad_unit of [video, parent]) {
    const sample = signed({ ad_unit }, true);
    assert.ok(sample.includes("%2F"));
    assert.equal((await handle(new Request(sample), api)).status, 200);
    assert.equal(
      (await handle(new Request(sample.replaceAll("%2F", "%2f")), api)).status,
      200,
    );
    for (
      const altered of [
        // Slashes in other fields must remain byte-for-byte signed.
        signed({ ad_unit, extra: "a/b" }, true),
        sample.replace("amount=10", "amount=11"),
        sample.replace("web_10min", "web%2610min"),
        sample.replace("%2F", "%252F"),
        sample.replace("transaction_id=test-1", "transaction_id=test-2"),
        sample.replaceAll(id, user),
      ]
    ) assert.equal((await handle(new Request(altered), api)).status, 403);
  }
  assert.deepEqual(calls.map((c) => c.args.p_unit), [
    "23411604155",
    "23411604155",
    "23411162831",
    "23411162831",
  ]);
});
