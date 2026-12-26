// Photographie la vraie application web avec des données d'exemple.
// Aucun appel ne part vers le vrai serveur : toutes les réponses sont inventées ici.
import http from 'node:http';
import { readFile } from 'node:fs/promises';
import { chromium } from 'playwright';

const root = 'build/web', base = '/Me/app/';
const types = { html: 'text/html', js: 'text/javascript', json: 'application/json', wasm: 'application/wasm', png: 'image/png', otf: 'font/otf', ttf: 'font/ttf' };
const server = http.createServer(async (q, r) => {
  const path = decodeURIComponent(new URL(q.url, 'http://x').pathname).replace(base, '') || 'index.html';
  try { const body = await readFile(`${root}/${path}`); r.writeHead(200, { 'content-type': types[path.split('.').pop()] ?? 'application/octet-stream' }).end(body); } catch { r.writeHead(404).end(); }
}).listen(8099);

const me = '00000000-0000-0000-0000-000000000001', uid = n => `00000000-0000-0000-0000-0000000000${n}`;
const ago = m => new Date(Date.now() - m * 6e4).toISOString();
const people = [[me, 'David Exemple'], [uid(11), 'Amina'], [uid(12), 'Samuel'], [uid(13), 'Nadia']].map(([id, display_name], i) => ({ id, display_name, avatar_url: null, avatar_design: null, status_text: i === 1 ? 'Au jardin' : null, presence_status: i === 3 ? 'away' : 'available', username: `ex${i}`, app_role: 'student' }));
const conv = [[uid(21), 'direct', null], [uid(22), 'direct', null], [uid(23), 'direct', null], [uid(24), 'group', '6e A']].map(([id, kind, title]) => ({ id, kind, title, created_at: ago(9000) }));
const msg = (c, n, from, body, m, extra = {}) => ({ id: uid(n), client_message_id: uid(n), conversation_id: c, sender_id: from, body, created_at: ago(m), edited_at: null, deleted_at: null, reply_to: null, media: null, ...extra });
const messages = [
  msg(uid(21), 31, uid(11), 'Bonjour ! Le cours commence à 10 h.', 50), msg(uid(21), 32, me, 'J’arrive 👍', 45), msg(uid(21), 33, uid(11), 'N’oublie pas l’exercice 3.', 40, { reply_to: uid(32) }), msg(uid(21), 34, uid(11), 'D’accord 😂', 5),
  msg(uid(22), 35, uid(12), 'On révise ce soir ?', 90), msg(uid(23), 36, me, 'À demain', 1500), msg(uid(24), 37, uid(12), 'Qui a fait l’exercice 3 ?', 1600),
];
const feed = [[41, uid(11), 'Amina', 'text', 'Sortie au jardin botanique 🌿', 30], [42, uid(12), 'Samuel', 'music', 'Ma chanson du matin', 80], [43, me, 'David Exemple', 'text', 'Bonne chance pour l’interro !', 20]]
  .map(([n, user_id, name, kind, body, m]) => ({ id: uid(n), user_id, mine: user_id === me, name, kind, body, path: kind === 'text' ? null : 'x/y.mp3', created_at: ago(m), expires_at: ago(m - 1440), seen: user_id === me, views: 2, avatar_url: null, avatar_design: null, duration_ms: 3000, reaction: null }));
