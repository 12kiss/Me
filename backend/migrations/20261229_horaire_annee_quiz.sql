-- L'emploi du temps de la semaine, la fin d'année et les quiz corrigés tout seuls.
begin;
create or replace function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;

-- 1. L'emploi du temps ---------------------------------------------------------------
create table public.school_timetable (
  id uuid primary key,
  school_id uuid not null,
  class_id uuid not null,
  subject_id uuid not null,
  teacher_id uuid,
  weekday smallint not null check (weekday between 1 and 7),
  starts time not null,
  ends time not null check (ends > starts),
  room text not null default '' check (char_length(room) <= 60),
  updated_at timestamptz not null default now(),
  foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade,
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id) on delete cascade,
  foreign key (school_id, teacher_id) references public.school_memberships(school_id, user_id) on update cascade on delete set null (teacher_id)
);
create index on public.school_timetable (school_id, class_id, weekday);
create index on public.school_timetable (school_id, teacher_id);
create index on public.school_timetable (school_id, subject_id);
alter table public.school_timetable enable row level security;
revoke all on public.school_timetable from public, anon, authenticated;
grant select on public.school_timetable to authenticated;
create policy timetable_read on public.school_timetable for select to authenticated using (
  private.school_staff(school_id) or private.school_class_access(school_id, class_id, null)
  or (private.school_active(school_id) and private.parent_in_class(school_id, class_id)));

create function private.plans_timetable(s uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_active(s) and private.school_role(s, array['prefect']))
$$;
-- L'emploi du temps suit les affectations : un professeur retiré laisse sa place, un nouveau la prend.
create function private.timetable_follows() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    update public.school_timetable set teacher_id = null, updated_at = now()
      where school_id = old.school_id and class_id = old.class_id and subject_id = old.subject_id and teacher_id = old.user_id;
  else
    update public.school_timetable t set teacher_id = new.user_id, updated_at = now()
      where t.school_id = new.school_id and t.class_id = new.class_id and t.subject_id = new.subject_id and t.teacher_id is null
        and private.slot_clash(t.class_id, new.user_id, t.weekday, t.starts, t.ends, '', t.id) is null;
  end if;
  return null;
end $$;
-- Qui est déjà pris à cette heure, la même année : la classe, le professeur ou la salle.
create function private.slot_clash(p_class uuid, p_teacher uuid, p_day integer, p_starts time, p_ends time, p_room text, p_id uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when t.class_id = p_class then 'class_busy' when t.teacher_id = p_teacher then 'teacher_busy' else 'room_busy' end
      || '|' || k.name || ' · ' || b.name || ' · ' || to_char(t.starts, 'HH24:MI') || ' – ' || to_char(t.ends, 'HH24:MI')
    from public.school_timetable t join public.school_classes k on k.id = t.class_id join public.school_subjects b on b.id = t.subject_id
    join public.school_classes c on c.id = p_class and c.school_id = k.school_id and c.year_id = k.year_id
    where t.id <> p_id and t.weekday = p_day and t.starts < p_ends and t.ends > p_starts
      and (t.class_id = p_class or t.teacher_id = p_teacher or (btrim(coalesce(p_room, '')) <> '' and lower(t.room) = lower(btrim(p_room))))
    order by t.class_id = p_class desc, t.teacher_id = p_teacher desc nulls last, t.starts limit 1
$$;
create trigger timetable_follows after insert or delete on public.school_teacher_assignments for each row execute function private.timetable_follows();

create function public.colombe_timetable(p_school uuid, p_class uuid default null) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); equipe boolean := private.school_staff(p_school); chef boolean := private.plans_timetable(p_school); jour date := private.school_today(p_school); miennes uuid[];
begin
  if not equipe and not (private.school_active(p_school) and private.school_member(p_school)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select coalesce(array_agg(k.id), '{}') into miennes from public.school_classes k join public.school_years y on y.id = k.year_id
    where k.school_id = p_school and y.ends_on >= jour and (equipe
      or exists (select 1 from public.school_enrollments e where e.school_id = p_school and e.class_id = k.id and (e.user_id = v or private.parent_of(p_school, e.user_id))));
  if p_class is not null and not (p_class = any (miennes)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object('manage', chef, 'today', extract(isodow from jour),
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name || case when y.starts_on > jour then ' · ' || y.name else '' end) order by y.starts_on, lower(k.name)), '[]'::jsonb)
      from public.school_classes k join public.school_years y on y.id = k.year_id where k.id = any (miennes)),
    'slots', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'class_id', t.class_id, 'class', k.name, 'subject_id', t.subject_id, 'subject', b.name,
        'teacher_id', t.teacher_id, 'teacher', case when t.teacher_id is not null then private.school_name_of(p_school, t.teacher_id) end,
        'weekday', t.weekday, 'starts', to_char(t.starts, 'HH24:MI'), 'ends', to_char(t.ends, 'HH24:MI'), 'room', t.room) order by t.weekday, t.starts, lower(k.name)), '[]'::jsonb)
      from public.school_timetable t join public.school_classes k on k.id = t.class_id join public.school_subjects b on b.id = t.subject_id join public.school_years y on y.id = k.year_id
      where t.school_id = p_school and case when p_class is not null then t.class_id = p_class
        when equipe then t.teacher_id = v and jour between y.starts_on and y.ends_on else t.class_id = any (miennes) and y.starts_on <= jour end),
    'choices', case when chef and p_class is not null then (select coalesce(jsonb_agg(jsonb_build_object('subject_id', b.id, 'subject', b.name, 'teacher_id', a.user_id,
          'teacher', case when a.user_id is not null then private.school_name_of(p_school, a.user_id) end) order by lower(b.name)), '[]'::jsonb)
        from public.school_subjects b left join public.school_teacher_assignments a on a.school_id = p_school and a.class_id = p_class and a.subject_id = b.id
        where b.school_id = p_school and (a.user_id is not null or exists (select 1 from public.school_class_subjects p where p.class_id = p_class and p.subject_id = b.id)
          or not exists (select 1 from public.school_class_subjects p where p.class_id = p_class))) else '[]'::jsonb end);
