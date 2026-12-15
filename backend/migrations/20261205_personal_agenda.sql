-- Allow each member to manage a private study agenda while retaining
-- administrator-published shared events.
alter table public.school_events
  add column if not exists user_id uuid references auth.users(id) on delete cascade;
alter table public.school_events
  add column if not exists is_shared boolean not null default false;

create index if not exists school_events_user_starts_idx
  on public.school_events (user_id, starts_at);

drop policy if exists "members read school agenda" on public.school_events;
drop policy if exists "members read own or shared agenda" on public.school_events;
create policy "members read own or shared agenda"
  on public.school_events for select to authenticated
  using (is_shared or user_id = (select auth.uid()));

drop policy if exists "members create own agenda events" on public.school_events;
create policy "members create own agenda events"
  on public.school_events for insert to authenticated
  with check (user_id = (select auth.uid()) and not is_shared);

drop policy if exists "members update own agenda events" on public.school_events;
create policy "members update own agenda events"
  on public.school_events for update to authenticated
  using (user_id = (select auth.uid()) and not is_shared)
  with check (user_id = (select auth.uid()) and not is_shared);

drop policy if exists "members delete own agenda events" on public.school_events;
create policy "members delete own agenda events"
  on public.school_events for delete to authenticated
  using (user_id = (select auth.uid()) and not is_shared);

revoke all on table public.school_events from public, anon;
grant select, insert, update, delete on table public.school_events to authenticated;
grant all on table public.school_events to service_role;
