// La vraie application web, ouverte avec des données d'exemple.
// Aucun appel ne part vers le vrai serveur : toutes les réponses sont inventées ici.
import http from 'node:http';
import { readFile } from 'node:fs/promises';
import { chromium } from 'playwright';

const root = 'build/web', base = process.env.COLOMBE_BASE ?? '/Me/app/';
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
const tache = (n, title, hours, more = {}) => ({ id: uid(n), title, details: '', category: 'personnel', due_at: new Date(new Date().setHours(hours, 0, 0, 0)).toISOString(), all_day: false, repeat: 'none', remind_minutes: 30, done: [], ...more });
tables.my_tasks = [tache(91, 'Appeler maman', 18), tache(92, 'Réviser les fractions', 16, { category: 'etude', repeat: 'daily', details: 'Refaire les exercices 3 et 4, puis demander à COLOMBE IA.' }), tache(93, 'Acheter un cahier', 0, { category: 'courses', all_day: true })];
tables.school_events = [{ id: uid(94), title: 'Réunion des parents', description: 'Salle polyvalente.', starts_at: ago(-3000), ends_at: ago(-3120), user_id: null, is_shared: true }];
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
const appel = (n, title, status, minutes, more = {}) => ({ call_id: 'c' + n, conversation: uid({ Amina: 21, Samuel: 22, Nadia: 23, '6e A': 24 }[title]), title, person: null, group: false, video: false, mine: false, status, fresh: status === 'missed', at: ago(minutes), ...more });
const rpc = {
  colombe_missed_calls: 3, colombe_calls_seen: null, colombe_call_history: [appel(1, 'Amina', 'missed', 12), appel(2, 'Amina', 'missed', 14), appel(3, 'Samuel', 'answered', 95, { video: true }), appel(4, '6e A', 'answered', 260, { group: true, video: true, mine: true }), appel(5, 'Nadia', 'missed', 1500), appel(6, 'Samuel', 'missed', 1700, { mine: true })],
  colombe_suggestions: [{ id: uid(18), display_name: 'Junior Exemple', reason: 'Même classe', relation: 'school' }, { id: uid(19), display_name: 'Merveille Exemple', reason: 'Dans le groupe 6e A', relation: 'stranger' }, { id: uid(20), display_name: 'Dieu Exemple', reason: '2 amis en commun', relation: 'stranger' }],
  colombe_my_phone: '+243810000000', colombe_phone_contacts: [{ name: 'Tante Rose', phone: '+243810000001', people: [{ id: uid(17), display_name: 'Rose Exemple', username: 'rose77889', relation: 'stranger' }] }, { name: 'Oncle Jean', phone: '+243810000002', people: [] }],
  colombe_my_listing: { decided: true, visible: true, by_name: true, pupil: false, city: 'Bunia', country: 'CD' },
  colombe_people_near: [{ id: uid(14), display_name: 'Grâce Exemple', username: 'grace11223', city: 'Bunia', relation: 'near' }, { id: uid(15), display_name: 'Patrick Exemple', username: 'patrick33445', city: 'Bunia', relation: 'near' }, { id: uid(16), display_name: 'Esther Exemple', username: 'esther55667', city: 'Goma', relation: 'near' }],
  colombe_find_people: [{ id: uid(11), display_name: 'Amina', username: 'amina48213', relation: 'contact' }, { id: uid(12), display_name: 'Samuel', username: 'samuel70552', relation: 'school' }, { id: uid(21), display_name: 'Rose Exemple', username: 'rose77889', relation: 'stranger' }],
  colombe_dashboard: { online: 3, today: 8, accounts: 12, countries: [{ name: 'RD Congo', online: 2, accounts: 9 }, { name: 'Rwanda', online: 1, accounts: 3 }], teachers: [{ rank: 1, name: 'Prof. Exemple', school: 'Institut Exemple', published: 6, graded: 9, points: 21 }] },
  colombe_platform_console: { counts: { schools: 1, pending_reports: 0 }, schools: [{ name: 'Institut Exemple', country_code: 'CD', status: 'trial' }], reports: [], audit: [] },
  colombe_message_history: [{ body: 'Le cours est à 8 h', at: ago(1510) }], colombe_transcript: null, colombe_mark_delivered: null, colombe_notice_prefs: { off: [], muted: [] },
  colombe_my_account: { state: 'active', country_code: 'CD', delete_after: null, show_presence: true, read_receipts: true, accept_requests: true },
  colombe_status_feed: feed, colombe_status_to_clean: [], colombe_status_cleaned: 0, colombe_contact_requests: [], colombe_media_to_clean: [], colombe_see_status: null,
};
const cloche = (h, m = 0) => new Date(new Date().setHours(h, m, 0, 0)).toISOString();
const jour = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
rpc.colombe_school_days = [{ school_id: school, school: 'Institut Exemple', klass: '6e A', child: null, role: 'student', day: jour(new Date()), off: null, starts: cloche(0, 5), break_starts: cloche(10), break_ends: cloche(10, 30), ends: cloche(23, 55) }];
tables.school_hours = [{ id: uid(95), school_id: school, class_id: null, weekdays: [1, 2, 3, 4, 5], starts: '07:30:00', break_starts: '10:00:00', break_ends: '10:30:00', ends: '12:30:00' }];
tables.school_days_off = [{ id: uid(96), school_id: school, name: 'Vacances de Pâques', starts_on: '2027-03-29', ends_on: '2027-04-09' }];
tables.weather_places = [{ id: 'bunia', name: 'Bunia', country: 'CD' }, { id: 'goma', name: 'Goma', country: 'CD' }];
if (process.env.COMMUNAUTE) {
  const dans = (j, h) => { const d = new Date(); d.setDate(d.getDate() + j); d.setHours(h, 0, 0, 0); return d.toISOString(); };
  rpc.colombe_communities = [{ id: uid(400), name: 'Quartier Mudzi Pela', about: 'Entraide entre voisins : sécurité, propreté et bonnes nouvelles.', rules: 'Respect. Pas de publicité.', emoji: '🌿', color: 2, approval: true, school: null, announce: uid(24), role: 'owner', members: 148, code: 'K7MPX2RQ9T', requests: 3,
    groups: [{ id: uid(401), title: 'Sécurité du soir', open: true, joined: true, members: 32 }, { id: uid(402), title: 'Parents du quartier', open: true, joined: false, members: 57 }, { id: uid(403), title: 'Comité', open: false, joined: true, members: 6 }],
    events: [{ id: uid(404), title: 'Salongo du samedi', place: 'Rond-point Mudzi Pela', details: 'Apportez des balais.', starts_at: dans(3, 9), yes: 41, maybe: 12, mine: 'yes' }] },
    { id: uid(410), name: 'Institut Exemple', about: '', rules: '', emoji: '🏫', color: 5, approval: false, school: 'Institut Exemple', announce: uid(411), role: 'member', members: 312, code: null, requests: 0, groups: [], events: [] }];
  rpc.colombe_community_people = { members: people.slice(0, 5).map((p, i) => ({ id: p.id, name: p.display_name, avatar_url: null, avatar_design: i ? i : null, role: ['owner', 'admin', 'member'][Math.min(i, 2)] })), requests: [{ id: uid(18), name: 'Junior Exemple', avatar_url: null, avatar_design: 4 }] };
  rpc.colombe_community_look = { id: uid(400), name: 'Quartier Mudzi Pela', about: 'Entraide entre voisins : sécurité, propreté et bonnes nouvelles.', rules: 'Respect. Pas de publicité.', emoji: '🌿', color: 2, approval: true, members: 148, joined: false, allowed: true, waiting: false };
}
const user = { id: me, aud: 'authenticated', role: 'authenticated', email: 'david@example.com', app_metadata: { provider: 'email' }, user_metadata: { display_name: 'David Exemple' }, created_at: ago(9e4), factors: [] };
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url'), exp = Math.floor(Date.now() / 1000) + 36000;
const session = { access_token: `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: me, exp, aal: 'aal1', role: 'authenticated', amr: [] })}.exemple`, token_type: 'bearer', expires_in: 36000, expires_at: exp, refresh_token: 'exemple', user };

