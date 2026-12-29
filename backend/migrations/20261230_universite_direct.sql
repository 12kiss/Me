-- L'université (inscriptions, crédits, mémoire), les forums, les leçons audio et le direct complet.
begin;
create or replace function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;

-- 1. S'inscrire à un cours d'une autre classe ------------------------------------------------
alter table public.school_courses add column open_to_all boolean not null default false, add column seats integer check (seats between 1 and 5000);
create table public.school_course_students (
  school_id uuid not null,
  course_id uuid not null,
  student_id uuid not null,
  status text not null default 'pending' check (status in ('pending','accepted','refused','left')),
  requested_at timestamptz not null default now(),
  decided_by uuid references auth.users(id) on delete set null,
  decided_at timestamptz,
  primary key (course_id, student_id),
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete cascade,
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
create index on public.school_course_students (school_id, student_id);
create index on public.school_course_students (school_id, course_id);
create index on public.school_course_students (decided_by);
alter table public.school_course_students enable row level security;
revoke all on public.school_course_students from public, anon, authenticated;
grant select on public.school_course_students to authenticated;
create policy course_students_read on public.school_course_students for select to authenticated using (
  (student_id = (select auth.uid()) and private.school_member(school_id)) or private.parent_of(school_id, student_id) or private.course_edit(school_id, course_id));

create function private.course_taken(p_course uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_course_students x where x.course_id = p_course and x.student_id = (select auth.uid()) and x.status = 'accepted'
    and private.school_active(x.school_id) and private.school_role(x.school_id, array['student']))
$$;
create function private.course_students(p_course uuid) returns setof uuid language sql stable security definer set search_path = '' as $$
  select e.user_id from public.school_courses c join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id where c.id = p_course
  union select student_id from public.school_course_students where course_id = p_course and status = 'accepted'
$$;
create function private.item_students(p_item uuid) returns setof uuid language sql stable security definer set search_path = '' as $$
  select e.user_id from public.school_items i join public.school_enrollments e on e.school_id = i.school_id and e.class_id = i.class_id where i.id = p_item
  union select x.student_id from public.school_items i join public.school_course_students x on x.course_id = i.course_id and x.status = 'accepted' where i.id = p_item
$$;
create function private.item_student(p_item uuid, u uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_items i join public.school_enrollments e on e.school_id = i.school_id and e.class_id = i.class_id where i.id = p_item and e.user_id = u)
    or exists (select 1 from public.school_items i join public.school_course_students x on x.course_id = i.course_id and x.status = 'accepted' where i.id = p_item and x.student_id = u)
$$;
revoke all on function private.course_taken(uuid), private.course_students(uuid), private.item_students(uuid), private.item_student(uuid, uuid) from public, anon, authenticated;
grant execute on function private.course_taken(uuid), private.item_student(uuid, uuid) to authenticated;
create or replace function private.course_joined(s uuid, p_course uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_courses c where c.school_id = s and c.id = p_course
    and c.published and (private.school_class_access(s, c.class_id, c.subject_id) or private.course_taken(c.id)))
$$;
create or replace function private.can_post_course(s uuid, p_course uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select private.course_joined(s, p_course) and exists (select 1 from public.school_courses c
    where c.school_id = s and c.id = p_course and (private.school_can(s, 'channel.post', c.class_id, c.subject_id) or private.course_taken(c.id)))
$$;
create or replace function private.can_submit(s uuid, i uuid, u uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select u = (select auth.uid()) and private.school_role(s, array['student']) and private.school_active(s)
    and exists (select 1 from public.school_items x where x.school_id = s and x.id = i and x.kind = 'assignment' and not x.quiz and x.published
      and private.item_student(x.id, u) and (x.due_at is null or x.due_at >= now()))
$$;
create policy courses_taken on public.school_courses for select to authenticated using (published and private.course_taken(id));
create policy items_taken on public.school_items for select to authenticated using (published and course_id is not null and private.course_taken(course_id));
select pg_temp.patch('private.quiz_open(uuid)', 'exists (select 1 from public.school_enrollments where school_id = i.school_id and class_id = i.class_id and user_id = v)', 'private.item_student(i.id, v)');
select pg_temp.patch('public.colombe_quiz(uuid,uuid)', 'exists (select 1 from public.school_enrollments where school_id = i.school_id and class_id = i.class_id and user_id = v)', 'private.item_student(i.id, v)');
select pg_temp.patch('public.colombe_quiz(uuid,uuid)', 'from public.school_enrollments g left join', 'from (select i.school_id, i.class_id, s as user_id from private.item_students(i.id) s) g left join');
select pg_temp.patch('public.colombe_quiz_again(uuid,uuid)', 'exists (select 1 from public.school_enrollments where school_id = i.school_id and class_id = i.class_id and user_id = p_student)', 'private.item_student(i.id, p_student)');
select pg_temp.patch('public.colombe_course_people(uuid)', $a$select user_id, 'student' as role from public.school_enrollments where school_id = c.school_id and class_id = c.class_id$a$, $a$select s as user_id, 'student' as role from private.course_students(c.id) s$a$);
select pg_temp.patch('public.colombe_live_people(uuid)', 'join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id', 'join lateral (select s as user_id from private.course_students(c.id) s) e on true');
select pg_temp.patch('public.colombe_live_start(uuid)', 'join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id', 'join lateral (select s as user_id from private.course_students(c.id) s) e on true');
select pg_temp.patch('private.push_course_message()', 'join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id', 'join lateral (select s as user_id from private.course_students(c.id) s) e on true');
create function private.notify_course_students() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.published and new.course_id is not null and (tg_op = 'INSERT' or not old.published) and private.school_active(new.school_id) then
    insert into public.school_notifications (school_id, user_id, item_id) select new.school_id, x.student_id, new.id from public.school_course_students x join auth.users a on a.id = x.student_id
      where x.course_id = new.course_id and x.status = 'accepted' on conflict (school_id, user_id, item_id) do nothing;
  end if;
  return null;
end $$;
create trigger notify_course_students after insert or update of published on public.school_items for each row execute function private.notify_course_students();

create function public.colombe_course_catalog(p_school uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); jour date := private.school_today(p_school);
begin
  if not (private.school_active(p_school) and private.school_role(p_school, array['student'])) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'about', c.about, 'credits', c.credits, 'class', k.name, 'faculty', f.name, 'subject', b.name, 'status', x.status, 'seats', c.seats,
      'taken', (select count(*) from public.school_course_students z where z.course_id = c.id and z.status = 'accepted'),
      'teacher', (select string_agg(distinct private.school_name_of(p_school, a.user_id), ', ') from public.school_teacher_assignments a where a.school_id = p_school and a.class_id = c.class_id and a.subject_id = c.subject_id))
      order by f.name nulls last, c.title), '[]'::jsonb)
    from public.school_courses c join public.school_classes k on k.id = c.class_id join public.school_years y on y.id = k.year_id join public.school_subjects b on b.id = c.subject_id left join public.school_faculties f on f.id = k.faculty_id
      left join public.school_course_students x on x.course_id = c.id and x.student_id = v
    where c.school_id = p_school and c.published and y.ends_on >= jour and (c.open_to_all or x.status in ('pending','accepted'))
      and not exists (select 1 from public.school_enrollments e where e.school_id = p_school and e.class_id = c.class_id and e.user_id = v));
