-- L'école tient son registre : élèves sans compte, codes d'accès, départs, rôles du personnel et identité.
begin;
-- Change un morceau d'une fonction existante, et s'arrête si ce morceau n'y est plus.
create function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;

-- 1. Une personne du registre peut ne pas avoir de compte -------------------------
alter table public.school_memberships
  add column account boolean not null default true,
  add column number text check (number ~ '^[A-Za-z0-9/_.-]{1,30}$'),
  add column sex text check (sex in ('M','F')),
  add column born_on date check (born_on between '1900-01-01' and '2100-01-01'),
  add column former_id uuid,
  add column left_at timestamptz,
  add column left_reason text check (char_length(left_reason) <= 200),
  add column left_role text;
create unique index school_memberships_number on public.school_memberships (school_id, lower(number)) where number is not null;
create unique index school_memberships_former on public.school_memberships (school_id, former_id) where former_id is not null;
alter table public.school_memberships drop constraint school_memberships_role_check;
alter table public.school_memberships add constraint school_memberships_role_check
  check (role in ('admin','teacher','student','parent','prefect','secretary','cashier','supervisor','former'));
alter table public.school_memberships add constraint school_memberships_pupil_check check (account or role in ('student','former'));
alter table public.school_memberships drop constraint school_memberships_user_id_fkey;
create function private.check_member_account() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.account and not exists (select 1 from auth.users where id = new.user_id) then
    raise exception 'account_missing' using errcode = '23503';
  end if;
  if not new.account and coalesce(btrim(new.registry_name), '') = '' then raise exception 'name_missing' using errcode = '23514'; end if;
  return new;
end $$;
create trigger check_member_account before insert or update of user_id, account, registry_name on public.school_memberships
  for each row execute function private.check_member_account();

-- Quand la personne prend son compte, son numéro change partout d'un seul coup.
do $$ declare x record; begin
  for x in select conrelid::regclass as t, conname, pg_get_constraintdef(oid) as d from pg_constraint
      where contype = 'f' and confrelid = 'public.school_memberships'::regclass loop
    execute format('alter table %s drop constraint %I', x.t, x.conname);
    execute format('alter table %s add constraint %I %s on update cascade', x.t, x.conname, x.d);
  end loop;
end $$;
-- L'histoire d'un élève ne dépend plus de sa classe d'aujourd'hui.
alter table public.school_attendance drop constraint school_attendance_school_id_class_id_student_id_fkey,
  add foreign key (school_id, class_id) references public.school_classes(school_id, id),
  add foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade;
alter table public.school_report_cards drop constraint school_report_cards_school_id_class_id_student_id_fkey,
  add foreign key (school_id, class_id) references public.school_classes(school_id, id),
  add foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade;
alter table public.school_term_remarks drop constraint school_term_remarks_school_id_class_id_student_id_fkey,
  add foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade,
  add foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade;
alter table public.school_photos drop constraint school_photos_student_id_fkey,
  add foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade;
create index if not exists school_report_cards_student on public.school_report_cards (school_id, student_id);
create index if not exists school_attendance_student on public.school_attendance (school_id, student_id);
create function private.check_enrolled() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.school_enrollments where school_id = new.school_id and class_id = new.class_id and user_id = new.student_id) then
    raise exception 'not_enrolled' using errcode = '23503';
  end if;
  return new;
end $$;
create trigger check_enrolled before insert on public.school_attendance for each row execute function private.check_enrolled();

