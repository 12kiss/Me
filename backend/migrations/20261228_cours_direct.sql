-- Cours en direct (LiveKit) : séances, présence écrite par le serveur, main levée.
begin;
create table public.school_live_sessions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  course_id uuid not null,
  host_id uuid not null references auth.users(id),
  title text not null check (char_length(title) between 1 and 180),
  starts_at timestamptz not null default now(),
  started_at timestamptz,
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete cascade,
  check (ended_at is null or ended_at >= created_at)
);
create index on public.school_live_sessions(school_id, course_id, starts_at desc);
create index on public.school_live_sessions(host_id);
create unique index on public.school_live_sessions(course_id) where started_at is not null and ended_at is null;
create table public.school_live_attendance (
  session_id uuid not null references public.school_live_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  seconds integer not null default 0,
  hand_at timestamptz,
  talking boolean not null default false,
  removed boolean not null default false,
  primary key (session_id, user_id)
);
create index on public.school_live_attendance(user_id);
insert into public.school_permissions(code, label) values ('live.host', 'Donner un cours en direct');
insert into public.school_role_permissions(role, permission, scope) values ('teacher', 'live.host', 'class');

create function private.live_hosts(p_session uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_live_sessions l join public.school_courses c on c.id = l.course_id
    where l.id = p_session and private.school_can(l.school_id, 'live.host', c.class_id, c.subject_id))
$$;
create function private.live_joins(p_session uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_live_sessions l where l.id = p_session and private.course_joined(l.school_id, l.course_id))
$$;
create function private.live_school(p_session uuid) returns uuid language sql stable security definer set search_path = '' as $$
  select school_id from public.school_live_sessions where id = p_session
$$;
revoke all on function private.live_hosts(uuid), private.live_joins(uuid), private.live_school(uuid) from public, anon;
grant execute on function private.live_hosts(uuid), private.live_joins(uuid), private.live_school(uuid) to authenticated;
alter table public.school_live_sessions enable row level security;
alter table public.school_live_attendance enable row level security;
revoke all on public.school_live_sessions, public.school_live_attendance from public, anon, authenticated;
grant all on public.school_live_sessions, public.school_live_attendance to service_role;
grant select on public.school_live_sessions, public.school_live_attendance to authenticated;
create policy live_read on public.school_live_sessions for select to authenticated using (private.course_sees(school_id, course_id));
create policy live_attendance_read on public.school_live_attendance for select to authenticated using (
  user_id = (select auth.uid()) or private.live_hosts(session_id) or private.parent_of(private.live_school(session_id), user_id));

-- Un direct oublié se ferme : dix minutes sans professeur, ou trois heures en tout.
create function private.live_close_old(p_session uuid) returns void language sql security definer set search_path = '' as $$
  update public.school_live_sessions l set ended_at = now() where l.id = p_session and l.started_at is not null and l.ended_at is null
    and (l.started_at < now() - interval '3 hours' or greatest(l.started_at,
      coalesce((select last_seen_at from public.school_live_attendance a where a.session_id = l.id and a.user_id = l.host_id), l.started_at)) < now() - interval '10 minutes')
$$;
revoke all on function private.live_close_old(uuid) from public, anon, authenticated;