end $$;
create function public.colombe_course_register(p_course uuid, p_on boolean) returns text language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c public.school_courses; st text;
begin
  select * into c from public.school_courses where id = p_course for update;
  if c.id is null or not (private.school_active(c.school_id) and private.school_role(c.school_id, array['student'])) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select status into st from public.school_course_students where course_id = c.id and student_id = v;
  if not coalesce(p_on, false) then
    update public.school_course_students set status = 'left', decided_at = now() where course_id = c.id and student_id = v and status in ('pending','accepted');
    return 'left';
  end if;
  if st in ('pending','accepted') then return st; end if;
  if st = 'refused' or not c.published or not c.open_to_all or exists (select 1 from public.school_enrollments where school_id = c.school_id and class_id = c.class_id and user_id = v) then raise exception 'course_closed' using errcode = '42501'; end if;
  if c.seats is not null and (select count(*) from public.school_course_students where course_id = c.id and status = 'accepted') >= c.seats then raise exception 'course_full' using errcode = '22023'; end if;
  if (select count(*) from public.school_course_students where school_id = c.school_id and student_id = v and status = 'pending') >= 15 then raise exception 'course_too_many' using errcode = '22023'; end if;
  insert into public.school_course_students (school_id, course_id, student_id) values (c.school_id, c.id, v)
    on conflict (course_id, student_id) do update set status = 'pending', requested_at = now(), decided_by = null, decided_at = null;
  perform private.notify(a.user_id, 'courses', 'Inscription à un cours', private.person(v, c.school_id) || ' · ' || c.title, jsonb_build_object('page', 'school', 'school', c.school_id))
    from public.school_teacher_assignments a where a.school_id = c.school_id and a.class_id = c.class_id and a.subject_id = c.subject_id;
  return 'pending';
