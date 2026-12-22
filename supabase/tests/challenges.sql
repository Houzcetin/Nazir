-- Play phase 3: challenges (duels and team relays) between friends.
-- Run as the migration owner after all migrations, against a disposable local database.
-- auth.uid() must read request.jwt.claim.sub, as in Supabase's auth schema.
begin;
set local timezone = 'UTC';

create function pg_temp.expect_error(command text, expected_state text, expected_message text default null)
returns void language plpgsql as $$
begin
  begin
    execute command;
  exception when others then
    if sqlstate <> expected_state
       or (expected_message is not null and sqlerrm <> expected_message) then
      raise exception 'Unexpected error [%] % for %', sqlstate, sqlerrm, command;
    end if;
    return;
  end;
  raise exception 'Expected error % for %', expected_state, command;
end $$;

create function pg_temp.act_as(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid, ''), true);
end $$;

-- The caller's challenge with this id, from get_challenges().
create function pg_temp.ch(cid bigint) returns jsonb language sql as $$
  select c from jsonb_array_elements(public.get_challenges()) c where (c->>'id')::bigint = cid
$$;

-- A member's entry in a challenge as the caller sees it.
create function pg_temp.member(cid bigint, uid text) returns jsonb language sql as $$
  select m from jsonb_array_elements(pg_temp.ch(cid)->'members') m where m->>'user_id' = uid
$$;

create function pg_temp.rings(uid text, d date, pts int, s numeric, m numeric, w numeric)
returns void language sql as $$
  insert into public.daily_rings (user_id, date, sleep_progress, move_progress, wind_down_progress,
                                  sleep_goal_min, step_goal, bedtime_target, points)
  values (uid::uuid, d, s, m, w, 420, 7000, '23:30', pts)
  on conflict (user_id, date) do update set points = excluded.points,
    sleep_progress = excluded.sleep_progress, move_progress = excluded.move_progress,
    wind_down_progress = excluded.wind_down_progress;
$$;

-- Ann (a), Ben (b), Cem (c), Dan (d) and Eda (e) all share and are friends with Ann.
-- Fay (f) is Ann's friend but does not share. Gus (g) shares but is nobody's friend.
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-4000-8000-00000000000a', 'a@example.test', '{"name": "Ann"}'),
  ('00000000-0000-4000-8000-00000000000b', 'b@example.test', '{"name": "Ben"}'),
  ('00000000-0000-4000-8000-00000000000c', 'c@example.test', '{"name": "Cem"}'),
  ('00000000-0000-4000-8000-00000000000d', 'd@example.test', '{"name": "Dan"}'),
  ('00000000-0000-4000-8000-00000000000e', 'e@example.test', '{"name": "Eda"}'),
  ('00000000-0000-4000-8000-00000000000f', 'f@example.test', '{"name": "Fay"}'),
  ('00000000-0000-4000-8000-000000000001', 'g@example.test', '{"name": "Gus"}');
insert into public.friendships (user_a, user_b)
select '00000000-0000-4000-8000-00000000000a'::uuid, x::uuid from unnest(array[
  '00000000-0000-4000-8000-00000000000b', '00000000-0000-4000-8000-00000000000c',
  '00000000-0000-4000-8000-00000000000d', '00000000-0000-4000-8000-00000000000e',
  '00000000-0000-4000-8000-00000000000f']) x;
insert into public.friendships (user_a, user_b)
values ('00000000-0000-4000-8000-00000000000b', '00000000-0000-4000-8000-00000000000c');
insert into public.consent_events (user_id, kind, granted)
select id, 'friend_sharing', true from auth.users
 where id <> '00000000-0000-4000-8000-00000000000f';

-- ---------------------------------------------------------------------------
-- Access: RPCs only, for signed-in users.
-- ---------------------------------------------------------------------------
set local role anon;
select pg_temp.expect_error('select public.get_challenges()', '42501');
select pg_temp.expect_error($sql$select public.create_challenge('duel', '2days', '{}')$sql$, '42501');
reset role;
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
select pg_temp.expect_error('select * from public.challenges', '42501');
select pg_temp.expect_error('select * from public.challenge_members', '42501');
select pg_temp.expect_error($sql$
  insert into public.challenges (creator_id, title, type, metric, starts_at, ends_at, length)
  values (auth.uid(), 'x', 'competitive', 'points', current_date, current_date + 1, '2days')
$sql$, '42501');
select pg_temp.expect_error('select public.settle_challenges(auth.uid())', '42501');
select pg_temp.expect_error('select * from public.challenge_scores(1)', '42501');