create function public.colombe_live_open(p_course uuid, p_title text, p_starts timestamptz default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.school_courses; r uuid;
begin
  select * into c from public.school_courses where id = p_course for update;
  if c.id is null or not c.published or not private.school_can(c.school_id, 'live.host', c.class_id, c.subject_id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_starts is not null and (p_starts < now() or p_starts > now() + interval '1 year') then raise exception 'live_date'; end if;
  if (select count(*) from public.school_live_sessions where course_id = c.id and created_at > now() - interval '1 day') >= 20 then raise exception 'live_too_many'; end if;
  insert into public.school_live_sessions(school_id, course_id, host_id, title, starts_at)
    values (c.school_id, c.id, auth.uid(), btrim(p_title), coalesce(p_starts, now())) returning id into r;
  if p_starts is null then perform public.colombe_live_start(r); end if;
  return r;
end $$;
create function public.colombe_live_start(p_session uuid) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions; old uuid;
begin
  select * into l from public.school_live_sessions where id = p_session for update;
  if l.id is null or not private.live_hosts(l.id) or not private.live_joins(l.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if l.ended_at is not null then raise exception 'live_ended'; end if;
  if l.started_at is not null then return; end if;
  for old in select id from public.school_live_sessions where course_id = l.course_id and started_at is not null and ended_at is null loop perform private.live_close_old(old); end loop;
  if exists (select 1 from public.school_live_sessions where course_id = l.course_id and started_at is not null and ended_at is null) then raise exception 'live_running'; end if;
  update public.school_live_sessions set started_at = now(), host_id = auth.uid() where id = l.id;
  insert into private.colombe_school_audit(actor_id, school_id, action, object_id) values (auth.uid(), l.school_id, 'live.started', l.id::text);
  perform private.notify(e.user_id, 'courses', 'Cours en direct', concat_ws(' · ', c.title, l.title), jsonb_build_object('page', 'school', 'school', l.school_id))
    from public.school_courses c join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id
    where c.id = l.course_id and e.user_id <> auth.uid();
end $$;
-- Entrer : le serveur COLOMBE demande ici, au nom de la personne, avant de signer son billet.
create function public.colombe_live_join(p_session uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions; host boolean;
begin
  perform private.live_close_old(p_session);
  select * into l from public.school_live_sessions where id = p_session for update;
  if l.id is null or not private.live_joins(l.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if l.ended_at is not null then raise exception 'live_ended'; end if;
  if l.started_at is null then raise exception 'live_not_started'; end if;
  host := l.host_id = auth.uid();
  if exists (select 1 from public.school_live_attendance where session_id = l.id and user_id = auth.uid() and removed) then raise exception 'live_removed'; end if;
  -- L'offre gratuite s'arrête à 100 personnes : on garde une marge.
  if not host and (select count(*) from public.school_live_attendance where session_id = l.id and user_id <> auth.uid() and last_seen_at > now() - interval '75 seconds') >= 90 then
    raise exception 'live_full'; end if;
  insert into public.school_live_attendance(session_id, user_id) values (l.id, auth.uid())
    on conflict (session_id, user_id) do update set last_seen_at = now(), hand_at = null, talking = false;
  return jsonb_build_object('room', l.id, 'host', host, 'name', coalesce(
    (select registry_name from public.school_memberships where school_id = l.school_id and user_id = auth.uid()),
    (select display_name from public.profiles where id = auth.uid()), ''));
end $$;
create function public.colombe_live_beat(p_session uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare a public.school_live_attendance; l public.school_live_sessions;
begin
  update public.school_live_attendance set seconds = seconds + least(60, extract(epoch from now() - last_seen_at))::integer, last_seen_at = now()
    where session_id = p_session and user_id = auth.uid() and not removed
      and exists (select 1 from public.school_live_sessions s where s.id = p_session and s.ended_at is null) returning * into a;
  perform private.live_close_old(p_session);
  select * into l from public.school_live_sessions where id = p_session;
  return jsonb_build_object('open', a.user_id is not null and l.ended_at is null, 'hand', a.hand_at is not null, 'talking', coalesce(a.talking, false),
    'here', (select count(*) from public.school_live_attendance x where a.user_id is not null and x.session_id = p_session and not x.removed and x.last_seen_at > now() - interval '75 seconds'));
end $$;
create function public.colombe_live_hand(p_session uuid, p_up boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.school_live_attendance set hand_at = case when p_up then coalesce(hand_at, now()) end where session_id = p_session and user_id = auth.uid() and not removed;
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
end $$;
-- Donner ou reprendre le micro, ou faire sortir quelqu'un : le professeur du direct seulement.
create function public.colombe_live_manage(p_session uuid, p_user uuid, p_act text) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions;
begin
  select * into l from public.school_live_sessions where id = p_session;
  if l.id is null or l.host_id <> auth.uid() or not private.live_hosts(l.id) or p_user = l.host_id then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_act not in ('talk', 'mute', 'remove') then raise exception 'live_act'; end if;
  update public.school_live_attendance set talking = p_act = 'talk', hand_at = null, removed = p_act = 'remove' where session_id = p_session and user_id = p_user;
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
end $$;
create function public.colombe_live_end(p_session uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.live_hosts(p_session) then raise exception 'Forbidden' using errcode = '42501'; end if;
  update public.school_live_sessions set ended_at = now() where id = p_session and ended_at is null;
end $$;
create function public.colombe_live_people(p_session uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare l public.school_live_sessions;
begin
  select * into l from public.school_live_sessions where id = p_session;
  if l.id is null or not private.live_hosts(l.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', x.user_id, 'name', coalesce(m.registry_name, f.display_name, ''), 'minutes', round(coalesce(a.seconds, 0) / 60.0),
      'hand', a.hand_at is not null, 'talking', coalesce(a.talking, false), 'removed', coalesce(a.removed, false), 'came', a.user_id is not null,
      'here', l.ended_at is null and coalesce(not a.removed and a.last_seen_at > now() - interval '75 seconds', false))
      order by a.hand_at nulls last, coalesce(m.registry_name, f.display_name)), '[]'::jsonb)
    from (select e.user_id from public.school_courses c join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id where c.id = l.course_id
      union select user_id from public.school_live_attendance where session_id = l.id and user_id <> l.host_id) x
    left join public.school_live_attendance a on a.session_id = l.id and a.user_id = x.user_id
    left join public.school_memberships m on m.school_id = l.school_id and m.user_id = x.user_id left join public.profiles f on f.id = x.user_id);
end $$;
-- Les réglages LiveKit restent dans le coffre : seul le serveur COLOMBE les lit.
create or replace function public.colombe_live_keys() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  return jsonb_build_object(
    'url', (select btrim(decrypted_secret) from vault.decrypted_secrets where name = 'LIVEKIT_URL'),
    'key', (select btrim(decrypted_secret) from vault.decrypted_secrets where name = 'LIVEKIT_API_KEY'),
    'secret', (select btrim(decrypted_secret) from vault.decrypted_secrets where name in ('LIVEKIT_API_SECRET', 'LEVEKIT_API_SECRET') order by name desc limit 1));
end $$;
revoke all on function public.colombe_live_keys() from public, anon, authenticated;
grant execute on function public.colombe_live_keys() to service_role;
revoke all on function public.colombe_live_open(uuid, text, timestamptz), public.colombe_live_start(uuid), public.colombe_live_join(uuid), public.colombe_live_beat(uuid),
  public.colombe_live_hand(uuid, boolean), public.colombe_live_manage(uuid, uuid, text), public.colombe_live_end(uuid), public.colombe_live_people(uuid) from public, anon;
grant execute on function public.colombe_live_open(uuid, text, timestamptz), public.colombe_live_start(uuid), public.colombe_live_join(uuid), public.colombe_live_beat(uuid),
  public.colombe_live_hand(uuid, boolean), public.colombe_live_manage(uuid, uuid, text), public.colombe_live_end(uuid), public.colombe_live_people(uuid) to authenticated;
do $do$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.school_live_sessions;
  end if;
end $do$;
commit;
