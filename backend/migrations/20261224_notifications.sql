-- COLOMBE : frais scolaires et notifications.
-- Une notification ne dit que ce que la personne peut déjà voir dans l'application.

-- 1. Frais scolaires ----------------------------------------------------------------
create table public.school_fees (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  class_id uuid,
  title text not null check (char_length(title) between 2 and 120),
  amount numeric(12,2) not null check (amount > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  due_on date not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  cancelled_at timestamptz,
  foreign key (school_id, class_id) references public.school_classes(school_id, id),
  unique (school_id, id)
);
create index school_fees_class_idx on public.school_fees (school_id, class_id);
create index school_fees_author_idx on public.school_fees (created_by);
create table public.school_fee_payments (
  id uuid primary key,
  school_id uuid not null,
  fee_id uuid not null,
  student_id uuid not null,
  amount numeric(12,2) not null check (amount > 0),
  method text not null check (method in ('cash','mobile','bank','other')),
  recorded_by uuid references auth.users(id) on delete set null,
  recorded_at timestamptz not null default now(),
  cancelled_at timestamptz,
  foreign key (school_id, fee_id) references public.school_fees(school_id, id),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id)
);
create index school_fee_payments_fee_idx on public.school_fee_payments (school_id, fee_id, student_id);
create index school_fee_payments_student_idx on public.school_fee_payments (school_id, student_id);
create index school_fee_payments_author_idx on public.school_fee_payments (recorded_by);
alter table public.school_fees enable row level security;
alter table public.school_fee_payments enable row level security;
revoke all on public.school_fees, public.school_fee_payments from public, anon, authenticated;
grant select on public.school_fees, public.school_fee_payments to authenticated;
grant all on public.school_fees, public.school_fee_payments to service_role;

create function private.has_parent(s uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_parent_links where school_id = s and student_id = p_student and status = 'accepted')
$$;
-- Les frais concernent le parent. Sans parent relié, l'élève les voit lui-même (université).
create function private.sees_fee(s uuid, c uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_active(s) and exists (
    select 1 from public.school_enrollments e where e.school_id = s and (c is null or e.class_id = c)
      and (private.parent_of(s, e.user_id) or (e.user_id = (select auth.uid()) and not private.has_parent(s, e.user_id)))))