-- Bad shapes are refused.
select pg_temp.expect_error($sql$select public.create_challenge('race', '2days',
  '{00000000-0000-4000-8000-00000000000b}')$sql$, '22023');
select pg_temp.expect_error($sql$select public.create_challenge('duel', 'month',
  '{00000000-0000-4000-8000-00000000000b}')$sql$, '22023');
select pg_temp.expect_error($sql$select public.create_challenge('duel', '2days',
  '{00000000-0000-4000-8000-00000000000b,00000000-0000-4000-8000-00000000000c}')$sql$, '22023');
select pg_temp.expect_error($sql$select public.create_challenge('duel', '2days', '{}')$sql$, '22023');
select pg_temp.expect_error($sql$select public.create_challenge('duel', '2days',
  array[auth.uid()])$sql$, '22023');
select pg_temp.expect_error($sql$select public.create_challenge('team', 'week',
  '{00000000-0000-4000-8000-00000000000b,00000000-0000-4000-8000-00000000000c,
    00000000-0000-4000-8000-00000000000d,00000000-0000-4000-8000-00000000000e,
    00000000-0000-4000-8000-00000000000f}')$sql$, '22023');
do $$ begin
  -- Fay does not share; Gus is not a friend.
  assert public.create_challenge('duel', '2days', '{00000000-0000-4000-8000-00000000000f}')
         ->>'status' = 'friend_unavailable';
  assert public.create_challenge('duel', '2days', '{00000000-0000-4000-8000-000000000001}')
         ->>'status' = 'friend_unavailable';
  assert jsonb_array_length(public.get_challenges()) = 0;
end $$;
-- Fay cannot start one without sharing.
select pg_temp.act_as('00000000-0000-4000-8000-00000000000f');
select pg_temp.expect_error($sql$select public.create_challenge('duel', '2days',
  '{00000000-0000-4000-8000-00000000000a}')$sql$, '42501', 'sharing consent required');

-- ---------------------------------------------------------------------------
-- A duel: Ann invites Ben for two days.
-- ---------------------------------------------------------------------------
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
create temp table ids (name text primary key, id bigint) on commit drop;
grant all on ids to authenticated;
insert into ids select 'duel', (public.create_challenge('duel', '2days',
  '{00000000-0000-4000-8000-00000000000b}')->>'id')::bigint;
do $$
declare c jsonb := pg_temp.ch((select id from ids where name = 'duel'));
begin
  assert c->>'kind' = 'duel' and c->>'title' = '2-day duel' and c->>'length' = '2days', c::text;
  assert (c->>'starts_at')::date = current_date and (c->>'ends_at')::date = current_date + 1;
  assert c->>'state' = 'live' and c->>'my_status' = 'accepted' and c->'target' = 'null';
  assert jsonb_array_length(c->'members') = 2;
  assert (c->'members'->0->>'is_me')::boolean and c->'members'->0->>'name' is null, 'me first';
  assert c->'members'->1->>'name' = 'Ben' and c->'members'->1->>'status' = 'invited';
end $$;

select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
do $$
declare cid bigint := (select id from ids where name = 'duel');
begin
  assert pg_temp.ch(cid)->>'state' = 'invite';
  assert public.respond_to_challenge(cid, true)->>'status' = 'ok';
  assert public.respond_to_challenge(cid, true)->>'status' = 'not_invited', 'answered once';
  assert pg_temp.ch(cid)->>'state' = 'live';
end $$;
-- Cem was not invited.
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
do $$ begin
  assert public.respond_to_challenge((select id from ids where name = 'duel'), true)->>'status'
         = 'not_invited';
  assert jsonb_array_length(public.get_challenges()) = 0, 'others see nothing';
end $$;
reset role;

-- Points and rings over the challenge days only.
select pg_temp.rings('00000000-0000-4000-8000-00000000000a', current_date - 1, 99, 1, 1, 1);
select pg_temp.rings('00000000-0000-4000-8000-00000000000a', current_date, 80, 1, 1, 0.5);
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date, 64, 1, 0.9, null);
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
do $$
declare cid bigint := (select id from ids where name = 'duel');
begin
  assert (pg_temp.member(cid, '00000000-0000-4000-8000-00000000000a')->>'points')::int = 80;
  assert (pg_temp.member(cid, '00000000-0000-4000-8000-00000000000a')->>'rings')::int = 2;
  assert pg_temp.member(cid, '00000000-0000-4000-8000-00000000000a')->'today_rings'
         = '{"sleep": true, "move": true, "wind_down": false}';
  assert (pg_temp.member(cid, '00000000-0000-4000-8000-00000000000b')->>'points')::int = 64;
  assert jsonb_array_length(pg_temp.member(cid, '00000000-0000-4000-8000-00000000000b')->'days') = 1;
