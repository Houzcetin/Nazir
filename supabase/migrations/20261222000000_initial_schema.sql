-- Nazir: initial schema.
-- One baseline for a new, empty Supabase project. It replaces the 17 migrations
-- of the earlier repository and creates the same final schema.
-- Principles (see docs/ARCHITECTURE.md):
--   * Daily aggregates only, never raw intraday streams.
--   * RLS on every table. Health data and game state are written only by the
--     service role (Edge Functions) or by narrow SECURITY DEFINER RPCs.
--   * Friends see game fields only, via get_friend_board(), never daily_metrics.
-- Do not edit after it is applied; add a new migration file instead.

create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;
-- supabase_vault is enabled by default on Supabase projects; refresh tokens live there.

-- Functions are created before the tables they use.
set check_function_bodies = false;

-- FUNCTION: accept_friend_invite(text)
CREATE FUNCTION public.accept_friend_invite(invite_code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid := auth.uid();
  normalized text := upper(regexp_replace(coalesce(invite_code, ''), '[^A-Za-z0-9]', '', 'g'));
  inv public.friend_invites;
  name text;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  if (select count(*) from public.invite_attempts
       where user_id = uid and at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('status', 'too_many_attempts');
  end if;

  select * into inv from public.friend_invites
   where code in (normalized, lower(normalized))
     and used_by is null and expires_at > now()
   for update;
  if not found then
    insert into public.invite_attempts (user_id) values (uid);
    return jsonb_build_object('status', 'invalid');
  end if;
  if inv.inviter_id = uid then return jsonb_build_object('status', 'self'); end if;

  select p.display_name into name from public.profiles p where p.user_id = inv.inviter_id;
  if public.are_friends(uid, inv.inviter_id) then
    return jsonb_build_object('status', 'already_friends', 'friend_name', name);
  end if;
  if (select count(*) from public.friendships f where uid in (f.user_a, f.user_b)) >= 100
     or (select count(*) from public.friendships f
          where inv.inviter_id in (f.user_a, f.user_b)) >= 100 then
    return jsonb_build_object('status', 'full');
  end if;

  insert into public.friendships (user_a, user_b)
  values (least(inv.inviter_id, uid), greatest(inv.inviter_id, uid))
  on conflict do nothing;
  update public.friend_invites set used_by = uid where code = inv.code;
  return jsonb_build_object('status', 'ok', 'friend_name', name);
end $$;

-- FUNCTION: accept_suggested_task(bigint)
CREATE FUNCTION public.accept_suggested_task(task_id bigint) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.tasks set status = 'active'
   where id = task_id and user_id = auth.uid() and status = 'suggested';
$$;

-- FUNCTION: active_challenge_count(uuid)
CREATE FUNCTION public.active_challenge_count(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select count(*)::int
    from public.challenge_members m
    join public.challenges c on c.id = m.challenge_id
   where m.user_id = p_user and m.status = 'accepted'
     and c.cancelled_at is null and c.finished_at is null
     and c.ends_at >= public.user_today(p_user);
$$;

-- FUNCTION: apply_consent_event()
CREATE FUNCTION public.apply_consent_event() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare ts timestamptz := case when new.granted then new.at else null end;
begin
  update public.profiles set
    health_consent_at  = case when new.kind = 'health_data'    then ts else health_consent_at  end,
    coach_consent_at   = case when new.kind = 'ai_coach'       then ts else coach_consent_at   end,
    sharing_consent_at = case when new.kind = 'friend_sharing' then ts else sharing_consent_at end
  where user_id = new.user_id;
  return new;
end $$;

-- FUNCTION: apply_game_state(uuid, date, jsonb, jsonb, jsonb, text, text)
CREATE FUNCTION public.apply_game_state(p_user_id uuid, p_from date, p_rings jsonb, p_events jsonb, p_streaks jsonb, p_mood text, p_mood_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare total int;
begin
  if p_user_id is null or p_from is null then raise exception 'invalid game state'; end if;

  delete from public.daily_rings where user_id = p_user_id and date >= p_from;
  insert into public.daily_rings (
    user_id, date, sleep_progress, move_progress, wind_down_progress,
    sleep_goal_min, step_goal, bedtime_target, points
  )
  select p_user_id, r.date, r.sleep_progress, r.move_progress, r.wind_down_progress,
         r.sleep_goal_min, r.step_goal, r.bedtime_target, r.points
    from jsonb_to_recordset(coalesce(p_rings, '[]')) as r(
      date date, sleep_progress numeric, move_progress numeric, wind_down_progress numeric,
      sleep_goal_min int, step_goal int, bedtime_target text, points int
    )
   where r.date >= p_from;

  delete from public.point_events where user_id = p_user_id and date >= p_from;
  insert into public.point_events (user_id, date, source, rule_id, rule_version, points)
  select p_user_id, e.date, e.source, e.rule_id, e.rule_version, e.points
    from jsonb_to_recordset(coalesce(p_events, '[]')) as e(
      date date, source text, rule_id text, rule_version int, points int
    )
   where e.date >= p_from and e.points > 0;

  insert into public.streaks (user_id, kind, current, best, last_date, freezes_left)
  select p_user_id, s.kind, s.current, s.best, s.last_date, s.freezes_left
    from jsonb_to_recordset(coalesce(p_streaks, '[]')) as s(
      kind text, current int, best int, last_date date, freezes_left int
    )
  on conflict (user_id, kind) do update set
    current = excluded.current,
    best = greatest(public.streaks.best, excluded.best),
    last_date = excluded.last_date,
    freezes_left = excluded.freezes_left;

  select coalesce(sum(points), 0)::int into total
    from public.point_events where user_id = p_user_id;
  update public.characters set
    xp = total,
    level = public.game_level(total),
    mood = p_mood,
    mood_reason = left(p_mood_reason, 40)
   where user_id = p_user_id;
end $$;

-- FUNCTION: are_friends(uuid, uuid)
CREATE FUNCTION public.are_friends(a uuid, b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.friendships
                  where user_a = least(a,b) and user_b = greatest(a,b));
$$;

-- FUNCTION: challenge_scores(bigint)
CREATE FUNCTION public.challenge_scores(p_challenge bigint) RETURNS TABLE(user_id uuid, points integer, rings integer)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select m.user_id,
         coalesce(sum(r.points), 0)::int,
         coalesce(sum((coalesce(r.sleep_progress, 0) >= 1)::int
                    + (coalesce(r.move_progress, 0) >= 1)::int
                    + (coalesce(r.wind_down_progress, 0) >= 1)::int), 0)::int
    from public.challenge_members m
    join public.challenges c on c.id = m.challenge_id
    left join public.daily_rings r
      on r.user_id = m.user_id
     and r.date between c.starts_at and least(c.ends_at, coalesce(m.left_on, c.ends_at))
   where m.challenge_id = p_challenge and m.status in ('accepted', 'left')
   group by m.user_id;
$$;

-- TABLE: sync_queue
CREATE TABLE public.sync_queue (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    data_type text NOT NULL,
    date date NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    run_after timestamp with time zone DEFAULT now() NOT NULL,
    last_error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT sync_queue_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'running'::text, 'done'::text, 'failed'::text])))
);

-- FUNCTION: claim_sync_jobs(integer)
CREATE FUNCTION public.claim_sync_jobs(batch_size integer DEFAULT 25) RETURNS SETOF public.sync_queue
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.sync_queue q
     set status = 'running', attempts = q.attempts + 1
   where q.id in (
     select id from public.sync_queue
      where status = 'pending' and run_after <= now()
      order by run_after
      limit batch_size
      for update skip locked)
  returning q.*;
$$;

-- FUNCTION: claim_sync_jobs(integer, uuid)
CREATE FUNCTION public.claim_sync_jobs(batch_size integer, p_user_id uuid) RETURNS SETOF public.sync_queue
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.sync_queue q
     set status = 'running', attempts = q.attempts + 1
   where q.id in (
     select id from public.sync_queue
      where user_id = p_user_id and status = 'pending' and run_after <= now()
      order by run_after
      limit batch_size
      for update skip locked)
  returning q.*;
$$;