end $$;
create function public.colombe_save_slot(p_id uuid, p_class uuid, p_subject uuid, p_teacher uuid, p_day integer, p_starts time, p_ends time, p_room text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_classes where id = p_class); r text := regexp_replace(btrim(coalesce(p_room, '')), '\s+', ' ', 'g'); pris text;
begin
  if s is null or not private.plans_timetable(s) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or p_day is null or p_day not between 1 and 7 or p_starts is null or p_ends is null or p_ends <= p_starts or char_length(r) > 60
    or not exists (select 1 from public.school_subjects where id = p_subject and school_id = s)
    or (p_teacher is not null and not exists (select 1 from public.school_teacher_assignments where school_id = s and class_id = p_class and subject_id = p_subject and user_id = p_teacher)) then
    raise exception 'slot_invalid' using errcode = '22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(s::text, 15));
  pris := private.slot_clash(p_class, p_teacher, p_day, p_starts, p_ends, r, p_id);
  if pris is not null then raise exception '%', split_part(pris, '|', 1) using errcode = '23P01', detail = substr(pris, position('|' in pris) + 1); end if;
  insert into public.school_timetable as t (id, school_id, class_id, subject_id, teacher_id, weekday, starts, ends, room)
    values (p_id, s, p_class, p_subject, p_teacher, p_day, p_starts, p_ends, r)
    on conflict (id) do update set subject_id = excluded.subject_id, teacher_id = excluded.teacher_id, weekday = excluded.weekday, starts = excluded.starts,
      ends = excluded.ends, room = excluded.room, updated_at = now() where t.school_id = s and t.class_id = p_class;
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
  return p_id;
end $$;
create function public.colombe_delete_slot(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.school_timetable where id = p_id and private.plans_timetable(school_id);
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
end $$;
-- Les cours du jour entrent dans la journée d'école, donc dans le calendrier et l'accueil.
create function private.day_lessons(v uuid, s uuid, p_klass text, p_role text, p_day date) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('starts', (p_day + t.starts) at time zone z.timezone, 'ends', (p_day + t.ends) at time zone z.timezone,
      'title', b.name, 'with', case when p_role = 'teacher' then k.name when t.teacher_id is not null then private.school_name_of(s, t.teacher_id) else '' end, 'room', t.room) order by t.starts), '[]'::jsonb)
    from public.school_timetable t join public.school_classes k on k.id = t.class_id join public.school_years y on y.id = k.year_id
    join public.school_subjects b on b.id = t.subject_id join public.schools z on z.id = s
    where t.school_id = s and t.weekday = extract(isodow from p_day) and p_day between y.starts_on and y.ends_on
      and case when p_role in ('student','parent') then k.name = p_klass else t.teacher_id = v end
$$;
create or replace function public.colombe_school_days(p_from date, p_days integer default 1) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(d) || jsonb_build_object('lessons', case when d.off is null then private.day_lessons(private.require_user(), d.school_id, d.klass, d.role, d.day) else '[]'::jsonb end)
    order by d.day, d.starts, d.school, d.child), '[]'::jsonb)
  from private.school_days(private.require_user(), p_from, least(greatest(coalesce(p_days, 1), 1), 62)) d
$$;
-- Un élève garde ses anciennes classes : seule celle de l'année compte pour sa journée et ses professeurs.
select pg_temp.patch('private.school_days(uuid,date,integer)', 'where exists (select 1 from public.school_subscriptions b',
  'where (g.class_id is null or exists (select 1 from public.school_years w where w.id = k.year_id and j.day between w.starts_on and w.ends_on)) and exists (select 1 from public.school_subscriptions b');
select pg_temp.patch('public.colombe_child_contacts(uuid,uuid)', 'where t.school_id = p_school and t.user_id = m.user_id)',
  'join public.school_classes q on q.id = t.class_id join public.school_years w on w.id = q.year_id and w.ends_on >= current_date - 30 where t.school_id = p_school and t.user_id = m.user_id)');

