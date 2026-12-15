-- Persist invitation membership so Realtime SDP/answer broadcasts stay
-- private to the host and the invited participants who actually joined.
create table if not exists public.group_call_sessions (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  call_id text not null check (call_id ~ '^[0-9a-f]{8,32}$'),
  host_user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '2 hours'),
  primary key (conversation_id, call_id),
  check (expires_at > created_at and expires_at <= created_at + interval '2 hours')
);

create index if not exists group_call_sessions_expiry_idx
  on public.group_call_sessions (expires_at);

create table if not exists public.group_call_participants (
  conversation_id uuid not null,
  call_id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null check (status in ('invited', 'joined')),
  joined_at timestamptz,
  primary key (conversation_id, call_id, user_id),
  foreign key (conversation_id, call_id)
    references public.group_call_sessions(conversation_id, call_id)
    on delete cascade,
  check ((status = 'joined') = (joined_at is not null))
);

alter table public.group_call_sessions enable row level security;
alter table public.group_call_participants enable row level security;
revoke all on public.group_call_sessions, public.group_call_participants
  from public, anon;
grant select, insert, delete on public.group_call_sessions to authenticated;
grant select, insert, delete on public.group_call_participants to authenticated;
grant update (status, joined_at) on public.group_call_participants to authenticated;

create or replace function private.is_group_call_active(
  p_conversation_id uuid,
  p_call_id text
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1 from public.group_call_sessions s
    where s.conversation_id = p_conversation_id
      and s.call_id = p_call_id
      and s.expires_at > now()
  );
$function$;

create or replace function private.is_group_call_host(
  p_conversation_id uuid,
  p_call_id text
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1 from public.group_call_sessions s
    join public.group_call_participants p
      on p.conversation_id = s.conversation_id and p.call_id = s.call_id
    where s.conversation_id = p_conversation_id
      and s.call_id = p_call_id
      and s.host_user_id = (select auth.uid())
      and p.user_id = (select auth.uid())
      and p.status = 'joined'
      and s.expires_at > now()
  );
$function$;

create or replace function private.is_group_call_participant(
  p_conversation_id uuid,
  p_call_id text
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1 from public.group_call_sessions s
    join public.group_call_participants p
      on p.conversation_id = s.conversation_id and p.call_id = s.call_id
    where s.conversation_id = p_conversation_id
      and s.call_id = p_call_id
      and p.user_id = (select auth.uid())
      and p.status = 'joined'
      and s.expires_at > now()
  );
$function$;

