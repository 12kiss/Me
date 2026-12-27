-- COLOMBE : images créées par l'assistant. 3 par jour et par personne, 200 par jour pour toute l'application.
-- Seulement le compte et l'heure : ni la demande, ni l'image.
create table private.ai_images (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index ai_images_user_idx on private.ai_images (user_id, created_at);
create index ai_images_created_idx on private.ai_images (created_at);
alter table private.ai_images enable row level security;
revoke all on private.ai_images from public, anon, authenticated;

-- Réserve une image avant de la créer. remaining = -1 : limite de la personne ; -2 : limite de l'application.
create function public.colombe_ai_image_take(p_user uuid) returns table (id bigint, remaining integer)
language plpgsql security definer set search_path = '' as $$
declare n integer; v bigint;
begin
  perform pg_advisory_xact_lock(727401);
  select count(*) into n from private.ai_images i where i.user_id = p_user and i.created_at > now() - interval '24 hours';
  if n >= 3 then return query select null::bigint, -1; return; end if;
  if (select count(*) from private.ai_images i where i.created_at > now() - interval '24 hours') >= 200 then
    return query select null::bigint, -2; return;
  end if;
  insert into private.ai_images as i (user_id) values (p_user) returning i.id into v;
  return query select v, 2 - n;
end $$;

-- L'image n'a pas pu être créée : elle ne compte pas.
create function public.colombe_ai_image_back(p_id bigint) returns void
language sql security definer set search_path = '' as $$
  delete from private.ai_images where id = p_id and created_at > now() - interval '10 minutes'
$$;
revoke all on function public.colombe_ai_image_take(uuid), public.colombe_ai_image_back(bigint) from public, anon, authenticated;
grant execute on function public.colombe_ai_image_take(uuid), public.colombe_ai_image_back(bigint) to service_role;