end $$;
create function public.colombe_course_decide(p_course uuid, p_student uuid, p_accept boolean) returns void language plpgsql security definer set search_path = '' as $$
declare c public.school_courses;
begin
  select * into c from public.school_courses where id = p_course for update;
  if c.id is null or not private.course_edit(c.school_id, c.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_accept and c.seats is not null and (select count(*) from public.school_course_students where course_id = c.id and status = 'accepted' and student_id <> p_student) >= c.seats then raise exception 'course_full' using errcode = '22023'; end if;
  update public.school_course_students set status = case when p_accept then 'accepted' else 'refused' end, decided_by = (select auth.uid()), decided_at = now() where course_id = c.id and student_id = p_student and status <> 'left';
  if not found then raise exception 'student_invalid' using errcode = '22023'; end if;
  perform private.notify(p_student, 'courses', case when p_accept then 'Inscription acceptée' else 'Inscription refusée' end, c.title, jsonb_build_object('page', 'school', 'school', c.school_id));
end $$;

-- 2. Les crédits et le relevé -------------------------------------------------------------------
create table public.school_course_results (
  school_id uuid not null,
  course_id uuid not null,
  student_id uuid not null,
  title text not null,
  year_name text not null,
  year_start date not null,
  credits numeric(5,1) not null default 0,
  score numeric(4,2) not null check (score between 0 and 20),
  session text not null default 'first' check (session in ('first','second')),
  published_at timestamptz,
  entered_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (course_id, student_id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
create index on public.school_course_results (school_id, student_id);
create index on public.school_course_results (entered_by);
alter table public.school_course_results enable row level security;
revoke all on public.school_course_results from public, anon, authenticated;
grant select on public.school_course_results to authenticated;
create policy course_results_read on public.school_course_results for select to authenticated using (private.course_edit(school_id, course_id) or private.school_can(school_id, 'results.view', null)
  or (published_at is not null and private.school_active(school_id) and ((student_id = (select auth.uid()) and private.school_member(school_id)) or private.parent_of(school_id, student_id))));
create function public.colombe_course_desk(p_course uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c public.school_courses;
begin
  select * into c from public.school_courses where id = p_course;
  if c.id is null or not private.course_edit(c.school_id, c.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object('open', c.open_to_all, 'seats', c.seats, 'credits', c.credits, 'grades', private.school_can(c.school_id, 'grades.write', c.class_id, c.subject_id),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', x.student_id, 'name', private.school_name_of(c.school_id, x.student_id), 'status', x.status) order by x.status <> 'pending', x.requested_at), '[]'::jsonb)
      from public.school_course_students x where x.course_id = c.id and x.status in ('pending','accepted')),
    'students', (select coalesce(jsonb_agg(jsonb_build_object('id', s, 'name', private.school_name_of(c.school_id, s), 'score', r.score, 'session', r.session, 'published', r.published_at is not null,
        'idea', (select round(20.0 * sum(case when m.status = 'graded' then m.score else 0 end) / nullif(sum(a.max_points), 0), 2) from public.school_marks m join public.school_assessments a on a.id = m.assessment_id
          where m.student_id = s and a.school_id = c.school_id and a.class_id = c.class_id and a.subject_id = c.subject_id and a.published and m.status in ('graded','absent')))
        order by lower(private.school_name_of(c.school_id, s))), '[]'::jsonb)
      from private.course_students(c.id) s left join public.school_course_results r on r.course_id = c.id and r.student_id = s));
end $$;
create function public.colombe_course_settings(p_course uuid, p_open boolean, p_seats integer, p_credits numeric) returns void language plpgsql security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_courses where id = p_course);
begin
  if s is null or not private.course_edit(s, p_course) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_seats not between 1 and 5000 or p_credits not between 0 and 100 then raise exception 'course_invalid' using errcode = '22023'; end if;
  update public.school_courses set open_to_all = coalesce(p_open, false), seats = p_seats, credits = p_credits where id = p_course;
end $$;
create function public.colombe_save_course_results(p_course uuid, p_rows jsonb, p_publish boolean) returns integer language plpgsql security definer set search_path = '' as $$
declare c public.school_courses; y public.school_years; x record; n integer := 0; neuf boolean;
begin
  select * into c from public.school_courses where id = p_course;
  if c.id is null or not private.school_can(c.school_id, 'grades.write', c.class_id, c.subject_id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 2000 then raise exception 'score_invalid' using errcode = '22023'; end if;
  select w.* into y from public.school_years w join public.school_classes k on k.year_id = w.id where k.id = c.class_id;
  for x in select (r ->> 'student')::uuid as student, (r ->> 'score')::numeric as score, coalesce(r ->> 'session', 'first') as session from jsonb_array_elements(p_rows) r loop
    if x.score is null or x.score not between 0 and 20 or x.session not in ('first','second') or not exists (select 1 from private.course_students(c.id) s where s = x.student) then raise exception 'score_invalid' using errcode = '22023'; end if;
    neuf := coalesce(p_publish, false) and not exists (select 1 from public.school_course_results where course_id = c.id and student_id = x.student and published_at is not null and score = x.score);
    insert into public.school_course_results as t (school_id, course_id, student_id, title, year_name, year_start, credits, score, session, published_at, entered_by)
      values (c.school_id, c.id, x.student, c.title, y.name, y.starts_on, coalesce(c.credits, 0), round(x.score, 2), x.session, case when p_publish then now() end, (select auth.uid()))
      on conflict (course_id, student_id) do update set title = excluded.title, year_name = excluded.year_name, credits = excluded.credits, score = excluded.score, session = excluded.session,
        published_at = coalesce(excluded.published_at, t.published_at), entered_by = excluded.entered_by, updated_at = now();
    if neuf then perform private.notify(x.student, 'courses', 'Résultat du cours', c.title, jsonb_build_object('page', 'school', 'school', c.school_id)); end if;
    n := n + 1;
  end loop;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), c.school_id, case when p_publish then 'credits.published' else 'credits.saved' end, c.id::text);
  return n;
end $$;
-- Un cours est validé à 10 sur 20 ; la moyenne tient compte des crédits.
create function public.colombe_credit_record(p_school uuid, p_student uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.school_memberships;
begin
  if not ((private.school_active(p_school) and ((p_student = (select auth.uid()) and private.school_member(p_school)) or private.parent_of(p_school, p_student)))
    or private.school_can(p_school, 'results.view', null) or private.school_can(p_school, 'pupils.manage', null)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into m from public.school_memberships where school_id = p_school and user_id = p_student;
  return (select jsonb_build_object('name', private.school_name_of(p_school, p_student), 'number', m.number, 'born_on', m.born_on, 'credits', coalesce(sum(credits), 0), 'validated', coalesce(sum(credits) filter (where score >= 10), 0),
      'average', round(sum(score * credits) / nullif(sum(credits), 0), 2),
      'rows', coalesce(jsonb_agg(jsonb_build_object('title', title, 'year', year_name, 'credits', credits, 'score', score, 'validated', score >= 10, 'session', session) order by year_start, title), '[]'::jsonb))
    from public.school_course_results where school_id = p_school and student_id = p_student and published_at is not null);
end $$;

-- 3. Le mémoire ------------------------------------------------------------------------------------
create table private.school_theses (
  id uuid primary key,
  school_id uuid not null,
  student_id uuid not null,
  supervisor_id uuid,
  title text not null check (char_length(btrim(title)) between 5 and 300),
  about text not null default '' check (char_length(about) <= 4000),
  state text not null default 'proposed' check (state in ('proposed','accepted','refused','submitted','defended')),
  defended_on date,
  score numeric(4,2) check (score between 0 and 20),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade,
  foreign key (school_id, supervisor_id) references public.school_memberships(school_id, user_id) on update cascade on delete set null (supervisor_id)
);
create index on private.school_theses (school_id, student_id);
create index on private.school_theses (school_id, supervisor_id);
create table private.school_thesis_notes (
  id uuid primary key,
  thesis_id uuid not null references private.school_theses(id) on delete cascade,
  author_id uuid not null,
  body text not null default '' check (char_length(body) <= 5000),
  path text,
  created_at timestamptz not null default now(),
  check (btrim(body) <> '' or path is not null)
);
create index on private.school_thesis_notes (thesis_id, created_at);
alter table private.school_theses enable row level security;
alter table private.school_thesis_notes enable row level security;
revoke all on private.school_theses, private.school_thesis_notes from public, anon, authenticated;
-- L'étudiant, son directeur, la direction et le préfet : personne d'autre.
create function private.thesis_role(p_thesis uuid) returns text language sql stable security definer set search_path = '' as $$
  select case when not private.school_member(t.school_id) then null when private.school_role(t.school_id, array['admin']) or (private.school_active(t.school_id) and private.school_role(t.school_id, array['prefect'])) then 'chef'
    when not private.school_active(t.school_id) then null when t.supervisor_id = (select auth.uid()) then 'guide' when t.student_id = (select auth.uid()) then 'student' end from private.school_theses t where t.id = p_thesis
$$;
create function public.colombe_theses(p_school uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); chef boolean;
begin
  if not private.school_member(p_school) or not (private.school_active(p_school) or private.school_role(p_school, array['admin'])) then raise exception 'Forbidden' using errcode = '42501'; end if;
  chef := private.school_role(p_school, array['admin','prefect']);
  return jsonb_build_object('chief', chef, 'student', private.school_role(p_school, array['student']),
    'teachers', (select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', private.school_name_of(p_school, m.user_id)) order by lower(private.school_name_of(p_school, m.user_id))), '[]'::jsonb) from public.school_memberships m
      where m.school_id = p_school and m.role in ('teacher','prefect','admin') and m.account),
    'theses', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'state', t.state, 'student', private.school_name_of(p_school, t.student_id), 'supervisor', case when t.supervisor_id is not null then private.school_name_of(p_school, t.supervisor_id) end,
        'updated_at', t.updated_at) order by t.updated_at desc), '[]'::jsonb) from private.school_theses t where t.school_id = p_school and (chef or t.supervisor_id = v or t.student_id = v)));
