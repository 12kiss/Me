-- Tout se tient : cours et contenus réunis, copies en photo, groupe de classe vivant, agenda d'école, bulletin qui lit tout.
begin;
create or replace function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;

-- 1. Un seul cours par matière et par classe reçoit tout ce que le professeur publie ------------
create function private.item_finds_course() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.course_id is null and new.kind in ('lesson','assignment','resource') and new.class_id is not null and new.subject_id is not null then
    select c.id into new.course_id from public.school_courses c where c.school_id = new.school_id and c.class_id = new.class_id and c.subject_id = new.subject_id
      order by c.published desc, c.created_at limit 1;
  end if;
  return new;
end $$;
create trigger a_item_finds_course before insert on public.school_items for each row execute function private.item_finds_course();
create function private.course_takes_items() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update public.school_items set course_id = new.id where school_id = new.school_id and class_id = new.class_id and subject_id = new.subject_id
    and course_id is null and kind in ('lesson','assignment','resource');
  return null;
end $$;
create trigger course_takes_items after insert on public.school_courses for each row execute function private.course_takes_items();
-- Donner une matière à un professeur ouvre son cours, s'il n'y en a pas encore.
create function private.assignment_opens_course() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.school_courses (school_id, class_id, subject_id, title, published, created_by)
    select new.school_id, new.class_id, new.subject_id, s.name, true, new.user_id from public.school_subjects s
    where s.id = new.subject_id and not exists (select 1 from public.school_courses c where c.school_id = new.school_id and c.class_id = new.class_id and c.subject_id = new.subject_id);
  return null;
end $$;
create trigger assignment_opens_course after insert on public.school_teacher_assignments for each row execute function private.assignment_opens_course();

