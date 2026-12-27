-- COLOMBE : les communautés. Plusieurs groupes sous un même toit, des annonces que tous
-- reçoivent, des événements avec réponses, une arrivée par code et des rôles.
--
-- Protection : être dans la même communauté ne donne ni contact, ni profil, ni liste des
-- membres. Un élève n'entre que dans une communauté de sa propre école.

create table public.communities (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 60),
  about text not null default '' check (char_length(about) <= 500),
  rules text not null default '' check (char_length(rules) <= 1000),
  emoji text not null default '🕊️' check (char_length(emoji) between 1 and 12 and octet_length(emoji) <= 48 and emoji !~ '[[:alnum:]<>&"'']'),
  color smallint not null default 0 check (color between 0 and 5),
  -- Une communauté d'école : seule la direction ou un enseignant la crée, les élèves peuvent y entrer.
  school_id uuid references public.schools(id) on delete cascade,
  approval boolean not null default true,
  announce_id uuid not null unique references public.conversations(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create table public.community_members (
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member')),
  joined_at timestamptz not null default now(),
  primary key (community_id, user_id)
);
create index community_members_user_idx on public.community_members (user_id);
create table public.community_groups (
  conversation_id uuid primary key references public.conversations(id) on delete cascade,
  community_id uuid not null references public.communities(id) on delete cascade,
  -- Ouvert : chaque membre peut y entrer seul. Fermé : un responsable du groupe l'ajoute.
  open boolean not null default true,
  added_at timestamptz not null default now()
);
create index community_groups_community_idx on public.community_groups (community_id);
create table public.community_events (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 2 and 80),
  place text not null default '' check (char_length(place) <= 120),
  details text not null default '' check (char_length(details) <= 500),
  starts_at timestamptz not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index community_events_community_idx on public.community_events (community_id, starts_at);
create table public.community_event_answers (
  event_id uuid not null references public.community_events(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  answer text not null check (answer in ('yes','maybe','no')),
  primary key (event_id, user_id)
);
create index community_event_answers_user_idx on public.community_event_answers (user_id);
-- Le code et les demandes ne se lisent que par les fonctions ci-dessous.
create table private.community_codes (community_id uuid primary key references public.communities(id) on delete cascade, code text not null unique);
create table private.community_requests (
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  asked_at timestamptz not null default now(), refused_at timestamptz,
  primary key (community_id, user_id)
);
create index community_requests_user_idx on private.community_requests (user_id);
create table private.community_tries (user_id uuid not null references auth.users(id) on delete cascade, at timestamptz not null default now());
create index community_tries_user_idx on private.community_tries (user_id, at);

alter table public.communities enable row level security;
alter table public.community_members enable row level security;
alter table public.community_groups enable row level security;
alter table public.community_events enable row level security;
alter table public.community_event_answers enable row level security;
alter table private.community_codes enable row level security;
alter table private.community_requests enable row level security;
alter table private.community_tries enable row level security;
-- Tout passe par les fonctions : aucune table ne s'ouvre directement.
revoke all on public.communities, public.community_members, public.community_groups, public.community_events, public.community_event_answers from public, anon, authenticated;
revoke all on private.community_codes, private.community_requests, private.community_tries from public, anon, authenticated;

create function private.community_role(p_community uuid, p_user uuid) returns text
language sql stable security definer set search_path = '' as $$
  select role from public.community_members where community_id = p_community and user_id = p_user
$$;
create function private.is_announce(p_conversation uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.communities where announce_id = p_conversation)
$$;

-- Le salon des annonces suit les règles du groupe officiel : pas de liste de membres, pas de
-- contact entre inconnus, et seuls les responsables publient.
create or replace function private.is_official_group(p_conversation uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversations where id = p_conversation and kind = 'group' and title = 'Groupe COLOMBE')
    or private.is_announce(p_conversation)
$$;
create function private.can_announce(p_conversation uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case when private.is_announce(p_conversation)
    then exists (select 1 from public.communities c join public.community_members m on m.community_id = c.id
      where c.announce_id = p_conversation and m.user_id = p_user and m.role in ('owner','admin'))
    else private.is_direction(p_user) end
$$;
create or replace function private.guard_official_group() returns trigger
language plpgsql security definer set search_path = '' as $$
declare auteur uuid := coalesce((select auth.uid()), case when tg_table_name = 'messages' then (to_jsonb(new) ->> 'sender_id')::uuid end);
begin
  if private.is_official_group(new.conversation_id) and auteur is not null and not private.can_announce(new.conversation_id, auteur) then
    raise exception 'announcements_only' using errcode = '42501';
  end if;
  return new;
end $$;
create or replace function public.colombe_can_post(p_conversation uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_conversation_member(p_conversation)
    and (not private.is_official_group(p_conversation) or private.can_announce(p_conversation, (select auth.uid())))
$$;

-- Personne n'est « responsable » du salon des annonces : on y entre et on en sort par la communauté.
create function private.guard_announce_member() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.role <> 'member' and private.is_announce(new.conversation_id) then new.role := 'member'; end if;
  return new;
end $$;
create trigger guard_announce_member before insert or update on public.conversation_members for each row execute function private.guard_announce_member();
create function private.left_announce() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.community_members m using public.communities c
    where c.announce_id = old.conversation_id and m.community_id = c.id and m.user_id = old.user_id;
  return null;
end $$;
create trigger left_announce after delete on public.conversation_members for each row execute function private.left_announce();

-- Une communauté garde toujours un propriétaire. Vide, elle disparaît ; ses groupes restent.
create function private.after_community_member() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.communities; suivant uuid;
begin
  select * into c from public.communities where id = old.community_id;
  if not found then return null; end if;
  delete from public.conversation_members where conversation_id = c.announce_id and user_id = old.user_id;
  if not exists (select 1 from public.community_members where community_id = c.id and role = 'owner') then
    select user_id into suivant from public.community_members where community_id = c.id
      order by case role when 'admin' then 0 else 1 end, private.is_pupil(user_id), joined_at, user_id limit 1;
    if suivant is null then
      delete from public.conversations where id = c.announce_id;
    else
      update public.community_members set role = 'owner' where community_id = c.id and user_id = suivant;
    end if;
  end if;
  return null;
end $$;
create trigger after_community_member after delete on public.community_members for each row execute function private.after_community_member();

-- Qui peut entrer : un élève seulement dans une communauté de son école.
create function private.may_join_community(p_community uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.account_active(p_user) and (not private.is_pupil(p_user)
    or exists (select 1 from public.communities c join public.school_memberships s on s.school_id = c.school_id
      where c.id = p_community and s.user_id = p_user))
$$;
create function private.enter_community(p_community uuid, p_user uuid, p_role text default 'member') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('communaute:' || p_community, 0));
  if (select count(*) from public.community_members where community_id = p_community) >= 1000 then
    raise exception 'community_full' using errcode = '22023';
  end if;
  insert into public.community_members (community_id, user_id, role) values (p_community, p_user, p_role) on conflict do nothing;
  insert into public.conversation_members (conversation_id, user_id)
    select announce_id, p_user from public.communities where id = p_community on conflict do nothing;
  delete from private.community_requests where community_id = p_community and user_id = p_user;
end $$;
create function private.new_community_code(p_community uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare t text; lettres text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
begin
  loop
    -- Un hasard sûr : deux identifiants aléatoires, un octet par lettre.
    select string_agg(substr(lettres, 1 + get_byte(decode(replace(gen_random_uuid()::text, '-', ''), 'hex'), i) % 31, 1), '' order by i)
      into t from unnest(array[0,1,2,3,4,5,7,9,10,11]) i;
    begin
      insert into private.community_codes values (p_community, t) on conflict (community_id) do update set code = excluded.code;
      return t;
    exception when unique_violation then null;
    end;
  end loop;
end $$;
create function private.require_community_admin(p_community uuid, p_owner boolean default false) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); r text := private.community_role(p_community, v);
begin
  if r is null or r = 'member' or (p_owner and r <> 'owner') or not private.account_active(v) then
    raise exception 'community_forbidden' using errcode = '42501';
  end if;
  return v;
end $$;

create function public.colombe_community_create(p_name text, p_about text, p_emoji text, p_color integer, p_school uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := private.clean_group_title(p_name); a uuid; c uuid;
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if private.is_pupil(v) then raise exception 'community_pupil' using errcode = '42501'; end if;
  if p_school is not null and not exists (select 1 from public.school_memberships where school_id = p_school and user_id = v and role in ('admin','teacher')) then
    raise exception 'community_forbidden' using errcode = '42501';
  end if;
  if (select count(*) from public.communities where created_by = v) >= 10 then raise exception 'too_many_communities' using errcode = 'P0001'; end if;
  insert into public.conversations (kind, title, created_by) values ('group', t, v) returning id into a;
  insert into public.communities (name, about, emoji, color, school_id, announce_id, created_by)
    values (t, btrim(coalesce(p_about, '')), coalesce(nullif(btrim(p_emoji), ''), '🕊️'), coalesce(p_color, 0), p_school, a, v) returning id into c;
  perform private.enter_community(c, v, 'owner');
  perform private.new_community_code(c);
  return c;
end $$;

-- Tout ce que la personne a le droit de voir de ses communautés, en une seule lecture.
create function public.colombe_communities() returns jsonb
language sql stable security definer set search_path = '' as $$
  with moi as (select private.require_user() as id)
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'name', c.name, 'about', c.about, 'rules', c.rules, 'emoji', c.emoji, 'color', c.color, 'approval', c.approval,
    'school', s.name, 'announce', c.announce_id, 'role', m.role,
    'members', (select count(*) from public.community_members x where x.community_id = c.id),
    'code', case when m.role <> 'member' then (select code from private.community_codes k where k.community_id = c.id) end,
    'requests', case when m.role <> 'member' then (select count(*) from private.community_requests r where r.community_id = c.id and r.refused_at is null) else 0 end,
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', g.conversation_id, 'title', q.title, 'open', g.open,
        'members', (select count(*) from public.conversation_members y where y.conversation_id = g.conversation_id),
        'joined', exists (select 1 from public.conversation_members y where y.conversation_id = g.conversation_id and y.user_id = moi.id)) order by g.added_at, q.title), '[]')
      from public.community_groups g join public.conversations q on q.id = g.conversation_id where g.community_id = c.id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'place', e.place, 'details', e.details, 'starts_at', e.starts_at,
        'yes', (select count(*) from public.community_event_answers z where z.event_id = e.id and z.answer = 'yes'),
        'maybe', (select count(*) from public.community_event_answers z where z.event_id = e.id and z.answer = 'maybe'),
        'mine', (select z.answer from public.community_event_answers z where z.event_id = e.id and z.user_id = moi.id)) order by e.starts_at), '[]')
      from public.community_events e where e.community_id = c.id and e.starts_at > now() - interval '3 hours')
  ) order by lower(c.name), c.id), '[]')
  from moi join public.community_members m on m.user_id = moi.id join public.communities c on c.id = m.community_id left join public.schools s on s.id = c.school_id