end $$;
create function public.colombe_thesis(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare t private.school_theses; r text := private.thesis_role(p_id);
begin
  if r is null then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into t from private.school_theses where id = p_id;
  return to_jsonb(t) || jsonb_build_object('role', r, 'student', private.school_name_of(t.school_id, t.student_id), 'supervisor', case when t.supervisor_id is not null then private.school_name_of(t.school_id, t.supervisor_id) end,
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'mine', n.author_id = (select auth.uid()), 'author', private.school_name_of(t.school_id, n.author_id), 'body', n.body, 'path', n.path, 'created_at', n.created_at) order by n.created_at desc), '[]'::jsonb)
      from private.school_thesis_notes n where n.thesis_id = t.id));
end $$;
create function public.colombe_save_thesis(p_id uuid, p_school uuid, p_title text, p_about text, p_supervisor uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t private.school_theses; r text; n text := btrim(coalesce(p_title, ''));
begin
  select * into t from private.school_theses where id = p_id for update;
  r := private.thesis_role(p_id);
  if (t.id is null and not (private.school_active(p_school) and private.school_role(p_school, array['student']))) or (t.id is not null and (t.school_id <> p_school or r is null or r = 'guide' or (r = 'student' and t.state not in ('proposed','refused')))) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or char_length(n) not between 5 and 300 or char_length(coalesce(p_about, '')) > 4000
    or (p_supervisor is not null and not exists (select 1 from public.school_memberships where school_id = p_school and user_id = p_supervisor and role in ('teacher','prefect','admin'))) then raise exception 'thesis_invalid' using errcode = '22023'; end if;
  if t.id is null then
    if exists (select 1 from private.school_theses where school_id = p_school and student_id = v and state in ('proposed','accepted','submitted')) then raise exception 'thesis_exists' using errcode = '22023'; end if;
    insert into private.school_theses (id, school_id, student_id, supervisor_id, title, about) values (p_id, p_school, v, p_supervisor, n, btrim(coalesce(p_about, '')));
  else
    update private.school_theses set title = n, about = btrim(coalesce(p_about, '')), supervisor_id = p_supervisor, state = case when r = 'student' then 'proposed' else state end, updated_at = now() where id = p_id;
  end if;
  if p_supervisor is distinct from t.supervisor_id then
    perform private.notify(p_supervisor, 'courses', 'Mémoire à suivre', n, jsonb_build_object('page', 'school', 'school', p_school));
  end if;
  return p_id;
end $$;
create function public.colombe_thesis_state(p_id uuid, p_state text, p_day date default null, p_score numeric default null) returns void language plpgsql security definer set search_path = '' as $$
declare t private.school_theses; r text := private.thesis_role(p_id);
begin
  select * into t from private.school_theses where id = p_id for update;
  if r is null or not (case p_state when 'accepted' then r in ('guide','chef') and t.state in ('proposed','submitted') when 'refused' then r in ('guide','chef') and t.state = 'proposed'
      when 'submitted' then r = 'student' and t.state = 'accepted' when 'defended' then r = 'chef' and t.state = 'submitted' else false end) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_state = 'defended' and (p_day is null or p_score is null or p_score not between 0 and 20) then raise exception 'thesis_invalid' using errcode = '22023'; end if;
  update private.school_theses set state = p_state, updated_at = now(), defended_on = case when p_state = 'defended' then p_day end, score = case when p_state = 'defended' then round(p_score, 2) end where id = p_id;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), t.school_id, 'thesis.' || p_state, p_id::text);
  perform private.notify(u, 'courses', case p_state when 'accepted' then 'Mémoire : tu peux avancer' when 'refused' then 'Mémoire : sujet à revoir' when 'submitted' then 'Mémoire déposé' else 'Mémoire défendu' end, t.title, jsonb_build_object('page', 'school', 'school', t.school_id))
    from unnest(array[t.student_id, t.supervisor_id]) u where u is distinct from (select auth.uid());
