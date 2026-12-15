-- Teacher/admin content publishing and learner exercise submissions.
alter table public.profiles
  add column if not exists app_role text not null default 'member'
  check (app_role in ('member', 'teacher', 'admin'));

-- Keep ordinary profile edits limited to the display name; roles are assigned
-- from the Supabase SQL editor or a trusted service-role workflow.
revoke update on table public.profiles from authenticated;
grant update (display_name) on table public.profiles to authenticated;
grant all on table public.profiles to service_role;

create or replace function private.has_colombe_role(p_roles text[])
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid())
      and p.app_role = any(p_roles)
  );
$function$;
revoke all on function private.has_colombe_role(text[]) from public, anon;
grant execute on function private.has_colombe_role(text[]) to authenticated;

drop policy if exists "teachers manage learning resources" on public.learning_resources;
create policy "teachers manage learning resources"
  on public.learning_resources for all to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']))
  with check (
    private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );

drop policy if exists "teachers read all learning resources" on public.learning_resources;
create policy "teachers read all learning resources"
  on public.learning_resources for select to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']));
grant insert, update, delete on public.learning_resources to authenticated;

drop policy if exists "teachers manage learning exercises" on public.learning_exercises;
create policy "teachers manage learning exercises"
  on public.learning_exercises for all to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']))
  with check (
    private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );
grant insert, update, delete on public.learning_exercises to authenticated;

drop policy if exists "teachers publish shared agenda events" on public.school_events;
create policy "teachers publish shared agenda events"
  on public.school_events for all to authenticated
  using (is_shared and private.has_colombe_role(array['teacher', 'admin']))
  with check (
    is_shared
    and private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );

create table if not exists public.learning_exercise_submissions (
  id uuid primary key default gen_random_uuid(),
  exercise_id uuid not null references public.learning_exercises(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  answer text not null check (char_length(answer) between 1 and 10000),
  submitted_at timestamptz not null default now(),
  unique (exercise_id, user_id)
);
create index if not exists learning_exercise_submissions_exercise_idx
  on public.learning_exercise_submissions (exercise_id, submitted_at desc);
alter table public.learning_exercise_submissions enable row level security;
revoke all on public.learning_exercise_submissions from public, anon;
grant select, insert, update on public.learning_exercise_submissions to authenticated;
grant all on public.learning_exercise_submissions to service_role;

drop policy if exists "learners read own submissions and teachers read class" on public.learning_exercise_submissions;
create policy "learners read own submissions and teachers read class"
  on public.learning_exercise_submissions for select to authenticated
  using (
    user_id = (select auth.uid())
    or private.has_colombe_role(array['teacher', 'admin'])
  );
drop policy if exists "learners submit answers to published exercises" on public.learning_exercise_submissions;
create policy "learners submit answers to published exercises"
  on public.learning_exercise_submissions for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.learning_exercises e
      where e.id = exercise_id and e.published
    )
  );
drop policy if exists "learners update own submissions" on public.learning_exercise_submissions;
create policy "learners update own submissions"
  on public.learning_exercise_submissions for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "teachers upload course PDFs" on storage.objects;
create policy "teachers upload course PDFs"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'colombe-files'
    and (storage.foldername(name))[1] = 'courses'
    and private.has_colombe_role(array['teacher', 'admin'])
  );
drop policy if exists "teachers update course PDFs" on storage.objects;
create policy "teachers update course PDFs"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'colombe-files'
    and (storage.foldername(name))[1] = 'courses'
    and private.has_colombe_role(array['teacher', 'admin'])
  )
  with check (
    bucket_id = 'colombe-files'
    and (storage.foldername(name))[1] = 'courses'
    and private.has_colombe_role(array['teacher', 'admin'])
  );
drop policy if exists "teachers delete course PDFs" on storage.objects;
create policy "teachers delete course PDFs"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'colombe-files'
    and (storage.foldername(name))[1] = 'courses'
    and private.has_colombe_role(array['teacher', 'admin'])
  );
