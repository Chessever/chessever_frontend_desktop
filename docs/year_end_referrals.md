# Year-end referral contest

Apply both year-end referral migrations. Scoring opens December 24, 2026 at 20:37:25 UTC.
Check the existing pilot with a controlled inbox, a web signup and an app install.
Check delivery, opt-outs, the invite limit and a single 100-point award.
Record the current switches, then run `supabase/deployment/year_end_referrals.sql`
to open referrals across platforms. Publish the web release and check
`/referrals/year-end`, Settings and the strip from a verified account.
To pause email, set only `sending` to false. Keep settlement running to preserve
the evidence for scoring. Never infer verification from the points timestamp.

## Review on January 5

The minute job waits until 00:05 UTC or later and drains all in-window signups.
Use a privileged database session. These operations are unavailable to clients.

```sql
select * from friend_rewards.year_end_state;
select * from friend_rewards.year_end_ranks(true) order by position_no limit 10;
select owner, date_trunc('minute',verified_at) as minute, count(*) as referrals
from friend_rewards.year_end_entries group by 1,2 having count(*)>1
order by referrals desc;
```

Wait for a non-null frozen_at. Inspect unusual activity against the original wins
by event ID. A burst alone does not prove abuse. Record a reason for each
confirmed invalid event, leaving the award ledger intact. For a disqualified
player exclude all their events. Repeat the preview after each adjustment.

```sql
update friend_rewards.year_end_entries set excluded_reason = :reason where event = :event_id;
select handle,score,position_no from friend_rewards.year_end_ranks(true)
where position_no<=5 order by position_no;
```

After explicit review, call `friend_rewards.publish_year_end` with the exact
ordered array of approved usernames without @ and a reviewer identifier.
Publication checks the current order, locks the results and records the time.
Refresh the page to confirm the winners. Grant each prize manually, preserving
paid time: 1 year of Premium for 1st place, 9 months for 2nd, 6 months for 3rd,
3 months for 4th and 1 month for 5th (`contestPrizes`). Record the account, grant reference and date
in the private fulfillment record and check it before any retry.
