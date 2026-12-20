-- COLOMBE school spaces. Apply in a staging project first, after a backup.
-- Existing general conversations and learning data are preserved.
begin;

create schema if not exists private;
create table private.colombe_platform_admins (
  user_id uuid primary key references auth.users(id),
  created_at timestamptz not null default now()
);
revoke all on private.colombe_platform_admins from public, anon, authenticated;

create table public.countries (
  code text primary key check (code ~ '^[A-Z]{2}$'),
  name text not null check (char_length(name) between 1 and 120)
);
create table public.schools (
  id uuid primary key default gen_random_uuid(),
  country_code text not null references public.countries(code),
  name text not null check (char_length(name) between 1 and 180),
  address text not null default '',
  timezone text not null default 'UTC',
  created_at timestamptz not null default now(),
  unique (country_code, name)
);
create table public.school_memberships (
  school_id uuid not null references public.schools(id),
  user_id uuid not null references auth.users(id),
  role text not null check (role in ('admin','teacher','student')),
  created_at timestamptz not null default now(),
  primary key (school_id, user_id)
);
create table public.school_years (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  name text not null,
  starts_on date not null,
  ends_on date not null check (ends_on >= starts_on),
  unique (school_id, id), unique (school_id, name)
);
create table public.school_terms (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  year_id uuid not null,
  name text not null,
  starts_on date not null,
  ends_on date not null check (ends_on >= starts_on),
  foreign key (school_id, year_id) references public.school_years(school_id, id),
  unique (school_id, id)
);
create table public.school_classes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  year_id uuid not null,
  name text not null,
  foreign key (school_id, year_id) references public.school_years(school_id, id),
  unique (school_id, id), unique (school_id, year_id, name)
);
create table public.school_subjects (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  name text not null,
  unique (school_id, id), unique (school_id, name)
);
create table public.school_membership_requests (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  user_id uuid not null references auth.users(id),
  class_id uuid,
  status text not null default 'pending' check (status in ('pending','accepted','refused')),
  reviewed_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  unique (school_id, user_id)
);
create table public.school_enrollments (
  school_id uuid not null,
  class_id uuid not null,
  user_id uuid not null,
  primary key (school_id, class_id, user_id),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  foreign key (school_id, user_id) references public.school_memberships(school_id, user_id)
);
create table public.school_teacher_assignments (
  school_id uuid not null,
  class_id uuid not null,
  subject_id uuid not null,
  user_id uuid not null,
  primary key (school_id, class_id, subject_id, user_id),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id),
  foreign key (school_id, user_id) references public.school_memberships(school_id, user_id)
);
create table public.school_items (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  class_id uuid,
  subject_id uuid,
  kind text not null check (kind in ('lesson','assignment','resource','announcement','timetable')),
  title text not null check (char_length(title) between 1 and 180),
  body text not null default '',
  resource_url text check (resource_url is null or resource_url ~ '^https://'),
  starts_at timestamptz,
  due_at timestamptz,
  max_points numeric(8,2) check (max_points > 0),
  published boolean not null default false,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (kind not in ('lesson','assignment','timetable') or (class_id is not null and subject_id is not null)),
  check (kind <> 'assignment' or not published or max_points is not null),
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  foreign key (school_id, subject_id) references public.school_subjects(school_id, id),
  unique (school_id, id)
);
create table public.school_submissions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  item_id uuid not null,
  student_id uuid not null references auth.users(id),
  answer text not null check (char_length(answer) between 1 and 20000),
  submitted_at timestamptz not null default now(),
  score numeric(8,2) check (score >= 0),
  feedback text,
  graded_by uuid references auth.users(id),
  graded_at timestamptz,
  foreign key (school_id, item_id) references public.school_items(school_id, id),
  unique (school_id, item_id, student_id)
);
create table public.school_attendance (
  school_id uuid not null,
  class_id uuid not null,
  student_id uuid not null,
  day date not null,
  status text not null check (status in ('present','absent','late')),
  justification text not null default '',
  primary key (school_id, class_id, student_id, day),
  foreign key (school_id, class_id, student_id) references public.school_enrollments(school_id, class_id, user_id)
);
create table public.school_report_cards (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  class_id uuid not null,
  student_id uuid not null,
  term_id uuid not null,
  summary text not null,
  published boolean not null default false,
  validated_by uuid references auth.users(id),
  validated_at timestamptz,
  foreign key (school_id, class_id, student_id) references public.school_enrollments(school_id, class_id, user_id),
  foreign key (school_id, term_id) references public.school_terms(school_id, id),
  unique (school_id, class_id, student_id, term_id)
);
create table public.school_grade_history (
  id bigint generated always as identity primary key,
  school_id uuid not null,
  submission_id uuid not null references public.school_submissions(id),
  previous_score numeric(8,2),
  new_score numeric(8,2) not null,
  grader_id uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (school_id) references public.schools(id)
);
create table public.school_notifications (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  user_id uuid not null,
  item_id uuid not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  foreign key (school_id,user_id) references public.school_memberships(school_id,user_id),
  foreign key (school_id,item_id) references public.school_items(school_id,id),
  unique (school_id,user_id,item_id)
);
create table public.school_messages (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  class_id uuid not null,
  sender_id uuid not null references auth.users(id),
  body text not null check (char_length(body) between 1 and 5000),
  created_at timestamptz not null default now(),
  foreign key (school_id,class_id) references public.school_classes(school_id,id)
);
create table public.school_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  amount_minor bigint not null check (amount_minor > 0),
  period_days integer not null check (period_days > 0),
  enabled boolean not null default false
);
create table public.school_subscriptions (
  school_id uuid primary key references public.schools(id),
  plan_id uuid references public.school_plans(id),
  status text not null default 'pending' check (status in ('pending','trial','active','expired')),
  valid_until timestamptz,
  updated_at timestamptz not null default now()
);
create table public.school_payments (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  plan_id uuid not null references public.school_plans(id),
  provider text not null check (provider in ('orange_money','airtel_money','mpesa','card','other')),
  mode text not null default 'sandbox' check (mode = 'sandbox'),
  reference text unique,
  status text not null default 'pending' check (status in ('pending','confirmed','failed','expired')),
  amount_minor bigint not null check (amount_minor > 0),
  currency text not null,
  created_at timestamptz not null default now(),
  confirmed_at timestamptz
);
create table private.colombe_school_audit (
  id bigint generated always as identity primary key,
  actor_id uuid,
  school_id uuid,
  action text not null,
  object_id text,
  created_at timestamptz not null default now()
);
revoke all on private.colombe_school_audit from public, anon, authenticated;

