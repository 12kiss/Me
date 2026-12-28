-- Université : facultés, cours, modules, leçons, progression, canal par cours,
-- permissions, bibliothèque et journal que personne ne peut modifier.
-- Rien n'est effacé : les classes, devoirs, notes et messages restent comme avant.
begin;

-- 1. Entités ---------------------------------------------------------------
create table public.school_faculties (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  name text not null check (char_length(name) between 1 and 120),
  about text not null default '' check (char_length(about) <= 1000),
  created_at timestamptz not null default now(),
  unique (school_id, id), unique (school_id, name)
);
alter table public.school_classes add column faculty_id uuid;
alter table public.school_classes add constraint school_classes_faculty
  foreign key (school_id, faculty_id) references public.school_faculties(school_id, id) on delete set null (faculty_id);
create index on public.school_classes(school_id, faculty_id);

create table public.school_courses (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  class_id uuid not null,
  subject_id uuid not null,
  title text not null check (char_length(title) between 1 and 180),
  about text not null default '' check (char_length(about) <= 4000),
  credits numeric(5,1) check (credits > 0),
  published boolean not null default false,
  created_by uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id),
  unique (school_id, id), unique (school_id, class_id, subject_id, title)
);
create index on public.school_courses(school_id, subject_id);
create index on public.school_courses(created_by);
create table public.school_modules (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  course_id uuid not null,
  title text not null check (char_length(title) between 1 and 180),
  position integer not null default 0,
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete cascade,
  unique (school_id, id)
);
create index on public.school_modules(school_id, course_id, position);
create table public.school_lessons (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  module_id uuid not null,
  title text not null check (char_length(title) between 1 and 180),
  body text not null default '' check (char_length(body) <= 60000),
  resource_url text check (resource_url ~ '^https://'),
  object_path text check (object_path like school_id::text || '/' || id::text || '/%'),
  minutes integer check (minutes between 1 and 600),
  position integer not null default 0,
  published boolean not null default false,
  created_at timestamptz not null default now(),
  foreign key (school_id, module_id) references public.school_modules(school_id, id) on delete cascade,
  unique (school_id, id)
);
create index on public.school_lessons(school_id, module_id, position);
create table public.school_lesson_progress (
  school_id uuid not null,
  lesson_id uuid not null,
  student_id uuid not null,
  completed_at timestamptz not null default now(),
  primary key (lesson_id, student_id),
  foreign key (school_id, lesson_id) references public.school_lessons(school_id, id) on delete cascade,
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on delete cascade
);
create index on public.school_lesson_progress(school_id, student_id);

-- Un devoir peut appartenir à un cours et avoir un nombre de remises limité.
alter table public.school_items add column course_id uuid,
  add column max_attempts smallint check (max_attempts between 1 and 20);
alter table public.school_items add constraint school_items_course
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete set null (course_id);
create index on public.school_items(school_id, course_id);
alter table public.school_submissions add column attempts smallint not null default 1;

-- Le canal d'un cours existe dès que le cours existe.
create table public.school_course_messages (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  course_id uuid not null,
  sender_id uuid not null default auth.uid() references auth.users(id),
  body text not null check (char_length(body) between 1 and 5000),
  created_at timestamptz not null default now(),
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete cascade
);
create index on public.school_course_messages(school_id, course_id, created_at desc);
create index on public.school_course_messages(sender_id, created_at);
create table public.school_course_reads (
  school_id uuid not null,
  course_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  last_read_at timestamptz not null default now(),
  primary key (course_id, user_id),
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete cascade
);
create index on public.school_course_reads(user_id);

-- Bibliothèque : chaque document dit qui peut l'ouvrir.
create table public.school_library (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  title text not null check (char_length(title) between 1 and 180),
  author text not null default '' check (char_length(author) <= 180),
  about text not null default '' check (char_length(about) <= 2000),
  kind text not null default 'book' check (kind in ('book','article','thesis','video','other')),
  resource_url text check (resource_url ~ '^https://'),
  object_path text check (object_path like school_id::text || '/' || id::text || '/%'),
  audience text not null default 'school' check (audience in ('school','faculty','class')),
  faculty_id uuid,
  class_id uuid,
  published boolean not null default false,
  created_by uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  check ((audience = 'faculty') = (faculty_id is not null) and (audience = 'class') = (class_id is not null)),
  foreign key (school_id, faculty_id) references public.school_faculties(school_id, id),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  unique (school_id, id)
);
create index on public.school_library(school_id, faculty_id);
create index on public.school_library(school_id, class_id);
create index on public.school_library(created_by);
create table public.school_library_opens (
  school_id uuid not null,
  document_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  opens integer not null default 1,
  last_opened_at timestamptz not null default now(),
  primary key (document_id, user_id),
  foreign key (school_id, document_id) references public.school_library(school_id, id) on delete cascade
);
create index on public.school_library_opens(user_id);