$$;

-- Un code essayé trop souvent se ferme : dix essais par heure.
create function private.community_by_code(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c uuid;
begin
  delete from private.community_tries where at < now() - interval '1 hour';
  if (select count(*) from private.community_tries where user_id = v) >= 10 then return null; end if;
  select community_id into c from private.community_codes where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  if c is null then insert into private.community_tries (user_id) values (v); end if;
  return c;
end $$;
create function public.colombe_community_look(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c uuid := private.community_by_code(p_code);
begin
  return (select jsonb_build_object('id', x.id, 'name', x.name, 'about', x.about, 'rules', x.rules, 'emoji', x.emoji, 'color', x.color, 'approval', x.approval,
      'school', s.name, 'members', (select count(*) from public.community_members m where m.community_id = x.id),
      'joined', private.community_role(x.id, v) is not null, 'allowed', private.may_join_community(x.id, v),
      'waiting', exists (select 1 from private.community_requests r where r.community_id = x.id and r.user_id = v and r.refused_at is null))
    from public.communities x left join public.schools s on s.id = x.school_id where x.id = c);
end $$;
create function public.colombe_community_join(p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c public.communities; a record;
begin
  select * into c from public.communities where id = private.community_by_code(p_code);
  if c.id is null then return 'unknown'; end if;
  if private.community_role(c.id, v) is not null then return 'joined'; end if;
  if not private.may_join_community(c.id, v) then return 'forbidden'; end if;
  -- Une personne refusée ne peut pas insister tout de suite.
  if exists (select 1 from private.community_requests where community_id = c.id and user_id = v and refused_at > now() - interval '7 days') then return 'refused'; end if;
  if not c.approval then perform private.enter_community(c.id, v); return 'joined'; end if;
  insert into private.community_requests (community_id, user_id) values (c.id, v)
    on conflict (community_id, user_id) do update set asked_at = now(), refused_at = null where private.community_requests.refused_at is not null;
  if found then
    for a in select user_id from public.community_members where community_id = c.id and role <> 'member' loop
      perform private.notify(a.user_id, 'requests', 'Demande pour entrer', private.person(v) || ' · ' || c.name, jsonb_build_object('page', 'community', 'community', c.id));
    end loop;
  end if;
  return 'waiting';
end $$;

-- La liste des personnes, pour les responsables seulement.
create function public.colombe_community_people(p_community uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_community_admin(p_community);
  return jsonb_build_object(
    'members', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'avatar_url', p.avatar_url, 'avatar_design', p.avatar_design, 'role', m.role)
        order by case m.role when 'owner' then 0 when 'admin' then 1 else 2 end, lower(p.display_name)), '[]')
      from public.community_members m join public.profiles p on p.id = m.user_id where m.community_id = p_community),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'avatar_url', p.avatar_url, 'avatar_design', p.avatar_design) order by r.asked_at), '[]')
      from private.community_requests r join public.profiles p on p.id = r.user_id where r.community_id = p_community and r.refused_at is null));