create or replace function private.can_access_call(
  p_conversation_id uuid,
  p_call_id text
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select (select auth.uid()) is not null and (
    exists (
      select 1 from public.conversations c
      where c.id = p_conversation_id
        and c.kind = 'direct'
        and private.is_conversation_member(c.id)
    )
    or private.is_group_call_participant(p_conversation_id, p_call_id)
  );
$function$;

create or replace function private.can_send_group_call_invite(
  p_conversation_id uuid,
  p_call_id text,
  p_target_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select private.is_group_call_host(p_conversation_id, p_call_id)
    and exists (
      select 1 from public.group_call_participants p
      where p.conversation_id = p_conversation_id
        and p.call_id = p_call_id
        and p.user_id = p_target_user_id
        and p.status = 'invited'
    );
$function$;

revoke all on function private.is_group_call_active(uuid, text),
  private.is_group_call_host(uuid, text),
  private.is_group_call_participant(uuid, text),
  private.can_access_call(uuid, text),
  private.can_send_group_call_invite(uuid, text, uuid)
  from public, anon;
grant execute on function private.is_group_call_active(uuid, text),
  private.is_group_call_host(uuid, text),
  private.is_group_call_participant(uuid, text),
  private.can_access_call(uuid, text),
  private.can_send_group_call_invite(uuid, text, uuid)
  to authenticated;

drop policy if exists "COLOMBE host manages own group call sessions" on public.group_call_sessions;
create policy "COLOMBE host manages own group call sessions"
  on public.group_call_sessions for all to authenticated
  using (host_user_id = (select auth.uid()))
  with check (
    host_user_id = (select auth.uid())
    and private.is_conversation_member(conversation_id)
    and exists (
      select 1 from public.conversations c
      where c.id = conversation_id and c.kind = 'group'
    )
  );

drop policy if exists "COLOMBE host and invitees read group call participants" on public.group_call_participants;
create policy "COLOMBE host and invitees read group call participants"
  on public.group_call_participants for select to authenticated
  using (
    user_id = (select auth.uid())
    or private.is_group_call_host(conversation_id, call_id)
  );

drop policy if exists "COLOMBE hosts create invited call participants" on public.group_call_participants;
create policy "COLOMBE hosts create invited call participants"
  on public.group_call_participants for insert to authenticated
  with check (
    (
      user_id = (select auth.uid())
      and status = 'joined'
      and joined_at is not null
      and private.is_group_call_active(conversation_id, call_id)
    )
    or (
      status = 'invited'
      and joined_at is null
      and private.is_group_call_host(conversation_id, call_id)
      and private.is_conversation_member(conversation_id)
    )
  );

drop policy if exists "COLOMBE invitees accept their own call invitation" on public.group_call_participants;
create policy "COLOMBE invitees accept their own call invitation"
  on public.group_call_participants for update to authenticated
  using (
    user_id = (select auth.uid())
    and status = 'invited'
    and private.is_group_call_active(conversation_id, call_id)
  )
  with check (
    user_id = (select auth.uid())
    and status = 'joined'
    and joined_at is not null
  );

drop policy if exists "COLOMBE participants leave their own group calls" on public.group_call_participants;
create policy "COLOMBE participants leave their own group calls"
  on public.group_call_participants for delete to authenticated
  using (user_id = (select auth.uid()));

create or replace function public.start_group_call(
  p_conversation_id uuid,
  p_call_id text,
  p_invitee_ids uuid[]
)
returns void
language plpgsql
security invoker
set search_path to ''
as $function$
declare
  caller_id uuid := (select auth.uid());
begin
  if caller_id is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;
  if p_call_id is null or p_call_id !~ '^[0-9a-f]{8,32}$'
    or p_invitee_ids is null or cardinality(p_invitee_ids) < 1
    or cardinality(p_invitee_ids) > 3
    or caller_id = any(p_invitee_ids)
    or cardinality(p_invitee_ids) <> (
      select count(distinct invitee_id) from unnest(p_invitee_ids) as invitee_id
    )
  then
    raise exception 'Invalid group call invitees.' using errcode = '22023';
  end if;
  if not private.is_conversation_member(p_conversation_id)
    or not exists (
      select 1 from public.conversations c
      where c.id = p_conversation_id and c.kind = 'group'
    )
  then
    raise exception 'Not authorized to start a call in this group.' using errcode = '42501';
  end if;
  if exists (
    select 1 from unnest(p_invitee_ids) as invitee_id
    where not exists (
      select 1 from public.conversation_members cm
      where cm.conversation_id = p_conversation_id
        and cm.user_id = invitee_id
    )
  ) then
    raise exception 'Every invitee must belong to the group.' using errcode = '42501';
  end if;

  delete from public.group_call_sessions
  where host_user_id = caller_id and expires_at <= now();

  insert into public.group_call_sessions (
    conversation_id, call_id, host_user_id, expires_at
  ) values (
    p_conversation_id, p_call_id, caller_id, now() + interval '2 hours'
  );
  insert into public.group_call_participants (
    conversation_id, call_id, user_id, status, joined_at
  ) values (
    p_conversation_id, p_call_id, caller_id, 'joined', now()
  );
  insert into public.group_call_participants (
    conversation_id, call_id, user_id, status
  )
  select p_conversation_id, p_call_id, invitee_id, 'invited'
  from unnest(p_invitee_ids) as invitee_id;
end;
$function$;

create or replace function public.join_group_call(
  p_conversation_id uuid,
  p_call_id text
)
returns void
language plpgsql
security invoker
set search_path to ''
as $function$
declare
  caller_id uuid := (select auth.uid());
begin
  if caller_id is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;
  update public.group_call_participants
  set status = 'joined', joined_at = now()
  where conversation_id = p_conversation_id
    and call_id = p_call_id
    and user_id = caller_id
    and status = 'invited'
    and private.is_group_call_active(p_conversation_id, p_call_id);
  if not found then
    raise exception 'No active invitation was found.' using errcode = '42501';
  end if;
end;
$function$;

create or replace function public.leave_group_call(
  p_conversation_id uuid,
  p_call_id text
)
returns void
language plpgsql
security invoker
set search_path to ''
as $function$
declare
  caller_id uuid := (select auth.uid());
  is_host boolean;
begin
  if caller_id is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;
  select s.host_user_id = caller_id into is_host
  from public.group_call_sessions s
  where s.conversation_id = p_conversation_id and s.call_id = p_call_id;
  if is_host then
    delete from public.group_call_sessions
    where conversation_id = p_conversation_id and call_id = p_call_id;
  else
    delete from public.group_call_participants
    where conversation_id = p_conversation_id
      and call_id = p_call_id and user_id = caller_id;
  end if;
end;
$function$;

revoke all on function public.start_group_call(uuid, text, uuid[]),
  public.join_group_call(uuid, text), public.leave_group_call(uuid, text)
  from public, anon;
grant execute on function public.start_group_call(uuid, text, uuid[]),
  public.join_group_call(uuid, text), public.leave_group_call(uuid, text)
  to authenticated;

create or replace function private.can_invite_to_conversation(
  p_conversation_id uuid,
  p_target_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select (select auth.uid()) is not null
    and p_target_user_id is not null
    and private.is_conversation_member(p_conversation_id)
    and exists (
      select 1 from public.conversations c
      join public.conversation_members cm on cm.conversation_id = c.id
      where c.id = p_conversation_id
        and c.kind = 'direct'
        and cm.user_id = p_target_user_id
    );
$function$;

drop policy if exists "COLOMBE members invite direct conversation participants" on realtime.messages;
create policy "COLOMBE members invite authorized call participants"
  on realtime.messages for insert to authenticated
  with check (
    extension = 'broadcast'
    and jsonb_typeof(payload) = 'object'
    and case
      when realtime.topic() ~* '^colombe-invite-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        and payload->>'conversation_id' = substring(realtime.topic() from 16 for 36)
        and payload->>'from_user_id' = (select auth.uid())::text
      then case
        when payload->>'group_call' = 'true'
          and payload->>'call_id' ~ '^[0-9a-f]{8,32}$'
          then private.can_send_group_call_invite(
            substring(realtime.topic() from 16 for 36)::uuid,
            payload->>'call_id',
            substring(realtime.topic() from 53)::uuid
          )
        else private.can_invite_to_conversation(
          substring(realtime.topic() from 16 for 36)::uuid,
          substring(realtime.topic() from 53)::uuid
        )
      end
      else false
    end
  );

drop policy if exists "COLOMBE members receive private call signals" on realtime.messages;
create policy "COLOMBE invited participants receive private call signals"
  on realtime.messages for select to authenticated
  using (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-call-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8,32}$'
        then private.can_access_call(
          substring(realtime.topic() from 14 for 36)::uuid,
          substring(realtime.topic() from 51)
        )
      else false
    end
  );

drop policy if exists "COLOMBE members send private call signals" on realtime.messages;
create policy "COLOMBE invited participants send private call signals"
  on realtime.messages for insert to authenticated
  with check (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-call-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8,32}$'
        then private.can_access_call(
          substring(realtime.topic() from 14 for 36)::uuid,
          substring(realtime.topic() from 51)
        )
      else false
    end
  );