feed.push({ ...feed[0], id: uid(44), body: 'Mon dessin', seen: true, created_at: ago(300) }, { ...feed[0], id: uid(45), body: 'Bonne journée', created_at: ago(20) });
const school = uid(51);
const tables = {
  profiles: people, messages, schools: [{ id: school, name: 'Institut Exemple', country_code: 'CD', city: 'Goma', levels: ['primary', 'secondary'] }], countries: [{ code: 'CD', name: 'RD Congo', dial_code: '+243' }, { code: 'RW', name: 'Rwanda' }, { code: 'FR', name: 'France' }, { code: 'KE', name: 'Kenya' }],
  school_memberships: [{ school_id: school, user_id: me, role: 'student' }],
  school_classes: [{ id: uid(52), school_id: school, name: '6e A' }],
  school_items: [{ id: uid(53), school_id: school, class_id: uid(52), kind: 'assignment', title: 'Fractions', published: true, created_at: ago(100), due_at: ago(-2000), subject_id: uid(61), max_points: 20 }, { id: uid(55), school_id: school, class_id: uid(52), subject_id: uid(62), kind: 'assignment', title: 'Rédaction', published: true, created_at: ago(9000), due_at: ago(3000), max_points: 20 }, { id: uid(56), school_id: school, class_id: uid(52), subject_id: uid(61), kind: 'assignment', title: 'Page 12', published: true, created_at: ago(9000), due_at: ago(5000), max_points: 20 }, { id: uid(54), school_id: school, class_id: uid(52), kind: 'timetable', title: 'Les fractions', subject_id: uid(61), published: true, starts_at: ago(-300), created_at: ago(100) }],
};
tables.school_subjects = [{ id: uid(61), school_id: school, name: 'Maths' }, { id: uid(62), school_id: school, name: 'Français' }];
tables.school_submissions = [{ id: uid(63), school_id: school, item_id: uid(56), student_id: me, answer: 'x', score: 14, graded_at: ago(100) }];
tables.school_attendance = Array.from({ length: 16 }, (_, i) => ({ school_id: school, class_id: uid(52), student_id: me, day: ago(1440 * i).slice(0, 10), status: i === 4 ? 'absent' : i === 7 ? 'late' : 'present' }));
messages.push(
  msg(uid(24), 38, me, '📊 On révise quel jour ?', 1590, { media: { kind: 'poll', options: ['Samedi', 'Dimanche'] } }),
  msg(uid(23), 39, uid(13), 'Tu viens quand ?', 1520), msg(uid(23), 40, me, 'Le cours est à 9 h', 1510, { edited_at: ago(1505) }),
  msg(uid(23), 45, uid(13), '🎤 Message vocal', 1504, { media: { kind: 'voice', path: 'x/y/z.m4a', size: 9e6, duration_ms: 8000, wave: Array.from({ length: 40 }, (_, i) => 20 + (i * 37) % 70) } }));
