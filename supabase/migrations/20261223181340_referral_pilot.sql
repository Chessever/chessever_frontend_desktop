-- Allow end-to-end testing while public sending and awards remain disabled.
create table friend_rewards.pilot (
  owner uuid primary key references auth.users on delete cascade,
  recipient text unique not null check (lower(recipient)=recipient)
);
alter table friend_rewards.pilot enable row level security;
revoke all on friend_rewards.pilot from public,anon,authenticated;

create or replace function friend_rewards.settle() returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare s record; sender uuid; event uuid; invitation uuid;
begin
  delete from signups where verified is null and registered<now()-interval '30 days';
  if not (select awarding from switches) and not exists(select from pilot) then
    delete from signups where verified<now()-interval '5 minutes'
      and email is null and click_id is null;
    return;
  end if;
  -- Allow deferred callbacks before evaluating the email fallback.
  for s in select * from signups where verified<=now()-interval '5 minutes'
    order by verified limit 1000 for update skip locked
  loop
    select owner into sender from clicks where id=s.click_id;
    select i.id into invitation from invites i
      where i.email=s.email and i.owner<>s.account and not i.joined
      and (sender is null or i.owner=sender) and i.campaign is not null
      and i.sent<=s.registered and i.sent>s.registered-interval '30 days'
      order by i.sent,i.id limit 1 for update;
    if sender is null then select owner into sender from invites where id=invitation; end if;
    if sender is not null and ((select awarding from switches) or exists(
      select from pilot p join auth.users u on u.id=s.account
      where p.owner=sender and p.recipient=lower(u.email))) then
      insert into wins(account,owner,invitation) values(s.account,sender,invitation) returning id into event;
      insert into points(owner,source,event_id,amount) values(sender,'referral',event,100);
      update invites set joined=true where id=invitation;
    end if;
    delete from signups where account=s.account;
  end loop;
  delete from clicks c where clicked<now()-interval '30 days'
    and not exists(select from signups where click_id=c.id);

end $$;

create or replace function public.friend_invite(p_email text) returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare address text:=lower(trim(p_email)); sender uuid:=auth.uid(); link text;
  ticket uuid;
begin
  if not (select sending from switches)
    and not exists(select from pilot where owner=sender and recipient=address) then raise exception 'Sending disabled'; end if;
  if address is null or length(address)>254 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Invalid address';
  end if;
  select 'https://chessever.com/r/'||code into strict link from links where owner=sender for update;
  perform pg_advisory_xact_lock(hashtextextended(address,0));
  if (select count(*) from invites where owner=sender and sent>now()-interval '1 day')>=10 then
    raise exception 'Daily limit reached';
  end if;
  if exists(select from invites where owner=sender and email=address and sent>now()-interval '30 days') then return; end if;
  -- Return an indistinguishable pending row for suppressed or existing addresses.
  if not exists(select from auth.users where lower(email)=address)
     and not exists(select from admin_portal.email_contacts where email=address and (suppressed or not marketing_opt_in))
     and (select count(*) from invites where email=address and sent>now()-interval '1 day')<3 then
    ticket:=public.gift_queue_email(address,'','ChessEver friend invitation','A friend invited you to ChessEver',
      '<p>A friend invited you to ChessEver.</p><p><a href="'||link||'">Join ChessEver</a></p><p>Your friend can see your display name and earn 100 points if you join within 30 days.</p>',
      'Join ChessEver: '||link||' Your friend can see your display name and earn 100 points if you join within 30 days.',
      'Friend invitation',now());
  end if;
  insert into invites(owner,email,campaign) values(sender,address,ticket);
end $$;

create or replace function public.friend_dashboard(p_view text default 'summary',p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare me uuid:=auth.uid(); result jsonb;
begin
  if not exists(select from auth.users where id=me and email_confirmed_at is not null and not is_anonymous)
    then raise exception 'Verified account required'; end if;
  if not (select awarding from switches) and not exists(select from pilot where owner=me) then
    return jsonb_build_object('available',false);
  end if;
  insert into links(owner) values(me) on conflict do nothing;
  select jsonb_build_object('code',code,'clicks',clicks,
    'joined',(select count(*) from wins where owner=me),
    'balance',(select coalesce(sum(amount),0) from points where owner=me),
    'referralPoints',(select coalesce(sum(amount),0) from points where owner=me and source='referral'),
    'sending',((select sending from switches) or exists(select from pilot where owner=me)))
    into result from links where owner=me;
  if p_view='summary' then return result; end if;
  return result || jsonb_build_object('rows',coalesce((select jsonb_agg(to_jsonb(item)) from (
    select * from (
      select p.event_id id,p.earned at_time,
        case when p.source='referral' then 'Friend joined'||
          coalesce(' · '||coalesce(i.email,nullif(left(u.display_name,80),'')),'')
          else p.source end label,p.amount,'earned' status
      from points p
      left join wins w on p.source='referral' and w.id=p.event_id and w.owner=me
      left join invites i on i.id=w.invitation and i.owner=me
      left join public.user_play_profiles u on w.account=u.user_id
      where p.owner=me and p_view='points'
      union all
      select w.id,w.earned,coalesce(i.email,nullif(left(u.display_name,80),''),'ChessEver player'),
        p.amount,'joined'
      from wins w
      join points p on p.source='referral' and p.event_id=w.id and p.owner=me
      left join public.user_play_profiles u on w.account=u.user_id
      left join invites i on i.id=w.invitation and i.owner=me
      where w.owner=me and p_view='referrals'
      union all
      select i.id,i.sent,i.email,0,case when i.sent+interval '30 days'<=now() then 'expired' else 'pending' end
      from invites i where i.owner=me and not i.joined and p_view='referrals'
    ) history order by at_time desc,id limit 25 offset greatest(p_offset,0)
  ) item),'[]'::jsonb));
end $$;
