-- La vie d'une école : cotes sur papier, maxima par matière, bulletin complet et appel de toute la classe.
-- Une cote n'existe qu'à un seul endroit (school_marks) ; le bulletin, lui, garde une copie datée.
begin;

-- 1. Les tables -------------------------------------------------------------
alter table public.school_classes add column head_teacher_id uuid;
alter table public.school_classes add constraint school_classes_head_fkey foreign key (school_id, head_teacher_id)
  references public.school_memberships(school_id, user_id) on delete set null (head_teacher_id);
create index on public.school_classes (school_id, head_teacher_id) where head_teacher_id is not null;
alter table public.school_terms add column closed_at timestamptz;

-- Le programme d'une classe : ses matières et leurs maxima sur le bulletin.
create table public.school_class_subjects (
  school_id uuid not null,
  class_id uuid not null,
  subject_id uuid not null,
  work_max numeric(6,2) not null default 20 check (work_max > 0 and work_max <= 1000),
  exam_max numeric(6,2) not null default 40 check (exam_max >= 0 and exam_max <= 1000),
  position smallint not null default 0,
  primary key (class_id, subject_id),
  foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade,
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id) on delete cascade
);
create index on public.school_class_subjects (school_id, class_id);
create index on public.school_class_subjects (school_id, subject_id);

-- Une épreuve : interrogation, devoir, oral, pratique ou examen.
create table public.school_assessments (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  class_id uuid not null,
  subject_id uuid not null,
  term_id uuid,
  kind text not null check (kind in ('quiz','homework','oral','practical','exam')),
  title text not null check (char_length(btrim(title)) between 1 and 180),
  held_on date not null,
  max_points numeric(6,2) not null check (max_points > 0 and max_points <= 1000),
  published boolean not null default true,
  item_id uuid unique,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (school_id, id),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id),
  foreign key (school_id, term_id) references public.school_terms(school_id, id),
  foreign key (school_id, item_id) references public.school_items(school_id, id) on delete cascade
);
create index on public.school_assessments (school_id, class_id, term_id, subject_id);
create index on public.school_assessments (school_id, subject_id);
create index on public.school_assessments (school_id, term_id);
create index on public.school_assessments (created_by);

create table public.school_marks (
  school_id uuid not null,
  assessment_id uuid not null,
  student_id uuid not null,
  status text not null check (status in ('graded','absent','excused')),
  score numeric(6,2) check (score >= 0),
  comment text not null default '' check (char_length(comment) <= 300),
  entered_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (assessment_id, student_id),
  check ((status = 'graded') = (score is not null)),
  foreign key (school_id, assessment_id) references public.school_assessments(school_id, id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id)
);
create index on public.school_marks (school_id, student_id);
create index on public.school_marks (school_id, assessment_id);
create index on public.school_marks (entered_by);

-- Le registre des changements : on y ajoute, on n'y touche jamais.
create table public.school_mark_history (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools(id),
  assessment_id uuid not null,
  student_id uuid not null,
  old_status text, old_score numeric(6,2),
  new_status text, new_score numeric(6,2),
  actor_id uuid,
  created_at timestamptz not null default now()
);
create index on public.school_mark_history (school_id, assessment_id, student_id);

-- L'appréciation d'une matière (subject_id) ou l'avis général du titulaire (sans matière).
create table public.school_term_remarks (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  class_id uuid not null,
  term_id uuid not null,
  student_id uuid not null,
  subject_id uuid,
  body text not null default '' check (char_length(body) <= 400),
  conduct text check (conduct in ('E','TB','B','AB','M','MA')),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  check (conduct is null or subject_id is null),
  unique nulls not distinct (term_id, class_id, student_id, subject_id),
  foreign key (school_id, class_id, student_id) references public.school_enrollments(school_id, class_id, user_id) on delete cascade,
  foreign key (school_id, term_id) references public.school_terms(school_id, id) on delete cascade,
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id) on delete cascade
);
create index on public.school_term_remarks (school_id, class_id, student_id);
create index on public.school_term_remarks (school_id, term_id);
create index on public.school_term_remarks (school_id, subject_id);
create index on public.school_term_remarks (updated_by);

-- L'appel a été fait : par qui et quand.
create table public.school_roll_calls (
  school_id uuid not null,
  class_id uuid not null,
  day date not null,
  taken_by uuid references auth.users(id) on delete set null,
  taken_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (class_id, day),
  foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade
);
create index on public.school_roll_calls (school_id, day);
create index on public.school_roll_calls (taken_by);
create index if not exists school_attendance_class_day on public.school_attendance (school_id, class_id, day);

alter table public.school_report_cards
  add column total numeric(9,2), add column total_max numeric(9,2), add column percent numeric(5,2),
  add column rank integer, add column class_size integer, add column mention text,
  add column present_days integer, add column late_days integer, add column absent_days integer, add column justified_days integer,
  add column conduct text, add column remark text, add column fingerprint text;
-- Les lignes d'un bulletin sont une copie : renommer une matière ne change pas un ancien bulletin.
create table public.school_report_lines (
  report_id uuid not null references public.school_report_cards(id) on delete cascade,
  school_id uuid not null references public.schools(id),
  subject_id uuid not null,
  position smallint not null default 0,
  subject text not null,
  teacher text not null default '',
  work_score numeric(8,2), work_max numeric(8,2),
  exam_score numeric(8,2), exam_max numeric(8,2),
  total numeric(8,2), total_max numeric(8,2),
  percent numeric(5,2), class_percent numeric(5,2),
  remark text not null default '',
  primary key (report_id, subject_id)
);
create index on public.school_report_lines (school_id);

-- 2. Les petites règles -----------------------------------------------------
create function private.school_today(s uuid) returns date language sql stable security definer set search_path = '' as $$
  select (now() at time zone coalesce((select timezone from public.schools where id = s), 'UTC'))::date