-- FUNCTION: coach_messages_today(uuid)
CREATE FUNCTION public.coach_messages_today(p_user_id uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select count(*)::int from public.coach_messages
   where user_id = p_user_id and role = 'user' and created_at >= now() - interval '24 hours';
$$;

-- FUNCTION: create_challenge(text, text, uuid[])
CREATE FUNCTION public.create_challenge(p_kind text, p_length text, p_friends uuid[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid := auth.uid();
  today date;
  friends uuid[];
  starts date;
  days int;
  new_id bigint;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  if p_kind not in ('duel', 'team') or p_length not in ('2days', 'weekend', 'week') then
    raise exception 'invalid challenge' using errcode = '22023';
  end if;
  select array_agg(distinct f) into friends from unnest(coalesce(p_friends, '{}')) f where f is not null;
  if friends is null or uid = any(friends)
     or (p_kind = 'duel' and cardinality(friends) <> 1)
     or (p_kind = 'team' and cardinality(friends) not between 1 and 4) then
    raise exception 'invalid challenge' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p
                  where p.user_id = uid and p.sharing_consent_at is not null) then
    raise exception 'sharing consent required' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('challenges:' || uid::text, 0));
  perform public.settle_challenges(uid);
  if public.active_challenge_count(uid) >= 3 then
    return jsonb_build_object('status', 'too_many');
  end if;
  if exists (
    select 1 from unnest(friends) f
     where not public.are_friends(uid, f)
        or not exists (select 1 from public.profiles p
                        where p.user_id = f and p.sharing_consent_at is not null)
  ) then
    return jsonb_build_object('status', 'friend_unavailable');
  end if;

  today := public.user_today(uid);
  if p_length = 'weekend' then
    starts := today + (6 - extract(isodow from today)::int + 7) % 7;
    days := 2;
  else
    starts := today;
    days := case p_length when '2days' then 2 else 7 end;
  end if;

  insert into public.challenges (creator_id, title, type, metric, target, starts_at, ends_at, length)
  values (
    uid,
    case p_length when '2days' then '2-day' when 'weekend' then 'Weekend' else '1-week' end
      || case p_kind when 'duel' then ' duel' else ' relay' end,
    case p_kind when 'duel' then 'competitive' else 'coop' end,
    case p_kind when 'duel' then 'points' else 'rings' end,
    null, starts, starts + days - 1, p_length
  )
  returning id into new_id;

  insert into public.challenge_members (challenge_id, user_id, status, responded_at)
  values (new_id, uid, 'accepted', now());
  insert into public.challenge_members (challenge_id, user_id)
  select new_id, f from unnest(friends) f;
  return jsonb_build_object('status', 'ok', 'id', new_id);
end $$;

-- FUNCTION: create_friend_invite()
CREATE FUNCTION public.create_friend_invite() RETURNS TABLE(code text, expires_at timestamp with time zone)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
#variable_conflict use_column
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  return query
    select i.code, i.expires_at from public.friend_invites i
     where i.inviter_id = uid and i.used_by is null
       and i.expires_at > now() + interval '1 day'
       and i.code ~ '^[2-9A-HJKMNP-Z]{8}$'
     order by i.created_at desc
     limit 1;
  if found then return; end if;
  loop
    begin
      return query
        insert into public.friend_invites (code, inviter_id)
        values (public.new_invite_code(), uid)
        returning friend_invites.code, friend_invites.expires_at;
      return;
    exception when unique_violation then
      -- A clash with an existing code: draw again.
    end;
  end loop;
end $_$;

-- FUNCTION: delete_user_health_data(uuid)
CREATE FUNCTION public.delete_user_health_data(p_user_id uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare sid uuid;
begin
  -- Lock the connection while removing its Vault secret and local health data.
  select refresh_token_secret_id into sid
    from public.health_connections where user_id = p_user_id for update;
  delete from public.daily_metrics where user_id = p_user_id;
  delete from public.sync_queue where user_id = p_user_id;
  delete from public.weekly_insights where user_id = p_user_id;
  delete from public.coach_messages where user_id = p_user_id;
  delete from public.summary_feedback where user_id = p_user_id;
  delete from public.workouts where user_id = p_user_id;
  delete from public.paired_devices where user_id = p_user_id;
  delete from public.daily_rings where user_id = p_user_id;
  delete from public.fitness_tests where user_id = p_user_id;
  delete from public.health_connections where user_id = p_user_id;
  delete from vault.secrets where id = sid;
end $$;

-- FUNCTION: enqueue_backfill(uuid, integer)
CREATE FUNCTION public.enqueue_backfill(p_user_id uuid, p_days integer DEFAULT 35) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  tz    text;
  today date;
  n     int;
begin
  select coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC') into tz
    from public.profiles p where p.user_id = p_user_id;
  today := (now() at time zone coalesce(tz, 'UTC'))::date;

  insert into public.sync_queue (user_id, data_type, date)
  select p_user_id, t.data_type, d::date
    from unnest(public.health_data_types()) as t(data_type),
         generate_series(today - least(greatest(p_days, 0), 90), today, interval '1 day') as d
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- FUNCTION: enqueue_recent_sync(integer)
CREATE FUNCTION public.enqueue_recent_sync(p_days integer DEFAULT 2) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  insert into public.sync_queue (user_id, data_type, date)
  select c.user_id, t.data_type, d::date
    from public.health_connections c
    left join public.profiles p on p.user_id = c.user_id
    cross join unnest(public.health_data_types()) as t(data_type)
    cross join lateral generate_series(
      (now() at time zone coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC'))::date
        - least(greatest(coalesce(p_days, 2), 0), 7),
      (now() at time zone coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC'))::date,
      interval '1 day') as d
   where c.status = 'active'
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- FUNCTION: enqueue_webhook_job(text, text, date[])
CREATE FUNCTION public.enqueue_webhook_job(p_health_user_id text, p_data_type text, p_dates date[]) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid;
  n int;
begin
  if p_data_type is null or p_data_type <> all(public.health_data_types()) then return 0; end if;
  select user_id into uid from public.health_connections
   where health_user_id = p_health_user_id and status = 'active';
  if uid is null then return 0; end if;

  insert into public.sync_queue (user_id, data_type, date)
  select uid, p_data_type, dates.d
    from (select distinct d from unnest(p_dates) as d
           where d is not null order by d limit 14) as dates
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- FUNCTION: game_level(integer)
CREATE FUNCTION public.game_level(p_xp integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select greatest(1, floor((1 + sqrt(1 + 0.16 * greatest(p_xp, 0))) / 2)::int);
$$;

-- FUNCTION: get_challenges()
CREATE FUNCTION public.get_challenges() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid := auth.uid();
  today date;
  me_sharing boolean;
  result jsonb;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  perform public.settle_challenges(uid);
  select public.local_today(p.timezone), p.sharing_consent_at is not null
    into today, me_sharing
    from public.profiles p where p.user_id = uid;

  with mine as (
    select c.*, m.status as my_status, m.outcome as my_outcome, m.seen_result_at
      from public.challenges c
      join public.challenge_members m on m.challenge_id = c.id and m.user_id = uid
     where (m.status = 'invited' and c.cancelled_at is null and today <= c.starts_at)
        or (m.status in ('accepted', 'left') and c.cancelled_at is null
            and (c.finished_at is null or c.finished_at > now() - interval '7 days'
                 or m.seen_result_at is null))
        or (m.status = 'accepted' and c.creator_id = uid
            and c.cancelled_at > now() - interval '2 days')
  ),
  scores as (
    select x.id as challenge_id, s.* from mine x cross join lateral public.challenge_scores(x.id) s
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id,
      'kind', case x.type when 'competitive' then 'duel' else 'team' end,
      'length', x.length,
      'title', x.title,
      'starts_at', x.starts_at,
      'ends_at', x.ends_at,
      'today', today,
      'creator_id', x.creator_id,
      'my_status', x.my_status,
      'state', case
          when x.cancelled_at is not null then 'cancelled'
          when x.my_status = 'invited' then 'invite'
          when x.finished_at is not null then 'finished'
          when today < x.starts_at then 'upcoming'
          when today > x.ends_at then 'ended'
          else 'live' end,
      'target', case when x.type = 'coop' then coalesce(x.target::int, 2 * (x.ends_at - x.starts_at + 1) * (
          select count(*) from public.challenge_members m
           where m.challenge_id = x.id and m.status in ('accepted', 'left'))) end,
      'result_seen', x.seen_result_at is not null,
      'members', (
        select jsonb_agg(jsonb_build_object(
            'user_id', m.user_id,
            'is_me', m.user_id = uid,
            'name', case when m.user_id = uid then null else p.display_name end,
            'status', m.status,
            'visible', v.visible,
            'points', case when not v.visible then null
                           when x.finished_at is not null and x.type = 'competitive' then m.progress::int
                           else coalesce(s.points, 0) end,
            'rings', case when not v.visible then null
                          when x.finished_at is not null and x.type = 'coop' then m.progress::int
                          else coalesce(s.rings, 0) end,
            'outcome', m.outcome,
            'today_rings', case when v.visible and m.status = 'accepted' then (
                select jsonb_build_object(
                  'sleep', coalesce(r.sleep_progress, 0) >= 1,
                  'move', coalesce(r.move_progress, 0) >= 1,
                  'wind_down', coalesce(r.wind_down_progress, 0) >= 1)
                  from public.daily_rings r
                 where r.user_id = m.user_id and r.date = public.local_today(p.timezone)
                   and r.date between x.starts_at and x.ends_at) end,
            'days', case when v.visible and x.finished_at is null then (
                select coalesce(jsonb_agg(jsonb_build_object('date', r.date, 'points', r.points)
                                order by r.date), '[]')
                  from public.daily_rings r
                 where r.user_id = m.user_id
                   and r.date between x.starts_at
                                  and least(x.ends_at, coalesce(m.left_on, x.ends_at))) end
          ) order by m.user_id <> uid, m.joined_at, m.user_id)
          from public.challenge_members m
          join public.profiles p on p.user_id = m.user_id
          cross join lateral (select m.user_id = uid
                                  or (me_sharing and p.sharing_consent_at is not null) as visible) v
          left join scores s on s.challenge_id = x.id and s.user_id = m.user_id
         where m.challenge_id = x.id and m.status <> 'declined'
           and not (m.status = 'invited' and (x.cancelled_at is not null
                    or x.finished_at is not null or today > x.starts_at))
      )
    ) order by x.starts_at desc, x.id desc), '[]'::jsonb)
    into result
    from mine x;
  return result;
end $$;

-- FUNCTION: get_friend_board()
CREATE FUNCTION public.get_friend_board() RETURNS TABLE(user_id uuid, is_me boolean, visible boolean, sharing boolean, display_name text, character_name text, level integer, mood text, points_today integer, points_week integer, streak integer, sleep_ring numeric, move_ring numeric, wind_down_ring numeric, high_fived_by_me boolean, high_fived_me boolean, high_fives_received integer)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  with me as (
    select p.user_id as uid, p.sharing_consent_at is not null as sharing,
           public.local_today(p.timezone) as today
      from public.profiles p
     where p.user_id = auth.uid()
  ),
  people as (
    select me.uid from me
    union
    select case when f.user_a = me.uid then f.user_b else f.user_a end
      from me join public.friendships f on me.uid in (f.user_a, f.user_b)
  ),
  shown as (
    select x.uid, x.uid = me.uid as is_me, p.sharing_consent_at is not null as sharing,
           x.uid = me.uid or (me.sharing and p.sharing_consent_at is not null) as visible,
           public.local_today(p.timezone) as today
      from people x cross join me
      join public.profiles p on p.user_id = x.uid
  )
  select s.uid, s.is_me, s.visible, s.sharing and (s.is_me or me.sharing),
         case when s.visible then p.display_name end,
         case when s.visible then c.name end,
         case when s.visible then c.level end,
         case when s.visible then c.mood end,
         case when s.visible then coalesce((select sum(pe.points) from public.point_events pe
                where pe.user_id = s.uid and pe.date = s.today), 0)::int end,
         case when s.visible then coalesce((select sum(pe.points) from public.point_events pe
                where pe.user_id = s.uid
                  and pe.date >= date_trunc('week', s.today)::date and pe.date <= s.today), 0)::int end,
         case when s.visible then coalesce((select st.current from public.streaks st
                where st.user_id = s.uid and st.kind = 'any_goal'), 0) end,
         r.sleep_progress, r.move_progress, r.wind_down_progress,
         s.visible and not s.is_me and exists (select 1 from public.high_fives h
                where h.from_user = me.uid and h.to_user = s.uid and h.date = me.today),
         s.visible and not s.is_me and exists (select 1 from public.high_fives h
                where h.from_user = s.uid and h.to_user = me.uid
                  and h.created_at > now() - interval '24 hours'),
         case when s.is_me then (select count(*) from public.high_fives h
                where h.to_user = me.uid and h.created_at > now() - interval '24 hours')::int end
    from shown s
    cross join me
    join public.profiles p on p.user_id = s.uid
    left join public.characters c on c.user_id = s.uid
    left join public.daily_rings r on s.visible and r.user_id = s.uid and r.date = s.today
   order by s.is_me desc, s.uid;
$$;

-- FUNCTION: get_health_refresh_token(uuid)
CREATE FUNCTION public.get_health_refresh_token(p_user_id uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select s.decrypted_secret
    from public.health_connections c
    join vault.decrypted_secrets s on s.id = c.refresh_token_secret_id
   where c.user_id = p_user_id and c.status = 'active';
$$;

-- FUNCTION: handle_new_user()
CREATE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  insert into public.profiles (user_id, display_name)
  values (new.id, left(nullif(btrim(coalesce(new.raw_user_meta_data->>'name',
                                             new.raw_user_meta_data->>'full_name')), ''), 40));
  insert into public.characters (user_id) values (new.id);
  insert into public.streaks (user_id, kind)
  values (new.id,'sleep_window'), (new.id,'step_goal'), (new.id,'any_goal');
  return new;
end $$;

-- FUNCTION: health_data_types()
CREATE FUNCTION public.health_data_types() RETURNS text[]
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select array['sleep','steps','daily-resting-heart-rate','daily-heart-rate-variability',
               'active-zone-minutes','activity-level','total-calories',
               'daily-oxygen-saturation','exercise','daily-vo2-max']
$$;

-- FUNCTION: is_challenge_member(bigint)
CREATE FUNCTION public.is_challenge_member(cid bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.challenge_members
                  where challenge_id = cid and user_id = auth.uid());
$$;

-- FUNCTION: leave_challenge(bigint)
CREATE FUNCTION public.leave_challenge(p_challenge bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid := auth.uid();
  c public.challenges;
  today date;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  select ch.* into c from public.challenges ch
    join public.challenge_members m on m.challenge_id = ch.id
   where ch.id = p_challenge and m.user_id = uid and m.status = 'accepted'
     and ch.cancelled_at is null and ch.finished_at is null
   for update of ch;
  if not found then return; end if;
  today := public.user_today(uid);
  if today > c.ends_at then return; end if;

  if today < c.starts_at then
    if c.creator_id = uid then
      update public.challenges set cancelled_at = now() where id = c.id;
    else
      update public.challenge_members set status = 'declined', responded_at = now()
       where challenge_id = c.id and user_id = uid;
    end if;
  else
    update public.challenge_members set status = 'left', left_on = today, responded_at = now()
     where challenge_id = c.id and user_id = uid;
  end if;
end $$;

-- FUNCTION: local_today(text)
CREATE FUNCTION public.local_today(p_timezone text) RETURNS date
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select (now() at time zone coalesce(
    (select z.name from pg_catalog.pg_timezone_names z where z.name = p_timezone), 'UTC'))::date;
$$;

-- FUNCTION: mark_challenge_seen(bigint)
CREATE FUNCTION public.mark_challenge_seen(p_challenge bigint) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.challenge_members set seen_result_at = coalesce(seen_result_at, now())
   where challenge_id = p_challenge and user_id = auth.uid();
$$;

-- FUNCTION: new_invite_code()
CREATE FUNCTION public.new_invite_code() RETURNS text
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
declare
  alphabet constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';  -- 31 characters
  bytes bytea;
  b int;
  code text := '';
begin
  while length(code) < 8 loop
    bytes := extensions.gen_random_bytes(16);
    for i in 0..15 loop
      b := get_byte(bytes, i);
      -- Rejection sampling keeps every character equally likely (248 = 8 * 31).
      if b < 248 and length(code) < 8 then
        code := code || substr(alphabet, 1 + b % 31, 1);
      end if;
    end loop;
  end loop;
  return code;
end $$;

-- FUNCTION: remove_friend(uuid)
CREATE FUNCTION public.remove_friend(friend_id uuid) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  delete from public.friendships
   where user_a = least(auth.uid(), friend_id) and user_b = greatest(auth.uid(), friend_id);
$$;

-- FUNCTION: request_sync(integer)
CREATE FUNCTION public.request_sync(days_back integer DEFAULT 1) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid := auth.uid();
  tz  text;
  n   int;
begin
  if uid is null then raise exception 'not authenticated'; end if;
  if not exists (select 1 from public.health_connections
                  where user_id = uid and status = 'active') then
    raise exception 'google health not connected';
  end if;
  select coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC') into tz
    from public.profiles p where p.user_id = uid;
  insert into public.sync_queue (user_id, data_type, date)
  select uid, t.data_type, d::date
    from unnest(public.health_data_types()) as t(data_type),
         generate_series((now() at time zone coalesce(tz,'UTC'))::date - least(greatest(days_back,0),7),
                         (now() at time zone coalesce(tz,'UTC'))::date, interval '1 day') as d
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- FUNCTION: reserve_coach_question(uuid, uuid, text, integer, integer)
CREATE FUNCTION public.reserve_coach_question(p_user_id uuid, p_thread_id uuid, p_question text, p_limit integer, p_global_limit integer) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  reserved_at timestamptz;
begin
  if p_user_id is null or p_thread_id is null or p_question is null
     or length(btrim(p_question)) = 0 or length(p_question) > 500
     or p_limit is null or p_limit < 1
     or p_global_limit is null or p_global_limit < 1 then
    raise exception 'invalid_coach_reservation' using errcode = '22023';
  end if;

  -- Always lock the user first, then the shared allowance. The global lock also serializes
  -- reservations for different users. Both count+insert checks use fresh READ COMMITTED
  -- snapshots after waiting; neither transaction lock spans an API call.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text, 0));
  perform pg_catalog.pg_advisory_xact_lock(1802462051, 1);
  reserved_at := clock_timestamp();

  if (select count(*) from public.coach_messages
       where role = 'user' and created_at >= reserved_at - interval '24 hours')
       >= p_global_limit then
    return 'coach_busy';
  end if;
  if (select count(*) from public.coach_messages
       where user_id = p_user_id and role = 'user'
         and created_at >= reserved_at - interval '24 hours') >= least(p_limit, 100) then
    return 'daily_limit';
  end if;

  insert into public.coach_messages (user_id, thread_id, role, content, created_at)
  values (p_user_id, p_thread_id, 'user', p_question, reserved_at);
  return 'reserved';
end $$;

-- FUNCTION: respond_to_challenge(bigint, boolean)
CREATE FUNCTION public.respond_to_challenge(p_challenge bigint, p_accept boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  uid uuid := auth.uid();
  c public.challenges;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('challenges:' || uid::text, 0));
  -- An invite stays 'invited' when it expires; the challenge's dates and cancellation
  -- tell whether it can still be answered.
  select ch.* into c from public.challenges ch
    join public.challenge_members m on m.challenge_id = ch.id
   where ch.id = p_challenge and m.user_id = uid and m.status = 'invited'
   for update of ch;
  if not found then return jsonb_build_object('status', 'not_invited'); end if;
  if c.cancelled_at is not null or c.finished_at is not null
     or public.user_today(uid) > c.starts_at then
    return jsonb_build_object('status', 'expired');
  end if;
  perform public.settle_challenges(uid);

  if p_accept then
    if not exists (select 1 from public.profiles p
                    where p.user_id = uid and p.sharing_consent_at is not null) then
      raise exception 'sharing consent required' using errcode = '42501';
    end if;
    if public.active_challenge_count(uid) >= 3 then
      return jsonb_build_object('status', 'too_many');
    end if;
  end if;
  update public.challenge_members
     set status = case when p_accept then 'accepted' else 'declined' end, responded_at = now()
   where challenge_id = p_challenge and user_id = uid;
  return jsonb_build_object('status', 'ok');
end $$;

-- FUNCTION: run_scheduled_sync()
CREATE FUNCTION public.run_scheduled_sync() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  project_url text;
  secret text;
begin
  perform public.enqueue_recent_sync(2);
  select decrypted_secret into project_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'sync_cron_secret';
  if nullif(btrim(project_url), '') is null or nullif(btrim(secret), '') is null then
    raise notice 'scheduled_sync_missing_configuration';
    return;
  end if;
  perform net.http_post(
    url := project_url || '/functions/v1/sync-worker',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000);
end $$;

-- FUNCTION: seed_demo_metrics(uuid, integer)
CREATE FUNCTION public.seed_demo_metrics(p_user_id uuid, p_days integer DEFAULT 35) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  tz    text;
  today date;
  n     int;
begin
  if exists (select 1 from public.daily_metrics
              where user_id = p_user_id and not is_demo) then
    raise exception 'user has real data; refusing to seed demo rows';
  end if;

  select coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC') into tz
    from public.profiles p where p.user_id = p_user_id;
  today := (now() at time zone coalesce(tz, 'UTC'))::date;

  delete from public.daily_metrics where user_id = p_user_id and is_demo;

  insert into public.daily_metrics (
    user_id, date, sleep_minutes, sleep_efficiency, deep_min, rem_min, light_min, awake_min,
    bedtime, wake_time, resting_hr, hrv_ms, spo2_avg,
    steps, active_zone_min, active_min, total_calories, exercise_count,
    source_updated_at, is_demo)
  select
    p_user_id, x.d, x.sleep, 92.0 - x.i % 6,
    round(x.sleep * 0.18)::int, round(x.sleep * 0.22)::int,
    x.sleep - round(x.sleep * 0.18)::int - round(x.sleep * 0.22)::int, 25 + x.i % 15,
    (x.d::timestamp + interval '7 hours' - make_interval(mins => x.sleep + 25 + x.i % 15)) at time zone coalesce(tz, 'UTC'),
    (x.d::timestamp + interval '7 hours') at time zone coalesce(tz, 'UTC'),
    58 + (x.i % 5) + case when x.d = today then 4 else 0 end,
    46 - (x.i % 7) - case when x.d = today then 8 else 0 end,
    96.0 + (x.i % 3) * 0.5,
    7200 + ((x.i * 937) % 4200), 18 + ((x.i * 7) % 35), 30 + ((x.i * 11) % 45),
    2150 + ((x.i * 53) % 500), case when x.i % 3 = 0 then 1 else 0 end,
    now(), true
  from (
    select d::date as d,
           (today - d::date) as i,
           case when d::date = today then 338            -- short night
                else 425 + (((today - d::date) * 37) % 55) - 20
           end as sleep
      from generate_series(today - greatest(p_days - 1, 0), today, interval '1 day') as d
  ) x;
  get diagnostics n = row_count;
  return n;
end $$;

-- FUNCTION: send_high_five(uuid)
CREATE FUNCTION public.send_high_five(friend_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare uid uuid := auth.uid(); today date;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  select public.local_today(p.timezone) into today
    from public.profiles p where p.user_id = uid and p.sharing_consent_at is not null;
  if today is null then raise exception 'sharing consent required' using errcode = '42501'; end if;
  if friend_id is null or friend_id = uid or not public.are_friends(uid, friend_id)
     or not exists (select 1 from public.profiles p
                     where p.user_id = friend_id and p.sharing_consent_at is not null) then
    raise exception 'not on your board' using errcode = '42501';
  end if;
  insert into public.high_fives (from_user, to_user, date) values (uid, friend_id, today)
  on conflict do nothing;
  return found;
end $$;

-- FUNCTION: set_character(text, text)
CREATE FUNCTION public.set_character(new_name text, new_avatar_key text) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.characters set name = new_name, avatar_key = new_avatar_key
   where user_id = auth.uid();
$$;

-- FUNCTION: set_consent_event_at()
CREATE FUNCTION public.set_consent_event_at() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  new.at := now();
  return new;
end $$;

-- FUNCTION: set_updated_at()
CREATE FUNCTION public.set_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  new.updated_at := now();
  return new;
end $$;

-- FUNCTION: settle_challenges(uuid)
CREATE FUNCTION public.settle_challenges(p_user uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  c public.challenges;
  joined int;
  v_target int;
  total int;
  best int;
  leaders int;
begin
  for c in
    select ch.* from public.challenges ch
     where ch.cancelled_at is null and ch.finished_at is null
       and exists (select 1 from public.challenge_members m
                    where m.challenge_id = ch.id and m.user_id = p_user)
     for update
  loop
    select count(*) into joined from public.challenge_members m
     where m.challenge_id = c.id and m.user_id <> c.creator_id and m.status in ('accepted', 'left');

    -- Nobody else joined, and no invite can still be accepted: cancelled.
    if joined = 0 and not exists (
      select 1 from public.challenge_members m
       where m.challenge_id = c.id and m.status = 'invited'
         and public.user_today(m.user_id) <= c.starts_at
    ) then
      update public.challenges set cancelled_at = now() where id = c.id;
      continue;
    end if;

    if current_date <= c.ends_at + 1 then continue; end if;

    update public.challenge_members m set progress = case when c.type = 'coop' then s.rings else s.points end
      from public.challenge_scores(c.id) s
     where m.challenge_id = c.id and m.user_id = s.user_id;

    if c.type = 'coop' then
      select count(*), coalesce(sum(m.progress), 0) into joined, total
        from public.challenge_members m
       where m.challenge_id = c.id and m.status in ('accepted', 'left');
      v_target := 2 * joined * (c.ends_at - c.starts_at + 1);
      update public.challenge_members
         set outcome = case when total >= v_target then 'done' else 'missed' end
       where challenge_id = c.id and status in ('accepted', 'left');
      update public.challenges set target = v_target, finished_at = now() where id = c.id;
    else
      -- A duel: whoever left loses; otherwise the higher total wins and equal totals draw.
      select max(m.progress) filter (where m.status = 'accepted'),
             count(*) filter (where m.status = 'accepted' and m.progress = (
               select max(x.progress) from public.challenge_members x
                where x.challenge_id = c.id and x.status = 'accepted'))
        into best, leaders
        from public.challenge_members m where m.challenge_id = c.id;
      update public.challenge_members m set outcome = case
          when m.status = 'left' then 'lost'
          when m.progress < best then 'lost'
          when leaders > 1 then 'draw'
          else 'won' end
       where m.challenge_id = c.id and m.status in ('accepted', 'left');
      update public.challenges set finished_at = now() where id = c.id;
    end if;
  end loop;
end $$;

-- FUNCTION: store_health_connection(uuid, text, text, text[])
CREATE FUNCTION public.store_health_connection(p_user_id uuid, p_health_user_id text, p_refresh_token text, p_scopes text[]) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  sid uuid;
begin
  if not exists (select 1 from public.profiles
                  where user_id = p_user_id and health_consent_at is not null) then
    raise exception 'health consent required' using errcode = '42501';
  end if;
  if p_refresh_token is null or p_refresh_token = '' then
    raise exception 'refresh token required';
  end if;

  select refresh_token_secret_id into sid
    from public.health_connections where user_id = p_user_id;

  if sid is null then
    sid := vault.create_secret(
      p_refresh_token,
      'google_health_refresh_' || p_user_id::text,
      'Google Health refresh token');
    insert into public.health_connections
      (user_id, health_user_id, refresh_token_secret_id, scopes, status, last_error, connected_at)
    values (p_user_id, p_health_user_id, sid, p_scopes, 'active', null, now());
  else
    perform vault.update_secret(sid, p_refresh_token);
    update public.health_connections
       set health_user_id = p_health_user_id,
           scopes         = p_scopes,
           status         = 'active',
           last_error     = null,
           connected_at   = now()
     where user_id = p_user_id;
  end if;
end $$;

-- FUNCTION: try_start_user_sync(uuid)
CREATE FUNCTION public.try_start_user_sync(p_user_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare called_at timestamptz := clock_timestamp();
begin
  insert into public.user_sync_rate_limits (user_id, last_called_at)
  values (p_user_id, called_at)
  on conflict (user_id) do update
     set last_called_at = excluded.last_called_at
   where user_sync_rate_limits.last_called_at <= excluded.last_called_at - interval '60 seconds';
  return found;
end $$;

-- FUNCTION: user_today(uuid)
CREATE FUNCTION public.user_today(p_user uuid) RETURNS date
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select public.local_today((select p.timezone from public.profiles p where p.user_id = p_user));
$$;

-- FUNCTION: validate_profile_timezone()
CREATE FUNCTION public.validate_profile_timezone() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $_$
begin
  new.timezone := case
    when new.timezone is null or char_length(new.timezone) > 64
      or new.timezone !~ '^[A-Za-z0-9_+/-]+$' then 'UTC'
    else coalesce(
      -- Prefer the current spelling even when the catalog also has the alias.
      (select name from pg_timezone_names where name = case new.timezone
        when 'Europe/Kiev' then 'Europe/Kyiv'
        when 'Europe/Uzhgorod' then 'Europe/Kyiv'
        when 'Europe/Zaporozhye' then 'Europe/Kyiv'
        when 'Asia/Calcutta' then 'Asia/Kolkata'
        when 'Asia/Saigon' then 'Asia/Ho_Chi_Minh'
        when 'Asia/Katmandu' then 'Asia/Kathmandu'
        when 'Asia/Rangoon' then 'Asia/Yangon'
        when 'Asia/Dacca' then 'Asia/Dhaka'
        when 'Asia/Thimbu' then 'Asia/Thimphu'
        when 'Asia/Ashkhabad' then 'Asia/Ashgabat'
        when 'Asia/Ujung_Pandang' then 'Asia/Makassar'
        when 'Asia/Chungking' then 'Asia/Shanghai'
        when 'Asia/Chongqing' then 'Asia/Shanghai'
        when 'Asia/Harbin' then 'Asia/Shanghai'
        when 'Asia/Tel_Aviv' then 'Asia/Jerusalem'
        when 'Asia/Istanbul' then 'Europe/Istanbul'
        when 'Asia/Macao' then 'Asia/Macau'
        when 'Asia/Ulan_Bator' then 'Asia/Ulaanbaatar'
        when 'Africa/Asmera' then 'Africa/Asmara'
        when 'America/Godthab' then 'America/Nuuk'
        when 'Pacific/Truk' then 'Pacific/Chuuk'
        when 'Pacific/Ponape' then 'Pacific/Pohnpei'
        when 'Pacific/Enderbury' then 'Pacific/Kanton'
        when 'US/Eastern' then 'America/New_York'
        when 'US/Central' then 'America/Chicago'
        when 'US/Mountain' then 'America/Denver'
        when 'US/Pacific' then 'America/Los_Angeles'
        when 'US/Alaska' then 'America/Anchorage'
        when 'US/Aleutian' then 'America/Adak'
        when 'US/Arizona' then 'America/Phoenix'
        when 'US/Hawaii' then 'Pacific/Honolulu'
      end),
      -- Older catalogs may have only the legacy spelling; keep it when valid.
      (select name from pg_timezone_names where name = new.timezone),
      'UTC')
  end;
  return new;
end $_$;

-- TABLE: challenge_members
CREATE TABLE public.challenge_members (
    challenge_id bigint NOT NULL,
    user_id uuid NOT NULL,
    progress numeric DEFAULT 0 NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL,
    status text DEFAULT 'invited'::text NOT NULL,
    responded_at timestamp with time zone,
    left_on date,
    outcome text,
    seen_result_at timestamp with time zone,
    CONSTRAINT challenge_members_outcome_check CHECK ((outcome = ANY (ARRAY['won'::text, 'draw'::text, 'lost'::text, 'done'::text, 'missed'::text]))),
    CONSTRAINT challenge_members_status_check CHECK ((status = ANY (ARRAY['invited'::text, 'accepted'::text, 'declined'::text, 'left'::text])))
);

-- TABLE: challenges
CREATE TABLE public.challenges (
    id bigint NOT NULL,
    creator_id uuid NOT NULL,
    title text NOT NULL,
    type text NOT NULL,
    metric text NOT NULL,
    target numeric,
    starts_at date NOT NULL,
    ends_at date NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    length text NOT NULL,
    cancelled_at timestamp with time zone,
    finished_at timestamp with time zone,
    CONSTRAINT challenges_check CHECK (((ends_at >= starts_at) AND ((ends_at - starts_at) <= 31))),
    CONSTRAINT challenges_days CHECK ((((ends_at - starts_at) >= 1) AND ((ends_at - starts_at) <= 6))),
    CONSTRAINT challenges_length_allowed CHECK ((length = ANY (ARRAY['2days'::text, 'weekend'::text, 'week'::text]))),
    CONSTRAINT challenges_metric_allowed CHECK ((((type = 'competitive'::text) AND (metric = 'points'::text)) OR ((type = 'coop'::text) AND (metric = 'rings'::text)))),
    CONSTRAINT challenges_title_check CHECK ((char_length(title) <= 60)),
    CONSTRAINT challenges_type_check CHECK ((type = ANY (ARRAY['competitive'::text, 'coop'::text])))
);

-- SEQUENCE: challenges_id_seq
ALTER TABLE public.challenges ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.challenges_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- TABLE: characters
CREATE TABLE public.characters (
    user_id uuid NOT NULL,
    name text DEFAULT 'Ozzie'::text NOT NULL,
    avatar_key text DEFAULT 'default'::text NOT NULL,
    level integer DEFAULT 1 NOT NULL,
    xp integer DEFAULT 0 NOT NULL,
    mood text DEFAULT 'content'::text NOT NULL,
    mood_reason text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT characters_avatar_key_length CHECK ((char_length(avatar_key) <= 32)),
    CONSTRAINT characters_mood_check CHECK ((mood = ANY (ARRAY['energized'::text, 'content'::text, 'sleepy'::text, 'sluggish'::text, 'proud'::text]))),
    CONSTRAINT characters_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 20)))
);

-- TABLE: coach_messages
CREATE TABLE public.coach_messages (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    thread_id uuid NOT NULL,
    role text NOT NULL,
    content text NOT NULL,
    facts_json jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT coach_messages_role_check CHECK ((role = ANY (ARRAY['user'::text, 'assistant'::text])))
);

-- SEQUENCE: coach_messages_id_seq
ALTER TABLE public.coach_messages ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.coach_messages_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- TABLE: consent_events
CREATE TABLE public.consent_events (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    granted boolean NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT consent_events_kind_check CHECK ((kind = ANY (ARRAY['health_data'::text, 'ai_coach'::text, 'friend_sharing'::text])))
);

-- SEQUENCE: consent_events_id_seq
ALTER TABLE public.consent_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.consent_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- TABLE: daily_metrics
CREATE TABLE public.daily_metrics (
    user_id uuid NOT NULL,
    date date NOT NULL,
    sleep_minutes integer,
    sleep_efficiency numeric(5,2),
    deep_min integer,
    rem_min integer,
    light_min integer,
    awake_min integer,
    bedtime timestamp with time zone,
    wake_time timestamp with time zone,
    resting_hr numeric(5,1),
    hrv_ms numeric(6,1),
    spo2_avg numeric(4,1),
    steps integer,
    active_zone_min integer,
    active_min integer,
    total_calories integer,
    exercise_count integer,
    source_updated_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_demo boolean DEFAULT false NOT NULL,
    vo2_max numeric(4,1),
    cardio_fitness_level text,
    sleep_stages jsonb,
    CONSTRAINT daily_metrics_cardio_fitness_level_check CHECK ((char_length(cardio_fitness_level) <= 40)),
    CONSTRAINT daily_metrics_sleep_stages_check CHECK (((sleep_stages IS NULL) OR
CASE
    WHEN (jsonb_typeof(sleep_stages) = 'array'::text) THEN (jsonb_array_length(sleep_stages) <= 400)
    ELSE false
END)),
    CONSTRAINT daily_metrics_vo2_max_check CHECK (((vo2_max > (0)::numeric) AND (vo2_max <= (100)::numeric)))
);

-- TABLE: daily_rings
CREATE TABLE public.daily_rings (
    user_id uuid NOT NULL,
    date date NOT NULL,
    sleep_progress numeric(4,3),
    move_progress numeric(4,3),
    wind_down_progress numeric(4,3),
    sleep_goal_min integer NOT NULL,
    step_goal integer NOT NULL,
    bedtime_target text NOT NULL,
    points integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT daily_rings_bedtime_target_check CHECK ((bedtime_target ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'::text)),
    CONSTRAINT daily_rings_move_progress_check CHECK (((move_progress >= (0)::numeric) AND (move_progress <= (1)::numeric))),
    CONSTRAINT daily_rings_points_check CHECK (((points >= 0) AND (points <= 100))),
    CONSTRAINT daily_rings_sleep_goal_min_check CHECK (((sleep_goal_min >= 0) AND (sleep_goal_min <= 1440))),
    CONSTRAINT daily_rings_sleep_progress_check CHECK (((sleep_progress >= (0)::numeric) AND (sleep_progress <= (1)::numeric))),
    CONSTRAINT daily_rings_step_goal_check CHECK (((step_goal >= 0) AND (step_goal <= 100000))),
    CONSTRAINT daily_rings_wind_down_progress_check CHECK (((wind_down_progress >= (0)::numeric) AND (wind_down_progress <= (1)::numeric)))
);

-- TABLE: fitness_tests
CREATE TABLE public.fitness_tests (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    kind text NOT NULL,
    tested_on date NOT NULL,
    distance_m integer,
    duration_s integer,
    heart_rate integer,
    weight_kg numeric(4,1),
    age smallint,
    sex text NOT NULL,
    vo2_max numeric(4,1) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT fitness_tests_age_check CHECK (((age >= 10) AND (age <= 110))),
    CONSTRAINT fitness_tests_check CHECK (
CASE kind
    WHEN 'run_12min'::text THEN ((distance_m IS NOT NULL) AND (duration_s IS NULL) AND (heart_rate IS NULL) AND (weight_kg IS NULL))
    WHEN 'run_2400m'::text THEN ((duration_s IS NOT NULL) AND (distance_m IS NULL) AND (heart_rate IS NULL) AND (weight_kg IS NULL))
    ELSE ((duration_s IS NOT NULL) AND (heart_rate IS NOT NULL) AND (weight_kg IS NOT NULL) AND (age IS NOT NULL) AND (distance_m IS NULL))
END),
    CONSTRAINT fitness_tests_distance_m_check CHECK (((distance_m >= 500) AND (distance_m <= 6000))),
    CONSTRAINT fitness_tests_duration_s_check CHECK (((duration_s >= 240) AND (duration_s <= 3600))),
    CONSTRAINT fitness_tests_heart_rate_check CHECK (((heart_rate >= 40) AND (heart_rate <= 240))),
    CONSTRAINT fitness_tests_kind_check CHECK ((kind = ANY (ARRAY['run_12min'::text, 'run_2400m'::text, 'walk_1600m'::text]))),
    CONSTRAINT fitness_tests_sex_check CHECK ((sex = ANY (ARRAY['female'::text, 'male'::text]))),
    CONSTRAINT fitness_tests_vo2_max_check CHECK (((vo2_max >= (10)::numeric) AND (vo2_max <= (90)::numeric))),
    CONSTRAINT fitness_tests_weight_kg_check CHECK (((weight_kg >= (25)::numeric) AND (weight_kg <= (300)::numeric)))
);

-- TABLE: friend_invites
CREATE TABLE public.friend_invites (
    code text DEFAULT encode(extensions.gen_random_bytes(16), 'hex'::text) NOT NULL,
    inviter_id uuid NOT NULL,
    expires_at timestamp with time zone DEFAULT (now() + '7 days'::interval) NOT NULL,
    used_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

-- TABLE: friendships
CREATE TABLE public.friendships (
    user_a uuid NOT NULL,
    user_b uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT friendships_check CHECK ((user_a < user_b))
);

-- TABLE: health_connections
CREATE TABLE public.health_connections (
    user_id uuid NOT NULL,
    health_user_id text NOT NULL,
    refresh_token_secret_id uuid NOT NULL,
    scopes text[] DEFAULT '{}'::text[] NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    last_error text,
    connected_at timestamp with time zone DEFAULT now() NOT NULL,
    last_synced_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT health_connections_status_check CHECK ((status = ANY (ARRAY['active'::text, 'revoked'::text, 'error'::text])))
);

-- TABLE: high_fives
CREATE TABLE public.high_fives (
    from_user uuid NOT NULL,
    to_user uuid NOT NULL,
    date date NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT high_fives_check CHECK ((from_user <> to_user))
);

-- TABLE: invite_attempts
CREATE TABLE public.invite_attempts (
    user_id uuid NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

-- TABLE: paired_devices
CREATE TABLE public.paired_devices (
    user_id uuid NOT NULL,
    device_name text NOT NULL,
    device_type text NOT NULL,
    device_version text,
    battery_level integer,
    battery_status text,
    last_sync_time timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT paired_devices_battery_level_check CHECK (((battery_level >= 0) AND (battery_level <= 100))),
    CONSTRAINT paired_devices_battery_status_check CHECK ((battery_status = ANY (ARRAY['High'::text, 'Medium'::text, 'Low'::text, 'Empty'::text]))),
    CONSTRAINT paired_devices_device_name_check CHECK (((char_length(device_name) >= 1) AND (char_length(device_name) <= 200))),
    CONSTRAINT paired_devices_device_type_check CHECK ((char_length(device_type) <= 40)),
    CONSTRAINT paired_devices_device_version_check CHECK ((char_length(device_version) <= 60))
);

-- TABLE: point_events
CREATE TABLE public.point_events (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    date date NOT NULL,
    source text NOT NULL,
    rule_id text NOT NULL,
    rule_version integer NOT NULL,
    points integer NOT NULL,
    meta jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT point_events_source_check CHECK ((source = ANY (ARRAY['sleep'::text, 'activity'::text, 'recovery'::text, 'task'::text, 'streak'::text, 'challenge'::text, 'bonus'::text])))
);

-- SEQUENCE: point_events_id_seq
ALTER TABLE public.point_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.point_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- TABLE: profiles
CREATE TABLE public.profiles (
    user_id uuid NOT NULL,
    display_name text,
    timezone text DEFAULT 'UTC'::text NOT NULL,
    health_consent_at timestamp with time zone,
    coach_consent_at timestamp with time zone,
    sharing_consent_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    birth_year smallint,
    sex text,
    height_cm smallint,
    weight_kg numeric(4,1),
    CONSTRAINT profiles_birth_year_check CHECK (((birth_year >= 1900) AND (birth_year <= 2015))),
    CONSTRAINT profiles_display_name_check CHECK ((char_length(display_name) <= 40)),
    CONSTRAINT profiles_height_cm_check CHECK (((height_cm >= 100) AND (height_cm <= 250))),
    CONSTRAINT profiles_sex_check CHECK ((sex = ANY (ARRAY['female'::text, 'male'::text]))),
    CONSTRAINT profiles_weight_kg_check CHECK (((weight_kg >= (25)::numeric) AND (weight_kg <= (300)::numeric)))
);

-- TABLE: streaks
CREATE TABLE public.streaks (
    user_id uuid NOT NULL,
    kind text NOT NULL,
    current integer DEFAULT 0 NOT NULL,
    best integer DEFAULT 0 NOT NULL,
    last_date date,
    freezes_left integer DEFAULT 1 NOT NULL,
    CONSTRAINT streaks_kind_check CHECK ((kind = ANY (ARRAY['sleep_window'::text, 'step_goal'::text, 'any_goal'::text])))
);

-- TABLE: summary_feedback
CREATE TABLE public.summary_feedback (
    user_id uuid NOT NULL,
    date date NOT NULL,
    matches_official boolean NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT summary_feedback_note_check CHECK ((char_length(note) <= 500))
);

-- SEQUENCE: sync_queue_id_seq
ALTER TABLE public.sync_queue ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.sync_queue_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- TABLE: tasks
CREATE TABLE public.tasks (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    title text NOT NULL,
    metric text NOT NULL,
    comparator text NOT NULL,
    target numeric NOT NULL,
    period text NOT NULL,
    origin text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    due_date date,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tasks_comparator_check CHECK ((comparator = ANY (ARRAY['gte'::text, 'lte'::text]))),
    CONSTRAINT tasks_metric_allowed CHECK ((metric = ANY (ARRAY['sleep_minutes'::text, 'sleep_efficiency'::text, 'deep_min'::text, 'rem_min'::text, 'light_min'::text, 'awake_min'::text, 'bedtime'::text, 'wake_time'::text, 'resting_hr'::text, 'hrv_ms'::text, 'spo2_avg'::text, 'steps'::text, 'active_zone_min'::text, 'active_min'::text, 'total_calories'::text, 'exercise_count'::text]))),
    CONSTRAINT tasks_origin_check CHECK ((origin = ANY (ARRAY['user'::text, 'coach'::text]))),
    CONSTRAINT tasks_period_check CHECK ((period = ANY (ARRAY['daily'::text, 'weekly'::text]))),
    CONSTRAINT tasks_status_check CHECK ((status = ANY (ARRAY['suggested'::text, 'active'::text, 'completed'::text, 'expired'::text, 'cancelled'::text]))),
    CONSTRAINT tasks_title_check CHECK ((char_length(title) <= 80))
);

-- SEQUENCE: tasks_id_seq
ALTER TABLE public.tasks ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.tasks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- TABLE: team_streaks
CREATE TABLE public.team_streaks (
    user_a uuid NOT NULL,
    user_b uuid NOT NULL,
    current integer DEFAULT 0 NOT NULL,
    best integer DEFAULT 0 NOT NULL,
    last_date date,
    CONSTRAINT team_streaks_check CHECK ((user_a < user_b))
);

-- TABLE: user_sync_rate_limits
CREATE TABLE public.user_sync_rate_limits (
    user_id uuid NOT NULL,
    last_called_at timestamp with time zone NOT NULL
);

-- TABLE: weekly_insights
CREATE TABLE public.weekly_insights (
    user_id uuid NOT NULL,
    week_start date NOT NULL,
    summary_md text NOT NULL,
    facts_json jsonb DEFAULT '{}'::jsonb NOT NULL,
    model text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

-- TABLE: workouts
CREATE TABLE public.workouts (
    id uuid NOT NULL,
    user_id uuid NOT NULL,
    type text NOT NULL,
    source text NOT NULL,
    started_at timestamp with time zone NOT NULL,
    ended_at timestamp with time zone NOT NULL,
    steps integer NOT NULL,
    distance_m numeric NOT NULL,
    calories numeric NOT NULL,
    weight_kg numeric,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workouts_calories_check CHECK ((calories >= (0)::numeric)),
    CONSTRAINT workouts_calories_upper_bound CHECK ((calories <= (50000)::numeric)),
    CONSTRAINT workouts_check CHECK (((ended_at > started_at) AND (ended_at <= (started_at + '24:00:00'::interval)))),
    CONSTRAINT workouts_distance_m_check CHECK ((distance_m >= (0)::numeric)),
    CONSTRAINT workouts_distance_m_upper_bound CHECK ((distance_m <= (1000000)::numeric)),
    CONSTRAINT workouts_source_check CHECK ((source = ANY (ARRAY['auto'::text, 'manual'::text]))),
    CONSTRAINT workouts_steps_check CHECK ((steps >= 0)),
    CONSTRAINT workouts_steps_upper_bound CHECK ((steps <= 500000)),
    CONSTRAINT workouts_type_check CHECK ((type = ANY (ARRAY['walk'::text, 'run'::text, 'bike'::text]))),
    CONSTRAINT workouts_weight_kg_check CHECK (((weight_kg >= (20)::numeric) AND (weight_kg <= (400)::numeric)))
);

-- CONSTRAINT: challenge_members challenge_members_pkey
ALTER TABLE ONLY public.challenge_members
    ADD CONSTRAINT challenge_members_pkey PRIMARY KEY (challenge_id, user_id);

-- CONSTRAINT: challenges challenges_pkey
ALTER TABLE ONLY public.challenges
    ADD CONSTRAINT challenges_pkey PRIMARY KEY (id);

-- CONSTRAINT: characters characters_pkey
ALTER TABLE ONLY public.characters
    ADD CONSTRAINT characters_pkey PRIMARY KEY (user_id);

-- CONSTRAINT: coach_messages coach_messages_pkey
ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT coach_messages_pkey PRIMARY KEY (id);

-- CONSTRAINT: consent_events consent_events_pkey
ALTER TABLE ONLY public.consent_events
    ADD CONSTRAINT consent_events_pkey PRIMARY KEY (id);

-- CONSTRAINT: daily_metrics daily_metrics_pkey
ALTER TABLE ONLY public.daily_metrics
    ADD CONSTRAINT daily_metrics_pkey PRIMARY KEY (user_id, date);

-- CONSTRAINT: daily_rings daily_rings_pkey
ALTER TABLE ONLY public.daily_rings
    ADD CONSTRAINT daily_rings_pkey PRIMARY KEY (user_id, date);

-- CONSTRAINT: fitness_tests fitness_tests_pkey
ALTER TABLE ONLY public.fitness_tests
    ADD CONSTRAINT fitness_tests_pkey PRIMARY KEY (id);

-- CONSTRAINT: friend_invites friend_invites_pkey
ALTER TABLE ONLY public.friend_invites
    ADD CONSTRAINT friend_invites_pkey PRIMARY KEY (code);

-- CONSTRAINT: friendships friendships_pkey
ALTER TABLE ONLY public.friendships
    ADD CONSTRAINT friendships_pkey PRIMARY KEY (user_a, user_b);

-- CONSTRAINT: health_connections health_connections_health_user_id_key
ALTER TABLE ONLY public.health_connections
    ADD CONSTRAINT health_connections_health_user_id_key UNIQUE (health_user_id);

-- CONSTRAINT: health_connections health_connections_pkey
ALTER TABLE ONLY public.health_connections
    ADD CONSTRAINT health_connections_pkey PRIMARY KEY (user_id);

-- CONSTRAINT: high_fives high_fives_pkey
ALTER TABLE ONLY public.high_fives
    ADD CONSTRAINT high_fives_pkey PRIMARY KEY (from_user, to_user, date);

-- CONSTRAINT: paired_devices paired_devices_pkey
ALTER TABLE ONLY public.paired_devices
    ADD CONSTRAINT paired_devices_pkey PRIMARY KEY (user_id, device_name);

-- CONSTRAINT: point_events point_events_pkey
ALTER TABLE ONLY public.point_events
    ADD CONSTRAINT point_events_pkey PRIMARY KEY (id);

-- CONSTRAINT: point_events point_events_user_id_date_source_rule_id_key
ALTER TABLE ONLY public.point_events
    ADD CONSTRAINT point_events_user_id_date_source_rule_id_key UNIQUE (user_id, date, source, rule_id);

-- CONSTRAINT: profiles profiles_pkey
ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (user_id);

-- CONSTRAINT: streaks streaks_pkey
ALTER TABLE ONLY public.streaks
    ADD CONSTRAINT streaks_pkey PRIMARY KEY (user_id, kind);

-- CONSTRAINT: summary_feedback summary_feedback_pkey
ALTER TABLE ONLY public.summary_feedback
    ADD CONSTRAINT summary_feedback_pkey PRIMARY KEY (user_id, date);

-- CONSTRAINT: sync_queue sync_queue_pkey
ALTER TABLE ONLY public.sync_queue
    ADD CONSTRAINT sync_queue_pkey PRIMARY KEY (id);

-- CONSTRAINT: tasks tasks_pkey
ALTER TABLE ONLY public.tasks
    ADD CONSTRAINT tasks_pkey PRIMARY KEY (id);

-- CONSTRAINT: team_streaks team_streaks_pkey
ALTER TABLE ONLY public.team_streaks
    ADD CONSTRAINT team_streaks_pkey PRIMARY KEY (user_a, user_b);

-- CONSTRAINT: user_sync_rate_limits user_sync_rate_limits_pkey
ALTER TABLE ONLY public.user_sync_rate_limits
    ADD CONSTRAINT user_sync_rate_limits_pkey PRIMARY KEY (user_id);

-- CONSTRAINT: weekly_insights weekly_insights_pkey
ALTER TABLE ONLY public.weekly_insights
    ADD CONSTRAINT weekly_insights_pkey PRIMARY KEY (user_id, week_start);

-- CONSTRAINT: workouts workouts_pkey
ALTER TABLE ONLY public.workouts
    ADD CONSTRAINT workouts_pkey PRIMARY KEY (id);

-- INDEX: challenge_members_user_id_status_idx
CREATE INDEX challenge_members_user_id_status_idx ON public.challenge_members USING btree (user_id, status);

-- INDEX: coach_messages_user_id_thread_id_created_at_idx
CREATE INDEX coach_messages_user_id_thread_id_created_at_idx ON public.coach_messages USING btree (user_id, thread_id, created_at);

-- INDEX: coach_questions_created_at_idx
CREATE INDEX coach_questions_created_at_idx ON public.coach_messages USING btree (created_at) WHERE (role = 'user'::text);

-- INDEX: consent_events_user_id_at_idx
CREATE INDEX consent_events_user_id_at_idx ON public.consent_events USING btree (user_id, at DESC);

-- INDEX: fitness_tests_user_date
CREATE INDEX fitness_tests_user_date ON public.fitness_tests USING btree (user_id, tested_on DESC);

-- INDEX: high_fives_to_user_created_at_idx
CREATE INDEX high_fives_to_user_created_at_idx ON public.high_fives USING btree (to_user, created_at DESC);

-- INDEX: invite_attempts_user_id_at_idx
CREATE INDEX invite_attempts_user_id_at_idx ON public.invite_attempts USING btree (user_id, at DESC);

-- INDEX: point_events_user_id_date_idx
CREATE INDEX point_events_user_id_date_idx ON public.point_events USING btree (user_id, date);

-- INDEX: sync_queue_claim_idx
CREATE INDEX sync_queue_claim_idx ON public.sync_queue USING btree (run_after) WHERE (status = 'pending'::text);

-- INDEX: sync_queue_pending_uniq
CREATE UNIQUE INDEX sync_queue_pending_uniq ON public.sync_queue USING btree (user_id, data_type, date) WHERE (status = 'pending'::text);

-- INDEX: tasks_user_id_status_idx
CREATE INDEX tasks_user_id_status_idx ON public.tasks USING btree (user_id, status);

-- INDEX: workouts_user_id_started_at_idx
CREATE INDEX workouts_user_id_started_at_idx ON public.workouts USING btree (user_id, started_at DESC);

-- TRIGGER: characters characters_updated_at
CREATE TRIGGER characters_updated_at BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- TRIGGER: consent_events consent_events_apply
CREATE TRIGGER consent_events_apply AFTER INSERT ON public.consent_events FOR EACH ROW EXECUTE FUNCTION public.apply_consent_event();

-- TRIGGER: consent_events consent_events_set_at
CREATE TRIGGER consent_events_set_at BEFORE INSERT ON public.consent_events FOR EACH ROW EXECUTE FUNCTION public.set_consent_event_at();

-- TRIGGER: daily_metrics daily_metrics_updated_at
CREATE TRIGGER daily_metrics_updated_at BEFORE UPDATE ON public.daily_metrics FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- TRIGGER: health_connections health_connections_updated_at
CREATE TRIGGER health_connections_updated_at BEFORE UPDATE ON public.health_connections FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- TRIGGER: profiles profiles_updated_at
CREATE TRIGGER profiles_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- TRIGGER: profiles profiles_validate_timezone
CREATE TRIGGER profiles_validate_timezone BEFORE INSERT OR UPDATE OF timezone ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.validate_profile_timezone();

-- TRIGGER: sync_queue sync_queue_updated_at
CREATE TRIGGER sync_queue_updated_at BEFORE UPDATE ON public.sync_queue FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- FK CONSTRAINT: challenge_members challenge_members_challenge_id_fkey
ALTER TABLE ONLY public.challenge_members
    ADD CONSTRAINT challenge_members_challenge_id_fkey FOREIGN KEY (challenge_id) REFERENCES public.challenges(id) ON DELETE CASCADE;

-- FK CONSTRAINT: challenge_members challenge_members_user_id_fkey
ALTER TABLE ONLY public.challenge_members
    ADD CONSTRAINT challenge_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: challenges challenges_creator_id_fkey
ALTER TABLE ONLY public.challenges
    ADD CONSTRAINT challenges_creator_id_fkey FOREIGN KEY (creator_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: characters characters_user_id_fkey
ALTER TABLE ONLY public.characters
    ADD CONSTRAINT characters_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: coach_messages coach_messages_user_id_fkey
ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT coach_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: consent_events consent_events_user_id_fkey
ALTER TABLE ONLY public.consent_events
    ADD CONSTRAINT consent_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: daily_metrics daily_metrics_user_id_fkey
ALTER TABLE ONLY public.daily_metrics
    ADD CONSTRAINT daily_metrics_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: daily_rings daily_rings_user_id_fkey
ALTER TABLE ONLY public.daily_rings
    ADD CONSTRAINT daily_rings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: fitness_tests fitness_tests_user_id_fkey
ALTER TABLE ONLY public.fitness_tests
    ADD CONSTRAINT fitness_tests_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: friend_invites friend_invites_inviter_id_fkey
ALTER TABLE ONLY public.friend_invites
    ADD CONSTRAINT friend_invites_inviter_id_fkey FOREIGN KEY (inviter_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: friend_invites friend_invites_used_by_fkey
ALTER TABLE ONLY public.friend_invites
    ADD CONSTRAINT friend_invites_used_by_fkey FOREIGN KEY (used_by) REFERENCES auth.users(id) ON DELETE SET NULL;

-- FK CONSTRAINT: friendships friendships_user_a_fkey
ALTER TABLE ONLY public.friendships
    ADD CONSTRAINT friendships_user_a_fkey FOREIGN KEY (user_a) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: friendships friendships_user_b_fkey
ALTER TABLE ONLY public.friendships
    ADD CONSTRAINT friendships_user_b_fkey FOREIGN KEY (user_b) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: health_connections health_connections_user_id_fkey
ALTER TABLE ONLY public.health_connections
    ADD CONSTRAINT health_connections_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: high_fives high_fives_from_user_fkey
ALTER TABLE ONLY public.high_fives
    ADD CONSTRAINT high_fives_from_user_fkey FOREIGN KEY (from_user) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: high_fives high_fives_to_user_fkey
ALTER TABLE ONLY public.high_fives
    ADD CONSTRAINT high_fives_to_user_fkey FOREIGN KEY (to_user) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: invite_attempts invite_attempts_user_id_fkey
ALTER TABLE ONLY public.invite_attempts
    ADD CONSTRAINT invite_attempts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: paired_devices paired_devices_user_id_fkey
ALTER TABLE ONLY public.paired_devices
    ADD CONSTRAINT paired_devices_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: point_events point_events_user_id_fkey
ALTER TABLE ONLY public.point_events
    ADD CONSTRAINT point_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: profiles profiles_user_id_fkey
ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: streaks streaks_user_id_fkey
ALTER TABLE ONLY public.streaks
    ADD CONSTRAINT streaks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: summary_feedback summary_feedback_user_id_fkey
ALTER TABLE ONLY public.summary_feedback
    ADD CONSTRAINT summary_feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: sync_queue sync_queue_user_id_fkey
ALTER TABLE ONLY public.sync_queue
    ADD CONSTRAINT sync_queue_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: tasks tasks_user_id_fkey
ALTER TABLE ONLY public.tasks
    ADD CONSTRAINT tasks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: team_streaks team_streaks_user_a_fkey
ALTER TABLE ONLY public.team_streaks
    ADD CONSTRAINT team_streaks_user_a_fkey FOREIGN KEY (user_a) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: team_streaks team_streaks_user_b_fkey
ALTER TABLE ONLY public.team_streaks
    ADD CONSTRAINT team_streaks_user_b_fkey FOREIGN KEY (user_b) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: user_sync_rate_limits user_sync_rate_limits_user_id_fkey
ALTER TABLE ONLY public.user_sync_rate_limits
    ADD CONSTRAINT user_sync_rate_limits_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: weekly_insights weekly_insights_user_id_fkey
ALTER TABLE ONLY public.weekly_insights
    ADD CONSTRAINT weekly_insights_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- FK CONSTRAINT: workouts workouts_user_id_fkey
ALTER TABLE ONLY public.workouts
    ADD CONSTRAINT workouts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- ROW SECURITY: challenge_members
ALTER TABLE public.challenge_members ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: challenges
ALTER TABLE public.challenges ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: characters
ALTER TABLE public.characters ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: coach_messages
ALTER TABLE public.coach_messages ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: consent_events
ALTER TABLE public.consent_events ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: daily_metrics
ALTER TABLE public.daily_metrics ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: daily_rings
ALTER TABLE public.daily_rings ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: fitness_tests
ALTER TABLE public.fitness_tests ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: friend_invites
ALTER TABLE public.friend_invites ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: friendships
ALTER TABLE public.friendships ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: health_connections
ALTER TABLE public.health_connections ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: high_fives
ALTER TABLE public.high_fives ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: invite_attempts
ALTER TABLE public.invite_attempts ENABLE ROW LEVEL SECURITY;

-- POLICY: challenge_members member_select
CREATE POLICY member_select ON public.challenge_members FOR SELECT TO authenticated USING (public.is_challenge_member(challenge_id));

-- POLICY: challenges member_select
CREATE POLICY member_select ON public.challenges FOR SELECT TO authenticated USING (((creator_id = ( SELECT auth.uid() AS uid)) OR public.is_challenge_member(id)));

-- POLICY: fitness_tests own_delete
CREATE POLICY own_delete ON public.fitness_tests FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: tasks own_delete
CREATE POLICY own_delete ON public.tasks FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: workouts own_delete
CREATE POLICY own_delete ON public.workouts FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: consent_events own_insert
CREATE POLICY own_insert ON public.consent_events FOR INSERT TO authenticated WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: fitness_tests own_insert
CREATE POLICY own_insert ON public.fitness_tests FOR INSERT TO authenticated WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: tasks own_insert
CREATE POLICY own_insert ON public.tasks FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (origin = 'user'::text) AND (status = 'active'::text)));

-- POLICY: workouts own_insert
CREATE POLICY own_insert ON public.workouts FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM public.profiles
  WHERE ((profiles.user_id = ( SELECT auth.uid() AS uid)) AND (profiles.health_consent_at IS NOT NULL))))));

-- POLICY: characters own_select
CREATE POLICY own_select ON public.characters FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: coach_messages own_select
CREATE POLICY own_select ON public.coach_messages FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: consent_events own_select
CREATE POLICY own_select ON public.consent_events FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: daily_metrics own_select
CREATE POLICY own_select ON public.daily_metrics FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: daily_rings own_select
CREATE POLICY own_select ON public.daily_rings FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: fitness_tests own_select
CREATE POLICY own_select ON public.fitness_tests FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: friend_invites own_select
CREATE POLICY own_select ON public.friend_invites FOR SELECT TO authenticated USING ((inviter_id = ( SELECT auth.uid() AS uid)));

-- POLICY: health_connections own_select
CREATE POLICY own_select ON public.health_connections FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: paired_devices own_select
CREATE POLICY own_select ON public.paired_devices FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: point_events own_select
CREATE POLICY own_select ON public.point_events FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: profiles own_select
CREATE POLICY own_select ON public.profiles FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: streaks own_select
CREATE POLICY own_select ON public.streaks FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: summary_feedback own_select
CREATE POLICY own_select ON public.summary_feedback FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: tasks own_select
CREATE POLICY own_select ON public.tasks FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: weekly_insights own_select
CREATE POLICY own_select ON public.weekly_insights FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: workouts own_select
CREATE POLICY own_select ON public.workouts FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: profiles own_update
CREATE POLICY own_update ON public.profiles FOR UPDATE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: summary_feedback own_update
CREATE POLICY own_update ON public.summary_feedback FOR UPDATE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: summary_feedback own_upsert
CREATE POLICY own_upsert ON public.summary_feedback FOR INSERT TO authenticated WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

-- POLICY: friendships pair_select
CREATE POLICY pair_select ON public.friendships FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = user_a) OR (( SELECT auth.uid() AS uid) = user_b)));

-- POLICY: high_fives pair_select
CREATE POLICY pair_select ON public.high_fives FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = from_user) OR (( SELECT auth.uid() AS uid) = to_user)));

