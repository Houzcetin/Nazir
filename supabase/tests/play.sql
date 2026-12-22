-- Play game layer: scoring storage (phase 1) and friends, invites, board, high-fives (phase 2).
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

-- Act as a signed-in user (null = migration owner again).
create function pg_temp.act_as(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid, ''), true);
end $$;

-- Display names never come from the e-mail address.
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000e5', 'private.person@example.test', '{}'),
  ('00000000-0000-4000-8000-0000000000f6', 'named@example.test', '{"name": "  Fatma Kaya  "}');
do $$ begin
  assert (select display_name is null from public.profiles
           where user_id = '00000000-0000-4000-8000-0000000000e5');
  assert (select display_name = 'Fatma Kaya' from public.profiles
           where user_id = '00000000-0000-4000-8000-0000000000f6');
end $$;

insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-0000000000a1', 'ada@example.test'),
  ('00000000-0000-4000-8000-0000000000b2', 'bo@example.test'),
  ('00000000-0000-4000-8000-0000000000c3', 'cy@example.test'),
  ('00000000-0000-4000-8000-0000000000d4', 'di@example.test');

-- ---------------------------------------------------------------------------
-- Phase 1
-- ---------------------------------------------------------------------------
do $$
declare n int;
begin
  assert (select name from public.characters
           where user_id = '00000000-0000-4000-8000-0000000000a1') = 'Ozzie',
    'new characters are called Ozzie';
  -- Level n starts at 25 * n * (n - 1) XP, as levelForXp in the app.
  assert public.game_level(-5) = 1 and public.game_level(0) = 1 and public.game_level(49) = 1;
  for n in 2..60 loop
    assert public.game_level(25 * n * (n - 1)) = n, format('level %s starts on its boundary', n);
    assert public.game_level(25 * n * (n - 1) - 1) = n - 1, format('level %s - 1 below it', n);
  end loop;
end $$;

-- Clients cannot write game state, even their own.
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
select pg_temp.expect_error($sql$
  select public.apply_game_state(auth.uid(), current_date, '[]', '[]', '[]', 'proud', 'x')
$sql$, '42501');
select pg_temp.expect_error($sql$
  insert into public.daily_rings (user_id, date, sleep_goal_min, step_goal, bedtime_target)
  values (auth.uid(), current_date, 420, 7000, '23:30')
$sql$, '42501');
reset role;

set local role service_role;
-- A: points last week (kept), and this week's days rescored from Monday on.
insert into public.point_events (user_id, date, source, rule_id, rule_version, points)
values ('00000000-0000-4000-8000-0000000000a1', date_trunc('week', current_date)::date - 3,
        'sleep', 'sleep_ring', 1, 30);
select public.apply_game_state(
  '00000000-0000-4000-8000-0000000000a1', date_trunc('week', current_date)::date,
  jsonb_build_array(jsonb_build_object(
    'date', current_date, 'sleep_progress', 1, 'move_progress', 0.5, 'wind_down_progress', null,
    'sleep_goal_min', 450, 'step_goal', 8000, 'bedtime_target', '23:15', 'points', 45)),
  jsonb_build_array(
    jsonb_build_object('date', current_date, 'source', 'sleep', 'rule_id', 'sleep_ring',
                       'rule_version', 1, 'points', 30),
    jsonb_build_object('date', current_date, 'source', 'activity', 'rule_id', 'move_ring',
                       'rule_version', 1, 'points', 15),
    jsonb_build_object('date', current_date, 'source', 'bonus', 'rule_id', 'all_rings',
                       'rule_version', 1, 'points', 0)),
  '[{"kind":"any_goal","current":4,"best":9,"last_date":null,"freezes_left":1}]',
  'sleepy', repeat('r', 60));