$$;
create function private.is_head(s uuid, c uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select private.school_active(s) and private.school_role(s, array['teacher'])
    and exists (select 1 from public.school_classes where school_id = s and id = c and head_teacher_id = (select auth.uid()))
$$;
create function private.term_open(t uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.school_terms where id = t and closed_at is not null)
$$;
create function private.term_for(s uuid, c uuid, d date) returns uuid language sql stable security definer set search_path = '' as $$
  select t.id from public.school_terms t join public.school_classes k on k.school_id = t.school_id and k.year_id = t.year_id
    where t.school_id = s and k.id = c and d between t.starts_on and t.ends_on order by t.starts_on limit 1
$$;
create function private.mention(p numeric) returns text language sql immutable set search_path = '' as $$
  select case when p is null then null when p >= 90 then 'Excellent' when p >= 80 then 'Très bien' when p >= 70 then 'Bien'
    when p >= 60 then 'Assez bien' when p >= 50 then 'Satisfaisant' else 'Insuffisant' end
$$;
create function private.school_name_of(s uuid, u uuid) returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(registry_name, '') from public.school_memberships where school_id = s and user_id = u),
    (select display_name from public.profiles where id = u), '')
$$;
-- La direction et le titulaire voient toute la classe.
create function private.sees_results(s uuid, c uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or private.is_head(s, c)
$$;

-- 3. Le devoir en ligne devient une épreuve, sa note devient une cote ----------
create function private.sync_homework(p_item uuid) returns void language plpgsql security definer set search_path = '' as $$
declare i public.school_items; a public.school_assessments; d date;
begin
  select * into i from public.school_items where id = p_item;
  if not found then return; end if;
  select * into a from public.school_assessments where item_id = i.id for update;
  if i.kind <> 'assignment' or not i.published or i.max_points is null then
    if a.id is not null then update public.school_assessments set published = false, updated_at = now() where id = a.id; end if;
    return;
  end if;
  if a.id is not null and not private.term_open(a.term_id) then return; end if;
  if a.id is not null and exists (select 1 from public.school_marks where assessment_id = a.id and score > i.max_points) then
    raise exception 'max_too_low' using errcode = '22023';
  end if;
  d := (coalesce(i.due_at, i.created_at) at time zone (select timezone from public.schools where id = i.school_id))::date;
  insert into public.school_assessments as x (school_id, class_id, subject_id, term_id, kind, title, held_on, max_points, published, item_id, created_by)
    values (i.school_id, i.class_id, i.subject_id, private.term_for(i.school_id, i.class_id, d), 'homework', i.title, d, i.max_points, true, i.id, i.created_by)
    on conflict (item_id) do update set class_id = excluded.class_id, subject_id = excluded.subject_id, term_id = excluded.term_id,
      title = excluded.title, held_on = excluded.held_on, max_points = excluded.max_points, published = true, updated_at = now();
end $$;
create function private.item_to_assessment() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.kind <> 'assignment' then return null; end if;
  perform private.sync_homework(new.id);
  return null;
end $$;
create trigger item_to_assessment after insert or update of kind, title, published, max_points, due_at, class_id, subject_id
  on public.school_items for each row execute function private.item_to_assessment();

create function private.submission_to_mark() returns trigger language plpgsql security definer set search_path = '' as $$
declare a uuid;
begin
  if new.score is null then return null; end if;
  select id into a from public.school_assessments where item_id = new.item_id;
  if a is null then return null; end if;
  insert into public.school_marks as m (school_id, assessment_id, student_id, status, score, comment, entered_by)
    values (new.school_id, a, new.student_id, 'graded', new.score, left(coalesce(new.feedback, ''), 300), new.graded_by)
    on conflict (assessment_id, student_id) do update set status = 'graded', score = excluded.score, comment = excluded.comment,
      entered_by = excluded.entered_by, updated_at = now()
    where (m.status, m.score, m.comment) is distinct from (excluded.status, excluded.score, excluded.comment);
  return null;
end $$;
create trigger submission_to_mark after insert or update of score, feedback on public.school_submissions
  for each row execute function private.submission_to_mark();

-- Une période clôturée ne change plus ; chaque changement laisse une trace.
create function private.guard_mark() returns trigger language plpgsql security definer set search_path = '' as $$
declare k uuid := case when tg_op = 'DELETE' then old.assessment_id else new.assessment_id end; a public.school_assessments;
begin
  select * into a from public.school_assessments where id = k;
  if not private.term_open(a.term_id) then raise exception 'term_closed' using errcode = '42501'; end if;
  if tg_op <> 'DELETE' and new.score > a.max_points then raise exception 'score_invalid' using errcode = '22023'; end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger guard_mark before insert or update or delete on public.school_marks for each row execute function private.guard_mark();
create function private.keep_mark_history() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (old.status, old.score) is not distinct from (new.status, new.score) then return null; end if;
  insert into public.school_mark_history (school_id, assessment_id, student_id, old_status, old_score, new_status, new_score, actor_id)
    values (coalesce(new.school_id, old.school_id), coalesce(new.assessment_id, old.assessment_id), coalesce(new.student_id, old.student_id),
      old.status, old.score, new.status, new.score, (select auth.uid()));
  return null;
end $$;
create trigger keep_mark_history after insert or update or delete on public.school_marks for each row execute function private.keep_mark_history();

select private.sync_homework(id) from public.school_items where kind = 'assignment' and published and max_points is not null;
insert into public.school_marks (school_id, assessment_id, student_id, status, score, comment, entered_by)
  select s.school_id, a.id, s.student_id, 'graded', s.score, left(coalesce(s.feedback, ''), 300), s.graded_by
  from public.school_submissions s join public.school_assessments a on a.item_id = s.item_id
  where s.score is not null and s.score <= a.max_points
    and exists (select 1 from public.school_memberships m where m.school_id = s.school_id and m.user_id = s.student_id);

-- 4. Le calcul, une seule fois, pour toute la classe ---------------------------
-- Matière : (points obtenus / points possibles) x maximum du bulletin, travaux et examens à part.
-- Absent sans motif : zéro. Dispensé : ne compte pas. Devoir jamais rendu après la date : zéro.
create function private.class_results(p_class uuid, p_term uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with k as (select * from public.school_classes where id = p_class),
  t as (select * from public.school_terms where id = p_term),
  eleves as (select e.user_id as id, m.created_at::date as since, private.school_name_of(e.school_id, e.user_id) as name
    from public.school_enrollments e join k on k.school_id = e.school_id and k.id = e.class_id
    join public.school_memberships m on m.school_id = e.school_id and m.user_id = e.user_id),
  epreuves as (select a.*, i.due_at from public.school_assessments a join k on k.school_id = a.school_id and k.id = a.class_id
    left join public.school_items i on i.id = a.item_id
    where a.term_id = p_term and (a.item_id is null or a.published)),
  branches as (select s.id, s.name, coalesce(p.work_max, 20) as work_max, coalesce(p.exam_max, 40) as exam_max, coalesce(p.position, 999) as position,
      coalesce((select string_agg(distinct private.school_name_of(q.school_id, q.user_id), ', ') from public.school_teacher_assignments q
        where q.school_id = k.school_id and q.class_id = k.id and q.subject_id = s.id), '') as teacher
    from k join public.school_subjects s on s.school_id = k.school_id
    left join public.school_class_subjects p on p.class_id = k.id and p.subject_id = s.id
    where p.subject_id is not null or exists (select 1 from epreuves x where x.subject_id = s.id)
      or exists (select 1 from public.school_teacher_assignments q where q.school_id = k.school_id and q.class_id = k.id and q.subject_id = s.id)),
  cotes as (select e.id as student, a.subject_id, a.max_points, a.kind = 'exam' and b.exam_max > 0 as exam,
      case when m.status = 'graded' then m.score when m.status = 'absent' then 0
        when m.status is null and a.due_at < now() and a.held_on >= e.since
          and not exists (select 1 from public.school_submissions r where r.item_id = a.item_id and r.student_id = e.id) then 0 end as score,
      coalesce(m.status, '') as status
    from eleves e cross join epreuves a join branches b on b.id = a.subject_id
    left join public.school_marks m on m.assessment_id = a.id and m.student_id = e.id),
  sommes as (select e.id as student, b.id as subject_id, b.name, b.position, b.teacher,
      round(sum(c.score) filter (where not c.exam) / nullif(sum(c.max_points) filter (where not c.exam and c.score is not null), 0) * b.work_max, 2) as work_score,
      case when count(c.score) filter (where not c.exam) > 0 then b.work_max end as work_max,
      round(sum(c.score) filter (where c.exam) / nullif(sum(c.max_points) filter (where c.exam and c.score is not null), 0) * b.exam_max, 2) as exam_score,
      case when count(c.score) filter (where c.exam) > 0 then b.exam_max end as exam_max,
      count(*) filter (where c.student is not null and c.score is null and c.status <> 'excused') as missing
    from eleves e cross join branches b left join cotes c on c.student = e.id and c.subject_id = b.id
    group by e.id, b.id, b.name, b.position, b.teacher, b.work_max, b.exam_max),
  lignes as (select *, case when work_max is null and exam_max is null then null else coalesce(work_score, 0) + coalesce(exam_score, 0) end as total,
      case when work_max is null and exam_max is null then null else coalesce(work_max, 0) + coalesce(exam_max, 0) end as total_max from sommes),
  moyennes as (select subject_id, round(avg(total / total_max * 100), 2) as class_percent from lignes group by subject_id),
  totaux as (select student, sum(total) as total, sum(total_max) as total_max, round(sum(total) / nullif(sum(total_max), 0) * 100, 2) as percent,
      sum(missing) as missing from lignes group by student),
  places as (select *, case when percent is not null then rank() over (order by percent desc nulls last) end as rank, count(percent) over () as class_size from totaux),
  jours as (select a.student_id, count(*) filter (where a.status in ('present','late')) as present, count(*) filter (where a.status = 'late') as late,
      count(*) filter (where a.status = 'absent') as absent, count(*) filter (where a.status = 'absent' and a.justified_by is not null) as justified
    from public.school_attendance a join k on k.school_id = a.school_id and k.id = a.class_id cross join t
    where a.day between t.starts_on and t.ends_on group by a.student_id)
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'total', p.total, 'total_max', p.total_max, 'percent', p.percent,
      'rank', p.rank, 'class_size', p.class_size, 'mention', private.mention(p.percent), 'missing', p.missing,
      'present', coalesce(j.present, 0), 'late', coalesce(j.late, 0), 'absent', coalesce(j.absent, 0), 'justified', coalesce(j.justified, 0),
      'conduct', r.conduct, 'remark', coalesce(r.body, ''),
      'lines', (select coalesce(jsonb_agg(jsonb_build_object('subject_id', l.subject_id, 'subject', l.name, 'teacher', l.teacher, 'position', l.position,
          'work_score', l.work_score, 'work_max', l.work_max, 'exam_score', l.exam_score, 'exam_max', l.exam_max, 'total', l.total, 'total_max', l.total_max,
          'percent', round(l.total / l.total_max * 100, 2), 'class_percent', v.class_percent, 'missing', l.missing,
          'remark', coalesce((select q.body from public.school_term_remarks q where q.term_id = p_term and q.class_id = p_class and q.student_id = e.id and q.subject_id = l.subject_id), ''))
          order by l.position, lower(l.name)), '[]'::jsonb)
        from lignes l join moyennes v on v.subject_id = l.subject_id where l.student = e.id)) order by lower(e.name), e.id), '[]'::jsonb)
  from eleves e join places p on p.student = e.id left join jours j on j.student_id = e.id
  left join public.school_term_remarks r on r.term_id = p_term and r.class_id = p_class and r.student_id = e.id and r.subject_id is null