end $$;
create function public.colombe_community_answer(p_community uuid, p_user uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_community_admin(p_community);
  if not exists (select 1 from private.community_requests where community_id = p_community and user_id = p_user and refused_at is null) then return; end if;
  if not p_accept then
    update private.community_requests set refused_at = now() where community_id = p_community and user_id = p_user;
    return;
  end if;
  if not private.may_join_community(p_community, p_user) then raise exception 'community_pupil' using errcode = '42501'; end if;
  perform private.enter_community(p_community, p_user);
  perform private.notify(p_user, 'requests', 'Demande acceptée', (select name from public.communities where id = p_community),
    jsonb_build_object('page', 'community', 'community', p_community));
end $$;
-- Ajouter ses propres contacts, sans code. Renvoie le nombre de personnes entrées.
create function public.colombe_community_add(p_community uuid, p_users uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_community_admin(p_community); u uuid; n integer := 0;
begin
  for u in select distinct x from unnest(p_users[1:200]) x where x <> v and private.are_contacts(v, x) and not private.blocked_between(v, x)
      and private.may_join_community(p_community, x) and private.community_role(p_community, x) is null loop
    perform private.enter_community(p_community, u); n := n + 1;
    perform private.notify(u, 'groups', 'Ajouté à une communauté', (select name from public.communities where id = p_community) || ' · par ' || private.person(v),
      jsonb_build_object('page', 'community', 'community', p_community));
  end loop;
  return n;
end $$;
create function public.colombe_community_set_role(p_community uuid, p_user uuid, p_role text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_community_admin(p_community); lui text := private.community_role(p_community, p_user);
begin
  if lui is null or p_user = v then raise exception 'community_forbidden' using errcode = '42501'; end if;
  if p_role = 'remove' then
    -- Un responsable ne retire pas un autre responsable : seul le propriétaire le peut.
    if lui <> 'member' and private.community_role(p_community, v) <> 'owner' then raise exception 'community_forbidden' using errcode = '42501'; end if;
    delete from public.community_members where community_id = p_community and user_id = p_user;
    return;
  end if;
  if private.community_role(p_community, v) <> 'owner' or p_role not in ('owner','admin','member') then raise exception 'community_forbidden' using errcode = '42501'; end if;
  if p_role <> 'member' and private.is_pupil(p_user) then raise exception 'community_pupil' using errcode = '42501'; end if;
  if p_role = 'owner' then update public.community_members set role = 'admin' where community_id = p_community and user_id = v; end if;
  update public.community_members set role = p_role where community_id = p_community and user_id = p_user;
end $$;
create function public.colombe_community_leave(p_community uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.community_members where community_id = p_community and user_id = private.require_user()
$$;
create function public.colombe_community_update(p_community uuid, p_name text, p_about text, p_rules text, p_emoji text, p_color integer, p_approval boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare t text := private.clean_group_title(p_name);
begin
  perform private.require_community_admin(p_community);
  update public.communities set name = t, about = btrim(coalesce(p_about, '')), rules = btrim(coalesce(p_rules, '')), emoji = coalesce(nullif(btrim(p_emoji), ''), '🕊️'),
    color = p_color, approval = p_approval where id = p_community;
  update public.conversations set title = t where id = (select announce_id from public.communities where id = p_community);
end $$;
create function public.colombe_community_new_code(p_community uuid) returns text
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_community_admin(p_community);
  return private.new_community_code(p_community);
end $$;
create function public.colombe_community_delete(p_community uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_community_admin(p_community, true);
  delete from public.conversations where id = (select announce_id from public.communities where id = p_community);
end $$;

-- Les groupes : en créer un, en rattacher un, y entrer.
create function public.colombe_community_group(p_community uuid, p_title text, p_open boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_community_admin(p_community); g uuid;
begin
  if (select count(*) from public.community_groups where community_id = p_community) >= 50 then raise exception 'too_many_groups' using errcode = 'P0001'; end if;
  insert into public.conversations (kind, title, created_by) values ('group', private.clean_group_title(p_title), v) returning id into g;
  insert into public.conversation_members (conversation_id, user_id, role) values (g, v, 'admin');
  insert into public.community_groups (conversation_id, community_id, open) values (g, p_community, p_open);
  return g;
end $$;
create function public.colombe_community_link(p_community uuid, p_conversation uuid, p_open boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_community_admin(p_community); u uuid;
begin
  if not private.is_group_admin(p_conversation) or private.is_official_group(p_conversation)
    or not exists (select 1 from public.conversations where id = p_conversation and kind = 'group') then
    raise exception 'community_forbidden' using errcode = '42501';
  end if;
  if exists (select 1 from public.community_groups where conversation_id = p_conversation) then raise exception 'group_taken' using errcode = '23505'; end if;
  if (select count(*) from public.community_groups where community_id = p_community) >= 50 then raise exception 'too_many_groups' using errcode = 'P0001'; end if;
  insert into public.community_groups (conversation_id, community_id, open) values (p_conversation, p_community, p_open);
  for u in select user_id from public.conversation_members where conversation_id = p_conversation and private.may_join_community(p_community, user_id) loop
    perform private.enter_community(p_community, u);
  end loop;
end $$;
create function public.colombe_community_unlink(p_conversation uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_community_admin((select community_id from public.community_groups where conversation_id = p_conversation));
  delete from public.community_groups where conversation_id = p_conversation;
end $$;
create function public.colombe_community_enter(p_conversation uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); g public.community_groups;
begin
  select * into g from public.community_groups where conversation_id = p_conversation;
  if g.community_id is null or private.community_role(g.community_id, v) is null or not private.account_active(v)
    or not (g.open or private.community_role(g.community_id, v) <> 'member') then
    raise exception 'community_forbidden' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_conversation::text, 8));
  if (select count(*) from public.conversation_members where conversation_id = p_conversation) >= 256 then raise exception 'group_full' using errcode = '22023'; end if;
  insert into public.conversation_members (conversation_id, user_id) values (p_conversation, v) on conflict do nothing;
end $$;

-- Les événements : chacun répond, et celui qui vient reçoit un rappel.
create function public.colombe_community_event(p_community uuid, p_title text, p_place text, p_details text, p_starts_at timestamptz) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_community_admin(p_community); e uuid; c public.communities;
begin
  if p_starts_at is null or p_starts_at not between now() and now() + interval '1 year' then raise exception 'event_date' using errcode = '22023'; end if;
  if (select count(*) from public.community_events where community_id = p_community and starts_at > now()) >= 30 then raise exception 'too_many_events' using errcode = 'P0001'; end if;
  insert into public.community_events (community_id, title, place, details, starts_at, created_by)
    values (p_community, btrim(p_title), btrim(coalesce(p_place, '')), btrim(coalesce(p_details, '')), p_starts_at, v) returning id into e;
  insert into public.community_event_answers values (e, v, 'yes');
  select * into c from public.communities where id = p_community;
  perform private.notify(m.user_id, 'agenda', 'Nouvel événement', btrim(p_title) || ' · ' || c.name, jsonb_build_object('page', 'community', 'community', c.id))
    from public.community_members m where m.community_id = p_community and m.user_id <> v;
  return e;
end $$;
create function public.colombe_community_going(p_event uuid, p_answer text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not exists (select 1 from public.community_events e join public.community_members m on m.community_id = e.community_id where e.id = p_event and m.user_id = v) then
    raise exception 'community_forbidden' using errcode = '42501';
  end if;
  insert into public.community_event_answers values (p_event, v, p_answer) on conflict (event_id, user_id) do update set answer = excluded.answer;
end $$;
create function public.colombe_community_event_remove(p_event uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_community_admin((select community_id from public.community_events where id = p_event));
  delete from public.community_events where id = p_event;
end $$;
-- Pour le calendrier : les événements où je n'ai pas dit non.
create function public.colombe_community_calendar(p_from timestamptz, p_to timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'description', concat_ws(E'\n', nullif(e.place, ''), nullif(e.details, '')),
      'starts_at', e.starts_at, 'ends_at', e.starts_at + interval '1 hour', 'community', c.name) order by e.starts_at), '[]')
  from public.community_events e join public.communities c on c.id = e.community_id join public.community_members m on m.community_id = c.id and m.user_id = private.require_user()
  where e.starts_at >= p_from and e.starts_at < p_to
    and not exists (select 1 from public.community_event_answers a where a.event_id = e.id and a.user_id = m.user_id and a.answer = 'no')
$$;

do $do$
declare avant text := pg_get_functiondef('private.reminders(uuid)'::regprocedure);
  repere text := $r$    union all
    select 'exercice:'$r$; apres text;
begin
  apres := replace(avant, repere, $n$    union all
    select 'communaute:' || e.id || ':' || extract(epoch from e.starts_at)::bigint, 'agenda', 'Dans 1 heure', concat_ws(' · ', e.title, nullif(e.place, ''), k.name),
      e.starts_at - interval '1 hour', jsonb_build_object('page', 'community', 'community', k.id)
    from public.community_events e join public.communities k on k.id = e.community_id join public.community_event_answers a on a.event_id = e.id
    where a.user_id = v and a.answer = 'yes' and private.community_role(k.id, v) is not null and e.starts_at between now() + interval '1 hour' and now() + interval '8 days'
$n$ || repere);
  if apres = avant then raise exception 'repère introuvable dans private.reminders'; end if;
  execute apres;
end $do$;

do $do$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'colombe_community%' or p.proname = 'colombe_communities') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname in ('community_role','is_announce','can_announce','guard_announce_member',
      'left_announce','after_community_member','may_join_community','enter_community','new_community_code','require_community_admin','community_by_code') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $do$;