tables.poll_votes = [[me, 0], [uid(11), 0], [uid(13), 0], [uid(12), 1]].map(([user_id, choice]) => ({ message_id: uid(38), user_id, conversation_id: uid(24), choice }));
tables.conversation_deliveries = [{ conversation_id: uid(23), user_id: uid(13), last_delivered_at: ago(1) }];
tables.conversation_reads = [{ conversation_id: uid(21), user_id: me, last_read_at: ago(42) }];
const rpc = {
  colombe_suggestions: [{ id: uid(18), display_name: 'Junior Exemple', reason: 'Même classe', relation: 'school' }, { id: uid(19), display_name: 'Merveille Exemple', reason: 'Dans le groupe 6e A', relation: 'stranger' }, { id: uid(20), display_name: 'Dieu Exemple', reason: '2 amis en commun', relation: 'stranger' }],
  colombe_my_phone: '+243810000000', colombe_phone_contacts: [{ name: 'Tante Rose', phone: '+243810000001', people: [{ id: uid(17), display_name: 'Rose Exemple', username: 'rose77889', relation: 'stranger' }] }, { name: 'Oncle Jean', phone: '+243810000002', people: [] }],
  colombe_my_listing: { decided: true, visible: true, by_name: true, pupil: false, city: 'Bunia', country: 'CD' },
  colombe_people_near: [{ id: uid(14), display_name: 'Grâce Exemple', username: 'grace11223', city: 'Bunia', relation: 'near' }, { id: uid(15), display_name: 'Patrick Exemple', username: 'patrick33445', city: 'Bunia', relation: 'near' }, { id: uid(16), display_name: 'Esther Exemple', username: 'esther55667', city: 'Goma', relation: 'near' }],
  colombe_find_people: [{ id: uid(11), display_name: 'Amina', username: 'amina48213', relation: 'contact' }, { id: uid(12), display_name: 'Samuel', username: 'samuel70552', relation: 'school' }, { id: uid(21), display_name: 'Rose Exemple', username: 'rose77889', relation: 'stranger' }],
  colombe_dashboard: { online: 3, today: 8, accounts: 12, countries: [{ name: 'RD Congo', online: 2, accounts: 9 }, { name: 'Rwanda', online: 1, accounts: 3 }], teachers: [{ rank: 1, name: 'Prof. Exemple', school: 'Institut Exemple', published: 6, graded: 9, points: 21 }] },
  colombe_platform_console: { counts: { schools: 1, pending_reports: 0 }, schools: [{ name: 'Institut Exemple', country_code: 'CD', status: 'trial' }], reports: [], audit: [] },
  colombe_message_history: [{ body: 'Le cours est à 8 h', at: ago(1510) }], colombe_transcript: null, colombe_mark_delivered: null, colombe_notice_prefs: { off: [], muted: [] },
  colombe_my_account: { state: 'active', delete_after: null, show_presence: true, read_receipts: true, accept_requests: true },
  colombe_status_feed: feed, colombe_status_to_clean: [], colombe_status_cleaned: 0, colombe_contact_requests: [], colombe_media_to_clean: [], colombe_see_status: null,
};
const user = { id: me, aud: 'authenticated', role: 'authenticated', email: 'david@example.com', app_metadata: { provider: 'email' }, user_metadata: { display_name: 'David Exemple' }, created_at: ago(9e4), factors: [] };
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url'), exp = Math.floor(Date.now() / 1000) + 36000;
const session = { access_token: `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: me, exp, aal: 'aal1', role: 'authenticated', amr: [] })}.exemple`, token_type: 'bearer', expires_in: 36000, expires_at: exp, refresh_token: 'exemple', user };

const answer = route => {
  const q = route.request(), url = new URL(q.url()), name = url.pathname.split('/').pop();
  const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
  if (q.method() === 'OPTIONS') return route.fulfill({ status: 200, headers: cors });
  let data;
  if (url.pathname.startsWith('/auth/')) data = name === 'user' ? user : session;
  else if (url.pathname.includes('/rpc/')) data = name === 'colombe_send_message' ? q.postDataJSON().p_client_message_id : name in rpc ? rpc[name] : [];
  else if (name === 'conversation_members') data = url.searchParams.get('select')?.includes('conversations') ? conv.map(c => ({ conversation_id: c.id, conversations: c })) : [[21, 11], [22, 12], [23, 13], [24, 12]].map(([c, u]) => ({ conversation_id: uid(c), user_id: uid(u) }));
  else {
    data = [...(tables[name] ?? [])];
    for (const [k, v] of url.searchParams) if (v.startsWith('eq.')) data = data.filter(x => !(k in x) || String(x[k]) === v.slice(3));
    if (url.searchParams.get('order')?.includes('desc')) data.sort((a, b) => (b.created_at ?? '').localeCompare(a.created_at ?? ''));
    if (url.searchParams.get('limit')) data = data.slice(0, +url.searchParams.get('limit'));
  }
  if (url.pathname.endsWith('/colombe-ai') && q.postDataJSON()?.sdp) return new Promise(r => setTimeout(r, 60000));
  if (url.pathname.endsWith('/colombe-ai')) data = { answer: 'Regarde les deux chiffres du bas : 2 et 4. Comment écrire 1/2 avec 4 en bas ?' };
  if (url.pathname.endsWith('/colombe-transcrire')) data = { text: 'Bonjour ! N’oublie pas ton cahier de maths demain matin.' };
  if (q.method() === 'HEAD') return route.fulfill({ status: 200, headers: { ...cors, 'access-control-expose-headers': 'content-range', 'content-range': `0-1/2` } });
  if (q.headers().accept?.includes('object+json') && Array.isArray(data)) data = data[0] ?? null;
  return route.fulfill({ status: 200, headers: { ...cors, 'content-type': 'application/json' }, body: JSON.stringify(data) });
};