$$;
create function private.sees_fee_payment(s uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.school_role(s, array['admin']) or (private.school_active(s)
    and (private.parent_of(s, p_student) or (p_student = (select auth.uid()) and not private.has_parent(s, p_student))))
$$;
revoke all on function private.has_parent(uuid, uuid), private.sees_fee(uuid, uuid), private.sees_fee_payment(uuid, uuid) from public, anon, authenticated;
grant execute on function private.sees_fee(uuid, uuid), private.sees_fee_payment(uuid, uuid) to authenticated;
create policy fees_read on public.school_fees for select to authenticated using (private.sees_fee(school_id, class_id));
create policy fee_payments_read on public.school_fee_payments for select to authenticated using (private.sees_fee_payment(school_id, student_id));

create function private.fee_left(p_fee uuid, p_student uuid) returns numeric
language sql stable security definer set search_path = '' as $$
  select f.amount - coalesce((select sum(p.amount) from public.school_fee_payments p
    where p.fee_id = f.id and p.student_id = p_student and p.cancelled_at is null), 0) from public.school_fees f where f.id = p_fee
$$;
-- Qui prévenir pour un frais : les parents, sinon l'élève.
create function private.fee_people(p_fee uuid) returns table (user_id uuid, student_id uuid)
language sql stable security definer set search_path = '' as $$
  select distinct coalesce(l.parent_id, e.user_id), e.user_id from public.school_fees f
    join public.school_enrollments e on e.school_id = f.school_id and (f.class_id is null or e.class_id = f.class_id)
    left join public.school_parent_links l on l.school_id = e.school_id and l.student_id = e.user_id and l.status = 'accepted'
    where f.id = p_fee and f.cancelled_at is null
$$;

create function public.colombe_create_fee(p_school uuid, p_class uuid, p_title text, p_amount numeric, p_currency text, p_due date) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r uuid; t text := btrim(coalesce(p_title, '')); d text := upper(btrim(coalesce(p_currency, '')));
begin
  if not private.school_role(p_school, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if char_length(t) not between 2 and 120 or p_amount is null or p_amount <= 0 or p_amount > 9999999999 or d !~ '^[A-Z]{3}$'
    or p_due is null or p_due not between current_date - 366 and current_date + 732 then
    raise exception 'fee_invalid' using errcode = '22023';
  end if;
  insert into public.school_fees (school_id, class_id, title, amount, currency, due_on, created_by)
    values (p_school, p_class, t, round(p_amount, 2), d, p_due, (select auth.uid())) returning id into r;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'fee.created', r::text);
  return r;
end $$;
-- p_id vient de l'appareil : renvoyer le même paiement ne le compte pas deux fois.
create function public.colombe_record_fee_payment(p_id uuid, p_fee uuid, p_student uuid, p_amount numeric, p_method text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare f public.school_fees;
begin
  select * into f from public.school_fees where id = p_fee for update;
  if not found or not private.school_role(f.school_id, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if exists (select 1 from public.school_fee_payments where id = p_id) then
    if exists (select 1 from public.school_fee_payments where id = p_id and fee_id = p_fee and student_id = p_student and amount = round(p_amount, 2)) then return p_id; end if;
    raise exception 'payment_invalid' using errcode = '22023';
  end if;
  if p_id is null or f.cancelled_at is not null or p_amount is null or round(p_amount, 2) <= 0
    or not exists (select 1 from public.school_enrollments where school_id = f.school_id and user_id = p_student and (f.class_id is null or class_id = f.class_id)) then
    raise exception 'payment_invalid' using errcode = '22023';
  end if;
  if round(p_amount, 2) > private.fee_left(p_fee, p_student) then raise exception 'payment_too_high' using errcode = '22023'; end if;
  insert into public.school_fee_payments (id, school_id, fee_id, student_id, amount, method, recorded_by)
    values (p_id, f.school_id, p_fee, p_student, round(p_amount, 2), p_method, (select auth.uid()));
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), f.school_id, 'fee.paid', p_id::text);
  return p_id;
end $$;
-- Rien ne s'efface : une erreur s'annule et reste dans le journal.
create function public.colombe_cancel_fee_payment(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_fee_payments where id = p_id and cancelled_at is null for update;
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  update public.school_fee_payments set cancelled_at = now() where id = p_id;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'fee.payment_cancelled', p_id::text);
end $$;
create function public.colombe_cancel_fee(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select school_id into s from public.school_fees where id = p_id and cancelled_at is null for update;
  if s is null or not private.school_role(s, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if exists (select 1 from public.school_fee_payments where fee_id = p_id and cancelled_at is null) then
    raise exception 'fee_has_payments' using errcode = '22023';
  end if;
  update public.school_fees set cancelled_at = now() where id = p_id;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), s, 'fee.cancelled', p_id::text);
end $$;

-- 2. Notifications ------------------------------------------------------------------
create table public.notices (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('courses','homework','school','agenda','fees','groups','requests')),
  title text not null,
  body text not null default '',
  target jsonb not null default '{}',
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index notices_user_idx on public.notices (user_id, id desc);
alter table public.notices enable row level security;
revoke all on public.notices from public, anon, authenticated;
grant select on public.notices to authenticated;
grant all on public.notices to service_role;
create policy notices_read on public.notices for select to authenticated using (user_id = (select auth.uid()));

create table private.notice_prefs (
  user_id uuid primary key references auth.users(id) on delete cascade,
  off text[] not null default '{}'
    check (off <@ array['messages','groups','courses','homework','school','agenda','fees','preview'])
);
create table private.muted_conversations (
  user_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  primary key (user_id, conversation_id)
);
create index muted_conversations_conversation_idx on private.muted_conversations (conversation_id);
-- Un jeton par appareil, gardé en empreinte. Il ne donne accès qu'aux notifications et meurt avec la session.
create table private.notice_devices (
  token_hash text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null,
  seen_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index notice_devices_user_idx on private.notice_devices (user_id);
alter table private.notice_prefs enable row level security;
alter table private.muted_conversations enable row level security;
alter table private.notice_devices enable row level security;
revoke all on private.notice_prefs, private.muted_conversations, private.notice_devices from public, anon, authenticated;

create function private.notify(p_user uuid, p_kind text, p_title text, p_body text, p_target jsonb default '{}') returns void
language sql security definer set search_path = '' as $$
  insert into public.notices (user_id, kind, title, body, target)
    select p_user, p_kind, left(p_title, 160), left(coalesce(p_body, ''), 300), p_target
    where p_user is not null and private.account_active(p_user)
$$;
create function private.person(p_user uuid, s uuid default null) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select registry_name from public.school_memberships where school_id = s and user_id = p_user),
    (select display_name from public.profiles where id = p_user), 'Quelqu’un')
