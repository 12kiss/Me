-- Apply after the existing profile RLS policies.
begin;
alter table public.profiles add column if not exists avatar_design smallint;
alter table public.profiles add constraint profiles_avatar_design_range
  check (avatar_design is null or avatar_design between 0 and 11);
-- Existing profiles RLS restricts updates to the owner.
grant update (avatar_url, avatar_design) on public.profiles to authenticated;
commit;