create index on public.school_memberships(user_id);
create index on public.school_membership_requests(school_id, status);
create index on public.school_items(school_id, class_id, published, created_at desc);
create index on public.school_submissions(school_id, item_id);
create index on public.school_enrollments(school_id, user_id);
create index on public.school_teacher_assignments(school_id, user_id);
create index on public.school_payments(school_id, created_at desc);
create index on public.school_messages(school_id,class_id,created_at desc);

-- Keep assignments and enrollments consistent with the validated membership role.
create function private.check_school_membership_role() returns trigger language plpgsql security definer
set search_path = '' as $$
declare expected text;
begin
  expected := case when tg_table_name = 'school_enrollments' then 'student' else 'teacher' end;
  if not exists(select 1 from public.school_memberships
    where school_id=new.school_id and user_id=new.user_id and role=expected) then
    raise exception 'Membership role must be %', expected using errcode='23514';
  end if;
  return new;
end $$;
create trigger check_enrollment_role before insert or update on public.school_enrollments
  for each row execute function private.check_school_membership_role();
create trigger check_teacher_role before insert or update on public.school_teacher_assignments
  for each row execute function private.check_school_membership_role();

create function private.admin_aal2() returns boolean language sql stable
set search_path = '' as $$
  select coalesce((nullif(current_setting('request.jwt.claims',true),'')::jsonb ->> 'aal') = 'aal2',false)
$$;
revoke all on function private.admin_aal2() from public, anon;
grant execute on function private.admin_aal2() to authenticated;
create function private.is_platform_admin() returns boolean language sql stable security definer
set search_path = '' as $$
  select private.admin_aal2() and exists(select 1 from private.colombe_platform_admins where user_id = (select auth.uid()))
