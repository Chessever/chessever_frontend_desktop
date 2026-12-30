import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { channels, chooseAvatars, loadAvatars } from "./avatars.mjs";

const owners = Object.entries(channels).map(([id, channel_id]) => ({
  canonical_owner_fide_id: Number(id),
  channel_id,
  links: [{ creator_fide_id: Number(id) }],
}));
const image = "https://yt3.googleusercontent.com/example=s800-c-k";
const item = (id, url = image) => ({
  id,
  snippet: { thumbnails: { high: { url } } },
});
test("The app covers the reviewed roster except for two credited portraits", () => {
  const dart = readFileSync(
    new URL(
      "../../../lib/desktop/widgets/creator_channel_avatar.dart",
      import.meta.url,
    ),
    "utf8",
  );
  const ids = Array.from(dart.matchAll(/'(\d{4,12})'/g), (m) => m[1]);
  // These profiles now open the credited photo instead of a channel.
  const portraits = ["5041350", "39996050"];
  const credits = JSON.parse(readFileSync(
    new URL("../../../assets/data/player-photo-credits.json", import.meta.url),
    "utf8",
  ));
  for (const id of portraits) assert.ok(channels[id] && credits[id]?.credit);
  assert.deepEqual(ids, Object.keys(channels).filter(id => !portraits.includes(id)));
  assert.equal(new Set(Object.values(channels)).size, 101);
});
test("Exclude shared, transferred, missing and untrusted pictures", () => {
  const owner = owners[0],
    photo = item(owner.channel_id);
  for (const change of [
    { links: [] },
    { links: [...owner.links, ...owner.links] },
    { shared_evidence: "shared" },
    { canonical_owner_fide_id: 2 },
  ]) {
    assert.deepEqual(chooseAvatars([{ ...owner, ...change }], [photo]), {});
  }
  for (const url of [
    "http://yt3.ggpht.com/p",
    "https://yt3.ggpht.com.example.org/p",
    "invalid",
  ]) {
    assert.deepEqual(chooseAvatars([owner], [item(owner.channel_id, url)]), {});
  }
  assert.deepEqual(chooseAvatars([owner], []), {});
});
test("Use three fixed batches and keep the provider credential off the registry", async () => {
  const sizes = [];
  const result = await loadAvatars(
    { base: "https://example.org", anon: "client", key: "fixture" },
    async (url, init) => {
      if (url.hostname === "example.org") {
        assert.deepEqual(init.headers, { apikey: "client" });
        return Response.json(owners);
      }
      assert.equal(url.hostname, "www.googleapis.com");
      assert.equal(init.headers["X-Goog-Api-Key"], "fixture");
      const ids = url.searchParams.get("id").split(",");
      sizes.push(ids.length);
      return Response.json({ items: ids.map((id) => item(id)) });
    },
  );
  assert.deepEqual(sizes, [50, 50, 1]);
  assert.equal(Object.keys(result).length, 101);
  assert.equal(result[owners[0].canonical_owner_fide_id].image, image);
});
