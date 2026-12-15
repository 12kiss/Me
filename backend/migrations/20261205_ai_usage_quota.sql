-- Minimal usage metadata only; prompts and model responses are never stored.
create table if not exists public.colombe_ai_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  input_chars integer not null check (input_chars between 1 and 4000),
  created_at timestamptz not null default now()
);

create index if not exists colombe_ai_usage_user_created_idx
  on public.colombe_ai_usage (user_id, created_at desc);

alter table public.colombe_ai_usage enable row level security;
revoke all on public.colombe_ai_usage from anon, authenticated;
grant select, insert on public.colombe_ai_usage to service_role;