$$;
create function private.local_moment(s uuid, p_at timestamptz) returns text
language sql stable security definer set search_path = '' as $$
  select to_char(p_at at time zone (select timezone from public.schools where id = s), 'DD/MM à HH24"h"MI')
$$;
create function private.school_admins(s uuid) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select user_id from public.school_memberships where school_id = s and role = 'admin'
$$;

-- Contenu publié pour une classe ou pour l'école
create function private.notice_item() returns trigger
language plpgsql security definer set search_path = '' as $$
declare i public.school_items; enfant text;
begin
  select * into i from public.school_items where id = new.item_id;
  select string_agg(distinct private.person(l.student_id, l.school_id), ', ') into enfant from public.school_parent_links l
    join public.school_enrollments e on e.school_id = l.school_id and e.user_id = l.student_id and e.class_id = i.class_id
    where l.school_id = new.school_id and l.parent_id = new.user_id and l.status = 'accepted';
  perform private.notify(new.user_id, case i.kind when 'assignment' then 'homework' when 'announcement' then 'school' else 'courses' end,
    case i.kind when 'assignment' then 'Nouveau devoir' when 'lesson' then 'Nouvelle leçon' when 'resource' then 'Nouveau document'
      when 'timetable' then 'Cours programmé' else 'Annonce de l’école' end || coalesce(' · ' || enfant, ''),
    concat_ws(' · ', (select name from public.school_subjects where id = i.subject_id), i.title,
      'pour le ' || private.local_moment(i.school_id, i.due_at), private.local_moment(i.school_id, i.starts_at)),
    jsonb_build_object('page', 'school', 'school', new.school_id, 'item', i.id));
  return null;
end $$;
create trigger notice_item after insert on public.school_notifications for each row execute function private.notice_item();

create function private.notice_item_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare titre text; quand timestamptz := coalesce(new.due_at, new.starts_at);
begin
  if old.published and not new.published and coalesce(old.starts_at, old.due_at) > now() then
    titre := case when new.kind = 'assignment' then 'Devoir retiré' else 'Cours annulé' end;
  elsif old.published and new.published and (new.starts_at is distinct from old.starts_at or new.due_at is distinct from old.due_at) then
    titre := case when new.kind = 'assignment' then 'Date du devoir modifiée' else 'Horaire modifié' end;
  else
    return null;
  end if;
  perform private.notify(n.user_id, case when new.kind = 'assignment' then 'homework' else 'courses' end, titre,
    concat_ws(' · ', new.title, private.local_moment(new.school_id, quand)),
    jsonb_build_object('page', 'school', 'school', new.school_id, 'item', new.id))
    from public.school_notifications n where n.school_id = new.school_id and n.item_id = new.id and private.school_active(new.school_id);
  return null;
end $$;
create trigger notice_item_changed after update on public.school_items for each row execute function private.notice_item_changed();

create function private.notice_submission() returns trigger
language plpgsql security definer set search_path = '' as $$
declare i public.school_items; cible jsonb;
begin
  select * into i from public.school_items where id = new.item_id;
  cible := jsonb_build_object('page', 'school', 'school', new.school_id, 'item', new.item_id);
  if tg_op = 'INSERT' then
    perform private.notify(i.created_by, 'homework', 'Devoir rendu · ' || private.person(new.student_id, new.school_id), i.title, cible)
      where exists (select 1 from public.school_memberships where school_id = new.school_id and user_id = i.created_by and role in ('admin','teacher'));
  elsif new.score is not null and new.score is distinct from old.score then
    perform private.notify(new.student_id, 'homework', 'Devoir corrigé', i.title || ' · ta note est disponible', cible);
    perform private.notify(l.parent_id, 'homework', 'Devoir corrigé · ' || private.person(new.student_id, new.school_id), i.title || ' · la note est disponible', cible)
      from public.school_parent_links l where l.school_id = new.school_id and l.student_id = new.student_id and l.status = 'accepted';
  end if;
  return null;
end $$;
create trigger notice_submission after insert or update of score on public.school_submissions for each row execute function private.notice_submission();

