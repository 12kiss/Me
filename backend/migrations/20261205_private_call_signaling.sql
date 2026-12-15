-- Private Realtime Broadcast topics for one-to-one call invitations/signaling.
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
      select 1 from public.conversation_members cm
      where cm.conversation_id = p_conversation_id
        and cm.user_id = p_target_user_id
    );
$function$;
revoke all on function private.can_invite_to_conversation(uuid, uuid) from public, anon;
grant execute on function private.can_invite_to_conversation(uuid, uuid) to authenticated;

drop policy if exists "COLOMBE members receive their call invitations" on realtime.messages;
create policy "COLOMBE members receive their call invitations"
  on realtime.messages for select to authenticated
  using (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-user-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then substring(realtime.topic() from 14)::uuid = (select auth.uid())
      else false
    end
  );

drop policy if exists "COLOMBE conversation members send call invitations" on realtime.messages;
create policy "COLOMBE conversation members send call invitations"
  on realtime.messages for insert to authenticated
  with check (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-user-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        and jsonb_typeof(payload) = 'object'
        and payload->>'conversation_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then private.can_invite_to_conversation(
        (payload->>'conversation_id')::uuid,
        substring(realtime.topic() from 14)::uuid
      )
      else false
    end
  );

drop policy if exists "COLOMBE members receive private call signals" on realtime.messages;
create policy "COLOMBE members receive private call signals"
  on realtime.messages for select to authenticated
  using (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-call-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8,32}$'
        then private.is_conversation_member(substring(realtime.topic() from 14 for 36)::uuid)
      else false
    end
  );

drop policy if exists "COLOMBE members send private call signals" on realtime.messages;
create policy "COLOMBE members send private call signals"
  on realtime.messages for insert to authenticated
  with check (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-call-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8,32}$'
        then private.is_conversation_member(substring(realtime.topic() from 14 for 36)::uuid)
      else false
    end
  );