const exemple = (await readFile('site/assets/colombe_icon.png')).toString('base64');
// Une fausse COLOMBE à qui parler, quand un essai en a besoin.
const voix = {};
const answer = route => {
  const q = route.request(), url = new URL(q.url()), name = url.pathname.split('/').pop();
  const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
  if (q.method() === 'OPTIONS') return route.fulfill({ status: 200, headers: cors });
  let data;
  if (url.pathname.startsWith('/auth/')) data = name === 'user' ? user : session;
  else if (url.pathname.includes('/rpc/')) data = name === 'colombe_send_message' ? q.postDataJSON().p_client_message_id : name in rpc ? rpc[name] : [];
  else if (name === 'conversation_members') data = url.searchParams.get('select')?.includes('conversations') ? conv.filter(c => !url.searchParams.has('conversations.kind') || url.searchParams.get('conversations.kind') === 'eq.' + c.kind).map(c => ({ conversation_id: c.id, conversations: c })) : [[21, 11], [22, 12], [23, 13], [24, 12], [24, 11], [24, 13]].filter(([c]) => !url.searchParams.get('conversation_id')?.startsWith('in.') || url.searchParams.get('conversation_id').includes(uid(c))).map(([c, u]) => ({ conversation_id: uid(c), user_id: uid(u) }));
  else {
    data = [...(tables[name] ?? [])];
    for (const [k, v] of url.searchParams) if (v.startsWith('eq.')) data = data.filter(x => !(k in x) || String(x[k]) === v.slice(3));
    if (url.searchParams.get('order')?.includes('desc')) data.sort((a, b) => (b.created_at ?? '').localeCompare(a.created_at ?? ''));
    if (url.searchParams.get('limit')) data = data.slice(0, +url.searchParams.get('limit'));
  }
  if (url.pathname.endsWith('/colombe-ai') && q.postDataJSON()?.sdp && voix.repond) return voix.repond(q.postDataJSON().sdp).then(sdp => route.fulfill({ status: 200, headers: { ...cors, 'content-type': 'application/json' }, body: JSON.stringify({ sdp, seconds: 300 }) }));
  if (url.pathname.endsWith('/colombe-ai') && q.postDataJSON()?.sdp) return new Promise(r => setTimeout(r, 60000));
  if (url.pathname.endsWith('/colombe-ai') && q.postDataJSON()?.image) data = { image: exemple, remaining: 2 };
  else if (url.pathname.endsWith('/colombe-ai') && /^Crée/.test(q.postDataJSON()?.prompt ?? '')) data = { answer: 'Voici ta colombe dorée.\n[[image: une colombe dorée]]' };
  else if (url.pathname.endsWith('/colombe-ai') && /^(Cherche|Trouve)/.test(q.postDataJSON()?.prompt ?? '')) data = { answer: 'Une fraction, c’est une part d’un tout partagé en morceaux égaux. Commence par une vidéo courte, puis fais les exercices.', links: [['Vidéos : comprendre les fractions', 'https://www.youtube.com/results?search_query=fractions'], ['Cours et exercices de maths', 'https://fr.khanacademy.org/math'], ['Fraction, définition et exemples', 'https://fr.wikipedia.org/wiki/Fraction_(math%C3%A9matiques)']].map(([title, url]) => ({ title, url })) };
  else if (url.pathname.endsWith('/colombe-ai')) data = { answer: 'Regarde les deux chiffres du bas : 2 et 4. Comment écrire 1/2 avec 4 en bas ?' };
  if (url.pathname.endsWith('/colombe-meteo')) data = process.env.METEO ? { place: 'bunia', name: 'Bunia', hours: Array.from({ length: 30 }, (_, i) => ({ t: new Date(Math.floor(Date.now() / 36e5) * 36e5 + i * 36e5).toISOString(), c: 24 - i % 7, s: i === 3 ? 'rain' : 'partlycloudy_day', r: i === 3 ? 1.2 : 0 })) } : { off: true };
  if (url.pathname.endsWith('/colombe-transcrire')) data = { text: 'Bonjour ! N’oublie pas ton cahier de maths demain matin.' };
  if (q.method() === 'HEAD') return route.fulfill({ status: 200, headers: { ...cors, 'access-control-expose-headers': 'content-range', 'content-range': `0-1/2` } });
  if (q.headers().accept?.includes('object+json') && Array.isArray(data)) data = data[0] ?? null;
  return route.fulfill({ status: 200, headers: { ...cors, 'content-type': 'application/json' }, body: JSON.stringify(data) });
};