-- POLICY: team_streaks pair_select
CREATE POLICY pair_select ON public.team_streaks FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = user_a) OR (( SELECT auth.uid() AS uid) = user_b)));

-- ROW SECURITY: paired_devices
ALTER TABLE public.paired_devices ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: point_events
ALTER TABLE public.point_events ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: profiles
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: streaks
ALTER TABLE public.streaks ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: summary_feedback
ALTER TABLE public.summary_feedback ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: sync_queue
ALTER TABLE public.sync_queue ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: tasks
ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: team_streaks
ALTER TABLE public.team_streaks ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: user_sync_rate_limits
ALTER TABLE public.user_sync_rate_limits ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: weekly_insights
ALTER TABLE public.weekly_insights ENABLE ROW LEVEL SECURITY;

-- ROW SECURITY: workouts
ALTER TABLE public.workouts ENABLE ROW LEVEL SECURITY;

-- TRIGGER: new accounts (on auth.users)
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION handle_new_user();

-- ---------------------------------------------------------------------------
-- Privileges
-- Start from nothing, so the result does not depend on the project's default
-- privileges, then grant exactly what each role needs. RLS still applies.
-- ---------------------------------------------------------------------------
revoke all on all tables in schema public from public, anon, authenticated, service_role;
revoke all on all sequences in schema public from public, anon, authenticated, service_role;
revoke all on all functions in schema public from public, anon, authenticated, service_role;

