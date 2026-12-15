-- Publish study exercises linked to optional course PDFs.
create table if not exists public.learning_exercises (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 180),
  instructions text not null,
  resource_id uuid references public.learning_resources(id) on delete set null,
  due_at timestamptz,
  published boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists learning_exercises_published_due_idx
  on public.learning_exercises (published, due_at);
alter table public.learning_exercises enable row level security;

drop policy if exists "members read published learning exercises" on public.learning_exercises;
create policy "members read published learning exercises"
  on public.learning_exercises for select to authenticated using (published);

revoke all on table public.learning_exercises from public, anon;
grant select on table public.learning_exercises to authenticated;
grant all on table public.learning_exercises to service_role;