$$;
-- L'empreinte d'un bulletin : si elle change, le parent doit signer de nouveau.
create function private.result_print(r jsonb) returns text language sql immutable set search_path = '' as $$
  select md5((r - 'name' - 'missing')::text)
$$;

create function private.write_reports(p_class uuid, p_term uuid, p_student uuid default null) returns integer
language plpgsql security definer set search_path = '' as $$
declare s uuid; r jsonb; n integer := 0; v uuid := (select auth.uid()); id_ uuid; texte text; pts text;
begin
  select k.school_id into s from public.school_classes k join public.school_terms t on t.school_id = k.school_id and t.year_id = k.year_id
    where k.id = p_class and t.id = p_term;
  if s is null then raise exception 'Invalid term' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_class::text || p_term::text, 12));
  for r in select x from jsonb_array_elements(private.class_results(p_class, p_term)) x where p_student is null or (x ->> 'id')::uuid = p_student loop
    pts := 'Points obtenus : ' || trim_scale(coalesce((r ->> 'total')::numeric, 0)) || ' / ' || trim_scale(coalesce((r ->> 'total_max')::numeric, 0));
    texte := concat_ws(' · ', pts, 'Moyenne : ' || replace(trim_scale((r ->> 'percent')::numeric)::text, '.', ',') || ' %',
      'Place : ' || (r ->> 'rank') || ' / ' || (r ->> 'class_size'), 'Mention : ' || (r ->> 'mention'),
      'Présences : ' || (r ->> 'present'), 'Retards : ' || (r ->> 'late'), 'Absences : ' || (r ->> 'absent') ||
        case when (r ->> 'justified')::int > 0 then ' (justifiées : ' || (r ->> 'justified') || ')' else '' end);
    insert into public.school_report_cards as c (school_id, class_id, student_id, term_id, summary, published, validated_by, validated_at,
        total, total_max, percent, rank, class_size, mention, present_days, late_days, absent_days, justified_days, conduct, remark, fingerprint)
      values (s, p_class, (r ->> 'id')::uuid, p_term, texte, true, v, now(), (r ->> 'total')::numeric, (r ->> 'total_max')::numeric, (r ->> 'percent')::numeric,
        (r ->> 'rank')::int, (r ->> 'class_size')::int, r ->> 'mention', (r ->> 'present')::int, (r ->> 'late')::int, (r ->> 'absent')::int, (r ->> 'justified')::int,
        r ->> 'conduct', r ->> 'remark', private.result_print(r))
      on conflict (school_id, class_id, student_id, term_id) do update set summary = excluded.summary, published = true, validated_by = excluded.validated_by,
        validated_at = now(), total = excluded.total, total_max = excluded.total_max, percent = excluded.percent, rank = excluded.rank, class_size = excluded.class_size,
        mention = excluded.mention, present_days = excluded.present_days, late_days = excluded.late_days, absent_days = excluded.absent_days,
        justified_days = excluded.justified_days, conduct = excluded.conduct, remark = excluded.remark, fingerprint = excluded.fingerprint
      returning id into id_;
    delete from public.school_report_lines where report_id = id_;
    insert into public.school_report_lines (report_id, school_id, subject_id, position, subject, teacher, work_score, work_max, exam_score, exam_max, total, total_max, percent, class_percent, remark)
      select id_, s, l.subject_id, l.position, l.subject, l.teacher, l.work_score, l.work_max, l.exam_score, l.exam_max, l.total, l.total_max, l.percent, l.class_percent, l.remark
      from jsonb_to_recordset(r -> 'lines') as l(subject_id uuid, position smallint, subject text, teacher text, work_score numeric, work_max numeric,
        exam_score numeric, exam_max numeric, total numeric, total_max numeric, percent numeric, class_percent numeric, remark text);
    insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, s, 'report.published', id_::text);
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function private.clear_report_signature() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.summary is distinct from old.summary or new.fingerprint is distinct from old.fingerprint then
    new.signed_by := null;
    new.signed_at := null;
  end if;
  return new;