create function private.notice_attendance() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nom text := private.person(new.student_id, new.school_id); cible jsonb := jsonb_build_object('page', 'school', 'school', new.school_id);
begin
  if new.justified_by is not null and (tg_op = 'INSERT' or old.justified_by is null) then
    perform private.notify(a, 'school', 'Absence justifiée · ' || nom, to_char(new.day, 'DD/MM'), cible) from private.school_admins(new.school_id) a;
  elsif new.status in ('absent','late') and new.day >= current_date - 7 and (tg_op = 'INSERT' or new.status <> old.status) then
    perform private.notify(l.parent_id, 'school', case new.status when 'late' then 'Retard · ' else 'Absence · ' end || nom,
      to_char(new.day, 'DD/MM') || ' · vous pouvez la justifier', cible)
      from public.school_parent_links l where l.school_id = new.school_id and l.student_id = new.student_id and l.status = 'accepted';
  end if;
  return null;
end $$;
create trigger notice_attendance after insert or update on public.school_attendance for each row execute function private.notice_attendance();

create function private.notice_report() returns trigger
language plpgsql security definer set search_path = '' as $$
declare cible jsonb := jsonb_build_object('page', 'school', 'school', new.school_id); p text;
begin
  if new.published and (tg_op = 'INSERT' or not old.published or new.summary is distinct from old.summary) then
    select name into p from public.school_terms where id = new.term_id;
    perform private.notify(new.student_id, 'school', 'Bulletin disponible', p, cible);
    perform private.notify(l.parent_id, 'school', 'Bulletin à signer · ' || private.person(new.student_id, new.school_id), p, cible)
      from public.school_parent_links l where l.school_id = new.school_id and l.student_id = new.student_id and l.status = 'accepted';
  end if;
  return null;
end $$;
create trigger notice_report after insert or update on public.school_report_cards for each row execute function private.notice_report();

-- Demandes
create function private.notice_membership() returns trigger
language plpgsql security definer set search_path = '' as $$
declare ecole text := (select name from public.schools where id = new.school_id); cible jsonb := jsonb_build_object('page', 'school', 'school', new.school_id);
begin
  if tg_op = 'INSERT' then
    perform private.notify(a, 'requests', 'Demande d’adhésion', private.person(new.user_id) || ' · ' || ecole, cible) from private.school_admins(new.school_id) a;
  elsif new.status <> old.status then
    perform private.notify(new.user_id, 'requests', case new.status when 'accepted' then 'Adhésion acceptée' else 'Adhésion refusée' end, ecole, cible);
  end if;
  return null;
end $$;
create trigger notice_membership after insert or update of status on public.school_membership_requests for each row execute function private.notice_membership();

create function private.notice_parent_link() returns trigger
language plpgsql security definer set search_path = '' as $$
declare ecole text := (select name from public.schools where id = new.school_id); cible jsonb := jsonb_build_object('page', 'school', 'school', new.school_id);
begin
  if tg_op = 'INSERT' then
    perform private.notify(a, 'requests', 'Parent à valider', private.person(new.parent_id) || ' · ' || new.child_name, cible) from private.school_admins(new.school_id) a;
  elsif old.status = 'pending' and new.status in ('accepted','refused') then
    perform private.notify(new.parent_id, 'requests', case new.status when 'accepted' then 'Vous suivez maintenant ' else 'Demande refusée · ' end || new.child_name, ecole, cible);
    if new.status = 'accepted' then
      perform private.notify(new.student_id, 'requests', 'Un parent suit ton école', private.person(new.parent_id) || ' · ' || ecole, cible);
    end if;
  end if;
  return null;
end $$;
create trigger notice_parent_link after insert or update of status on public.school_parent_links for each row execute function private.notice_parent_link();

create function private.notice_contact() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.status = 'pending' then
    perform private.notify(new.recipient_id, 'requests', 'Demande de discussion', private.person(new.requester_id), '{"page":"requests"}');
  elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status = 'accepted' then
    perform private.notify(new.requester_id, 'requests', 'Demande acceptée', private.person(new.recipient_id) || ' a accepté de discuter', '{"page":"messages"}');
  end if;
  return null;
end $$;
create trigger notice_contact after insert or update of status on private.contact_requests for each row execute function private.notice_contact();