-- 2. Permissions : ce que donne un rôle, puis les exceptions par personne --
create table public.school_permissions (
  code text primary key check (code ~ '^[a-z]+\.[a-z]+$'),
  label text not null
);
create table public.school_role_permissions (
  role text not null check (role in ('teacher','student','parent')),
  permission text not null references public.school_permissions(code),
  scope text not null check (scope in ('school','class')),
  primary key (role, permission)
);
create index on public.school_role_permissions(permission);
create table public.school_member_permissions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  user_id uuid not null,
  permission text not null references public.school_permissions(code),
  allowed boolean not null,
  faculty_id uuid,
  class_id uuid,
  granted_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  check (faculty_id is null or class_id is null),
  foreign key (school_id, user_id) references public.school_memberships(school_id, user_id) on delete cascade,
  foreign key (school_id, faculty_id) references public.school_faculties(school_id, id) on delete cascade,
  foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade,
  unique nulls not distinct (school_id, user_id, permission, faculty_id, class_id)
);
create index on public.school_member_permissions(permission);
create index on public.school_member_permissions(granted_by);
insert into public.school_permissions(code, label) values
  ('content.publish','Publier leçons, devoirs et annonces'), ('courses.manage','Gérer les cours et les modules'),
  ('grades.write','Corriger et noter'), ('attendance.write','Faire l’appel'),
  ('library.manage','Gérer la bibliothèque'), ('library.read','Lire la bibliothèque'), ('channel.post','Écrire dans le canal d’un cours');
insert into public.school_role_permissions(role, permission, scope) values
  ('teacher','content.publish','class'), ('teacher','courses.manage','class'), ('teacher','grades.write','class'),
  ('teacher','attendance.write','class'), ('teacher','library.manage','class'), ('teacher','library.read','school'),
  ('teacher','channel.post','class'), ('student','library.read','school'), ('student','channel.post','class');

create function private.permission_covers(s uuid, g public.school_member_permissions, c uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select (g.class_id is null and g.faculty_id is null) or g.class_id = c
    or exists (select 1 from public.school_classes k where k.school_id = s and k.id = c and k.faculty_id = g.faculty_id)
$$;
-- La direction peut tout. Un refus passe avant un accord, un accord passe avant le rôle.
create function private.school_can(s uuid, p text, c uuid, subject uuid default null) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_active(s) and exists (
    select 1 from public.school_memberships m left join public.school_role_permissions r on r.role = m.role and r.permission = p
    where m.school_id = s and m.user_id = (select auth.uid()) and m.role <> 'admin'
      and not exists (select 1 from public.school_member_permissions g where g.school_id = s and g.user_id = m.user_id
        and g.permission = p and not g.allowed and private.permission_covers(s, g, c))
      and (r.scope = 'school'
        or (r.scope = 'class' and m.role = 'teacher' and private.school_teaches(s, c, subject))
        or (r.scope = 'class' and m.role = 'student' and exists (select 1 from public.school_enrollments e
          where e.school_id = s and e.class_id = c and e.user_id = m.user_id))
        or (m.role = 'teacher' and exists (select 1 from public.school_member_permissions g where g.school_id = s
          and g.user_id = m.user_id and g.permission = p and g.allowed and private.permission_covers(s, g, c))))))