end $$;
create or replace function private.notice_report() returns trigger language plpgsql security definer set search_path = '' as $$
declare cible jsonb := jsonb_build_object('page', 'school', 'school', new.school_id); p text;
begin
  if new.published and (tg_op = 'INSERT' or not old.published or new.summary is distinct from old.summary or new.fingerprint is distinct from old.fingerprint) then
    select name into p from public.school_terms where id = new.term_id;
    perform private.notify(new.student_id, 'school', 'Bulletin disponible', p, cible);
    perform private.notify(l.parent_id, 'school', 'Bulletin à signer · ' || private.person(new.student_id, new.school_id), p, cible)
      from public.school_parent_links l where l.school_id = new.school_id and l.student_id = new.student_id and l.status = 'accepted';
  end if;
  return null;
end $$;

-- 5. Ce que l'application appelle ------------------------------------------------
-- Tout ce qu'il faut pour choisir une classe, une matière et une période.
create function public.colombe_school_desk(p_school uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); chef boolean := private.school_role(p_school, array['admin']); jour date := private.school_today(p_school);
begin
  if not (chef or private.school_role(p_school, array['teacher'])) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object('admin', chef, 'today', jour,
    'terms', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'year_id', t.year_id, 'year', y.name, 'starts_on', t.starts_on, 'ends_on', t.ends_on, 'closed_at', t.closed_at)
      order by t.starts_on), '[]'::jsonb) from public.school_terms t join public.school_years y on y.id = t.year_id where t.school_id = p_school),
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'year_id', k.year_id, 'year', y.name, 'current', jour between y.starts_on and y.ends_on,
        'head_id', k.head_teacher_id, 'head', case when k.head_teacher_id is not null then private.school_name_of(p_school, k.head_teacher_id) end,
        'results', chef or private.is_head(p_school, k.id), 'roll', private.school_can(p_school, 'attendance.write', k.id),
        'called', exists (select 1 from public.school_roll_calls r where r.class_id = k.id and r.day = jour),
        'pupils', (select count(*) from public.school_enrollments e where e.school_id = p_school and e.class_id = k.id),
        'subjects', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by p.position nulls last, lower(s.name)), '[]'::jsonb)
          from public.school_subjects s left join public.school_class_subjects p on p.class_id = k.id and p.subject_id = s.id
          where s.school_id = p_school and private.school_can(p_school, 'grades.write', k.id, s.id)
            and (not chef or p.subject_id is not null or not exists (select 1 from public.school_class_subjects z where z.class_id = k.id))))
      order by y.starts_on desc, lower(k.name)), '[]'::jsonb)
      from public.school_classes k join public.school_years y on y.id = k.year_id
      where k.school_id = p_school and (chef or private.is_head(p_school, k.id) or private.school_teaches(p_school, k.id, null)
        or private.school_can(p_school, 'attendance.write', k.id))),
    'teachers', case when chef then (select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', private.school_name_of(p_school, m.user_id))), '[]'::jsonb)
      from public.school_memberships m where m.school_id = p_school and m.role = 'teacher') else '[]'::jsonb end);
