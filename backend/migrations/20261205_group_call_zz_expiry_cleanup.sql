-- Remove abandoned call records when a new meeting starts; calls are ignored
-- by authorization once their two-hour expiry passes.
create or replace function private.cleanup_expired_group_call_sessions()
returns void
language sql
security definer
set search_path to ''
as $function$
  delete from public.group_call_sessions where expires_at <= now();
$function$;
revoke all on function private.cleanup_expired_group_call_sessions()
  from public, anon;
grant execute on function private.cleanup_expired_group_call_sessions()
  to authenticated;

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

  perform private.cleanup_expired_group_call_sessions();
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
