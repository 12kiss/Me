-- COLOMBE : une personne qui arrive par Google garde son nom, au lieu du début de son adresse.
create or replace function private.on_colombe_user_created() returns trigger
language plpgsql security definer set search_path to '' as $function$
declare
  group_id uuid;
  label text;
begin
  label := coalesce(nullif(btrim(new.raw_user_meta_data ->> 'display_name'),''), nullif(btrim(new.raw_user_meta_data ->> 'full_name'),''),
    nullif(btrim(new.raw_user_meta_data ->> 'name'),''), nullif(split_part(coalesce(new.email,''),'@',1),''), 'Utilisateur');
  insert into public.profiles(id, display_name) values (new.id, left(label, 60));
  select id into group_id from public.conversations
    where kind = 'group' and title = 'Groupe COLOMBE'
    order by created_at asc limit 1;
  if group_id is not null then
    insert into public.conversation_members(conversation_id, user_id)
    values (group_id, new.id) on conflict do nothing;
  end if;
  return new;
end;
$function$;