-- Rescoring the same window replaces rows instead of adding to them.
select public.apply_game_state(
  '00000000-0000-4000-8000-0000000000a1', date_trunc('week', current_date)::date,
  jsonb_build_array(jsonb_build_object(
    'date', current_date, 'sleep_progress', 1, 'move_progress', 0.5, 'wind_down_progress', null,
    'sleep_goal_min', 450, 'step_goal', 8000, 'bedtime_target', '23:15', 'points', 45)),
  jsonb_build_array(
    jsonb_build_object('date', current_date, 'source', 'sleep', 'rule_id', 'sleep_ring',
                       'rule_version', 1, 'points', 30),
    jsonb_build_object('date', current_date, 'source', 'activity', 'rule_id', 'move_ring',
                       'rule_version', 1, 'points', 15)),
  '[{"kind":"any_goal","current":4,"best":2,"last_date":null,"freezes_left":0}]',
  'sleepy', 'short_night');
reset role;
do $$ begin
  assert (select count(*) from public.daily_rings
           where user_id = '00000000-0000-4000-8000-0000000000a1') = 1;
  assert (select count(*) from public.point_events
           where user_id = '00000000-0000-4000-8000-0000000000a1') = 3,
    'zero-point events are not stored and rescoring replaces the window';
  assert (select (xp, level, mood, mood_reason) = (75, 2, 'sleepy', 'short_night')
            from public.characters where user_id = '00000000-0000-4000-8000-0000000000a1'),
    'xp counts points before the window too';
  assert (select (current, best, freezes_left) = (4, 9, 0) from public.streaks
           where user_id = '00000000-0000-4000-8000-0000000000a1' and kind = 'any_goal'),
    'best never goes down';
end $$;

-- Users read only their own rings.
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000b2');
do $$ begin
  assert (select count(*) from public.daily_rings) = 0;
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
do $$ begin
  assert (select count(*) from public.daily_rings) = 1;
end $$;
reset role;

-- ---------------------------------------------------------------------------
-- Phase 2: invites
-- ---------------------------------------------------------------------------
update public.profiles set display_name = 'Ada' where user_id = '00000000-0000-4000-8000-0000000000a1';
update public.profiles set display_name = 'Bo' where user_id = '00000000-0000-4000-8000-0000000000b2';

set local role anon;
select pg_temp.expect_error('select * from public.create_friend_invite()', '42501');
select pg_temp.expect_error('select * from public.get_friend_board()', '42501');
reset role;

set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
create temp table invite on commit drop as select * from public.create_friend_invite();
grant select on invite to authenticated;
do $$ begin
  assert (select code ~ '^[2-9A-HJKMNP-Z]{8}$' from invite), 'readable 8-character code';
  assert (select expires_at between now() + interval '6 days 23 hours' and now() + interval '7 days'
            from invite), 'expires in 7 days';
  assert (select code from public.create_friend_invite()) = (select code from invite),
    'the open invite is reused';
  assert (public.accept_friend_invite((select code from invite)))->>'status' = 'self';
end $$;

-- Lower case, a dash and spaces are all accepted.
select pg_temp.act_as('00000000-0000-4000-8000-0000000000b2');
do $$
declare result jsonb; typed text;
begin
  select ' ' || lower(left(code, 4)) || '-' || lower(right(code, 4)) || ' ' into typed from invite;
  result := public.accept_friend_invite(typed);
  assert result = '{"status": "ok", "friend_name": "Ada"}'::jsonb, result::text;
  assert (select count(*) from public.friendships) = 1, 'B sees the new friendship';
  -- A used code is no longer valid.
  assert public.accept_friend_invite(typed)->>'status' = 'invalid';
end $$;
select pg_temp.expect_error('select * from public.invite_attempts', '42501');
select pg_temp.expect_error($sql$
  insert into public.friendships (user_a, user_b)
  values ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000c3')
$sql$, '42501');

-- A new invite from A, then a repeat friendship is reported, not duplicated.
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
create temp table second_invite on commit drop as select * from public.create_friend_invite();
grant select on second_invite to authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000b2');
do $$ begin
  assert (select code from second_invite) <> (select code from invite), 'a used invite is not reused';
  assert public.accept_friend_invite((select code from second_invite))->>'status' = 'already_friends';
end $$;

