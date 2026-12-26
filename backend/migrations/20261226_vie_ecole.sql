-- COLOMBE : félicitations, discipline, journée de la maternelle, fiche de l'enfant,
-- Profil Pro vérifié, messages reçus par « Nous contacter » et statuts vidéo.
-- Rien n'est effacé. Chaque table est protégée ligne par ligne.

-- ===== Qui voit quoi =====
create function private.child_staff(s uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_active(s) and private.teaches_student(s, p_student))
$$;
create function private.is_student(s uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_memberships where school_id = s and user_id = p_student and role = 'student')
$$;

-- ===== Félicitations et discipline =====
create table public.school_student_notes (
  id uuid primary key,
  school_id uuid not null,
  student_id uuid not null,
  kind text not null check (kind in ('praise','discipline')),
  title text not null check (char_length(title) between 2 and 80),
  body text not null default '' check (char_length(body) <= 500),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  cancelled_at timestamptz,
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on delete cascade
);
create index school_student_notes_idx on public.school_student_notes (school_id, student_id, created_at desc);
create index school_student_notes_author_idx on public.school_student_notes (created_by);

-- ===== Journée de la maternelle =====
create table public.school_nursery_days (
  school_id uuid not null,
  student_id uuid not null,
  day date not null,
  arrived_at time,
  left_at time,
  left_with text not null default '' check (char_length(left_with) <= 80),
  meal text check (meal in ('all','some','none')),
  nap_minutes integer check (nap_minutes between 0 and 300),
  note text not null default '' check (char_length(note) <= 500),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (school_id, student_id, day),
  check (left_at is null or arrived_at is null or left_at >= arrived_at),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on delete cascade
);
create index school_nursery_days_author_idx on public.school_nursery_days (updated_by);