const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
const open = async (w, h, signedIn, scale = 1) => {
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: scale, locale: 'fr-FR' });
  page.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
  page.on('console', m => m.type() === 'error' && !/WebSocket|ERR_/.test(m.text()) && console.log('CONSOLE', m.text().slice(0, 400)));
  await page.route(/supabase\.co/, answer);
  await page.routeWebSocket(/supabase\.co/, () => {});
  if (signedIn) await page.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(session));
  if (process.env.THEME) await page.addInitScript(t => localStorage.setItem('flutter.colombe_theme', JSON.stringify(t)), process.env.THEME);
  if (process.env.LANGUE) await page.addInitScript(l => localStorage.setItem('flutter.colombe_language', JSON.stringify(l)), process.env.LANGUE);
  // « Belle journée » s'ouvre seule et décale la liste : fermée, sauf pour ses propres photos.
  if (!process.env.JOURNEE) await page.addInitScript(([k, d]) => localStorage.setItem(k, JSON.stringify(d)), ['flutter.colombe_day_closed_' + me, jour(new Date())]);
  await page.goto(`http://localhost:8099${base}`); await page.waitForTimeout(9000);
  return page;
};

export { voix, exp, server, me, ago, people, conv, msg, messages, feed, school, tables, rpc, user, b64, session, answer, browser, open, base, uid, chromium };