-- 2. La fin d'année ---------------------------------------------------------------------
create table public.school_decisions (
  school_id uuid not null,
  class_id uuid not null,
  student_id uuid not null,
  decision text not null check (decision in ('passed','deliberated','second_session','repeat','leaves')),
  note text not null default '' check (char_length(note) <= 300),
  total numeric(10,2), total_max numeric(10,2), percent numeric(5,2), rank integer, class_size integer,
  published_at timestamptz,
  moved_to uuid,
  decided_by uuid references auth.users(id) on delete set null,
  decided_at timestamptz not null default now(),
  primary key (class_id, student_id),
  foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade,
  foreign key (school_id, moved_to) references public.school_classes(school_id, id) on delete set null (moved_to),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
create index on public.school_decisions (school_id, class_id);
create index on public.school_decisions (school_id, student_id);
create index on public.school_decisions (school_id, moved_to);
create index on public.school_decisions (decided_by);
alter table public.school_decisions enable row level security;
revoke all on public.school_decisions from public, anon, authenticated;
grant select on public.school_decisions to authenticated;
create policy decisions_read on public.school_decisions for select to authenticated using (private.sees_results(school_id, class_id)
  or (published_at is not null and private.school_active(school_id) and ((student_id = (select auth.uid()) and private.school_member(school_id)) or private.parent_of(school_id, student_id))));

-- Le total de l'année : les bulletins publiés, additionnés. Rien n'est recalculé autrement.
create function private.year_results(p_class uuid) returns table (student uuid, name text, total numeric, total_max numeric, percent numeric, rank integer, class_size integer, terms jsonb)
language sql stable security definer set search_path = '' as $$
  with sommes as (select e.user_id as student, private.school_name_of(e.school_id, e.user_id) as name, sum(r.total) as total, sum(r.total_max) as total_max,
      round(sum(r.total) / nullif(sum(r.total_max), 0) * 100, 2) as percent,
      coalesce(jsonb_object_agg(r.term_id, r.percent) filter (where r.term_id is not null), '{}'::jsonb) as terms
    from public.school_enrollments e left join public.school_report_cards r on r.school_id = e.school_id and r.class_id = e.class_id and r.student_id = e.user_id and r.published
    where e.class_id = p_class group by e.school_id, e.user_id)
  select student, name, total, total_max, percent, case when percent is not null then (rank() over (order by percent desc nulls last))::int end, (count(percent) over ())::int, terms from sommes
$$;
create function public.colombe_year_end(p_class uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare k public.school_classes; y public.school_years;
begin
  select * into k from public.school_classes where id = p_class;
  if k.id is null or not private.sees_results(k.school_id, k.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into y from public.school_years where id = k.year_id;
  return jsonb_build_object('class', k.name, 'year', y.name, 'admin', private.school_role(k.school_id, array['admin']), 'decide', private.plans_timetable(k.school_id),
    'published', exists (select 1 from public.school_decisions where class_id = k.id and published_at is not null),
    'terms', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by t.starts_on), '[]'::jsonb) from public.school_terms t where t.year_id = k.year_id),
    'next', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name || ' · ' || w.name) order by w.starts_on, lower(n.name)), '[]'::jsonb)
      from public.school_classes n join public.school_years w on w.id = n.year_id where n.school_id = k.school_id and w.starts_on > y.starts_on),
    'pupils', (select coalesce(jsonb_agg(jsonb_build_object('id', r.student, 'name', r.name, 'total', r.total, 'total_max', r.total_max, 'percent', r.percent, 'rank', r.rank, 'class_size', r.class_size,
        'terms', r.terms, 'decision', d.decision, 'note', coalesce(d.note, ''), 'moved', m.name) order by r.rank nulls last, lower(r.name)), '[]'::jsonb)
      from private.year_results(p_class) r left join public.school_decisions d on d.class_id = p_class and d.student_id = r.student left join public.school_classes m on m.id = d.moved_to));
end $$;
create function public.colombe_save_decisions(p_class uuid, p_rows jsonb) returns integer language plpgsql security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_classes where id = p_class); x record; n integer := 0;
begin
  if s is null or not private.plans_timetable(s) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 500 then raise exception 'decision_invalid' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_class::text, 16));
  if exists (select 1 from public.school_decisions where class_id = p_class and published_at is not null) then raise exception 'decision_published' using errcode = '42501'; end if;
  for x in select (r ->> 'student')::uuid as student, r ->> 'decision' as decision, btrim(coalesce(r ->> 'note', '')) as note from jsonb_array_elements(p_rows) r loop
    if x.decision is null or x.decision not in ('passed','deliberated','second_session','repeat','leaves') or char_length(x.note) > 300
      or not exists (select 1 from public.school_enrollments where school_id = s and class_id = p_class and user_id = x.student) then raise exception 'decision_invalid' using errcode = '22023'; end if;
    insert into public.school_decisions (school_id, class_id, student_id, decision, note, decided_by) values (s, p_class, x.student, x.decision, x.note, (select auth.uid()))
      on conflict (class_id, student_id) do update set decision = excluded.decision, note = excluded.note, decided_by = excluded.decided_by, decided_at = now();
    n := n + 1;
  end loop;
  return n;