end $$;
create function public.colombe_thesis_note(p_id uuid, p_thesis uuid, p_body text, p_path text default null) returns void language plpgsql security definer set search_path = '' as $$
declare t private.school_theses; v uuid := private.require_user();
begin
  select * into t from private.school_theses where id = p_thesis;
  if private.thesis_role(p_thesis) is null then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or char_length(coalesce(p_body, '')) > 5000 or (btrim(coalesce(p_body, '')) = '' and p_path is null) or (p_path is not null and (p_path not like t.school_id || '/' || t.id || '/' || v || '/%'
    or not exists (select 1 from storage.objects where bucket_id = 'school-files' and name = p_path))) then raise exception 'thesis_invalid' using errcode = '22023'; end if;
  if (select count(*) from private.school_thesis_notes where thesis_id = p_thesis and author_id = v and created_at > now() - interval '1 hour') >= 40 then raise exception 'too_many' using errcode = '22023'; end if;
  insert into private.school_thesis_notes (id, thesis_id, author_id, body, path) values (p_id, p_thesis, v, btrim(coalesce(p_body, '')), p_path) on conflict (id) do nothing;
  update private.school_theses set updated_at = now() where id = p_thesis;
  perform private.notify(u, 'courses', 'Mémoire : nouveau message', t.title, jsonb_build_object('page', 'school', 'school', t.school_id)) from unnest(array[t.student_id, t.supervisor_id]) u where u is distinct from v;
end $$;

-- 4. Les forums : une question, des réponses, la bonne réponse marquée --------------------------------
create table private.school_questions (
  id uuid primary key,
  school_id uuid not null,
  course_id uuid not null,
  author_id uuid not null,
  title text not null check (char_length(btrim(title)) between 5 and 200),
  body text not null default '' check (char_length(body) <= 5000),
  solved_by uuid,
  created_at timestamptz not null default now(),
  active_at timestamptz not null default now(),
  hidden_at timestamptz,
  foreign key (school_id, course_id) references public.school_courses(school_id, id) on delete cascade
);
create index on private.school_questions (course_id, active_at desc);
create index on private.school_questions (author_id, created_at);
create table private.school_answers (
  id uuid primary key,
  question_id uuid not null references private.school_questions(id) on delete cascade,
  author_id uuid not null,
  body text not null check (char_length(btrim(body)) between 1 and 5000),
  created_at timestamptz not null default now(),
  hidden_at timestamptz
);
create index on private.school_answers (question_id, created_at);
create index on private.school_answers (author_id, created_at);
create table private.school_answer_thanks (
  answer_id uuid not null references private.school_answers(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (answer_id, user_id)
);
create index on private.school_answer_thanks (user_id);
alter table private.school_questions enable row level security;
alter table private.school_answers enable row level security;
alter table private.school_answer_thanks enable row level security;
revoke all on private.school_questions, private.school_answers, private.school_answer_thanks from public, anon, authenticated;
create function private.forum_role(p_course uuid) returns text language sql stable security definer set search_path = '' as $$
  select case when private.course_edit(c.school_id, c.id) then 'guide' when private.course_joined(c.school_id, c.id) then 'member' end from public.school_courses c where c.id = p_course
$$;
create function public.colombe_forum(p_course uuid, p_query text default '', p_offset integer default 0) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_courses where id = p_course);
begin
  if private.forum_role(p_course) is null then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'author', private.school_name_of(s, x.author_id), 'solved', x.solved_by is not null, 'created_at', x.created_at,
      'answers', (select count(*) from private.school_answers a where a.question_id = x.id and a.hidden_at is null)) order by x.active_at desc), '[]'::jsonb)
    from (select * from private.school_questions where course_id = p_course and hidden_at is null and (btrim(coalesce(p_query, '')) = '' or position(lower(btrim(p_query)) in lower(title || ' ' || body)) > 0)
      order by active_at desc limit 50 offset greatest(coalesce(p_offset, 0), 0)) x);
end $$;
create function public.colombe_question(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare x private.school_questions; r text; v uuid := private.require_user();
begin
  select * into x from private.school_questions where id = p_id and hidden_at is null;
  r := private.forum_role(x.course_id);
  if r is null then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object('id', x.id, 'title', x.title, 'body', x.body, 'author', private.school_name_of(x.school_id, x.author_id), 'mine', x.author_id = v, 'guide', r = 'guide', 'solved_by', x.solved_by, 'created_at', x.created_at,
    'answers', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'body', a.body, 'author', private.school_name_of(x.school_id, a.author_id), 'mine', a.author_id = v, 'created_at', a.created_at,
        'teacher', exists (select 1 from public.school_memberships m where m.school_id = x.school_id and m.user_id = a.author_id and m.role in ('teacher','prefect','admin')),
        'thanks', (select count(*) from private.school_answer_thanks t where t.answer_id = a.id), 'thanked', exists (select 1 from private.school_answer_thanks t where t.answer_id = a.id and t.user_id = v))
        order by a.id = x.solved_by desc nulls last, a.created_at), '[]'::jsonb) from private.school_answers a where a.question_id = x.id and a.hidden_at is null));