end $$;

create function public.colombe_program(p_class uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'on', p.subject_id is not null,
      'work_max', coalesce(p.work_max, 20), 'exam_max', coalesce(p.exam_max, 40)) order by p.position nulls last, lower(b.name)), '[]'::jsonb)
    from public.school_subjects b left join public.school_class_subjects p on p.class_id = p_class and p.subject_id = b.id where b.school_id = s);
end $$;
create function public.colombe_save_program(p_classes uuid[], p_rows jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare c uuid; s uuid; x record;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 60 or coalesce(cardinality(p_classes), 0) not between 1 and 100 then
    raise exception 'program_invalid' using errcode = '22023';
  end if;
  foreach c in array p_classes loop
    select school_id into s from public.school_classes where id = c;
    if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
    delete from public.school_class_subjects where class_id = c;
    for x in select (r ->> 'id')::uuid as id, (r ->> 'work_max')::numeric as w, (r ->> 'exam_max')::numeric as e, n
        from jsonb_array_elements(p_rows) with ordinality as z(r, n) loop
      insert into public.school_class_subjects (school_id, class_id, subject_id, work_max, exam_max, position) values (s, c, x.id, x.w, x.e, x.n);
    end loop;
    insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'program.saved', c::text);
  end loop;
end $$;
create function public.colombe_set_head(p_class uuid, p_user uuid) returns void language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_user is not null and not exists (select 1 from public.school_memberships where school_id = s and user_id = p_user and role = 'teacher') then
    raise exception 'head_invalid' using errcode = '22023';
  end if;
  update public.school_classes set head_teacher_id = p_user where id = p_class;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'head.changed', p_class::text);
end $$;
create function public.colombe_close_term(p_term uuid, p_closed boolean) returns void language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_terms where id = p_term for update;
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  update public.school_terms set closed_at = case when p_closed then coalesce(closed_at, now()) end where id = p_term;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id)
    values ((select auth.uid()), s, case when p_closed then 'term.closed' else 'term.reopened' end, p_term::text);
end $$;

-- Le cahier de cotes : une classe, une matière, une période.
create function public.colombe_gradebook(p_class uuid, p_subject uuid, p_term uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_can(s, 'grades.write', p_class, p_subject) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object('open', private.term_open(p_term),
    'work_max', coalesce((select work_max from public.school_class_subjects where class_id = p_class and subject_id = p_subject), 20),
    'exam_max', coalesce((select exam_max from public.school_class_subjects where class_id = p_class and subject_id = p_subject), 40),
    'pupils', (select coalesce(jsonb_agg(jsonb_build_object('id', e.user_id, 'name', private.school_name_of(s, e.user_id)) order by lower(private.school_name_of(s, e.user_id))), '[]'::jsonb)
      from public.school_enrollments e where e.school_id = s and e.class_id = p_class),
    'assessments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.kind, 'title', a.title, 'held_on', a.held_on, 'max_points', a.max_points, 'published', a.published,
        'homework', a.item_id is not null,
        'marks', (select coalesce(jsonb_object_agg(m.student_id, jsonb_build_object('status', m.status, 'score', m.score, 'comment', m.comment)), '{}'::jsonb) from public.school_marks m where m.assessment_id = a.id),
        'handed', (select coalesce(jsonb_agg(r.student_id), '[]'::jsonb) from public.school_submissions r where r.item_id = a.item_id and r.score is null)) order by a.held_on desc, a.created_at desc), '[]'::jsonb)
      from public.school_assessments a where a.school_id = s and a.class_id = p_class and a.subject_id = p_subject and a.term_id = p_term and (a.item_id is null or a.published)),
    'remarks', (select coalesce(jsonb_object_agg(r.student_id, r.body), '{}'::jsonb) from public.school_term_remarks r where r.term_id = p_term and r.class_id = p_class and r.subject_id = p_subject));
end $$;