end $$;
-- Publier fige les points de l'année et prévient l'élève et ses parents. Rouvrir reste possible tant que personne n'est passé.
create function public.colombe_publish_decisions(p_class uuid, p_open boolean default false) returns integer language plpgsql security definer set search_path = '' as $$
declare s uuid := (select school_id from public.school_classes where id = p_class); d record; n integer := 0; an text; cible jsonb;
begin
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_class::text, 16));
  if p_open then
    if exists (select 1 from public.school_decisions where class_id = p_class and moved_to is not null) then raise exception 'already_moved' using errcode = '42501'; end if;
    update public.school_decisions set published_at = null where class_id = p_class;
    insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'year.reopened', p_class::text);
    return 0;
  end if;
  if exists (select 1 from public.school_enrollments e where e.class_id = p_class and not exists (select 1 from public.school_decisions z where z.class_id = p_class and z.student_id = e.user_id))
    or not exists (select 1 from public.school_enrollments where class_id = p_class) then raise exception 'decision_missing' using errcode = '22023'; end if;
  select y.name into an from public.school_years y join public.school_classes k on k.year_id = y.id where k.id = p_class;
  cible := jsonb_build_object('page', 'school', 'school', s);
  for d in update public.school_decisions z set published_at = now(), total = r.total, total_max = r.total_max, percent = r.percent, rank = r.rank, class_size = r.class_size
      from private.year_results(p_class) r where z.class_id = p_class and z.student_id = r.student and z.published_at is null returning z.student_id loop
    perform private.notify(d.student_id, 'school', 'Décision de fin d’année', an, cible);
    perform private.notify(l.parent_id, 'school', 'Décision de fin d’année · ' || private.person(d.student_id, s), an, cible)
      from public.school_parent_links l where l.school_id = s and l.student_id = d.student_id and l.status = 'accepted';
    n := n + 1;
  end loop;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'year.published', p_class::text);
  return n;
end $$;
-- Le passage : l'élève entre dans sa classe de la nouvelle année et garde l'ancienne dans son histoire.
create function public.colombe_promote(p_class uuid, p_next uuid, p_repeat uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare k public.school_classes; d record; vers uuid; passes integer := 0; doubles integer := 0;
begin
  select * into k from public.school_classes where id = p_class;
  if k.id is null or not private.school_role(k.school_id, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if (p_next is null and p_repeat is null) or exists (select 1 from unnest(array[p_next, p_repeat]) c where c is not null and not exists (
      select 1 from public.school_classes n join public.school_years w on w.id = n.year_id join public.school_years y on y.id = k.year_id
      where n.id = c and n.school_id = k.school_id and w.starts_on > y.starts_on)) then raise exception 'class_invalid' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_class::text, 16));
  if not exists (select 1 from public.school_decisions where class_id = p_class and published_at is not null) then raise exception 'decision_missing' using errcode = '22023'; end if;
  for d in select z.* from public.school_decisions z where z.class_id = p_class and z.published_at is not null and z.moved_to is null
      and z.decision in ('passed','deliberated','repeat') and private.is_student(k.school_id, z.student_id) loop
    vers := case when d.decision = 'repeat' then p_repeat else p_next end;
    continue when vers is null;
    insert into public.school_enrollments (school_id, class_id, user_id) values (k.school_id, vers, d.student_id) on conflict do nothing;
    update public.school_decisions set moved_to = vers where class_id = p_class and student_id = d.student_id;
    if d.decision = 'repeat' then doubles := doubles + 1; else passes := passes + 1; end if;
  end loop;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), k.school_id, 'year.promoted', p_class::text);
  return jsonb_build_object('passed', passes, 'repeat', doubles);
end $$;
-- La nouvelle année reprend les classes, les périodes, le programme, les professeurs, les cours et l'emploi du temps.
create function public.colombe_new_year(p_school uuid, p_from uuid, p_name text, p_starts date, p_ends date, p_lessons boolean default true) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); y public.school_years; a uuid; k record; c uuid; co record; cn uuid; m record; mn uuid; ecart integer; n integer := 0; t text := btrim(coalesce(p_name, ''));
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into y from public.school_years where id = p_from and school_id = p_school;
  if y.id is null or char_length(t) not between 1 and 60 or p_starts is null or p_ends is null or p_starts <= y.ends_on or p_ends <= p_starts or p_ends > p_starts + 400 then raise exception 'year_invalid' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text, 17));
  if exists (select 1 from public.school_years where school_id = p_school and (lower(name) = lower(t) or (starts_on <= p_ends and ends_on >= p_starts))) then raise exception 'year_exists' using errcode = '23505'; end if;
  insert into public.school_years (school_id, name, starts_on, ends_on) values (p_school, t, p_starts, p_ends) returning id into a;
  ecart := p_starts - y.starts_on;
  insert into public.school_terms (school_id, year_id, name, starts_on, ends_on)
    select p_school, a, name, least(starts_on + ecart, p_ends), case when ends_on = y.ends_on then p_ends else greatest(least(ends_on + ecart, p_ends), least(starts_on + ecart, p_ends)) end
    from public.school_terms where year_id = y.id;
  for k in select * from public.school_classes where school_id = p_school and year_id = y.id loop
    insert into public.school_classes (school_id, year_id, name, faculty_id, head_teacher_id) values (p_school, a, k.name, k.faculty_id, k.head_teacher_id) returning id into c;
    n := n + 1;
    insert into public.school_class_subjects (school_id, class_id, subject_id, work_max, exam_max, position)
      select school_id, c, subject_id, work_max, exam_max, position from public.school_class_subjects where class_id = k.id;
    insert into public.school_hours (school_id, class_id, weekdays, starts, break_starts, break_ends, break2_starts, break2_ends, ends)
      select school_id, c, weekdays, starts, break_starts, break_ends, break2_starts, break2_ends, ends from public.school_hours where school_id = p_school and class_id = k.id;
    for co in select * from public.school_courses where school_id = p_school and class_id = k.id loop
      insert into public.school_courses (school_id, class_id, subject_id, title, about, credits, published, created_by)
        values (p_school, c, co.subject_id, co.title, co.about, co.credits, co.published, v) returning id into cn;
      continue when not coalesce(p_lessons, true);
      for m in select * from public.school_modules where course_id = co.id loop
        insert into public.school_modules (school_id, course_id, title, position) values (p_school, cn, m.title, m.position) returning id into mn;
        insert into public.school_lessons (school_id, module_id, title, body, resource_url, object_path, minutes, position, published)
          select school_id, mn, title, body, resource_url, object_path, minutes, position, published from public.school_lessons where module_id = m.id;
      end loop;
    end loop;
    insert into public.school_teacher_assignments (school_id, class_id, subject_id, user_id)
      select school_id, c, subject_id, user_id from public.school_teacher_assignments where school_id = p_school and class_id = k.id;
    insert into public.school_timetable (id, school_id, class_id, subject_id, teacher_id, weekday, starts, ends, room)
      select gen_random_uuid(), school_id, c, subject_id, teacher_id, weekday, starts, ends, room from public.school_timetable where class_id = k.id;
  end loop;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, p_school, 'year.created', a::text);
  return jsonb_build_object('year', a, 'classes', n);