end $$;
create function public.colombe_ask(p_id uuid, p_course uuid, p_title text, p_body text) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c public.school_courses;
begin
  select * into c from public.school_courses where id = p_course;
  if private.forum_role(p_course) is null or not (private.can_post_course(c.school_id, c.id) or private.course_edit(c.school_id, c.id)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or char_length(btrim(coalesce(p_title, ''))) not between 5 and 200 or char_length(coalesce(p_body, '')) > 5000 then raise exception 'question_invalid' using errcode = '22023'; end if;
  if (select count(*) from private.school_questions where author_id = v and created_at > now() - interval '1 day') >= 20 then raise exception 'too_many' using errcode = '22023'; end if;
  insert into private.school_questions (id, school_id, course_id, author_id, title, body) values (p_id, c.school_id, c.id, v, btrim(p_title), btrim(coalesce(p_body, ''))) on conflict (id) do nothing;
  if found then
    perform private.notify(a.user_id, 'courses', 'Question · ' || c.title, btrim(p_title), jsonb_build_object('page', 'school', 'school', c.school_id)) from public.school_teacher_assignments a
      where a.school_id = c.school_id and a.class_id = c.class_id and a.subject_id = c.subject_id and a.user_id <> v;
  end if;
end $$;
create function public.colombe_answer(p_id uuid, p_question uuid, p_body text) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); x private.school_questions;
begin
  select * into x from private.school_questions where id = p_question and hidden_at is null;
  if private.forum_role(x.course_id) is null or not (private.can_post_course(x.school_id, x.course_id) or private.course_edit(x.school_id, x.course_id)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or char_length(btrim(coalesce(p_body, ''))) not between 1 and 5000 then raise exception 'question_invalid' using errcode = '22023'; end if;
  if (select count(*) from private.school_answers where author_id = v and created_at > now() - interval '1 hour') >= 40 then raise exception 'too_many' using errcode = '22023'; end if;
  insert into private.school_answers (id, question_id, author_id, body) values (p_id, x.id, v, btrim(p_body)) on conflict (id) do nothing;
  if found then
    update private.school_questions set active_at = now() where id = x.id;
    if x.author_id <> v then perform private.notify(x.author_id, 'courses', 'Réponse à ta question', x.title, jsonb_build_object('page', 'school', 'school', x.school_id)); end if;
  end if;
end $$;
-- Merci, bonne réponse, ou retirer : selon qui je suis.
create function public.colombe_forum_act(p_act text, p_question uuid, p_answer uuid default null) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); x private.school_questions; a private.school_answers; r text;
begin
  select * into x from private.school_questions where id = p_question and hidden_at is null for update;
  r := private.forum_role(x.course_id);
  select * into a from private.school_answers where id = p_answer and question_id = x.id and hidden_at is null;
  if r is null or (p_answer is not null and a.id is null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_act = 'thank' and a.id is not null and a.author_id <> v then
    insert into private.school_answer_thanks (answer_id, user_id) values (a.id, v) on conflict do nothing;
  elsif p_act = 'solve' and a.id is not null and (r = 'guide' or x.author_id = v) then
    update private.school_questions set solved_by = case when solved_by = a.id then null else a.id end where id = x.id;
  elsif p_act = 'hide' and a.id is not null and (r = 'guide' or a.author_id = v) then
    update private.school_answers set hidden_at = now() where id = a.id;
    update private.school_questions set solved_by = null where id = x.id and solved_by = a.id;
  elsif p_act = 'hide' and p_answer is null and (r = 'guide' or x.author_id = v) then
    update private.school_questions set hidden_at = now() where id = x.id;
  else raise exception 'Forbidden' using errcode = '42501'; end if;
end $$;

-- 5. Les leçons audio --------------------------------------------------------------------------------
alter table public.school_live_sessions add column waiting boolean not null default false, add column rooms smallint not null default 0 check (rooms between 0 and 8),
  add column replay_url text check (replay_url ~ '^https://'), add column replay_path text, add column replay_at timestamptz, add column replay_by uuid references auth.users(id) on delete set null;
create index on public.school_live_sessions (replay_by);
alter table public.school_live_attendance add column admitted boolean not null default true, add column room smallint not null default 0 check (room between 0 and 8);
alter table public.school_lessons add column audio_path text, add column audio_ms integer check (audio_ms between 0 and 14400000), add column audio_size integer;
select pg_temp.patch('public.colombe_new_year(uuid,uuid,text,date,date,boolean)', 'object_path, minutes, position', 'object_path, audio_path, audio_ms, audio_size, minutes, position');
grant update (audio_path, audio_ms, audio_size) on public.school_lessons to authenticated;
update storage.buckets set allowed_mime_types = allowed_mime_types || array['audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm'] where id = 'school-files' and not 'audio/mp4' = any (allowed_mime_types);
create or replace function private.school_file_editor(path text) returns boolean language sql stable security definer set search_path = '' as $$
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
          and private.school_can(d.school_id, 'library.manage', d.class_id))
      or exists (select 1 from public.school_live_sessions v
        where v.school_id::text = (storage.foldername(path))[1] and v.id::text = (storage.foldername(path))[2] and private.live_hosts(v.id))
      or exists (select 1 from private.school_theses t
        where t.school_id::text = (storage.foldername(path))[1] and t.id::text = (storage.foldername(path))[2] and private.thesis_role(t.id) is not null))
$$;
create or replace function private.school_file_reader(path text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.school_items i where i.object_path = path
      and (private.school_edit_item(i.school_id,i.class_id,i.subject_id)
        or (i.published and private.school_class_access(i.school_id,i.class_id,i.subject_id))
        or (i.published and i.course_id is not null and private.course_taken(i.course_id))
        or (i.published and private.school_active(i.school_id) and private.parent_in_class(i.school_id,i.class_id)))
  ) or exists (
    select 1 from public.school_lessons l where (l.object_path = path or l.audio_path = path)
      and (private.course_edit(l.school_id, private.module_course(l.school_id, l.module_id))
        or (l.published and private.course_sees(l.school_id, private.module_course(l.school_id, l.module_id))))
  ) or exists (
    select 1 from public.school_library d where d.object_path = path
      and (private.school_can(d.school_id, 'library.manage', d.class_id)
        or (d.published and private.library_sees(d.school_id, d.audience, d.faculty_id, d.class_id)))
  ) or exists (select 1 from public.school_live_sessions v where v.replay_path = path and private.course_sees(v.school_id, v.course_id)
  ) or exists (select 1 from private.school_thesis_notes n where n.path = path and private.thesis_role(n.thesis_id) is not null
  ) or private.school_file_editor(path)
$$;

