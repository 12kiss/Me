-- COLOMBE : chacun reçoit un nom d'utilisateur, pour pouvoir être retrouvé et recevoir une demande.
-- Il reste modifiable dans Profil, Mon compte. Une personne inconnue ne peut envoyer qu'une demande.
create or replace function private.free_username(p_name text) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare base text; candidate text;
begin
  base := left(regexp_replace(translate(lower(split_part(btrim(coalesce(p_name, '')), ' ', 1)),
    'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ', 'aaaaaaceeeeiiiinooooouuuuyy'), '[^a-z0-9]', '', 'g'), 14);
  if char_length(base) < 2 then base := 'membre'; end if;
  for i in 1..20 loop
    candidate := base || lpad(floor(random() * 100000)::int::text, 5, '0');
    if not exists (select 1 from public.profiles where username = candidate) then return candidate; end if;
  end loop;
  return null;
end $$;

create or replace function private.give_username() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.username is null then new.username := private.free_username(new.display_name); end if;
  return new;
end $$;

revoke all on function private.free_username(text), private.give_username() from public, anon, authenticated;

drop trigger if exists colombe_give_username on public.profiles;
create trigger colombe_give_username before insert on public.profiles
  for each row execute function private.give_username();

update public.profiles p set username = private.free_username(p.display_name)
  where p.username is null and private.account_active(p.id);