end $$;

-- 3. Les quiz ------------------------------------------------------------------------------
-- Un quiz est un devoir : il arrive dans le calendrier, et sa note dans le bulletin.
alter table public.school_items add column quiz boolean not null default false, add column minutes smallint check (minutes between 1 and 300),
  add constraint school_items_quiz_check check (not quiz or kind = 'assignment');
create table private.quiz_questions (
  id uuid primary key,
  item_id uuid not null references public.school_items(id) on delete cascade,
  position smallint not null,
  kind text not null check (kind in ('one','many','text')),
  body text not null check (char_length(btrim(body)) between 1 and 1000),
  choices text[] not null default '{}',
  answer jsonb not null,
  points numeric(5,2) not null check (points > 0 and points <= 100),
  why text not null default '' check (char_length(why) <= 1000)
);
create index on private.quiz_questions (item_id, position);
create table private.quiz_tries (
  item_id uuid not null references public.school_items(id) on delete cascade,
  school_id uuid not null,
  student_id uuid not null,
  started_at timestamptz,
  extra smallint not null default 0,
  primary key (item_id, student_id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
create index on private.quiz_tries (school_id, student_id);
create table private.quiz_copies (
  submission_id uuid primary key references public.school_submissions(id) on delete cascade,
  answers jsonb not null
);
alter table private.quiz_questions enable row level security;
alter table private.quiz_tries enable row level security;
alter table private.quiz_copies enable row level security;
revoke all on private.quiz_questions, private.quiz_tries, private.quiz_copies from public, anon, authenticated;

-- « Bunia », « BUNIA. » et « bunia » sont la même réponse ; 3,50 et 3.5 aussi.
create function private.quiz_plain(t text) returns text language plpgsql immutable set search_path = '' as $$
declare r text := translate(lower(btrim(regexp_replace(coalesce(t, ''), '\s+', ' ', 'g'))), 'àâäáãéèêëíìîïóòôöõúùûüçñ’', 'aaaaaeeeeiiiiooooouuuucn''');
begin
  r := btrim(r, ' .!');
  if r ~ '^-?[0-9]{1,15}([.,][0-9]{1,10})?$' then return trim_scale(replace(r, ',', '.')::numeric)::text; end if;
  return r;
end $$;
create function private.quiz_right(k text, juste jsonb, donne jsonb) returns boolean language sql immutable set search_path = '' as $$
  select case when donne is null or jsonb_typeof(donne) <> 'array' or jsonb_array_length(donne) = 0 then false
    when k = 'text' then exists (select 1 from jsonb_array_elements_text(juste) j where private.quiz_plain(j) = private.quiz_plain(donne ->> 0))
    else juste @> donne and donne @> juste end
$$;
create function private.quiz_score(p_item uuid, r jsonb) returns numeric language sql stable security definer set search_path = '' as $$
  select coalesce(sum(points) filter (where private.quiz_right(kind, answer, r -> id::text)), 0) from private.quiz_questions where item_id = p_item
$$;
-- La copie en mots, pour que le professeur la lise comme les autres.
create function private.quiz_words(p_item uuid, r jsonb) returns text language sql stable security definer set search_path = '' as $$
  select left(string_agg(n || '. ' || coalesce(mots, '—'), E'\n' order by n), 20000) from (
    select row_number() over (order by q.position) as n, case when q.kind = 'text' then nullif(left(r -> q.id::text ->> 0, 300), '')
      else (select string_agg(q.choices[(i)::int + 1], ', ' order by i) from jsonb_array_elements_text(case when jsonb_typeof(r -> q.id::text) = 'array' then r -> q.id::text else '[]'::jsonb end) i where i ~ '^[0-9]{1,2}$') end as mots
    from private.quiz_questions q where q.item_id = p_item) x
$$;
select pg_temp.patch('private.can_submit(uuid,uuid,uuid)', $a$x.kind='assignment'$a$, $a$x.kind='assignment' and not x.quiz$a$);
select pg_temp.patch('private.count_attempt()', 'if old.attempts >= most', 'if old.attempts >= most and not exists (select 1 from public.school_items where id = new.item_id and quiz)');
select pg_temp.patch('private.sync_homework(uuid)', $a$'homework', i.title$a$, $a$case when i.quiz then 'quiz' else 'homework' end, i.title$a$);

create function public.colombe_save_quiz(p_id uuid, p_class uuid, p_subject uuid, p_title text, p_body text, p_due timestamptz, p_tries integer, p_minutes integer, p_publish boolean, p_questions jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s uuid := (select school_id from public.school_classes where id = p_class); i public.school_items; x record; t text := btrim(coalesce(p_title, '')); bons integer; copies boolean; somme numeric;
begin
  select * into i from public.school_items where id = p_id for update;
  if s is null or not private.school_edit_item(s, p_class, p_subject) or (i.id is not null and (i.school_id <> s or not i.quiz or not private.school_edit_item(s, i.class_id, i.subject_id))) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  copies := i.id is not null and (exists (select 1 from public.school_submissions where item_id = p_id) or exists (select 1 from private.quiz_tries where item_id = p_id));
  if copies then raise exception 'quiz_started' using errcode = '42501'; end if;
  if p_id is null or char_length(t) not between 1 and 180 or char_length(coalesce(p_body, '')) > 5000 or coalesce(p_tries, 1) not between 1 and 20 or coalesce(p_minutes, 1) not between 1 and 300
    or p_questions is null or jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) not between 1 and 100 then raise exception 'quiz_invalid' using errcode = '22023'; end if;
  if i.id is null then
    insert into public.school_items (id, school_id, class_id, subject_id, kind, title, quiz, published, created_by) values (p_id, s, p_class, p_subject, 'assignment', t, true, false, v);
  end if;
  delete from private.quiz_questions where item_id = p_id;
  for x in select r.value as q, r.ordinality as rang from jsonb_array_elements(p_questions) with ordinality r loop
    select count(*) into bons from jsonb_array_elements_text(case when jsonb_typeof(x.q -> 'answer') = 'array' then x.q -> 'answer' else '[]'::jsonb end) j
      where case when x.q ->> 'kind' = 'text' then private.quiz_plain(j) <> '' and char_length(j) <= 300
        else j ~ '^[0-9]$' and j::int < jsonb_array_length(x.q -> 'choices') end;
    if bons = 0 or bons <> jsonb_array_length(x.q -> 'answer') or (x.q ->> 'kind' = 'one' and bons <> 1) or (x.q ->> 'kind' = 'text' and bons > 10) or (x.q ->> 'kind' <> 'text' and (jsonb_array_length(x.q -> 'choices') not between 2 and 8
        or exists (select 1 from jsonb_array_elements_text(x.q -> 'choices') h where char_length(btrim(h)) not between 1 and 300))) then raise exception 'quiz_invalid' using errcode = '22023'; end if;
    insert into private.quiz_questions (id, item_id, position, kind, body, choices, answer, points, why) values (gen_random_uuid(), p_id, x.rang, x.q ->> 'kind', btrim(x.q ->> 'body'),
      case when x.q ->> 'kind' = 'text' then '{}' else array(select btrim(h) from jsonb_array_elements_text(x.q -> 'choices') h) end,
      x.q -> 'answer', coalesce((x.q ->> 'points')::numeric, 1), btrim(coalesce(x.q ->> 'why', '')));
  end loop;
  select sum(points) into somme from private.quiz_questions where item_id = p_id;
  update public.school_items set title = t, body = btrim(coalesce(p_body, '')), class_id = p_class, subject_id = p_subject,
    course_id = (select c.id from public.school_courses c where c.school_id = s and c.class_id = p_class and c.subject_id = p_subject order by c.published desc, c.created_at limit 1),
    due_at = p_due, max_attempts = coalesce(p_tries, 1), minutes = p_minutes, max_points = somme, published = coalesce(p_publish, false), updated_at = now() where id = p_id;
  return p_id;
end $$;

-- Ce que chacun voit : l'élève n'a jamais les réponses avant la fin ; le professeur a tout.
create function public.colombe_quiz(p_item uuid, p_student uuid default null) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); i public.school_items; prof boolean; w uuid; c public.school_submissions; e private.quiz_tries; r jsonb; reste integer; fini boolean; voit boolean;
begin
  select * into i from public.school_items where id = p_item and quiz;
  prof := i.id is not null and (private.can_grade(i.school_id, i.id) or private.school_edit_item(i.school_id, i.class_id, i.subject_id));
  w := case when prof then p_student else coalesce(p_student, v) end;
  if i.id is null or not (prof or (i.published and private.school_active(i.school_id) and ((w = v and private.school_member(i.school_id)
      and exists (select 1 from public.school_enrollments where school_id = i.school_id and class_id = i.class_id and user_id = v)) or private.parent_of(i.school_id, w)))) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into c from public.school_submissions where item_id = i.id and student_id = w;
  select * into e from private.quiz_tries where item_id = i.id and student_id = w;
  select answers into r from private.quiz_copies where submission_id = c.id;
  reste := greatest(i.max_attempts + coalesce(e.extra, 0) - coalesce(c.attempts, 0), 0);
  fini := i.due_at < now() or reste = 0;
  voit := prof or (c.id is not null and coalesce(fini, false));
  return jsonb_build_object('id', i.id, 'title', i.title, 'body', i.body, 'class_id', i.class_id, 'subject_id', i.subject_id, 'due_at', i.due_at, 'minutes', i.minutes, 'tries', i.max_attempts,
    'max', i.max_points, 'published', i.published, 'teacher', prof, 'now', now(),
    'locked', prof and (exists (select 1 from public.school_submissions where item_id = i.id) or exists (select 1 from private.quiz_tries where item_id = i.id)),
    'left', reste, 'over', coalesce(fini, false), 'started_at', e.started_at, 'score', c.score, 'done', c.id is not null, 'pupil', case when prof and w is not null then private.school_name_of(i.school_id, w) end,
    'questions', case when prof or voit or (w = v and not coalesce(fini, false) and (i.minutes is null or e.started_at is not null)) then (select coalesce(jsonb_agg(jsonb_build_object(
        'id', q.id, 'kind', q.kind, 'body', q.body, 'choices', to_jsonb(q.choices), 'points', q.points)
        || case when voit then jsonb_build_object('answer', q.answer, 'why', q.why) else '{}'::jsonb end
        || case when voit and c.id is not null then jsonb_build_object('given', r -> q.id::text, 'right', private.quiz_right(q.kind, q.answer, r -> q.id::text)) else '{}'::jsonb end
        || case when prof and p_student is null then jsonb_build_object('good', (select count(*) from public.school_submissions z join private.quiz_copies y on y.submission_id = z.id
          where z.item_id = i.id and private.quiz_right(q.kind, q.answer, y.answers -> q.id::text))) else '{}'::jsonb end order by q.position), '[]'::jsonb)
      from private.quiz_questions q where q.item_id = i.id) else '[]'::jsonb end,
    'count', (select count(*) from private.quiz_questions where item_id = i.id),
    'copies', case when prof and p_student is null then (select coalesce(jsonb_agg(jsonb_build_object('id', g.user_id, 'name', private.school_name_of(i.school_id, g.user_id), 'score', z.score, 'attempts', z.attempts,
        'started_at', x.started_at) order by lower(private.school_name_of(i.school_id, g.user_id))), '[]'::jsonb)
      from public.school_enrollments g left join public.school_submissions z on z.item_id = i.id and z.student_id = g.user_id left join private.quiz_tries x on x.item_id = i.id and x.student_id = g.user_id
      where g.school_id = i.school_id and g.class_id = i.class_id) else '[]'::jsonb end);
end $$;
-- L'élève peut-il répondre maintenant ? Rend le quiz, ou s'arrête avec la raison.
create function private.quiz_open(p_item uuid) returns public.school_items language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); i public.school_items; faits integer; plus integer;
begin
  select * into i from public.school_items where id = p_item and quiz and published;
  if i.id is null or not (private.school_active(i.school_id) and private.school_role(i.school_id, array['student'])
      and exists (select 1 from public.school_enrollments where school_id = i.school_id and class_id = i.class_id and user_id = v)) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select attempts into faits from public.school_submissions where item_id = i.id and student_id = v;
  select extra into plus from private.quiz_tries where item_id = i.id and student_id = v;
  if coalesce(faits, 0) >= i.max_attempts + coalesce(plus, 0) then raise exception 'attempts_reached' using errcode = '23514'; end if;
  return i;