-- Groupes et réunions
create function private.notice_group() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.conversations; v uuid := (select auth.uid());
begin
  if v is null or v = new.user_id then return null; end if;
  select * into c from public.conversations where id = new.conversation_id;
  if c.kind = 'group' and not private.is_official_group(c.id) then
    if tg_table_name = 'conversation_members' then
      perform private.notify(new.user_id, 'groups', 'Ajouté au groupe', c.title || ' · par ' || private.person(v),
        jsonb_build_object('page', 'chat', 'conversation', c.id, 'group', true, 'title', c.title));
    end if;
  end if;
  if tg_table_name = 'group_call_participants' and (to_jsonb(new) ->> 'status') = 'invited' then
    perform private.notify(new.user_id, 'groups', 'Réunion en cours', coalesce(c.title, private.person(v)) || ' · ouvrez COLOMBE pour la rejoindre',
      jsonb_build_object('page', 'chat', 'conversation', c.id, 'group', c.kind = 'group', 'title', coalesce(c.title, private.person(v))));
  end if;
  return null;
end $$;
create trigger notice_group after insert on public.conversation_members for each row execute function private.notice_group();
create trigger notice_group after insert on public.group_call_participants for each row execute function private.notice_group();

-- Agenda partagé et bibliothèque : tout le monde peut les voir
create function private.notice_shared() returns trigger
language plpgsql security definer set search_path = '' as $$
declare n jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end; titre text; genre text; page text; quand text := '';
begin
  if tg_table_name = 'school_events' then
    if not (n ->> 'is_shared')::boolean or (o is not null and (o ->> 'is_shared')::boolean and o ->> 'starts_at' = n ->> 'starts_at')
      or (n ->> 'starts_at')::timestamptz < now() then return null; end if;
    titre := case when o is not null and (o ->> 'is_shared')::boolean then 'Date modifiée dans l’agenda' else 'Nouveau dans l’agenda' end;
    genre := 'agenda'; page := 'agenda';
  else
    if not (n ->> 'published')::boolean or (o is not null and (o ->> 'published')::boolean) then return null; end if;
    titre := case tg_table_name when 'learning_exercises' then 'Nouvel exercice' else 'Nouveau cours PDF' end;
    genre := case tg_table_name when 'learning_exercises' then 'homework' else 'courses' end; page := 'library';
  end if;
  insert into public.notices (user_id, kind, title, body, target)
    select p.id, genre, titre, left(n ->> 'title', 300), jsonb_build_object('page', page) from public.profiles p
    where p.id is distinct from coalesce((select auth.uid()), (n ->> 'created_by')::uuid) and private.account_active(p.id);
  return null;
end $$;
create trigger notice_shared after insert or update on public.school_events for each row execute function private.notice_shared();
create trigger notice_shared after insert or update on public.learning_exercises for each row execute function private.notice_shared();
create trigger notice_shared after insert or update on public.learning_resources for each row execute function private.notice_shared();

-- Frais
create function private.money(p_amount numeric, p_currency text) returns text
language sql immutable set search_path = '' as $$
  select case when p_amount = trunc(p_amount) then trunc(p_amount)::text else replace(p_amount::numeric(12,2)::text, '.', ',') end || ' ' || p_currency
$$;
create function private.notice_fee() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.notify(f.user_id, 'fees', case when tg_op = 'INSERT' then 'Nouveau frais scolaire · ' else 'Frais annulé · ' end || private.person(f.student_id, new.school_id),
    new.title || ' · ' || private.money(new.amount, new.currency) || case when tg_op = 'INSERT' then ' · avant le ' || to_char(new.due_on, 'DD/MM/YYYY') else '' end,
    jsonb_build_object('page', 'school', 'school', new.school_id))
    from (select distinct coalesce(l.parent_id, e.user_id) as user_id, e.user_id as student_id from public.school_enrollments e
      left join public.school_parent_links l on l.school_id = e.school_id and l.student_id = e.user_id and l.status = 'accepted'
      where e.school_id = new.school_id and (new.class_id is null or e.class_id = new.class_id)) f
    where private.school_active(new.school_id);
  return null;
end $$;
create trigger notice_fee after insert or update of cancelled_at on public.school_fees for each row execute function private.notice_fee();

create function private.notice_fee_payment() returns trigger
language plpgsql security definer set search_path = '' as $$
declare f public.school_fees; reste numeric := private.fee_left(new.fee_id, new.student_id);
begin
  select * into f from public.school_fees where id = new.fee_id;
  perform private.notify(p.user_id, 'fees', case when new.cancelled_at is null then 'Paiement enregistré · ' else 'Paiement annulé par l’école · ' end || private.person(new.student_id, new.school_id),
    f.title || ' · ' || private.money(new.amount, f.currency) || case when reste > 0 then ' · reste ' || private.money(reste, f.currency) else ' · tout est payé' end,
    jsonb_build_object('page', 'school', 'school', new.school_id))
    from private.fee_people(new.fee_id) p where p.student_id = new.student_id;
  return null;