create function public.colombe_save_assessment(p_id uuid, p_class uuid, p_subject uuid, p_term uuid, p_kind text, p_title text, p_held date, p_max numeric, p_published boolean default true)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s uuid; a public.school_assessments; t text := btrim(coalesce(p_title, ''));
begin
  select k.school_id into s from public.school_classes k join public.school_terms x on x.school_id = k.school_id and x.year_id = k.year_id where k.id = p_class and x.id = p_term;
  if s is null or not private.school_can(s, 'grades.write', p_class, p_subject) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if not private.term_open(p_term) then raise exception 'term_closed' using errcode = '42501'; end if;
  if p_id is null or p_kind is null or p_kind not in ('quiz','homework','oral','practical','exam') or char_length(t) not between 1 and 180 or p_held is null
    or p_held not between (select y.starts_on from public.school_years y join public.school_terms x on x.year_id = y.id where x.id = p_term) and private.school_today(s) + 366
    or p_max is null or p_max <= 0 or p_max > 1000 then raise exception 'assessment_invalid' using errcode = '22023'; end if;
  select * into a from public.school_assessments where id = p_id for update;
  if a.id is not null then
    if a.item_id is not null then raise exception 'homework_linked' using errcode = '22023'; end if;
    if (a.class_id, a.subject_id) is distinct from (p_class, p_subject) or not private.term_open(a.term_id) then raise exception 'Forbidden' using errcode = '42501'; end if;
    if exists (select 1 from public.school_marks where assessment_id = a.id and score > p_max) then raise exception 'max_too_low' using errcode = '22023'; end if;
    update public.school_assessments set term_id = p_term, kind = p_kind, title = t, held_on = p_held, max_points = p_max, published = coalesce(p_published, true), updated_at = now() where id = p_id;
  else
    insert into public.school_assessments (id, school_id, class_id, subject_id, term_id, kind, title, held_on, max_points, published, created_by)
      values (p_id, s, p_class, p_subject, p_term, p_kind, t, p_held, p_max, coalesce(p_published, true), v);
  end if;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, s, 'assessment.saved', p_id::text);
  return p_id;
end $$;
create function public.colombe_delete_assessment(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
declare a public.school_assessments;
begin
  select * into a from public.school_assessments where id = p_id for update;
  if a.id is null or not private.school_can(a.school_id, 'grades.write', a.class_id, a.subject_id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if a.item_id is not null then raise exception 'homework_linked' using errcode = '22023'; end if;
  if not private.term_open(a.term_id) then raise exception 'term_closed' using errcode = '42501'; end if;
  delete from public.school_marks where assessment_id = p_id;
  delete from public.school_assessments where id = p_id;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), a.school_id, 'assessment.deleted', p_id::text);
end $$;

-- Toute la classe en une fois : tout passe, ou rien.
create function public.colombe_save_marks(p_assessment uuid, p_rows jsonb) returns integer language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); a public.school_assessments; x record; n integer := 0; done integer; copie uuid; b text;
begin
  select * into a from public.school_assessments where id = p_assessment for update;
  if a.id is null or not private.school_can(a.school_id, 'grades.write', a.class_id, a.subject_id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if not private.term_open(a.term_id) then raise exception 'term_closed' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 500 then raise exception 'marks_invalid' using errcode = '22023'; end if;
  for x in select (r ->> 'student')::uuid as student, nullif(r ->> 'status', '') as status, round((r ->> 'score')::numeric, 2) as score, btrim(coalesce(r ->> 'comment', '')) as comment
      from jsonb_array_elements(p_rows) r loop
    if not exists (select 1 from public.school_enrollments where school_id = a.school_id and class_id = a.class_id and user_id = x.student) then
      raise exception 'student_invalid' using errcode = '22023';
    end if;
    if x.status is null then
      delete from public.school_marks where assessment_id = a.id and student_id = x.student;
      get diagnostics done = row_count; n := n + done;
      continue;
    end if;
    if x.status not in ('graded','absent','excused') or (x.status = 'graded') <> (x.score is not null) or x.score < 0 or x.score > a.max_points or char_length(x.comment) > 300 then
      raise exception 'score_invalid' using errcode = '22023';
    end if;
    select id into copie from public.school_submissions where item_id = a.item_id and student_id = x.student;
    if copie is not null and x.status = 'graded' then
      if exists (select 1 from public.school_marks where assessment_id = a.id and student_id = x.student and status = 'graded' and score = x.score and comment = x.comment) then continue; end if;
      perform public.colombe_grade(copie, x.score, x.comment);
      n := n + 1;
      continue;
    end if;
    insert into public.school_marks as m (school_id, assessment_id, student_id, status, score, comment, entered_by)
      values (a.school_id, a.id, x.student, x.status, x.score, x.comment, v)
      on conflict (assessment_id, student_id) do update set status = excluded.status, score = excluded.score, comment = excluded.comment, entered_by = v, updated_at = now()
      where (m.status, m.score, m.comment) is distinct from (excluded.status, excluded.score, excluded.comment);
    get diagnostics done = row_count;
    if done > 0 then
      n := n + 1;
      if a.published then
        b := (select name from public.school_subjects where id = a.subject_id) || ' · ' || a.title;
        perform private.notify(x.student, 'homework', 'Nouvelle note', b, jsonb_build_object('page', 'school', 'school', a.school_id));
        perform private.notify(l.parent_id, 'homework', 'Nouvelle note · ' || private.person(x.student, a.school_id), b, jsonb_build_object('page', 'school', 'school', a.school_id))
          from public.school_parent_links l where l.school_id = a.school_id and l.student_id = x.student and l.status = 'accepted';
      end if;
    end if;
  end loop;
  if n > 0 then
    update public.school_assessments set updated_at = now() where id = a.id;
    insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, a.school_id, 'marks.saved', a.id::text);
  end if;
  return n;
end $$;