-- Le parcours : chaque entrée et chaque sortie de classe.
create table public.school_class_moves (
  id bigint generated always as identity primary key,
  school_id uuid not null,
  class_id uuid not null,
  class_name text not null,
  user_id uuid not null,
  entered boolean not null,
  actor_id uuid,
  created_at timestamptz not null default now(),
  foreign key (school_id, user_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
create index on public.school_class_moves (school_id, user_id);
create function private.keep_class_move() returns trigger language plpgsql security definer set search_path = '' as $$
declare r public.school_enrollments := case when tg_op = 'DELETE' then old else new end;
begin
  insert into public.school_class_moves (school_id, class_id, class_name, user_id, entered, actor_id)
    select r.school_id, r.class_id, k.name, r.user_id, tg_op = 'INSERT', (select auth.uid()) from public.school_classes k
    where k.id = r.class_id and exists (select 1 from public.school_memberships where school_id = r.school_id and user_id = r.user_id);
  return null;
end $$;
create trigger keep_class_move after insert or delete on public.school_enrollments for each row execute function private.keep_class_move();

-- 2. Les rôles du personnel --------------------------------------------------------
alter table public.school_role_permissions drop constraint school_role_permissions_role_check;
alter table public.school_role_permissions add constraint school_role_permissions_role_check
  check (role in ('teacher','student','parent','prefect','secretary','cashier','supervisor'));
insert into public.school_permissions (code, label) values ('pupils.manage', 'Inscrire et suivre les élèves'), ('fees.manage', 'Gérer les frais et la caisse'),
  ('discipline.write', 'Noter la discipline'), ('results.view', 'Voir les résultats des classes');
insert into public.school_role_permissions (role, permission, scope)
  select 'prefect', p, 'school' from unnest(array['content.publish','courses.manage','grades.write','attendance.write','library.manage','library.read','channel.post','live.host','pupils.manage','discipline.write','results.view']) p
  union all select 'secretary', p, 'school' from unnest(array['content.publish','attendance.write','library.manage','library.read','pupils.manage']) p
  union all select 'cashier', p, 'school' from unnest(array['fees.manage','library.read']) p
  union all select 'supervisor', p, 'school' from unnest(array['attendance.write','discipline.write','library.read']) p;

create or replace function private.school_member(s uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.school_memberships where school_id=s and user_id=(select auth.uid()) and role <> 'former')
$$;
create function private.school_staff(s uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_active(s) and private.school_role(s, array['teacher','prefect','secretary','cashier','supervisor']))
$$;
select pg_temp.patch('private.school_can(uuid,text,uuid,uuid)', $a$or (m.role = 'teacher' and exists (select 1 from public.school_member_permissions$a$, $a$or (m.role not in ('student','parent','former') and exists (select 1 from public.school_member_permissions$a$);
select pg_temp.patch('public.colombe_school_permit(uuid,uuid,text,text,uuid,uuid)', $a$r <> 'teacher'$a$, $a$r in ('student','parent','former')$a$);
select pg_temp.patch('private.same_school(uuid,uuid)', $a$a.role <> 'parent' and b.role <> 'parent'$a$, $a$a.role not in ('parent','former') and b.role not in ('parent','former')$a$);
select pg_temp.patch('private.may_join_community(uuid,uuid)', 's.user_id = p_user', $a$s.user_id = p_user and s.role <> 'former'$a$);
select pg_temp.patch('private.notify_school_item()', 'm.user_id<>new.created_by', $a$m.user_id<>new.created_by and m.role<>'former'$a$);
select pg_temp.patch('private.school_days(uuid,date,integer)', 'where m.user_id = v', $a$where m.role <> 'former' and m.user_id = v$a$);
select pg_temp.patch('private.reminders(uuid)', 'where m.user_id = v', $a$where m.role <> 'former' and m.user_id = v$a$);
select pg_temp.patch('private.notify(uuid,text,text,text,jsonb)', 'where p_user is not null', 'where p_user is not null and exists (select 1 from auth.users where id = p_user)');
select pg_temp.patch('private.can_see_profile(uuid)', $a$s.role = 'admin'$a$, $a$s.role in ('admin','prefect','secretary')$a$);
select pg_temp.patch('public.colombe_suggestions()', 'b.school_id = a.school_id where a.user_id = v', $a$b.school_id = a.school_id where a.role <> 'former' and b.role <> 'former' and a.user_id = v$a$);
-- Une cote dont seul le numéro d'élève change n'est pas une correction.
select pg_temp.patch('private.guard_mark()', 'begin', $a$begin
  if tg_op = 'UPDATE' and (new.status, new.score, new.comment) is not distinct from (old.status, old.score, old.comment) then return new; end if;$a$);
-- La caisse, les résultats, la discipline et les inscriptions suivent les permissions.
select pg_temp.patch('public.colombe_create_fee(uuid,uuid,text,numeric,text,date)', $a$private.school_role(p_school, array['admin'])$a$, $a$private.school_can(p_school, 'fees.manage', null)$a$);
select pg_temp.patch('public.colombe_cancel_fee(uuid)', $a$private.school_role(s, array['admin'])$a$, $a$private.school_can(s, 'fees.manage', null)$a$);
select pg_temp.patch('public.colombe_cancel_fee_payment(uuid)', $a$private.school_role(s, array['admin'])$a$, $a$private.school_can(s, 'fees.manage', null)$a$);
select pg_temp.patch('public.colombe_record_fee_payment(uuid,uuid,uuid,numeric,text)', $a$private.school_role(f.school_id, array['admin'])$a$, $a$private.school_can(f.school_id, 'fees.manage', null)$a$);
select pg_temp.patch('private.sees_fee(uuid,uuid)', $a$private.school_role(s, array['admin'])$a$, $a$private.school_can(s, 'fees.manage', null)$a$);
select pg_temp.patch('private.sees_fee_payment(uuid,uuid)', $a$private.school_role(s, array['admin'])$a$, $a$private.school_can(s, 'fees.manage', null)$a$);
select pg_temp.patch('private.sees_results(uuid,uuid)', 'or private.is_head(s, c)', $a$or private.is_head(s, c) or private.school_can(s, 'results.view', c)$a$);
select pg_temp.patch('public.colombe_school_desk(uuid)', 'chef or private.is_head(p_school, k.id)', 'private.sees_results(p_school, k.id)');
select pg_temp.patch('public.colombe_school_desk(uuid)', $a$private.school_role(p_school, array['teacher'])$a$, 'private.school_staff(p_school)');
select pg_temp.patch('public.colombe_student_marks(uuid,uuid)', 'private.child_staff(p_school, p_student)', $a$private.child_staff(p_school, p_student) or private.school_can(p_school, 'results.view', null)$a$);
select pg_temp.patch('public.colombe_add_student_note(uuid,uuid,uuid,text,text,text)', 'not private.child_staff(p_school, p_student)', $a$not (private.child_staff(p_school, p_student) or private.school_can(p_school, 'discipline.write', null))$a$);
select pg_temp.patch('public.colombe_review_child(uuid,boolean,uuid)', $a$private.school_role(l.school_id, array['admin'])$a$, $a$private.school_can(l.school_id, 'pupils.manage', null)$a$);
select pg_temp.patch('private.school_photo_access(uuid,uuid,boolean)', $a$private.school_role(p_school, array['admin'])$a$, $a$private.school_can(p_school, 'pupils.manage', null)$a$);
-- Une photo prise avant le compte garde son ancienne adresse.
select pg_temp.patch('private.school_photo_file(text,boolean)', $a$split_part(p_path, '/', 2)::uuid, p_write)$a$,
  $a$coalesce((select user_id from public.school_memberships where school_id = split_part(p_path, '/', 1)::uuid and former_id = split_part(p_path, '/', 2)::uuid), split_part(p_path, '/', 2)::uuid), p_write)$a$);

alter policy membership_read on public.school_memberships using ((user_id = (select auth.uid()) and role <> 'former') or private.school_role(school_id, array['admin']));
create policy staff_reads_classes on public.school_classes for select to authenticated using (private.school_staff(school_id));
create policy staff_reads_enrollments on public.school_enrollments for select to authenticated using (
  private.school_staff(school_id) and not private.school_role(school_id, array['teacher']));
create policy staff_reads_requests on public.school_membership_requests for select to authenticated using (private.school_can(school_id, 'pupils.manage', null));
create policy staff_reads_parents on public.school_parent_links for select to authenticated using (private.school_can(school_id, 'pupils.manage', null));
create policy staff_reads_reports on public.school_report_cards for select to authenticated using (published and private.school_can(school_id, 'results.view', class_id));
create policy staff_reads_notes on public.school_student_notes for select to authenticated using (private.school_can(school_id, 'discipline.write', null));

-- 3. L'identité de l'école -----------------------------------------------------------
alter table public.schools
  add column phone text not null default '' check (char_length(phone) <= 40),
  add column email text not null default '' check (char_length(email) <= 160),
  add column motto text not null default '' check (char_length(motto) <= 160),
  add column approval text not null default '' check (char_length(approval) <= 80),
  add column logo_path text, add column stamp_path text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('school-brand', 'school-brand', false, 1048576, array['image/jpeg','image/png']) on conflict (id) do nothing;
-- école/logo-nombre.png ou école/cachet-nombre.png. Le cachet reste à la direction.
create function private.brand_file(p_path text, p_write boolean) returns boolean language plpgsql stable security definer set search_path = '' as $$
begin
  if p_path !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/(logo|cachet)-[0-9]{10,17}\.(png|jpg)$' then return false; end if;
  return (not p_write and split_part(p_path, '/', 2) like 'logo-%') or private.school_role(split_part(p_path, '/', 1)::uuid, array['admin']);
end $$;
create policy school_brand_read on storage.objects for select to authenticated using (bucket_id = 'school-brand' and private.brand_file(name, false));
create policy school_brand_insert on storage.objects for insert to authenticated with check (bucket_id = 'school-brand' and private.brand_file(name, true));
create policy school_brand_delete on storage.objects for delete to authenticated using (bucket_id = 'school-brand' and private.brand_file(name, true));

create function public.colombe_save_school(p_school uuid, p_name text, p_address text, p_phone text, p_email text, p_motto text, p_approval text) returns void
language plpgsql security definer set search_path = '' as $$
declare n text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if char_length(n) not between 2 and 180 or char_length(coalesce(p_address, '')) > 300 or char_length(coalesce(p_phone, '')) > 40 or char_length(coalesce(p_email, '')) > 160
    or char_length(coalesce(p_motto, '')) > 160 or char_length(coalesce(p_approval, '')) > 80 then raise exception 'school_invalid' using errcode = '22023'; end if;
  update public.schools set name = n, address = btrim(coalesce(p_address, '')), phone = btrim(coalesce(p_phone, '')), email = btrim(coalesce(p_email, '')),
    motto = btrim(coalesce(p_motto, '')), approval = btrim(coalesce(p_approval, '')) where id = p_school;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'school.changed', p_school::text);
end $$;
create function public.colombe_school_brand(p_school uuid, p_kind text, p_path text) returns text language plpgsql security definer set search_path = '' as $$
declare vieux text;
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_kind is null or p_kind not in ('logo','cachet') or (p_path is not null and (p_path not like p_school || '/' || p_kind || '-%' or not private.brand_file(p_path, true)
    or not exists (select 1 from storage.objects where bucket_id = 'school-brand' and name = p_path))) then raise exception 'brand_invalid' using errcode = '22023'; end if;
  select case p_kind when 'logo' then logo_path else stamp_path end into vieux from public.schools where id = p_school for update;
  if p_kind = 'logo' then update public.schools set logo_path = p_path where id = p_school; else update public.schools set stamp_path = p_path where id = p_school; end if;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'school.brand', p_kind);
  return case when vieux is distinct from p_path then vieux end;
end $$;

-- 4. Le registre ------------------------------------------------------------------------
-- Toute l'équipe voit les noms ; le matricule, le sexe et la naissance restent à ceux qui inscrivent.
create function public.colombe_school_people(p_school uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare plein boolean := private.school_can(p_school, 'pupils.manage', null); large boolean;
begin
  if not private.school_staff(p_school) then raise exception 'Forbidden' using errcode = '42501'; end if;
  large := plein or private.school_role(p_school, array['admin','prefect','secretary','cashier','supervisor']);
  return jsonb_build_object('manage', plein, 'admin', private.school_role(p_school, array['admin']), 'people', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', m.user_id, 'name', private.school_name_of(p_school, m.user_id), 'role', m.role, 'account', m.account, 'since', m.created_at,
      'number', case when plein then m.number end, 'sex', case when plein then m.sex end, 'born_on', case when plein then m.born_on end,
      'left_at', m.left_at, 'left_reason', case when plein then m.left_reason end, 'left_role', m.left_role,
      'classes', (select coalesce(jsonb_agg(e.class_id), '[]'::jsonb) from public.school_enrollments e where e.school_id = p_school and e.user_id = m.user_id))
      order by lower(private.school_name_of(p_school, m.user_id))), '[]'::jsonb)
    from public.school_memberships m where m.school_id = p_school and (large and (plein or m.role <> 'former') or m.role not in ('student','parent','former')
      or (m.role = 'student' and private.teaches_student(p_school, m.user_id)))));
