-- Apply after the existing profile RLS policies.
begin;
alter table public.profiles add column if not exists avatar_design smallint;
alter table public.profiles drop constraint if exists profiles_avatar_design_range;
alter table public.profiles add constraint profiles_avatar_design_range
  check (avatar_design is null or avatar_design between 0 and 11);
alter table public.profiles enable row level security;
drop policy if exists "members update own profile appearance" on public.profiles;
create policy "members update own profile appearance" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));
grant update (avatar_url, avatar_design) on public.profiles to authenticated;
commit;