-- Ten wrong guesses an hour, then even a valid code is refused.
select pg_temp.act_as('00000000-0000-4000-8000-0000000000c3');
do $$ begin
  for i in 1..10 loop
    assert public.accept_friend_invite('ZZZZ-ZZZ' || i)->>'status' = 'invalid';
  end loop;
  assert public.accept_friend_invite((select code from second_invite))->>'status' = 'too_many_attempts';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.invite_attempts
           where user_id = '00000000-0000-4000-8000-0000000000c3') = 10,
    'refused attempts are not counted again';
  assert (select used_by is null from public.friend_invites
           where code = (select code from second_invite));
end $$;

-- An older 32-character hex invite still works.
insert into public.friend_invites (code, inviter_id)
values (repeat('ab12', 8), '00000000-0000-4000-8000-0000000000a1');
set local role authenticated;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000d4');
do $$ begin
  assert public.accept_friend_invite(repeat('AB12', 8))->>'status' = 'ok';
end $$;
reset role;

-- ---------------------------------------------------------------------------
-- Phase 2: the board
-- ---------------------------------------------------------------------------
-- B has points today and last week, rings and a streak.
insert into public.point_events (user_id, date, source, rule_id, rule_version, points) values
  ('00000000-0000-4000-8000-0000000000b2', current_date, 'sleep', 'sleep_ring', 1, 30),
  ('00000000-0000-4000-8000-0000000000b2', date_trunc('week', current_date)::date, 'activity', 'move_ring', 1, 30),
  ('00000000-0000-4000-8000-0000000000b2', date_trunc('week', current_date)::date - 1, 'activity', 'move_ring', 1, 30);
insert into public.daily_rings (user_id, date, sleep_progress, move_progress, wind_down_progress,
                                sleep_goal_min, step_goal, bedtime_target, points)
values ('00000000-0000-4000-8000-0000000000b2', current_date, 1, 0.25, null, 420, 7000, '23:30', 37);
update public.streaks set current = 6 where user_id = '00000000-0000-4000-8000-0000000000b2' and kind = 'any_goal';

-- D shares, but A does not yet: sharing works both ways, so A still cannot see D.
insert into public.consent_events (user_id, kind, granted)
values ('00000000-0000-4000-8000-0000000000d4', 'friend_sharing', true);

set local role authenticated;
-- Without A's sharing, A sees only A's own numbers; friends carry no game fields.
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
do $$ begin
  assert (select count(*) from public.get_friend_board()) = 3, 'A, B and D';
  assert (select (visible, display_name, points_today) = (true, 'Ada', 45)
            from public.get_friend_board() where is_me);
  assert (select bool_and(not visible and display_name is null and points_week is null
                          and sleep_ring is null and not sharing)
            from public.get_friend_board() where not is_me);
end $$;
reset role;
insert into public.consent_events (user_id, kind, granted)
values ('00000000-0000-4000-8000-0000000000d4', 'friend_sharing', false),
       ('00000000-0000-4000-8000-0000000000c3', 'friend_sharing', true);
set local role authenticated;
insert into public.consent_events (user_id, kind, granted)
values (auth.uid(), 'friend_sharing', true);
select pg_temp.expect_error($sql$
  select public.send_high_five('00000000-0000-4000-8000-0000000000b2')
$sql$, '42501', 'not on your board');
do $$ begin
  assert (select not visible from public.get_friend_board()
           where user_id = '00000000-0000-4000-8000-0000000000b2'), 'B has not opted in yet';
end $$;

-- B opts in: both share, so each sees the other's game fields.
select pg_temp.act_as('00000000-0000-4000-8000-0000000000b2');
insert into public.consent_events (user_id, kind, granted)
values (auth.uid(), 'friend_sharing', true);
do $$ begin
  assert (select count(*) from public.get_friend_board()) = 2, 'B sees B and A only';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
do $$ begin
  assert (select (visible, sharing, display_name, character_name, level, points_today, points_week,
                  streak, sleep_ring, move_ring, wind_down_ring)
               is not distinct from (true, true, 'Bo', 'Ozzie', 1, 30, 60, 6, 1.000, 0.250, null::numeric)
            from public.get_friend_board() where user_id = '00000000-0000-4000-8000-0000000000b2'),
    'week runs Monday to today; rings are today''s';
  assert (select points_week from public.get_friend_board() where is_me) = 45;