$$;
create or replace function private.school_edit_item(s uuid, c uuid, subject uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_can(s, 'content.publish', c, subject)
$$;
create or replace function private.can_grade(s uuid, i uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_items x where x.school_id = s and x.id = i
    and private.school_can(s, 'grades.write', x.class_id, x.subject_id))
$$;
alter policy attendance_write on public.school_attendance
  using (private.school_can(school_id, 'attendance.write', class_id))
  with check (private.school_can(school_id, 'attendance.write', class_id));

-- 3. Qui voit quoi ----------------------------------------------------------
create function private.course_edit(s uuid, p_course uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_courses c where c.school_id = s and c.id = p_course
    and private.school_can(s, 'courses.manage', c.class_id, c.subject_id))
$$;
create function private.course_joined(s uuid, p_course uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_courses c where c.school_id = s and c.id = p_course
    and c.published and private.school_class_access(s, c.class_id, c.subject_id))
$$;
create function private.course_sees(s uuid, p_course uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.course_joined(s, p_course) or private.course_edit(s, p_course)
    or exists (select 1 from public.school_courses c where c.school_id = s and c.id = p_course and c.published
      and private.school_active(s) and private.parent_in_class(s, c.class_id))
$$;
create function private.module_course(s uuid, p_module uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select course_id from public.school_modules where school_id = s and id = p_module
$$;
create function private.lesson_course(s uuid, p_lesson uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select m.course_id from public.school_lessons l join public.school_modules m on m.id = l.module_id
  where l.school_id = s and l.id = p_lesson
$$;
create function private.can_complete(s uuid, p_lesson uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['student'])
    and exists (select 1 from public.school_lessons where school_id = s and id = p_lesson and published)
    and private.course_joined(s, private.lesson_course(s, p_lesson))
$$;
create function private.can_post_course(s uuid, p_course uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.course_joined(s, p_course) and exists (select 1 from public.school_courses c
    where c.school_id = s and c.id = p_course and private.school_can(s, 'channel.post', c.class_id, c.subject_id))
$$;
create function private.library_sees(s uuid, a text, f uuid, c uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_can(s, 'library.read', null) and (a = 'school'
    or exists (select 1 from public.school_classes k where k.school_id = s and (k.id = c or k.faculty_id = f)
      and private.school_class_access(s, k.id, null))))
$$;
revoke all on function private.permission_covers(uuid, public.school_member_permissions, uuid), private.school_can(uuid, text, uuid, uuid),
  private.course_edit(uuid, uuid), private.course_joined(uuid, uuid), private.course_sees(uuid, uuid), private.module_course(uuid, uuid),
  private.lesson_course(uuid, uuid), private.can_complete(uuid, uuid), private.can_post_course(uuid, uuid),
  private.library_sees(uuid, text, uuid, uuid) from public, anon;
grant execute on function private.school_can(uuid, text, uuid, uuid), private.course_edit(uuid, uuid), private.course_joined(uuid, uuid),
  private.course_sees(uuid, uuid), private.module_course(uuid, uuid), private.lesson_course(uuid, uuid), private.can_complete(uuid, uuid),
  private.can_post_course(uuid, uuid), private.library_sees(uuid, text, uuid, uuid) to authenticated;

do $do$
declare t text;
begin
  foreach t in array array['school_faculties','school_courses','school_modules','school_lessons','school_lesson_progress','school_course_messages',
      'school_course_reads','school_library','school_library_opens','school_permissions','school_role_permissions','school_member_permissions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $do$;

grant insert, update, delete on public.school_faculties, public.school_modules to authenticated;
create policy faculties_read on public.school_faculties for select to authenticated using (private.school_member(school_id));
create policy faculties_manage on public.school_faculties for all to authenticated
  using (private.school_role(school_id, array['admin'])) with check (private.school_role(school_id, array['admin']));

grant insert (school_id, class_id, subject_id, title, about, credits, published), update (title, about, credits, published), delete on public.school_courses to authenticated;
-- La ligne est lue directement, pour qu'un cours tout juste créé soit rendu à son auteur.
create policy courses_read on public.school_courses for select to authenticated using (
  private.school_can(school_id, 'courses.manage', class_id, subject_id)
  or (published and (private.school_class_access(school_id, class_id, subject_id)
    or (private.school_active(school_id) and private.parent_in_class(school_id, class_id)))));
create policy courses_insert on public.school_courses for insert to authenticated
  with check (created_by = (select auth.uid()) and private.school_can(school_id, 'courses.manage', class_id, subject_id));
create policy courses_update on public.school_courses for update to authenticated
  using (private.school_can(school_id, 'courses.manage', class_id, subject_id))
  with check (private.school_can(school_id, 'courses.manage', class_id, subject_id));
create policy courses_delete on public.school_courses for delete to authenticated using (private.school_role(school_id, array['admin']));

create policy modules_read on public.school_modules for select to authenticated using (private.course_sees(school_id, course_id));
create policy modules_insert on public.school_modules for insert to authenticated with check (private.course_edit(school_id, course_id));
create policy modules_update on public.school_modules for update to authenticated
  using (private.course_edit(school_id, course_id)) with check (private.course_edit(school_id, course_id));
create policy modules_delete on public.school_modules for delete to authenticated using (private.course_edit(school_id, course_id));

grant insert (school_id, module_id, title, body, resource_url, minutes, position, published),
  update (title, body, resource_url, object_path, minutes, position, published), delete on public.school_lessons to authenticated;
create policy lessons_read on public.school_lessons for select to authenticated using (
  private.course_edit(school_id, private.module_course(school_id, module_id))
  or (published and private.course_sees(school_id, private.module_course(school_id, module_id))));
create policy lessons_insert on public.school_lessons for insert to authenticated
  with check (private.course_edit(school_id, private.module_course(school_id, module_id)));
create policy lessons_update on public.school_lessons for update to authenticated
  using (private.course_edit(school_id, private.module_course(school_id, module_id)))
  with check (private.course_edit(school_id, private.module_course(school_id, module_id)));
create policy lessons_delete on public.school_lessons for delete to authenticated
  using (private.course_edit(school_id, private.module_course(school_id, module_id)));

grant insert (school_id, lesson_id, student_id), delete on public.school_lesson_progress to authenticated;
create policy progress_read on public.school_lesson_progress for select to authenticated using (
  student_id = (select auth.uid()) or private.parent_of(school_id, student_id)
  or private.course_edit(school_id, private.lesson_course(school_id, lesson_id)));
create policy progress_insert on public.school_lesson_progress for insert to authenticated
  with check (student_id = (select auth.uid()) and private.can_complete(school_id, lesson_id));
create policy progress_delete on public.school_lesson_progress for delete to authenticated
  using (student_id = (select auth.uid()) and private.can_complete(school_id, lesson_id));

grant insert (school_id, course_id, sender_id, body) on public.school_course_messages to authenticated;
create policy course_messages_read on public.school_course_messages for select to authenticated using (private.course_joined(school_id, course_id));
create policy course_messages_insert on public.school_course_messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and private.can_post_course(school_id, course_id));
create policy course_reads_own on public.school_course_reads for select to authenticated using (user_id = (select auth.uid()));

grant insert (school_id, title, author, about, kind, resource_url, audience, faculty_id, class_id, published),
  update (title, author, about, kind, resource_url, object_path, published), delete on public.school_library to authenticated;
create policy library_read on public.school_library for select to authenticated using (
  private.school_can(school_id, 'library.manage', class_id)
  or (published and private.library_sees(school_id, audience, faculty_id, class_id)));
create policy library_insert on public.school_library for insert to authenticated
  with check (created_by = (select auth.uid()) and private.school_can(school_id, 'library.manage', class_id));
create policy library_update on public.school_library for update to authenticated
  using (private.school_can(school_id, 'library.manage', class_id)) with check (private.school_can(school_id, 'library.manage', class_id));
create policy library_delete on public.school_library for delete to authenticated using (private.school_can(school_id, 'library.manage', class_id));
create policy library_opens_read on public.school_library_opens for select to authenticated using (
  user_id = (select auth.uid()) or exists (select 1 from public.school_library d where d.id = document_id
    and private.school_can(d.school_id, 'library.manage', d.class_id)));

create policy permissions_read on public.school_permissions for select to authenticated using (true);
create policy role_permissions_read on public.school_role_permissions for select to authenticated using (true);
create policy member_permissions_read on public.school_member_permissions for select to authenticated
  using (user_id = (select auth.uid()) or private.school_role(school_id, array['admin']));

-- Fichiers des leçons et de la bibliothèque, dans l'espace privé de l'école.
create or replace function private.school_file_editor(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select array_length(storage.foldername(path),1) = 3
    and (storage.foldername(path))[3] = (select auth.uid())::text
    and (exists (select 1 from public.school_items i
        where i.school_id::text = (storage.foldername(path))[1] and i.id::text = (storage.foldername(path))[2]
          and private.school_edit_item(i.school_id,i.class_id,i.subject_id))
      or exists (select 1 from public.school_lessons l
        where l.school_id::text = (storage.foldername(path))[1] and l.id::text = (storage.foldername(path))[2]
          and private.course_edit(l.school_id, private.module_course(l.school_id, l.module_id)))
      or exists (select 1 from public.school_library d
        where d.school_id::text = (storage.foldername(path))[1] and d.id::text = (storage.foldername(path))[2]
          and private.school_can(d.school_id, 'library.manage', d.class_id)))
$$;
create or replace function private.school_file_reader(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.school_items i where i.object_path = path
      and (private.school_edit_item(i.school_id,i.class_id,i.subject_id)
        or (i.published and private.school_class_access(i.school_id,i.class_id,i.subject_id))
        or (i.published and private.school_active(i.school_id) and private.parent_in_class(i.school_id,i.class_id)))
  ) or exists (
    select 1 from public.school_lessons l where l.object_path = path
      and (private.course_edit(l.school_id, private.module_course(l.school_id, l.module_id))
        or (l.published and private.course_sees(l.school_id, private.module_course(l.school_id, l.module_id))))
  ) or exists (
    select 1 from public.school_library d where d.object_path = path
      and (private.school_can(d.school_id, 'library.manage', d.class_id)
        or (d.published and private.library_sees(d.school_id, d.audience, d.faculty_id, d.class_id)))
  ) or private.school_file_editor(path)
$$;

-- 4. Règles vérifiées par la base -------------------------------------------
create function private.check_item_course() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.course_id is not null and not exists (select 1 from public.school_courses c where c.id = new.course_id
      and c.school_id = new.school_id and c.class_id = new.class_id and c.subject_id = new.subject_id) then
    raise exception 'course_mismatch' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger check_item_course before insert or update of course_id, class_id, subject_id on public.school_items
  for each row execute function private.check_item_course();

create function private.count_attempt() returns trigger language plpgsql security definer set search_path = '' as $$
declare most smallint := (select max_attempts from public.school_items where id = new.item_id);
begin
  if new.answer is distinct from old.answer then
    if old.attempts >= most then raise exception 'attempts_reached' using errcode = '23514'; end if;
    new.attempts := old.attempts + 1;
    new.submitted_at := now();
  end if;
  return new;
end $$;
create trigger count_attempt before update of answer on public.school_submissions for each row execute function private.count_attempt();

create function private.limit_course_messages() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.sender_id::text, 2));
  if (select count(*) from public.school_course_messages where sender_id = new.sender_id and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'Message rate limit exceeded';
  end if;
  new.created_at := clock_timestamp();
  return new;
end $$;
create trigger limit_course_messages before insert on public.school_course_messages for each row execute function private.limit_course_messages();

create function private.push_course_message() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform private.push_to(array(select x.user_id from (
      select e.user_id from public.school_courses c join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id where c.id = new.course_id
      union select a.user_id from public.school_courses c join public.school_teacher_assignments a
        on a.school_id = c.school_id and a.class_id = c.class_id and a.subject_id = c.subject_id where c.id = new.course_id) x
    where x.user_id <> new.sender_id and private.school_active(new.school_id)
      and not exists (select 1 from private.notice_prefs p where p.user_id = x.user_id and 'groups' = any (p.off))));
  return null;
end $$;
create trigger push_course_message after insert on public.school_course_messages for each row execute function private.push_course_message();

-- 5. Journal : on ajoute, jamais plus. Chaque ligne porte l'empreinte de la précédente.
alter table private.colombe_school_audit add column chain bigint, add column hash text;
create function private.audit_hash(p_before text, a private.colombe_school_audit) returns text
language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(concat_ws('|', coalesce(p_before, ''), a.chain, coalesce(a.actor_id::text, ''), coalesce(a.school_id::text, ''),
    a.action, coalesce(a.object_id, ''), (extract(epoch from a.created_at) * 1000000)::bigint), 'UTF8')), 'hex')
$$;
do $do$
declare a private.colombe_school_audit; before text; n bigint := 0;
begin
  for a in select * from private.colombe_school_audit order by id loop
    n := n + 1; a.chain := n; before := private.audit_hash(before, a);
    update private.colombe_school_audit set chain = n, hash = before where id = a.id;
  end loop;
end $do$;
alter table private.colombe_school_audit alter column chain set not null, alter column hash set not null, add unique (chain);
create index on private.colombe_school_audit(school_id, chain desc);
create function private.seal_audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare last private.colombe_school_audit;
begin
  perform pg_catalog.pg_advisory_xact_lock(7302026);
  select * into last from private.colombe_school_audit order by chain desc limit 1;
  new.created_at := clock_timestamp();
  new.chain := coalesce(last.chain, 0) + 1;
  new.hash := private.audit_hash(last.hash, new);
  return new;
end $$;
create trigger seal_audit before insert on private.colombe_school_audit for each row execute function private.seal_audit();
create function private.keep_audit() returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'audit_immutable' using errcode = '42501';
end $$;
create trigger keep_audit before update or delete on private.colombe_school_audit for each row execute function private.keep_audit();
create trigger keep_audit_all before truncate on private.colombe_school_audit for each statement execute function private.keep_audit();
revoke all on function private.audit_hash(text, private.colombe_school_audit) from public, anon, authenticated;

-- Les actions sensibles faites directement dans une table sont notées aussi.
create function private.audit_change() returns trigger language plpgsql security definer set search_path = '' as $$
declare r jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
  insert into private.colombe_school_audit(actor_id, school_id, action, object_id)
  values (auth.uid(), (r ->> 'school_id')::uuid, replace(tg_table_name, 'school_', '') || '.' || lower(tg_op),
    coalesce(r ->> 'id', r ->> 'user_id'));
  return null;
end $$;
do $do$
declare t text;
begin
  foreach t in array array['school_faculties','school_courses','school_library','school_member_permissions','school_teacher_assignments',
      'school_enrollments','school_memberships'] loop
    execute format('create trigger audit_change after insert or update or delete on public.%I for each row execute function private.audit_change()', t);
  end loop;
end $do$;
create trigger audit_delete after delete on public.school_lessons for each row execute function private.audit_change();
create trigger audit_item_delete after delete on public.school_items for each row execute function private.audit_change();

-- 6. Ce que l'application demande --------------------------------------------
create function public.colombe_courses(p_school uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object(
    'lessons', (select count(*) from public.school_modules m join public.school_lessons l on l.module_id = m.id where m.course_id = c.id and l.published),
    'done', (select count(*) from public.school_modules m join public.school_lessons l on l.module_id = m.id
      join public.school_lesson_progress p on p.lesson_id = l.id and p.student_id = (select auth.uid()) where m.course_id = c.id and l.published),
    'unread', (select count(*) from (select 1 from public.school_course_messages g where g.course_id = c.id and g.sender_id <> (select auth.uid())
      and g.created_at > coalesce((select r.last_read_at from public.school_course_reads r where r.course_id = c.id and r.user_id = (select auth.uid())), c.created_at)
      limit 99) n)) order by c.title), '[]'::jsonb)
  from public.school_courses c where c.school_id = p_school
$$;
create function public.colombe_course_read(p_course uuid) returns void language plpgsql security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_courses where id = p_course);
begin
  if s is null or not private.course_joined(s, p_course) then raise exception 'Forbidden' using errcode = '42501'; end if;
  insert into public.school_course_reads(school_id, course_id, user_id, last_read_at) values (s, p_course, auth.uid(), clock_timestamp())
    on conflict (course_id, user_id) do update set last_read_at = excluded.last_read_at;
end $$;
-- Les personnes du cours, et quand elles ont lu, si elles et moi l'acceptons.
create function public.colombe_course_people(p_course uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c public.school_courses; mine boolean := coalesce((select read_receipts from private.account_state where user_id = auth.uid()), true);
begin
  select * into c from public.school_courses where id = p_course;
  if c.id is null or not (private.course_joined(c.school_id, c.id) or private.course_edit(c.school_id, c.id)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', x.user_id, 'role', x.role, 'name', coalesce(m.registry_name, f.display_name, ''),
      'seen', case when mine and coalesce(a.read_receipts, true) then r.last_read_at end) order by x.role desc, coalesce(m.registry_name, f.display_name)), '[]'::jsonb)
    from (select user_id, 'student' as role from public.school_enrollments where school_id = c.school_id and class_id = c.class_id
      union select user_id, 'teacher' from public.school_teacher_assignments where school_id = c.school_id and class_id = c.class_id and subject_id = c.subject_id
      union select user_id, 'admin' from public.school_memberships where school_id = c.school_id and role = 'admin') x
    join public.school_memberships m on m.school_id = c.school_id and m.user_id = x.user_id
    left join public.profiles f on f.id = x.user_id left join private.account_state a on a.user_id = x.user_id
    left join public.school_course_reads r on r.course_id = c.id and r.user_id = x.user_id);