end $$;

-- When Ben stops sharing, Ann sees his name but no numbers; Ben still sees his own.
select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
insert into public.consent_events (user_id, kind, granted) values (auth.uid(), 'friend_sharing', false);
do $$ begin
  assert (pg_temp.member((select id from ids where name = 'duel'),
                         '00000000-0000-4000-8000-00000000000b')->>'points')::int = 64;
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
do $$
declare b jsonb := pg_temp.member((select id from ids where name = 'duel'),
                                  '00000000-0000-4000-8000-00000000000b');
begin
  assert b->>'name' = 'Ben' and not (b->>'visible')::boolean;
  assert b->'points' = 'null' and b->'rings' = 'null' and b->'days' = 'null' and b->'today_rings' = 'null';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
insert into public.consent_events (user_id, kind, granted) values (auth.uid(), 'friend_sharing', true);

-- ---------------------------------------------------------------------------
-- Lengths, the limit of three, and expiry.
-- ---------------------------------------------------------------------------
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
insert into ids select 'weekend', (public.create_challenge('duel', 'weekend',
  '{00000000-0000-4000-8000-00000000000c}')->>'id')::bigint;
insert into ids select 'relay', (public.create_challenge('team', 'week',
  '{00000000-0000-4000-8000-00000000000c,00000000-0000-4000-8000-00000000000d,
    00000000-0000-4000-8000-00000000000e}')->>'id')::bigint;
do $$
declare w jsonb := pg_temp.ch((select id from ids where name = 'weekend'));
        r jsonb := pg_temp.ch((select id from ids where name = 'relay'));
begin
  assert extract(isodow from (w->>'starts_at')::date) = 6, 'weekends start on Saturday';
  assert (w->>'ends_at')::date = (w->>'starts_at')::date + 1;
  assert (w->>'starts_at')::date between current_date and current_date + 6;
  assert w->>'state' = case when extract(isodow from current_date) = 6 then 'live' else 'upcoming' end;
  assert (r->>'starts_at')::date = current_date and (r->>'ends_at')::date = current_date + 6;
  assert r->>'title' = '1-week relay' and r->>'kind' = 'team';
  assert (r->>'target')::int = 14, 'only Ann has joined so far: 2 rings x 1 x 7 days';
  -- Ann's own three count (pending invites to others included).
  assert public.create_challenge('duel', '2days', '{00000000-0000-4000-8000-00000000000e}')
         ->>'status' = 'too_many';
end $$;

-- Cem now has two invites; Dan declines the relay; Eda accepts.
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
do $$ begin
  assert jsonb_array_length(public.get_challenges()) = 2;
  assert public.respond_to_challenge((select id from ids where name = 'relay'), true)->>'status' = 'ok';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000d');
do $$ begin
  assert public.respond_to_challenge((select id from ids where name = 'relay'), false)->>'status' = 'ok';
  assert jsonb_array_length(public.get_challenges()) = 0, 'a declined challenge is gone';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000e');
do $$ begin
  assert public.respond_to_challenge((select id from ids where name = 'relay'), true)->>'status' = 'ok';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
do $$
declare r jsonb := pg_temp.ch((select id from ids where name = 'relay'));
begin
  assert (r->>'target')::int = 42, '3 people x 2 rings x 7 days';
  assert jsonb_array_length(r->'members') = 3, 'Dan declined and is not listed';
end $$;

-- Ben may accept at most three: give him three of his own, then an invite from Cem.
select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
do $$ begin
  assert public.create_challenge('duel', 'week', '{00000000-0000-4000-8000-00000000000c}')->>'status' = 'ok';
  assert public.create_challenge('duel', 'weekend', '{00000000-0000-4000-8000-00000000000c}')->>'status' = 'ok';
  assert public.create_challenge('duel', '2days', '{00000000-0000-4000-8000-00000000000a}')->>'status'
         = 'too_many', 'the duel with Ann counts';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
insert into ids select 'cem', (public.create_challenge('duel', '2days',
  '{00000000-0000-4000-8000-00000000000b}')->>'id')::bigint;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
do $$ begin
  assert public.respond_to_challenge((select id from ids where name = 'cem'), true)->>'status' = 'too_many';
end $$;
reset role;

-- An invite can be accepted until the end of the first day, then it expires,
-- and a challenge nobody joined is cancelled.
update public.challenges set starts_at = current_date - 1, ends_at = current_date
 where id = (select id from ids where name = 'cem');
set local role authenticated;
do $$ begin
  assert public.respond_to_challenge((select id from ids where name = 'cem'), false)->>'status' = 'expired';
  assert pg_temp.ch((select id from ids where name = 'cem')) is null, 'the expired invite is hidden';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
do $$ begin
  assert pg_temp.ch((select id from ids where name = 'cem'))->>'state' = 'cancelled',
    'the creator learns it was cancelled';
end $$;
reset role;
do $$ begin
  assert (select cancelled_at is not null from public.challenges
           where id = (select id from ids where name = 'cem'));
  assert (select status from public.challenge_members where user_id = '00000000-0000-4000-8000-00000000000b'
            and challenge_id = (select id from ids where name = 'cem')) = 'invited',
    'an expired invite keeps its status; the challenge is what changed';
end $$;

-- ---------------------------------------------------------------------------
-- Leaving
-- ---------------------------------------------------------------------------
-- Before the start, the creator's leaving cancels; an invitee's counts as declining.
update public.challenges set starts_at = current_date + 2, ends_at = current_date + 3
 where id = (select id from ids where name = 'weekend');
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
do $$
declare cid bigint := (select id from ids where name = 'weekend');
begin
  assert public.respond_to_challenge(cid, true)->>'status' = 'ok';
  perform public.leave_challenge(cid);
  assert pg_temp.ch(cid) is null;
end $$;
reset role;
do $$ begin
  assert (select cancelled_at is not null from public.challenges
           where id = (select id from ids where name = 'weekend')),
    'with its only invitee gone, the duel is cancelled';
end $$;

-- ---------------------------------------------------------------------------
-- Results: saved a day after the end, then kept even without health data.
-- ---------------------------------------------------------------------------
-- The duel and relay ran last week.
update public.challenges set starts_at = current_date - 9, ends_at = current_date - 8
 where id = (select id from ids where name = 'duel');
update public.challenges set starts_at = current_date - 14, ends_at = current_date - 8
 where id = (select id from ids where name = 'relay');
select pg_temp.rings('00000000-0000-4000-8000-00000000000a', current_date - 9, 90, 1, 1, 1);
select pg_temp.rings('00000000-0000-4000-8000-00000000000a', current_date - 8, 70, 1, 1, 0);
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date - 9, 100, 1, 1, 1);
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date - 8, 50, 0, 1, 0);
select pg_temp.rings('00000000-0000-4000-8000-00000000000c', current_date - 12, 100, 1, 1, 1);
select pg_temp.rings('00000000-0000-4000-8000-00000000000e', current_date - 10, 60, 1, 1, 0);
-- Outside the dates: not counted.
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date - 7, 100, 1, 1, 1);