end $$;

create function private.next_number(s uuid) returns text language plpgsql security definer set search_path = '' as $$
declare an text := to_char(private.school_today(s), 'YY'); n integer;
begin
  select coalesce(max(substr(number, 4)::integer), 0) + 1 into n from public.school_memberships where school_id = s and number ~ ('^' || an || '-[0-9]{4,6}$');
  return an || '-' || lpad(n::text, 4, '0');
end $$;
create function public.colombe_add_pupils(p_class uuid, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare s uuid; x record; u uuid; n text; num text; ajoutes integer := 0; deja text[] := '{}';
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_can(s, 'pupils.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 300 then raise exception 'pupils_invalid' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(s::text, 14));
  for x in select r from jsonb_array_elements(p_rows) r loop
    n := regexp_replace(btrim(coalesce(x.r ->> 'name', '')), '\s+', ' ', 'g'); num := nullif(btrim(coalesce(x.r ->> 'number', '')), '');
    if char_length(n) not between 2 and 120 then raise exception 'name_invalid' using errcode = '22023'; end if;
    if exists (select 1 from public.school_enrollments e where e.school_id = s and e.class_id = p_class and lower(private.school_name_of(s, e.user_id)) = lower(n)) then
      deja := deja || n;
      continue;
    end if;
    if num is not null and exists (select 1 from public.school_memberships where school_id = s and lower(number) = lower(num)) then raise exception 'number_taken' using errcode = '23505'; end if;
    u := gen_random_uuid();
    insert into public.school_memberships (school_id, user_id, role, account, registry_name, number, sex, born_on)
      values (s, u, 'student', false, n, coalesce(num, private.next_number(s)), nullif(x.r ->> 'sex', ''), nullif(x.r ->> 'born_on', '')::date);
    insert into public.school_enrollments (school_id, class_id, user_id) values (s, p_class, u);
    ajoutes := ajoutes + 1;
  end loop;
  return jsonb_build_object('added', ajoutes, 'already', to_jsonb(deja));
end $$;
create function public.colombe_save_pupil(p_school uuid, p_user uuid, p_name text, p_number text, p_sex text, p_born date) returns void language plpgsql security definer set search_path = '' as $$
declare n text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'); num text := nullif(btrim(coalesce(p_number, '')), '');
begin
  if not private.school_can(p_school, 'pupils.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if char_length(n) not between 2 and 120 then raise exception 'name_invalid' using errcode = '22023'; end if;
  if num is not null and exists (select 1 from public.school_memberships where school_id = p_school and user_id <> p_user and lower(number) = lower(num)) then raise exception 'number_taken' using errcode = '23505'; end if;
  update public.school_memberships set registry_name = n, number = num, sex = nullif(p_sex, ''), born_on = p_born where school_id = p_school and user_id = p_user and role = 'student';
  if not found then raise exception 'student_invalid' using errcode = '22023'; end if;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'pupil.changed', p_user::text);
end $$;
-- Changer de classe, en ajouter une, en quitter une ; ou revenir après un départ.
create function public.colombe_move_pupil(p_school uuid, p_user uuid, p_from uuid, p_to uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.school_can(p_school, 'pupils.manage', null) or (p_from is null and p_to is null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_to is not null and not exists (select 1 from public.school_classes where id = p_to and school_id = p_school) then raise exception 'class_invalid' using errcode = '22023'; end if;
  if p_to is not null then
    update public.school_memberships set role = 'student', left_at = null, left_reason = null, left_role = null where school_id = p_school and user_id = p_user and role = 'former' and left_role = 'student';
  end if;
  if not private.is_student(p_school, p_user) then raise exception 'student_invalid' using errcode = '22023'; end if;
  if p_from is not null then delete from public.school_enrollments where school_id = p_school and class_id = p_from and user_id = p_user; end if;
  if p_to is not null then insert into public.school_enrollments (school_id, class_id, user_id) values (p_school, p_to, p_user) on conflict do nothing; end if;
end $$;
-- Un départ ferme tous les accès, sans rien effacer de ce qui a été fait.
create function public.colombe_leave_school(p_school uuid, p_user uuid, p_reason text default '') returns void language plpgsql security definer set search_path = '' as $$
declare r text; l record;
begin
  select role into r from public.school_memberships where school_id = p_school and user_id = p_user for update;
  if r is null or r in ('former','parent') or not (private.school_role(p_school, array['admin']) or (r = 'student' and private.school_can(p_school, 'pupils.manage', null))) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if r = 'admin' and not exists (select 1 from public.school_memberships where school_id = p_school and role = 'admin' and user_id <> p_user) then raise exception 'last_admin' using errcode = '42501'; end if;
  delete from public.school_enrollments where school_id = p_school and user_id = p_user;
  delete from public.school_teacher_assignments where school_id = p_school and user_id = p_user;
  delete from public.school_member_permissions where school_id = p_school and user_id = p_user;
  delete from private.school_codes where school_id = p_school and pupil_id = p_user;
  update public.school_classes set head_teacher_id = null where school_id = p_school and head_teacher_id = p_user;
  for l in select id, parent_id from public.school_parent_links where school_id = p_school and student_id = p_user and status = 'accepted' loop
    update public.school_parent_links set status = 'removed' where id = l.id;
    perform private.drop_parent_membership(p_school, l.parent_id);
  end loop;
  update public.school_memberships set role = 'former', left_role = r, left_at = now(), left_reason = left(btrim(coalesce(p_reason, '')), 200) where school_id = p_school and user_id = p_user;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'member.left', p_user::text);
end $$;
create function public.colombe_set_role(p_school uuid, p_user uuid, p_role text) returns void language plpgsql security definer set search_path = '' as $$
declare r text;
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select role into r from public.school_memberships where school_id = p_school and user_id = p_user for update;
  if r is null or r in ('student','parent','former') or p_role is null or p_role not in ('admin','teacher','prefect','secretary','cashier','supervisor') then raise exception 'role_invalid' using errcode = '22023'; end if;
  if r = p_role then return; end if;
  if r = 'admin' and not exists (select 1 from public.school_memberships where school_id = p_school and role = 'admin' and user_id <> p_user) then raise exception 'last_admin' using errcode = '42501'; end if;
  if r = 'teacher' then
    delete from public.school_teacher_assignments where school_id = p_school and user_id = p_user;
    update public.school_classes set head_teacher_id = null where school_id = p_school and head_teacher_id = p_user;
  end if;
  delete from public.school_member_permissions where school_id = p_school and user_id = p_user;
  update public.school_memberships set role = p_role where school_id = p_school and user_id = p_user;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'member.role', p_user::text || ' ' || p_role);
end $$;

-- 5. Les codes : un pour l'élève, un pour ses parents ----------------------------------------
create table private.school_codes (
  school_id uuid not null,
  pupil_id uuid not null,
  kind text not null check (kind in ('pupil','parent')),
  code text not null unique,
  created_at timestamptz not null default now(),
  primary key (school_id, pupil_id, kind),
  foreign key (school_id, pupil_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
alter table private.school_codes enable row level security;
revoke all on private.school_codes from public, anon, authenticated;
alter table private.phone_actions drop constraint phone_actions_kind_check;
alter table private.phone_actions add constraint phone_actions_kind_check check (kind in ('mine', 'contact', 'import', 'email', 'code'));
create function private.school_code(s uuid, p uuid, k text) returns text language plpgsql security definer set search_path = '' as $$
declare t text; lettres text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
begin
  select code into t from private.school_codes where school_id = s and pupil_id = p and kind = k;
  while t is null loop
    select string_agg(substr(lettres, 1 + get_byte(decode(replace(gen_random_uuid()::text, '-', ''), 'hex'), i) % 31, 1), '' order by i) into t from unnest(array[0,1,2,3,4,5,7,9,10,11]) i;
    begin
      insert into private.school_codes (school_id, pupil_id, kind, code) values (s, p, k, t);
    exception when unique_violation then t := null;
    end;
  end loop;
  return t;
end $$;
create function public.colombe_pupil_codes(p_school uuid, p_users uuid[], p_renew boolean default false) returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.school_can(p_school, 'pupils.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if coalesce(cardinality(p_users), 0) not between 1 and 300 then raise exception 'pupils_invalid' using errcode = '22023'; end if;
  if p_renew then delete from private.school_codes where school_id = p_school and pupil_id = any (p_users); end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', private.school_name_of(p_school, m.user_id), 'number', m.number,
      'pupil', case when not m.account then private.school_code(p_school, m.user_id, 'pupil') end, 'parent', private.school_code(p_school, m.user_id, 'parent'))
      order by lower(private.school_name_of(p_school, m.user_id))), '[]'::jsonb)
    from public.school_memberships m where m.school_id = p_school and m.user_id = any (p_users) and m.role = 'student');
end $$;
-- La fiche du registre devient le compte de l'élève : toutes ses notes le suivent.
create function private.give_file(s uuid, p_file uuid, p_user uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.school_memberships where school_id = s and user_id = p_file and role = 'student' and not account) then raise exception 'code_unknown' using errcode = '22023'; end if;
  if exists (select 1 from public.school_memberships where school_id = s and user_id = p_user) then raise exception 'already_member' using errcode = '23505'; end if;
  update public.school_mark_history set student_id = p_user where school_id = s and student_id = p_file;
  update public.school_memberships set user_id = p_user, account = true, former_id = p_file where school_id = s and user_id = p_file;
  delete from private.school_codes where school_id = s and pupil_id = p_user and kind = 'pupil';
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'pupil.account', p_user::text);
end $$;
create function public.colombe_use_code(p_code text, p_relation text default 'guardian') returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c private.school_codes; nom text;
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  perform private.phone_limit(v, 'code', 20);
  select * into c from private.school_codes where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')) for update;
  if c.code is null then return jsonb_build_object('error', 'code_unknown'); end if;
  nom := private.school_name_of(c.school_id, c.pupil_id);
  if c.kind = 'pupil' then
    perform private.give_file(c.school_id, c.pupil_id, v);
    update public.school_membership_requests set status = 'accepted' where school_id = c.school_id and user_id = v and status = 'pending';
  else
    if exists (select 1 from public.school_memberships where school_id = c.school_id and user_id = v and role = 'student') then raise exception 'student_cannot_be_parent' using errcode = '42501'; end if;
    if p_relation is null or p_relation not in ('mother','father','guardian') then raise exception 'child_request_invalid' using errcode = '22023'; end if;
    if exists (select 1 from public.school_parent_links where school_id = c.school_id and parent_id = v and student_id = c.pupil_id and status = 'accepted') then raise exception 'already_linked' using errcode = '23505'; end if;
    if (select count(*) from public.school_parent_links where school_id = c.school_id and student_id = c.pupil_id and status = 'accepted') >= 4 then raise exception 'too_many_parents' using errcode = 'P0001'; end if;
    insert into public.school_memberships (school_id, user_id, role) values (c.school_id, v, 'parent')
      on conflict (school_id, user_id) do update set role = 'parent', left_at = null, left_reason = null, left_role = null where public.school_memberships.role = 'former';
    insert into public.school_parent_links (school_id, parent_id, student_id, child_name, child_class, relation, status, reviewed_at)
      values (c.school_id, v, c.pupil_id, nom, '', p_relation, 'accepted', now());
    perform private.notify(a, 'requests', 'Un parent a utilisé son code', private.person(v) || ' · ' || nom, jsonb_build_object('page', 'school', 'school', c.school_id)) from private.school_admins(c.school_id) a;
    insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, c.school_id, 'parent.code', c.pupil_id::text);
  end if;
  return jsonb_build_object('kind', c.kind, 'school', c.school_id, 'school_name', (select name from public.schools where id = c.school_id), 'name', nom);
