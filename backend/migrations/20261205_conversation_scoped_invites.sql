-- Bind invitation topics to both a direct conversation and its recipient.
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
revoke all on function private.can_invite_to_conversation(uuid, uuid) from public, anon;
grant execute on function private.can_invite_to_conversation(uuid, uuid) to authenticated;

drop policy if exists "COLOMBE members receive their call invitations" on realtime.messages;
drop policy if exists "COLOMBE conversation members send call invitations" on realtime.messages;

create policy "COLOMBE recipients receive conversation call invitations"
  on realtime.messages for select to authenticated
  using (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-invite-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then substring(realtime.topic() from 53)::uuid = (select auth.uid())
          and private.is_conversation_member(substring(realtime.topic() from 16 for 36)::uuid)
      else false
    end
  );

create policy "COLOMBE members invite direct conversation participants"
  on realtime.messages for insert to authenticated
  with check (
    extension = 'broadcast'
    and case
      when realtime.topic() ~* '^colombe-invite-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then private.can_invite_to_conversation(
          substring(realtime.topic() from 16 for 36)::uuid,
          substring(realtime.topic() from 53)::uuid
        )
      else false
    end
  );