-- 6. Le direct : salle d'attente, sous-salles, sous-titres, replay --------------------------------------
select pg_temp.patch('public.colombe_live_join(uuid)', 'if not host and (select count(*)', $a$if l.waiting and not host and not exists (select 1 from public.school_live_attendance where session_id = l.id and user_id = auth.uid() and admitted) then raise exception 'live_waiting'; end if;
  if not host and (select count(*)$a$);
select pg_temp.patch('public.colombe_live_join(uuid)', $a$'room', l.id, 'host', host,$a$, $a$'room', l.id, 'group', (select room from public.school_live_attendance where session_id = l.id and user_id = auth.uid()), 'host', host,$a$);
select pg_temp.patch('public.colombe_live_beat(uuid)', 'and user_id = auth.uid() and not removed', 'and user_id = auth.uid() and not removed and admitted');
select pg_temp.patch('public.colombe_live_beat(uuid)', 'and not x.removed and', 'and not x.removed and x.admitted and');
select pg_temp.patch('public.colombe_live_beat(uuid)', $a$'talking', coalesce(a.talking, false),$a$, $a$'talking', coalesce(a.talking, false), 'group', coalesce(a.room, 0), 'groups', l.rooms,$a$);
select pg_temp.patch('public.colombe_live_people(uuid)', $a$'came', a.user_id is not null,$a$, $a$'came', coalesce(a.admitted, false), 'group', coalesce(a.room, 0),
      'waiting', l.ended_at is null and coalesce(not a.removed and not a.admitted and a.last_seen_at > now() - interval '30 seconds', false),$a$);
select pg_temp.patch('public.colombe_live_people(uuid)', 'coalesce(not a.removed and a.last_seen_at', 'coalesce(not a.removed and a.admitted and a.last_seen_at');
create function private.live_host(p_session uuid) returns public.school_live_sessions language plpgsql stable security definer set search_path = '' as $$
declare l public.school_live_sessions;
begin
  select * into l from public.school_live_sessions where id = p_session;
  if l.id is null or l.host_id <> (select auth.uid()) or not private.live_hosts(l.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if l.ended_at is not null then raise exception 'live_ended'; end if;
  return l;
end $$;
-- Frapper à la porte : dedans, en attente, ou refusé.
create function public.colombe_live_knock(p_session uuid) returns text language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions; a public.school_live_attendance; v uuid := private.require_user();
begin
  perform private.live_close_old(p_session);
  select * into l from public.school_live_sessions where id = p_session;
  if l.id is null or not private.live_joins(l.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if l.ended_at is not null then return 'ended'; end if;
  if l.started_at is null then return 'soon'; end if;
  if l.host_id = v or not l.waiting then return 'in'; end if;
  insert into public.school_live_attendance as t (session_id, user_id, admitted) values (l.id, v, false)
    on conflict (session_id, user_id) do update set last_seen_at = case when t.admitted then t.last_seen_at else now() end returning * into a;
  return case when a.removed then 'out' when a.admitted then 'in' else 'waiting' end;
end $$;
create function public.colombe_live_waiting(p_session uuid, p_on boolean) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions := private.live_host(p_session);
begin
  update public.school_live_sessions set waiting = coalesce(p_on, false) where id = l.id;
  if not coalesce(p_on, false) then update public.school_live_attendance set admitted = true, last_seen_at = now() where session_id = l.id and not admitted; end if;
end $$;
create function public.colombe_live_admit(p_session uuid, p_user uuid default null) returns integer language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions := private.live_host(p_session); n integer;
begin
  update public.school_live_attendance set admitted = true, joined_at = now(), last_seen_at = now() where session_id = l.id and not admitted and not removed and (p_user is null or user_id = p_user);
  get diagnostics n = row_count;
  return n;
end $$;
-- Partager la classe au hasard en petits groupes ; zéro ramène tout le monde.
create function public.colombe_live_groups(p_session uuid, p_count integer) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions := private.live_host(p_session);
begin
  if p_count is null or not (p_count = 0 or p_count between 2 and 8) then raise exception 'live_groups' using errcode = '22023'; end if;
  update public.school_live_sessions set rooms = p_count where id = l.id;
  update public.school_live_attendance set room = 0, talking = false, hand_at = null where session_id = l.id;
  if p_count > 0 then
    update public.school_live_attendance a set room = x.n from (select user_id, 1 + ((row_number() over (order by random())) - 1) % p_count as n from public.school_live_attendance
      where session_id = l.id and user_id <> l.host_id and admitted and not removed and last_seen_at > now() - interval '75 seconds') x where a.session_id = l.id and a.user_id = x.user_id;
  end if;
end $$;
-- Le professeur passe d'un groupe à l'autre, ou déplace un élève.
create function public.colombe_live_group(p_session uuid, p_user uuid, p_group integer) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions := private.live_host(p_session);
begin
  if p_group is null or p_group not between 0 and l.rooms then raise exception 'live_groups' using errcode = '22023'; end if;
  update public.school_live_attendance set room = p_group, talking = false, hand_at = null where session_id = l.id and user_id = p_user and not removed;
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
end $$;

create table public.school_live_captions (
  id bigint generated always as identity primary key,
  session_id uuid not null references public.school_live_sessions(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 600),
  lang text not null check (lang in ('fr','en','sw','ln')),
  created_at timestamptz not null default now()
);
create index on public.school_live_captions (session_id, id);
alter table public.school_live_captions enable row level security;
revoke all on public.school_live_captions from public, anon, authenticated;
grant select on public.school_live_captions to authenticated;
create policy captions_read on public.school_live_captions for select to authenticated using (private.live_joins(session_id) or private.live_hosts(session_id));
create function public.colombe_live_caption(p_session uuid, p_body text, p_lang text) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions := private.live_host(p_session);
begin
  if (select count(*) from public.school_live_captions where session_id = l.id and created_at > now() - interval '1 minute') >= 40 then return; end if;
  insert into public.school_live_captions (session_id, body, lang) values (l.id, left(btrim(p_body), 600), p_lang);
end $$;
-- Une phrase est traduite une seule fois par langue, pour toute la classe.
create table private.school_caption_words (
  caption_id bigint not null references public.school_live_captions(id) on delete cascade,
  lang text not null check (lang in ('fr','en','sw','ln')),
  body text,
  claimed_at timestamptz not null default now(),
  primary key (caption_id, lang)
);
create table private.caption_days (day date primary key, calls integer not null default 0);
alter table private.school_caption_words enable row level security;
alter table private.caption_days enable row level security;
revoke all on private.school_caption_words, private.caption_days from public, anon, authenticated;
create function public.colombe_captions(p_session uuid, p_lang text, p_after bigint default 0) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.live_joins(p_session) or private.live_hosts(p_session)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'at', x.created_at, 'body', x.body, 'words', x.words, 'same', x.lang = p_lang) order by x.id), '[]'::jsonb)
    from (select c.*, w.body as words from public.school_live_captions c left join private.school_caption_words w on w.caption_id = c.id and w.lang = p_lang where c.session_id = p_session and c.id > coalesce(p_after, 0) order by c.id desc limit 1500) x);