end $$;
create function public.colombe_quiz_start(p_item uuid) returns timestamptz language plpgsql security definer set search_path = '' as $$
declare i public.school_items := private.quiz_open(p_item); d timestamptz;
begin
  if i.due_at < now() then raise exception 'quiz_late' using errcode = '22023'; end if;
  insert into private.quiz_tries as t (item_id, school_id, student_id, started_at) values (i.id, i.school_id, (select auth.uid()), now())
    on conflict (item_id, student_id) do update set started_at = coalesce(t.started_at, now()) returning started_at into d;
  return d;
end $$;
create function public.colombe_quiz_submit(p_item uuid, p_answers jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); i public.school_items; e private.quiz_tries; r jsonb; n numeric; k uuid; avant numeric;
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_item::text || v::text, 18));
  i := private.quiz_open(p_item);
  select * into e from private.quiz_tries where item_id = i.id and student_id = v;
  -- Trois minutes de plus : une connexion lente ne doit pas faire perdre la copie.
  if (i.minutes is not null and (e.started_at is null or now() > e.started_at + make_interval(mins => i.minutes + 3)))
    or now() > i.due_at + interval '3 minutes' then raise exception 'quiz_late' using errcode = '22023'; end if;
  if p_answers is null or jsonb_typeof(p_answers) <> 'object' or char_length(p_answers::text) > 60000 then raise exception 'quiz_invalid' using errcode = '22023'; end if;
  select coalesce(jsonb_object_agg(q.id, p_answers -> q.id::text), '{}'::jsonb) into r from private.quiz_questions q where q.item_id = i.id and jsonb_typeof(p_answers -> q.id::text) = 'array';
  n := private.quiz_score(i.id, r);
  select id, score into k, avant from public.school_submissions where item_id = i.id and student_id = v for update;
  if k is null then
    insert into public.school_submissions (school_id, item_id, student_id, answer, score, graded_at) values (i.school_id, i.id, v, private.quiz_words(i.id, r), n, now()) returning id into k;
    insert into private.quiz_copies (submission_id, answers) values (k, r);
  elsif n >= coalesce(avant, 0) then
    -- La meilleure copie compte.
    update public.school_submissions set answer = private.quiz_words(i.id, r), score = n, attempts = attempts + 1, submitted_at = now(), graded_at = now() where id = k;
    insert into private.quiz_copies (submission_id, answers) values (k, r) on conflict (submission_id) do update set answers = excluded.answers;
  else
    update public.school_submissions set attempts = attempts + 1 where id = k;
  end if;
  update private.quiz_tries set started_at = null where item_id = i.id and student_id = v;
  return jsonb_build_object('score', n, 'max', i.max_points, 'best', greatest(n, coalesce(avant, 0)));
