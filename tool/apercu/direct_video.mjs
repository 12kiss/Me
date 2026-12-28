// Un vrai direct : un professeur filme, un élève regarde, sur un serveur LiveKit d'essai (clés publiques de démonstration).
import { open, browser, server, tables, rpc, uid, school, me, ago } from './scene.mjs';
import { createHmac } from 'node:crypto';
const shot = async (page, name, wait = 1800) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const b64 = v => Buffer.from(v).toString('base64url'), jwt = c => { const n = Math.floor(Date.now() / 1000), h = b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' })) + '.' + b64(JSON.stringify({ iss: 'devkey', nbf: n - 10, exp: n + 600, ...c })); return h + '.' + createHmac('sha256', 'secret').update(h).digest('base64url'); };
const service = (action, video, body) => fetch('http://localhost:7880/twirp/livekit.RoomService/' + action, { method: 'POST', headers: { Authorization: 'Bearer ' + jwt({ video }), 'Content-Type': 'application/json' }, body: JSON.stringify(body) }).then(async r => [r.status, await r.text()]);
const salle = uid(97);
tables.school_faculties = [{ id: uid(70), school_id: school, name: 'Faculté des sciences' }];
tables.school_classes = [{ id: uid(52), school_id: school, name: 'L1 Informatique', faculty_id: uid(70) }];
rpc.colombe_courses = [{ id: uid(72), school_id: school, class_id: uid(52), subject_id: uid(61), title: 'Algorithmique', about: '', credits: 6, published: true, lessons: 4, done: 2, unread: 0 }];
tables.school_modules = []; rpc.colombe_course_people = [];
tables.school_live_sessions = [{ id: salle, school_id: school, course_id: uid(72), title: 'Les boucles, pas à pas', starts_at: ago(4), started_at: ago(4), ended_at: null }];
rpc.colombe_live_beat = { open: true, hand: false, talking: false, here: 2 };
rpc.colombe_live_people = [{ id: uid(11), name: 'Amina Exemple', minutes: 4, hand: true, talking: false, removed: false, came: true, here: true }];
const entrer = async (sub, name, host) => {
  const p = await open(430, 1000, true);
  await p.route(/functions\/v1\/colombe-live/, r => r.fulfill({ status: 200, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'content-type': 'application/json' }, body: r.request().method() === 'OPTIONS' ? '' : JSON.stringify({ url: 'ws://localhost:7880', host, token: jwt({ sub, name, video: { roomJoin: true, room: salle, canSubscribe: true, canPublish: host, canPublishData: false } }) }) }));
  await p.mouse.click(300, 950); await p.waitForTimeout(2500); await p.mouse.click(316, 382); await p.waitForTimeout(2500); await p.mouse.click(215, 385); await p.waitForTimeout(2500); return p;
};
const prof = await entrer('prof', 'Prof. Exemple', true); await shot(prof, 'ca_ecole_nuit'); await prof.mouse.click(215, 215); await shot(prof, 'ca_cours_nuit', 5000);
await prof.mouse.click(149, 958); await prof.waitForTimeout(4000);
const eleve = await entrer(uid(11), 'Amina Exemple', false); await eleve.mouse.click(215, 215); await shot(eleve, 'ca_un_nuit', 8000); await shot(prof, 'ca_canal_nuit');
const liste = async () => JSON.parse((await service('ListParticipants', { roomAdmin: true, room: salle }, { room: salle }))[1]).participants.map(x => [x.name, x.permission?.can_publish === true, (x.tracks ?? []).map(t => `${t.source ?? t.type}${t.muted ? ' coupé' : ''}`)]);
console.log('MONTRE salle', JSON.stringify(await liste()));
console.log('MONTRE micro', (await service('UpdateParticipant', { roomAdmin: true, room: salle }, { room: salle, identity: uid(11), permission: { can_subscribe: true, can_publish: true, can_publish_sources: ['MICROPHONE'], can_publish_data: false } }))[0]);
await eleve.waitForTimeout(2000); console.log('MONTRE avant', JSON.stringify(await liste())); await eleve.mouse.click(182, 958); await shot(eleve, 'ca_lecon_nuit', 3000); console.log('MONTRE parle', JSON.stringify(await liste()));
await service('UpdateParticipant', { roomAdmin: true, room: salle }, { room: salle, identity: uid(11), permission: { can_subscribe: true, can_publish: false, can_publish_data: false } }); await eleve.waitForTimeout(2000); console.log('MONTRE repris', JSON.stringify(await liste()));
await prof.mouse.click(281, 958); await shot(prof, 'ca_ecole_blanc', 6000); await service('DeleteRoom', { roomCreate: true, room: salle }, { room: salle }); await shot(eleve, 'ca_cours_blanc', 3000);
await browser.close(); server.close();