end $$;
create trigger notice_fee_payment after insert or update of cancelled_at on public.school_fee_payments for each row execute function private.notice_fee_payment();

-- 3. Rappels calculés : cours, devoirs, agenda, frais, abonnement ----------------------
create function private.reminders(v uuid) returns table (key text, kind text, title text, body text, at timestamptz, target jsonb)
language sql stable security definer set search_path = '' as $$
  with ecoles as (
    select m.school_id, m.role, s.timezone, s.name from public.school_memberships m join public.schools s on s.id = m.school_id
    where m.user_id = v and exists (select 1 from public.school_subscriptions b where b.school_id = m.school_id and b.status in ('active','trial') and b.valid_until > now())
  ), contenus as (
    select i.*, e.timezone, u.name as matiere from public.school_items i join ecoles e on e.school_id = i.school_id
      left join public.school_subjects u on u.id = i.subject_id
    where i.published and (i.starts_at between now() and now() + interval '8 days' or i.due_at between now() and now() + interval '9 days')
  ), tout as (
    select 'cours:' || c.id || ':' || extract(epoch from c.starts_at)::bigint as key, 'courses' as kind, 'Cours dans 15 minutes' as title,
      concat_ws(' · ', c.matiere, c.title, to_char(c.starts_at at time zone c.timezone, 'HH24"h"MI')) as body, c.starts_at - interval '15 minutes' as at,
      jsonb_build_object('page', 'school', 'school', c.school_id, 'item', c.id) as target
    from contenus c where c.starts_at is not null and c.kind in ('timetable','lesson') and (
      exists (select 1 from public.school_enrollments e where e.school_id = c.school_id and e.class_id = c.class_id and e.user_id = v)
      or exists (select 1 from public.school_teacher_assignments t where t.school_id = c.school_id and t.class_id = c.class_id and t.subject_id = c.subject_id and t.user_id = v))
    union all
    select 'devoir:' || c.id || ':' || d.h || ':' || e.user_id || ':' || extract(epoch from c.due_at)::bigint, 'homework',
      case d.h when 24 then 'Devoir à rendre demain' else 'Devoir à rendre dans 2 heures' end || case when e.user_id = v then '' else ' · ' || private.person(e.user_id, c.school_id) end,
      concat_ws(' · ', c.matiere, c.title, to_char(c.due_at at time zone c.timezone, 'DD/MM à HH24"h"MI')), c.due_at - make_interval(hours => d.h),
      jsonb_build_object('page', 'school', 'school', c.school_id, 'item', c.id)
    from contenus c join public.school_enrollments e on e.school_id = c.school_id and e.class_id = c.class_id cross join (values (24), (2)) d(h)
    where c.kind = 'assignment' and c.due_at is not null
      and (e.user_id = v or (d.h = 24 and exists (select 1 from public.school_parent_links l where l.school_id = c.school_id and l.student_id = e.user_id and l.parent_id = v and l.status = 'accepted')))
      and not exists (select 1 from public.school_submissions b where b.item_id = c.id and b.student_id = e.user_id)
    union all
    select 'agenda:' || a.id || ':' || extract(epoch from a.starts_at)::bigint, 'agenda', 'Dans 30 minutes', a.title, a.starts_at - interval '30 minutes', '{"page":"agenda"}'
    from public.school_events a where (a.is_shared or a.user_id = v) and a.starts_at between now() and now() + interval '8 days'
    union all
    select 'exercice:' || x.id || ':' || extract(epoch from x.due_at)::bigint, 'homework', 'Exercice à rendre demain', x.title, x.due_at - interval '24 hours', '{"page":"library"}'
    from public.learning_exercises x where x.published and x.due_at between now() and now() + interval '9 days'
      and x.created_by is distinct from v and not exists (select 1 from public.learning_exercise_submissions b where b.exercise_id = x.id and b.user_id = v)
    union all
    select 'frais:' || f.id || ':' || p.student_id || ':' || j.n || ':' || f.due_on, 'fees',
      case j.n when -3 then 'Frais à payer dans 3 jours · ' when 0 then 'Frais à payer aujourd’hui · ' else 'Frais en retard · ' end || private.person(p.student_id, f.school_id),
      f.title || ' · reste ' || private.money(private.fee_left(f.id, p.student_id), f.currency), (f.due_on + j.n + time '08:00') at time zone e.timezone,
      jsonb_build_object('page', 'school', 'school', f.school_id)
    from public.school_fees f join ecoles e on e.school_id = f.school_id cross join lateral private.fee_people(f.id) p cross join (values (-3), (0), (1)) j(n)
    where p.user_id = v and f.cancelled_at is null and f.due_on between current_date - 2 and current_date + 12 and private.fee_left(f.id, p.student_id) > 0
    union all
    select 'abonnement:' || b.school_id || ':' || j.n || ':' || extract(epoch from b.valid_until)::bigint, 'school', 'L’accès de l’école se termine dans ' || j.n || ' jour' || case j.n when 1 then '' else 's' end,
      e.name, b.valid_until - make_interval(days => j.n), jsonb_build_object('page', 'school', 'school', b.school_id)
    from ecoles e join public.school_subscriptions b on b.school_id = e.school_id cross join (values (7), (1)) j(n) where e.role = 'admin'
  )
  select t.key, t.kind, t.title, t.body, t.at, t.target from tout t where t.at > now() and t.at < now() + interval '8 days' order by t.at limit 60
