// Vérifie la migration 0.2.0 sur une base locale : compte, messages, groupes, suppression.
import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const db = new PGlite();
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
  create table public.conversation_attachments(id uuid primary key default gen_random_uuid(), conversation_id uuid, uploader_id uuid, object_path text);
  create table public.colombe_ai_usage(user_id uuid); create table public.learning_exercise_submissions(user_id uuid); create table public.school_events(user_id uuid);
  create function private.is_conversation_member(p uuid) returns boolean language sql stable security definer set search_path='' as
    'select exists(select 1 from public.conversation_members where conversation_id=p and user_id=auth.uid())';
  alter table public.conversations enable row level security; alter table public.conversation_members enable row level security;
  alter table public.messages enable row level security; alter table public.conversation_reads enable row level security; alter table public.profiles enable row level security;
  create policy a on public.conversations for select to authenticated using(private.is_conversation_member(id));
  create policy a on public.conversation_members for select to authenticated using(private.is_conversation_member(conversation_id));
  create policy a on public.messages for select to authenticated using(private.is_conversation_member(conversation_id));
  create policy b on public.messages for insert to authenticated with check(sender_id=auth.uid() and private.is_conversation_member(conversation_id));
  create policy a on public.conversation_reads for select to authenticated using(user_id=auth.uid() and private.is_conversation_member(conversation_id));
  create policy a on public.profiles for select to authenticated using(true);
  grant usage on schema public, private, auth, storage to anon, authenticated, service_role;
  grant select,insert,update,delete on public.messages, public.conversations, public.conversation_members, public.conversation_reads to authenticated;
  grant select, update(display_name,avatar_url,status_text,presence_status,avatar_design) on public.profiles to authenticated;
  create table storage.buckets(id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects(name text, bucket_id text); alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as 'select (string_to_array(name, ''/''))[1:array_length(string_to_array(name, ''/''),1)-1]';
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
await db.close();
