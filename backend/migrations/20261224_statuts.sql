-- COLOMBE : statuts de 24 heures (texte, photo, voix, musique).
-- Vus seulement par les personnes avec qui une discussion privée existe déjà.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('colombe-statuts', 'colombe-statuts', false, 10485760,
    array['image/jpeg','audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm','audio/wav'])
  on conflict (id) do nothing;

create table public.statuses (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('text','photo','voice','music')),
  body text not null default '' check (char_length(body) <= 300),
  path text unique,
  mime text,
  size_bytes bigint not null default 0,
  duration_ms integer,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours',
  check ((kind = 'text') = (path is null)),
  check (kind <> 'text' or char_length(btrim(body)) > 0)
);
create index statuses_user_idx on public.statuses (user_id, created_at);
create index statuses_expires_idx on public.statuses (expires_at);

create table public.status_views (
  status_id uuid not null references public.statuses(id) on delete cascade,
  viewer_id uuid not null references auth.users(id) on delete cascade,
  reaction text check (reaction in ('❤️','🔥','👏','😂')),
  viewed_at timestamptz not null default now(),
  primary key (status_id, viewer_id)
);
create index status_views_viewer_idx on public.status_views (viewer_id);

-- Un statut fini, un compte en pause ou une personne bloquée : plus rien n'est visible.
create function private.can_see_status(p_owner uuid, p_expires timestamptz) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and p_expires > now()
    and private.account_active((select auth.uid())) and private.account_active(p_owner)
    and (p_owner = (select auth.uid())
      or (private.has_direct((select auth.uid()), p_owner) and not private.blocked_between((select auth.uid()), p_owner)))
$$;
create function private.can_see_status_file(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.statuses s where s.path = p_name and private.can_see_status(s.user_id, s.expires_at))
$$;

alter table public.statuses enable row level security;
alter table public.status_views enable row level security;
revoke all on public.statuses, public.status_views from public, anon, authenticated;
grant select on public.statuses, public.status_views to authenticated;
create policy statuses_read on public.statuses for select to authenticated using (private.can_see_status(user_id, expires_at));
-- Chacun voit ses propres vues ; l'auteur du statut voit qui l'a regardé.
create policy status_views_read on public.status_views for select to authenticated using (
  viewer_id = (select auth.uid()) or exists (select 1 from public.statuses s where s.id = status_id and s.user_id = (select auth.uid())));

create policy statut_file_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'colombe-statuts' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy statut_file_read on storage.objects for select to authenticated
  using (bucket_id = 'colombe-statuts' and ((storage.foldername(name))[1] = (select auth.uid())::text or private.can_see_status_file(name)));
create policy statut_file_delete on storage.objects for delete to authenticated
  using (bucket_id = 'colombe-statuts' and (storage.foldername(name))[1] = (select auth.uid())::text);

create function public.colombe_publish_status(p_id uuid, p_kind text, p_body text default '', p_path text default null,
  p_duration_ms integer default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := btrim(coalesce(p_body, '')); f jsonb; taille bigint := 0; type_f text;
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if p_id is null or p_kind is null or p_kind not in ('text','photo','voice','music') or char_length(t) > 300 or (p_kind = 'text' and t = '') then
    raise exception 'status_invalid' using errcode = '22023';
  end if;
  if exists (select 1 from public.statuses where id = p_id and user_id = v) then return p_id; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v::text, 24));
  if (select count(*) from public.statuses where user_id = v and created_at > now() - interval '24 hours') >= 30 then
    raise exception 'status_limit' using errcode = 'P0001';
  end if;
  if p_kind = 'text' then
    if p_path is not null then raise exception 'status_invalid' using errcode = '22023'; end if;
  else
    if p_path is null or array_length(string_to_array(p_path, '/'), 1) <> 2 or split_part(p_path, '/', 1) <> v::text then
      raise exception 'status_file' using errcode = '22023';
    end if;
    select metadata into f from storage.objects where bucket_id = 'colombe-statuts' and name = p_path;
    taille := (f ->> 'size')::bigint;
    type_f := split_part(coalesce(f ->> 'mimetype', ''), ';', 1);
    if taille is null or taille > 10485760 or (p_kind = 'photo') <> (type_f = 'image/jpeg')
      or (p_kind <> 'photo' and type_f not in ('audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm','audio/wav')) then
      raise exception 'status_file' using errcode = '22023';
    end if;
  end if;
  insert into public.statuses (id, user_id, kind, body, path, mime, size_bytes, duration_ms)
    values (p_id, v, p_kind, t, p_path, type_f, taille, case when p_duration_ms between 0 and 900000 then p_duration_ms end);
  return p_id;
end $$;