create function public.colombe_save_remark(p_class uuid, p_term uuid, p_student uuid, p_subject uuid, p_body text, p_conduct text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid; t text := btrim(coalesce(p_body, '')); c text := nullif(p_conduct, '');
begin
  select k.school_id into s from public.school_classes k join public.school_terms x on x.school_id = k.school_id and x.year_id = k.year_id where k.id = p_class and x.id = p_term;
  if s is null or not ((p_subject is null and private.sees_results(s, p_class)) or (p_subject is not null and private.school_can(s, 'grades.write', p_class, p_subject))) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if not private.term_open(p_term) then raise exception 'term_closed' using errcode = '42501'; end if;
  if char_length(t) > 400 or (c is not null and (p_subject is not null or c not in ('E','TB','B','AB','M','MA')))
    or not exists (select 1 from public.school_enrollments where school_id = s and class_id = p_class and user_id = p_student) then raise exception 'remark_invalid' using errcode = '22023'; end if;
  if t = '' and c is null then
    delete from public.school_term_remarks where term_id = p_term and class_id = p_class and student_id = p_student and subject_id is not distinct from p_subject;
  else
    insert into public.school_term_remarks (school_id, class_id, term_id, student_id, subject_id, body, conduct, updated_by)
      values (s, p_class, p_term, p_student, p_subject, t, c, (select auth.uid()))
      on conflict (term_id, class_id, student_id, subject_id) do update set body = excluded.body, conduct = excluded.conduct, updated_by = excluded.updated_by, updated_at = now();
  end if;
end $$;

-- Les résultats avant publication : la direction et le titulaire préparent la délibération.
create function public.colombe_class_results(p_class uuid, p_term uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s uuid; r jsonb;
begin
  select k.school_id into s from public.school_classes k join public.school_terms x on x.school_id = k.school_id and x.year_id = k.year_id where k.id = p_class and x.id = p_term;
  if s is null or not private.sees_results(s, p_class) then raise exception 'Forbidden' using errcode = '42501'; end if;
  r := private.class_results(p_class, p_term);
  return jsonb_build_object('admin', private.school_role(s, array['admin']), 'closed', not private.term_open(p_term),
    'pupils', (select coalesce(jsonb_agg(x || jsonb_build_object('report', c.id, 'published_at', c.validated_at, 'signed_at', c.signed_at,
        'changed', c.id is not null and c.fingerprint is distinct from private.result_print(x)) order by n), '[]'::jsonb)
      from jsonb_array_elements(r) with ordinality as z(x, n)
      left join public.school_report_cards c on c.school_id = s and c.class_id = p_class and c.term_id = p_term and c.student_id = (x ->> 'id')::uuid and c.published));
end $$;
create function public.colombe_publish_reports(p_class uuid, p_term uuid) returns integer language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return private.write_reports(p_class, p_term);
end $$;
create or replace function public.colombe_publish_report(p_school uuid, p_class uuid, p_student uuid, p_term uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  if not private.school_role(p_school, array['admin']) or not exists (select 1 from public.school_classes where id = p_class and school_id = p_school) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if private.write_reports(p_class, p_term, p_student) = 0 then raise exception 'student_invalid' using errcode = '22023'; end if;
  return (select id from public.school_report_cards where school_id = p_school and class_id = p_class and student_id = p_student and term_id = p_term);
end $$;

-- Les cotes d'un élève, pour lui, ses parents et ses professeurs.
create function public.colombe_student_marks(p_school uuid, p_student uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); equipe boolean := private.child_staff(p_school, p_student);
begin
  if not (equipe or (private.school_active(p_school) and ((v = p_student and private.school_member(p_school)) or private.parent_of(p_school, p_student)))) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.held_on desc, x.title), '[]'::jsonb) from (
    select a.id, a.subject_id, b.name as subject, a.term_id, t.name as term, a.kind, a.title, a.held_on, a.max_points, m.status, m.score, m.comment
      from public.school_marks m join public.school_assessments a on a.id = m.assessment_id join public.school_subjects b on b.id = a.subject_id
      left join public.school_terms t on t.id = a.term_id
      where m.school_id = p_school and m.student_id = p_student and (a.published or private.school_can(p_school, 'grades.write', a.class_id, a.subject_id))
      order by a.held_on desc limit 1000) x);
end $$;

-- L'appel de toute la classe.
create function public.colombe_roll(p_class uuid, p_day date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s uuid; r public.school_roll_calls;
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_can(s, 'attendance.write', p_class) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into r from public.school_roll_calls where class_id = p_class and day = p_day;
  return jsonb_build_object('today', private.school_today(s), 'taken_at', r.taken_at, 'updated_at', r.updated_at, 'taken_by', private.school_name_of(s, r.taken_by),
    'off', (select name from public.school_days_off where school_id = s and p_day between starts_on and ends_on limit 1),
    'pupils', (select coalesce(jsonb_agg(jsonb_build_object('id', e.user_id, 'name', private.school_name_of(s, e.user_id), 'status', a.status,
        'reason', a.justification, 'justified', a.justified_by is not null) order by lower(private.school_name_of(s, e.user_id))), '[]'::jsonb)
      from public.school_enrollments e left join public.school_attendance a on a.school_id = s and a.class_id = p_class and a.student_id = e.user_id and a.day = p_day
      where e.school_id = s and e.class_id = p_class));
end $$;
create function public.colombe_save_roll(p_class uuid, p_day date, p_rows jsonb) returns integer language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s uuid; x record; n integer := 0; done integer; deja boolean; jour date;
begin
  select school_id into s from public.school_classes where id = p_class;
  if s is null or not private.school_can(s, 'attendance.write', p_class) then raise exception 'Forbidden' using errcode = '42501'; end if;
  jour := private.school_today(s);
  if p_day is null or p_day > jour or p_day < jour - (case when private.school_role(s, array['admin']) then 400 else 14 end) then raise exception 'roll_day' using errcode = '22023'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 500 then raise exception 'roll_invalid' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_class::text || p_day::text, 13));
  deja := exists (select 1 from public.school_roll_calls where class_id = p_class and day = p_day);
  for x in select (r ->> 'student')::uuid as student, r ->> 'status' as status from jsonb_array_elements(p_rows) r loop
    if x.status is null or x.status not in ('present','absent','late') or not exists (select 1 from public.school_enrollments where school_id = s and class_id = p_class and user_id = x.student) then
      raise exception 'roll_invalid' using errcode = '22023';
    end if;
    insert into public.school_attendance as a (school_id, class_id, student_id, day, status) values (s, p_class, x.student, p_day, x.status)
      on conflict (school_id, class_id, student_id, day) do update set status = excluded.status,
        justification = case when excluded.status = 'present' then null else a.justification end
      where a.status <> excluded.status;
    get diagnostics done = row_count; n := n + done;
  end loop;
  insert into public.school_roll_calls (school_id, class_id, day, taken_by) values (s, p_class, p_day, v)
    on conflict (class_id, day) do update set updated_at = now();
  if n > 0 or not deja then
    insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, s, case when deja then 'roll.corrected' else 'roll.taken' end, p_class::text || ' ' || p_day);
  end if;
  return n;