set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
do $$
declare d jsonb := pg_temp.ch((select id from ids where name = 'duel'));
        r jsonb := pg_temp.ch((select id from ids where name = 'relay'));
begin
  assert d->>'state' = 'finished' and not (d->>'result_seen')::boolean, d::text;
  assert (pg_temp.member((d->>'id')::bigint, '00000000-0000-4000-8000-00000000000a')->>'points')::int = 160;
  assert (pg_temp.member((d->>'id')::bigint, '00000000-0000-4000-8000-00000000000b')->>'points')::int = 150;
  assert pg_temp.member((d->>'id')::bigint, '00000000-0000-4000-8000-00000000000a')->>'outcome' = 'won';
  assert pg_temp.member((d->>'id')::bigint, '00000000-0000-4000-8000-00000000000b')->>'outcome' = 'lost';
  -- Relay: 5 (Ann) + 3 (Cem) + 2 (Eda) = 10 of 42.
  assert r->>'state' = 'finished' and (r->>'target')::int = 42;
  assert (pg_temp.member((r->>'id')::bigint, '00000000-0000-4000-8000-00000000000a')->>'rings')::int = 5;
  assert pg_temp.member((r->>'id')::bigint, '00000000-0000-4000-8000-00000000000e')->>'outcome' = 'missed';
  perform public.mark_challenge_seen((d->>'id')::bigint);
  assert (pg_temp.ch((d->>'id')::bigint)->>'result_seen')::boolean;