end $$;
create function public.colombe_library_open(p_document uuid) returns void language plpgsql security definer set search_path = '' as $$
declare d public.school_library;
begin
  select * into d from public.school_library where id = p_document;
  if d.id is null or not (private.school_can(d.school_id, 'library.manage', d.class_id)
      or (d.published and private.library_sees(d.school_id, d.audience, d.faculty_id, d.class_id))) then raise exception 'Forbidden' using errcode = '42501'; end if;
  insert into public.school_library_opens(school_id, document_id, user_id) values (d.school_id, d.id, auth.uid())
    on conflict (document_id, user_id) do update set opens = public.school_library_opens.opens + 1, last_opened_at = now();
end $$;
create function public.colombe_school_permit(p_school uuid, p_user uuid, p_permission text, p_effect text, p_class uuid default null, p_faculty uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare r text := (select role from public.school_memberships where school_id = p_school and user_id = p_user);
begin
  if not private.school_role(p_school, array['admin']) or r is null or r = 'admin' then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_effect not in ('allow','deny','default') then raise exception 'permission_effect'; end if;
  -- Un élève ou un parent ne reçoit jamais un pouvoir du personnel.
  if p_effect = 'allow' and r <> 'teacher' then raise exception 'permission_staff_only' using errcode = '42501'; end if;
  delete from public.school_member_permissions where school_id = p_school and user_id = p_user and permission = p_permission
    and class_id is not distinct from p_class and faculty_id is not distinct from p_faculty;
  if p_effect <> 'default' then
    insert into public.school_member_permissions(school_id, user_id, permission, allowed, class_id, faculty_id, granted_by)
      values (p_school, p_user, p_permission, p_effect = 'allow', p_class, p_faculty, auth.uid());
  end if;
end $$;
create function public.colombe_school_journal(p_school uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'intact', not exists (select 1 from (select a.hash, a.chain, row_number() over w n, private.audit_hash(lag(a.hash) over w, a) good
      from private.colombe_school_audit a window w as (order by a.chain)) x where x.hash <> x.good or x.chain <> x.n),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('at', j.created_at, 'action', j.action,
        'who', coalesce(m.registry_name, f.display_name, '')) order by j.chain desc), '[]'::jsonb)
      from (select * from private.colombe_school_audit where school_id = p_school order by chain desc limit 200) j
      left join public.school_memberships m on m.school_id = p_school and m.user_id = j.actor_id left join public.profiles f on f.id = j.actor_id));
end $$;
revoke all on function public.colombe_courses(uuid), public.colombe_course_read(uuid), public.colombe_course_people(uuid), public.colombe_library_open(uuid),
  public.colombe_school_permit(uuid, uuid, text, text, uuid, uuid), public.colombe_school_journal(uuid) from public, anon;
grant execute on function public.colombe_courses(uuid), public.colombe_course_read(uuid), public.colombe_course_people(uuid), public.colombe_library_open(uuid),
  public.colombe_school_permit(uuid, uuid, text, text, uuid, uuid), public.colombe_school_journal(uuid) to authenticated;
revoke all on function private.check_item_course(), private.count_attempt(), private.limit_course_messages(), private.push_course_message(),
  private.seal_audit(), private.keep_audit(), private.audit_change() from public, anon, authenticated;

do $do$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['school_faculties','school_courses','school_modules','school_lessons','school_lesson_progress','school_course_messages','school_library'] loop
      execute format('alter publication supabase_realtime add table public.%I', t);
    end loop;
  end if;
end $do$;
commit;
