import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const db = new PGlite();
await db.exec(`
  create role anon;
  create role authenticated;
  create role service_role;
  create schema auth;
  create table auth.users(id uuid primary key);
  create schema private;
  create table public.conversations(id uuid primary key, kind text);
  create table public.conversation_members(conversation_id uuid, user_id uuid);
  create table public.messages(id uuid primary key default gen_random_uuid(), conversation_id uuid,
    sender_id uuid, body text, client_message_id uuid, created_at timestamptz default now());
  create function auth.uid() returns uuid language sql stable as
    'select nullif(current_setting(''request.jwt.claim.sub'', true), '''')::uuid';
  create function private.is_conversation_member(c uuid) returns boolean language sql stable security definer as
    'select exists(select 1 from public.conversation_members where conversation_id=c and user_id=auth.uid())';
  grant usage on schema private to authenticated;
  grant select, insert on public.messages to authenticated;
  create schema storage;
  create table storage.buckets(id text primary key, name text, public boolean,
    file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects(name text, bucket_id text);
  alter table storage.objects enable row level security;
  grant usage on schema storage, auth to authenticated;
  grant select, insert, delete on storage.objects to authenticated;
  create function storage.foldername(name text) returns text[] language sql immutable as
    'select (string_to_array(name, ''/''))[1:array_length(string_to_array(name, ''/''),1)-1]';
  create policy "members upload their own profile photo" on storage.objects for insert to authenticated with check (true);
  create policy "members delete their own profile photo" on storage.objects for delete to authenticated using (true);
`);
const migrations = process.argv.slice(2);
if (!migrations.length) migrations.push(
  new URL('../../backend/migrations/20261220_school_platform.sql', import.meta.url),
  new URL('../../backend/migrations/20261220_profile_photo_fix.sql', import.meta.url),
  new URL('../../backend/migrations/20261220_message_safety.sql', import.meta.url),
  new URL('../../backend/migrations/20261220_school_files.sql', import.meta.url),
  new URL('../../backend/migrations/20261220_platform_console.sql', import.meta.url),
);
for (const path of migrations) {
  await db.exec(await readFile(path, 'utf8'));
  console.log('Applied', typeof path === 'string' ? path : path.pathname.split('/').pop());
}
const ids = ['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004',
  '00000000-0000-0000-0000-000000000005'];