end $$;
reset role;

-- Health-only deletion keeps saved results.
set local role service_role;
select public.delete_user_health_data('00000000-0000-4000-8000-00000000000b');
reset role;
set local role authenticated;
do $$ begin
  assert (pg_temp.member((select id from ids where name = 'duel'),
                         '00000000-0000-4000-8000-00000000000b')->>'points')::int = 150;
end $$;
reset role;

-- A draw, and a duel lost by leaving even when ahead.
update public.challenges set finished_at = null, starts_at = current_date - 9, ends_at = current_date - 8
 where id = (select id from ids where name = 'duel');
update public.challenge_members set outcome = null where challenge_id = (select id from ids where name = 'duel');
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date - 9, 100, 1, 1, 1);
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date - 8, 60, 1, 1, 1);
set local role authenticated;
do $$ begin
  assert pg_temp.member((select id from ids where name = 'duel'),
                        '00000000-0000-4000-8000-00000000000b')->>'outcome' = 'draw';
  assert pg_temp.member((select id from ids where name = 'duel'),
                        '00000000-0000-4000-8000-00000000000a')->>'outcome' = 'draw';
end $$;
reset role;

-- Ben starts a live duel with Cem and leaves it while ahead.
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
insert into ids select 'left', (public.create_challenge('duel', '2days',
  '{00000000-0000-4000-8000-00000000000b}')->>'id')::bigint;
reset role;
-- Ben's three duels with Cem finished long ago, so he may join this one.
update public.challenges set cancelled_at = now()
 where creator_id = '00000000-0000-4000-8000-00000000000b';
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
do $$
declare cid bigint := (select id from ids where name = 'left');
begin
  assert public.respond_to_challenge(cid, true)->>'status' = 'ok';
  perform public.leave_challenge(cid);
  assert pg_temp.ch(cid)->>'my_status' = 'left';
end $$;
reset role;
update public.challenges set starts_at = current_date - 4, ends_at = current_date - 3
 where id = (select id from ids where name = 'left');
update public.challenge_members set left_on = current_date - 3
 where challenge_id = (select id from ids where name = 'left') and status = 'left';
select pg_temp.rings('00000000-0000-4000-8000-00000000000b', current_date - 4, 100, 1, 1, 1);
select pg_temp.rings('00000000-0000-4000-8000-00000000000c', current_date - 4, 10, 0, 0, 0);
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000c');
do $$ begin
  assert pg_temp.member((select id from ids where name = 'left'),
                        '00000000-0000-4000-8000-00000000000c')->>'outcome' = 'won';
  assert pg_temp.member((select id from ids where name = 'left'),
                        '00000000-0000-4000-8000-00000000000b')->>'outcome' = 'lost';
end $$;
reset role;

-- Deleting an account removes its challenges and memberships.
delete from auth.users where id = '00000000-0000-4000-8000-00000000000a';
do $$ begin
  assert (select count(*) from public.challenges
           where creator_id = '00000000-0000-4000-8000-00000000000a') = 0;
  assert (select count(*) from public.challenge_members
           where user_id = '00000000-0000-4000-8000-00000000000a') = 0;
end $$;

rollback;
\echo 'challenge SQL checks passed'