-- ===== Fiche de l'enfant : remplie par le parent =====
create table public.school_child_cards (
  school_id uuid not null,
  student_id uuid not null,
  allergies text not null default '' check (char_length(allergies) <= 500),
  health text not null default '' check (char_length(health) <= 500),
  pickup text[] not null default '{}' check (cardinality(pickup) <= 6),
  photos_ok boolean not null default false,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (school_id, student_id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on delete cascade
);
create index school_child_cards_author_idx on public.school_child_cards (updated_by);

alter table public.school_student_notes enable row level security;
alter table public.school_nursery_days enable row level security;
alter table public.school_child_cards enable row level security;
revoke all on public.school_student_notes, public.school_nursery_days, public.school_child_cards from public, anon, authenticated;
grant select on public.school_student_notes, public.school_nursery_days, public.school_child_cards to authenticated;
grant all on public.school_student_notes, public.school_nursery_days, public.school_child_cards to service_role;
-- L'élève voit ses félicitations ; la discipline va à la direction, au professeur et au parent.
create policy student_notes_read on public.school_student_notes for select to authenticated using (
  private.child_staff(school_id, student_id) or (private.school_active(school_id) and cancelled_at is null
    and (private.parent_of(school_id, student_id) or (kind = 'praise' and student_id = (select auth.uid())))));
create policy nursery_days_read on public.school_nursery_days for select to authenticated using (
  private.child_staff(school_id, student_id) or (private.school_active(school_id) and private.parent_of(school_id, student_id)));
create policy child_cards_read on public.school_child_cards for select to authenticated using (
  private.child_staff(school_id, student_id) or (private.school_active(school_id) and private.parent_of(school_id, student_id)));

create function public.colombe_add_student_note(p_id uuid, p_school uuid, p_student uuid, p_kind text, p_title text, p_body text default '')
returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := btrim(coalesce(p_title, '')); b text := btrim(coalesce(p_body, '')); nom text; cible jsonb;
begin
  if not private.child_staff(p_school, p_student) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or p_kind is null or p_kind not in ('praise','discipline') or char_length(t) not between 2 and 80 or char_length(b) > 500
    or not private.is_student(p_school, p_student) then raise exception 'note_invalid' using errcode = '22023'; end if;
  if exists (select 1 from public.school_student_notes where id = p_id and created_by = v) then return p_id; end if;
  insert into public.school_student_notes (id, school_id, student_id, kind, title, body, created_by) values (p_id, p_school, p_student, p_kind, t, b, v);
  nom := private.person(p_student, p_school); cible := jsonb_build_object('page', 'school', 'school', p_school);
  if p_kind = 'praise' then perform private.notify(p_student, 'school', 'Félicitations !', t, cible); end if;
  perform private.notify(l.parent_id, 'school', case p_kind when 'praise' then 'Félicitations · ' else 'Discipline · ' end || nom, t, cible)
    from public.school_parent_links l where l.school_id = p_school and l.student_id = p_student and l.status = 'accepted';
  return p_id;
end $$;

create function public.colombe_cancel_student_note(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); n public.school_student_notes;
begin
  select * into n from public.school_student_notes where id = p_id;
  if n.id is null or not (private.school_role(n.school_id, array['admin']) or (n.created_by = v and private.child_staff(n.school_id, n.student_id))) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  update public.school_student_notes set cancelled_at = coalesce(cancelled_at, now()) where id = p_id;
end $$;

create function public.colombe_save_nursery_day(p_school uuid, p_student uuid, p_day date, p_arrived time, p_left time,
  p_left_with text, p_meal text, p_nap integer, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); avant public.school_nursery_days; nom text; cible jsonb; texte text;
begin
  if not private.child_staff(p_school, p_student) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_day is null or p_day > current_date + 1 or p_day < current_date - 31 or not private.is_student(p_school, p_student) then
    raise exception 'nursery_invalid' using errcode = '22023';
  end if;
  select * into avant from public.school_nursery_days where school_id = p_school and student_id = p_student and day = p_day;
  insert into public.school_nursery_days as d (school_id, student_id, day, arrived_at, left_at, left_with, meal, nap_minutes, note, updated_by)
    values (p_school, p_student, p_day, p_arrived, p_left, btrim(coalesce(p_left_with, '')), p_meal, p_nap, btrim(coalesce(p_note, '')), v)
    on conflict (school_id, student_id, day) do update set arrived_at = excluded.arrived_at, left_at = excluded.left_at,
      left_with = excluded.left_with, meal = excluded.meal, nap_minutes = excluded.nap_minutes, note = excluded.note,
      updated_by = excluded.updated_by, updated_at = now();
  nom := private.person(p_student, p_school); cible := jsonb_build_object('page', 'school', 'school', p_school);
  texte := case when p_left is not null and avant.left_at is null then 'Départ à ' || to_char(p_left, 'HH24"h"MI')
      || case when btrim(coalesce(p_left_with, '')) <> '' then ' avec ' || btrim(p_left_with) else '' end
    when p_arrived is not null and avant.arrived_at is null then 'Arrivée à ' || to_char(p_arrived, 'HH24"h"MI') end;
  if texte is not null then
    perform private.notify(l.parent_id, 'school', nom, texte, cible)
      from public.school_parent_links l where l.school_id = p_school and l.student_id = p_student and l.status = 'accepted';
  end if;
end $$;

-- Seul un parent relié remplit la santé, les personnes autorisées et l'accord pour les photos.
create function public.colombe_save_child_card(p_school uuid, p_student uuid, p_allergies text, p_health text, p_pickup text[], p_photos boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); noms text[];
begin
  if not (private.school_active(p_school) and private.parent_of(p_school, p_student)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select coalesce(array_agg(btrim(x)), '{}') into noms from unnest(coalesce(p_pickup, '{}')) x where btrim(coalesce(x, '')) <> '';
  if cardinality(noms) > 6 or exists (select 1 from unnest(noms) x where char_length(x) > 80) then
    raise exception 'card_invalid' using errcode = '22023';
  end if;
  insert into public.school_child_cards as c (school_id, student_id, allergies, health, pickup, photos_ok, updated_by)
    values (p_school, p_student, btrim(coalesce(p_allergies, '')), btrim(coalesce(p_health, '')), noms, coalesce(p_photos, false), v)
    on conflict (school_id, student_id) do update set allergies = excluded.allergies, health = excluded.health, pickup = excluded.pickup,
      photos_ok = excluded.photos_ok, updated_by = excluded.updated_by, updated_at = now();
end $$;

-- ===== Profil Pro : visible seulement après vérification par COLOMBE =====
create table public.pro_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 3 and 80),
  subjects text[] not null check (cardinality(subjects) between 1 and 6),
  city text not null default '' check (char_length(city) <= 80),
  bio text not null default '' check (char_length(bio) <= 600),
  status text not null default 'pending' check (status in ('pending','verified','refused')),
  updated_at timestamptz not null default now(),
  reviewed_at timestamptz
);
alter table public.pro_profiles enable row level security;
revoke all on public.pro_profiles from public, anon, authenticated;
grant select on public.pro_profiles to authenticated;
grant all on public.pro_profiles to service_role;
create policy pro_profiles_read on public.pro_profiles for select to authenticated using (
  user_id = (select auth.uid()) or private.is_platform_admin());