create function public.colombe_status_feed() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'user_id', s.user_id, 'mine', s.user_id = v,
      'name', p.display_name, 'avatar_url', p.avatar_url, 'avatar_design', p.avatar_design,
      'kind', s.kind, 'body', s.body, 'path', s.path, 'duration_ms', s.duration_ms,
      'created_at', s.created_at, 'expires_at', s.expires_at,
      'seen', s.user_id = v or w.viewer_id is not null, 'reaction', w.reaction,
      'views', case when s.user_id = v then (select count(*) from public.status_views x where x.status_id = s.id) end) order by s.created_at)
    from public.statuses s join public.profiles p on p.id = s.user_id
    left join public.status_views w on w.status_id = s.id and w.viewer_id = v
    where s.expires_at > now() and private.can_see_status(s.user_id, s.expires_at)), '[]'::jsonb);
end $$;

-- Note la vue, et la réaction si elle est donnée ('' la retire).
create function public.colombe_see_status(p_id uuid, p_reaction text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s public.statuses;
begin
  select * into s from public.statuses where id = p_id;
  if s.id is null or not private.can_see_status(s.user_id, s.expires_at) then
    raise exception 'status_not_available' using errcode = '42501';
  end if;
  if s.user_id = v then return; end if;
  if p_reaction is not null and p_reaction not in ('', '❤️', '🔥', '👏', '😂') then
    raise exception 'status_invalid' using errcode = '22023';
  end if;
  insert into public.status_views as w (status_id, viewer_id, reaction) values (p_id, v, nullif(p_reaction, ''))
    on conflict (status_id, viewer_id) do update set reaction = case when p_reaction is null then w.reaction else nullif(p_reaction, '') end;
end $$;

create function public.colombe_status_viewers(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not exists (select 1 from public.statuses where id = p_id and user_id = v) then
    raise exception 'status_not_available' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('name', p.display_name, 'reaction', w.reaction, 'viewed_at', w.viewed_at) order by w.viewed_at desc)
    from public.status_views w join public.profiles p on p.id = w.viewer_id where w.status_id = p_id), '[]'::jsonb);
end $$;

-- Rend le chemin du fichier à effacer du stockage.
create function public.colombe_delete_status(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); chemin text;
begin
  delete from public.statuses where id = p_id and user_id = v returning path into chemin;
  if not found then raise exception 'status_not_available' using errcode = '42501'; end if;
  return chemin;
end $$;

create function public.colombe_report_status(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s public.statuses;
begin
  select * into s from public.statuses where id = p_id;
  if s.id is null or s.user_id = v or not private.can_see_status(s.user_id, s.expires_at) then
    raise exception 'report_not_allowed' using errcode = '42501';
  end if;
  if (select count(*) from public.message_reports where reporter_id = v and created_at > now() - interval '24 hours') >= 30 then
    raise exception 'too_many_reports' using errcode = 'P0001';
  end if;
  insert into public.message_reports (reporter_id, conversation_id, reported_user_id, reason)
    values (v, null, s.user_id, left('Statut signalé (' || s.kind || ') — « ' || s.body || ' »', 1000));
end $$;

-- Mes statuts finis : l'application efface les fichiers, puis cette fonction efface les lignes.
create function public.colombe_status_to_clean() returns setof text
language sql stable security definer set search_path = '' as $$
  select o.name from storage.objects o
  where o.bucket_id = 'colombe-statuts' and split_part(o.name, '/', 1) = (select auth.uid())::text
    and exists (select 1 from public.statuses s where s.path = o.name and s.expires_at <= now()) limit 100
$$;
create function public.colombe_status_cleaned() returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); n integer;
begin
  delete from public.statuses s where s.user_id = v and s.expires_at <= now()
    and (s.path is null or not exists (select 1 from storage.objects o where o.bucket_id = 'colombe-statuts' and o.name = s.path));
  get diagnostics n = row_count;
  return n;
end $$;

-- Un compte effacé ne laisse aucun statut.
create or replace function private.forget_requests() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.contact_requests where requester_id = new.user_id or recipient_id = new.user_id;
  update public.messages set media = null where sender_id = new.user_id and media is not null;
  delete from public.statuses where user_id = new.user_id;
  delete from public.status_views where viewer_id = new.user_id;
  return new;
end $$;

revoke all on function private.can_see_status(uuid, timestamptz), private.can_see_status_file(text) from public, anon;
grant execute on function private.can_see_status(uuid, timestamptz), private.can_see_status_file(text) to authenticated;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_publish_status','colombe_status_feed','colombe_see_status','colombe_status_viewers',
        'colombe_delete_status','colombe_report_status','colombe_status_to_clean','colombe_status_cleaned') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