const browser = await chromium.launch();
const open = async (w, h, signedIn) => {
  const page = await browser.newPage({ viewport: { width: w, height: h }, locale: 'fr-FR' });
  page.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
  page.on('console', m => m.type() === 'error' && !/WebSocket|ERR_/.test(m.text()) && console.log('CONSOLE', m.text().slice(0, 400)));
  await page.route(/supabase\.co/, answer);
  await page.routeWebSocket(/supabase\.co/, () => {});
  if (signedIn) await page.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(session));
  await page.goto(`http://localhost:8099${base}`); await page.waitForTimeout(9000);
  return page;
};
const shot = async (page, name, wait = 1800) => {
  await page.waitForTimeout(wait);
  const data = (await page.screenshot({ type: 'jpeg', quality: 55 })).toString('base64');
  for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`);
};
const tel = await open(430, 900, false); await shot(tel, 'tel_connexion'); await tel.close();
const p = await open(430, 900, true); const dock = x => p.mouse.click(x, 850);
await shot(p, 'tel_messages'); await p.mouse.click(215, 840); await shot(p, 'tel_constellation'); await p.mouse.click(28, 28); await p.waitForTimeout(900); await dock(130); await shot(p, 'tel_statuts'); await p.mouse.click(215, 420); await shot(p, 'tel_voir_statut'); await p.close();
const p2 = await open(430, 900, true); const dock2 = x => p2.mouse.click(x, 850);
await dock2(300); await shot(p2, 'tel_ecole'); await p2.mouse.click(110, 217); await shot(p2, 'tel_devoirs'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.click(320, 217); await shot(p2, 'tel_cours'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.click(110, 352); await shot(p2, 'tel_presences'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900);
await dock2(380); await shot(p2, 'tel_profil'); await p2.mouse.move(215, 600); await p2.mouse.wheel(0, 300); await p2.waitForTimeout(900); await p2.mouse.click(215, 558); await shot(p2, 'tel_appareils'); await p2.mouse.click(215, 109); await shot(p2, 'tel_ajouter_appareil'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.move(215, 500); await p2.mouse.wheel(0, 520); await shot(p2, 'tel_profil_bas'); await p2.mouse.move(215, 500); await p2.mouse.wheel(0, -900); await p2.waitForTimeout(900); await p2.mouse.click(320, 632); await shot(p2, 'tel_outils'); const ret = async () => { await p2.mouse.click(28, 28); await p2.waitForTimeout(900); }; await p2.mouse.click(317, 530); await shot(p2, 'tel_paiement'); await p2.mouse.click(215, 410); await shot(p2, 'tel_mpesa'); await p2.mouse.click(215, 40); await p2.waitForTimeout(900); await ret(); await p2.mouse.click(110, 395); await shot(p2, 'tel_appels'); await ret(); await p2.mouse.click(317, 395); await shot(p2, 'tel_groupes'); await p2.mouse.click(215, 207); await shot(p2, 'tel_nouveau_groupe'); await ret(); await ret(); await ret(); await dock2(300); await p2.waitForTimeout(900); await p2.mouse.click(215, 602); await shot(p2, "tel_niveaux"); await p2.mouse.click(215, 190); await shot(p2, 'tel_primaire'); await ret(); await p2.mouse.click(215, 440); await shot(p2, 'tel_outils_cours'); await p2.mouse.click(215, 320); await p2.waitForTimeout(900); await p2.mouse.move(80, 300); await p2.mouse.down(); await p2.mouse.move(200, 420, { steps: 9 }); await p2.mouse.move(340, 260, { steps: 9 }); await p2.mouse.up(); await shot(p2, 'tel_tableau'); await ret(); await ret(); await ret(); await dock2(215); await shot(p2, 'tel_ia'); await p2.close();
const p3 = await open(430, 900, true); await p3.mouse.click(215, 372); await shot(p3, 'tel_conversation'); await p3.mouse.click(130, 32); await shot(p3, 'tel_contact'); await p3.close();
const p4 = await open(430, 900, true); await p4.mouse.click(215, 372); await p4.waitForTimeout(1500); await p4.mouse.click(340, 864); await shot(p4, 'tel_pieces'); await p4.close();
const p5 = await open(430, 900, true); await p5.mouse.click(215, 524); await shot(p5, 'tel_groupe'); await p5.mouse.click(322, 33); await shot(p5, 'tel_appel_groupe'); await p5.mouse.click(215, 90); await p5.waitForTimeout(900); await p5.mouse.click(410, 33); await shot(p5, 'tel_menu_groupe'); await p5.close();
const p6 = await open(430, 900, true); const appui = async (x, y) => { await p6.mouse.move(x, y); await p6.mouse.down(); await p6.waitForTimeout(800); await p6.mouse.up(); };
await p6.mouse.click(215, 372); await p6.waitForTimeout(2500);
await p6.mouse.click(200, 868); await p6.waitForTimeout(500); await p6.keyboard.type('Salut Amina !'); await p6.keyboard.press('Enter'); await p6.waitForTimeout(700); await p6.keyboard.type('On révise ce soir ?'); await p6.keyboard.press('Enter'); await shot(p6, 'tel_envoi');
await appui(80, 720); await shot(p6, 'tel_menu'); await p6.mouse.click(215, 60); await p6.waitForTimeout(800);
await p6.mouse.click(32, 864); await shot(p6, 'tel_emojis'); await p6.mouse.click(82, 668); await p6.waitForTimeout(800); await p6.keyboard.type('Je finis mon exer'); await p6.waitForTimeout(900);
await p6.mouse.click(28, 32); await shot(p6, 'tel_brouillon'); await appui(215, 372); await shot(p6, 'tel_rangement'); await p6.close();
const pp = await open(430, 900, true); await pp.mouse.click(408, 28); await pp.waitForTimeout(900); await shot(pp, 'tel_menu_haut', 300); await pp.mouse.click(330, 40); await shot(pp, 'tel_journee'); await pp.close();
const pq = await open(430, 900, true); await pq.mouse.click(386, 768); await shot(pq, 'tel_nouveau'); await pq.mouse.click(215, 780); await shot(pq, 'tel_prive'); await pq.close();
rpc.colombe_my_listing = { decided: false, visible: false, pupil: false }; const pv0 = await open(430, 900, true); await shot(pv0, 'tel_ville'); await pv0.close(); rpc.colombe_my_listing = { decided: true, visible: true, by_name: true, pupil: false, city: 'Bunia', country: 'CD' };
const pr = await open(430, 900, true); await pr.mouse.click(215, 188); await pr.waitForTimeout(600); await pr.keyboard.type('Rose'); await shot(pr, 'tel_recherche'); await pr.close();
const pa = await open(430, 900, true); await pa.mouse.move(215, 449); await pa.mouse.down(); await pa.waitForTimeout(800); await pa.mouse.up(); await pa.waitForTimeout(900); await pa.mouse.click(215, 868); await shot(pa, 'tel_archive'); await pa.close();
const pn = await open(430, 900, true); await pn.mouse.click(386, 768); await pn.waitForTimeout(900); await pn.mouse.click(215, 748); await shot(pn, 'tel_nouveau_contact'); await pn.mouse.click(215, 60); await pn.waitForTimeout(900); await pn.mouse.click(408, 28); await pn.waitForTimeout(900); await pn.mouse.click(330, 136); await shot(pn, 'tel_contacts'); await pn.close();
const ps = await open(430, 900, true); await ps.mouse.move(215, 600); await ps.mouse.wheel(0, 420); await shot(ps, 'tel_suggestions'); await ps.close();
const p7 = await open(430, 900, true); await p7.mouse.click(215, 448); await shot(p7, 'tel_coche'); await p7.close();
const p8 = await open(430, 900, true);
const film = await p8.context().newCDPSession(p8), vues = []; film.on('Page.screencastFrame', f => { vues.push(f.data); film.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {}); });
await film.send('Page.startScreencast', { format: 'jpeg', quality: 60 }); await p8.waitForTimeout(500); vues.length = 0; await p8.mouse.click(300, 90); await p8.waitForTimeout(1500); await film.send('Page.stopScreencast'); console.log('ONDE images', vues.length);
for (const [n, k] of [[1, .15], [2, .35], [3, .6]]) { const d = vues[Math.floor(vues.length * k)] ?? ''; for (let i = 0; i * 6000 < d.length; i++) console.log(`IMG tel_onde${n} ${i} ${d.slice(i * 6000, (i + 1) * 6000)}`); }
await p8.mouse.click(215, 850); await p8.waitForTimeout(1500); await p8.mouse.click(360, 431); await p8.waitForTimeout(1500); await p8.mouse.click(36, 864); await shot(p8, 'tel_ia_joindre');
const choix = p8.waitForEvent('filechooser', { timeout: 6000 }).catch(() => null); await p8.mouse.click(342, 765); const fichier = await choix;
if (fichier) { await fichier.setFiles({ name: 'Exercice de maths.txt', mimeType: 'text/plain', buffer: Buffer.from('Calcule 1/2 + 1/4') }); await shot(p8, 'tel_ia_fichier'); await p8.mouse.click(230, 864); await p8.waitForTimeout(400); await p8.keyboard.type('Comment je commence ?'); await p8.mouse.click(394, 864); await shot(p8, 'tel_ia_reponse'); } else console.log('ERREUR PAGE choix de fichier absent');
await p8.close();
const p9 = await open(430, 900, true); await p9.mouse.click(300, 850); await p9.waitForTimeout(800); await p9.close();
await browser.close();
const vocal = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
const pv = await vocal.newPage({ viewport: { width: 430, height: 900 }, locale: 'fr-FR' });
pv.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
await pv.route(/supabase\.co/, answer); await pv.routeWebSocket(/supabase\.co/, () => {});
await pv.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(session));
await pv.goto(`http://localhost:8099${base}`); await pv.waitForTimeout(9000);
await pv.mouse.click(215, 850); await pv.waitForTimeout(1500); await pv.mouse.click(360, 431); await pv.waitForTimeout(1500); await shot(pv, 'tel_ia_repos'); await pv.mouse.click(338, 864); await pv.waitForTimeout(1200); await shot(pv, 'tel_ia_audio'); await pv.keyboard.press('Escape'); await pv.reload(); await pv.waitForTimeout(8000); await pv.mouse.click(215, 850); await pv.waitForTimeout(1500); await pv.mouse.click(360, 431); await pv.waitForTimeout(1500); await pv.mouse.click(394, 864); await pv.waitForTimeout(700); await shot(pv, 'tel_voix'); await pv.waitForTimeout(6000); await shot(pv, 'tel_voix_direct');
await pv.close();
// Une personne sans école, puis la direction de la plateforme.
const garde = { m: tables.school_memberships };
tables.school_memberships = []; rpc.colombe_platform_status = true;
const direction = { ...session, access_token: `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: me, exp, aal: 'aal2', role: 'authenticated', amr: [] })}.exemple` };
const vide = await vocal.newPage({ viewport: { width: 430, height: 1500 }, locale: 'fr-FR' });
vide.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
await vide.route(/supabase\.co/, answer); await vide.routeWebSocket(/supabase\.co/, () => {});
await vide.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(direction));
await vide.goto(`http://localhost:8099${base}`); await vide.waitForTimeout(9000);
await vide.mouse.click(300, 1450); await shot(vide, 'haut_ecole'); await vide.mouse.click(215, 380); await shot(vide, 'haut_pays'); await vide.mouse.click(215, 560); await shot(vide, 'haut_ecoles');
await vide.goto(`http://localhost:8099${base}`); await vide.waitForTimeout(8000); await vide.mouse.click(408, 28); await vide.waitForTimeout(900); await vide.mouse.click(330, 40); await vide.waitForTimeout(900); await vide.mouse.click(230, 217); await shot(vide, 'haut_tableau'); await vide.goto(`http://localhost:8099${base}`); await vide.waitForTimeout(8000); await vide.mouse.click(300, 1450); await vide.waitForTimeout(1500); await vide.mouse.click(317, 548); await shot(vide, 'haut_creer');
await vide.mouse.click(28, 28); await vide.waitForTimeout(1200); await vide.mouse.click(113, 697); await shot(vide, 'haut_tarif');
await vide.mouse.click(28, 28); await vide.waitForTimeout(1200); await vide.mouse.click(317, 697); await shot(vide, 'haut_console'); await vide.close();
tables.school_memberships = garde.m; delete rpc.colombe_platform_status;
const ar = await vocal.newPage({ viewport: { width: 430, height: 900 } });
ar.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
await ar.route(/supabase\.co/, answer); await ar.routeWebSocket(/supabase\.co/, () => {});
for (const langue of ['es', 'ln', 'ar']) {
  await ar.addInitScript(([s, l]) => { localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s); localStorage.setItem('flutter.colombe_language', JSON.stringify(l)); }, [JSON.stringify(session), langue]);
  await ar.goto(`http://localhost:8099${base}`); await ar.waitForTimeout(9000); await ar.mouse.click(langue === 'ar' ? 50 : 380, 850); await shot(ar, 'tel_langue_' + langue);
}
await ar.close(); await vocal.close();
const navigateur = await chromium.launch(); const open2 = async (w, h) => { const page = await navigateur.newPage({ viewport: { width: w, height: h }, locale: 'fr-FR' }); await page.route(/supabase\.co/, answer); await page.routeWebSocket(/supabase\.co/, () => {}); await page.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(session)); await page.goto(`http://localhost:8099${base}`); await page.waitForTimeout(9000); return page; };
const pc = await open2(1360, 820); await shot(pc, 'pc_messages'); await pc.mouse.click(300, 372); await shot(pc, 'pc_conversation'); await pc.mouse.click(56, 455); await shot(pc, 'pc_tableau'); await pc.mouse.click(56, 595); await shot(pc, 'pc_aide'); await pc.close();
// Un téléphone Android 10 avec un réseau lent (1,6 Mb/s).
const phone = await navigateur.newContext({ viewport: { width: 360, height: 740 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, userAgent: 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Mobile Safari/537.36' });
const m = await phone.newPage();
m.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
m.on('response', r => /main\.dart|bootstrap/.test(r.url()) && console.log('CHARGE', r.status(), r.url()));
await m.route(/supabase\.co/, answer); await m.routeWebSocket(/supabase\.co/, () => {});
const cdp = await phone.newCDPSession(m); await cdp.send('Network.enable');
await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 150, downloadThroughput: 200000, uploadThroughput: 90000 });
const debut = Date.now(); await m.goto(`http://localhost:8099${base}`);
await m.waitForTimeout(8000); await shot(m, 'tel_lent');
await m.waitForFunction(() => !document.getElementById('attente'), null, { timeout: 180000 }).catch(() => console.log('ERREUR PAGE le téléphone lent n’ouvre pas'));
console.log('OUVERTURE LENTE', Math.round((Date.now() - debut) / 1000), 's'); await shot(m, 'tel_android');
await phone.close();
await navigateur.close(); server.close();