-- 2. Qui a lu une annonce ou un document ----------------------------------------------------------
create function public.colombe_item_readers(p_item uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare i public.school_items;
begin
  select * into i from public.school_items where id = p_item;
  if i.id is null or not private.school_edit_item(i.school_id, i.class_id, i.subject_id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select jsonb_build_object('total', count(*), 'read', count(n.read_at)) from public.school_notifications n where n.school_id = i.school_id and n.item_id = i.id);
end $$;

-- 3. L'agenda de l'école : pour ses membres seulement -------------------------------------------------
alter table public.school_events add column school_id uuid references public.schools(id) on delete cascade;
create index on public.school_events (school_id, starts_at) where school_id is not null;
drop policy if exists "members read own or shared agenda" on public.school_events;
create policy "members read own or shared agenda" on public.school_events for select to authenticated
  using ((is_shared and (school_id is null or private.school_member(school_id))) or user_id = (select auth.uid()));
create policy school_event_insert on public.school_events as restrictive for insert to authenticated with check (school_id is null);
create policy school_event_update on public.school_events as restrictive for update to authenticated using (school_id is null) with check (school_id is null);
create policy school_event_delete on public.school_events as restrictive for delete to authenticated using (school_id is null);
create function public.colombe_save_event(p_id uuid, p_school uuid, p_title text, p_description text, p_starts timestamptz, p_ends timestamptz) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := btrim(coalesce(p_title, ''));
begin
  if not private.school_can(p_school, 'content.publish', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or char_length(t) not between 1 and 180 or p_starts is null or p_ends is null or p_ends <= p_starts or p_ends > p_starts + interval '60 days' or char_length(coalesce(p_description, '')) > 2000 then
    raise exception 'event_invalid' using errcode = '22023';
  end if;
  insert into public.school_events as e (id, title, description, starts_at, ends_at, created_by, user_id, is_shared, school_id)
    values (p_id, t, btrim(coalesce(p_description, '')), p_starts, p_ends, v, null, true, p_school)
    on conflict (id) do update set title = excluded.title, description = excluded.description, starts_at = excluded.starts_at, ends_at = excluded.ends_at where e.school_id = p_school;
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
  return p_id;
end $$;
create function public.colombe_delete_event(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.school_events where id = p_id and school_id is not null and private.school_can(school_id, 'content.publish', null);
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
end $$;
select pg_temp.patch('private.notice_shared()', 'and private.account_active(p.id);', $a$and private.account_active(p.id)
      and ((n ->> 'school_id') is null or exists (select 1 from public.school_memberships m where m.school_id = (n ->> 'school_id')::uuid and m.user_id = p.id and m.role <> 'former'));$a$);
select pg_temp.patch('private.reminders(uuid)', '(a.is_shared or a.user_id = v)', $a$((a.is_shared and (a.school_id is null or exists (select 1 from public.school_memberships z where z.school_id = a.school_id and z.user_id = v and z.role <> 'former'))) or a.user_id = v)$a$);

-- 4. Rendre un devoir avec des photos ou des fichiers ----------------------------------------------------
alter table public.school_submissions add column files text[] not null default '{}' check (cardinality(files) <= 5);
alter table public.school_submissions drop constraint school_submissions_answer_check;
alter table public.school_submissions add constraint school_submissions_answer_check
  check (char_length(answer) <= 20000 and (char_length(btrim(answer)) >= 1 or cardinality(files) >= 1));
grant insert (files), update (files) on public.school_submissions to authenticated;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('school-work', 'school-work', false, 10485760,
  array['image/jpeg','image/png','application/pdf','application/vnd.openxmlformats-officedocument.wordprocessingml.document']) on conflict (id) do nothing;
-- école/devoir/élève/nombre_nom
create function private.work_file(p_path text, p_act text) returns boolean language plpgsql stable security definer set search_path = '' as $$
declare s uuid; i uuid; u uuid;
begin
  if p_path !~ '^([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/){3}[0-9]{10,17}_[A-Za-z0-9._-]{1,90}$' then return false; end if;
  s := split_part(p_path, '/', 1)::uuid; i := split_part(p_path, '/', 2)::uuid; u := split_part(p_path, '/', 3)::uuid;
  if p_act = 'write' then return u = (select auth.uid()) and private.can_submit(s, i, u); end if;
  if p_act = 'delete' then return u = (select auth.uid()) and not exists (select 1 from public.school_submissions where item_id = i and student_id = u and p_path = any (files)); end if;
  return (u = (select auth.uid()) and private.school_member(s)) or private.can_grade(s, i) or (private.school_active(s) and private.parent_of(s, u));
end $$;
create policy school_work_read on storage.objects for select to authenticated using (bucket_id = 'school-work' and private.work_file(name, 'read'));
create policy school_work_insert on storage.objects for insert to authenticated with check (bucket_id = 'school-work' and private.work_file(name, 'write'));
create policy school_work_delete on storage.objects for delete to authenticated using (bucket_id = 'school-work' and private.work_file(name, 'delete'));
create function private.check_work_files() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.files is not distinct from old.files then return new; end if;
  if exists (select 1 from unnest(new.files) f where f not like new.school_id || '/' || new.item_id || '/' || new.student_id || '/%'
      or not exists (select 1 from storage.objects o where o.bucket_id = 'school-work' and o.name = f)) then
    raise exception 'file_missing' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger check_work_files before insert or update of files on public.school_submissions for each row execute function private.check_work_files();
select pg_temp.patch('private.count_attempt()', 'new.answer is distinct from old.answer', '(new.answer, new.files) is distinct from (old.answer, old.files)');

-- 5. Le groupe de classe : des noms, des photos et des vocaux ---------------------------------------------
alter table public.school_messages add column media jsonb, add column deleted_at timestamptz;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('school-chat', 'school-chat', false, 10485760,
  array['image/jpeg','audio/mp4','audio/x-m4a','audio/aac','audio/webm']) on conflict (id) do nothing;
-- école/classe/personne/message.ext
create function private.chat_file(p_path text, p_act text) returns boolean language plpgsql stable security definer set search_path = '' as $$
declare s uuid; c uuid; u uuid;
begin
  if p_path !~ '^([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/){3}[0-9a-f-]{36}\.(jpg|m4a|webm)$' then return false; end if;
  s := split_part(p_path, '/', 1)::uuid; c := split_part(p_path, '/', 2)::uuid; u := split_part(p_path, '/', 3)::uuid;
  if p_act = 'delete' then return u = (select auth.uid()) and not exists (select 1 from public.school_messages where class_id = c and media ->> 'path' = p_path); end if;
  return (p_act = 'read' or u = (select auth.uid())) and private.school_active(s) and private.school_class_access(s, c, null)
    and exists (select 1 from public.school_classes where id = c and school_id = s);
end $$;
create policy school_chat_read on storage.objects for select to authenticated using (bucket_id = 'school-chat' and private.chat_file(name, 'read'));
create policy school_chat_insert on storage.objects for insert to authenticated with check (bucket_id = 'school-chat' and private.chat_file(name, 'write'));
create policy school_chat_delete on storage.objects for delete to authenticated using (bucket_id = 'school-chat' and private.chat_file(name, 'delete'));
create function public.colombe_class_people(p_class uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_classes where id = p_class);
begin
  if s is null or not private.school_class_access(s, p_class, null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object('moderate', private.school_role(s, array['admin']) or private.school_teaches(s, p_class, null),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', private.school_name_of(s, m.user_id), 'role', m.role)), '[]'::jsonb)
    from public.school_memberships m where m.school_id = s and m.account and (m.role = 'admin'
      or exists (select 1 from public.school_enrollments e where e.school_id = s and e.class_id = p_class and e.user_id = m.user_id)
      or exists (select 1 from public.school_teacher_assignments t where t.school_id = s and t.class_id = p_class and t.user_id = m.user_id)
      or exists (select 1 from public.school_messages g where g.school_id = s and g.class_id = p_class and g.sender_id = m.user_id))));
end $$;
create function public.colombe_class_media(p_class uuid, p_id uuid, p_path text, p_kind text, p_caption text, p_duration integer, p_wave integer[], p_width integer, p_height integer) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s uuid := (select school_id from public.school_classes where id = p_class); b text := btrim(coalesce(p_caption, '')); taille bigint;
begin
  if s is null or not private.school_active(s) or not private.school_class_access(s, p_class, null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if exists (select 1 from public.school_messages where id = p_id and sender_id = v) then return p_id; end if;
  select coalesce((metadata ->> 'size')::bigint, 0) into taille from storage.objects where bucket_id = 'school-chat' and name = p_path;
  if taille is null or p_id is null or p_kind is null or p_kind not in ('photo','voice') or p_path not like s || '/' || p_class || '/' || v || '/' || p_id || '.%'
    or (p_kind = 'photo') <> (p_path like '%.jpg') or char_length(b) > 1000 or coalesce(p_duration, 0) not between 0 and 360000 or coalesce(cardinality(p_wave), 0) > 64 then
    raise exception 'media_not_allowed' using errcode = '22023';
  end if;
  insert into public.school_messages (id, school_id, class_id, sender_id, body, media) values (p_id, s, p_class, v,
    case when b <> '' then b when p_kind = 'photo' then '📷 Photo' else '🎤 Message vocal' end,
    jsonb_build_object('kind', p_kind, 'path', p_path, 'size', taille, 'duration_ms', p_duration, 'wave', to_jsonb(coalesce(p_wave, '{}')), 'width', p_width, 'height', p_height));
  return p_id;
end $$;
-- L'auteur, le professeur et la direction peuvent retirer un message.
create function public.colombe_class_message_delete(p_id uuid) returns text language plpgsql security definer set search_path = '' as $$
declare g public.school_messages;
begin
  select * into g from public.school_messages where id = p_id for update;
  if g.id is null or not private.school_class_access(g.school_id, g.class_id, null)
    or not (g.sender_id = (select auth.uid()) or private.school_role(g.school_id, array['admin']) or private.school_teaches(g.school_id, g.class_id, null)) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  update public.school_messages set body = 'Message supprimé', media = null, deleted_at = now() where id = p_id;
  return g.media ->> 'path';
end $$;

-- 6. Avoir suivi un direct compte comme une présence ------------------------------------------------------
create function private.live_to_attendance() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.ended_at is null or old.ended_at is not null or new.started_at is null then return null; end if;
  insert into public.school_attendance (school_id, class_id, student_id, day, status)
    select new.school_id, c.class_id, a.user_id, (new.started_at at time zone coalesce(s.timezone, 'UTC'))::date, 'present'
    from public.school_courses c join public.schools s on s.id = c.school_id join public.school_live_attendance a on a.session_id = new.id and not a.removed
    join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id and e.user_id = a.user_id
    where c.id = new.course_id and a.seconds >= least(600, extract(epoch from new.ended_at - new.started_at) / 2)
    on conflict (school_id, class_id, student_id, day) do nothing;
  return null;
end $$;
create trigger live_to_attendance after update of ended_at on public.school_live_sessions for each row execute function private.live_to_attendance();

-- 7. Le bulletin lit aussi la discipline, la progression et les crédits ---------------------------------------
alter table public.school_report_cards add column praises integer, add column warnings integer, add column progress integer;
alter table public.school_report_lines add column credits numeric(6,2);
select pg_temp.patch('private.class_results(uuid,uuid)', $a$'conduct', r.conduct,$a$, $a$'conduct', r.conduct,
      'praises', (select count(*) from public.school_student_notes g cross join t cross join k where g.school_id = k.school_id and g.student_id = e.id and g.kind = 'praise' and g.cancelled_at is null and g.created_at::date between t.starts_on and t.ends_on),
      'warnings', (select count(*) from public.school_student_notes g cross join t cross join k where g.school_id = k.school_id and g.student_id = e.id and g.kind = 'discipline' and g.cancelled_at is null and g.created_at::date between t.starts_on and t.ends_on),
      'progress', (select round(100.0 * count(d.lesson_id) / nullif(count(*), 0)) from public.school_courses c join k on k.id = c.class_id join public.school_modules o on o.course_id = c.id
        join public.school_lessons z on z.module_id = o.id and z.published left join public.school_lesson_progress d on d.lesson_id = z.id and d.student_id = e.id where c.published),$a$);
select pg_temp.patch('private.class_results(uuid,uuid)', $a$'missing', l.missing,$a$, $a$'missing', l.missing,
          'credits', (select sum(c.credits) from public.school_courses c where c.class_id = p_class and c.subject_id = l.subject_id and c.published),$a$);
select pg_temp.patch('private.result_print(jsonb)', $a$r - 'name' - 'missing'$a$, $a$r - 'name' - 'missing' - 'progress'$a$);
select pg_temp.patch('private.write_reports(uuid,uuid,uuid)', $a$'Présences : ' || (r ->> 'present'),$a$, $a$case when (r ->> 'praises')::int > 0 then 'Félicitations : ' || (r ->> 'praises') end,
      case when (r ->> 'warnings')::int > 0 then 'Discipline : ' || (r ->> 'warnings') end, 'Présences : ' || (r ->> 'present'),$a$);
select pg_temp.patch('private.write_reports(uuid,uuid,uuid)', 'n := n + 1;', $a$update public.school_report_cards set praises = (r ->> 'praises')::int, warnings = (r ->> 'warnings')::int, progress = (r ->> 'progress')::int where id = id_;
    update public.school_report_lines l set credits = (x ->> 'credits')::numeric from jsonb_array_elements(r -> 'lines') x where l.report_id = id_ and l.subject_id = (x ->> 'subject_id')::uuid;
    n := n + 1;$a$);

-- 8. Le parent écrit à la bonne personne, l'assistant connaît l'école si l'élève le veut ---------------------------
create function public.colombe_child_contacts(p_school uuid, p_student uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.school_active(p_school) and (private.parent_of(p_school, p_student) or (p_student = (select auth.uid()) and private.school_member(p_school)))) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', private.school_name_of(p_school, m.user_id), 'role', m.role, 'head', x.head, 'subjects', x.subjects)
      order by x.head desc, m.role <> 'teacher', lower(private.school_name_of(p_school, m.user_id))), '[]'::jsonb)
    from public.school_memberships m cross join lateral (select
        exists (select 1 from public.school_classes k join public.school_enrollments e on e.class_id = k.id and e.user_id = p_student where k.school_id = p_school and k.head_teacher_id = m.user_id) as head,
        (select string_agg(distinct b.name, ', ') from public.school_teacher_assignments t join public.school_enrollments e on e.school_id = t.school_id and e.class_id = t.class_id and e.user_id = p_student
          join public.school_subjects b on b.id = t.subject_id where t.school_id = p_school and t.user_id = m.user_id) as subjects) x
    where m.school_id = p_school and m.account and (m.role in ('admin','prefect','secretary') or x.head or x.subjects is not null));
end $$;
select pg_temp.patch('private.parent_knows(uuid,uuid,uuid,text)', $a$p_other_role = 'admin'$a$, $a$p_other_role in ('admin','prefect','secretary')$a$);
create function public.colombe_school_context() returns text language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text;
begin
  select string_agg(ligne, E'\n' order by rang, quand) into t from (
    select 1 as rang, i.due_at as quand, '- À rendre le ' || to_char(i.due_at at time zone s.timezone, 'DD/MM') || ' : ' || b.name || ', ' || left(i.title, 120) as ligne
      from public.school_enrollments e join public.schools s on s.id = e.school_id join public.school_items i on i.school_id = e.school_id and i.class_id = e.class_id and i.kind = 'assignment' and i.published
      join public.school_subjects b on b.id = i.subject_id
      where e.user_id = v and private.school_active(e.school_id) and i.due_at between now() and now() + interval '14 days'
        and not exists (select 1 from public.school_submissions r where r.item_id = i.id and r.student_id = v)
    union all
    select 2, x.held_on, '- Note : ' || x.name || ', ' || left(x.title, 80) || ', ' || case x.status when 'absent' then 'absent' when 'excused' then 'dispensé' else trim_scale(x.score) || '/' || trim_scale(x.max_points) end from (
      select a.held_on, b.name, a.title, m.status, m.score, a.max_points from public.school_marks m join public.school_assessments a on a.id = m.assessment_id and a.published
        join public.school_subjects b on b.id = a.subject_id where m.student_id = v and private.school_active(m.school_id) order by a.held_on desc limit 12) x) y;
  return left(coalesce(t, ''), 2500);
end $$;

revoke all on function private.item_finds_course(), private.course_takes_items(), private.assignment_opens_course(), private.check_work_files(), private.live_to_attendance(),
  private.work_file(text, text), private.chat_file(text, text) from public, anon, authenticated;
grant execute on function private.work_file(text, text), private.chat_file(text, text) to authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_item_readers(uuid)','colombe_save_event(uuid,uuid,text,text,timestamptz,timestamptz)','colombe_delete_event(uuid)','colombe_class_people(uuid)',
    'colombe_class_media(uuid,uuid,text,text,text,integer,integer[],integer,integer)','colombe_class_message_delete(uuid)','colombe_child_contacts(uuid,uuid)','colombe_school_context()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
commit;