end $$;

-- High-fives: once per friend per day, friends who share only.
do $$ begin
  assert public.send_high_five('00000000-0000-4000-8000-0000000000b2');
  assert not public.send_high_five('00000000-0000-4000-8000-0000000000b2'), 'one a day';
  assert (select high_fived_by_me and not high_fived_me from public.get_friend_board()
           where user_id = '00000000-0000-4000-8000-0000000000b2');
end $$;
-- C shares but is not a friend.
select pg_temp.expect_error($sql$
  select public.send_high_five('00000000-0000-4000-8000-0000000000c3')
$sql$, '42501', 'not on your board');
select pg_temp.expect_error($sql$
  select public.send_high_five('00000000-0000-4000-8000-0000000000d4')
$sql$, '42501', 'not on your board');
select pg_temp.expect_error($sql$
  select public.send_high_five(auth.uid())
$sql$, '42501', 'not on your board');
select pg_temp.expect_error($sql$
  insert into public.high_fives (from_user, to_user, date)
  values (auth.uid(), '00000000-0000-4000-8000-0000000000b2', current_date - 1)
$sql$, '42501');

select pg_temp.act_as('00000000-0000-4000-8000-0000000000b2');
do $$ begin
  assert (select high_fives_received from public.get_friend_board() where is_me) = 1;
  assert (select high_fived_me from public.get_friend_board()
           where user_id = '00000000-0000-4000-8000-0000000000a1');
  assert (select count(*) from public.high_fives) = 1, 'the receiver can read it';
end $$;
select pg_temp.act_as('00000000-0000-4000-8000-0000000000c3');
do $$ begin
  assert (select count(*) from public.high_fives) = 0, 'others cannot';
  assert (select count(*) from public.get_friend_board()) = 1, 'C has no friends';
end $$;

-- Turning sharing off hides B from A at once and blocks high-fives.
select pg_temp.act_as('00000000-0000-4000-8000-0000000000b2');
insert into public.consent_events (user_id, kind, granted)
values (auth.uid(), 'friend_sharing', false);
select pg_temp.expect_error($sql$
  select public.send_high_five('00000000-0000-4000-8000-0000000000a1')
$sql$, '42501', 'sharing consent required');
select pg_temp.act_as('00000000-0000-4000-8000-0000000000a1');
do $$ begin
  assert (select not visible and display_name is null and not high_fived_by_me
            from public.get_friend_board() where user_id = '00000000-0000-4000-8000-0000000000b2');
end $$;

-- Removing a friend takes them off the board.
select public.remove_friend('00000000-0000-4000-8000-0000000000d4');
do $$ begin
  assert (select count(*) from public.get_friend_board()) = 2;
end $$;
reset role;

-- Health-only deletion removes rings but keeps points, streaks, Ozzie, friends and high-fives.
set local role service_role;
select public.delete_user_health_data('00000000-0000-4000-8000-0000000000a1');
reset role;
do $$ begin
  assert (select count(*) from public.daily_rings where user_id = '00000000-0000-4000-8000-0000000000a1') = 0;
  assert (select count(*) from public.point_events where user_id = '00000000-0000-4000-8000-0000000000a1') = 3;
  assert (select xp from public.characters where user_id = '00000000-0000-4000-8000-0000000000a1') = 75;
  assert (select count(*) from public.friendships) = 1;
  assert (select count(*) from public.high_fives) = 1;
end $$;

-- Deleting an account removes its friendships, invites and high-fives.
delete from auth.users where id = '00000000-0000-4000-8000-0000000000a1';
do $$ begin
  assert (select count(*) from public.friendships) = 0;
  assert (select count(*) from public.high_fives) = 0;
  assert (select count(*) from public.friend_invites
           where inviter_id = '00000000-0000-4000-8000-0000000000a1') = 0;
end $$;

rollback;
\echo 'play SQL checks passed'