$$;

-- 4. Messages non lus, regroupés par discussion ------------------------------------------
create function private.unread_chats(v uuid, p_since timestamptz, p_off text[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.last_at), '[]'::jsonb) from (
    select 'chat:' || c.id as key, c.kind = 'group' as "group", c.id as conversation, null::uuid as school,
      case when c.kind = 'group' then coalesce(c.title, 'Groupe') else private.person(d.sender_id) end as title,
      case when 'preview' = any (p_off) then 'Nouveau message' when c.kind = 'group' then private.person(d.sender_id) || ' : ' || left(d.body, 160) else left(d.body, 160) end as body,
      d.sender_id as sender, n.nombre as count, d.created_at as last_at
    from public.conversation_members m join public.conversations c on c.id = m.conversation_id
      left join public.conversation_reads r on r.conversation_id = c.id and r.user_id = v
      cross join lateral (select g.sender_id, g.body, g.created_at from public.messages g where g.conversation_id = c.id and g.sender_id <> v
        and g.created_at > greatest(p_since, r.last_read_at, m.joined_at) and g.deleted_at is null and not private.blocked_between(v, g.sender_id)
        order by g.created_at desc limit 1) d
      cross join lateral (select count(*) as nombre from public.messages g where g.conversation_id = c.id and g.sender_id <> v
        and g.created_at > greatest(now() - interval '7 days', r.last_read_at, m.joined_at) and g.deleted_at is null and not private.blocked_between(v, g.sender_id)) n
    where m.user_id = v and not (case when c.kind = 'group' then 'groups' else 'messages' end = any (p_off))
      and not exists (select 1 from private.muted_conversations q where q.user_id = v and q.conversation_id = c.id)
    union all
    select 'class:' || k.id, true, k.id, k.school_id, k.name,
      case when 'preview' = any (p_off) then 'Nouveau message' else private.person(d.sender_id, k.school_id) || ' : ' || left(d.body, 160) end, d.sender_id, n.nombre, d.created_at
    from public.school_classes k
      cross join lateral (select g.sender_id, g.body, g.created_at from public.school_messages g where g.school_id = k.school_id and g.class_id = k.id and g.sender_id <> v and g.created_at > p_since
        order by g.created_at desc limit 1) d
      cross join lateral (select count(*) as nombre from public.school_messages g where g.school_id = k.school_id and g.class_id = k.id and g.sender_id <> v and g.created_at > p_since) n
    where not ('groups' = any (p_off)) and private.school_active(k.school_id)
      and (exists (select 1 from public.school_enrollments e where e.school_id = k.school_id and e.class_id = k.id and e.user_id = v)
        or exists (select 1 from public.school_teacher_assignments t where t.school_id = k.school_id and t.class_id = k.id and t.user_id = v))
    order by last_at desc limit 40) x
$$;

-- 5. Appareil -----------------------------------------------------------------------------
create function public.colombe_register_device(p_token text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); s uuid := (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'session_id')::uuid; h text;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists (select 1 from auth.sessions where id = s and user_id = v) then
    raise exception 'device_invalid' using errcode = '22023';
  end if;
  if exists (select 1 from auth.mfa_factors where user_id = v and status::text = 'verified') and not private.admin_aal2() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  h := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  delete from private.notice_devices d where (d.session_id = s and d.token_hash <> h) or (d.token_hash = h and d.user_id <> v)
    or (d.user_id = v and not exists (select 1 from auth.sessions a where a.id = d.session_id));
  insert into private.notice_devices (token_hash, user_id, session_id) values (h, v, s)
    on conflict (token_hash) do update set session_id = excluded.session_id;
