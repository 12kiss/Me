-- COLOMBE : recherches sur Internet par l'assistant. 3 par jour et par personne, 100 par jour pour toute l'application.
-- Seulement le compte et l'heure : jamais ce qui est cherché.
create table private.ai_searches (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index ai_searches_user_idx on private.ai_searches (user_id, created_at);
create index ai_searches_created_idx on private.ai_searches (created_at);
alter table private.ai_searches enable row level security;
revoke all on private.ai_searches from public, anon, authenticated;

-- Réserve une recherche. remaining = -1 : limite de la personne ; -2 : limite de l'application.
create function public.colombe_ai_search_take(p_user uuid) returns table (id bigint, remaining integer)
language plpgsql security definer set search_path = '' as $$
declare n integer; v bigint;
begin
  perform pg_advisory_xact_lock(727402);
  select count(*) into n from private.ai_searches s where s.user_id = p_user and s.created_at > now() - interval '24 hours';
  if n >= 3 then return query select null::bigint, -1; return; end if;
  if (select count(*) from private.ai_searches s where s.created_at > now() - interval '24 hours') >= 100 then
    return query select null::bigint, -2; return;
  end if;
  insert into private.ai_searches as s (user_id) values (p_user) returning s.id into v;
  return query select v, 2 - n;
end $$;

-- L'assistant n'a pas eu besoin de chercher : la recherche ne compte pas.
create function public.colombe_ai_search_back(p_id bigint) returns void
language sql security definer set search_path = '' as $$
  delete from private.ai_searches where id = p_id and created_at > now() - interval '10 minutes'
$$;
revoke all on function public.colombe_ai_search_take(uuid), public.colombe_ai_search_back(bigint) from public, anon, authenticated;
grant execute on function public.colombe_ai_search_take(uuid), public.colombe_ai_search_back(bigint) to service_role;

-- Un compte supprimé n'en garde rien.
create or replace function private.forget_account() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.ai_chats where user_id = new.user_id;
  delete from public.ai_memory where user_id = new.user_id;
  delete from public.my_tasks where user_id = new.user_id;
  delete from private.call_log where caller_id = new.user_id or callee_id = new.user_id;
  delete from private.ai_images where user_id = new.user_id;
  delete from private.ai_searches where user_id = new.user_id;
  return null;
end $$;