end $$;
-- Une correction est annoncée au parent, comme l'absence l'avait été.
create or replace function private.notice_attendance() returns trigger language plpgsql security definer set search_path = '' as $$
declare nom text := private.person(new.student_id, new.school_id); cible jsonb := jsonb_build_object('page', 'school', 'school', new.school_id);
begin
  if new.justified_by is not null and (tg_op = 'INSERT' or old.justified_by is null) then
    perform private.notify(a, 'school', 'Absence justifiée · ' || nom, to_char(new.day, 'DD/MM'), cible) from private.school_admins(new.school_id) a;
  elsif new.day >= current_date - 7 and ((new.status in ('absent','late') and (tg_op = 'INSERT' or new.status <> old.status))
      or (new.status = 'present' and tg_op = 'UPDATE' and old.status in ('absent','late'))) then
    perform private.notify(l.parent_id, 'school', case new.status when 'late' then 'Retard · ' when 'absent' then 'Absence · ' else 'Présence corrigée · ' end || nom,
      to_char(new.day, 'DD/MM') || case when new.status = 'present' then ' · l’école a corrigé l’appel' else ' · vous pouvez la justifier' end, cible)
      from public.school_parent_links l where l.school_id = new.school_id and l.student_id = new.student_id and l.status = 'accepted';
  end if;
  return null;
end $$;

-- 6. Qui voit quoi ----------------------------------------------------------------
do $$ declare t text; begin
  foreach t in array array['school_class_subjects','school_assessments','school_marks','school_mark_history','school_term_remarks','school_roll_calls','school_report_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;
create policy program_read on public.school_class_subjects for select to authenticated using (private.school_member(school_id));
create policy assessments_read on public.school_assessments for select to authenticated using (
  private.school_can(school_id, 'grades.write', class_id, subject_id)
  or (published and (private.school_class_access(school_id, class_id, subject_id) or (private.school_active(school_id) and private.parent_in_class(school_id, class_id)))));
create function private.mark_seen(p_assessment uuid, p_student uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_assessments a where a.id = p_assessment and (private.school_can(a.school_id, 'grades.write', a.class_id, a.subject_id)
    or (a.published and private.school_active(a.school_id) and (p_student = (select auth.uid()) or private.parent_of(a.school_id, p_student)))))
$$;
create policy marks_read on public.school_marks for select to authenticated using (private.mark_seen(assessment_id, student_id));
create policy mark_history_read on public.school_mark_history for select to authenticated using (private.school_role(school_id, array['admin']));
create policy remarks_read on public.school_term_remarks for select to authenticated using (
  private.sees_results(school_id, class_id) or (subject_id is not null and private.school_can(school_id, 'grades.write', class_id, subject_id)));
create policy roll_calls_read on public.school_roll_calls for select to authenticated using (private.school_can(school_id, 'attendance.write', class_id));
create policy report_lines_read on public.school_report_lines for select to authenticated using (
  exists (select 1 from public.school_report_cards c where c.id = report_id));
-- Le professeur lit les bulletins publiés de ses classes.
create policy teacher_reads_reports on public.school_report_cards for select to authenticated using (
  published and private.school_active(school_id) and private.school_teaches(school_id, class_id, null));

revoke all on function private.school_today(uuid), private.is_head(uuid, uuid), private.term_open(uuid), private.term_for(uuid, uuid, date), private.mention(numeric),
  private.school_name_of(uuid, uuid), private.sees_results(uuid, uuid), private.sync_homework(uuid), private.item_to_assessment(), private.submission_to_mark(), private.guard_mark(),
  private.keep_mark_history(), private.class_results(uuid, uuid), private.result_print(jsonb), private.write_reports(uuid, uuid, uuid), private.mark_seen(uuid, uuid) from public, anon, authenticated;
grant execute on function private.sees_results(uuid, uuid), private.mark_seen(uuid, uuid) to authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_school_desk(uuid)','colombe_program(uuid)','colombe_save_program(uuid[],jsonb)','colombe_set_head(uuid,uuid)','colombe_close_term(uuid,boolean)',
    'colombe_gradebook(uuid,uuid,uuid)','colombe_save_assessment(uuid,uuid,uuid,uuid,text,text,date,numeric,boolean)','colombe_delete_assessment(uuid)','colombe_save_marks(uuid,jsonb)',
    'colombe_save_remark(uuid,uuid,uuid,uuid,text,text)','colombe_class_results(uuid,uuid)','colombe_publish_reports(uuid,uuid)','colombe_student_marks(uuid,uuid)',
    'colombe_roll(uuid,date)','colombe_save_roll(uuid,date,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.school_assessments, public.school_roll_calls;
  end if;
end $$;
commit;