end $$;

-- Appelée par l'appareil, même application fermée. Sans jeton valide et session ouverte, elle ne répond rien d'utile.
create function public.colombe_device_sync(p_token text, p_seen timestamptz default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d private.notice_devices; coupe text[]; depuis timestamptz;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return '{"stop": true}'; end if;
  select * into d from private.notice_devices where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') for update;
  if not found or not exists (select 1 from auth.sessions where id = d.session_id and user_id = d.user_id) or not private.account_active(d.user_id) then
    return '{"stop": true}';
  end if;
  depuis := greatest(d.seen_at, case when p_seen is not null then least(p_seen, now()) end, now() - interval '7 days');
  update private.notice_devices set seen_at = depuis where token_hash = d.token_hash;
  delete from public.notices where user_id = d.user_id and created_at < now() - interval '60 days';
  coupe := coalesce((select off from private.notice_prefs where user_id = d.user_id), '{}');
  return jsonb_build_object('now', now() - interval '5 seconds', 'user', d.user_id,
    'unread', (select count(*) from public.notices where user_id = d.user_id and read_at is null),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'title', n.title, 'body', n.body, 'target', n.target) order by n.id)
      from (select * from public.notices where user_id = d.user_id and created_at > depuis and read_at is null and not (kind = any (coupe)) order by id desc limit 30) n), '[]'::jsonb),
    'chats', private.unread_chats(d.user_id, depuis, coupe),
    'reminders', coalesce((select jsonb_agg(to_jsonb(r) order by r.at) from private.reminders(d.user_id) r where not (r.kind = any (coupe))), '[]'::jsonb));
end $$;

create function public.colombe_forget_device(p_token text) returns void
language sql security definer set search_path = '' as $$
  delete from private.notice_devices where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
$$;
create function public.colombe_read_notices(p_ids bigint[] default null) returns void
language sql security definer set search_path = '' as $$
  update public.notices set read_at = now() where user_id = (select auth.uid()) and read_at is null and (p_ids is null or id = any (p_ids))
$$;
create function public.colombe_notice_prefs() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('off', coalesce((select to_jsonb(off) from private.notice_prefs where user_id = (select auth.uid())), '[]'::jsonb),
    'muted', coalesce((select jsonb_agg(conversation_id) from private.muted_conversations where user_id = (select auth.uid())), '[]'::jsonb))
$$;
create function public.colombe_set_notice_prefs(p_off text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  insert into private.notice_prefs (user_id, off) values (v, array(select distinct unnest(coalesce(p_off, '{}'))))
    on conflict (user_id) do update set off = excluded.off;
end $$;
create function public.colombe_mute_conversation(p_conversation uuid, p_mute boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_mute then
    if not private.is_conversation_member(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
    insert into private.muted_conversations values (v, p_conversation) on conflict do nothing;
  else
    delete from private.muted_conversations where user_id = v and conversation_id = p_conversation;
  end if;
end $$;

-- Un compte effacé ne garde ni notification ni appareil.
create function private.forget_notices() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.notices where user_id = new.user_id;
  delete from private.notice_prefs where user_id = new.user_id;
  delete from private.muted_conversations where user_id = new.user_id;
  delete from private.notice_devices where user_id = new.user_id;
  return new;
end $$;
create trigger forget_notices after update of state on private.account_state
  for each row when (new.state = 'deleted') execute function private.forget_notices();

-- 6. Droits --------------------------------------------------------------------------------
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_create_fee','colombe_record_fee_payment','colombe_cancel_fee_payment','colombe_cancel_fee','colombe_register_device',
        'colombe_device_sync','colombe_forget_device','colombe_read_notices','colombe_notice_prefs','colombe_set_notice_prefs','colombe_mute_conversation') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace
      and (p.proname like 'notice\_%' or p.proname in ('fee_left','fee_people','notify','person','local_moment','school_admins','money','reminders','unread_chats','forget_notices')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
-- Seules exceptions ouvertes sans connexion : elles exigent le jeton secret de l'appareil.
grant execute on function public.colombe_device_sync(text, timestamptz), public.colombe_forget_device(text) to anon;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.notices;
  end if;
end $$;