create function private.tell_platform(p_title text, p_body text) returns void
language sql security definer set search_path = '' as $$
  select private.notify(a.user_id, 'requests', p_title, p_body, '{"page":"console"}'::jsonb) from private.colombe_platform_admins a
$$;

create function public.colombe_save_pro(p_title text, p_subjects text[], p_city text, p_bio text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); mat text[];
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  select coalesce(array_agg(btrim(x)), '{}') into mat from unnest(coalesce(p_subjects, '{}')) x where btrim(coalesce(x, '')) <> '';
  if exists (select 1 from unnest(mat) x where char_length(x) > 40) or cardinality(mat) not between 1 and 6
    or char_length(btrim(coalesce(p_title, ''))) not between 3 and 80 then raise exception 'pro_invalid' using errcode = '22023'; end if;
  -- Un texte changé repasse par la vérification.
  insert into public.pro_profiles as p (user_id, title, subjects, city, bio)
    values (v, btrim(p_title), mat, btrim(coalesce(p_city, '')), btrim(coalesce(p_bio, '')))
    on conflict (user_id) do update set title = excluded.title, subjects = excluded.subjects, city = excluded.city, bio = excluded.bio,
      status = 'pending', updated_at = now(), reviewed_at = null;
  perform private.tell_platform('Profil Pro à vérifier', private.person(v));
end $$;
create function public.colombe_delete_pro() returns void
language plpgsql security definer set search_path = '' as $$
begin delete from public.pro_profiles where user_id = private.require_user(); end $$;
create function public.colombe_pro_directory() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', p.user_id, 'name', f.display_name, 'avatar_url', f.avatar_url,
      'avatar_design', f.avatar_design, 'title', p.title, 'subjects', p.subjects, 'city', p.city, 'bio', p.bio) order by f.display_name)
    from public.pro_profiles p join public.profiles f on f.id = p.user_id
    where p.status = 'verified' and private.account_active(p.user_id) and not private.blocked_between(v, p.user_id)), '[]'::jsonb);
end $$;
create function public.colombe_pro_requests() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', p.user_id, 'name', f.display_name, 'title', p.title, 'subjects', p.subjects,
      'city', p.city, 'bio', p.bio) order by p.updated_at) from public.pro_profiles p join public.profiles f on f.id = p.user_id where p.status = 'pending'), '[]'::jsonb);
end $$;
create function public.colombe_review_pro(p_user uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_accept is null then raise exception 'pro_invalid' using errcode = '22023'; end if;
  update public.pro_profiles set status = case when p_accept then 'verified' else 'refused' end, reviewed_at = now()
    where user_id = p_user and status = 'pending';
  if not found then raise exception 'pro_not_available' using errcode = '22023'; end if;
  perform private.notify(p_user, 'requests', case when p_accept then 'Profil Pro vérifié' else 'Profil Pro refusé' end,
    case when p_accept then 'Ton profil est maintenant visible.' else 'Corrige ton profil, puis renvoie-le.' end, '{"page":"profile"}'::jsonb);
end $$;

-- ===== Nous contacter =====
create table public.contact_messages (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 80),
  email text not null check (char_length(email) between 5 and 160),
  body text not null check (char_length(body) between 5 and 2000),
  origin text not null check (char_length(origin) <= 64),
  created_at timestamptz not null default now(),
  handled_at timestamptz
);
create index contact_messages_origin_idx on public.contact_messages (origin, created_at);
alter table public.contact_messages enable row level security;
revoke all on public.contact_messages from public, anon, authenticated;
grant select on public.contact_messages to authenticated;
grant all on public.contact_messages to service_role;
create policy contact_messages_read on public.contact_messages for select to authenticated using (private.is_platform_admin());

