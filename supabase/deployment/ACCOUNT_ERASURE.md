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
| `onesignal`, `gamebase`, `storage` | As before | - | `accepted` |

Docs: [RevenueCat](https://www.revenuecat.com/docs/api-v2/customer),
[Google](https://developers.google.com/analytics/devguides/config/admin/v1/rest/v1alpha/properties/submitUserDeletion),
[AppsFlyer](https://support.appsflyer.com/hc/en-us/articles/11332840660625-Send-OpenDSR-API-requests),
[Amplitude](https://amplitude.com/docs/apis/analytics/user-privacy).

## Never the wrong person

Right before every request the worker asks the database whether the id belongs to
an existing account (`account_active`). RevenueCat jobs also check every alias,
AppsFlyer jobs every device id (`shared_with_active_account`). A subscription
that still runs or renews is kept until it ends (`subscription_running`). These
jobs stay in the queue and are looked at again once a day.

A device id is only recognised as shared if a purchase recorded it for the other
account. The database knows no other link between a phone and an account.

## Keys

Edge function secrets. Never in the repo, a log or a chat.

| Name | What |
| --- | --- |
| `REVENUECAT_ERASURE_API_KEY` | Secret key, API v2: customers read and write, subscriptions read |
| `REVENUECAT_PROJECT_ID` | Project id |
| `GOOGLE_ANALYTICS_SERVICE_ACCOUNT` | JSON key of a service account with Editor on the properties |
| `GOOGLE_ANALYTICS_PROPERTY_IDS` | Numeric property ids, separated by commas |
| `APPSFLYER_API_TOKEN_V2` | API token V2 |
| `AMPLITUDE_API_KEY`, `AMPLITUDE_SECRET_KEY` | Keys of the one project |

Do not set the old name `REVENUECAT_SECRET_API_KEY`: the worker before this
change starts deleting with it at once, without any of the checks above.

## Rollout

1. Apply `migrations/20261227210000_account_erasure_every_provider.sql`.
   The four providers start in `dry_run`.
2. Deploy `account-data-cleanup` with `--no-verify-jwt`, and only then set keys.
3. The dry run looks up one job per provider and minute and deletes nothing.
   `account_erasure_overview()` shows `would_delete`, `would_keep:...`,
   `not_found` and `no_identifier`.
4. Run `account_erasure_backlog.sql` as it is, compare the counts, then commit it.
5. Per provider, RevenueCat last, try five:
   `update private.account_erasure_providers set mode='live', remaining=5 where kind='amplitude';`
   Compare the receipts with the provider's own dashboard.
6. Open it: `set remaining=null`. To stop at any time: `set mode='paused'`.

RevenueCat goes last because it is the only place that knows a person's AppsFlyer
id. The worker reads it there first, also in a dry run.