GRANT ALL ON FUNCTION public.accept_friend_invite(invite_code text) TO service_role;
GRANT ALL ON FUNCTION public.accept_friend_invite(invite_code text) TO authenticated;
GRANT ALL ON FUNCTION public.accept_suggested_task(task_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.accept_suggested_task(task_id bigint) TO service_role;
GRANT ALL ON FUNCTION public.active_challenge_count(p_user uuid) TO service_role;
GRANT ALL ON FUNCTION public.apply_consent_event() TO authenticated;
GRANT ALL ON FUNCTION public.apply_consent_event() TO service_role;
GRANT ALL ON FUNCTION public.apply_game_state(p_user_id uuid, p_from date, p_rings jsonb, p_events jsonb, p_streaks jsonb, p_mood text, p_mood_reason text) TO service_role;
GRANT ALL ON FUNCTION public.are_friends(a uuid, b uuid) TO service_role;
GRANT ALL ON FUNCTION public.challenge_scores(p_challenge bigint) TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.sync_queue TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.sync_queue TO authenticated;
GRANT ALL ON TABLE public.sync_queue TO service_role;
GRANT ALL ON FUNCTION public.claim_sync_jobs(batch_size integer) TO service_role;
GRANT ALL ON FUNCTION public.claim_sync_jobs(batch_size integer, p_user_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.coach_messages_today(p_user_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.create_challenge(p_kind text, p_length text, p_friends uuid[]) TO service_role;
GRANT ALL ON FUNCTION public.create_challenge(p_kind text, p_length text, p_friends uuid[]) TO authenticated;
GRANT ALL ON FUNCTION public.create_friend_invite() TO service_role;
GRANT ALL ON FUNCTION public.create_friend_invite() TO authenticated;
GRANT ALL ON FUNCTION public.delete_user_health_data(p_user_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.enqueue_backfill(p_user_id uuid, p_days integer) TO service_role;
GRANT ALL ON FUNCTION public.enqueue_recent_sync(p_days integer) TO service_role;
GRANT ALL ON FUNCTION public.enqueue_webhook_job(p_health_user_id text, p_data_type text, p_dates date[]) TO service_role;
GRANT ALL ON FUNCTION public.game_level(p_xp integer) TO anon;
GRANT ALL ON FUNCTION public.game_level(p_xp integer) TO authenticated;
GRANT ALL ON FUNCTION public.game_level(p_xp integer) TO service_role;
GRANT ALL ON FUNCTION public.get_challenges() TO service_role;
GRANT ALL ON FUNCTION public.get_challenges() TO authenticated;
GRANT ALL ON FUNCTION public.get_friend_board() TO service_role;
GRANT ALL ON FUNCTION public.get_friend_board() TO authenticated;
GRANT ALL ON FUNCTION public.get_health_refresh_token(p_user_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.handle_new_user() TO service_role;
GRANT ALL ON FUNCTION public.health_data_types() TO service_role;
GRANT ALL ON FUNCTION public.is_challenge_member(cid bigint) TO authenticated;
GRANT ALL ON FUNCTION public.is_challenge_member(cid bigint) TO service_role;
GRANT ALL ON FUNCTION public.leave_challenge(p_challenge bigint) TO service_role;
GRANT ALL ON FUNCTION public.leave_challenge(p_challenge bigint) TO authenticated;
GRANT ALL ON FUNCTION public.local_today(p_timezone text) TO service_role;
GRANT ALL ON FUNCTION public.mark_challenge_seen(p_challenge bigint) TO service_role;
GRANT ALL ON FUNCTION public.mark_challenge_seen(p_challenge bigint) TO authenticated;
GRANT ALL ON FUNCTION public.new_invite_code() TO service_role;
GRANT ALL ON FUNCTION public.remove_friend(friend_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.remove_friend(friend_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.request_sync(days_back integer) TO authenticated;
GRANT ALL ON FUNCTION public.request_sync(days_back integer) TO service_role;
GRANT ALL ON FUNCTION public.reserve_coach_question(p_user_id uuid, p_thread_id uuid, p_question text, p_limit integer, p_global_limit integer) TO service_role;
GRANT ALL ON FUNCTION public.respond_to_challenge(p_challenge bigint, p_accept boolean) TO service_role;
GRANT ALL ON FUNCTION public.respond_to_challenge(p_challenge bigint, p_accept boolean) TO authenticated;
GRANT ALL ON FUNCTION public.run_scheduled_sync() TO service_role;
GRANT ALL ON FUNCTION public.seed_demo_metrics(p_user_id uuid, p_days integer) TO service_role;
GRANT ALL ON FUNCTION public.send_high_five(friend_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.send_high_five(friend_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.set_character(new_name text, new_avatar_key text) TO authenticated;
GRANT ALL ON FUNCTION public.set_character(new_name text, new_avatar_key text) TO service_role;
GRANT ALL ON FUNCTION public.set_consent_event_at() TO service_role;
GRANT ALL ON FUNCTION public.set_updated_at() TO authenticated;
GRANT ALL ON FUNCTION public.set_updated_at() TO service_role;
GRANT ALL ON FUNCTION public.settle_challenges(p_user uuid) TO service_role;
GRANT ALL ON FUNCTION public.store_health_connection(p_user_id uuid, p_health_user_id text, p_refresh_token text, p_scopes text[]) TO service_role;
GRANT ALL ON FUNCTION public.try_start_user_sync(p_user_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.user_today(p_user uuid) TO service_role;
GRANT ALL ON FUNCTION public.validate_profile_timezone() TO service_role;
GRANT ALL ON TABLE public.challenge_members TO service_role;
GRANT ALL ON TABLE public.challenges TO service_role;
GRANT ALL ON SEQUENCE public.challenges_id_seq TO anon;
GRANT ALL ON SEQUENCE public.challenges_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.challenges_id_seq TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.characters TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.characters TO authenticated;
GRANT ALL ON TABLE public.characters TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.coach_messages TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.coach_messages TO authenticated;
GRANT ALL ON TABLE public.coach_messages TO service_role;
GRANT ALL ON SEQUENCE public.coach_messages_id_seq TO anon;
GRANT ALL ON SEQUENCE public.coach_messages_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.coach_messages_id_seq TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.consent_events TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.consent_events TO authenticated;
GRANT ALL ON TABLE public.consent_events TO service_role;
GRANT ALL ON SEQUENCE public.consent_events_id_seq TO anon;
GRANT ALL ON SEQUENCE public.consent_events_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.consent_events_id_seq TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.daily_metrics TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.daily_metrics TO authenticated;
GRANT ALL ON TABLE public.daily_metrics TO service_role;
GRANT ALL ON TABLE public.daily_rings TO service_role;
GRANT SELECT ON TABLE public.daily_rings TO authenticated;
GRANT ALL ON TABLE public.fitness_tests TO service_role;
GRANT SELECT,INSERT,DELETE ON TABLE public.fitness_tests TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.friend_invites TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.friend_invites TO authenticated;
GRANT ALL ON TABLE public.friend_invites TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.friendships TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.friendships TO authenticated;
GRANT ALL ON TABLE public.friendships TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.health_connections TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.health_connections TO authenticated;
GRANT ALL ON TABLE public.health_connections TO service_role;
GRANT ALL ON TABLE public.high_fives TO service_role;
GRANT SELECT ON TABLE public.high_fives TO authenticated;
GRANT ALL ON TABLE public.invite_attempts TO service_role;
GRANT ALL ON TABLE public.paired_devices TO service_role;
GRANT SELECT ON TABLE public.paired_devices TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.point_events TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.point_events TO authenticated;
GRANT ALL ON TABLE public.point_events TO service_role;
GRANT ALL ON SEQUENCE public.point_events_id_seq TO anon;
GRANT ALL ON SEQUENCE public.point_events_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.point_events_id_seq TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.profiles TO anon;
GRANT SELECT,INSERT,DELETE ON TABLE public.profiles TO authenticated;
GRANT ALL ON TABLE public.profiles TO service_role;
GRANT UPDATE(display_name) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(timezone) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(birth_year) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(sex) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(height_cm) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(weight_kg) ON TABLE public.profiles TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.streaks TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.streaks TO authenticated;
GRANT ALL ON TABLE public.streaks TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.summary_feedback TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.summary_feedback TO authenticated;
GRANT ALL ON TABLE public.summary_feedback TO service_role;
GRANT ALL ON SEQUENCE public.sync_queue_id_seq TO anon;
GRANT ALL ON SEQUENCE public.sync_queue_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.sync_queue_id_seq TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.tasks TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.tasks TO authenticated;
GRANT ALL ON TABLE public.tasks TO service_role;
GRANT ALL ON SEQUENCE public.tasks_id_seq TO anon;
GRANT ALL ON SEQUENCE public.tasks_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.tasks_id_seq TO service_role;
GRANT ALL ON TABLE public.team_streaks TO service_role;
GRANT ALL ON TABLE public.user_sync_rate_limits TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.weekly_insights TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.weekly_insights TO authenticated;
GRANT ALL ON TABLE public.weekly_insights TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.workouts TO anon;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.workouts TO authenticated;
GRANT ALL ON TABLE public.workouts TO service_role;
GRANT ALL ON FUNCTION public.game_level(p_xp integer) TO PUBLIC;

-- Clients never need these table privileges; RLS does not protect TRUNCATE.
alter default privileges in schema public
  revoke truncate, references, trigger on tables from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Scheduled sync. Needs the Vault entries project_url and sync_cron_secret
-- (docs/SETUP.md); without them it only queues jobs.
-- ---------------------------------------------------------------------------
select cron.schedule('scheduled-sync', '*/15 * * * *', 'select public.run_scheduled_sync()');

reset check_function_bodies;
