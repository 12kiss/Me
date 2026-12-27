-- COLOMBE : tâches privées du calendrier. Chacun ne voit que les siennes.
create table public.my_tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  details text not null default '' check (char_length(details) <= 1000),
  category text not null default 'personnel' check (category in ('personnel', 'etude', 'maison', 'travail', 'sante', 'courses')),
  due_at timestamptz not null,
  all_day boolean not null default false,
  repeat text not null default 'none' check (repeat in ('none', 'daily', 'weekly', 'monthly')),
  remind_minutes integer check (remind_minutes in (0, 10, 30, 60, 1440)),
  -- Une date par fois où la tâche a été faite : une tâche qui revient se coche chaque fois.
  done timestamptz[] not null default '{}' check (cardinality(done) <= 1000),
  created_at timestamptz not null default now()
);
create index my_tasks_user_idx on public.my_tasks (user_id, due_at);
alter table public.my_tasks enable row level security;
revoke all on public.my_tasks from public, anon, authenticated;
grant select, insert, update, delete on public.my_tasks to authenticated;
create policy "chacun gère ses tâches" on public.my_tasks for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create function private.limit_tasks() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.my_tasks where user_id = new.user_id) >= 500 then
    raise exception 'too_many_tasks' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function private.limit_tasks() from public, anon, authenticated;
create trigger limit_tasks before insert on public.my_tasks for each row execute function private.limit_tasks();

-- Le rappel part avec ceux des cours et des devoirs.
do $do$
declare avant text := pg_get_functiondef('private.reminders(uuid)'::regprocedure);
  repere text := $r$    union all
    select 'exercice:'$r$; apres text;
begin
  apres := replace(avant, repere, $n$    union all
    select 'tache:' || k.id || ':' || extract(epoch from o.at)::bigint, 'agenda',
      case when k.all_day then case k.remind_minutes when 1440 then 'Demain' else 'Aujourd’hui' end
        else case k.remind_minutes when 0 then 'C’est l’heure' when 60 then 'Dans 1 heure' when 1440 then 'Demain à la même heure' else 'Dans ' || k.remind_minutes || ' minutes' end end,
      k.title, o.at + case when k.all_day then interval '8 hours' else interval '0' end - make_interval(mins => k.remind_minutes), '{"page":"agenda"}'
    from public.my_tasks k cross join lateral (
      select k.due_at + case k.repeat when 'daily' then make_interval(days => n) when 'weekly' then make_interval(days => 7 * n)
        when 'monthly' then make_interval(months => n) else interval '0' end as at
      from (select greatest(0, floor(extract(epoch from now() - k.due_at) / case k.repeat when 'daily' then 86400 when 'weekly' then 604800 else 2678400 end))::int as n0) z,
        generate_series(case k.repeat when 'none' then 0 else z.n0 end, case k.repeat when 'none' then 0 else z.n0 + 10 end) n) o
    where k.user_id = v and k.remind_minutes is not null and not (o.at = any (k.done))
$n$ || repere);
  if apres = avant then raise exception 'repère introuvable dans private.reminders'; end if;
  execute apres;
end $do$;
