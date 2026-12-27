-- COLOMBE : le journal des appels (reçus, passés, manqués). Il ne contient ni son ni image.
create table private.call_log (
  call_id text not null,
  callee_id uuid not null references auth.users(id) on delete cascade,
  caller_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  group_call boolean not null,
  video boolean not null,
  status text not null default 'ringing' check (status in ('ringing', 'answered', 'refused', 'missed')),
  created_at timestamptz not null default now(),
  seen_at timestamptz,
  primary key (call_id, callee_id)
);
create index call_log_callee_idx on private.call_log (callee_id, created_at desc);
create index call_log_caller_idx on private.call_log (caller_id, created_at desc);
create index call_log_conversation_idx on private.call_log (conversation_id);
alter table private.call_log enable row level security;
revoke all on private.call_log from public, anon, authenticated;

-- Le journal suit l'invitation : elle arrive, puis elle disparaît par une réponse ou sans réponse.
create function private.log_call() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into private.call_log (call_id, callee_id, caller_id, conversation_id, group_call, video)
      values (new.call_id, new.callee_id, new.caller_id, new.conversation_id, new.group_call,
        coalesce(new.offer ->> 'sdp', '') like '%m=video%')
      on conflict (call_id, callee_id) do nothing;
  else
    update private.call_log set status = case when (select auth.uid()) = old.callee_id then 'answered' else 'missed' end
      where call_id = old.call_id and callee_id = old.callee_id and status = 'ringing';
  end if;
  return null;
end $$;
create trigger log_call after insert or delete on private.call_invites for each row execute function private.log_call();

-- La personne a touché « Refuser ».
create function public.colombe_call_refused(p_call_id text) returns void
language sql security definer set search_path = '' as $$
  update private.call_log set status = 'refused', seen_at = now()
  where call_id = p_call_id and callee_id = private.require_user() and status in ('ringing', 'answered')
    and created_at > now() - interval '10 minutes'
$$;

create function private.call_state(l private.call_log) returns text
language sql stable set search_path = '' as $$
  select case when l.status = 'ringing' and l.created_at < now() - interval '70 seconds' then 'missed' else l.status end
$$;

create function public.colombe_call_history() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]'::jsonb) from (
    select * from (
      select l.call_id, l.conversation_id as conversation, l.group_call as "group", l.video, false as mine,
        l.caller_id as person, private.call_title(l.group_call, l.conversation_id, l.caller_id) as title,
        private.call_state(l) as status, l.seen_at is null and private.call_state(l) = 'missed' as fresh, l.created_at as at
      from private.call_log l where l.callee_id = private.require_user()
      union all
      -- Un appel de groupe a une ligne par invité : une réponse suffit pour qu'il ait eu lieu.
      (select distinct on (l.call_id) l.call_id, l.conversation_id, l.group_call, l.video, true,
        case when l.group_call then null else l.callee_id end,
        private.call_title(l.group_call, l.conversation_id, l.callee_id), private.call_state(l), false, l.created_at
      from private.call_log l where l.caller_id = private.require_user()
      order by l.call_id, (l.status = 'answered') desc)
    ) y order by at desc limit 80) x
$$;

create function public.colombe_missed_calls() returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::int from private.call_log l where l.callee_id = private.require_user() and l.seen_at is null
    and private.call_state(l) = 'missed' and l.created_at > now() - interval '30 days'
$$;
create function public.colombe_calls_seen() returns void
language sql security definer set search_path = '' as $$
  update private.call_log l set seen_at = now()
  where l.callee_id = private.require_user() and l.seen_at is null and private.call_state(l) <> 'ringing'
$$;

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_call_refused','colombe_call_history','colombe_missed_calls','colombe_calls_seen') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname in ('log_call','call_state') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
