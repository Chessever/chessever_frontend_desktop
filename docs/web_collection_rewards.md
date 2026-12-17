# Verified web rewards for Premium Collections

The browser requests the video unit first. An empty response permits one request for the mixed parent. A filled slot needs a prepared attempt before the app presents it for Collections. Supabase Auth identifies the viewer. A random 32-byte secret stays in the tab and its SHA-256 digest is stored with the attempt. GPT receives only the attempt UUID.

Only a signed callback can set the ten-minute expiry. The browser checks the server after the ad closes. If confirmation is late, **Check reward** reuses the same attempt. Reloading the page or changing accounts drops the capability. Each protected read includes the viewer bearer and `x-rewarded-session`. Gamebase checks the entitlement. A reward cannot buy a collection or grant a membership discount. Only collection mode `premium` accepts it.

## Rollout order

1. Verify the primary project already has the mobile migration `20261001044952_rewarded_premium_sessions`. Apply only `supabase/migrations/20261217060000_web_collection_reward.sql` through the reviewed migration process. Verify the deployed Gamebase proxy permits the session header in CORS and forwards it with the account bearer. Verify the upstream Collections service calls `rewarded_premium_access`.
2. Deploy `supabase functions deploy rewarded-web --project-ref oelbsuggrzyqwzmvidju` using this repo's config. Gateway JWT checks must be off for Google's GET. POST authenticates the bearer through Supabase Auth. Keep `REWARDED_WEB_ENABLED` unset. Set `REWARDED_WEB_CANARY_USER` to one internal tester's Supabase UUID in the function environment. Other users retain local tool rewards and cannot start a Collections ad.
3. In Google Ad Manager set the server-side verification URL on parent 23411162831 to `https://oelbsuggrzyqwzmvidju.supabase.co/functions/v1/rewarded-web`. Verify inheritance on video child 23411604155. Both rewards must be 10 minutes.
4. Deploy the Flutter web build through its release workflow. Use controlled test inventory for the designated viewer on desktop and mobile web. Never click or repeatedly view production ads for testing.
5. Verify a completed ad produces a signed callback and a fresh unlocked collection detail and games response. Check both placements, skipped ads, a delayed callback, another tab, a paid title and expiry. A console ping alone does not exercise the browser handoff.
6. Only after both placements pass, set `REWARDED_WEB_ENABLED=true` and remove the canary setting. To stop new grants, disable the flag and remove the canary. Pending attempts can finish and existing grants expire normally.

## Signature verification and rollout checks

[Ad Manager documents GET callbacks for web](https://support.google.com/admanager/answer/9116812?hl=en). A signed web video callback included the same attempt UUID in both fields. The verifier checks the original query first. Ad Manager signed literal slashes in the ad unit path and sent them as `%2F`. The fallback restores slashes only in `ad_unit` and spaces only in `reward_item`, preserving query boundaries and field order. The adapter passes `{userId, customData}` to `makeRewardedVisible` and expects the UUID in signed `custom_data` or `user_id`. It checks a numeric unit ID or full unit path, millisecond timestamp, amount 10, item minutes and a unique transaction. Signature verification follows [Google's mobile SSV format](https://developers.google.com/admob/android/ssv) and verifier keys. Local tests use an ephemeral key pair.

Confirm automatic delivery on fresh video and mixed placements before wider rollout. If the web format differs, keep the rollout disabled and update the adapter and fixtures against the confirmed contract. Never accept unsigned completions. Avoid logging callback query strings, authorization headers, session tokens or request bodies.
