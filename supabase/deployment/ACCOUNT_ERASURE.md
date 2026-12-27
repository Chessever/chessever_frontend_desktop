# Account erasure at every provider

Deleting an account queues one job per provider in `private.account_cleanup_jobs`.
`account-data-cleanup` runs every minute and takes ten jobs. A job leaves the
queue only with a receipt in `private.account_erasure_receipts`. A missing key,
an error or a provider that has not confirmed yet keeps it in the queue.

`select * from public.account_erasure_overview();` shows counts per provider,
state and reason, without ids.

## Providers

| Kind | What it deletes | How long | Receipt |
| --- | --- | --- | --- |
| `revenuecat` | The customer with purchase history. Store and Stripe billing go on | Not stated | `erased` once the customer answers 404 |
| `ga4` | Events under this user id | Not stated for the API | `accepted`: Google offers no status |
| `appsflyer` | Data of one device id per request | Up to 10 days | `erased` once `completed`; `no_identifier` if no id is known |
| `amplitude` | All events and properties, backups included | Up to 30 days | `erased` once `done` |
| `onesignal`, `gamebase`, `storage` | Live today, as before | - | `accepted` |

Docs: [RevenueCat](https://www.revenuecat.com/docs/api-v2/customer),
[Google](https://developers.google.com/analytics/devguides/config/admin/v1/rest/v1alpha/properties/submitUserDeletion),
[AppsFlyer](https://support.appsflyer.com/hc/en-us/articles/11332840660625-Send-OpenDSR-API-requests),
[Amplitude](https://amplitude.com/docs/apis/analytics/user-privacy).

## Never the wrong person

Right before every request the worker asks the database whether the id belongs to
an existing account (`account_active`), for RevenueCat also every alias and for
AppsFlyer every device id (`shared_with_active_account`). RevenueCat keeps a
customer with a subscription that is not exactly expired (`subscription_running`),
a one-time purchase that was not refunded (`lifetime_purchase`) or any other
active access (`entitlement_active`). These jobs stay in the queue and are looked
at again once a day.

**Open:** a `lifetime_purchase` never ends by itself, so that request waits until
somebody decides what to do with it.

**AppsFlyer cannot go live yet.** A phone that stays in use has the same AppsFlyer
id under its next account, and the database only knows that link if a purchase
recorded it. The table refuses `live` for AppsFlyer until this is solved.

## Never a wrong key

Google accepts any id for any property, and the others answer "not found" to a key
of another project. So the worker first looks up a customer and a user we know, and
the two Google streams that receive the account id. Otherwise: `wrong_project`. If
the first five live answers are all "not found", the provider pauses itself.
`select private.requeue_not_found('revenuecat');` asks those people again.

## Keys

Edge function secrets. Never in the repo, a log or a chat.

| Name | What |
| --- | --- |
| `REVENUECAT_ERASURE_API_KEY` | Secret key, API v2: customers read and write, subscriptions and purchases read |
| `REVENUECAT_PROJECT_ID` | Project id |
| `REVENUECAT_KNOWN_CUSTOMER_ID` | Account id of our own test account, known to RevenueCat |
| `REVENUECAT_STORE_AND_STRIPE_ONLY` | `true` if RevenueCat Billing is not used: that would be cancelled |
| `GOOGLE_ANALYTICS_SERVICE_ACCOUNT` | JSON key of a service account with Editor on the properties |
| `GOOGLE_ANALYTICS_PROPERTY_IDS` | Numeric ids of the properties with those two streams, separated by commas |
| `APPSFLYER_API_TOKEN_V2` | API token V2 |
| `AMPLITUDE_API_KEY`, `AMPLITUDE_SECRET_KEY` | Keys of the one project |
| `AMPLITUDE_KNOWN_USER_ID` | Account id of our own test account, known to Amplitude |

Never set these old names. The worker before this change deletes with them at once
and without the checks above: `REVENUECAT_SECRET_API_KEY` (when
`REVENUECAT_STORE_AND_STRIPE_ONLY` is `true`) and `GOOGLE_ANALYTICS_OAUTH_*`.

## Rollout

0. Before this: the mailing list change, `20261227200000_...`, on its own.
1. Apply `migrations/20261227210000_account_erasure_every_provider.sql`. The four
   providers start `paused`, so neither the old nor the new worker takes their jobs.
2. Deploy `account-data-cleanup` with `--no-verify-jwt`, then set the keys.
3. One provider at a time: `select private.set_account_erasure('revenuecat', 'dry_run');`
   It looks up one job a minute and deletes nothing. `account_erasure_overview()`
   shows `would_delete`, `would_keep:...`, `not_found` and `no_identifier`.
4. Run `account_erasure_backlog.sql` as it is and compare the counts. Committing it
   starts real deletions at OneSignal and Gamebase, which are live already.
5. Try five: `select private.set_account_erasure('amplitude', 'live', 5);`
   Compare the receipts with the provider's own dashboard, then give a larger number.
   Order: Google Analytics, Amplitude, RevenueCat.
6. Stop at any time: `select private.set_account_erasure('amplitude', 'paused');`

The number is used up by new deletions too. At 0 they wait and stay visible.
Way back: `account_erasure_undo.sql`, keys first, then the worker, then the file.

RevenueCat goes last because it is the only place that knows a person's AppsFlyer
id. The worker reads it there first, also in a dry run.
