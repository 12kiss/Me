-- La photo d'école d'un élève : demandée après l'admission, imprimée sur le bulletin.
-- Elle est privée : l'élève, ses parents reliés, ses enseignants et la direction. Elle ne
-- remplace pas la photo de profil, que tout le monde peut voir.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('school-photos', 'school-photos', false, 1048576, array['image/jpeg']) on conflict (id) do nothing;

create table public.school_photos (
  school_id uuid not null references public.schools(id) on delete cascade,
  student_id uuid not null references auth.users(id) on delete cascade,
  path text not null unique,
  added_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (school_id, student_id)
);
alter table public.school_photos enable row level security;
-- La photo du jour de la publication reste sur le bulletin, même si l'élève en change ensuite.
alter table public.school_report_cards add column photo_path text;

create function private.school_photo_access(p_school uuid, p_student uuid, p_write boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_memberships where school_id = p_school and user_id = p_student and role = 'student')
    and (p_student = (select auth.uid()) or private.parent_of(p_school, p_student) or private.school_role(p_school, array['admin'])
      or (not p_write and private.teaches_student(p_school, p_student)))
$$;
-- école/élève/nombre.jpg, et rien d'autre.
create function private.school_photo_file(p_path text, p_write boolean) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_path !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9]{10,17}\.jpg$' then return false; end if;
  return private.school_photo_access(split_part(p_path, '/', 1)::uuid, split_part(p_path, '/', 2)::uuid, p_write);
end $$;
create function private.school_photo_used(p_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_photos where path = p_path) or exists (select 1 from public.school_report_cards where photo_path = p_path)
$$;

create policy school_photos_read on public.school_photos for select to authenticated using (private.school_photo_access(school_id, student_id, false));
revoke all on public.school_photos from public, anon, authenticated;
grant select on public.school_photos to authenticated;
create policy school_photo_read on storage.objects for select to authenticated using (bucket_id = 'school-photos' and private.school_photo_file(name, false));
create policy school_photo_insert on storage.objects for insert to authenticated with check (bucket_id = 'school-photos' and private.school_photo_file(name, true));
create policy school_photo_delete on storage.objects for delete to authenticated using (bucket_id = 'school-photos' and private.school_photo_file(name, true) and not private.school_photo_used(name));

-- Choisit la photo déjà envoyée. Rend l'ancienne quand plus rien ne s'en sert, pour l'effacer.
create function public.colombe_school_photo(p_path text) returns text
language plpgsql security definer set search_path = '' as $$
declare v_school uuid; v_student uuid; v_old text;
begin
  perform private.require_user();
  if not private.school_photo_file(p_path, true) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'school-photos' and name = p_path) then raise exception 'photo_missing' using errcode = '22023'; end if;
  v_school := split_part(p_path, '/', 1)::uuid; v_student := split_part(p_path, '/', 2)::uuid;
  select path into v_old from public.school_photos where school_id = v_school and student_id = v_student for update;
  insert into public.school_photos(school_id, student_id, path, added_by) values (v_school, v_student, p_path, (select auth.uid()))
    on conflict (school_id, student_id) do update set path = excluded.path, added_by = excluded.added_by, updated_at = now();
  -- Un bulletin publié avant la photo la reçoit maintenant.
  update public.school_report_cards set photo_path = p_path where school_id = v_school and student_id = v_student and photo_path is null;
  return case when v_old is not null and v_old <> p_path and not private.school_photo_used(v_old) then v_old end;
end $$;

create function private.report_photo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.published and (tg_op = 'INSERT' or new.validated_at is distinct from old.validated_at) then
    new.photo_path := coalesce((select path from public.school_photos where school_id = new.school_id and student_id = new.student_id), new.photo_path);
  end if;
  return new;
end $$;
create trigger report_photo before insert or update on public.school_report_cards for each row execute function private.report_photo();

-- Compte effacé : toutes ses photos d'école disparaissent, même des anciens bulletins.
create function public.colombe_purge_school_photos(p_user uuid) returns setof text
language plpgsql security definer set search_path = '' as $$
begin
  update public.school_report_cards set photo_path = null where student_id = p_user and photo_path is not null;
  delete from public.school_photos where student_id = p_user;
  return query select o.name::text from storage.objects o where o.bucket_id = 'school-photos' and split_part(o.name, '/', 2) = p_user::text;
end $$;

revoke all on function private.school_photo_access(uuid, uuid, boolean), private.school_photo_file(text, boolean), private.school_photo_used(text), private.report_photo(),
  public.colombe_school_photo(text), public.colombe_purge_school_photos(uuid) from public, anon, authenticated;
grant execute on function private.school_photo_access(uuid, uuid, boolean), private.school_photo_file(text, boolean), private.school_photo_used(text), public.colombe_school_photo(text) to authenticated;
grant execute on function public.colombe_purge_school_photos(uuid) to service_role;