end $$;

-- 6. Les demandes : on peut redemander, et relier la demande à une fiche ------------------------
create or replace function public.colombe_request_school(p_school uuid, p_class uuid default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r uuid;
begin
  if exists (select 1 from public.school_memberships where school_id = p_school and user_id = v and role not in ('parent','former')) then raise exception 'Forbidden' using errcode = '42501'; end if;
  perform private.phone_limit(v, 'code', 20);
  insert into public.school_membership_requests as q (school_id, user_id, class_id) values (p_school, v, p_class)
    on conflict (school_id, user_id) do update set status = 'pending', class_id = excluded.class_id, reviewed_by = null, created_at = now() where q.status <> 'pending'
    returning id into r;
  if r is null then raise exception 'request_exists' using errcode = '23505'; end if;
  return r;
end $$;
select pg_temp.patch('private.notice_membership()', $a$if tg_op = 'INSERT' then$a$, $a$if tg_op = 'INSERT' or (new.status = 'pending' and old.status <> 'pending') then$a$);
drop function public.colombe_review_request(uuid, boolean, text);
create function public.colombe_review_request(p_request uuid, p_accept boolean, p_role text default 'student', p_pupil uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.school_membership_requests; chef boolean;
begin
  select * into r from public.school_membership_requests where id = p_request for update;
  chef := r.id is not null and private.school_role(r.school_id, array['admin']);
  if r.id is null or not (chef or (private.school_can(r.school_id, 'pupils.manage', null) and (not p_accept or p_role = 'student'))) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if r.status <> 'pending' or p_accept is null or p_role not in ('student','teacher','admin','prefect','secretary','cashier','supervisor') then raise exception 'Invalid request'; end if;
  if p_accept and p_role = 'student' and p_pupil is not null then
    perform private.give_file(r.school_id, p_pupil, r.user_id);
  elsif p_accept then
    if p_role = 'student' and exists (select 1 from public.school_memberships where school_id = r.school_id and user_id = r.user_id and role = 'parent') then
      raise exception 'parent_cannot_be_student' using errcode = '22023';
    end if;
    insert into public.school_memberships as m (school_id, user_id, role, number) values (r.school_id, r.user_id, p_role, case when p_role = 'student' then private.next_number(r.school_id) end)
      on conflict (school_id, user_id) do update set role = excluded.role, number = coalesce(m.number, excluded.number), left_at = null, left_reason = null, left_role = null where m.role in ('parent','former');
    if p_role = 'student' and r.class_id is not null then
      insert into public.school_enrollments (school_id, class_id, user_id) values (r.school_id, r.class_id, r.user_id) on conflict do nothing;
    end if;
  end if;
  update public.school_membership_requests set status = case when p_accept then 'accepted' else 'refused' end, reviewed_by = auth.uid() where id = p_request;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id)
    values (auth.uid(), r.school_id, case when p_accept then 'membership.accepted' else 'membership.refused' end, p_request::text);
end $$;

-- 7. Accès --------------------------------------------------------------------------------
alter table public.school_class_moves enable row level security;
revoke all on public.school_class_moves from public, anon, authenticated;
grant select on public.school_class_moves to authenticated;
create policy class_moves_read on public.school_class_moves for select to authenticated using (private.school_can(school_id, 'pupils.manage', null) or user_id = (select auth.uid()));
revoke all on function private.check_member_account(), private.check_enrolled(), private.keep_class_move(), private.next_number(uuid), private.school_code(uuid, uuid, text),
  private.give_file(uuid, uuid, uuid), private.school_staff(uuid), private.brand_file(text, boolean) from public, anon, authenticated;
grant execute on function private.school_staff(uuid), private.brand_file(text, boolean) to authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_save_school(uuid,text,text,text,text,text,text)','colombe_school_brand(uuid,text,text)','colombe_school_people(uuid)','colombe_add_pupils(uuid,jsonb)',
    'colombe_save_pupil(uuid,uuid,text,text,text,date)','colombe_move_pupil(uuid,uuid,uuid,uuid)','colombe_leave_school(uuid,uuid,text)','colombe_set_role(uuid,uuid,text)',
    'colombe_pupil_codes(uuid,uuid[],boolean)','colombe_use_code(text,text)','colombe_review_request(uuid,boolean,text,uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
commit;