-- Appelée seulement par la fonction serveur « colombe-contact ».
create function public.colombe_receive_contact(p_name text, p_email text, p_body text, p_origin text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('colombe-contact', 26));
  if (select count(*) from public.contact_messages where origin = p_origin and created_at > now() - interval '1 hour') >= 3
    or (select count(*) from public.contact_messages where created_at > now() - interval '24 hours') >= 100 then
    raise exception 'contact_limit' using errcode = 'P0001';
  end if;
  insert into public.contact_messages (name, email, body, origin) values (btrim(p_name), btrim(p_email), btrim(p_body), p_origin);
  perform private.tell_platform('Message de ' || btrim(p_name), btrim(p_email) || ' — ' || btrim(p_body));
end $$;
create function public.colombe_contact_done(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  update public.contact_messages set handled_at = now() where id = p_id and handled_at is null;
end $$;

-- ===== Statuts vidéo =====
update storage.buckets set file_size_limit = 20971520,
  allowed_mime_types = array['image/jpeg','audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm','audio/wav','video/mp4','video/quicktime','video/webm']
  where id = 'colombe-statuts';
alter table public.statuses drop constraint statuses_kind_check;
alter table public.statuses add constraint statuses_kind_check check (kind in ('text','photo','voice','music','video'));
create or replace function public.colombe_publish_status(p_id uuid, p_kind text, p_body text default '', p_path text default null,
  p_duration_ms integer default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := btrim(coalesce(p_body, '')); f jsonb; taille bigint := 0; type_f text;
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if p_id is null or p_kind is null or p_kind not in ('text','photo','voice','music','video') or char_length(t) > 300 or (p_kind = 'text' and t = '') then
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
    if taille is null or taille > (case when p_kind = 'video' then 20971520 else 10485760 end) or (p_kind = 'photo') <> (type_f = 'image/jpeg')
      or (p_kind = 'video') <> (type_f in ('video/mp4','video/quicktime','video/webm'))
      or (p_kind in ('voice','music') and type_f not in ('audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm','audio/wav')) then
      raise exception 'status_file' using errcode = '22023';
    end if;
  end if;
  insert into public.statuses (id, user_id, kind, body, path, mime, size_bytes, duration_ms)
    values (p_id, v, p_kind, t, p_path, type_f, taille, case when p_duration_ms between 0 and 900000 then p_duration_ms end);
  return p_id;
end $$;


-- Un compte effacé ne laisse pas de Profil Pro.
create function private.forget_pro() returns trigger
language plpgsql security definer set search_path = '' as $$
begin delete from public.pro_profiles where user_id = new.user_id; return null; end $$;
create trigger forget_pro after update of state on private.account_state
  for each row when (new.state = 'deleted') execute function private.forget_pro();

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_add_student_note','colombe_cancel_student_note','colombe_save_nursery_day','colombe_save_child_card',
        'colombe_save_pro','colombe_delete_pro','colombe_pro_directory','colombe_pro_requests','colombe_review_pro',
        'colombe_receive_contact','colombe_contact_done') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to %s', f, case when f::text like '%colombe_receive_contact%' then 'service_role' else 'authenticated' end);
  end loop;
  revoke all on function private.tell_platform(text, text), private.forget_pro(), private.child_staff(uuid, uuid), private.is_student(uuid, uuid)
    from public, anon, authenticated;
  grant execute on function private.child_staff(uuid, uuid) to authenticated;
end $$;
