// Vérifie la migration 0.2.0 sur une base locale : compte, messages, groupes, suppression.
import { PGlite } from '@electric-sql/pglite';
import { vector } from '@electric-sql/pglite-pgvector';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const db = new PGlite({ extensions: { vector } });
const q = async (s, p) => (await db.query(s, p)).rows;
await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create schema auth; create schema private; create schema storage;
  create table auth.users(id uuid primary key, email text);
  create table auth.sessions(id uuid primary key, user_id uuid references auth.users on delete cascade, created_at timestamptz default now(), updated_at timestamptz, refreshed_at timestamp, user_agent text);
  create table auth.mfa_factors(id uuid primary key default gen_random_uuid(), user_id uuid, status text);
  create function auth.uid() returns uuid language sql stable as 'select nullif(current_setting(''request.jwt.claim.sub'', true), '''')::uuid';
  create table public.profiles(id uuid primary key references auth.users on delete cascade, display_name text not null default 'Utilisateur', created_at timestamptz default now(),
    app_role text not null default 'member', avatar_url text, status_text text, presence_status text not null default 'available', avatar_design smallint);
  create table public.conversations(id uuid primary key default gen_random_uuid(), kind text not null, title text, created_by uuid references auth.users on delete set null, created_at timestamptz not null default now());
  create table public.conversation_members(conversation_id uuid references public.conversations on delete cascade, user_id uuid references auth.users on delete cascade, joined_at timestamptz not null default now(), primary key(conversation_id,user_id));
  create table public.messages(id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.conversations on delete cascade, sender_id uuid not null references auth.users on delete cascade,
    body text not null check(char_length(body) between 1 and 5000), client_message_id uuid, created_at timestamptz not null default now());
  create unique index on public.messages(sender_id,client_message_id) where client_message_id is not null;
  create table public.conversation_reads(conversation_id uuid, user_id uuid, last_read_at timestamptz not null default now(), primary key(conversation_id,user_id));
  create table public.conversation_attachments(id uuid primary key default gen_random_uuid(), conversation_id uuid, uploader_id uuid, object_path text unique, file_name text, content_type text, size_bytes bigint, created_at timestamptz default now());
  create table public.learning_resources(object_path text, published boolean); grant select on public.learning_resources to authenticated;
  create table public.colombe_ai_usage(user_id uuid); create table public.learning_exercises(id uuid primary key, created_by uuid); create table public.learning_exercise_submissions(user_id uuid, exercise_id uuid);
  create table public.group_call_sessions(conversation_id uuid, call_id text, host_user_id uuid); create table public.group_call_participants(conversation_id uuid, call_id text, user_id uuid, status text);
  grant select,insert on public.group_call_sessions, public.group_call_participants, public.conversation_attachments to authenticated;
  create function private.can_invite_to_conversation(p_conversation_id uuid, p_target_user_id uuid) returns boolean language sql as 'select true'; create table public.school_events(user_id uuid);
  create function private.is_conversation_member(p uuid) returns boolean language sql stable security definer set search_path='' as
    'select exists(select 1 from public.conversation_members where conversation_id=p and user_id=auth.uid())';
  alter table public.conversation_attachments enable row level security; create policy a on public.conversation_attachments for select to authenticated using(private.is_conversation_member(conversation_id)); create policy b on public.conversation_attachments for insert to authenticated with check(uploader_id=auth.uid());
  alter table public.conversations enable row level security; alter table public.conversation_members enable row level security;
  alter table public.messages enable row level security; alter table public.conversation_reads enable row level security; alter table public.profiles enable row level security;
  create policy a on public.conversations for select to authenticated using(private.is_conversation_member(id));
  create policy "members see conversation membership" on public.conversation_members for select to authenticated using(private.is_conversation_member(conversation_id));
  create policy "creators add direct conversation members" on public.conversation_members for insert to authenticated with check(exists(select 1 from public.conversations c where c.id=conversation_id and c.kind='direct' and c.created_by=auth.uid()));
  create policy "users create direct conversations" on public.conversations for insert to authenticated with check(kind='direct' and created_by=auth.uid());
  create policy a on public.messages for select to authenticated using(private.is_conversation_member(conversation_id));
  create policy b on public.messages for insert to authenticated with check(sender_id=auth.uid() and private.is_conversation_member(conversation_id));
  create policy a on public.conversation_reads for select to authenticated using(user_id=auth.uid() and private.is_conversation_member(conversation_id));
  create policy "profiles visible to signed-in users" on public.profiles for select to authenticated using(true);
  create policy u on public.profiles for update to authenticated using(id=auth.uid());
  grant usage on schema public, private, auth, storage to anon, authenticated, service_role;
  grant select,insert,update,delete on public.messages, public.conversations, public.conversation_members, public.conversation_reads to authenticated;
  grant select, update(display_name,avatar_url,status_text,presence_status,avatar_design) on public.profiles to authenticated;
  create table storage.buckets(id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects(name text, bucket_id text, metadata jsonb); alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as 'select (string_to_array(name, ''/''))[1:array_length(string_to_array(name, ''/''),1)-1]';
  create policy "members read private COLOMBE files" on storage.objects for select to authenticated using(true); grant select on storage.objects to authenticated;
  create policy "members upload their own profile photo" on storage.objects for insert to authenticated with check (true);
  create policy "members delete their own profile photo" on storage.objects for delete to authenticated using (true);
  create or replace function public.create_direct_conversation(other_user_id uuid) returns uuid language sql as 'select null::uuid';
`);
for (const f of ['20261220_school_platform', '20261220_message_safety', '20261224_compte_messages_groupes'])
  await db.exec(await readFile(new URL(`../../backend/migrations/${f}.sql`, import.meta.url), 'utf8'));
const id = n => `00000000-0000-0000-0000-0000000000${String(n).padStart(2, '0')}`;
const [root, ali, bea, cyr, dan] = [1, 2, 3, 4, 5].map(id);
for (const [u, n] of [[root, 'Root'], [ali, 'Ali'], [bea, 'Béa'], [cyr, 'Cyr'], [dan, 'Dan']]) {
  await q('insert into auth.users values ($1,$2)', [u, n + '@ex.com']); await q('insert into public.profiles(id,display_name) values ($1,$2)', [u, n]);
}
await q('insert into private.colombe_platform_admins(user_id) values ($1)', [root]);
const as = async (u, { aal = 'aal1', ago = null, sid = null } = {}) => {
  await db.exec('reset role');
  await q("select set_config('request.jwt.claim.sub',$1,false)", [u ?? '']);
  await q("select set_config('request.jwt.claims',$1,false)", [JSON.stringify({ aal, session_id: sid, amr: ago === null ? [] : [{ method: 'password', timestamp: Math.floor(Date.now() / 1000) - ago }] })]);
  await db.exec(u ? 'set role authenticated' : 'set role anon');
};
const admin = async (s, p) => { await db.exec('reset role'); return q(s, p); };
const non = (s, p, motif) => assert.rejects(() => db.query(s, p), motif);
let k = 100; const cid = () => id(0).slice(0, -6) + String(++k).padStart(6, '0');
const send = async (c, t, r = null) => (await q('select public.colombe_send_message($1,$2,$3,$4) id', [c, cid(), t, r]))[0].id;

// visiteurs : tout est fermé
await as(null);
for (const s of ['colombe_my_account()', 'colombe_ping()', 'colombe_dashboard()', 'colombe_accounts_to_purge()', 'colombe_export_my_data()']) await non('select public.' + s, [], /permission denied/);

// discussion privée : une seule par paire
await as(ali); const ab = (await q('select public.create_direct_conversation($1) c', [bea]))[0].c;
await as(bea); assert.equal((await q('select public.create_direct_conversation($1) c', [ali]))[0].c, ab);
await non('select public.create_direct_conversation($1)', [bea], /invalide/);

// messages
await as(ali); const c1 = cid();
const m1 = (await q('select public.colombe_send_message($1,$2,$3) id', [ab, c1, 'Bonjour']))[0].id;
assert.equal((await q('select public.colombe_send_message($1,$2,$3) id', [ab, c1, 'Bonjour']))[0].id, m1);
await q('select public.colombe_edit_message($1,$2)', [m1, ' Bonsoir ']);
let r = (await q('select * from public.messages where id=$1', [m1]))[0]; assert.equal(r.body, 'Bonsoir'); assert.ok(r.edited_at);
await non('select public.colombe_edit_message($1,$2)', [m1, '   '], /Invalid/);
await as(bea); await non('select public.colombe_edit_message($1,$2)', [m1, 'pirate'], /edit_not_allowed/); await non('select public.colombe_delete_message($1)', [m1], /delete_not_allowed/);
const m2 = await send(ab, 'Oui', m1); assert.equal((await q('select reply_to from public.messages where id=$1', [m2]))[0].reply_to, m1);
await q('select public.colombe_react($1,$2)', [m1, '👍']); await q('select public.colombe_react($1,$2)', [m1, '❤️']);
assert.deepEqual((await q('select emoji from public.message_reactions')).map(x => x.emoji), ['❤️']);
await non('select public.colombe_react($1,$2)', [m1, '<b>'], /check/); await non("insert into public.message_reactions values ($1,$2,$3,'👍')", [m1, bea, ab], /permission denied/);
assert.equal((await db.query('update public.messages set body=$1', ['x'])).affectedRows ?? 0, 0);
await q("insert into public.messages(conversation_id,sender_id,body,edited_at,deleted_at) values ($1,$2,'direct',now(),now())", [ab, bea]);
assert.equal((await q("select count(*)::int n from public.messages where body='direct' and edited_at is null and deleted_at is null"))[0].n, 1);
await as(cyr); await non('select public.colombe_react($1,$2)', [m1, '👍'], /not_allowed/); assert.equal((await q('select * from public.message_reactions')).length, 0); await non('select public.colombe_send_message($1,$2,$3)', [ab, cid(), 'x'], /authorized/);
await admin("update public.messages set created_at=now()-interval '16 minutes' where id=$1", [m1]);
await as(ali); await non('select public.colombe_edit_message($1,$2)', [m1, 'tard'], /edit_not_allowed/);
await q('select public.colombe_delete_message($1)', [m1]); r = (await q('select * from public.messages where id=$1', [m1]))[0]; assert.equal(r.body, 'Message supprimé'); assert.equal((await q('select * from public.message_reactions')).length, 0);
await non('select public.colombe_edit_message($1,$2)', [m1, 'retour'], /edit_not_allowed/);
// réponse vers une autre conversation : ignorée
const ac = (await q('select public.create_direct_conversation($1) c', [cyr]))[0].c; const m3 = await send(ac, 'secret', m2);
assert.equal((await q('select reply_to from public.messages where id=$1', [m3]))[0].reply_to, null);

// accusés de lecture réciproques
await admin('insert into public.conversation_reads values ($1,$2,now())', [ab, bea]);
await as(ali); assert.equal((await q('select * from public.conversation_reads')).length, 1);
await q('select public.colombe_set_privacy(null,false)'); assert.equal((await q('select * from public.conversation_reads')).length, 0);
await q('select public.colombe_set_privacy(null,true)'); await as(cyr); assert.equal((await q('select * from public.conversation_reads')).length, 0);

// nom d'utilisateur
await as(ali); assert.equal((await q("select public.colombe_set_username(' Ali.K2026 ') u"))[0].u, 'ali.k2026');
await as(bea); await non("select public.colombe_set_username('ALI.k2026')", [], /username_taken/); await non("select public.colombe_set_username('admin')", [], /username_taken/); for (const x of ['abc', 'a..bcd', '.abcde', 'é accent']) await non('select public.colombe_set_username($1)', [x], /username_invalid/);
await non("update public.profiles set username='direct.x' where id=$1", [bea], /permission denied/);

// présence
await q('select public.colombe_ping()'); await as(ali); assert.equal((await q('select public.colombe_presence($1) p', [bea]))[0].p.online, true);
await as(dan); assert.deepEqual((await q('select public.colombe_presence($1) p', [bea]))[0].p, { visible: false });
await as(bea); await q('select public.colombe_set_privacy(false,null)'); await as(ali); assert.equal((await q('select public.colombe_presence($1) p', [bea]))[0].p.visible, false);

// appareils
await admin("insert into auth.sessions(id,user_id,user_agent) values ($1,$2,'A'),($3,$2,'B'),($4,$5,'C')", [id(71), ali, id(72), id(73), bea]);
await as(ali, { sid: id(71) }); let s = (await q('select public.colombe_my_sessions() s'))[0].s; assert.equal(s.length, 2); assert.equal(s[0].current, true);
await q('select public.colombe_revoke_session($1)', [id(73)]); await q('select public.colombe_revoke_session($1)', [id(72)]); assert.equal((await admin('select * from auth.sessions')).length, 2);

// groupes
await as(ali); const g = (await q('select public.colombe_create_group($1,$2) g', ['  Classe   6e A ', [bea, cyr, dan]]))[0].g;
assert.equal((await q('select title from public.conversations where id=$1', [g]))[0].title, 'Classe 6e A');
assert.equal((await q('select * from public.conversation_members where conversation_id=$1', [g])).length, 3); // Dan : jamais parlé, non ajouté
await non('select public.colombe_create_group($1,$2)', ['Seul', [dan]], /needs_members/); await non('select public.colombe_create_group($1,$2)', ['Groupe COLOMBE', [bea]], /title_invalid/);
await as(bea); await non('select public.colombe_group_rename($1,$2)', [g, 'Pirate'], /Forbidden/); await non('select public.colombe_group_remove($1,$2)', [g, cyr], /Forbidden/); await non('select public.colombe_group_add($1,$2)', [g, [dan]], /Forbidden/);
assert.equal((await db.query("update public.conversation_members set role='admin'")).affectedRows ?? 0, 0);
await non("insert into public.conversation_members values ($1,$2)", [g, dan], /row-level security/);
await as(ali); await q('select public.colombe_group_remove($1,$2)', [g, ali]); await as(bea);
assert.equal((await q("select count(*)::int n from public.conversation_members where conversation_id=$1 and role='admin'", [g]))[0].n, 1);

// pause : plus rien n'entre ni ne sort
await as(cyr); await q('select public.colombe_pause_account(true)'); await non('select public.colombe_send_message($1,$2,$3)', [ac, cid(), 'x'], /account_not_active/);
await as(ali); await non('select public.colombe_send_message($1,$2,$3)', [ac, cid(), 'x'], /recipient_unavailable/);
await as(cyr); await q('select public.colombe_pause_account(false)'); await send(ac, 'revenu');

// suppression : preuve d'identité récente, délai, annulation
await as(ali); await non('select public.colombe_request_deletion()', [], /reauthentication_needed/); await as(ali, { ago: 3600 }); await non('select public.colombe_request_deletion()', [], /reauthentication_needed/);
await as(ali, { ago: 30 }); const fin = (await q("select public.colombe_request_deletion('Test') f"))[0].f; assert.ok(Math.abs(fin - Date.now() - 30 * 864e5) < 60000);
assert.equal((await q('select public.colombe_my_account() a'))[0].a.state, 'deleting'); await non('select public.colombe_pause_account(false)', [], /not_active/);
await q('select public.colombe_cancel_deletion()'); assert.equal((await q('select public.colombe_my_account() a'))[0].a.state, 'active'); await non('select public.colombe_cancel_deletion()', [], /nothing/);
await admin("insert into auth.mfa_factors(user_id,status) values ($1,'verified')", [ali]); await as(ali, { ago: 30 }); await non('select public.colombe_request_deletion()', [], /reauthentication/); await as(ali, { ago: 30, aal: 'aal2' }); await q('select public.colombe_request_deletion()');
await as(root, { ago: 5, aal: 'aal2' }); await non('select public.colombe_request_deletion()', [], /platform_admin/);
const school = (await q("select public.colombe_create_school('CD','RDC','École A','','UTC',$1) id", [dan]))[0].id;
await as(dan, { ago: 5, aal: 'aal2' }); await non('select public.colombe_request_deletion()', [], /last_school_admin/);
await admin("insert into public.school_memberships(school_id,user_id,role) values ($1,$2,'student')", [school, ali]);

// effacement final
await as(ali); await non('select public.colombe_purge_account($1)', [ali], /permission denied/);
await admin("insert into public.conversation_attachments(conversation_id,uploader_id,object_path) values ($1,$2,'x/y.pdf')", [ab, ali]);
await db.exec('set role service_role'); await non('select public.colombe_purge_account($1)', [ali], /not_due/);
await admin("update private.account_state set delete_after=now()-interval '1 second' where user_id=$1", [ali]); await db.exec('set role service_role');
assert.deepEqual((await q('select public.colombe_accounts_to_purge() u')).map(x => x.u), [ali]); assert.deepEqual((await q('select public.colombe_purge_account($1) f', [ali]))[0].f, ['x/y.pdf']);
r = (await admin('select * from public.profiles where id=$1', [ali]))[0]; assert.equal(r.display_name, 'Compte supprimé'); assert.equal(r.username, null);
assert.equal((await q('select registry_name n from public.school_memberships where user_id=$1', [ali]))[0].n, 'Ali');
await as(ali); await non('select public.colombe_cancel_deletion()', [], /nothing/); await non('select public.colombe_send_message($1,$2,$3)', [ab, cid(), 'fantôme'], /account_not_active/);

// export et tableau de bord
await as(bea); const e = (await q('select public.colombe_export_my_data() e'))[0].e; assert.equal(e.email, 'Béa@ex.com'); assert.ok(e.mes_messages.length >= 2); assert.ok(!JSON.stringify(e).includes('secret'));
await non('select public.colombe_dashboard()', [], /Forbidden/); await q("select public.colombe_set_country('CD')"); await non("select public.colombe_set_country('ZZ')", [], /unknown/);
await as(root, { aal: 'aal2' }); const d = (await q('select public.colombe_dashboard() d'))[0].d; assert.equal(d.accounts, 4); assert.equal(d.online, 1); assert.deepEqual(d.countries, [{ name: 'RDC', accounts: 1, online: 1 }]);
await as(root); await non('select public.colombe_dashboard()', [], /Forbidden/);
console.log('Compte, messages, groupes, suppression et tableau de bord : tout est conforme');

// ===== Protection des élèves =====
await db.exec('reset role');
await db.exec(await readFile(new URL('../../backend/migrations/20261224_protection_contacts.sql', import.meta.url), 'utf8'));
const [ela, fox, gus, hal, ivy] = [11, 12, 13, 14, 15].map(id);
for (const [u, n, un] of [[ela, 'Ela Élève', 'ela.eleve'], [fox, 'Fox', 'fox.inconnu'], [gus, 'Gus', 'gus.ecole'], [hal, 'Hal', 'hal.autre'], [ivy, 'Ivy', null]]) {
  await q('insert into auth.users values ($1,$2)', [u, n + '@ex.com']); await q('insert into public.profiles(id,display_name,username) values ($1,$2,$3)', [u, n, un]);
}
await q("insert into public.school_memberships(school_id,user_id,role) values ($1,$2,'student'),($1,$3,'teacher')", [school, ela, gus]);
const off = (await q("insert into public.conversations(kind,title) values ('group','Groupe COLOMBE') returning id"))[0].id;
for (const u of [root, ela, fox, gus, hal]) await q('insert into public.conversation_members values ($1,$2)', [off, u]);
const names = async () => (await q('select display_name n from public.profiles')).map(x => x.n).sort();
const find = async t => (await q('select public.colombe_find_people($1) p', [t]))[0].p;

// un inconnu ne voit personne, même dans le groupe commun
await as(fox); assert.deepEqual(await names(), ['Fox']);
assert.equal((await q('select * from public.conversation_members where conversation_id=$1', [off])).length, 1);
assert.deepEqual(await find(''), []); assert.deepEqual(await find('Ela'), []); assert.deepEqual(await find('ela.el'), []);
assert.deepEqual((await find('@Ela.Eleve')).map(x => [x.display_name, x.relation]), [['Ela Élève', 'stranger']]);
// il ne peut ni écrire, ni contourner l'application, ni publier ou appeler dans le groupe commun
await non('select public.create_direct_conversation($1)', [ela], /request_needed/);
await non("insert into public.conversations(kind,created_by) values ('direct',$1)", [fox], /row-level security/);
await non('select public.colombe_send_message($1,$2,$3)', [off, cid(), 'coucou'], /announcements_only/);
await non("insert into public.messages(conversation_id,sender_id,body) values ($1,$2,'x')", [off, fox], /announcements_only/);
await non("insert into public.group_call_sessions values ($1,'abcdef12',$2)", [off, fox], /announcements_only/);
await non("insert into public.conversation_attachments(conversation_id,uploader_id,object_path) values ($1,$2,'x')", [off, fox], /announcements_only/);
await non('select public.colombe_create_group($1,$2)', ['Piège', [ela]], /needs_members/);
assert.equal((await q('select public.colombe_presence($1) p', [ela]))[0].p.visible, false);
assert.equal((await q('select public.colombe_can_post($1) c', [off]))[0].c, false);
await non('select * from private.contact_requests', [], /permission denied/);
// la demande : pas de lien, pas de numéro, pas de doublon
const ask = async (u, t) => (await q('select public.colombe_request_contact($1,$2) r', [u, t]))[0].r;
for (const t of ['va sur https://x.y', 'ecris a moi@x', 'www.site', 'appelle 0812 345 678', 'app.com vite']) await non('select public.colombe_request_contact($1,$2)', [ela, t], /no_links/);
await non('select public.colombe_request_contact($1,$2)', [ela, '  '], /message_invalid/);
assert.equal(await ask(ela, 'Bonjour, je suis Fox'), 'sent'); assert.equal(await ask(ela, 'Encore moi'), 'sent');
await as(ela); let inbox = (await q('select public.colombe_contact_requests() r'))[0].r; assert.equal(inbox.length, 1); assert.equal(inbox[0].message, 'Bonjour, je suis Fox'); assert.ok(!('requester_id' in inbox[0]));
assert.ok(!(await names()).includes('Fox'));
await as(hal); await non("select public.colombe_answer_request($1,'accept')", [inbox[0].id], /request_closed/);
await as(fox); await non("select public.colombe_answer_request($1,'accept')", [inbox[0].id], /request_closed/);
// refus discret, sans nouvelle demande pendant 30 jours
await as(ela); await q("select public.colombe_answer_request($1,'decline')", [inbox[0].id]);
await as(fox); assert.equal(await ask(ela, 'Allez'), 'sent'); await as(ela); assert.equal((await q('select public.colombe_contact_requests() r'))[0].r.length, 0);
// acceptation : la discussion s'ouvre avec le premier message
await as(hal); assert.equal(await ask(ela, 'Salut, c’est Hal'), 'sent'); await as(ela); inbox = (await q('select public.colombe_contact_requests() r'))[0].r;
const eh = (await q("select public.colombe_answer_request($1,'accept') c", [inbox[0].id]))[0].c; assert.equal((await q('select body from public.messages where conversation_id=$1', [eh]))[0].body, 'Salut, c’est Hal');
await send(eh, 'Bienvenue'); await as(hal); assert.equal(await ask(ela, 'x'), 'direct'); assert.ok((await names()).includes('Ela Élève')); assert.equal((await q('select public.create_direct_conversation($1) c', [ela]))[0].c, eh);
// signalement : bloqué, transmis à la direction, et plus aucun appel
await admin("update private.contact_requests set created_at=now()-interval '31 days'"); await as(fox); await ask(ela, 'Me revoilà');
await as(ela); inbox = (await q('select public.colombe_contact_requests() r'))[0].r; await q("select public.colombe_answer_request($1,'report')", [inbox[0].id]);
assert.equal((await admin('select * from public.message_reports where reported_user_id=$1', [fox])).length, 1);
await admin("update private.contact_requests set created_at=now()-interval '31 days'"); await as(fox); assert.equal(await ask(ela, 'Encore'), 'sent'); assert.deepEqual(await find('ela.eleve'), []);
await as(ela); assert.equal((await q('select public.colombe_contact_requests() r'))[0].r.length, 0);
await q('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [ela, hal]);
await admin('grant execute on function private.can_invite_to_conversation(uuid,uuid) to authenticated'); await as(hal); assert.equal((await q('select private.can_invite_to_conversation($1,$2) c', [eh, ela]))[0].c, false);
// même école : direct
await as(gus); assert.deepEqual((await find('')).map(x => x.relation), ['school', 'school']); await q('select public.create_direct_conversation($1)', [ela]); assert.equal(await ask(ela, 'x'), 'direct');
const g2 = (await q('select public.colombe_create_group($1,$2) g', ['Classe', [ela]]))[0].g; await q("insert into public.group_call_sessions values ($1,'abcdef12',$2)", [g2, gus]);
await non("insert into public.group_call_participants values ($1,'abcdef12',$2,'invited')", [g2, fox], /not_in_group/);
// deux demandes croisées s'ouvrent ; réglage « aucun inconnu » ; limite par jour
await as(hal); await ask(gus, 'Bonjour'); await as(gus); assert.equal(await ask(hal, 'Bonjour aussi'), 'accepted');
await as(gus); await q('select public.colombe_set_contact_requests(false)'); assert.equal((await q('select public.colombe_my_account() a'))[0].a.accept_requests, false);
await as(ivy); assert.deepEqual(await find('gus.ecole'), []); assert.equal(await ask(gus, 'Bonjour'), 'sent'); await as(gus); assert.equal((await q('select public.colombe_contact_requests() r'))[0].r.length, 0);
await admin("insert into private.contact_requests(requester_id,recipient_id,message,status) select $1,$2,'x','declined' from generate_series(1,10)", [ivy, cyr]);
await as(ivy); await non('select public.colombe_request_contact($1,$2)', [hal, 'Bonjour'], /too_many_requests/);
// la direction publie les annonces et voit les membres
await as(root); await send(off, 'Bonne rentrée'); assert.ok((await names()).length > 5); await as(ela); assert.equal((await q('select * from public.messages where conversation_id=$1', [off])).length, 1);
// l'inscription d'un nouveau compte ajoute encore au groupe d'annonces, et la suppression efface les demandes
await admin("insert into private.account_state(user_id,state) values ($1,'active') on conflict do nothing", [hal]); await admin("update private.account_state set state='deleted' where user_id=$1", [hal]);
assert.equal((await admin('select * from private.contact_requests where requester_id=$1 or recipient_id=$1', [hal])).length, 0);
await as(null); for (const f of ["colombe_find_people('x')", 'colombe_contact_requests()', 'colombe_can_post(null)']) await non('select public.' + f, [], /permission denied/);
console.log('Protection des élèves : toutes les portes sont fermées');

// ===== Photos et vocaux =====
await db.exec('reset role');
await q("insert into storage.buckets(id,allowed_mime_types) values ('colombe-files',array['image/jpeg','application/pdf']) on conflict do nothing");
await db.exec(await readFile(new URL('../../backend/migrations/20261224_photos_vocaux.sql', import.meta.url), 'utf8'));
const mimes = (await q("select allowed_mime_types t from storage.buckets where id='colombe-files'"))[0].t; assert.ok(mimes.includes('audio/mp4') && mimes.includes('application/pdf'));
await as(gus); const ge = (await q('select public.create_direct_conversation($1) c', [ela]))[0].c;
const put = (c, u, n, mime, size) => admin("insert into storage.objects values ($1,'colombe-files',$2)", [[c, u, n].join('/'), { mimetype: mime, size }]);
await put(ge, gus, 'p.jpg', 'image/jpeg', 300000); await put(ge, gus, 'v.m4a', 'audio/mp4', 90000); await put(ge, gus, 'x.pdf', 'application/pdf', 1000); await put(ge, gus, 'gros.jpg', 'image/jpeg', 6000000); await put(ge, ela, 'e.jpg', 'image/jpeg', 10);
const media = (c, i, n, kind, cap = '', ms = null, wave = null, u = gus) => q('select public.colombe_send_media($1,$2,$3,$4,$5,$6,$7,800,600,null) id', [c, i, [c, u, n].join('/'), kind, cap, ms, wave]).then(x => x[0].id);
await as(ela); assert.equal((await q("select * from storage.objects where name like '%p.jpg'")).length, 0); // pas encore partagée
await as(gus); const i1 = cid(); const ph = await media(ge, i1, 'p.jpg', 'photo', ' Au tableau '); assert.equal(await media(ge, i1, 'p.jpg', 'photo'), ph);
const vo = await media(ge, cid(), 'v.m4a', 'voice', '', 4200, [5, 250, -3, 40]);
r = (await q('select * from public.messages where id=$1', [ph]))[0]; assert.equal(r.body, 'Au tableau'); assert.equal(r.media.size, 300000); assert.equal(r.media.width, 800);
r = (await q('select * from public.messages where id=$1', [vo]))[0]; assert.equal(r.body, '🎤 Message vocal'); assert.deepEqual(r.media.wave, [5, 100, 0, 40]); assert.equal(r.media.duration_ms, 4200);
for (const [n, kind, ms, u, motif] of [['x.pdf', 'photo', null, gus, /not_allowed/], ['gros.jpg', 'photo', null, gus, /not_allowed/], ['v.m4a', 'photo', null, gus, /not_allowed/], ['p.jpg', 'voice', 3000, gus, /not_allowed/], ['rien.jpg', 'photo', null, gus, /not_found/], ['e.jpg', 'photo', null, ela, /not_found/]])
  await assert.rejects(media(ge, cid(), n, kind, '', ms, null, u), motif);
await put(ge, gus, 'long.m4a', 'audio/mp4', 10); await as(gus); await assert.rejects(media(ge, cid(), 'long.m4a', 'voice', '', 999999), /not_allowed/);
// personne ne peut inventer un média ni en envoyer hors de sa discussion ou dans les annonces
const faux = cid(); await q("insert into public.messages(conversation_id,sender_id,body,client_message_id,media) values ($1,$2,'faux',$3,'{\"kind\":\"photo\",\"path\":\"a/b/c\"}')", [ge, gus, faux]); assert.equal((await q('select media from public.messages where client_message_id=$1', [faux]))[0].media, null);
await as(fox); await assert.rejects(media(ge, cid(), 'p.jpg', 'photo'), /authorized/); assert.equal((await q("select * from storage.objects where name like '%p.jpg'")).length, 0);
await put(off, gus, 'a.jpg', 'image/jpeg', 10); await as(gus); await assert.rejects(media(off, cid(), 'a.jpg', 'photo'), /announcements_only/);
// l'autre personne voit la photo, puis plus rien après la suppression
await as(ela); assert.equal((await q("select * from storage.objects where name like '%p.jpg'")).length, 1);
await q('select public.colombe_report_message($1,$2)', [ph, 'Photo gênante']); assert.equal((await admin("select * from public.message_reports where reason like 'Photo gênante%'")).length, 1);
await as(gus); await non('select public.colombe_report_message($1)', [ph], /not_allowed/); await non('select public.colombe_edit_message($1,$2)', [ph, 'autre'], /edit_not_allowed/);
assert.equal((await q('select public.colombe_delete_message($1) p', [ph]))[0].p, [ge, gus, 'p.jpg'].join('/')); assert.equal((await q('select media from public.messages where id=$1', [ph]))[0].media, null);
await as(ela); assert.equal((await q("select * from storage.objects where name like '%p.jpg'")).length, 0); await as(fox); await non('select public.colombe_report_message($1)', [vo], /not_allowed/);
// le fichier passe dans les appareils, puis la copie du serveur s'efface
const clean = async () => (await q('select public.colombe_media_to_clean() p')).map(x => x.p); const vp = [ge, gus, 'v.m4a'].join('/');
await as(ela); await q('select public.colombe_media_received($1)', [vo]); await as(fox); await q('select public.colombe_media_received($1)', [vo]); assert.equal((await admin('select * from private.media_receipts')).length, 1);
await as(gus); assert.deepEqual(await clean(), []); await admin("update public.messages set created_at=now()-interval '49 hours' where id=$1", [vo]);
await as(ela); assert.deepEqual(await clean(), []); await as(gus); assert.deepEqual(await clean(), [vp]);
assert.equal((await q('select public.colombe_media_cleaned($1) n', [[vp]]))[0].n, 0); // le fichier existe encore : rien n'est annoncé
await admin('delete from storage.objects where name=$1', [vp]); await as(ela); assert.equal((await q('select public.colombe_media_cleaned($1) n', [[vp]]))[0].n, 0);
await as(gus); assert.equal((await q('select public.colombe_media_cleaned($1) n', [[vp]]))[0].n, 1); assert.deepEqual(await clean(), []); assert.equal((await q('select media from public.messages where id=$1', [vo]))[0].media.gone, true);
await put(ge, gus, 'w.jpg', 'image/jpeg', 100); await as(gus); const old = await media(ge, cid(), 'w.jpg', 'photo'); await admin("update public.messages set created_at=now()-interval '3 days' where id=$1", [old]); await as(gus); assert.deepEqual(await clean(), []);
await admin("update public.messages set created_at=now()-interval '31 days' where id=$1", [old]); await as(gus); assert.equal((await clean()).length, 1);
// texte simple : suppression inchangée ; limite de 100 Mo par jour ; compte effacé
await as(gus); const tx = await send(ge, 'texte'); assert.equal((await q('select public.colombe_delete_message($1) p', [tx]))[0].p, null);
await admin("insert into public.conversation_attachments(conversation_id,uploader_id,object_path,size_bytes) values ($1,$2,'plein',104857000)", [ge, gus]); await put(ge, gus, 'q.jpg', 'image/jpeg', 5000); await as(gus); await assert.rejects(media(ge, cid(), 'q.jpg', 'photo'), /daily_limit/);
await admin("insert into private.account_state(user_id,state) values ($1,'active') on conflict do nothing", [gus]); await admin("update private.account_state set state='deleted' where user_id=$1", [gus]); assert.equal((await admin('select * from public.messages where sender_id=$1 and media is not null', [gus])).length, 0);
await as(null); await non("select public.colombe_send_media(null,null,null,null)", [], /permission denied/);
console.log('Photos et vocaux : fichiers vérifiés, accès coupé après suppression');
// ===== Rôle parent =====
await db.exec('reset role');
for (const f of ['20261220_school_files', '20261224_role_parent']) await db.exec(await readFile(new URL(`../../backend/migrations/${f}.sql`, import.meta.url), 'utf8'));
await db.exec('grant select,insert,update,delete on storage.objects to authenticated');
const [dir, pro, pr2, kid, kd2, mum, dad, oth] = [31, 32, 33, 34, 35, 36, 37, 38].map(id);
for (const [u, n] of [[dir, 'Direction'], [pro, 'Prof A'], [pr2, 'Prof B'], [kid, 'Enfant A'], [kd2, 'Enfant B'], [mum, 'Maman'], [dad, 'Papa B'], [oth, 'Curieux']]) {
  await q('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await q('insert into public.profiles(id,display_name) values ($1,$2)', [u, n]);
}
const A2 = { aal: 'aal2' };
await as(root, A2); const sc = (await q("select public.colombe_create_school('CD','RDC','École P','','UTC',$1) id", [dir]))[0].id;
await admin("update public.school_subscriptions set status='active', valid_until=now()+interval '30 days' where school_id=$1", [sc]);
for (const [u, ro] of [[pro, 'teacher'], [pr2, 'teacher'], [kid, 'student'], [kd2, 'student']]) await q('insert into public.school_memberships(school_id,user_id,role) values ($1,$2,$3)', [sc, u, ro]);
const one = async (s, p) => Object.values((await q(s, p))[0])[0];
const yr = await one("insert into public.school_years(school_id,name,starts_on,ends_on) values ($1,'26','2026-09-01','2027-07-01') returning id", [sc]);
const tm = await one("insert into public.school_terms(school_id,year_id,name,starts_on,ends_on) values ($1,$2,'T1','2026-09-01','2027-06-30') returning id", [sc, yr]);
const cA = await one("insert into public.school_classes(school_id,year_id,name) values ($1,$2,'6A') returning id", [sc, yr]), cB = await one("insert into public.school_classes(school_id,year_id,name) values ($1,$2,'6B') returning id", [sc, yr]);
const mt = await one("insert into public.school_subjects(school_id,name) values ($1,'Maths') returning id", [sc]);
await q('insert into public.school_enrollments values ($1,$2,$3),($1,$4,$5)', [sc, cA, kid, cB, kd2]);
await q('insert into public.school_teacher_assignments values ($1,$2,$3,$4),($1,$5,$3,$6)', [sc, cA, mt, pro, cB, pr2]);
const askChild = (n, rel = 'mother') => q("select public.colombe_request_child($1,$2,'6A',$3) id", [sc, n, rel]).then(x => x[0].id);
// demande : elle ne donne aucun accès
await as(mum); const l1 = await askChild('Enfant A'); await assert.rejects(askChild('enfant a'), /exists/); await assert.rejects(askChild('X'), /invalid/); await assert.rejects(askChild('Autre', 'voisin'), /invalid/);
assert.equal((await q('select * from public.school_memberships')).length, 0); assert.deepEqual(await names(), ['Maman']); assert.equal((await q('select * from public.school_classes')).length, 0);
await non('select public.colombe_review_child($1,true,$2)', [l1, kid], /Forbidden/); await non("insert into public.school_parent_links(school_id,parent_id,student_id,child_name,relation,status) values ($1,$2,$3,'abc','mother','accepted')", [sc, mum, kid], /permission denied/); await non("update public.school_parent_links set status='accepted'", [], /permission denied/);
await as(kid); await assert.rejects(askChild('Enfant B'), /student_cannot/); assert.equal((await q('select * from public.school_parent_links')).length, 0);
await as(pro); assert.equal((await q('select * from public.school_parent_links')).length, 0); await as(dir); await non('select public.colombe_review_child($1,true,$2)', [l1, kid], /Forbidden/); // sans double vérification
await as(dir, A2); assert.ok((await names()).includes('Maman')); await non('select public.colombe_review_child($1,true,null)', [l1], /student_required/); await non('select public.colombe_review_child($1,true,$2)', [l1, pro], /student_required/); await non('select public.colombe_review_child($1,true,$2)', [l1, ela], /student_required/);
const mk = async (c, ti, pub) => one("insert into public.school_items(school_id,class_id,subject_id,kind,title,max_points,published,created_by) values ($1,$2,$3,'assignment',$4,20,$5,$6) returning id", [sc, c, mt, ti, pub, dir]);
const iA = await mk(cA, 'Devoir A', true); await mk(cB, 'Devoir B', true); await mk(cA, 'Brouillon', false);
await q('select public.colombe_review_child($1,true,$2)', [l1, kid]); await non('select public.colombe_review_child($1,true,$2)', [l1, kid], /Invalid/);
await as(dad); const l2 = await askChild('Enfant B', 'father'); await as(dir, A2); await q('select public.colombe_review_child($1,true,$2)', [l2, kd2]);
await as(oth); const l3 = await askChild('Enfant A', 'guardian'); await as(dir, A2); await q('select public.colombe_review_child($1,false)', [l3]); await as(oth); assert.equal((await q('select * from public.school_items')).length + (await q('select * from public.school_memberships')).length, 0);
await as(kid); await q("insert into public.school_submissions(school_id,item_id,student_id,answer) values ($1,$2,$3,'42')", [sc, iA, kid]); await as(kd2); const iB = (await q('select id from public.school_items'))[0].id; await q("insert into public.school_submissions(school_id,item_id,student_id,answer) values ($1,$2,$3,'B')", [sc, iB, kd2]);
await as(pro); await q("insert into public.school_attendance(school_id,class_id,student_id,day,status,justified_by,justified_at) values ($1,$2,$3,'2026-12-01','absent',$4,now()),($1,$2,$3,'2026-12-02','present',null,null)", [sc, cA, kid, mum]);
await as(pr2); await q("insert into public.school_attendance(school_id,class_id,student_id,day,status) values ($1,$2,$3,'2026-12-01','absent')", [sc, cB, kd2]);
await as(dir, A2); const rA = await one('select public.colombe_publish_report($1,$2,$3,$4)', [sc, cA, kid, tm]), rB = await one('select public.colombe_publish_report($1,$2,$3,$4)', [sc, cB, kd2, tm]);
await admin("insert into storage.objects(name,bucket_id) values ($1,'school-files'),($2,'school-files')", [`${sc}/${iA}/${dir}/a.pdf`, `${sc}/${iB}/${dir}/b.pdf`]); await q("update public.school_items set object_path=$2 where id=$1", [iA, `${sc}/${iA}/${dir}/a.pdf`]); await q("update public.school_items set object_path=$2 where id=$1", [iB, `${sc}/${iB}/${dir}/b.pdf`]);
await admin("insert into public.school_messages(school_id,class_id,sender_id,body) values ($1,$2,$3,'entre élèves')", [sc, cA, kid]);
// le parent voit son enfant et rien d'autre
await as(mum);
for (const [t, col] of [['school_attendance', 'student_id'], ['school_enrollments', 'user_id'], ['school_submissions', 'student_id'], ['school_report_cards', 'student_id']]) { const l = await q(`select * from public.${t}`); assert.ok(l.length > 0, t); assert.ok(l.every(x => x[col] === kid), t); }
assert.deepEqual((await q('select title from public.school_items')).map(x => x.title), ['Devoir A']); assert.deepEqual((await q('select name from public.school_classes')).map(x => x.name), ['6A']);
assert.equal((await q('select * from public.school_messages')).length, 0); await non("insert into public.school_messages(school_id,class_id,sender_id,body) values ($1,$2,$3,'coucou')", [sc, cA, mum], /row-level security/);
assert.deepEqual((await q("select name from storage.objects where bucket_id='school-files'")).map(x => x.name.slice(-5)), ['a.pdf']);
assert.equal((await q('select * from public.school_parent_links')).length, 1); assert.equal((await q('select * from public.school_memberships')).length, 1);
await non("insert into public.school_submissions(school_id,item_id,student_id,answer) values ($1,$2,$3,'triche')", [sc, iA, kid], /row-level security/);
await q("update public.school_attendance set status='present'"); assert.equal((await q("select * from public.school_attendance where status='absent'")).length, 1); await non("update public.school_report_cards set signed_at=now()", [], /permission denied/);
// il parle à la direction, à l'enseignant et à son enfant ; jamais aux autres élèves ni aux autres parents
assert.deepEqual(await names(), ['Direction', 'Enfant A', 'Maman', 'Prof A']); assert.deepEqual((await find('')).map(x => x.display_name).sort(), ['Direction', 'Enfant A', 'Prof A']);
for (const u of [kd2, pr2, dad]) await non('select public.create_direct_conversation($1)', [u], /request_needed/); await q('select public.create_direct_conversation($1)', [pro]); await q('select public.create_direct_conversation($1)', [kid]);
await as(kd2); await non('select public.create_direct_conversation($1)', [mum], /request_needed/); assert.ok(!(await names()).includes('Maman')); assert.ok((await names()).includes('Enfant A'));
await as(kid); assert.equal((await q('select * from public.school_parent_links')).length, 1); await as(pro); assert.equal((await q('select * from public.school_parent_links')).length, 1);
// justification : seulement le parent, seulement une absence, et infalsifiable
const jus = (u, d, t) => q('select public.colombe_justify_absence($1,$2,$3,$4,$5)', [sc, u === kid ? cA : cB, u, d, t]); const abs = async () => (await admin("select * from public.school_attendance where student_id=$1 and status='absent'", [kid]))[0];
assert.equal((await abs()).justified_by, null); await as(kid); await assert.rejects(jus(kid, '2026-12-01', 'malade'), /Forbidden/); await as(mum); await assert.rejects(jus(kd2, '2026-12-01', 'malade'), /Forbidden/); await assert.rejects(jus(kid, '2026-12-02', 'malade'), /nothing/); await assert.rejects(jus(kid, '2026-12-01', ' '), /invalid/);
await jus(kid, '2026-12-01', 'Malade, voir le médecin'); assert.equal((await abs()).justified_by, mum);
await as(pro); await q("update public.school_attendance set justified_by=null where student_id=$1", [kid]); assert.equal((await abs()).justified_by, mum); await as(pro); await q("update public.school_attendance set justification='autre', justified_by=$2 where student_id=$1", [kid, mum]); assert.equal((await abs()).justified_by, null);
// signature
await as(kid); await non('select public.colombe_sign_report($1)', [rA], /Forbidden/); await as(mum); await non('select public.colombe_sign_report($1)', [rB], /Forbidden/); await q('select public.colombe_sign_report($1)', [rA]); assert.equal((await q('select signed_by from public.school_report_cards'))[0].signed_by, mum);
await admin("update public.school_report_cards set validated_at=now() where id=$1", [rA]); assert.equal((await q('select signed_by from public.school_report_cards where id=$1', [rA]))[0].signed_by, mum); await q("update public.school_report_cards set summary='changé' where id=$1", [rA]); assert.equal((await q('select signed_by from public.school_report_cards where id=$1', [rA]))[0].signed_by, null);
// nouveautés de la classe de l'enfant seulement
await as(mum); assert.equal((await q('select * from public.school_notifications')).length, 0); await as(dir, A2); await mk(cA, 'Nouveau A', true); await mk(cB, 'Nouveau B', true); await as(mum); assert.equal((await q('select * from public.school_notifications')).length, 1);
// abonnement expiré : contenus et bulletins fermés comme pour l'élève
await admin("update public.school_subscriptions set valid_until=now()-interval '1 day' where school_id=$1", [sc]); await as(mum); assert.equal((await q('select * from public.school_items')).length + (await q('select * from public.school_report_cards')).length, 0); await admin("update public.school_subscriptions set valid_until=now()+interval '30 days' where school_id=$1", [sc]);
// un enseignant suit aussi son enfant sans perdre son rôle ; un parent peut devenir enseignant
await as(pr2); const l4 = await askChild('Enfant A', 'father'); await as(dir, A2); await q('select public.colombe_review_child($1,true,$2)', [l4, kid]); await as(pr2); assert.equal((await q('select role from public.school_memberships'))[0].role, 'teacher'); assert.equal((await q('select * from public.school_items')).length, 4);
await as(dad); const rq = await one('select public.colombe_request_school($1)', [sc]); await as(dir, A2); await non("select public.colombe_review_request($1,true,'student')", [rq], /parent_cannot/); await q("select public.colombe_review_request($1,true,'teacher')", [rq]); await as(dad); assert.equal((await q('select role from public.school_memberships'))[0].role, 'teacher'); await non('select public.colombe_request_school($1)', [sc], /Forbidden/);
// copie des données, retrait, compte effacé
await as(mum); assert.equal((await q('select public.colombe_export_my_data() e'))[0].e.enfants_suivis[0].enfant, 'Enfant A'); await as(oth); await non('select public.colombe_remove_child_link($1)', [l1], /Forbidden/);
await as(dir, A2); await q('select public.colombe_remove_child_link($1)', [l1]); await as(mum); assert.equal((await q('select * from public.school_attendance')).length + (await q('select * from public.school_items')).length + (await q('select * from public.school_memberships')).length + (await q('select * from public.school_report_cards')).length, 0); await assert.rejects(jus(kid, '2026-12-01', 'malade'), /Forbidden/);
const l5 = await askChild('Enfant A'); await as(dir, A2); await q('select public.colombe_review_child($1,true,$2)', [l5, kid]); await admin("insert into private.account_state(user_id,state) values ($1,'active') on conflict do nothing", [mum]); await admin("update private.account_state set state='deleted' where user_id=$1", [mum]);
assert.equal((await admin('select * from public.school_parent_links where parent_id=$1', [mum])).length + (await admin('select * from public.school_memberships where user_id=$1', [mum])).length, 0);
await as(null); await non('select public.colombe_request_child(null,null,null,null)', [], /permission denied/); await non('select * from public.school_parent_links', [], /permission denied/);
console.log('Rôle parent : seulement son enfant, validé par l’école');
// ===== Création d'une école en trois étapes =====
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261224_creation_ecole.sql', import.meta.url), 'utf8'));
const nouv = id(41); await q('insert into auth.users values ($1,$2)', [nouv, 'n@ex.com']); await q("insert into public.profiles(id,display_name,username) values ($1,'Nadège Directrice','nadege.dir')", [nouv]);
const T = [{ name: 'Trimestre 1', starts_on: '2026-09-07', ends_on: '2026-12-15' }, { name: 'Trimestre 2', starts_on: '2026-12-16', ends_on: '2027-07-02' }];
const setup = (o = {}) => { const a = { i: id(51), c: 'CD', n: ' Institut   Lumière ', z: 'Africa/Kinshasa', l: ['primary', 'secondary'], d: nouv, y: '2026-2027', s: '2026-09-07', e: '2027-07-02', t: T, k: ['1re primaire', ' 1RE  primaire ', '2e primaire', ''], m: ['Français', 'Maths'], r: 90, ...o };
  return one('select public.colombe_setup_school($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)', [a.i, a.c, a.n, 'Goma', a.z, a.l, a.d, a.y, a.s, a.e, JSON.stringify(a.t), a.k, a.m, a.r]); };
for (const [u, o] of [[nouv, A2], [root, {}], [dir, A2]]) { await as(u, o); await assert.rejects(setup(), /Forbidden/); await non("select public.colombe_direction_find('na')", [], /Forbidden/); }
await as(root, A2); assert.deepEqual((await one("select public.colombe_direction_find('NADÈGE')")).map(x => x.id), [nouv]); assert.equal((await one("select public.colombe_direction_find('@nadege')")).length, 1); assert.equal((await one("select public.colombe_direction_find('n')")).length, 0);
for (const [o, motif] of [[{ n: 'x' }, /school_invalid/], [{ c: 'ZZ' }, /school_invalid/], [{ z: 'Lune' }, /school_invalid/], [{ l: [] }, /school_invalid/], [{ l: ['lycée'] }, /school_invalid/], [{ d: id(99) }, /director/], [{ d: ali }, /director/], [{ e: '2026-09-01' }, /year/], [{ k: [' '] }, /classes/], [{ m: [] }, /classes/], [{ r: 5000 }, /trial/], [{ t: [] }, /terms/], [{ t: [{ ...T[0], starts_on: '2026-01-01' }] }, /terms/], [{ t: [T[0], { ...T[1], starts_on: '2026-12-10' }] }, /terms/], [{ c: null }, /school_invalid/]]) await assert.rejects(setup(o), motif);
assert.equal((await admin("select * from public.schools where id=$1", [id(51)])).length, 0); // une erreur ne laisse rien derrière elle
await as(root, A2); assert.equal(await setup(), id(51)); assert.equal(await setup(), id(51)); await assert.rejects(setup({ i: id(52), n: 'INSTITUT LUMIÈRE' }), /school_exists/);
await as(nouv, A2); assert.deepEqual((await q('select name from public.school_classes order by name')).map(x => x.name), ['1re primaire', '2e primaire']); assert.equal((await q('select * from public.school_terms')).length, 2); assert.equal((await q('select * from public.school_subjects')).length, 2);
const lum = (await q('select * from public.schools where id=$1', [id(51)]))[0]; assert.equal(lum.name, 'Institut Lumière'); assert.equal((await q('select status from public.school_subscriptions'))[0].status, 'trial');
// la chaîne complète : l'élève demande sa classe, la direction accepte, le parent est relié
await as(oth); const kl = (await one("select jsonb_agg(c) from public.colombe_directory_classes($1) c", [id(51)]))[0]; const rj = await one('select public.colombe_request_school($1,$2)', [id(51), kl.id]);
await as(nouv, A2); await q("select public.colombe_review_request($1,true,'student')", [rj]); await as(dad); const lk = await one("select public.colombe_request_child($1,'Curieux','','father')", [id(51)]); await as(nouv, A2); await q('select public.colombe_review_child($1,true,$2)', [lk, oth]); await as(dad); assert.ok((await q('select * from public.school_enrollments where school_id=$1', [id(51)])).every(x => x.user_id === oth));
await as(null); await non("select public.colombe_direction_find('na')", [], /permission denied/);
console.log('Création d’école : complète, sans doublon, réservée à la direction');
// ===== Frais et notifications =====
await db.exec('reset role');
await db.exec(`alter table public.school_events add column id uuid default gen_random_uuid(), add column title text, add column starts_at timestamptz, add column created_by uuid, add column is_shared boolean not null default false;
  alter table public.learning_exercises alter column id set default gen_random_uuid(), add column title text, add column due_at timestamptz, add column published boolean not null default false;
  alter table public.learning_resources add column title text, add column created_by uuid; delete from auth.mfa_factors;`);
await db.exec(await readFile(new URL('../../backend/migrations/20261224_notifications.sql', import.meta.url), 'utf8'));
const [adm, tea, st1, st2, ma, pa, uni, out] = [61, 62, 63, 64, 65, 66, 67, 68].map(id);
for (const [u, n] of [[adm, 'Dir'], [tea, 'Maître'], [st1, 'Amina'], [st2, 'Samuel'], [ma, 'Mère'], [pa, 'Père'], [uni, 'Majeur'], [out, 'Dehors']]) { await q('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await q('insert into public.profiles(id,display_name) values ($1,$2)', [u, n]); }
const S = id(70); await as(root, A2); await setup({ i: S, n: 'Notif', d: adm, k: ['A', 'B'], m: ['Maths'] }); await admin('select 1');
const [kA, kB] = (await q("select id from public.school_classes where school_id=$1 order by name", [S])).map(x => x.id), mat = await one('select id from public.school_subjects where school_id=$1', [S]);
for (const [u, r] of [[tea, 'teacher'], [st1, 'student'], [st2, 'student'], [uni, 'student'], [ma, 'parent'], [pa, 'parent']]) await q('insert into public.school_memberships(school_id,user_id,role) values ($1,$2,$3)', [S, u, r]);
await q('insert into public.school_enrollments values ($1,$2,$3),($1,$4,$5),($1,$2,$6)', [S, kA, st1, kB, st2, uni]); await q('insert into public.school_teacher_assignments values ($1,$2,$3,$4)', [S, kA, mat, tea]);
await q("insert into public.school_parent_links(school_id,parent_id,student_id,child_name,relation,status) values ($1,$2,$3,'Amina','mother','accepted'),($1,$4,$5,'Samuel','father','accepted')", [S, ma, st1, pa, st2]);
await q('delete from public.notices');
const got = async u => (await admin('select title from public.notices where user_id=$1 order by id', [u])).map(x => x.title); const vide = () => admin('delete from public.notices');
const each = async o => { for (const [u, l] of o) assert.deepEqual(await got(u), l); await vide(); };
const item = (kind, titre, extra = {}) => one("insert into public.school_items(school_id,class_id,subject_id,kind,title,max_points,published,created_by,starts_at,due_at) values ($1,$2,$3,$4,$5,20,$6,$7,$8,$9) returning id", [S, kA, mat, kind, titre, extra.pub ?? true, tea, extra.s ?? null, extra.d ?? null]);
const inH = h => new Date(Date.now() + h * 36e5).toISOString();
// devoir envoyé : l'élève de la classe et son parent, jamais l'autre classe ; un brouillon ne prévient personne
await as(tea); const dv = await item('assignment', 'Fractions', { d: inH(30) }); await item('assignment', 'Secret', { pub: false }); await each([[st1, ['Nouveau devoir']], [ma, ['Nouveau devoir · Amina']], [uni, ['Nouveau devoir']], [st2, []], [pa, []], [tea, []]]);
await as(tea); await q('update public.school_items set due_at=$2 where id=$1', [dv, inH(40)]); await each([[st1, ['Date du devoir modifiée']], [st2, []]]);
await as(tea); await q("update public.school_items set body='x' where id=$1", [dv]); await each([[st1, []]]);
const crs = await (async () => { await as(tea); return item('timetable', 'Leçon 1', { s: inH(5) }); })(); await each([[st1, ['Cours programmé']], [ma, ['Cours programmé · Amina']]]);
// rappels : cours pour l'élève et l'enseignant ; devoir pour l'élève et le parent
const rem = async u => (await admin('select key,title,at from private.reminders($1)', [u]));
const mins = r => Math.round((new Date(r.at) - Date.now()) / 6e4);
let R = await rem(st1); assert.deepEqual(R.map(x => x.title), ['Cours dans 15 minutes', 'Devoir à rendre demain', 'Devoir à rendre dans 2 heures']); assert.ok(Math.abs(mins(R[0]) - 285) < 2);
assert.deepEqual((await rem(tea)).map(x => x.title), ['Cours dans 15 minutes']); assert.deepEqual((await rem(ma)).map(x => x.title), ['Devoir à rendre demain · Amina']); assert.equal((await rem(st2)).length + (await rem(pa)).length + (await rem(out)).length, 0);
await as(tea); await q('update public.school_items set published=false where id=$1', [crs]); await each([[st1, ['Cours annulé']]]); assert.equal((await rem(tea)).length, 0);
// devoir rendu, corrigé
await as(st1); await q("insert into public.school_submissions(school_id,item_id,student_id,answer) values ($1,$2,$3,'1/2')", [S, dv, st1]); await each([[tea, ['Devoir rendu · Amina']], [st1, []]]); assert.equal((await rem(st1)).length + (await rem(ma)).length, 0);
const rendu = await one('select id from public.school_submissions where item_id=$1', [dv]); await as(tea); await q('select public.colombe_grade($1,15,null)', [rendu]); const nt = await admin('select body from public.notices where user_id=$1', [st1]); assert.ok(!nt[0].body.includes('15')); await each([[st1, ['Devoir corrigé']], [ma, ['Devoir corrigé · Amina']], [pa, []]]);
// absence, justification
const jour = new Date().toISOString().slice(0, 10); await as(tea); await q("insert into public.school_attendance(school_id,class_id,student_id,day,status) values ($1,$2,$3,$4,'absent')", [S, kA, st1, jour]); await each([[ma, ['Absence · Amina']], [st1, []], [pa, []]]);
await as(ma); await q("select public.colombe_justify_absence($1,$2,$3,$4,'Malade')", [S, kA, st1, jour]); await each([[adm, ['Absence justifiée · Amina']]]);
// frais : le parent est prévenu, l'élève mineur non ; l'étudiant sans parent oui
await as(tea); await non("select public.colombe_create_fee($1,null,'Minerval',50,'USD',current_date+2)", [S], /Forbidden/); await as(adm); await non("select public.colombe_create_fee($1,null,'Minerval',50,'USD',current_date+2)", [S], /Forbidden/);
await as(adm, A2); await non("select public.colombe_create_fee($1,null,'Minerval',-5,'USD',current_date+2)", [S], /fee_invalid/); const fr = await one("select public.colombe_create_fee($1,$2,'Minerval',50,'usd',current_date+5)", [S, kA]);
await each([[ma, ['Nouveau frais scolaire · Amina']], [st1, []], [uni, ['Nouveau frais scolaire · Majeur']], [pa, []]]);
const fees = async (u, o) => { await as(u, o); return (await q('select * from public.school_fees')).length; }; assert.deepEqual([await fees(ma), await fees(st1), await fees(uni), await fees(pa), await fees(tea), await fees(adm, A2), await fees(out)], [1, 0, 1, 0, 0, 1, 0]);
assert.deepEqual((await rem(ma)).map(x => x.title), ['Frais à payer dans 3 jours · Amina', 'Frais à payer aujourd’hui · Amina', 'Frais en retard · Amina']); assert.equal((await rem(st1)).length, 0);
const pay = (i, m, st = st1) => q("select public.colombe_record_fee_payment($1,$2,$3,$4,'cash')", [id(i), fr, st, m]); await as(ma); await assert.rejects(pay(81, 50), /Forbidden/); await as(adm, A2); await assert.rejects(pay(81, 60), /too_high/); await assert.rejects(pay(81, 10, st2), /payment_invalid/);
await pay(81, 20.5); await pay(81, 20.5); assert.equal(await one('select count(*)::int from public.school_fee_payments', []), 1); assert.ok((await admin('select body from public.notices where user_id=$1', [ma]))[0].body.includes('reste 29,50 USD')); await each([[ma, ['Paiement enregistré · Amina']], [uni, []]]);
await as(uni); assert.equal((await q('select * from public.school_fee_payments')).length, 0); await as(ma); assert.equal((await q('select * from public.school_fee_payments')).length, 1); await non("insert into public.school_fee_payments values ($1,$2,$3,$4,1,'cash')", [id(82), S, fr, st1], /permission denied/);
await as(adm, A2); await non('select public.colombe_cancel_fee($1)', [fr], /has_payments/); await pay(83, 29.5); assert.equal((await rem(ma)).length, 0); await as(adm, A2); await q('select public.colombe_cancel_fee_payment($1)', [id(83)]); assert.equal((await rem(ma)).length, 3); await vide();
// agenda, groupes, demandes
await admin("insert into public.school_events(title,starts_at,is_shared,created_by) values ('Réunion',$1,true,$2)", [inH(3), adm]); assert.deepEqual(await got(out), ['Nouveau dans l’agenda']); assert.deepEqual(await got(adm), []); await vide();
await q("insert into public.school_events(title,starts_at,user_id) values ('Privé',$1,$2)", [inH(4), out]); assert.equal((await got(out)).length + (await got(ma)).length, 0); assert.deepEqual((await rem(out)).map(x => x.title), ['Dans 30 minutes', 'Dans 30 minutes']); await q('delete from public.school_events');
await as(tea); const gg = await one('select public.colombe_create_group($1,$2)', ['Profs', [adm, st1]]); await each([[adm, ['Ajouté au groupe']], [st1, ['Ajouté au groupe']], [tea, []]]);
await as(out); await q('select public.colombe_request_school($1)', [S]); await each([[adm, ['Demande d’adhésion']], [tea, []]]);
// appareil : jeton secret, lié à la session
const J = 'ab'.repeat(32), J2 = 'cd'.repeat(32); await admin("insert into auth.sessions(id,user_id) values ($1,$2),($3,$4)", [id(91), st1, id(92), ma]); const sync = async (t, vu = null) => { await as(null); return one('select public.colombe_device_sync($1,$2)', [t, vu]); };
await as(st1); await non('select public.colombe_register_device($1)', [J], /device_invalid/); await as(st1, { sid: id(92) }); await non('select public.colombe_register_device($1)', [J], /device_invalid/); await as(st1, { sid: id(91) }); await non('select public.colombe_register_device($1)', ['court'], /device_invalid/); await q('select public.colombe_register_device($1)', [J]);
await as(null); await non('select public.colombe_register_device($1)', [J], /permission denied/); await non('select * from public.notices', [], /permission denied/); assert.deepEqual(await sync(J2), { stop: true }); assert.deepEqual(await sync("' or 1=1"), { stop: true });
await as(tea); await send(gg, 'Bonjour à tous'); await send(gg, 'Deuxième'); let F = await sync(J); assert.equal(F.chats.length, 1); assert.deepEqual([F.chats[0].count, F.chats[0].title, F.chats[0].body], [2, 'Profs', 'Maître : Deuxième']); assert.ok(!JSON.stringify(F).includes('Secret'));
await admin("update public.messages set created_at=created_at-interval '1 minute' where conversation_id=$1", [gg]); F = await sync(J, new Date().toISOString()); assert.equal(F.chats.length, 0);
await as(tea); await send(gg, 'Trois'); await as(st1); await q("select public.colombe_set_notice_prefs('{preview}')"); F = await sync(J); assert.equal(F.chats[0].body, 'Nouveau message'); await as(st1); await non("select public.colombe_set_notice_prefs('{tout}')", [], /check/);
await as(st1); await q('select public.colombe_mute_conversation($1,true)', [gg]); assert.equal((await sync(J)).chats.length, 0); await as(st1); await q('select public.colombe_mute_conversation($1,false)', [gg]); assert.equal((await sync(J)).chats.length, 1); await as(out); await non('select public.colombe_mute_conversation($1,true)', [gg], /Forbidden/);
await admin("insert into public.conversation_reads values ($1,$2,now()+interval '1 second') on conflict (conversation_id,user_id) do update set last_read_at=excluded.last_read_at", [gg, st1]); assert.equal((await sync(J)).chats.length, 0);
await as(st2); await non("insert into public.school_messages(school_id,class_id,sender_id,body) values ($1,$2,$3,'x')", [S, kA, st2], /row-level/); await as(tea); await q("insert into public.school_messages(school_id,class_id,sender_id,body) values ($1,$2,$3,'Classe !')", [S, kA, tea]); assert.equal((await sync(J)).chats[0].key, 'class:' + kA);
await as(tea); await item('announcement', 'Demain férié'); F = await sync(J); assert.deepEqual(F.notices.map(x => x.title), ['Annonce de l’école']); assert.equal(F.unread, 1); await as(st1); await q("select public.colombe_set_notice_prefs('{school,groups}')"); F = await sync(J); assert.equal(F.notices.length + F.chats.length, 0); assert.equal(F.unread, 1);
await as(st1); await q('select public.colombe_read_notices()'); assert.equal((await sync(J)).unread, 0); await as(ma); await q('select public.colombe_read_notices($1)', [[1]]); assert.ok((await q('select * from public.notices')).every(x => x.user_id === ma));
await admin('delete from auth.sessions where id=$1', [id(91)]); assert.deepEqual(await sync(J), { stop: true });
await as(ma, { sid: id(92) }); await q('select public.colombe_register_device($1)', [J2]); await admin("insert into private.account_state(user_id,state) values ($1,'paused') on conflict (user_id) do update set state='paused'", [ma]); assert.deepEqual(await sync(J2), { stop: true }); await admin("update private.account_state set state='deleted' where user_id=$1", [ma]); assert.equal((await admin('select * from private.notice_devices where user_id=$1', [ma])).length + (await admin('select * from public.notices where user_id=$1', [ma])).length, 0);
const ouverts = (await admin("select proname from pg_proc where pronamespace='public'::regnamespace and proname like 'colombe_%' and has_function_privilege('anon',oid,'execute') order by 1")).map(x => x.proname); assert.deepEqual(ouverts, ['colombe_device_sync', 'colombe_forget_device']);
console.log('Frais et notifications : bonnes personnes, bon moment, rien de plus');
// ===== Réveil immédiat et appels =====
await db.exec('reset role');
await db.exec(`create schema net; create table net.appels(id serial); create function net.http_post(url text, body jsonb) returns bigint language sql as 'insert into net.appels default values returning id::bigint';
  create or replace function private.can_send_group_call_invite(c uuid, k text, t uuid) returns boolean language sql security definer as 'select exists(select 1 from public.group_call_participants p join public.group_call_sessions s on s.call_id=p.call_id where p.call_id=k and p.user_id=t and s.host_user_id=auth.uid())';`);
await db.exec((await readFile(new URL('../../backend/migrations/20261224_push_appels.sql', import.meta.url), 'utf8')).replace('create extension if not exists pg_net;', ''));
await db.exec(await readFile(new URL('../../backend/migrations/20261224_push_claim_condition.sql', import.meta.url), 'utf8'));
const [p1, p2, p3] = [75, 76, 77].map(id); for (const [u, n] of [[p1, 'Paul'], [p2, 'Rose'], [p3, 'Zoé']]) { await q('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await q('insert into public.profiles(id,display_name) values ($1,$2)', [u, n]); }
await q('insert into auth.sessions(id,user_id) values ($1,$2),($3,$2)', [id(95), p2, id(96)]); const K1 = '1a'.repeat(32), K2 = '2b'.repeat(32), F1 = 'fcm-' + 'x'.repeat(40), F2 = 'fcm-' + 'y'.repeat(40);
await as(p2, { sid: id(95) }); await q('select public.colombe_register_device($1)', [K1]); await non('select public.colombe_register_push($1,$2)', [K2, F1], /device_invalid/); await q('select public.colombe_register_push($1,$2)', [K1, F1]);
await as(p2, { sid: id(96) }); await q('select public.colombe_register_device($1)', [K2]); await q('select public.colombe_register_push($1,$2)', [K2, F2]); await as(p1); await non('select public.colombe_register_push($1,$2)', [K1, F1], /device_invalid/);
const dp = await one("insert into public.conversations(kind) values ('direct') returning id", []).catch(async () => { await db.exec('reset role'); return one("insert into public.conversations(kind) values ('direct') returning id", []); });
await admin('insert into public.conversation_members(conversation_id,user_id) values ($1,$2),($1,$3)', [dp, p1, p2]);
const claim = async () => { await db.exec('reset role'); await db.exec('set role service_role'); return q('select * from public.colombe_push_claim()'); }; const pings = async () => (await admin('select count(*)::int n from net.appels'))[0].n;
await claim(); await db.exec('reset role'); await q('delete from net.appels'); await as(p1); await send(dp, 'Coucou secret'); assert.equal(await pings(), 1); let C = await claim(); assert.deepEqual(C.map(x => x.push_token).sort(), [F1, F2]); assert.ok(C.every(x => !x.call)); assert.ok(!JSON.stringify(C).includes('Coucou')); assert.equal((await claim()).length, 0);
await as(p2); await q('select public.colombe_mute_conversation($1,true)', [dp]); await as(p1); await send(dp, 'muet'); assert.equal((await claim()).length, 0); await as(p2); await q('select public.colombe_mute_conversation($1,false)', [dp]); await send(dp, 'à toi'); assert.equal((await claim()).length, 0); // p1 n'a pas d'appareil
await as(p1); await non('select * from public.colombe_push_claim()', [], /permission denied/); await non("select public.colombe_push_gone('{a}')", [], /permission denied/); await non('select * from private.call_invites', [], /permission denied/);
// une classe entière : un seul signal
await db.exec('reset role'); await q('delete from net.appels'); await q("insert into public.notices(user_id,kind,title) select $1::uuid,'agenda','a' union all select $1::uuid,'fees','b'", [p2]); assert.equal(await pings(), 1); await claim();
// appel : la bonne personne sonne, avec le nom de l'appelant
const offre = JSON.stringify({ type: 'offer', sdp: 'v=0 test', secret: 'x' }); const ring = (c, k, t, g = false, o = offre) => q('select public.colombe_ring($1,$2,$3,$4,$5)', [c, k, t, g, o]);
await as(p3); await assert.rejects(ring(dp, 'aaaaaaaa', p2), /unavailable/); await as(p1); await assert.rejects(ring(dp, 'aaaaaaaa', p3), /unavailable/); await assert.rejects(ring(dp, 'PAS', p2), /call_invalid/); await assert.rejects(ring(dp, 'aaaaaaaa', p2, false, '{"type":"answer","sdp":"x"}'), /call_invalid/); await assert.rejects(ring(dp, 'aaaaaaaa', p2, false, '{"type":"offer"}'), /call_invalid/); await assert.rejects(ring(dp, 'aaaaaaaa', p2, true), /unavailable/);
await ring(dp, 'aaaaaaaa', p2); await ring(dp, 'aaaaaaaa', p2); C = await claim(); assert.equal(C.length, 2); assert.ok(C.every(x => x.call));
let G = await sync(K1); assert.deepEqual([G.calls.length, G.calls[0].title, G.calls[0].id], [1, 'Paul', 'aaaaaaaa']); assert.ok(G.calls[0].left > 60); assert.ok(!JSON.stringify(G.calls).includes('sdp'));
await as(p2); const inc = (await one('select public.colombe_incoming_calls()', []))[0]; assert.deepEqual([inc.conversation_title, inc.offer.sdp, inc.offer.secret, inc.from_user_id], ['Paul', 'v=0 test', undefined, p1]); await as(p3); assert.deepEqual(await one('select public.colombe_incoming_calls()', []), []); await q("select public.colombe_call_done('aaaaaaaa')"); assert.equal((await sync(K1)).calls.length, 1);
await as(p2); await q("select public.colombe_call_done('aaaaaaaa')"); assert.equal((await sync(K2)).calls.length, 0); assert.equal((await claim()).length, 2); await as(p1); await q("select public.colombe_call_done('aaaaaaaa')"); assert.equal((await admin("select * from public.notices where kind='calls'")).length, 0);
// appel manqué, appel trop ancien, personne bloquée, trop d'appels
await as(p1); await ring(dp, 'bbbbbbbb', p2); await q("select public.colombe_call_done('bbbbbbbb')"); assert.deepEqual((await admin("select title,target->>'person' p from public.notices where kind='calls'")), [{ title: 'Appel manqué · Paul', p: p1 }]);
await as(p1); await ring(dp, 'cccccccc', p2); await admin("update private.call_invites set created_at=now()-interval '80 seconds'"); assert.equal((await sync(K1)).calls.length, 0); await as(p2); assert.deepEqual(await one('select public.colombe_incoming_calls()', []), []);
await admin('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [p2, p1]); await as(p1); await assert.rejects(ring(dp, 'dddddddd', p2), /unavailable/); await admin('delete from public.user_blocks where blocker_id=$1', [p2]);
await as(p1); for (let i = 0; i < 19; i++) await ring(dp, 'e'.repeat(8) + String(i).padStart(2, '0'), p2); await assert.rejects(ring(dp, 'ffffffff', p2), /too_many_calls/); await admin("update private.call_invites set created_at=now()-interval '11 minutes'"); await claim(); assert.equal((await admin('select * from private.call_invites')).length, 0);
// jeton Firebase mort, session fermée
await db.exec('reset role'); await db.exec('set role service_role'); await q('select public.colombe_push_gone($1)', [[F1]]); await as(p1); await send(dp, 'a'); assert.deepEqual((await claim()).map(x => x.push_token), [F2]); await admin('delete from auth.sessions where id=$1', [id(96)]); await as(p1); await send(dp, 'b'); assert.equal((await claim()).length, 0);
// une panne du signal ne bloque jamais un message
await db.exec("reset role; create or replace function net.http_post(url text, body jsonb) returns bigint language plpgsql as 'begin raise exception ''panne''; end'"); await as(p1); await send(dp, 'malgré la panne'); assert.equal((await q("select * from public.messages where body='malgré la panne'")).length, 1);
const ouverts2 = (await admin("select proname from pg_proc where pronamespace='public'::regnamespace and proname like 'colombe_%' and has_function_privilege('anon',oid,'execute') order by 1")).map(x => x.proname); assert.deepEqual(ouverts2, ['colombe_device_sync', 'colombe_forget_device']);
console.log('Réveil immédiat et appels : bon appareil, bon nom, aucun contenu chez Google');
// ===== Statuts de 24 heures =====
await db.exec("reset role; create or replace function net.http_post(url text, body jsonb) returns bigint language sql as 'select 1::bigint'"); await db.exec(await readFile(new URL('../../backend/migrations/20261224_statuts.sql', import.meta.url), 'utf8'));
{ const [sa, sb, sc] = [81, 82, 83].map(id); for (const [u, n] of [[sa, 'Sara'], [sb, 'Benoît'], [sc, 'Inconnu']]) { await q('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await q('insert into public.profiles(id,display_name) values ($1,$2)', [u, n]); }
const dsb = id(84); await q("insert into public.conversations(id,kind,created_by) values ($1,'direct',$2)", [dsb, sa]); await q('insert into public.conversation_members(conversation_id,user_id) values ($1,$2),($1,$3)', [dsb, sa, sb]);
const pub = (i, k, b = '', p = null) => q('select public.colombe_publish_status($1,$2,$3,$4,3000)', [id(i), k, b, p]); const flux = async u => { await as(u); return one('select public.colombe_status_feed()'); };
const file = (n, m, size = 1000) => admin("insert into storage.objects values ($1,'colombe-statuts',$2)", [n, { mimetype: m, size }]);
await as(sa); await pub(85, 'text', ' Bonjour '); await pub(85, 'text', 'doublon'); for (const a of [[86, 'text', ''], [86, 'video', 'x'], [86, 'text', 'x'.repeat(301)], [86, 'photo'], [86, 'photo', '', `${sa}/absent.jpg`]]) await assert.rejects(pub(...a), /status_/);
await file(`${sa}/a.jpg`, 'image/jpeg'); await file(`${sa}/m.mp3`, 'audio/mpeg'); await file(`${sa}/gros.jpg`, 'image/jpeg', 2e7); await file(`${sb}/b.jpg`, 'image/jpeg');
await as(sa); await assert.rejects(pub(86, 'photo', '', `${sb}/b.jpg`), /status_file/); await assert.rejects(pub(86, 'photo', '', `${sa}/m.mp3`), /status_file/); await assert.rejects(pub(86, 'photo', '', `${sa}/gros.jpg`), /status_file/); await pub(86, 'photo', 'Jardin', `${sa}/a.jpg`); await pub(87, 'music', '', `${sa}/m.mp3`);
assert.deepEqual((await flux(sb)).map(x => [x.name, x.kind, x.seen, x.views].join()).sort(), ['Sara,music,false,', 'Sara,photo,false,', 'Sara,text,false,']); assert.equal((await flux(sc)).length, 0);
const lisible = async (u, n) => { await as(u); return (await q("select 1 from storage.objects where bucket_id='colombe-statuts' and name=$1", [n])).length; };
assert.deepEqual([await lisible(sb, `${sa}/a.jpg`), await lisible(sc, `${sa}/a.jpg`), await lisible(sb, `${sa}/gros.jpg`)], [1, 0, 0]); assert.equal((await q('select * from public.statuses')).length, 3); await as(sc); assert.equal((await q('select * from public.statuses')).length, 0);
await non('select public.colombe_see_status($1)', [id(85)], /not_available/); await non("insert into public.statuses(id,user_id,kind,body) values (gen_random_uuid(),$1,'text','x')", [sc], /permission denied/);
await as(sb); await q('select public.colombe_see_status($1)', [id(85)]); await q("select public.colombe_see_status($1,'🔥')", [id(85)]); await q('select public.colombe_see_status($1)', [id(85)]); await non("select public.colombe_see_status($1,'💩')", [id(85)], /status_invalid/); await non('select public.colombe_status_viewers($1)', [id(85)], /not_available/); await non('select public.colombe_delete_status($1)', [id(85)], /not_available/); await q('select public.colombe_report_status($1)', [id(85)]);
await as(sa); assert.deepEqual((await one('select public.colombe_status_viewers($1)', [id(85)])).map(x => [x.name, x.reaction]), [['Benoît', '🔥']]); assert.equal((await q('select public.colombe_delete_status($1) c', [id(86)]))[0].c, `${sa}/a.jpg`); assert.equal((await flux(sb)).length, 2); assert.equal(await lisible(sb, `${sa}/a.jpg`), 0);
await admin('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [sa, sb]); assert.equal((await flux(sb)).length, 0); await admin('delete from public.user_blocks where blocker_id=$1', [sa]);
await admin("insert into private.account_state(user_id,state) values ($1,'paused') on conflict (user_id) do update set state='paused'", [sa]).catch(async () => admin("select 1")); if ((await admin('select state from private.account_state where user_id=$1', [sa]))[0]?.state === 'paused') { assert.equal((await flux(sb)).length, 0); await admin("update private.account_state set state='active' where user_id=$1", [sa]); }
await admin("update public.statuses set expires_at=now()-interval '1 minute' where user_id=$1", [sa]); assert.equal((await flux(sb)).length + (await flux(sa)).length, 0); assert.equal(await lisible(sb, `${sa}/m.mp3`), 0);
await as(sa); assert.deepEqual((await q('select public.colombe_status_to_clean() c')).map(x => x.c), [`${sa}/m.mp3`]); assert.equal(await one('select public.colombe_status_cleaned()'), 1); await admin("delete from storage.objects where name=$1", [`${sa}/m.mp3`]); await as(sa); assert.equal(await one('select public.colombe_status_cleaned()'), 1);
for (let i = 0; i < 30; i++) await q("select public.colombe_publish_status(gen_random_uuid(),'text','s')"); await non("select public.colombe_publish_status(gen_random_uuid(),'text','s')", [], /status_limit/);
await as(null); await non('select public.colombe_status_feed()', [], /permission denied/);
console.log('Statuts : 24 heures, contacts seulement, fichiers protégés');
}
// ===== Sondages, reçu, texte d'avant, transcription =====
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_messages_plus.sql', import.meta.url), 'utf8'));
{ const [x, y, z] = [51, 52, 53].map(n => `10000000-0000-0000-0000-0000000000${n}`); for (const [u, n] of [[x, 'Xavier'], [y, 'Yves'], [z, 'Zora']]) { await q('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await q('insert into public.profiles(id,display_name) values ($1,$2)', [u, n]); }
const d = `10000000-0000-0000-0000-000000000060`; await q("insert into public.conversations(id,kind,created_by) values ($1,'direct',$2)", [d, x]); await q('insert into public.conversation_members(conversation_id,user_id) values ($1,$2),($1,$3)', [d, x, y]);
const hist = async i => (await q('select public.colombe_message_history($1) h', [i]))[0].h; const poll = async (qn, o, c = cid()) => (await q('select public.colombe_send_poll($1,$2,$3,$4) id', [d, c, qn, o]))[0].id; const vote = (i, n) => q('select public.colombe_vote($1,$2)', [i, n]);
// texte d'avant
await as(x); const e = await send(d, 'à 8 h'); await q('select public.colombe_edit_message($1,$2)', [e, 'à 9 h']); await q('select public.colombe_edit_message($1,$2)', [e, 'à 10 h']);
await as(y); assert.deepEqual((await hist(e)).map(h => h.body), ['à 8 h', 'à 9 h']); await non('select * from private.message_edits', [], /permission denied/);
await as(z); await assert.rejects(hist(e), /history_not_allowed/); await as(null); await assert.rejects(hist(e), /permission denied/);
await as(x); await q('select public.colombe_delete_message($1)', [e]); await assert.rejects(hist(e), /history_not_allowed/); assert.equal((await admin('select * from private.message_edits')).length, 0);
// sondage
await as(x); for (const a of [['', ['a', 'b']], ['Q', ['a']], ['Q', ['a', ' A ']], ['Q', ['a', '', ' ']], ['Q', ['1', '2', '3', '4', '5', '6', '7']], ['Q', ['a', 'b'.repeat(81)]]]) await assert.rejects(poll(...a), /poll_invalid/);
const once = cid(), s1 = await poll('Quel jour ?', [' Samedi ', 'Dimanche', ''], once); assert.equal(await poll('Quel jour ?', ['Samedi', 'Dimanche'], once), s1);
const pm = (await q('select body,media from public.messages where id=$1', [s1]))[0]; assert.deepEqual(pm, { body: '📊 Quel jour ?', media: { kind: 'poll', options: ['Samedi', 'Dimanche'] } });
await vote(s1, 0); await as(y); await vote(s1, 0); await vote(s1, 1); assert.deepEqual((await q('select user_id,choice from public.poll_votes order by choice')).map(v => [v.user_id, v.choice]), [[x, 0], [y, 1]]);
await assert.rejects(vote(s1, 2), /vote_invalid/); await assert.rejects(vote(s1, -1), /vote_invalid/); await non('insert into public.poll_votes values ($1,$2,$3,0)', [s1, y, d], /permission denied/); await vote(s1, null); assert.equal((await q('select * from public.poll_votes')).length, 1);
await as(z); await assert.rejects(vote(s1, 0), /vote_not_allowed/); await assert.rejects(poll('x', ['a', 'b']), /authorized/); assert.equal((await q('select * from public.poll_votes')).length, 0);
await as(y); const plain = await send(d, 'normal'); await assert.rejects(vote(plain, 0), /vote_not_allowed/); await non('select public.colombe_edit_message($1,$2)', [s1, 'x'], /edit_not_allowed/);
await admin("update public.messages set created_at=now()-interval '40 days' where id=$1", [s1]); await as(x); assert.equal((await q('select * from public.colombe_media_to_clean()')).length, 0); await admin("update public.messages set created_at=now() where id=$1", [s1]);
await admin('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [x, y]); await as(y); await assert.rejects(vote(s1, 0), /vote_not_allowed/); await assert.rejects(poll('x', ['a', 'b'])); await admin('delete from public.user_blocks where blocker_id=$1', [x]);
await as(x); await q('select public.colombe_delete_message($1)', [s1]); assert.equal((await admin('select * from public.poll_votes')).length, 0);
// reçu : réciproque, et rien pour un inconnu
const recu = async u => { await as(u); return (await q('select user_id from public.conversation_deliveries where user_id<>$1', [u])).length; };
await as(y); await q('select public.colombe_mark_delivered()'); await q('select public.colombe_mark_delivered()'); assert.deepEqual([await recu(x), await recu(z)], [1, 0]); await non('insert into public.conversation_deliveries values ($1,$2,now())', [d, z], /permission denied/);
await as(y); await q('select public.colombe_set_privacy(null,false)'); assert.equal(await recu(x), 0); await as(y); await q('select public.colombe_set_privacy(null,true)'); assert.equal(await recu(x), 1);
// transcription : écrite par le serveur seulement, lue par les membres
const vo = (await admin("insert into public.messages(conversation_id,sender_id,body) values ($1,$2,'🎤') returning id", [d, x]))[0].id; await admin(`update public.messages set media='{"kind":"voice","path":"a/b/c.m4a"}' where id=$1`, [vo]);
await as(y); await non('select public.colombe_save_transcript($1,$2)', [vo, 'faux'], /permission denied/); await db.exec('reset role'); await db.exec('set role service_role'); await q('select public.colombe_save_transcript($1,$2)', [vo, ' Bonjour ']); await q('select public.colombe_save_transcript($1,$2)', [plain, 'non']);
const lire = async (u, i) => { await as(u); return (await q('select public.colombe_transcript($1) t', [i]))[0].t; }; assert.deepEqual([await lire(y, vo), await lire(z, vo), await lire(y, plain)], ['Bonjour', null, null]);
await as(x); await q('select public.colombe_delete_message($1)', [vo]); assert.equal((await admin('select * from private.voice_transcripts')).length, 0);
// compte effacé : plus de vote ni d'ancien texte
await as(x); const s2 = await poll('Encore ?', ['Oui', 'Non']); await vote(s2, 0); const e2 = await send(d, 'un'); await q('select public.colombe_edit_message($1,$2)', [e2, 'deux']); await admin('insert into private.account_state(user_id) values ($1) on conflict do nothing', [x]); await admin("update private.account_state set state='deleted' where user_id=$1", [x]);
assert.equal((await admin('select * from public.poll_votes')).length + (await admin('select * from private.message_edits')).length, 0);
const ouverts4 = (await admin("select proname from pg_proc where pronamespace='public'::regnamespace and proname like 'colombe_%' and has_function_privilege('anon',oid,'execute') order by 1")).map(r => r.proname); assert.deepEqual(ouverts4, ['colombe_device_sync', 'colombe_forget_device']);
console.log('Sondages, reçu, texte d’avant et transcription : seulement les membres'); }
// ===== Vie de l'école, Profil Pro, contact et statuts vidéo =====
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_vie_ecole.sql', import.meta.url), 'utf8'));
{ const u = n => `20000000-0000-0000-0000-0000000000${n}`; const [dir, prof, autre, eleve, parent, passant, chef] = [11, 12, 13, 14, 15, 16, 17].map(u), ecole = u(20), an = u(21), cl = u(22), mat = u(23);
for (const [i, n] of [[dir, 'Dina'], [prof, 'Paul'], [autre, 'Autre'], [eleve, 'Lina'], [parent, 'Maman'], [passant, 'Passant'], [chef, 'Chef']]) { await admin('insert into auth.users values ($1,$2)', [i, i + '@ex.com']); await admin('insert into public.profiles(id,display_name) values ($1,$2)', [i, n]); }
await admin("insert into public.countries(code,name) values ('CD','RD Congo') on conflict do nothing"); await admin("insert into public.schools(id,name,country_code,timezone) values ($1,'École test vie','CD','Africa/Lubumbashi')", [ecole]);
for (const [i, r] of [[dir, 'admin'], [prof, 'teacher'], [autre, 'teacher'], [eleve, 'student'], [parent, 'parent']]) await admin('insert into public.school_memberships(school_id,user_id,role) values ($1,$2,$3)', [ecole, i, r]);
const plan = (await admin("insert into public.school_plans(name,amount_minor,currency,period_days) values ('Vie',100,'USD',30) returning id"))[0].id;
await admin("insert into public.school_subscriptions(school_id,plan_id,status,valid_until) values ($1,$2,'active',now()+interval '9 days') on conflict (school_id) do update set status='active',valid_until=now()+interval '9 days'", [ecole, plan]);
await admin("insert into public.school_years(id,school_id,name,starts_on,ends_on) values ($1,$2,'A',current_date-9,current_date+200)", [an, ecole]); await admin("insert into public.school_classes(id,school_id,year_id,name) values ($1,$2,$3,'Petite section')", [cl, ecole, an]); await admin("insert into public.school_subjects(id,school_id,name) values ($1,$2,'Éveil')", [mat, ecole]);
await admin('insert into public.school_enrollments(school_id,class_id,user_id) values ($1,$2,$3)', [ecole, cl, eleve]); await admin('insert into public.school_teacher_assignments(school_id,class_id,subject_id,user_id) values ($1,$2,$3,$4)', [ecole, cl, mat, prof]);
await admin("insert into public.school_parent_links(school_id,parent_id,student_id,child_name,relation,status) values ($1,$2,$3,'Lina','mother','accepted')", [ecole, parent, eleve]);
const note = (i, k, t = 'Très bien') => q('select public.colombe_add_student_note($1,$2,$3,$4,$5)', [u(i), ecole, eleve, k, t]); const vus = async (p, tb) => { await as(p); return (await q(`select * from public.${tb}`)).length; };
await as(prof); await note(30, 'praise'); await note(30, 'praise'); await note(31, 'discipline', 'Bagarre'); await assert.rejects(note(32, 'autre'), /note_invalid/); for (const p of [autre, eleve, parent, passant]) { await as(p); await assert.rejects(note(33, 'praise'), /Forbidden/); }
assert.deepEqual([await vus(prof, 'school_student_notes'), await vus(parent, 'school_student_notes'), await vus(eleve, 'school_student_notes'), await vus(autre, 'school_student_notes'), await vus(passant, 'school_student_notes')], [2, 2, 1, 0, 0]);
assert.deepEqual((await admin("select title from public.notices where user_id=$1 order by id", [eleve])).map(x => x.title), ['Félicitations !']); assert.equal((await admin('select * from public.notices where user_id=$1', [parent])).length, 2);
await as(prof); await non('delete from public.school_student_notes', [], /permission denied/); await q('select public.colombe_cancel_student_note($1)', [u(31)]); assert.equal(await vus(parent, 'school_student_notes'), 1);
const jour = (a, l) => q("select public.colombe_save_nursery_day($1,$2,current_date,$3,$4,'Tante Rose','all',60,'Bonne journée')", [ecole, eleve, a, l]); await as(prof); await jour('07:30', null); await jour('07:30', '12:10'); await assert.rejects(jour('12:00', '08:00'), /check/); for (const p of [autre, parent, eleve]) { await as(p); await assert.rejects(jour('07:00', null), /Forbidden/); }
assert.deepEqual((await admin("select body from public.notices where user_id=$1 and title='Lina' order by id", [parent])).map(x => x.body), ['Arrivée à 07h30', 'Départ à 12h10 avec Tante Rose']); assert.deepEqual([await vus(parent, 'school_nursery_days'), await vus(autre, 'school_nursery_days'), await vus(passant, 'school_nursery_days')], [1, 0, 0]);
const fiche = () => q("select public.colombe_save_child_card($1,$2,'Arachide','',array['Tante Rose',' '],true)", [ecole, eleve]); await as(parent); await fiche(); for (const p of [prof, autre, eleve, passant]) { await as(p); await assert.rejects(fiche(), /Forbidden/); }
assert.deepEqual([await vus(prof, 'school_child_cards'), await vus(parent, 'school_child_cards'), await vus(autre, 'school_child_cards'), await vus(eleve, 'school_child_cards')], [1, 1, 0, 0]); assert.deepEqual((await admin('select pickup from public.school_child_cards'))[0].pickup, ['Tante Rose']);
await admin("update public.school_subscriptions set status='expired' where school_id=$1", [ecole]); assert.equal(await vus(prof, 'school_child_cards') + await vus(parent, 'school_child_cards'), 0);
// Profil Pro : invisible avant la vérification, invérifiable par soi-même
await admin('insert into private.colombe_platform_admins(user_id) values ($1)', [chef]); await as(prof); await q("select public.colombe_save_pro('Prof de maths',array['Maths',''],'Bunia','')"); await assert.rejects(q("select public.colombe_save_pro('Prof',array['']::text[],'','')"), /pro_invalid/);
const annuaire = async () => { await as(passant); return (await q('select public.colombe_pro_directory() d'))[0].d; }; assert.equal((await annuaire()).length, 0); await as(prof); await non('select public.colombe_review_pro($1,true)', [prof], /Forbidden/); await non("update public.pro_profiles set status='verified'", [], /permission denied/); await non('select public.colombe_pro_requests()', [], /Forbidden/); assert.equal(await vus(passant, 'pro_profiles'), 0);
await admin("update public.pro_profiles set status='verified'"); assert.deepEqual((await annuaire()).map(x => [x.name, x.subjects]), [['Paul', ['Maths']]]); await as(prof); await q("select public.colombe_save_pro('Prof de tout',array['Maths'],'','')"); assert.equal((await annuaire()).length, 0);
// Contact : le serveur seulement, trois par heure
await as(passant); await non("select public.colombe_receive_contact('Ana','a@b.cd','Bonjour à vous','x')", [], /permission denied/); await db.exec('reset role; set role service_role'); for (let i = 0; i < 3; i++) await q("select public.colombe_receive_contact('Ana','a@b.cd','Bonjour à vous','x')"); await assert.rejects(q("select public.colombe_receive_contact('Ana','a@b.cd','Bonjour à vous','x')"), /contact_limit/);
assert.equal(await vus(passant, 'contact_messages'), 0); assert.equal((await admin("select * from public.notices where user_id=$1 and title='Message de Ana'", [chef])).length, 3);
// Statut vidéo
await admin("insert into storage.objects values ($1,'colombe-statuts',$2),($3,'colombe-statuts',$4)", [`${passant}/v.mp4`, { mimetype: 'video/mp4', size: 15e6 }, `${passant}/s.mp3`, { mimetype: 'audio/mpeg', size: 1000 }]); await as(passant); const st = (i, k, p) => q('select public.colombe_publish_status($1,$2,$3,$4)', [u(i), k, '', p]);
await assert.rejects(st(40, 'video', `${passant}/s.mp3`), /status_file/); await assert.rejects(st(40, 'photo', `${passant}/v.mp4`), /status_file/); await assert.rejects(st(40, 'music', `${passant}/v.mp4`), /status_file/); await st(40, 'video', `${passant}/v.mp4`); await st(41, 'music', `${passant}/s.mp3`);
// Limite de l'assistant : le créateur seulement a plus
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_limite_ia.sql', import.meta.url), 'utf8')); await as(passant); await non('select public.colombe_ai_limit($1)', [passant], /permission denied/);
await db.exec('reset role; set role service_role'); assert.deepEqual((await q('select public.colombe_ai_limit($1) a, public.colombe_ai_limit($2) b', [chef, passant]))[0], { a: 300, b: 30 });
const ouverts5 = (await admin("select proname from pg_proc where pronamespace='public'::regnamespace and proname like 'colombe_%' and has_function_privilege('anon',oid,'execute') order by 1")).map(r => r.proname); assert.deepEqual(ouverts5, ouverts2);
// Nom d'utilisateur donné à chacun, modifiable, invisible pour les inconnus qui ne le connaissent pas
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_nom_utilisateur_auto.sql', import.meta.url), 'utf8'));
const lea = id(71), lui = id(72); for (const [u1, n1] of [[lea, 'Léa Kabongo'], [lui, '王']]) { await q('insert into auth.users values ($1,$2)', [u1, `${u1}@ex.com`]); await q('insert into public.profiles(id,display_name) values ($1,$2) on conflict (id) do update set display_name=excluded.display_name', [u1, n1]); }
const noms = (await q('select id, username from public.profiles where id=any($1)', [[lea, lui]])).map(x => x.username).sort(); assert.match(noms[0], /^lea\d{5}$/); assert.match(noms[1], /^membre\d{5}$/);
assert.equal((await q('select count(*)::int n from public.profiles where username is null and private.account_active(id)'))[0].n, 0);
await as(lui); const cherche = async t => (await q('select public.colombe_find_people($1) d', [t]))[0].d; assert.equal((await cherche('lea')).length, 0); assert.equal((await cherche('@' + noms[0]))[0].relation, 'stranger');
await assert.rejects(q('select public.create_direct_conversation($1)', [lea]), /request_needed/); await as(lui); assert.equal((await q("select public.colombe_request_contact($1,'Bonjour, je suis Wang') r", [lea]))[0].r, 'sent');
await as(lea); const dem = (await q('select public.colombe_contact_requests() d'))[0].d; assert.equal(dem.length, 1); await q("select public.colombe_answer_request($1,'accept')", [dem[0].id]); await as(lui); assert.ok((await q('select public.create_direct_conversation($1) c', [lea]))[0].c); await non('select private.free_username($1)', ['x'], /permission denied/);
// Liste « Personnes » : adultes qui l'ont choisi, dans les deux sens
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_personnes.sql', import.meta.url), 'utf8'));
const pays = (await q('select code from public.countries order by code limit 1'))[0].code, ann = id(96), bob = id(97), cy = id(98); for (const u1 of [ann, bob, cy]) { await q('insert into auth.users values ($1,$2)', [u1, `${u1}@ex.com`]); await q("insert into public.profiles(id,display_name) values ($1,'Personne') on conflict (id) do nothing", [u1]); }
const liste = async (p, t = '') => { await as(p); return (await q('select public.colombe_people_near($1) d', [t]))[0].d.map(x => x.id); }, place = async (p, v, a, ville = 'Bunia') => { await as(p); await q('select public.colombe_set_listing($1,$2,$3,$4)', [v, ville, pays, a]); };
await assert.rejects(place(ann, true, false), /adults_only/); await assert.rejects(place(eleve, true, true), /adults_only/); await assert.rejects(place(ann, true, true, '0812345'), /city_invalid/);
await place(cy, true, true, 'Goma'); await place(ann, true, true, 'BUNIA '); await place(bob, true, true, 'Bunia'); assert.deepEqual(await liste(ann), [bob, cy]); assert.deepEqual(await liste(ann, 'goma'), [cy]); assert.deepEqual(await liste(lea), []);
await as(ann); await non('select * from private.people_listing', [], /permission denied/); await db.exec('reset role; set role anon'); await assert.rejects(q("select public.colombe_people_near('')"), /permission denied/);
await place(bob, false, false); assert.deepEqual(await liste(ann), [cy]); assert.deepEqual(await liste(bob), []); await admin('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [cy, ann]); assert.deepEqual(await liste(ann), []);
await admin("insert into private.account_state(user_id,state) values ($1,'paused') on conflict (user_id) do update set state='paused'", [cy]).catch(async () => admin("update private.account_state set state='deleted' where user_id=$1", [cy])); assert.equal((await admin('select * from private.people_listing where user_id=$1', [cy])).length, 0);
// Numéros : trouvé par qui l'a enregistré, jamais montré, première discussion par demande
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_numeros.sql', import.meta.url), 'utf8'));
const num = '+243812345678', garder = async (p, n, t) => { await as(p); return (await q('select public.colombe_save_phone_contact($1,$2) c', [n, t]))[0].c; }, mien = async (p, t) => { await as(p); await q('select public.colombe_set_phone($1)', [t]); };
assert.deepEqual((await garder(ann, 'Bob', num)).people, []); await mien(bob, num); await as(ann); let vu = (await q('select public.colombe_phone_contacts() c'))[0].c; assert.deepEqual(vu[0].people.map(x => [x.id, x.relation]), [[bob, 'stranger']]); assert.ok(!('phone' in vu[0].people[0]));
await as(ann); await assert.rejects(q('select public.create_direct_conversation($1)', [bob]), /request_needed/); await assert.rejects(garder(bob, 'Moi', num), /phone_mine/); await assert.rejects(garder(ann, 'X', '0812'), /phone_invalid/); await assert.rejects(mien(ann, 'abc'), /phone_invalid/);
await as(lea); assert.deepEqual((await q('select public.colombe_phone_contacts() c'))[0].c, []); for (const t of ['phones', 'phone_contacts', 'phone_actions']) { await as(lea); await non(`select * from private.${t}`, [], /permission denied/); } await db.exec('reset role; set role anon'); await assert.rejects(q('select public.colombe_phone_contacts()'), /permission denied/);
await admin("insert into private.phone_actions(user_id,kind) select $1,'contact' from generate_series(1,60)", [ann]); await assert.rejects(garder(ann, 'Trop', '+243899999999'), /phone_limit/); await admin('update private.phones set verified_at=now() where user_id=$1', [bob]); await assert.rejects(mien(lea, num), /phone_taken/);
await admin('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [bob, ann]); await as(ann); assert.deepEqual((await q('select public.colombe_phone_contacts() c'))[0].c[0].people, []); await mien(bob, null); await as(bob); assert.equal((await q('select public.colombe_my_phone() n'))[0].n, null);
// Répertoire et suggestions
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_suggestions.sql', import.meta.url), 'utf8'));
const dan = "00000000-0000-0000-0000-00000000a001", eva = "00000000-0000-0000-0000-00000000a002", fay = "00000000-0000-0000-0000-00000000a003"; for (const u1 of [dan, eva, fay]) { await q('insert into auth.users values ($1,$2)', [u1, `${u1}@ex.com`]); await q("insert into public.profiles(id,display_name) values ($1,'Personne') on conflict (id) do nothing", [u1]); }
await mien(eva, '+243811111111'); await as(dan); assert.deepEqual((await q('select public.colombe_import_contacts($1::jsonb) c', [JSON.stringify([{ name: 'Eva', phone: '+243811111111' }, { name: 'Zed', phone: '+243822222222' }, { name: 'x', phone: '12' }])]))[0].c, { total: 2, found: 1 });
for (let i = 0; i < 2; i++) await q("select public.colombe_import_contacts('[{\"name\":\"a\",\"phone\":\"+243833333333\"}]')"); await assert.rejects(q("select public.colombe_import_contacts('[{\"name\":\"a\",\"phone\":\"+243833333333\"}]')"), /phone_limit/); await as(dan); await q('select public.colombe_clear_contacts()'); assert.deepEqual((await q('select public.colombe_phone_contacts() c'))[0].c, []);
const sugg = async p => { await as(p); return (await q('select public.colombe_suggestions() s'))[0].s; }, lien = async (k, titre, ...qui) => { const c = (await admin('insert into public.conversations(kind,title,created_by) values ($1,$2,$3) returning id', [k, titre, qui[0]]))[0].id; for (const x of qui) await admin('insert into public.conversation_members(conversation_id,user_id) values ($1,$2)', [c, x]); };
assert.deepEqual(await sugg(dan), []); await lien('direct', null, dan, eva); await lien('direct', null, eva, fay); assert.deepEqual(await sugg(dan), []); await place(dan, true, true); await place(fay, true, true);
let s1 = await sugg(dan); assert.deepEqual(s1.map(x => [x.id, x.reason]), [[fay, '1 ami en commun']]); await q('select public.colombe_hide_suggestion($1)', [fay]); assert.deepEqual(await sugg(dan), []);
await lien('group', 'Quartier', fay, dan, bob, eleve); s1 = await sugg(fay); assert.ok(s1.some(x => x.id === dan && x.reason === 'Dans le groupe Quartier') && s1.some(x => x.id === bob) && !s1.some(x => x.id === eleve)); assert.ok(!(await sugg(eleve)).some(x => [dan, fay, bob].includes(x.id))); assert.ok((await sugg(eleve)).every(x => x.relation === 'school'));
await as(dan); await non('select * from private.suggestion_hidden', [], /permission denied/); await db.exec('reset role; set role anon'); await assert.rejects(q('select public.colombe_suggestions()'), /permission denied/);
// Recherche par nom : ceux qui l'ont acceptée, dans les deux sens, jamais un élève
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261226_recherche_nom.sql', import.meta.url), 'utf8'));
const guy = '00000000-0000-0000-0000-00000000a004', zoe = '00000000-0000-0000-0000-00000000a005'; for (const [u1, n1] of [[guy, 'Guy Mbuyi'], [zoe, 'Zoé Kabila-Ngoy']]) { await db.exec('reset role'); await q('insert into auth.users values ($1,$2)', [u1, `${u1}@ex.com`]); await q('insert into public.profiles(id,display_name) values ($1,$2) on conflict (id) do update set display_name=excluded.display_name', [u1, n1]); }
const nomme = async (p, t) => { await as(p); return (await q('select public.colombe_find_people($1) d', [t]))[0].d.map(x => x.id); }, trouvable = async p => { await as(p); await q('select public.colombe_set_findable(true)'); };
assert.deepEqual(await nomme(guy, 'zoe'), []); await trouvable(zoe); assert.deepEqual(await nomme(guy, 'zoe'), []); await trouvable(guy);
for (const t of ['zoe', 'ZOÉ', 'kabila', 'Zoé Kabila', 'kabila zoe', 'ngoy']) assert.deepEqual(await nomme(guy, t), [zoe], t); for (const t of ['zo', 'abila', 'zoe tshala', '%%%', '___']) assert.deepEqual(await nomme(guy, t), [], t);
assert.deepEqual(await liste(guy), []); await as(guy); await assert.rejects(q('select public.create_direct_conversation($1)', [zoe]), /request_needed/); await as(eleve); await assert.rejects(q('select public.colombe_set_findable(true)'), /adults_only/); await as(guy); await assert.rejects(q('select public.colombe_set_findable(false)'), /adults_only/);
await place(zoe, false, false); assert.deepEqual(await nomme(guy, 'zoe'), []); await place(zoe, true, true); assert.deepEqual(await nomme(guy, 'zoe'), [zoe]); await admin('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)', [zoe, guy]); assert.deepEqual(await nomme(guy, 'zoe'), []);
// Journal des appels : manqué, répondu, refusé, et chacun ne voit que les siens
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_journal_appels.sql', import.meta.url), 'utf8'));
{ const fil = (await admin("select a.conversation_id c from public.conversation_members a join public.conversation_members b on b.conversation_id=a.conversation_id and b.user_id=$2 join public.conversations v on v.id=a.conversation_id and v.kind='direct' where a.user_id=$1", [dan, eva]))[0].c;
const sonne = async (k, sdp) => { await as(dan); await q('select public.colombe_ring($1,$2,$3,false,$4)', [fil, k, eva, JSON.stringify({ type: 'offer', sdp })]); }, fini = async (p, k) => { await as(p); await q('select public.colombe_call_done($1)', [k]); };
const histoire = async p => { await as(p); return (await q('select public.colombe_call_history() h'))[0].h.map(x => [x.call_id, x.mine, x.status, x.video, x.person, x.fresh]); }, manques = async p => { await as(p); return (await q('select public.colombe_missed_calls() n'))[0].n; };
await sonne('c0000001', 'v=0 m=audio'); assert.equal(await manques(eva), 0); await fini(dan, 'c0000001'); assert.equal(await manques(eva), 1); assert.deepEqual(await histoire(eva), [['c0000001', false, 'missed', false, dan, true]]); assert.deepEqual(await histoire(dan), [['c0000001', true, 'missed', false, eva, false]]);
await as(eva); await q('select public.colombe_calls_seen()'); assert.equal(await manques(eva), 0); await sonne('c0000002', 'v=0 m=video'); await fini(eva, 'c0000002'); await fini(dan, 'c0000002'); assert.ok((await histoire(dan)).some(x => x[0] === 'c0000002' && x[2] === 'answered' && x[3] === true));
await sonne('c0000003', 'v=0'); await fini(eva, 'c0000003'); await as(eva); await q("select public.colombe_call_refused('c0000003')"); assert.ok((await histoire(eva)).some(x => x[0] === 'c0000003' && x[2] === 'refused')); await as(dan); await q("select public.colombe_call_refused('c0000002')"); assert.ok((await histoire(eva)).some(x => x[0] === 'c0000002' && x[2] === 'answered'));
assert.deepEqual(await histoire(lea), []); await non('select * from private.call_log', [], /permission denied/); await db.exec('reset role; set role anon'); await assert.rejects(q('select public.colombe_call_history()'), /permission denied/); }
// L'appelant voit si l'autre téléphone sonne, et personne d'autre ne le voit
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_appel_sonne.sql', import.meta.url), 'utf8'));
{ const fil = (await admin("select a.conversation_id c from public.conversation_members a join public.conversation_members b on b.conversation_id=a.conversation_id and b.user_id=$2 join public.conversations v on v.id=a.conversation_id and v.kind='direct' where a.user_id=$1", [dan, eva]))[0].c;
const appelle = async k => { await as(dan); await q('select public.colombe_ring($1,$2,$3,false,$4)', [fil, k, eva, JSON.stringify({ type: 'offer', sdp: 'v=0' })]); }, etat = async (p, k) => { await as(p); return (await q('select public.colombe_call_progress($1) e', [k]))[0].e; };
await appelle('d0000001'); assert.deepEqual(await etat(dan, 'd0000001'), { total: 1, rang: 0, refused: 0 }); await as(lea); await q("select public.colombe_call_rang('d0000001')"); await as(dan); await q("select public.colombe_call_rang('d0000001')"); assert.equal((await etat(dan, 'd0000001')).rang, 0);
await as(eva); await q("select public.colombe_call_rang('d0000001')"); assert.equal((await etat(dan, 'd0000001')).rang, 1); assert.equal((await etat(eva, 'd0000001')).total, 0); assert.equal((await etat(lea, 'd0000001')).total, 0);
const jeton = 'e5'.repeat(32), seance = '00000000-0000-0000-0000-00000000e990'; await admin('insert into auth.sessions(id,user_id) values ($1,$2)', [seance, eva]); await as(eva, { sid: seance }); await q('select public.colombe_register_device($1)', [jeton]);
await appelle('d0000002'); await as(null); await q('select public.colombe_device_rang($1,$2)', ['f6'.repeat(32), ['d0000002']]); await q('select public.colombe_device_rang($1,$2)', ['faux', ['d0000002']]); assert.equal((await etat(dan, 'd0000002')).rang, 0); await as(null); await q('select public.colombe_device_rang($1,$2)', [jeton, ['d0000002']]); assert.equal((await etat(dan, 'd0000002')).rang, 1);
await admin('delete from auth.sessions where id=$1', [seance]); await appelle('d0000003'); await as(null); await q('select public.colombe_device_rang($1,$2)', [jeton, ['d0000003']]); assert.equal((await etat(dan, 'd0000003')).rang, 0);
await as(null); await assert.rejects(q("select public.colombe_call_progress('d0000002')"), /permission denied/); await assert.rejects(q("select public.colombe_call_rang('d0000002')"), /permission denied/); console.log('Appels : la sonnerie est confirmée'); }
// Images de l'assistant : 3 par personne, rendues si elles échouent, réservées au serveur
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_images_ia.sql', import.meta.url), 'utf8')); await as(dan); await non('select * from public.colombe_ai_image_take($1)', [dan], /permission denied/); await non('select public.colombe_ai_image_back(1)', [], /permission denied/); await non('select * from private.ai_images', [], /permission denied/);
{ const prendre = async p => { await db.exec('reset role; set role service_role'); return (await q('select * from public.colombe_ai_image_take($1)', [p]))[0]; }; const une = await prendre(dan); assert.equal(une.remaining, 2); assert.equal((await prendre(dan)).remaining, 1); assert.equal((await prendre(dan)).remaining, 0); assert.deepEqual(await prendre(dan), { id: null, remaining: -1 });
await q('select public.colombe_ai_image_back($1)', [une.id]); assert.equal((await prendre(dan)).remaining, 0); assert.equal((await prendre(eva)).remaining, 2); await admin("insert into private.ai_images(user_id) select $1 from generate_series(1,200)", [fay]); assert.equal((await prendre(eva)).remaining, -2); }
// Tâches privées : à soi seul, avec rappel, et qui se cochent à chaque fois
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_taches.sql', import.meta.url), 'utf8'));
{ await as(dan); const plus = h => new Date(Math.floor(Date.now() / 1000) * 1000 + h * 3600e3).toISOString(), ajoute = async (t, d, r = 'none', m = 60) => (await q('insert into public.my_tasks(title,due_at,repeat,remind_minutes) values ($1,$2,$3,$4) returning id, user_id', [t, d, r, m]))[0]; const a = await ajoute('Réviser', plus(5)); assert.equal(a.user_id, dan); const b = await ajoute('Médicament', plus(-24 * 40 + 3), 'daily', 0); await ajoute('Sans rappel', plus(5), 'none', null);
const rappels = async u => (await admin("select title,body,at from private.reminders($1) where key like 'tache:%'", [u])); let r = await rappels(dan); assert.equal(r.filter(x => x.body === 'Réviser').length, 1); assert.equal(r.find(x => x.body === 'Réviser').title, 'Dans 1 heure'); assert.equal(r.filter(x => x.body === 'Médicament').length, 8); assert.ok(Math.abs(new Date(r.find(x => x.body === 'Médicament').at) - new Date(plus(3))) < 2000); assert.ok(!r.some(x => x.body === 'Sans rappel')); assert.equal((await rappels(eva)).length, 0);
await as(dan); await q('update public.my_tasks set done = array[due_at] where id=$1', [a.id]); assert.ok(!(await rappels(dan)).some(x => x.body === 'Réviser')); await as(eva); assert.equal((await q('select * from public.my_tasks')).length, 0); assert.equal((await q("update public.my_tasks set title='x' where id=$1 returning id", [b.id])).length, 0); await assert.rejects(q('insert into public.my_tasks(user_id,title,due_at) values ($1,$2,now())', [dan, 'Pour toi']), /row-level security/); await assert.rejects(q("insert into public.my_tasks(title,due_at) values ('  ',now())"), /check/); await db.exec('reset role; set role anon'); await assert.rejects(q('select * from public.my_tasks'), /permission denied/); }
// La journée d'école : la bonne personne, les bonnes heures, et rien les jours sans cours
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_journee.sql', import.meta.url), 'utf8'));
{ const E = id(80), dir = '00000000-0000-0000-0000-00000000b001', prof = '00000000-0000-0000-0000-00000000b002', elv = '00000000-0000-0000-0000-00000000b003', autre = '00000000-0000-0000-0000-00000000b004', mere = '00000000-0000-0000-0000-00000000b005';
for (const u of [dir, prof, elv, autre, mere]) { await admin('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await admin("insert into public.profiles(id,display_name) values ($1,'X') on conflict (id) do nothing", [u]); }
const an = "00000000-0000-0000-0000-00000000c001", cA = '00000000-0000-0000-0000-00000000c002', cB = '00000000-0000-0000-0000-00000000c003';
await admin("insert into public.schools(id,country_code,name,timezone) values ($1,'CD','École Cloche','Africa/Lubumbashi')", [E]); await admin("insert into public.school_years(id,school_id,name,starts_on,ends_on) values ($1,$2,'An',current_date-60,current_date+200)", [an, E]);
await admin("insert into public.school_classes(id,school_id,year_id,name) values ($1,$3,$4,'6e A'),($2,$3,$4,'Petite section')", [cA, cB, E, an]); for (const [u, r] of [[dir, 'admin'], [prof, 'teacher'], [elv, 'student'], [autre, 'student']]) await admin('insert into public.school_memberships(school_id,user_id,role) values ($1,$2,$3)', [E, u, r]);
await admin('insert into public.school_enrollments values ($1,$2,$3),($1,$4,$5)', [E, cA, elv, cB, autre]); await admin("insert into public.school_parent_links(parent_id,school_id,student_id,child_name,relation,status) values ($1,$2,$3,'Junior','mother','accepted')", [mere, E, autre]);
const jours = async (u, n = 1) => { await as(u); return (await q('select public.colombe_school_days(current_date, $1) d', [n]))[0].d; };
assert.deepEqual(await jours(elv), []); const abo = async () => { const plan = (await admin('select id from public.school_plans limit 1'))[0]?.id; return plan; };
const colonnes = (await admin("select column_name c from information_schema.columns where table_name='school_subscriptions' and table_schema='public'")).map(x => x.c); await admin(`insert into public.school_subscriptions(school_id${colonnes.includes('plan_id') ? ',plan_id' : ''},status,valid_until) values ($1${colonnes.includes('plan_id') ? ',' + ((await abo()) ? `'${await abo()}'` : 'null') : ''},'trial',now()+interval '30 days') on conflict (school_id) do update set status='trial', valid_until=excluded.valid_until`, [E]);
const regle = "insert into public.school_hours(school_id,class_id,weekdays,starts,break_starts,break_ends,ends) values ($1,$2,$3,$4,$5,$6,$7)", tous = [1, 2, 3, 4, 5, 6, 7];
await as(elv); await assert.rejects(q(regle, [E, null, tous, '07:30', '10:00', '10:30', '12:30']), /row-level/); await as(prof); await assert.rejects(q(regle, [E, null, tous, '07:30', '10:00', '10:30', '12:30']), /row-level/); await as(dir); await assert.rejects(q(regle, [E, null, tous, '07:30', '10:00', '10:30', '12:30']), /row-level/);
await as(dir, A2); await q(regle, [E, null, tous, '07:30', '10:00', '10:30', '12:30']); await q(regle, [E, cB, tous, '08:00', null, null, '11:30']); await assert.rejects(q(regle, [E, null, [2], '09:00', null, null, '10:00']), /hours_overlap/); await assert.rejects(q(regle, [E, cA, [1], '07:30', '13:00', '13:30', '12:30']), /check/); await assert.rejects(q(regle, [E, cA, [8], '07:30', null, null, '12:30']), /check/);
const h = t => new Date(t).toISOString().slice(11, 16); let d = (await jours(elv))[0]; assert.deepEqual([d.klass, d.role, h(d.starts), h(d.break_starts), h(d.break_ends), h(d.ends), d.off], ['6e A', 'student', '05:30', '08:00', '08:30', '10:30', null]);
d = (await jours(mere))[0]; assert.deepEqual([d.child, d.role, h(d.starts), d.break_starts], ['Junior', 'parent', '06:00', null]); assert.deepEqual(await jours(lea), []); assert.equal((await jours(elv, 500)).length, 62); assert.equal((await jours(prof))[0].role, 'teacher');
const cloches = async u => (await admin("select key,title,body,at from private.reminders($1) where kind='bells' order by at", [u])); const sons = new Set((await cloches(elv)).map(x => x.key.split(':')[3])); assert.deepEqual([...sons].sort(), ['debut', 'fin', 'pause', 'reprise']); assert.deepEqual([...new Set((await cloches(mere)).map(x => x.key.split(':')[3]))].sort(), ['debut', 'fin']); assert.equal((await cloches(dir)).length, 0); assert.equal((await cloches(lea)).length, 0); assert.ok((await cloches(elv)).length <= 8);
await as(dir, A2); await q("insert into public.school_days_off(school_id,name,starts_on,ends_on) values ($1,'Noël',current_date-1,current_date+3)", [E]); assert.equal((await jours(elv))[0].off, 'Noël'); assert.equal((await cloches(elv)).length, 0); await as(elv); assert.equal((await q('select * from public.school_hours')).length, 2); assert.equal((await q('delete from public.school_days_off returning id')).length, 0); await as(lea); assert.equal((await q('select * from public.school_hours')).length, 0);
await as(elv); await q("select public.colombe_set_notice_prefs('{bells}')"); await assert.rejects(q("select public.colombe_set_notice_prefs('{tout}')"), /check/);
// Le temps : fermé tant que les conditions ne sont pas acceptées, puis un seul appel par ville
await as(elv); assert.ok((await q('select * from public.weather_places')).length > 60); await assert.rejects(q("select public.colombe_weather_take('bunia')"), /permission denied/); await db.exec('reset role; set role service_role'); const temps = async p => (await q('select public.colombe_weather_take($1) t', [p]))[0].t; assert.deepEqual(await temps('bunia'), { off: true }); await admin('update private.weather_switch set enabled=true'); await db.exec('reset role; set role service_role');
assert.equal((await temps('bunia')).refresh, true); assert.equal((await temps('bunia')).refresh, false); assert.deepEqual(await temps('nulle'), { unknown: true }); await q("select public.colombe_weather_keep('bunia','[{\"c\":24}]',now(),'x')"); assert.equal((await temps('bunia')).hours[0].c, 24); const fin = (await admin("select expires_at - now() > interval '2 hours 59 minutes' ok from private.weather_cache where place='bunia'"))[0].ok; assert.equal(fin, true); await db.exec('reset role; set role anon'); await assert.rejects(q('select public.colombe_school_days(current_date)'), /permission denied/); console.log('Journée d’école et météo : bonnes heures, bonnes personnes'); }
// Réagir : tous les emojis, et rien d'autre
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_emojis.sql', import.meta.url), 'utf8'));
{ const tous = JSON.parse(await readFile(new URL('../../assets/emojis/emojis.json', import.meta.url), 'utf8')).flatMap(g => g.emojis.flatMap(e => [e[0], ...(e[3] ?? [])]));
const regle = (await admin("select pg_get_constraintdef(oid) d from pg_constraint where conname='message_reactions_emoji_check'"))[0].d.replace(/^CHECK /, ''); const refus = async l => (await admin(`select emoji from unnest($1::text[]) emoji where not ${regle}`, [l])).map(x => x.emoji);
assert.deepEqual(await refus(tous), []); assert.ok(tous.length > 3500); const mauvais = ['', 'a', '<b>', '1', '👍a', 'мир', 'نعم', ' ', '👍 ', '\u200d', '\ufe0f', '👍'.repeat(13), 'あ']; assert.deepEqual((await refus(mauvais)).sort(), mauvais.sort()); console.log(`Réactions : ${tous.length} emojis acceptés, tout le reste refusé`); }
// Communautés : annonces, codes, élèves protégés, aucun contact entre inconnus
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_communautes.sql', import.meta.url), 'utf8'));
{ const u = i => `00000000-0000-0000-0000-0000000d00${String(i).padStart(2, '0')}`, [chef, aide, noe, ines, eleve, prof] = [1, 2, 3, 4, 5, 6].map(u), Z = u(20);
for (const x of [chef, aide, noe, ines, eleve, prof]) { await admin('insert into auth.users values ($1,$2)', [x, x + '@ex.com']); await admin("insert into public.profiles(id,display_name) values ($1,$2) on conflict (id) do update set display_name=excluded.display_name", [x, 'P' + x.slice(-2)]); }
await admin("insert into public.schools(id,country_code,name,timezone) values ($1,'CD','École Commune','Africa/Kinshasa')", [Z]); await admin("insert into public.school_memberships(school_id,user_id,role) values ($1,$2,'student'),($1,$3,'teacher')", [Z, eleve, prof]);
const un = async (sql, p) => (await q(`select ${sql} r`, p))[0].r, interdit = async (sql, p, e = /community_forbidden/) => assert.rejects(q(`select ${sql}`, p), e);
await as(eleve); await interdit("public.colombe_community_create('Club','','🎉',1)", [], /community_pupil/); await as(noe); await interdit("public.colombe_community_create('Club','','🎉',1,$1)", [Z]); await interdit("public.colombe_community_create('Club','','<b>',1)", [], /check/);
await as(chef); const c = await un("public.colombe_community_create('Quartier Mudzi','Entraide','🌿',2)"); let [k] = await un('public.colombe_communities()'); assert.equal(k.role, 'owner'); assert.match(k.code, /^[A-HJKMNP-Z2-9]{10}$/); const annonce = k.announce;
await as(noe); assert.deepEqual(await un('public.colombe_communities()'), []); assert.equal(await un("public.colombe_community_join('MAUVAIS')"), 'unknown'); const vu = await un('public.colombe_community_look($1)', [k.code.toLowerCase()]); assert.equal(vu.name, 'Quartier Mudzi'); assert.equal('code' in vu, false); assert.equal(await un('public.colombe_community_join($1)', [k.code]), 'waiting'); await interdit('public.colombe_community_people($1)', [c]);
await as(eleve); assert.equal((await un('public.colombe_community_look($1)', [k.code])).allowed, false); assert.equal(await un('public.colombe_community_join($1)', [k.code]), 'forbidden');
await as(chef); assert.equal((await un('public.colombe_community_people($1)', [c])).requests.length, 1); await q('select public.colombe_community_answer($1,$2,true)', [c, noe]); assert.equal((await admin("select count(*)::int n from private.community_requests"))[0].n, 0);
await q("select public.colombe_community_update($1,'Quartier Mudzi','Entraide','Respect.','🌿',2,false)", [c]); await as(ines); assert.equal(await un('public.colombe_community_join($1)', [k.code]), 'joined');
// Dans la même communauté, deux inconnus restent des inconnus
await as(noe); assert.equal((await q('select * from public.profiles where id=$1', [ines])).length, 0); assert.deepEqual((await q('select user_id from public.conversation_members where conversation_id=$1', [annonce])).map(x => x.user_id), [noe]); assert.equal((await admin('select private.are_contacts($1,$2) a', [noe, ines]))[0].a, false);
await as(noe); await assert.rejects(q('select public.colombe_send_message($1,$2,$3)', [annonce, cid(), 'coucou']), /announcements_only/); assert.equal(await un('public.colombe_can_post($1)', [annonce]), false); await as(chef); await q('select public.colombe_send_message($1,$2,$3)', [annonce, cid(), 'Bienvenue']); await as(ines); assert.equal((await q('select body from public.messages where conversation_id=$1', [annonce]))[0].body, 'Bienvenue');
for (const t of ['communities', 'community_members', 'community_groups', 'community_events', 'community_event_answers']) await assert.rejects(q(`select * from public.${t}`), /permission denied/);
// Groupes : ouvert ou fermé
await as(chef); const g1 = await un("public.colombe_community_group($1,'Entraide',true)", [c]), g2 = await un("public.colombe_community_group($1,'Comité',false)", [c]); await as(noe); await interdit("public.colombe_community_group($1,'Pirate',true)", [c]); await q('select public.colombe_community_enter($1)', [g1]); await interdit('public.colombe_community_enter($1)', [g2]); k = (await un('public.colombe_communities()'))[0]; assert.deepEqual(k.groups.map(x => [x.title, x.open, x.joined]), [['Entraide', true, true], ['Comité', false, false]]); assert.equal(k.code, null); await as(eleve); await interdit('public.colombe_community_enter($1)', [g1]);
await as(chef); await q('select public.colombe_community_unlink($1)', [g2]); await q('select public.colombe_community_link($1,$2,false)', [c, g2]); await as(noe); await interdit('public.colombe_community_link($1,$2,true)', [c, g1]);
// Événements, réponses, calendrier et rappel
await as(noe); await interdit("public.colombe_community_event($1,'Fête','','',now()+interval '2 days')", [c]); await as(chef); await interdit("public.colombe_community_event($1,'Fête','','',now()-interval '1 day')", [c], /event_date/); const ev = await un("public.colombe_community_event($1,'Salongo','Rond-point','Balais',now()+interval '2 days')", [c]);
await as(noe); await q("select public.colombe_community_going($1,'yes')", [ev]); await assert.rejects(q("select public.colombe_community_going($1,'peut-être')", [ev]), /check/); k = (await un('public.colombe_communities()'))[0]; assert.deepEqual([k.events[0].yes, k.events[0].mine], [2, 'yes']); assert.equal((await un("public.colombe_community_calendar(now(),now()+interval '5 days')")).length, 1); assert.equal((await admin("select count(*)::int n from private.reminders($1) where key like 'communaute:%'", [noe]))[0].n, 1); assert.equal((await admin("select count(*)::int n from private.reminders($1) where key like 'communaute:%'", [ines]))[0].n, 0);
await as(ines); await q("select public.colombe_community_going($1,'no')", [ev]); assert.equal((await un("public.colombe_community_calendar(now(),now()+interval '5 days')")).length, 0); await as(eleve); await interdit("public.colombe_community_going($1,'yes')", [ev]); await as(noe); await interdit('public.colombe_community_event_remove($1)', [ev]);
// Rôles : le propriétaire décide, un départ ne laisse jamais la communauté seule
await as(noe); await interdit("public.colombe_community_set_role($1,$2,'admin')", [c, noe]); await as(chef); await q("select public.colombe_community_set_role($1,$2,'admin')", [c, ines]); await as(ines); await interdit("public.colombe_community_set_role($1,$2,'remove')", [c, chef]); await interdit("public.colombe_community_set_role($1,$2,'admin')", [c, noe]); await interdit('public.colombe_community_delete($1)', [c]); await q("select public.colombe_community_set_role($1,$2,'remove')", [c, noe]);
await as(noe); assert.equal((await q('select * from public.messages where conversation_id=$1', [annonce])).length, 0); assert.equal((await un('public.colombe_communities()')).length, 0);
await as(chef); await q('select public.colombe_community_leave($1)', [c]); assert.equal((await admin('select role from public.community_members where community_id=$1 and user_id=$2', [c, ines]))[0].role, 'owner'); await as(ines); await q('select public.colombe_group_remove($1,$2)', [annonce, ines]); assert.equal((await admin('select count(*)::int n from public.communities'))[0].n, 0); assert.equal((await admin('select count(*)::int n from public.conversations where id = any($1)', [[annonce]]))[0].n, 0); assert.equal((await admin('select count(*)::int n from public.conversations where id = any($1)', [[g1, g2]]))[0].n, 2);
// Une communauté d'école accueille ses élèves, mais un élève ne la dirige pas
await as(prof); const e1 = await un("public.colombe_community_create('École Commune','','🏫',0,$1)", [Z]); const code = (await un('public.colombe_communities()'))[0].code; assert.equal(await un('public.colombe_community_add($1,$2)', [e1, [eleve, noe]]), 1); await interdit("public.colombe_community_set_role($1,$2,'admin')", [e1, eleve], /community_pupil/);
await as(noe); await admin('delete from private.community_tries'); await as(noe); for (let i = 0; i < 10; i++) await q("select public.colombe_community_look('RIEN')"); assert.equal(await un('public.colombe_community_look($1)', [code]), null); await db.exec('reset role; set role anon'); await assert.rejects(q('select public.colombe_communities()'), /permission denied/); console.log('Communautés : annonces, groupes, événements, codes et élèves protégés'); }
// Mémoire de COLOMBE IA : écrite par le serveur, lue et effacée par la personne seulement
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_memoire_ia.sql', import.meta.url), 'utf8'));
{ await db.exec('reset role; set role service_role'); const ch = (await q("insert into public.ai_chats(user_id,title) values ($1,'Les fractions') returning id", [dan]))[0].id; await q("insert into public.ai_messages(chat_id,user_id,role,body) values ($1,$2,'user','C’est quoi 1/2 ?')", [ch, dan]); await q("insert into public.ai_memory(user_id,notes) values ($1,'Étudie les fractions')", [dan]);
const voit = async (p, t) => { await as(p); return (await q(`select * from public.${t}`)).length; }; for (const t of ['ai_chats', 'ai_messages', 'ai_memory']) { assert.equal(await voit(dan, t), 1, t); assert.equal(await voit(eva, t), 0, t); }
await as(eva); assert.equal((await q('delete from public.ai_chats where id=$1 returning id', [ch])).length, 0); await as(dan); await non("insert into public.ai_chats(user_id,title) values ($1,'x')", [dan], /permission denied/); await non("insert into public.ai_messages(chat_id,user_id,role,body) values ($1,$2,'assistant','faux')", [ch, dan], /permission denied/); await non("update public.ai_memory set notes='x'", [], /permission denied/);
await q("select public.colombe_ai_keep_voice($1)", ['On a revu les fractions ensemble, tu as trouvé la moitié de dix.']); await q("select public.colombe_ai_keep_voice('Oui ?')"); assert.equal(await voit(dan, 'ai_chats'), 2); await q('select public.colombe_ai_remember(false)'); await q("select public.colombe_ai_keep_voice($1)", ['Une autre conversation assez longue pour être gardée.']); assert.equal(await voit(dan, 'ai_chats'), 2);
await q('select public.colombe_ai_forget()'); assert.equal(await voit(dan, 'ai_messages'), 0); assert.deepEqual((await q('select enabled, notes from public.ai_memory'))[0], { enabled: false, notes: '' }); await as(eva); await q('select public.colombe_ai_remember(true)'); await db.exec('reset role; set role anon'); await assert.rejects(q('select * from public.ai_chats'), /permission denied/); await assert.rejects(q('select public.colombe_ai_forget()'), /permission denied/);
await admin("insert into private.account_state(user_id,state) values ($1,'active') on conflict (user_id) do nothing", [eva]); await admin("update private.account_state set state='deleted' where user_id=$1", [eva]); assert.equal((await admin('select * from public.ai_memory where user_id=$1', [eva])).length, 0); }
// Recherches sur Internet : 3 par personne, 100 pour toute l'application
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261227_recherche_ia.sql', import.meta.url), 'utf8')); await as(dan); await non('select * from public.colombe_ai_search_take($1)', [dan], /permission denied/); await non('select public.colombe_ai_search_back(1)', [], /permission denied/); await non('select * from private.ai_searches', [], /permission denied/);
{ const prendre = async p => { await db.exec('reset role; set role service_role'); return (await q('select * from public.colombe_ai_search_take($1)', [p]))[0]; }; const une = await prendre(dan); assert.equal(une.remaining, 2); await prendre(dan); assert.equal((await prendre(dan)).remaining, 0); assert.deepEqual(await prendre(dan), { id: null, remaining: -1 }); await q('select public.colombe_ai_search_back($1)', [une.id]); assert.equal((await prendre(dan)).remaining, 0); await admin('insert into private.ai_searches(user_id) select $1 from generate_series(1,97)', [fay]); assert.equal((await prendre(guy)).remaining, -2); }
console.log('Félicitations, discipline, maternelle, Profil Pro et contact : chacun ne voit que ce qui le concerne'); }
// L'IA du projet : recherche par le sens et par les mots, réservée au serveur et à la direction
{ await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_projet_ia.sql', import.meta.url), 'utf8')); const patron = id(91); await admin('insert into auth.users values ($1,$2)', [patron, 'patron@ex.com']); await admin('insert into public.profiles(id,display_name) values ($1,$2) on conflict (id) do nothing', [patron, 'Patron']); await admin('insert into private.colombe_platform_admins(user_id) values ($1)', [patron]);
const serveur = async (s, p) => { await db.exec('reset role; set role service_role'); return q(s, p); }; const v = n => JSON.stringify(Array.from({ length: 384 }, (_, i) => i === n ? 1 : 0)); const morceau = (title, body, start = 1) => ({ start, end: start + 4, title, body });
const met = (chemin, langue, empreinte, morceaux, repo = '12kiss/Me') => serveur('select public.colombe_rag_put($1,$2,$3,$4,$5,$6) f', [repo, chemin, langue, empreinte, 'abc1234567', JSON.stringify(morceaux)]);
assert.equal((await serveur("select public.colombe_rag_known('pirate/Me','refs/heads/main') k"))[0].k, null); assert.equal((await serveur("select public.colombe_rag_known('12kiss/Me','refs/heads/autre') k"))[0].k, null); await assert.rejects(met('a.py', 'Python', 'empreinte1', [morceau('a', 'b')], 'pirate/Me'), /rag_repo/);
await met('lib/chat.dart', 'Dart', 'empreinte1', [morceau('class ChatPage', 'void sendMessage() {}'), morceau('class ChatPage', 'Widget build() => Text()', 6)]); await met('base.sql', 'SQL', 'empreinte2', [morceau('create table messages', '-- Les élèves mineurs sont protégés')]);
assert.deepEqual((await serveur("select public.colombe_rag_known('12kiss/Me','refs/heads/main') k"))[0].k, { 'lib/chat.dart': 'empreinte1', 'base.sql': 'empreinte2' });
const attente = await serveur('select * from public.colombe_rag_pending(10)'); assert.equal(attente.length, 3); const rows = attente.map(x => ({ id: String(x.id), hash: x.hash, v: v(x.content.includes('sendMessage') ? 0 : x.content.includes('build') ? 1 : 2) })); assert.equal((await serveur('select public.colombe_rag_vectors($1) n', [JSON.stringify(rows)]))[0].n, 0);
const cherche = async (t, n) => (await serveur('select * from public.colombe_rag_search($1,$2,5)', [t, v(n)])).map(x => x.path + ':' + x.start_line);
assert.equal((await cherche('où est sendMessage ?', 1))[0], 'lib/chat.dart:1'); assert.equal((await cherche('zzz', 1))[0], 'lib/chat.dart:6'); assert.equal((await cherche('protection des eleves', 5))[0], 'base.sql:1'); assert.equal((await cherche("le la de '; drop table x | & !", 2))[0], 'base.sql:1');
await met('lib/chat.dart', 'Dart', 'empreinte3', [morceau('class ChatPage', 'void sendMessage() {}', 3), morceau('class ChatPage', 'nouveau texte', 9)]); assert.deepEqual((await serveur('select * from public.colombe_rag_pending(10)')).map(x => x.content), ['class ChatPage\nnouveau texte']);
await assert.rejects(serveur("select public.colombe_rag_keep('12kiss/Me','{}','c')"), /rag_too_few/); assert.equal((await serveur("select public.colombe_rag_keep('12kiss/Me',array['base.sql'],'def') n"))[0].n, 1); await met('Notes.pdf', 'Document', 'empreinte4', [morceau('Notes', 'Réunion du lundi')], 'documents');
await as(patron); await non('select public.colombe_rag_status()', [], /Forbidden/); await as(patron, { aal: 'aal2' }); const etat = (await q('select public.colombe_rag_status() s'))[0].s; assert.deepEqual([etat.files, etat.chunks, etat.pending, etat.languages.map(l => l.name), etat.documents.length], [1, 2, 1, ['SQL'], 1]); await non("select public.colombe_rag_pending(1)", [], /permission denied/); await non('select * from private.rag_chunks', [], /permission denied/); await q('select public.colombe_rag_document_remove($1)', [etat.documents[0].id]); assert.equal((await q('select public.colombe_rag_status() s'))[0].s.documents.length, 0);
await as(ali, { aal: 'aal2' }); await non('select public.colombe_rag_status()', [], /Forbidden/); await non("select * from public.colombe_rag_search('x','[1]',5)", [], /permission denied/); await as(null); await non('select public.colombe_rag_status()', [], /permission denied/); console.log('IA du projet : recherche hybride, vecteurs gardés, réservée à la direction'); }
// Photo d'école : privée, demandée à l'élève, gardée sur le bulletin
{ await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_projet_ia_github.sql', import.meta.url), 'utf8')); await db.exec(await readFile(new URL('../../backend/migrations/20261228_photo_ecole.sql', import.meta.url), 'utf8'));
const [dir, el, el2, pa, etr] = ['f1', 'f2', 'f3', 'f4', 'f5'].map(id), E = id('f6'), C = id('f7'), T = id('f8'), Y = id('f9'); for (const u of [dir, el, el2, pa, etr]) { await admin('insert into auth.users values ($1,$2)', [u, u + '@ex.com']); await admin('insert into public.profiles(id) values ($1) on conflict (id) do nothing', [u]); }
await admin("insert into public.schools(id,name,country_code) values ($1,'École Photo','CD')", [E]); await admin("insert into public.school_memberships(school_id,user_id,role) values ($1,$2,'admin'),($1,$3,'student'),($1,$4,'student') on conflict do nothing", [E, dir, el, el2]);
await admin("insert into public.school_years(id,school_id,name,starts_on,ends_on) values ($1,$2,'2026','2026-09-01','2027-07-01')", [Y, E]); await admin("insert into public.school_terms(id,school_id,year_id,name,starts_on,ends_on) values ($1,$2,$3,'T1','2026-09-01','2026-12-31')", [T, E, Y]); await admin("insert into public.school_classes(id,school_id,year_id,name) values ($1,$2,$3,'6e')", [C, E, Y]); await admin('insert into public.school_enrollments(school_id,class_id,user_id) values ($1,$2,$3)', [E, C, el]);
await admin("insert into public.school_parent_links(school_id,parent_id,student_id,child_name,child_class,relation,status) values ($1,$2,$3,'Enfant','6e','father','accepted')", [E, pa, el]);
await db.exec('reset role; grant insert, delete on storage.objects to authenticated'); const voie = (e, n) => `${E}/${e}/${n}.jpg`; const depose = p => q("insert into storage.objects(name,bucket_id) values ($1,'school-photos')", [p]); const voit = async () => (await q("select name from storage.objects where bucket_id='school-photos'")).length;
await admin(`insert into public.school_report_cards(school_id,class_id,student_id,term_id,summary,published,validated_by,validated_at) values ($1,$2,$3,$4,'x',true,$5,now())`, [E, C, el, T, dir]);
const regles = (await admin("select policyname from pg_policies where schemaname='storage' and policyname='members upload their own profile photo'")).length; assert.equal(regles, 1); await db.exec('drop policy "members upload their own profile photo" on storage.objects; drop policy "members read private COLOMBE files" on storage.objects; drop policy "members delete their own profile photo" on storage.objects');
await as(etr); await non("insert into storage.objects(name,bucket_id) values ($1,'school-photos')", [voie(el, 1000000001)], /row-level/); await as(el2); await non("insert into storage.objects(name,bucket_id) values ($1,'school-photos')", [voie(el, 1000000001)], /row-level/); await as(el); await non("insert into storage.objects(name,bucket_id) values ($1,'school-photos')", [`${E}/${el}/../x.jpg`], /row-level/); await depose(voie(el, 1000000001)); await non('select public.colombe_school_photo($1)', [voie(el, 1000000009)], /photo_missing/); assert.equal((await q('select public.colombe_school_photo($1) o', [voie(el, 1000000001)]))[0].o, null);
assert.equal((await admin('select photo_path p from public.school_report_cards where student_id=$1', [el]))[0].p, voie(el, 1000000001));
await as(el2); assert.equal(await voit(), 0); assert.equal((await q('select * from public.school_photos')).length, 0); await as(etr); assert.equal(await voit(), 0); await as(pa); assert.equal(await voit(), 1); await as(dir); assert.equal(await voit(), 0); await as(dir, { aal: 'aal2' }); assert.equal(await voit(), 1); await non('update public.school_photos set path=path', [], /permission denied/);
// Une nouvelle photo : l'ancienne reste, car un bulletin s'en sert
await as(pa); await depose(voie(el, 1000000002)); assert.equal((await q('select public.colombe_school_photo($1) o', [voie(el, 1000000002)]))[0].o, null); assert.equal((await q("delete from storage.objects where name=$1 returning name", [voie(el, 1000000001)])).length, 0); await as(el); await depose(voie(el, 1000000003)); assert.equal((await q('select public.colombe_school_photo($1) o', [voie(el, 1000000003)]))[0].o, voie(el, 1000000002)); assert.equal((await q("delete from storage.objects where name=$1 returning name", [voie(el, 1000000002)])).length, 1);
await as(dir, { aal: 'aal2' }); await q('select public.colombe_publish_report($1,$2,$3,$4)', [E, C, el, T]); assert.equal((await admin('select photo_path p from public.school_report_cards where student_id=$1', [el]))[0].p, voie(el, 1000000003));
await as(el); await non('select * from public.colombe_purge_school_photos($1)', [el], /permission denied/); await db.exec('reset role; set role service_role'); assert.equal((await q('select * from public.colombe_purge_school_photos($1)', [el])).length, 2); assert.equal((await admin('select count(*)::int n from public.school_photos'))[0].n, 0); assert.equal((await admin('select photo_path p from public.school_report_cards where student_id=$1', [el]))[0].p, null);
await as(null); await non('select public.colombe_school_photo($1)', [voie(el, 1000000003)], /permission denied/); console.log('Photo d’école : privée, obligatoire pour le bulletin, effacée avec le compte'); }
// Deux millions de comptes, tableau en direct, tarif payé et GIF
{ await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_direct_paiement_gif.sql', import.meta.url), 'utf8')); const E = id('f6'), dir = id('f1'), el = id('f2'), pa = id('f4');
await db.exec('create trigger limite before insert on auth.users for each row execute function private.enforce_colombe_user_limit()'); await admin('insert into auth.users values ($1,$2)', [id('e1'), 'e1@ex.com']); await admin('update private.app_settings set max_accounts=1'); await non('insert into auth.users values ($1,$2)', [id('e2'), 'e2@ex.com'], /colombe_full/); await admin('update private.app_settings set max_accounts=2000000'); await as(el); await non('select * from private.app_settings', [], /permission denied/);
await admin("update public.schools set levels=array['university'] where id=$1", [E]); await admin("insert into private.account_state(user_id,state,country_code) values ($1,'active','CD') on conflict (user_id) do update set country_code='CD', state='active'", [el]);
await as(null); const st = (await q('select public.colombe_public_stats() s'))[0].s; assert.ok(st.accounts > 5); assert.ok(st.students >= 2); assert.ok(st.by_country.some(c => c.code === 'CD' && c.n >= 1)); assert.equal(st.growth.length, 30); assert.equal(st.growth[29].n >= st.growth[0].n, true); assert.ok(!JSON.stringify(st).includes(el) && !JSON.stringify(st).includes('École Photo')); await non('select private.compute_live_stats()', [], /permission denied/); assert.equal((await q('select public.colombe_public_stats() s'))[0].s.at, st.at);
const plan = (await admin("insert into public.school_plans(name,currency,amount_minor,period_days,enabled) values ('Complet','USD',2500,30,true) returning id"))[0].id; await as(el); await non("select public.colombe_request_payment($1,$2,'mpesa')", [E, plan], /Forbidden/); await as(dir, { aal: 'aal2' }); const pay = (await q("select public.colombe_request_payment($1,$2,'mpesa') p", [E, plan]))[0].p; await non("select public.colombe_payment_open($1,'ORDRE123')", [pay], /permission denied/); await non("select public.colombe_payment_settle('ORDRE123','paid',2500,'USD')", [], /permission denied/);
const srv = async (s, p) => { await db.exec('reset role; set role service_role'); return q(s, p); }; await srv("select public.colombe_payment_open($1,'ORDRE123')", [pay]); await assert.rejects(srv("select public.colombe_payment_open($1,'ORDRE999')", [pay]), /payment_not_pending/); await assert.rejects(srv("select public.colombe_payment_settle('ORDRE123','paid',100,'USD')"), /payment_mismatch/); await assert.rejects(srv("select public.colombe_payment_settle('ORDRE123','paid',2500,'CDF')"), /payment_mismatch/); await assert.rejects(srv("select public.colombe_payment_settle('AUTRE','paid',2500,'USD')"), /payment_unknown/);
assert.equal((await srv("select public.colombe_payment_settle('ORDRE123','paid',2500,'USD') r"))[0].r, 'confirmed'); assert.equal((await srv("select public.colombe_payment_settle('ORDRE123','paid',2500,'USD') r"))[0].r, 'confirmed'); const jours = async () => Math.round((await admin('select extract(epoch from valid_until-now())/86400 j from public.school_subscriptions where school_id=$1', [E]))[0].j); assert.equal(await jours(), 30);
await as(dir, { aal: 'aal2' }); const pay2 = (await q("select public.colombe_request_payment($1,$2,'card') p", [E, plan]))[0].p; await srv("select public.colombe_payment_open($1,'ORDRE124')", [pay2]); await srv("select public.colombe_payment_settle('ORDRE124','paid',2500,'USD')"); assert.equal(await jours(), 60); await as(dir, { aal: 'aal2' }); const pay3 = (await q("select public.colombe_request_payment($1,$2,'card') p", [E, plan]))[0].p; await srv("select public.colombe_payment_open($1,'ORDRE125')", [pay3]); assert.equal((await srv("select public.colombe_payment_settle('ORDRE125','failed',null,null) r"))[0].r, 'failed'); assert.equal((await srv("select public.colombe_payment_settle('ORDRE125','paid',2500,'USD') r"))[0].r, 'failed'); assert.equal(await jours(), 60);
const salon = (await admin("insert into public.conversations(kind,title,created_by) values ('group','GIF',$1) returning id", [el]))[0].id; await admin('insert into public.conversation_members(conversation_id,user_id) values ($1,$2)', [salon, el]); await as(el); const gif = c => q('select public.colombe_send_gif($1,$2,$3,$4) m', [salon, cid(), c, 'Bravo']); await gif('colombe:bravo'); await gif('monde:1f600'); await gif('monde:2764_fe0f_200d_1f525'); for (const c of ['https://x.y/z.gif', 'colombe:../x', 'monde:1f600;', '']) await assert.rejects(gif(c), /gif_invalid/); assert.deepEqual((await q('select media from public.messages where conversation_id=$1 order by created_at limit 1', [salon]))[0].media, { kind: 'gif', code: 'colombe:bravo' }); await as(pa); await assert.rejects(gif('colombe:bravo'), /Not authorized/); await as(null); await assert.rejects(gif('colombe:bravo'), /permission denied/); console.log('Deux millions de comptes, tableau en direct sans nom, tarif payé une seule fois, GIF contrôlés'); }
// Université : facultés, cours, progression, canal, permissions, bibliothèque et journal scellé
{ await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_universite.sql', import.meta.url), 'utf8'));
const u = i => `00000000-0000-0000-0000-0000000e00${String(i).padStart(2, '0')}`, [dir, prof, prof2, el, el2, pa, etr, S, Y, C1, C2, M1] = Array.from({ length: 12 }, (_, i) => u(i + 1));
await db.exec('alter table auth.users disable trigger user');
for (const x of [dir, prof, prof2, el, el2, pa, etr]) { await admin('insert into auth.users values ($1,$2)', [x, x + '@ex.com']); await admin("insert into public.profiles(id,display_name) values ($1,$2) on conflict (id) do update set display_name=excluded.display_name", [x, 'P' + x.slice(-2)]); }
await admin("insert into public.schools(id,name,country_code,levels) values ($1,'Université Test','CD',array['university'])", [S]);
for (const [x, r] of [[dir, 'admin'], [prof, 'teacher'], [prof2, 'teacher'], [el, 'student'], [el2, 'student'], [pa, 'parent']]) await admin('insert into public.school_memberships(school_id,user_id,role) values ($1,$2,$3)', [S, x, r]);
await admin("insert into public.school_subscriptions(school_id,status,valid_until) values ($1,'active',now()+interval '1 year') on conflict (school_id) do update set status='active', valid_until=excluded.valid_until", [S]);
await admin("insert into public.school_years(id,school_id,name,starts_on,ends_on) values ($1,$2,'2026','2026-09-01','2027-07-01')", [Y, S]);
await admin("insert into public.school_classes(id,school_id,year_id,name) values ($1,$3,$4,'L1 Info'),($2,$3,$4,'L1 Droit')", [C1, C2, S, Y]); await admin("insert into public.school_subjects(id,school_id,name) values ($1,$2,'Algorithmes')", [M1, S]);
await admin('insert into public.school_enrollments values ($1,$2,$3),($1,$4,$5)', [S, C1, el, C2, el2]); await admin('insert into public.school_teacher_assignments values ($1,$2,$3,$4)', [S, C1, M1, prof]);
await admin("insert into public.school_parent_links(school_id,parent_id,student_id,child_name,child_class,relation,status) values ($1,$2,$3,'Enfant','L1','father','accepted')", [S, pa, el]);
const D = { aal: 'aal2' }, un = async (s, p) => (await q(s, p))[0], combien = async (t, p) => { await as(p); return (await q(`select * from public.${t} where school_id=$1`, [S])).length; };
await as(prof); await non("insert into public.school_faculties(school_id,name) values ($1,'Sciences')", [S], /row-level/); await as(dir); await non("insert into public.school_faculties(school_id,name) values ($1,'Sciences')", [S], /row-level/);
await as(dir, D); const F = (await un("insert into public.school_faculties(school_id,name) values ($1,'Sciences') returning id", [S])).id; await q('update public.school_classes set faculty_id=$1 where id=$2', [F, C1]);
// Le professeur gère son cours, pas celui d'une autre classe
await as(prof); const K = (await un("insert into public.school_courses(school_id,class_id,subject_id,title) values ($1,$2,$3,'Algorithmique') returning id", [S, C1, M1])).id;
await non("insert into public.school_courses(school_id,class_id,subject_id,title) values ($1,$2,$3,'Pirate')", [S, C2, M1], /row-level/); await as(el); await non("insert into public.school_courses(school_id,class_id,subject_id,title) values ($1,$2,$3,'Pirate')", [S, C1, M1], /row-level/);
await as(prof); const mod = (await un("insert into public.school_modules(school_id,course_id,title) values ($1,$2,'Bases') returning id", [S, K])).id;
const L1 = (await un("insert into public.school_lessons(school_id,module_id,title,published) values ($1,$2,'Variables',true) returning id", [S, mod])).id, L2 = (await un("insert into public.school_lessons(school_id,module_id,title) values ($1,$2,'Brouillon') returning id", [S, mod])).id;
for (const t of ['school_courses', 'school_modules', 'school_lessons']) assert.equal(await combien(t, el), 0, t); await non('insert into public.school_lesson_progress(school_id,lesson_id,student_id) values ($1,$2,$3)', [S, L1, el], /row-level/);
await as(prof); await q('update public.school_courses set published=true where id=$1', [K]);
for (const t of ['school_courses', 'school_modules', 'school_lessons']) { assert.equal(await combien(t, el), 1, t); assert.equal(await combien(t, pa), 1, t); assert.equal(await combien(t, el2), 0, t); assert.equal(await combien(t, etr), 0, t); }
// Progression : la sienne seulement, sur une leçon publiée
await as(el); await non('insert into public.school_lesson_progress(school_id,lesson_id,student_id) values ($1,$2,$3)', [S, L2, el], /row-level/); await non('insert into public.school_lesson_progress(school_id,lesson_id,student_id) values ($1,$2,$3)', [S, L1, el2], /row-level/);
await q('insert into public.school_lesson_progress(school_id,lesson_id,student_id) values ($1,$2,$3)', [S, L1, el]); const mien = (await un('select public.colombe_courses($1) c', [S])).c; assert.deepEqual([mien.length, mien[0].lessons, mien[0].done, mien[0].unread], [1, 1, 1, 0]);
assert.equal(await combien('school_lesson_progress', prof), 1); assert.equal(await combien('school_lesson_progress', pa), 1); assert.equal(await combien('school_lesson_progress', el2), 0);
// Canal : automatique, lu sur le serveur, fermé aux autres
await as(prof); await q("insert into public.school_course_messages(school_id,course_id,sender_id,body) values ($1,$2,$3,'Bienvenue')", [S, K, prof]); await as(el); assert.equal((await un('select public.colombe_courses($1) c', [S])).c[0].unread, 1);
await q('select public.colombe_course_read($1)', [K]); assert.equal((await un('select public.colombe_courses($1) c', [S])).c[0].unread, 0); await non("insert into public.school_course_reads(school_id,course_id,user_id) values ($1,$2,$3)", [S, K, el], /permission denied/);
await non("insert into public.school_course_messages(school_id,course_id,sender_id,body) values ($1,$2,$3,'faux')", [S, K, prof], /row-level/); await as(prof); const gens = (await un('select public.colombe_course_people($1) g', [K])).g; assert.ok(gens.find(g => g.id === el).seen); assert.equal(gens.some(g => g.id === el2), false);
for (const x of [el2, pa, etr]) { assert.equal(await combien('school_course_messages', x), 0); await non("insert into public.school_course_messages(school_id,course_id,sender_id,body) values ($1,$2,$3,'x')", [S, K, x], /row-level/); await non('select public.colombe_course_read($1)', [K], /Forbidden/); await non('select public.colombe_course_people($1)', [K], /Forbidden/); }
// Devoir du cours : deux remises, pas trois
await as(prof); await non("insert into public.school_items(school_id,class_id,subject_id,course_id,kind,title,max_points,published,created_by) values ($1,null,null,$2,'announcement','x',null,true,$3)", [S, K, prof], /course_mismatch|row-level/);
const I = (await un("insert into public.school_items(school_id,class_id,subject_id,course_id,kind,title,max_points,max_attempts,published,created_by) values ($1,$2,$3,$4,'assignment','TP 1',20,2,true,$5) returning id", [S, C1, M1, K, prof])).id;
await as(el); const R = (await un("insert into public.school_submissions(school_id,item_id,student_id,answer) values ($1,$2,$3,'un') returning id", [S, I, el])).id; await q("update public.school_submissions set answer='deux' where id=$1", [R]); await non("update public.school_submissions set answer='trois' where id=$1", [R], /attempts_reached/); await non('update public.school_submissions set attempts=0 where id=$1', [R], /permission denied/);
// Permissions : la direction accorde et retire, jamais un pouvoir du personnel à un élève
await as(prof); await non("select public.colombe_school_permit($1,$2,'grades.write','deny')", [S, prof2], /Forbidden/); await as(dir, D); await non("select public.colombe_school_permit($1,$2,'grades.write','allow')", [S, el], /permission_staff_only/); await non("select public.colombe_school_permit($1,$2,'grades.write','deny')", [S, dir], /Forbidden/);
await q("select public.colombe_school_permit($1,$2,'grades.write','deny')", [S, prof]); await as(prof); await non("select public.colombe_grade($1,15,'')", [R], /Forbidden/); await as(dir, D); await q("select public.colombe_school_permit($1,$2,'grades.write','default')", [S, prof]); await as(prof); await q("select public.colombe_grade($1,15,'Bien')", [R]);
assert.equal(await combien('school_courses', prof2), 0); await as(dir, D); await q("select public.colombe_school_permit($1,$2,'courses.manage','allow',null,$3)", [S, prof2, F]); assert.equal(await combien('school_courses', prof2), 1); await non("insert into public.school_courses(school_id,class_id,subject_id,title) values ($1,$2,$3,'Hors faculté')", [S, C2, M1], /row-level/);
await as(dir, D); await q("select public.colombe_school_permit($1,$2,'channel.post','deny')", [S, el]); await as(el); await non("insert into public.school_course_messages(school_id,course_id,sender_id,body) values ($1,$2,$3,'x')", [S, K, el], /row-level/); assert.equal(await combien('school_member_permissions', el), 1); await non('delete from public.school_member_permissions', [], /permission denied/);
await as(dir, D); await q("select public.colombe_school_permit($1,$2,'attendance.write','deny',$3)", [S, prof, C1]); await as(prof); await non("insert into public.school_attendance(school_id,class_id,student_id,day,status) values ($1,$2,$3,'2026-12-01','present')", [S, C1, el], /row-level/);
await as(dir, D); await q("select public.colombe_school_permit($1,$2,'attendance.write','default',$3)", [S, prof, C1]); await as(prof); await q("insert into public.school_attendance(school_id,class_id,student_id,day,status) values ($1,$2,$3,'2026-12-01','present')", [S, C1, el]);
// Bibliothèque : école, faculté ou classe
await as(prof); await non("insert into public.school_library(school_id,title,published) values ($1,'Pour tous',true)", [S], /row-level/); await q("insert into public.school_library(school_id,title,audience,class_id,published) values ($1,'Notes de classe','class',$2,true)", [S, C1]);
await as(dir, D); await q("insert into public.school_library(school_id,title,audience,faculty_id,published) values ($1,'Livre de sciences','faculty',$2,true)", [S, F]); await q("insert into public.school_library(school_id,title,published) values ($1,'Règlement',true),($1,'Brouillon',false)", [S]); await non("insert into public.school_library(school_id,title,audience,published) values ($1,'x','class',true)", [S], /check/);
assert.equal(await combien('school_library', el), 3); assert.equal(await combien('school_library', el2), 1); assert.equal(await combien('school_library', pa), 0); assert.equal(await combien('school_library', etr), 0);
await as(dir, D); const livre = (await un("select id from public.school_library where title='Livre de sciences'")).id; await as(el2); await non('select public.colombe_library_open($1)', [livre], /Forbidden/); await as(el); await q('select public.colombe_library_open($1)', [livre]); await q('select public.colombe_library_open($1)', [livre]); assert.equal((await un('select opens from public.school_library_opens')).opens, 2);
await as(dir, D); await q("select public.colombe_school_permit($1,$2,'library.read','deny')", [S, el]); assert.equal(await combien('school_library', el), 0);
// Fichiers d'une leçon
const fichier = `${S}/${L1}/${prof}/cours.pdf`; await as(prof); assert.equal((await un('select private.school_file_editor($1) e', [fichier])).e, true); await q('update public.school_lessons set object_path=$1 where id=$2', [fichier, L1]); await as(el); assert.deepEqual(await un('select private.school_file_reader($1) r, private.school_file_editor($1) e', [fichier]), { r: true, e: false }); await as(el2); assert.equal((await un('select private.school_file_reader($1) r', [fichier])).r, false);
// Journal : lisible par la direction, scellé pour tous, même pour la base
await as(prof); await non('select public.colombe_school_journal($1)', [S], /Forbidden/); await as(dir, D); let j = (await un('select public.colombe_school_journal($1) j', [S])).j; assert.equal(j.intact, true); for (const a of ['faculties.insert', 'courses.insert', 'courses.update', 'member_permissions.insert', 'submission.graded']) assert.ok(j.rows.some(r => r.action === a), a);
for (const s of ["update private.colombe_school_audit set action='x'", 'delete from private.colombe_school_audit', 'truncate private.colombe_school_audit']) await assert.rejects(admin(s), /audit_immutable/);
await db.exec("reset role; begin; alter table private.colombe_school_audit disable trigger keep_audit; update private.colombe_school_audit set action='faux' where chain=2"); await db.query("select set_config('role','authenticated',true)"); j = (await q('select public.colombe_school_journal($1) j', [S]).catch(() => [{ j: null }]))[0].j; if (j) assert.equal(j.intact, false); await db.exec('rollback');
// Cours en direct : le professeur ouvre, la classe entre, la présence s'écrit seule
await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_cours_direct.sql', import.meta.url), 'utf8'));
await as(el); await non("select public.colombe_live_open($1,'Pirate')", [K], /Forbidden/); await as(prof2); await non("select public.colombe_live_open($1,'Pas mon cours')", [K], /Forbidden/);
await as(prof); const V = (await un("select public.colombe_live_open($1,'Les boucles') i", [K])).i; await non("select public.colombe_live_open($1,'Deux à la fois')", [K], /live_running/); await non("select public.colombe_live_open($1,'Hier',now()-interval '1 day')", [K], /live_date/);
assert.equal((await admin("select count(*)::int n from public.notices where user_id=$1 and title='Cours en direct'", [el]))[0].n, 1);
assert.equal((await un('select public.colombe_live_join($1) j', [V]).catch(async () => { await as(prof); return un('select public.colombe_live_join($1) j', [V]); })).j.host, true);
await as(el); const entre = (await un('select public.colombe_live_join($1) j', [V])).j; assert.equal(entre.host, false); assert.equal(entre.room, V);
for (const x of [el2, pa, etr]) { await as(x); await non('select public.colombe_live_join($1)', [V], /Forbidden/); assert.equal((await un('select public.colombe_live_beat($1) b', [V])).b.open, false); await non('select public.colombe_live_people($1)', [V], /Forbidden/); }
assert.equal((await (async () => { await as(el2); return q('select * from public.school_live_sessions'); })()).length, 0);
await admin("update public.school_live_attendance set last_seen_at=now()-interval '40 seconds' where user_id=$1", [el]); await as(el); let bat = (await un('select public.colombe_live_beat($1) b', [V])).b; assert.deepEqual([bat.open, bat.here, bat.talking], [true, 2, false]); await q('select public.colombe_live_hand($1,true)', [V]);
await non("select public.colombe_live_manage($1,$2,'talk')", [V, el], /Forbidden/); await non('select public.colombe_live_end($1)', [V], /Forbidden/); await non('update public.school_live_attendance set seconds=9999', [], /permission denied/); await non('select public.colombe_live_keys()', [], /permission denied/);
await as(prof); let salle = (await un('select public.colombe_live_people($1) p', [V])).p; assert.equal(salle[0].id, el); assert.equal(salle[0].hand, true); assert.equal(salle[0].minutes, 1); await q("select public.colombe_live_manage($1,$2,'talk')", [V, el]); await as(el); assert.equal((await un('select public.colombe_live_beat($1) b', [V])).b.talking, true);
await as(prof); await q("select public.colombe_live_manage($1,$2,'remove')", [V, el]); await as(el); await non('select public.colombe_live_join($1)', [V], /live_removed/); assert.equal((await un('select public.colombe_live_beat($1) b', [V])).b.open, false);
await admin("update public.school_live_attendance set last_seen_at=now()-interval '11 minutes' where user_id=$1", [prof]); await admin("update public.school_live_sessions set started_at=now()-interval '20 minutes' where id=$1", [V]); await as(el); await un('select public.colombe_live_beat($1) b', [V]); assert.ok((await admin('select ended_at from public.school_live_sessions where id=$1', [V]))[0].ended_at);
await as(prof); const V2 = (await un("select public.colombe_live_open($1,'Demain',now()+interval '1 day') i", [K])).i; await as(el); await non('select public.colombe_live_join($1)', [V2], /live_not_started/); await as(prof); await q('select public.colombe_live_start($1)', [V2]); await q('select public.colombe_live_end($1)', [V2]); await non('select public.colombe_live_join($1)', [V2], /live_ended/);
await as(dir, D); await q("select public.colombe_school_permit($1,$2,'live.host','deny')", [S, prof]); await as(prof); await non("select public.colombe_live_open($1,'Interdit')", [K], /Forbidden/); await as(null); await non('select public.colombe_live_join($1)', [V], /permission denied/); console.log('Cours en direct : entrées, micro, présence et fermeture');
await as(dir, D); await q('delete from public.school_courses where id=$1', [K]); assert.equal((await admin('select course_id from public.school_items where id=$1', [I]))[0].course_id, null); for (const t of ['school_courses', 'school_library', 'school_permissions']) { await as(null); await non(`select * from public.${t}`, [], /permission denied/); }
console.log('Université : facultés, cours, progression, canal, permissions, bibliothèque et journal scellé'); }
// Recherche directe : chercher sans réglage, être trouvé seulement si l'on a dit oui
{ await db.exec('reset role'); await db.exec(await readFile(new URL('../../backend/migrations/20261228_recherche_directe.sql', import.meta.url), 'utf8')); const u = i => `00000000-0000-0000-0000-0000000f0f${String(i).padStart(2, '0')}`, [ada, bob, zoe, ecolier] = [1, 2, 3, 4].map(u), Z = u(20);
for (const [x, n] of [[ada, 'Ada Kavira'], [bob, 'Bob Kaviraki'], [zoe, 'Zoé Mineure'], [ecolier, 'Élève Kavi']]) { await admin('insert into auth.users values ($1,$2)', [x, x + '@ex.com']); await admin("insert into public.profiles(id,display_name) values ($1,$2) on conflict (id) do update set display_name=excluded.display_name", [x, n]); }
await admin("insert into public.schools(id,country_code,name,levels) values ($1,'CD','École Recherche',array['secondary'])", [Z]); await admin("insert into public.school_memberships(school_id,user_id,role) values ($1,$2,'student')", [Z, ecolier]);
const noms = async (p, m) => { await as(p); return (await q('select public.colombe_find_people($1) r', [m]))[0].r.map(x => x.display_name); }; await as(ada); await q('select public.colombe_set_findable(true)');
assert.deepEqual(await noms(bob, 'kav'), ['Ada Kavira']); assert.deepEqual(await noms(bob, 'k'), []); assert.deepEqual(await noms(ada, 'kavi'), []); assert.deepEqual(await noms(ada, 'mineure'), []); assert.deepEqual(await noms(ecolier, 'ada'), []); assert.deepEqual(await noms(ada, 'élève'), []);
await as(ada); const c = (await q("select public.colombe_community_create('Kavira Entraide','','🌿',1) c"))[0].c; const groupes = async (p, m) => { await as(p); return (await q('select public.colombe_find_communities($1) r', [m]))[0].r; };
assert.equal((await groupes(ada, 'entraide')).length, 1); assert.equal((await groupes(bob, 'entraide')).length, 0); await non('select public.colombe_community_findable($1,true)', [c], /community_forbidden/); await as(ada); await q('select public.colombe_community_findable($1,true)', [c]);
const vu = await groupes(bob, 'kav'); assert.equal(vu.length, 1); assert.equal(vu[0].joined, false); await q('select public.colombe_community_join($1)', [vu[0].code]); assert.equal((await groupes(ecolier, 'kav')).length, 0); await as(bob); await non('select public.colombe_community_is_findable($1)', [c], /community_forbidden/); await as(null); await non("select public.colombe_find_communities('kav')", [], /permission denied/); console.log('Recherche directe : personnes et communautés, élèves protégés'); }
await db.close();
