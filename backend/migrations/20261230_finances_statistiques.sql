-- Les finances de l'école, les statistiques et les longues listes lues par morceaux.
begin;
create or replace function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;

-- 1. Un frais appartient à une année ------------------------------------------------------
-- Sans cela, un ancien élève recevrait les frais de l'année suivante.
alter table public.school_fees add column year_id uuid,
  add foreign key (school_id, year_id) references public.school_years(school_id, id);
create index on public.school_fees (school_id, year_id);
create function private.fee_year() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.year_id := coalesce(new.year_id, (select year_id from public.school_classes where id = new.class_id),
    (select id from public.school_years where school_id = new.school_id order by new.due_on between starts_on and ends_on desc, starts_on > new.due_on desc, abs(starts_on - new.due_on) limit 1));
  return new;
end $$;
create trigger fee_year before insert on public.school_fees for each row execute function private.fee_year();
update public.school_fees f set year_id = coalesce((select year_id from public.school_classes where id = f.class_id),
  (select id from public.school_years y where y.school_id = f.school_id order by f.due_on between y.starts_on and y.ends_on desc, abs(y.starts_on - f.due_on) limit 1));
create function private.fee_covers(p_class uuid, p_year uuid, c uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select p_class = c or (p_class is null and (p_year is null or exists (select 1 from public.school_classes where id = c and year_id = p_year))) is true
$$;

-- Une réduction : le minerval d'un orphelin, d'un enfant du personnel, d'une famille nombreuse.
create table public.school_fee_discounts (
  school_id uuid not null,
  fee_id uuid not null,
  student_id uuid not null,
  amount numeric(12,2) not null check (amount >= 0),
  reason text not null default '' check (char_length(reason) <= 200),
  created_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (fee_id, student_id),
  foreign key (school_id, fee_id) references public.school_fees(school_id, id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade
);
create index on public.school_fee_discounts (school_id, student_id);
create index on public.school_fee_discounts (school_id, fee_id);
create index on public.school_fee_discounts (created_by);
alter table public.school_fee_discounts enable row level security;
revoke all on public.school_fee_discounts from public, anon, authenticated;
grant select on public.school_fee_discounts to authenticated;
create policy fee_discounts_read on public.school_fee_discounts for select to authenticated using (private.sees_fee_payment(school_id, student_id));

select pg_temp.patch('private.fee_left(uuid,uuid)', 'select f.amount - coalesce(', 'select f.amount - coalesce((select d.amount from public.school_fee_discounts d where d.fee_id = f.id and d.student_id = p_student), 0) - coalesce(');
select pg_temp.patch('private.fee_people(uuid)', '(f.class_id is null or e.class_id = f.class_id)', 'private.fee_covers(f.class_id, f.year_id, e.class_id)');
select pg_temp.patch('private.notice_fee()', '(new.class_id is null or e.class_id = new.class_id)', 'private.fee_covers(new.class_id, new.year_id, e.class_id)');
select pg_temp.patch('public.colombe_record_fee_payment(uuid,uuid,uuid,numeric,text)', '(f.class_id is null or class_id = f.class_id)', 'private.fee_covers(f.class_id, f.year_id, class_id)');

-- Ce que chaque élève doit, frais par frais : le seul calcul, pour toutes les pages.
create function private.fee_owed(s uuid, p_fee uuid default null) returns table (fee_id uuid, student_id uuid, class_id uuid, currency text, amount numeric, discount numeric, paid numeric, left_ numeric, due_on date)
language sql stable security definer set search_path = '' as $$
  with dus as (select distinct on (f.id, e.user_id) f.id as fee_id, e.user_id as student_id, e.class_id, f.currency, f.amount, f.due_on
      from public.school_fees f join public.school_enrollments e on e.school_id = f.school_id join public.school_classes k on k.id = e.class_id
        and (f.class_id = k.id or (f.class_id is null and (f.year_id is null or f.year_id = k.year_id)))
      where f.school_id = s and f.cancelled_at is null and (p_fee is null or f.id = p_fee) order by f.id, e.user_id, e.class_id),
  payes as (select p.fee_id, p.student_id, sum(p.amount) as paid from public.school_fee_payments p
      where p.school_id = s and p.cancelled_at is null and (p_fee is null or p.fee_id = p_fee) group by p.fee_id, p.student_id)
  select d.fee_id, d.student_id, d.class_id, d.currency, d.amount, coalesce(r.amount, 0), coalesce(p.paid, 0), d.amount - coalesce(r.amount, 0) - coalesce(p.paid, 0), d.due_on
    from dus d left join payes p on p.fee_id = d.fee_id and p.student_id = d.student_id left join public.school_fee_discounts r on r.fee_id = d.fee_id and r.student_id = d.student_id
$$;
create function public.colombe_set_discount(p_fee uuid, p_student uuid, p_amount numeric, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
declare f public.school_fees; a numeric := round(coalesce(p_amount, 0), 2);
begin
  select * into f from public.school_fees where id = p_fee for update;
  -- La caisse encaisse ; seule la direction accorde une réduction.
  if f.id is null or not private.school_role(f.school_id, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if f.cancelled_at is not null or a < 0 or char_length(coalesce(p_reason, '')) > 200 or not exists (select 1 from private.fee_owed(f.school_id, f.id) o where o.student_id = p_student and o.paid + a <= o.amount) then
    raise exception 'discount_invalid' using errcode = '22023';
  end if;
  insert into public.school_fee_discounts (school_id, fee_id, student_id, amount, reason, created_by) values (f.school_id, f.id, p_student, a, btrim(coalesce(p_reason, '')), (select auth.uid()))
    on conflict (fee_id, student_id) do update set amount = excluded.amount, reason = excluded.reason, created_by = excluded.created_by, updated_at = now();
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), f.school_id, 'fee.discount', f.id::text || ' ' || p_student::text || ' ' || a::text);
end $$;
-- Un frais, cinquante élèves à la fois.
create function public.colombe_fee_book(p_fee uuid, p_query text default '', p_state text default 'all', p_offset integer default 0) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare f public.school_fees; jour date; r jsonb;
begin
  select * into f from public.school_fees where id = p_fee;
  if f.id is null or not private.school_can(f.school_id, 'fees.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  jour := private.school_today(f.school_id);
  with o as materialized (select x.*, private.school_name_of(f.school_id, x.student_id) as name from private.fee_owed(f.school_id, f.id) x),
  choisis as (select * from o where (coalesce(btrim(p_query), '') = '' or name ilike '%' || replace(replace(replace(btrim(p_query), '\', '\\'), '%', '\%'), '_', '\_') || '%')
    and case p_state when 'left' then left_ > 0 when 'paid' then left_ <= 0 else true end),
  page as (select * from choisis order by lower(name), student_id limit 50 offset greatest(coalesce(p_offset, 0), 0))
  select jsonb_build_object('admin', private.school_role(f.school_id, array['admin']), 'pupils', (select count(*) from o), 'expected', (select coalesce(sum(amount - discount), 0) from o), 'paid', (select coalesce(sum(paid), 0) from o),
    'left', (select coalesce(sum(left_), 0) from o), 'late', (select count(*) from o where left_ > 0 and due_on < jour), 'found', (select count(*) from choisis),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', p.student_id, 'name', p.name, 'class', k.name, 'discount', p.discount, 'reason', coalesce(d.reason, ''), 'paid', p.paid, 'left', p.left_, 'late', p.left_ > 0 and p.due_on < jour,
        'payments', (select coalesce(jsonb_agg(jsonb_build_object('id', y.id, 'amount', y.amount, 'method', y.method, 'recorded_at', y.recorded_at, 'cancelled_at', y.cancelled_at) order by y.recorded_at), '[]'::jsonb)
          from public.school_fee_payments y where y.fee_id = f.id and y.student_id = p.student_id)) order by lower(p.name), p.student_id), '[]'::jsonb)
      from page p left join public.school_classes k on k.id = p.class_id left join public.school_fee_discounts d on d.fee_id = f.id and d.student_id = p.student_id)) into r;
  return r;
end $$;

-- 2. La caisse : ce qui entre et ce qui sort -------------------------------------------------
-- On ajoute et on annule ; on ne réécrit jamais une ligne.
create table public.school_cash (
  id uuid primary key,
  school_id uuid not null references public.schools(id),
  kind text not null check (kind in ('income','expense','salary')),
  label text not null check (char_length(btrim(label)) between 2 and 160),
  amount numeric(12,2) not null check (amount > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  method text not null check (method in ('cash','mobile','bank','other')),
  happened_on date not null,
  payee_id uuid,
  period date check (period = date_trunc('month', period)::date),
  recorded_by uuid references auth.users(id) on delete set null,
  recorded_at timestamptz not null default now(),
  cancelled_at timestamptz,
  check ((kind = 'salary') = (payee_id is not null and period is not null)),
  foreign key (school_id, payee_id) references public.school_memberships(school_id, user_id) on update cascade
);
create index on public.school_cash (school_id, happened_on);
create index on public.school_cash (school_id, payee_id, period);
create index on public.school_cash (recorded_by);
create index if not exists school_fee_payments_day on public.school_fee_payments (school_id, recorded_at);
alter table public.school_cash enable row level security;
revoke all on public.school_cash from public, anon, authenticated;
grant select on public.school_cash to authenticated;
create policy cash_read on public.school_cash for select to authenticated using (private.school_role(school_id, array['admin'])
  or (kind <> 'salary' and private.school_can(school_id, 'fees.manage', null)) or (payee_id = (select auth.uid()) and private.school_member(school_id)));
-- Le salaire du mois : la direction seule.
create table private.school_salaries (
  school_id uuid not null,
  user_id uuid not null,
  amount numeric(12,2) not null check (amount >= 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  updated_at timestamptz not null default now(),
  primary key (school_id, user_id),
  foreign key (school_id, user_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
alter table private.school_salaries enable row level security;
create table private.school_fee_reminders (
  school_id uuid not null,
  student_id uuid not null,
  sent_at timestamptz not null default now(),
  primary key (school_id, student_id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id) on update cascade on delete cascade
);
alter table private.school_fee_reminders enable row level security;
revoke all on private.school_salaries, private.school_fee_reminders from public, anon, authenticated;

create function public.colombe_save_cash(p_id uuid, p_school uuid, p_kind text, p_label text, p_amount numeric, p_currency text, p_method text, p_day date, p_payee uuid default null, p_period date default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare chef boolean := private.school_role(p_school, array['admin']); jour date := private.school_today(p_school); t text := regexp_replace(btrim(coalesce(p_label, '')), '\s+', ' ', 'g'); mois date := date_trunc('month', p_period)::date;
begin
  if not (chef or (coalesce(p_kind, '') <> 'salary' and private.school_can(p_school, 'fees.manage', null))) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_kind = 'salary' then
    if p_payee is null or mois is null or not exists (select 1 from public.school_memberships where school_id = p_school and user_id = p_payee and account and role not in ('student','parent')) then raise exception 'cash_invalid' using errcode = '22023'; end if;
    t := 'Salaire ' || to_char(mois, 'MM/YYYY');
  end if;
  if p_id is null or p_kind is null or p_kind not in ('income','expense','salary') or char_length(t) not between 2 and 160 or p_amount is null or round(p_amount, 2) <= 0 or p_amount > 9999999999
    or coalesce(p_currency, '') !~ '^[A-Z]{3}$' or coalesce(p_method, '') not in ('cash','mobile','bank','other') or p_day is null or p_day > jour or p_day < jour - 366 then raise exception 'cash_invalid' using errcode = '22023'; end if;
  insert into public.school_cash (id, school_id, kind, label, amount, currency, method, happened_on, payee_id, period, recorded_by)
    values (p_id, p_school, p_kind, t, round(p_amount, 2), p_currency, p_method, p_day, case when p_kind = 'salary' then p_payee end, case when p_kind = 'salary' then mois end, (select auth.uid()))
    on conflict (id) do nothing;
  if not found then
    -- Le même envoi, refait après une coupure, ne compte qu'une fois.
    if exists (select 1 from public.school_cash where id = p_id and school_id = p_school and amount = round(p_amount, 2)) then return p_id; end if;
    raise exception 'cash_invalid' using errcode = '22023';
  end if;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'cash.' || p_kind, p_id::text);
  if p_kind = 'salary' then
    perform private.notify(p_payee, 'fees', 'Paiement de salaire noté', t || ' · ' || private.money(round(p_amount, 2), p_currency), jsonb_build_object('page', 'school', 'school', p_school));
  end if;
  return p_id;
end $$;
create function public.colombe_cancel_cash(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
declare c public.school_cash;
begin
  select * into c from public.school_cash where id = p_id and cancelled_at is null for update;
  if c.id is null or not (private.school_role(c.school_id, array['admin']) or (c.kind <> 'salary' and private.school_can(c.school_id, 'fees.manage', null))) then raise exception 'Forbidden' using errcode = '42501'; end if;
  update public.school_cash set cancelled_at = now() where id = p_id;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), c.school_id, 'cash.cancelled', p_id::text);
end $$;
create function public.colombe_salaries(p_school uuid, p_month date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare mois date := date_trunc('month', p_month)::date;
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', private.school_name_of(p_school, m.user_id), 'role', m.role, 'amount', b.amount, 'currency', b.currency,
      'paid', (select coalesce(jsonb_object_agg(z.currency, z.total), '{}'::jsonb) from (select c.currency, sum(c.amount) as total from public.school_cash c
        where c.school_id = p_school and c.payee_id = m.user_id and c.period = mois and c.cancelled_at is null group by c.currency) z)) order by lower(private.school_name_of(p_school, m.user_id))), '[]'::jsonb)
    from public.school_memberships m left join private.school_salaries b on b.school_id = p_school and b.user_id = m.user_id where m.school_id = p_school and m.account and m.role not in ('student','parent','former'));
end $$;
create function public.colombe_set_salary(p_school uuid, p_user uuid, p_amount numeric, p_currency text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_amount is null or p_amount < 0 or p_amount > 9999999999 or coalesce(p_currency, '') !~ '^[A-Z]{3}$'
    or not exists (select 1 from public.school_memberships where school_id = p_school and user_id = p_user and account and role not in ('student','parent','former')) then raise exception 'cash_invalid' using errcode = '22023'; end if;
  insert into private.school_salaries (school_id, user_id, amount, currency) values (p_school, p_user, round(p_amount, 2), p_currency)
    on conflict (school_id, user_id) do update set amount = excluded.amount, currency = excluded.currency, updated_at = now();
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'salary.changed', p_user::text);
end $$;

-- Tout l'argent d'une période, devise par devise : on n'additionne jamais des dollars et des francs.
create function public.colombe_finance(p_school uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare chef boolean := private.school_role(p_school, array['admin']); jour date := private.school_today(p_school); z text := coalesce((select timezone from public.schools where id = p_school), 'UTC'); r jsonb;
begin
  if not private.school_can(p_school, 'fees.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to > p_from + 800 then raise exception 'cash_invalid' using errcode = '22023'; end if;
  with dus as (select o.currency, sum(o.amount - o.discount) as expected, sum(o.discount) as discount, sum(o.paid) as paid, sum(o.left_) as left_, sum(o.left_) filter (where o.left_ > 0 and o.due_on < jour) as late,
      count(distinct o.student_id) filter (where o.left_ > 0 and o.due_on < jour) as late_pupils from private.fee_owed(p_school) o group by o.currency),
  mouvements as (select 'fee' as kind, f.currency, p.amount, p.method, (p.recorded_at at time zone z)::date as day, f.title || ' · ' || private.school_name_of(p_school, p.student_id) as label, p.id, p.recorded_at as at, false as can_cancel
      from public.school_fee_payments p join public.school_fees f on f.id = p.fee_id where p.school_id = p_school and p.cancelled_at is null
    union all select c.kind, c.currency, c.amount, c.method, c.happened_on, case when c.kind = 'salary' and chef then c.label || ' · ' || private.school_name_of(p_school, c.payee_id) else c.label end, c.id, c.recorded_at, chef or c.kind <> 'salary'
      from public.school_cash c where c.school_id = p_school and c.cancelled_at is null),
  sommes as (select currency, sum(amount) filter (where kind = 'fee' and day between p_from and p_to) as fees, sum(amount) filter (where kind = 'income' and day between p_from and p_to) as income,
      sum(amount) filter (where kind = 'expense' and day between p_from and p_to) as expense, sum(amount) filter (where kind = 'salary' and day between p_from and p_to) as salary,
      sum(case when kind in ('fee','income') then amount else -amount end) filter (where method = 'cash') as cash from mouvements group by currency)
  select jsonb_build_object('admin', chef, 'today', jour,
    'currencies', (select coalesce(jsonb_agg(jsonb_build_object('currency', coalesce(d.currency, m.currency), 'expected', coalesce(d.expected, 0), 'discount', coalesce(d.discount, 0), 'paid', coalesce(d.paid, 0), 'left', coalesce(d.left_, 0),
        'late', coalesce(d.late, 0), 'late_pupils', coalesce(d.late_pupils, 0), 'fees', coalesce(m.fees, 0), 'income', coalesce(m.income, 0), 'expense', coalesce(m.expense, 0), 'salary', coalesce(m.salary, 0), 'cash', coalesce(m.cash, 0))
        order by coalesce(d.currency, m.currency)), '[]'::jsonb) from dus d full join sommes m on m.currency = d.currency),
    'moves', (select coalesce(jsonb_agg(to_jsonb(x) order by x.day desc, x.at desc), '[]'::jsonb) from (select * from mouvements where day between p_from and p_to order by day desc, at desc limit 200) x),
    'count', (select count(*) from mouvements where day between p_from and p_to)) into r;
  return r;
end $$;
-- Les retards, cinquante élèves à la fois, le plus ancien d'abord.
create function public.colombe_fee_late(p_school uuid, p_class uuid default null, p_offset integer default 0) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare jour date := private.school_today(p_school); r jsonb;
begin
  if not private.school_can(p_school, 'fees.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  with o as materialized (select x.*, k.name as klass from private.fee_owed(p_school) x left join public.school_classes k on k.id = x.class_id where x.left_ > 0 and x.due_on < jour),
  sommes as (select student_id, currency, sum(left_) as total from o group by student_id, currency),
  dettes as (select student_id, jsonb_object_agg(currency, total) as owed from sommes group by student_id),
  retards as (select o.student_id, min(o.due_on) as since, max(o.klass) as klass, d.owed from o join dettes d on d.student_id = o.student_id
      group by o.student_id, d.owed having p_class is null or bool_or(o.class_id = p_class)),
  page as (select * from retards order by since, student_id limit 50 offset greatest(coalesce(p_offset, 0), 0))
  select jsonb_build_object('count', (select count(*) from retards), 'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', p.student_id, 'name', private.school_name_of(p_school, p.student_id), 'class', p.klass, 'since', p.since, 'owed', p.owed,
      'reached', exists (select 1 from public.school_parent_links l where l.school_id = p_school and l.student_id = p.student_id and l.status = 'accepted') or exists (select 1 from public.school_memberships m where m.school_id = p_school and m.user_id = p.student_id and m.account),
      'reminded', (select sent_at from private.school_fee_reminders e where e.school_id = p_school and e.student_id = p.student_id)) order by p.since, p.student_id), '[]'::jsonb) from page p)) into r;
  return r;
end $$;
-- Un rappel poli à la famille, au plus une fois tous les trois jours.
create function public.colombe_remind_late(p_school uuid, p_class uuid default null, p_student uuid default null) returns integer language plpgsql security definer set search_path = '' as $$
declare jour date := private.school_today(p_school); x record; n integer := 0;
begin
  if not private.school_can(p_school, 'fees.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text, 19));
  for x in select o.student_id, string_agg(o.montant, ' + ' order by o.montant) as montant from (select w.student_id, private.money(sum(w.left_), w.currency) as montant from private.fee_owed(p_school) w
        where w.left_ > 0 and w.due_on < jour and (p_class is null or w.class_id = p_class) and (p_student is null or w.student_id = p_student) group by w.student_id, w.currency) o
      where not exists (select 1 from private.school_fee_reminders e where e.school_id = p_school and e.student_id = o.student_id and e.sent_at > now() - interval '3 days') group by o.student_id loop
    perform private.notify(u.id, 'fees', 'Rappel de l’école · ' || private.person(x.student_id, p_school), 'Reste à payer : ' || x.montant, jsonb_build_object('page', 'school', 'school', p_school))
      from (select l.parent_id as id from public.school_parent_links l where l.school_id = p_school and l.student_id = x.student_id and l.status = 'accepted'
        union select x.student_id where not exists (select 1 from public.school_parent_links l where l.school_id = p_school and l.student_id = x.student_id and l.status = 'accepted')) u join auth.users a on a.id = u.id;
    if found then
      insert into private.school_fee_reminders (school_id, student_id) values (p_school, x.student_id) on conflict (school_id, student_id) do update set sent_at = now();
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- 3. Les statistiques ---------------------------------------------------------------------------
create function public.colombe_attendance_rate(p_school uuid, p_days integer) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare jour date := private.school_today(p_school);
begin
  if not private.school_can(p_school, 'results.view', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return (select jsonb_build_object('present', count(*) filter (where status in ('present','late')), 'late', count(*) filter (where status = 'late'), 'absent', count(*) filter (where status = 'absent'), 'all', count(*))
    from public.school_attendance where school_id = p_school and day between jour - least(greatest(coalesce(p_days, 7), 1), 366) + 1 and jour);
end $$;
create function public.colombe_school_stats(p_school uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare jour date := private.school_today(p_school); y public.school_years; t public.school_terms;
begin
  if not private.school_can(p_school, 'results.view', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into y from public.school_years where school_id = p_school order by jour between starts_on and ends_on desc, starts_on desc limit 1;
  select x.* into t from public.school_terms x where x.year_id = y.id and exists (select 1 from public.school_report_cards r where r.term_id = x.id and r.published) order by x.starts_on desc limit 1;
  return jsonb_build_object('year', y.name, 'term', t.name,
    'pupils', (select jsonb_build_object('all', count(*), 'girls', count(*) filter (where m.sex = 'F'), 'boys', count(*) filter (where m.sex = 'M'), 'accounts', count(*) filter (where m.account),
        'parents', count(*) filter (where exists (select 1 from public.school_parent_links l where l.school_id = p_school and l.student_id = m.user_id and l.status = 'accepted')))
      from public.school_memberships m where m.school_id = p_school and m.role = 'student' and exists (select 1 from public.school_enrollments e join public.school_classes k on k.id = e.class_id where e.school_id = p_school and e.user_id = m.user_id and k.year_id = y.id)),
    'staff', (select count(*) from public.school_memberships where school_id = p_school and role not in ('student','parent','former')),
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'pupils', e.n, 'girls', e.girls, 'presence', a.rate, 'average', b.average, 'passed', b.passed) order by lower(k.name)), '[]'::jsonb)
      from public.school_classes k
      cross join lateral (select count(*) as n, count(*) filter (where m.sex = 'F') as girls from public.school_enrollments e join public.school_memberships m on m.school_id = e.school_id and m.user_id = e.user_id where e.class_id = k.id) e
      cross join lateral (select round(100.0 * count(*) filter (where status in ('present','late')) / nullif(count(*), 0), 1) as rate from public.school_attendance where school_id = p_school and class_id = k.id and day > jour - 30) a
      cross join lateral (select round(avg(r.percent), 1) as average, round(100.0 * count(*) filter (where r.percent >= 50) / nullif(count(r.percent), 0), 1) as passed from public.school_report_cards r where r.class_id = k.id and r.term_id = t.id and r.published) b
      where k.school_id = p_school and k.year_id = y.id),
    'weeks', (select coalesce(jsonb_agg(jsonb_build_object('week', w.week, 'presence', w.rate) order by w.week), '[]'::jsonb) from (select date_trunc('week', day)::date as week, round(100.0 * count(*) filter (where status in ('present','late')) / count(*), 1) as rate
      from public.school_attendance where school_id = p_school and day > jour - 56 group by 1) w),
    'subjects', (select coalesce(jsonb_agg(jsonb_build_object('name', s.subject, 'average', s.average) order by s.average desc), '[]'::jsonb) from (select l.subject, round(avg(l.percent), 1) as average
      from public.school_report_lines l join public.school_report_cards r on r.id = l.report_id where r.school_id = p_school and r.term_id = t.id and r.published and l.percent is not null group by l.subject) s),
    'homework', (select jsonb_build_object('given', count(*), 'copies', coalesce(sum((select count(*) from public.school_submissions z where z.item_id = i.id)), 0), 'waiting', coalesce(sum((select count(*) from public.school_submissions z where z.item_id = i.id and z.graded_at is null)), 0))
      from public.school_items i join public.school_classes k on k.id = i.class_id where i.school_id = p_school and i.kind = 'assignment' and i.published and k.year_id = y.id),
    'fees', case when private.school_can(p_school, 'fees.manage', null) then (select coalesce(jsonb_agg(jsonb_build_object('currency', f.currency, 'expected', f.expected, 'paid', f.paid) order by f.currency), '[]'::jsonb)
      from (select currency, sum(amount - discount) as expected, sum(paid) as paid from private.fee_owed(p_school) group by currency) f) else '[]'::jsonb end);
end $$;

-- 4. Les droits -----------------------------------------------------------------------------------
revoke all on function private.fee_year(), private.fee_covers(uuid, uuid, uuid), private.fee_owed(uuid, uuid) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_set_discount(uuid,uuid,numeric,text)','colombe_fee_book(uuid,text,text,integer)','colombe_save_cash(uuid,uuid,text,text,numeric,text,text,date,uuid,date)','colombe_cancel_cash(uuid)',
    'colombe_salaries(uuid,date)','colombe_set_salary(uuid,uuid,numeric,text)','colombe_finance(uuid,date,date)','colombe_fee_late(uuid,uuid,integer)','colombe_remind_late(uuid,uuid,uuid)','colombe_attendance_rate(uuid,integer)','colombe_school_stats(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach f in array array['school_cash','school_fee_discounts'] loop execute format('alter publication supabase_realtime add table public.%I', f); end loop;
  end if;
end $$;
commit;