$$;
create function private.school_role(s uuid, roles text[]) returns boolean language sql stable security definer
set search_path = '' as $$
  select exists(select 1 from public.school_memberships where school_id=s and user_id=(select auth.uid())
    and role=any(roles) and (role <> 'admin' or private.admin_aal2()))
$$;
create function private.school_active(s uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select exists(select 1 from public.school_subscriptions where school_id=s and status in ('active','trial') and valid_until > now())
$$;
create function private.school_member(s uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select exists(select 1 from public.school_memberships where school_id=s and user_id=(select auth.uid()))
$$;
create function private.school_teaches(s uuid, c uuid, subject uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select private.school_role(s, array['teacher']) and exists (
    select 1 from public.school_teacher_assignments where school_id=s and class_id=c
      and (subject is null or subject_id=subject) and user_id=(select auth.uid()))
$$;
create function private.school_class_access(s uuid, c uuid, subject uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select private.school_role(s,array['admin']) or (private.school_active(s) and (
    (c is null and private.school_member(s)) or private.school_teaches(s,c,subject) or exists (
      select 1 from public.school_enrollments where school_id=s and class_id=c and user_id=(select auth.uid())
    )))
$$;
create function private.school_edit_item(s uuid, c uuid, subject uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select private.school_role(s,array['admin']) or (private.school_active(s) and private.school_teaches(s,c,subject))
$$;
revoke all on function private.is_platform_admin(), private.school_role(uuid,text[]),
  private.school_active(uuid), private.school_member(uuid), private.school_teaches(uuid,uuid,uuid),
  private.school_class_access(uuid,uuid,uuid), private.school_edit_item(uuid,uuid,uuid) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.is_platform_admin(), private.school_role(uuid,text[]),
  private.school_active(uuid), private.school_member(uuid), private.school_teaches(uuid,uuid,uuid),
  private.school_class_access(uuid,uuid,uuid), private.school_edit_item(uuid,uuid,uuid) to authenticated;

-- All tables start closed. Only the policies below grant access.
do $$
declare t text;
begin
  foreach t in array array['countries','schools','school_memberships','school_years','school_terms',
    'school_classes','school_subjects','school_membership_requests','school_enrollments',
    'school_teacher_assignments','school_items','school_submissions','school_attendance',
    'school_report_cards','school_grade_history','school_notifications','school_messages',
    'school_plans','school_subscriptions','school_payments'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public, anon, authenticated',t);
    execute format('grant all on public.%I to service_role',t);
  end loop;
end $$;
grant select on public.countries, public.schools to authenticated;
create policy countries_read on public.countries for select to authenticated using (true);
create policy schools_directory on public.schools for select to authenticated using (true);
grant select on public.school_memberships, public.school_membership_requests to authenticated;
create policy membership_read on public.school_memberships for select to authenticated
  using (user_id=(select auth.uid()) or private.school_role(school_id,array['admin']));
create policy request_read on public.school_membership_requests for select to authenticated
  using (user_id=(select auth.uid()) or private.school_role(school_id,array['admin']));

do $$
declare t text;
begin
  foreach t in array array['school_years','school_terms','school_classes','school_subjects',
    'school_enrollments','school_teacher_assignments'] loop
    execute format('grant select, insert, update, delete on public.%I to authenticated',t);
    execute format('create policy school_admin_manage on public.%I for all to authenticated using (private.school_role(school_id,array[''admin''])) with check (private.school_role(school_id,array[''admin'']))',t);
  end loop;
end $$;
create policy years_read on public.school_years for select to authenticated using (private.school_member(school_id));
create policy terms_read on public.school_terms for select to authenticated using (private.school_member(school_id));
create policy classes_read on public.school_classes for select to authenticated using (private.school_class_access(school_id,id,null));
create policy subjects_read on public.school_subjects for select to authenticated using (private.school_member(school_id));
create policy enrollments_read on public.school_enrollments for select to authenticated
  using (user_id=(select auth.uid()) or private.school_teaches(school_id,class_id,null));
create policy assignments_read on public.school_teacher_assignments for select to authenticated
  using (user_id=(select auth.uid()));

grant select, insert, update, delete on public.school_items to authenticated;
create policy items_read on public.school_items for select to authenticated using (
  private.school_edit_item(school_id,class_id,subject_id) or
  (published and private.school_class_access(school_id,class_id,subject_id)));
create policy items_insert on public.school_items for insert to authenticated with check (
  created_by=(select auth.uid()) and private.school_edit_item(school_id,class_id,subject_id));
create policy items_update on public.school_items for update to authenticated
  using (private.school_edit_item(school_id,class_id,subject_id))
  with check (private.school_edit_item(school_id,class_id,subject_id));
create policy items_delete on public.school_items for delete to authenticated
  using (private.school_role(school_id,array['admin']));

create function private.can_submit(s uuid, i uuid, u uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select u=(select auth.uid()) and private.school_role(s,array['student']) and private.school_active(s)
    and exists(select 1 from public.school_items x join public.school_enrollments e
      on e.school_id=x.school_id and e.class_id=x.class_id
      where x.school_id=s and x.id=i and x.kind='assignment' and x.published and e.user_id=u
        and (x.due_at is null or x.due_at >= now()))
$$;
create function private.can_grade(s uuid, i uuid) returns boolean language sql stable security definer
set search_path = '' as $$
  select exists(select 1 from public.school_items x where x.school_id=s and x.id=i
    and private.school_edit_item(s,x.class_id,x.subject_id))
$$;
revoke all on function private.can_submit(uuid,uuid,uuid), private.can_grade(uuid,uuid) from public, anon;
grant execute on function private.can_submit(uuid,uuid,uuid), private.can_grade(uuid,uuid) to authenticated;
grant select on public.school_submissions to authenticated;
grant insert (school_id,item_id,student_id,answer), update (answer) on public.school_submissions to authenticated;
create policy submissions_read on public.school_submissions for select to authenticated
  using (student_id=(select auth.uid()) or private.can_grade(school_id,item_id));
create policy submissions_insert on public.school_submissions for insert to authenticated
  with check (private.can_submit(school_id,item_id,student_id));
create policy submissions_update on public.school_submissions for update to authenticated
  using (score is null and private.can_submit(school_id,item_id,student_id))
  with check (score is null and private.can_submit(school_id,item_id,student_id));

grant select, insert, update on public.school_attendance to authenticated;
create policy attendance_read on public.school_attendance for select to authenticated using (
  student_id=(select auth.uid()) or private.school_role(school_id,array['admin']) or private.school_teaches(school_id,class_id,null));
create policy attendance_write on public.school_attendance for all to authenticated using (
  private.school_role(school_id,array['admin']) or (private.school_active(school_id) and private.school_teaches(school_id,class_id,null)))
  with check (private.school_role(school_id,array['admin']) or (private.school_active(school_id) and private.school_teaches(school_id,class_id,null)));
grant select on public.school_report_cards to authenticated;
create policy reports_read on public.school_report_cards for select to authenticated using (
  private.school_role(school_id,array['admin']) or
  (published and student_id=(select auth.uid()) and private.school_active(school_id)));
grant select on public.school_grade_history, public.school_notifications to authenticated;
grant update (read_at) on public.school_notifications to authenticated;
create policy grade_history_read on public.school_grade_history for select to authenticated using (
  exists(select 1 from public.school_submissions s where s.id=submission_id
    and (s.student_id=(select auth.uid()) or private.can_grade(s.school_id,s.item_id))));
create policy notifications_read on public.school_notifications for select to authenticated
  using (user_id=(select auth.uid()));
create policy notifications_mark on public.school_notifications for update to authenticated
  using (user_id=(select auth.uid())) with check (user_id=(select auth.uid()));
create function private.notify_school_item() returns trigger language plpgsql security definer
set search_path='' as $$
begin
  if new.published and (tg_op='INSERT' or not old.published) then
    insert into public.school_notifications(school_id,user_id,item_id)
      select new.school_id,m.user_id,new.id from public.school_memberships m
      where m.school_id=new.school_id and m.user_id<>new.created_by and private.school_active(new.school_id)
        and (new.class_id is null or exists(select 1 from public.school_enrollments e
          where e.school_id=new.school_id and e.class_id=new.class_id and e.user_id=m.user_id)
          or exists(select 1 from public.school_teacher_assignments a where a.school_id=new.school_id
            and a.class_id=new.class_id and a.user_id=m.user_id)
          or m.role='admin')
      on conflict(school_id,user_id,item_id) do nothing;
  end if;
  return new;
end $$;
create trigger notify_school_item after insert or update of published on public.school_items
  for each row execute function private.notify_school_item();
grant select on public.school_messages to authenticated;
grant insert (school_id,class_id,sender_id,body) on public.school_messages to authenticated;
create policy school_messages_read on public.school_messages for select to authenticated
  using (private.school_active(school_id) and private.school_class_access(school_id,class_id,null));
create policy school_messages_insert on public.school_messages for insert to authenticated
  with check (sender_id=(select auth.uid()) and private.school_active(school_id)
    and private.school_class_access(school_id,class_id,null));
create function private.limit_school_messages() returns trigger language plpgsql security definer
set search_path='' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.sender_id::text,1));
  if (select count(*) from public.school_messages where sender_id=new.sender_id
      and created_at > now()-interval '1 minute') >= 30 then
    raise exception 'Message rate limit exceeded';
  end if;
  new.created_at := now();
  return new;
end $$;
create trigger limit_school_messages before insert on public.school_messages
  for each row execute function private.limit_school_messages();
do $$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    alter publication supabase_realtime add table public.school_messages, public.school_notifications;
  end if;
end $$;
grant select on public.school_plans, public.school_subscriptions, public.school_payments to authenticated;
create policy plans_read on public.school_plans for select to authenticated using (enabled or private.is_platform_admin());
create policy subscription_read on public.school_subscriptions for select to authenticated
  using (private.school_role(school_id,array['admin']) or private.is_platform_admin());
create policy payments_read on public.school_payments for select to authenticated
  using (private.school_role(school_id,array['admin']) or private.is_platform_admin());

-- Privileged operations check the caller in the database and record decisions.
create function public.colombe_create_school(p_country text, p_country_name text, p_name text, p_address text,
  p_timezone text, p_admin uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare s uuid;
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode='42501'; end if;
  perform now() at time zone p_timezone;
  insert into public.countries(code,name) values(upper(p_country),p_country_name) on conflict(code) do nothing;
  insert into public.schools(country_code,name,address,timezone) values(upper(p_country),p_name,p_address,p_timezone) returning id into s;
  insert into public.school_memberships(school_id,user_id,role) values(s,p_admin,'admin');
  insert into public.school_subscriptions(school_id) values(s);
  insert into private.colombe_school_audit(actor_id,school_id,action,object_id) values(auth.uid(),s,'school.created',s::text);
  return s;
end $$;
create function public.colombe_request_school(p_school uuid, p_class uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare r uuid;
begin
  if auth.uid() is null or private.school_member(p_school) then raise exception 'Forbidden' using errcode='42501'; end if;
  insert into public.school_membership_requests(school_id,user_id,class_id)
    values(p_school,auth.uid(),p_class) returning id into r;
  return r;
end $$;
create function public.colombe_review_request(p_request uuid, p_accept boolean, p_role text default 'student')
returns void language plpgsql security definer set search_path='' as $$
declare r public.school_membership_requests;
begin
  select * into r from public.school_membership_requests where id=p_request for update;
  if not found or not private.school_role(r.school_id,array['admin']) then raise exception 'Forbidden' using errcode='42501'; end if;
  if r.status <> 'pending' or p_role not in ('student','teacher','admin') then raise exception 'Invalid request'; end if;
  if p_accept then
    insert into public.school_memberships(school_id,user_id,role) values(r.school_id,r.user_id,p_role);
    if p_role='student' and r.class_id is not null then
      insert into public.school_enrollments(school_id,class_id,user_id) values(r.school_id,r.class_id,r.user_id);
    end if;
  end if;
  update public.school_membership_requests set status=case when p_accept then 'accepted' else 'refused' end,
    reviewed_by=auth.uid() where id=p_request;
  insert into private.colombe_school_audit(actor_id,school_id,action,object_id)
    values(auth.uid(),r.school_id,case when p_accept then 'membership.accepted' else 'membership.refused' end,p_request::text);
end $$;
create function public.colombe_grade(p_submission uuid, p_score numeric, p_feedback text)
returns void language plpgsql security definer set search_path='' as $$
declare r public.school_submissions; maximum numeric;
begin
  select * into r from public.school_submissions where id=p_submission for update;
  if not found or not private.can_grade(r.school_id,r.item_id) then raise exception 'Forbidden' using errcode='42501'; end if;
  select max_points into maximum from public.school_items where id=r.item_id and school_id=r.school_id;
  if p_score is null or p_score < 0 or maximum is null or p_score > maximum then raise exception 'Invalid score'; end if;
  insert into public.school_grade_history(school_id,submission_id,previous_score,new_score,grader_id)
    values(r.school_id,p_submission,r.score,p_score,auth.uid());
  update public.school_submissions set score=p_score, feedback=p_feedback, graded_by=auth.uid(), graded_at=now() where id=p_submission;
  insert into private.colombe_school_audit(actor_id,school_id,action,object_id) values(auth.uid(),r.school_id,'submission.graded',p_submission::text);
end $$;
create function public.colombe_publish_report(p_school uuid, p_class uuid, p_student uuid, p_term uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare report_id uuid; report_summary text;
begin
  if not private.school_role(p_school,array['admin']) then raise exception 'Forbidden' using errcode='42501'; end if;
  if not exists(select 1 from public.school_terms t join public.school_classes c
    on c.school_id=t.school_id and c.year_id=t.year_id
    where t.school_id=p_school and t.id=p_term and c.id=p_class) then raise exception 'Invalid term'; end if;
  select 'Points obtenus : ' || coalesce(sum(s.score),0)::text || ' / ' ||
    coalesce(sum(i.max_points) filter (where s.score is not null),0)::text ||
    ' · Présences : ' || (select count(*) from public.school_attendance a
      join public.school_terms t on t.school_id=a.school_id and t.id=p_term
      where a.school_id=p_school and a.class_id=p_class and a.student_id=p_student
        and a.day between t.starts_on and t.ends_on and a.status='present')::text
    into report_summary
    from public.school_submissions s join public.school_items i on i.school_id=s.school_id and i.id=s.item_id
    join public.school_terms t on t.school_id=i.school_id and t.id=p_term
    where s.school_id=p_school and i.class_id=p_class and s.student_id=p_student
      and coalesce(i.due_at::date, s.submitted_at::date) between t.starts_on and t.ends_on;
  insert into public.school_report_cards(school_id,class_id,student_id,term_id,summary,published,validated_by,validated_at)
    values(p_school,p_class,p_student,p_term,report_summary,true,auth.uid(),now())
    on conflict(school_id,class_id,student_id,term_id) do update set
      summary=excluded.summary,published=true,validated_by=excluded.validated_by,validated_at=now()
    returning id into report_id;
  insert into private.colombe_school_audit(actor_id,school_id,action,object_id)
    values(auth.uid(),p_school,'report.published',report_id::text);
  return report_id;
end $$;
create function public.colombe_directory_classes(p_school uuid)
returns table(id uuid, name text) language sql stable security definer set search_path='' as $$
  select c.id,c.name from public.school_classes c where c.school_id=p_school order by c.name
$$;
create function public.colombe_set_subscription(p_school uuid, p_plan uuid, p_status text, p_until timestamptz)
returns void language plpgsql security definer set search_path='' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode='42501'; end if;
  if p_status not in ('pending','trial','active','expired') then raise exception 'Invalid status'; end if;
  update public.school_subscriptions set plan_id=p_plan,status=p_status,valid_until=p_until,updated_at=now() where school_id=p_school;
  insert into private.colombe_school_audit(actor_id,school_id,action) values(auth.uid(),p_school,'subscription.changed');
end $$;
create function public.colombe_platform_status() returns boolean language sql stable security definer
set search_path='' as $$ select exists(select 1 from private.colombe_platform_admins where user_id=(select auth.uid())) $$;
create function public.colombe_configure_plan(p_name text, p_currency text, p_amount bigint, p_days integer, p_enabled boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare p uuid;
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode='42501'; end if;
  insert into public.school_plans(name,currency,amount_minor,period_days,enabled)
    values(p_name,upper(p_currency),p_amount,p_days,p_enabled) returning id into p;
  insert into private.colombe_school_audit(actor_id,action,object_id) values(auth.uid(),'plan.created',p::text);
  return p;
end $$;
-- Creates a pending invoice request only. A verified provider webhook must confirm payment.
create function public.colombe_request_payment(p_school uuid, p_plan uuid, p_provider text)
returns uuid language plpgsql security definer set search_path='' as $$
declare p public.school_plans; payment_id uuid;
begin
  if not private.school_role(p_school,array['admin']) then raise exception 'Forbidden' using errcode='42501'; end if;
  select * into p from public.school_plans where id=p_plan and enabled;
  if not found then raise exception 'Plan unavailable'; end if;
  insert into public.school_payments(school_id,plan_id,provider,amount_minor,currency)
    values(p_school,p_plan,p_provider,p.amount_minor,p.currency) returning id into payment_id;
  return payment_id;
end $$;
-- Called only by the server after verifying the payment provider's webhook.
create function public.colombe_confirm_payment(p_id uuid, p_provider text, p_reference text,
  p_amount bigint, p_currency text) returns boolean language plpgsql security definer set search_path='' as $$
declare pay public.school_payments; duration integer;
begin
  select * into pay from public.school_payments where id=p_id for update;
  if not found or p_reference is null or length(p_reference) not between 1 and 200
    or pay.provider is distinct from p_provider or pay.amount_minor is distinct from p_amount
    or pay.currency is distinct from p_currency then
    raise exception 'Payment mismatch';
  end if;
  if pay.status='confirmed' then
    if pay.reference <> p_reference then raise exception 'Reference mismatch'; end if;
    return false;
  end if;
  if pay.status <> 'pending' then raise exception 'Payment is not pending'; end if;
  select period_days into duration from public.school_plans where id=pay.plan_id;
  update public.school_payments set status='confirmed',reference=p_reference,confirmed_at=now() where id=p_id;
  -- Sandbox confirmations never activate a real school subscription.
  insert into private.colombe_school_audit(school_id,action,object_id)
    values(pay.school_id,'payment.confirmed',p_id::text);
  return true;
end $$;
revoke all on function public.colombe_confirm_payment(uuid,text,text,bigint,text) from public, anon, authenticated;
grant execute on function public.colombe_confirm_payment(uuid,text,text,bigint,text) to service_role;
revoke all on function public.colombe_create_school(text,text,text,text,text,uuid),
  public.colombe_request_school(uuid,uuid), public.colombe_review_request(uuid,boolean,text),
  public.colombe_grade(uuid,numeric,text), public.colombe_set_subscription(uuid,uuid,text,timestamptz),
  public.colombe_request_payment(uuid,uuid,text), public.colombe_platform_status(),
  public.colombe_configure_plan(text,text,bigint,integer,boolean),
  public.colombe_publish_report(uuid,uuid,uuid,uuid), public.colombe_directory_classes(uuid) from public, anon;
grant execute on function public.colombe_create_school(text,text,text,text,text,uuid),
  public.colombe_request_school(uuid,uuid), public.colombe_review_request(uuid,boolean,text),
  public.colombe_grade(uuid,numeric,text), public.colombe_set_subscription(uuid,uuid,text,timestamptz),
  public.colombe_request_payment(uuid,uuid,text), public.colombe_platform_status(),
  public.colombe_configure_plan(text,text,bigint,integer,boolean),
  public.colombe_publish_report(uuid,uuid,uuid,uuid), public.colombe_directory_classes(uuid) to authenticated;
commit;