end $$;
-- Le professeur donne un essai de plus : panne, maladie, connexion coupée.
create function public.colombe_quiz_again(p_item uuid, p_student uuid) returns void language plpgsql security definer set search_path = '' as $$
declare i public.school_items;
begin
  select * into i from public.school_items where id = p_item and quiz;
  if i.id is null or not private.can_grade(i.school_id, i.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if not exists (select 1 from public.school_enrollments where school_id = i.school_id and class_id = i.class_id and user_id = p_student) then raise exception 'student_invalid' using errcode = '22023'; end if;
  insert into private.quiz_tries as t (item_id, school_id, student_id, extra) values (i.id, i.school_id, p_student, case when exists (select 1 from public.school_submissions where item_id = i.id and student_id = p_student) then 1 else 0 end)
    on conflict (item_id, student_id) do update set started_at = null, extra = t.extra + excluded.extra where t.extra < 20;
end $$;
-- Une bonne réponse mal choisie se corrige, et toutes les copies sont recomptées.
create function public.colombe_quiz_fix(p_question uuid, p_answer jsonb) returns integer language plpgsql security definer set search_path = '' as $$
declare q private.quiz_questions; i public.school_items; n integer;
begin
  select * into q from private.quiz_questions where id = p_question for update;
  select * into i from public.school_items where id = q.item_id;
  if i.id is null or not private.can_grade(i.school_id, i.id) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_answer is null or jsonb_typeof(p_answer) <> 'array' or jsonb_array_length(p_answer) not between 1 and 10 or (q.kind = 'one' and jsonb_array_length(p_answer) <> 1)
    or exists (select 1 from jsonb_array_elements_text(p_answer) j where case when q.kind = 'text' then private.quiz_plain(j) = '' or char_length(j) > 300 else j !~ '^[0-9]$' or j::int >= cardinality(q.choices) end) then
    raise exception 'quiz_invalid' using errcode = '22023';
  end if;
  update private.quiz_questions set answer = p_answer where id = q.id;
  update public.school_submissions z set score = private.quiz_score(i.id, y.answers), graded_at = now(), graded_by = (select auth.uid())
    from private.quiz_copies y where y.submission_id = z.id and z.item_id = i.id and z.score is distinct from private.quiz_score(i.id, y.answers);
  get diagnostics n = row_count;
  return n;
end $$;

-- 4. Les droits -------------------------------------------------------------------------------
revoke all on function private.plans_timetable(uuid), private.timetable_follows(), private.slot_clash(uuid, uuid, integer, time, time, text, uuid), private.day_lessons(uuid, uuid, text, text, date),
  private.year_results(uuid), private.quiz_plain(text), private.quiz_right(text, jsonb, jsonb), private.quiz_score(uuid, jsonb), private.quiz_words(uuid, jsonb), private.quiz_open(uuid) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_timetable(uuid,uuid)','colombe_save_slot(uuid,uuid,uuid,uuid,integer,time,time,text)','colombe_delete_slot(uuid)','colombe_year_end(uuid)','colombe_save_decisions(uuid,jsonb)',
    'colombe_publish_decisions(uuid,boolean)','colombe_promote(uuid,uuid,uuid)','colombe_new_year(uuid,uuid,text,date,date,boolean)','colombe_save_quiz(uuid,uuid,uuid,text,text,timestamptz,integer,integer,boolean,jsonb)',
    'colombe_quiz(uuid,uuid)','colombe_quiz_start(uuid)','colombe_quiz_submit(uuid,jsonb)','colombe_quiz_again(uuid,uuid)','colombe_quiz_fix(uuid,jsonb)','colombe_school_days(date,integer)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach f in array array['school_timetable','school_decisions'] loop execute format('alter publication supabase_realtime add table public.%I', f); end loop;
  end if;
end $$;
commit;
