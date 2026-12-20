-- General messaging remains free. Blocking applies to private conversations.
begin;
create table public.user_blocks (
  blocker_id uuid not null references auth.users(id),
  blocked_id uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  primary key (blocker_id,blocked_id),
  check (blocker_id <> blocked_id)
);
create table public.message_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id),
  conversation_id uuid not null references public.conversations(id),
  reason text not null check (char_length(reason) between 1 and 1000),
  created_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending','reviewed'))
);
alter table public.user_blocks enable row level security;
alter table public.message_reports enable row level security;
revoke all on public.user_blocks, public.message_reports from public, anon, authenticated;
grant select, insert, delete on public.user_blocks to authenticated;
grant select on public.message_reports to authenticated;
grant insert (reporter_id,conversation_id,reason) on public.message_reports to authenticated;
grant all on public.user_blocks, public.message_reports to service_role;
create policy own_blocks on public.user_blocks for all to authenticated
  using (blocker_id=(select auth.uid())) with check (blocker_id=(select auth.uid()));
create policy own_reports on public.message_reports for select to authenticated
  using (reporter_id=(select auth.uid()));
create policy create_report on public.message_reports for insert to authenticated
  with check (reporter_id=(select auth.uid()) and private.is_conversation_member(conversation_id));
create index on public.messages(sender_id,created_at desc);
create index on public.messages(conversation_id,created_at desc,id desc);
create function private.check_message_safety() returns trigger language plpgsql security definer
set search_path='' as $$
begin
  new.created_at := now();
  -- A retry of an existing id must still reach the idempotency constraint.
  if new.client_message_id is not null and exists(select 1 from public.messages
    where sender_id=new.sender_id and client_message_id=new.client_message_id) then return new; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.sender_id::text,0));
  if (select count(*) from public.messages where sender_id=new.sender_id
      and created_at > now()-interval '1 minute') >= 30 then
    raise exception 'Message rate limit exceeded' using errcode='P0001';
  end if;
  if exists(select 1 from public.conversations where id=new.conversation_id and kind='direct')
    and exists(select 1 from public.conversation_members m join public.user_blocks b
      on (b.blocker_id=new.sender_id and b.blocked_id=m.user_id)
      or (b.blocked_id=new.sender_id and b.blocker_id=m.user_id)
      where m.conversation_id=new.conversation_id and m.user_id<>new.sender_id) then
    raise exception 'Conversation blocked' using errcode='42501';
  end if;
  return new;
end $$;
create trigger check_message_safety before insert on public.messages
  for each row execute function private.check_message_safety();
commit;