for (const id of ids) await db.query('insert into auth.users values ($1)', [id]);
await db.query('insert into private.colombe_platform_admins(user_id) values ($1)', [ids[0]]);
const login = async id => {
  await db.exec('reset role');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[id]);
  await db.exec(`select set_config('request.jwt.claims','{"aal":"aal2"}',false)`);
  await db.exec('set role authenticated');
};
await login(ids[0]);
const schoolA = (await db.query("select public.colombe_create_school('CD','RDC','École A','','UTC',$1) as id",[ids[1]])).rows[0].id;
const schoolB = (await db.query("select public.colombe_create_school('CD','RDC','École B','','UTC',$1) as id",[ids[2]])).rows[0].id;
await login(ids[1]);
await db.exec(`select set_config('request.jwt.claims','{"aal":"aal1"}',false)`);
await assert.rejects(() => db.query("insert into public.school_years(school_id,name,starts_on,ends_on) values ($1,'Denied','2027-01-01','2027-12-31')",[schoolA]));
await db.exec(`select set_config('request.jwt.claims','{"aal":"aal2"}',false)`);
await assert.rejects(() => db.query("select public.colombe_create_school('CD','RDC','Forbidden','','UTC',$1)",[ids[1]]));
const year = (await db.query("insert into public.school_years(school_id,name,starts_on,ends_on) values ($1,'2027','2027-01-01','2027-12-31') returning id",[schoolA])).rows[0].id;
await assert.rejects(() => db.query("insert into public.school_years(school_id,name,starts_on,ends_on) values ($1,'Forbidden','2027-01-01','2027-12-31')",[schoolB]));
await login(ids[3]);
const request = (await db.query('select public.colombe_request_school($1,null) as id',[schoolA])).rows[0].id;
await assert.rejects(() => db.query("select public.colombe_review_request($1,true,'admin')",[request]));
await login(ids[1]);
await db.query("select public.colombe_review_request($1,true,'student')",[request]);
await login(ids[4]);
const realTeacherRequest = (await db.query('select public.colombe_request_school($1,null) as id',[schoolA])).rows[0].id;
await login(ids[1]);
await db.query("select public.colombe_review_request($1,true,'teacher')",[realTeacherRequest]);
const cls = (await db.query("insert into public.school_classes(school_id,year_id,name) values ($1,$2,'A') returning id",[schoolA,year])).rows[0].id;
const subject = (await db.query("insert into public.school_subjects(school_id,name) values ($1,'Math') returning id",[schoolA])).rows[0].id;
await db.query('insert into public.school_enrollments values ($1,$2,$3)',[schoolA,cls,ids[3]]);
await db.query('insert into public.school_teacher_assignments values ($1,$2,$3,$4)',[schoolA,cls,subject,ids[4]]);
await assert.rejects(() => db.query('insert into public.school_enrollments values ($1,$2,$3)',[schoolA,cls,ids[4]]));
await login(ids[0]);
const plan = (await db.query("select public.colombe_configure_plan('Test','CDF',100,30,true) as id")).rows[0].id;
await db.query("select public.colombe_set_subscription($1,$2,'active',now()+interval '1 month')",[schoolA,plan]);
await login(ids[4]);
const item = (await db.query("insert into public.school_items(school_id,class_id,subject_id,kind,title,max_points,published,created_by) values ($1,$2,$3,'assignment','Exercice',20,true,$4) returning id",[schoolA,cls,subject,ids[4]])).rows[0].id;
const filePath = [schoolA,item,ids[4],'lesson.pdf'].join('/');
await db.query("insert into storage.objects values ($1,'school-files')",[filePath]);
await db.query("update public.school_items set object_path=$1 where id=$2",[filePath,item]);
await login(ids[3]);
assert.equal((await db.query("select * from storage.objects where name=$1",[filePath])).rows.length,1);
await assert.rejects(() => db.query("insert into storage.objects values ($1,'school-files')",[[schoolA,item,ids[3],'bad.pdf'].join('/')]));
const submission = (await db.query("insert into public.school_submissions(school_id,item_id,student_id,answer) values ($1,$2,$3,'Réponse') returning id",[schoolA,item,ids[3]])).rows[0].id;
await assert.rejects(() => db.query("update public.school_submissions set score=20 where id=$1",[submission]));
await db.query("insert into storage.objects values ($1,'profile-photos')",[ids[3]+'/photo.jpg']);
await assert.rejects(() => db.query("insert into storage.objects values ($1,'profile-photos')",[ids[4]+'/photo.jpg']));
await login(ids[4]);
await db.query("select public.colombe_grade($1,15,'Bien')",[submission]);
await assert.rejects(() => db.query("select public.colombe_grade($1,25,'Erreur')",[submission]));
await login(ids[1]);
await login(ids[2]);
assert.equal((await db.query("select * from storage.objects where name=$1",[filePath])).rows.length,0);
await login(ids[1]);
const payment = (await db.query("select public.colombe_request_payment($1,$2,'mpesa') as id",[schoolA,plan])).rows[0].id;
await assert.rejects(() => db.query("select public.colombe_confirm_payment($1,'mpesa','ref',100,'CDF')",[payment]));
await db.exec('reset role; set role service_role');
await assert.rejects(() => db.query("select public.colombe_confirm_payment($1,'mpesa','ref',99,'CDF')",[payment]));
assert.equal((await db.query("select public.colombe_confirm_payment($1,'mpesa','ref',100,'CDF') as ok",[payment])).rows[0].ok,true);
assert.equal((await db.query("select public.colombe_confirm_payment($1,'mpesa','ref',100,'CDF') as ok",[payment])).rows[0].ok,false);
await login(ids[3]);
assert.equal((await db.query('select * from public.school_years where school_id=$1',[schoolB])).rows.length,0);
await assert.rejects(() => db.query("select public.colombe_set_subscription($1,null,'active',now())",[schoolA]));
await db.exec('reset role');
const conversation = '00000000-0000-0000-0000-000000000099';
await db.query("insert into public.conversations values ($1,'direct')",[conversation]);
await db.query('insert into public.conversation_members values ($1,$2),($1,$3)',[conversation,ids[3],ids[4]]);
await login(ids[3]);
await db.query('insert into public.user_blocks(blocker_id,blocked_id) values ($1,$2)',[ids[3],ids[4]]);
await login(ids[4]);
await assert.rejects(() => db.query("insert into public.messages(conversation_id,sender_id,body) values ($1,$2,'Bloqué')",[conversation,ids[4]]));
await login(ids[3]);
await db.query('delete from public.user_blocks where blocker_id=$1',[ids[3]]);
await db.query("insert into public.messages(conversation_id,sender_id,body) values ($1,$2,'Bonjour')",[conversation,ids[3]]);
await db.query("insert into public.message_reports(reporter_id,conversation_id,reason) values ($1,$2,'Signalement test')",[ids[3],conversation]);
await assert.rejects(() => db.query('select public.colombe_platform_console()'));
const reportId = (await db.query('select id from public.message_reports')).rows[0].id;
await assert.rejects(() => db.query('select public.colombe_review_report($1)',[reportId]));
await login(ids[0]);
const consoleData = (await db.query('select public.colombe_platform_console() as data')).rows[0].data;
assert.equal(consoleData.counts.pending_reports,1);
await db.query('select public.colombe_review_report($1)',[reportId]);
assert.equal((await db.query('select public.colombe_platform_console() as data')).rows[0].data.counts.pending_reports,0);
console.log('Isolation, roles, photos, grading, sandbox payments and message safety passed');
await db.close();