end $$;
-- Seul le serveur de traduction réserve et écrit. Six cents demandes par jour au plus pour tout COLOMBE.
create function public.colombe_caption_claim(p_session uuid, p_lang text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_session::text || p_lang, 20));
  if coalesce((select calls from private.caption_days where day = current_date), 0) >= 600 then return jsonb_build_object('error', 'daily_limit'); end if;
  with manque as (select c.id from public.school_live_captions c left join private.school_caption_words w on w.caption_id = c.id and w.lang = p_lang
      where c.session_id = p_session and c.lang <> p_lang and (w.caption_id is null or (w.body is null and w.claimed_at < now() - interval '40 seconds')) order by c.id desc limit 40),
  pris as (insert into private.school_caption_words (caption_id, lang) select id, p_lang from manque on conflict (caption_id, lang) do update set claimed_at = now() returning caption_id)
  select jsonb_agg(jsonb_build_object('id', c.id, 'body', c.body) order by c.id) into r from public.school_live_captions c join pris p on p.caption_id = c.id;
  if r is not null then insert into private.caption_days as d (day, calls) values (current_date, 1) on conflict (day) do update set calls = d.calls + 1; end if;
  return jsonb_build_object('rows', coalesce(r, '[]'::jsonb));
end $$;
create function public.colombe_caption_store(p_lang text, p_rows jsonb) returns void language sql security definer set search_path = '' as $$
  update private.school_caption_words w set body = left(r ->> 'body', 1200) from jsonb_array_elements(p_rows) r where w.lang = p_lang and w.caption_id = (r ->> 'id')::bigint and coalesce(r ->> 'body', '') <> ''
$$;
-- Le replay : ce que le professeur a enregistré lui-même, avec l'accord de ceux qu'on entend.
create function public.colombe_live_replay(p_session uuid, p_url text, p_path text, p_consent boolean) returns void language plpgsql security definer set search_path = '' as $$
declare l public.school_live_sessions;
begin
  select * into l from public.school_live_sessions where id = p_session for update;
  if l.id is null or not private.live_hosts(l.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if l.ended_at is null then raise exception 'live_running'; end if;
  if (p_url is not null or p_path is not null) and p_consent is not true then raise exception 'replay_consent' using errcode = '22023'; end if;
  if (p_url is not null and (p_url !~ '^https://' or char_length(p_url) > 500)) or (p_path is not null and (p_path not like l.school_id || '/' || l.id || '/%' or not exists (select 1 from storage.objects where bucket_id = 'school-files' and name = p_path))) then raise exception 'file_missing' using errcode = '22023'; end if;
  update public.school_live_sessions set replay_url = p_url, replay_path = p_path, replay_at = case when p_url is not null or p_path is not null then now() end, replay_by = (select auth.uid()) where id = l.id;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), l.school_id, case when p_url is null and p_path is null then 'replay.removed' else 'replay.added' end, l.id::text);
  if p_url is not null or p_path is not null then
    perform private.notify(s, 'courses', 'Replay disponible', l.title, jsonb_build_object('page', 'school', 'school', l.school_id)) from private.course_students(l.course_id) s;
  end if;
end $$;

-- 7. Les droits ---------------------------------------------------------------------------------------------
revoke all on function private.notify_course_students(), private.thesis_role(uuid), private.forum_role(uuid), private.live_host(uuid) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_course_catalog(uuid)','colombe_course_register(uuid,boolean)','colombe_course_decide(uuid,uuid,boolean)','colombe_course_desk(uuid)','colombe_course_settings(uuid,boolean,integer,numeric)',
    'colombe_save_course_results(uuid,jsonb,boolean)','colombe_credit_record(uuid,uuid)','colombe_theses(uuid)','colombe_thesis(uuid)','colombe_save_thesis(uuid,uuid,text,text,uuid)','colombe_thesis_state(uuid,text,date,numeric)',
    'colombe_thesis_note(uuid,uuid,text,text)','colombe_forum(uuid,text,integer)','colombe_question(uuid)','colombe_ask(uuid,uuid,text,text)','colombe_answer(uuid,uuid,text)','colombe_forum_act(text,uuid,uuid)',
    'colombe_live_knock(uuid)','colombe_live_waiting(uuid,boolean)','colombe_live_admit(uuid,uuid)','colombe_live_groups(uuid,integer)','colombe_live_group(uuid,uuid,integer)','colombe_live_caption(uuid,text,text)',
    'colombe_captions(uuid,text,bigint)','colombe_live_replay(uuid,text,text,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['colombe_caption_claim(uuid,text)','colombe_caption_store(text,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach f in array array['school_live_captions','school_course_students'] loop execute format('alter publication supabase_realtime add table public.%I', f); end loop;
  end if;
end $$;
commit;
