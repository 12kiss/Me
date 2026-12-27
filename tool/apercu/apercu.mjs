// Photographie la vraie application web avec des données d'exemple.
import { voix, exp, server, me, ago, people, conv, msg, messages, feed, school, tables, rpc, user, b64, session, answer, browser, open, base, uid, chromium } from './scene.mjs';

const shot = async (page, name, wait = 1800) => {
  await page.waitForTimeout(wait);
  const data = (await page.screenshot({ type: 'jpeg', quality: 55 })).toString('base64');
  for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`);
};
const tel = await open(430, 900, false); await shot(tel, 'tel_connexion'); await tel.close();
const p = await open(430, 900, true); const dock = x => p.mouse.click(x, 850);
await shot(p, 'tel_messages'); await p.mouse.click(215, 840); await shot(p, 'tel_constellation'); await p.mouse.click(28, 28); await p.waitForTimeout(900); await dock(48); await p.mouse.click(49, 95); await shot(p, 'tel_statuts'); await p.mouse.click(215, 420); await shot(p, 'tel_voir_statut'); await p.close();
const p2 = await open(430, 900, true); const dock2 = x => p2.mouse.click(x, 850);
await dock2(300); await shot(p2, 'tel_ecole'); await p2.mouse.click(110, 217); await shot(p2, 'tel_devoirs'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.click(320, 217); await shot(p2, 'tel_cours'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.click(110, 352); await shot(p2, 'tel_presences'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900);
await dock2(380); await shot(p2, 'tel_profil'); await p2.mouse.move(215, 600); await p2.mouse.wheel(0, 300); await p2.waitForTimeout(900); await p2.mouse.click(215, 632); await shot(p2, 'tel_appareils'); await p2.mouse.click(215, 109); await shot(p2, 'tel_ajouter_appareil'); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.click(28, 28); await p2.waitForTimeout(900); await p2.mouse.move(215, 500); await p2.mouse.wheel(0, 520); await shot(p2, 'tel_profil_bas'); await p2.mouse.move(215, 500); await p2.mouse.wheel(0, -900); await p2.waitForTimeout(900); await p2.mouse.click(320, 632); await shot(p2, 'tel_outils'); const ret = async () => { await p2.mouse.click(28, 28); await p2.waitForTimeout(900); }; await p2.mouse.click(317, 530); await shot(p2, 'tel_paiement'); await p2.mouse.click(215, 410); await shot(p2, 'tel_mpesa'); await p2.mouse.click(215, 40); await p2.waitForTimeout(900); await ret(); await p2.mouse.click(110, 395); await shot(p2, 'tel_appels'); await ret(); await p2.mouse.click(317, 395); await shot(p2, 'tel_groupes'); await p2.mouse.click(215, 207); await shot(p2, 'tel_nouveau_groupe'); await ret(); await ret(); await ret(); await dock2(300); await p2.waitForTimeout(900); await p2.mouse.click(215, 602); await shot(p2, "tel_niveaux"); await p2.mouse.click(215, 190); await shot(p2, 'tel_primaire'); await ret(); await p2.mouse.click(215, 440); await shot(p2, 'tel_outils_cours'); await p2.mouse.click(215, 320); await p2.waitForTimeout(900); await p2.mouse.move(80, 300); await p2.mouse.down(); await p2.mouse.move(200, 420, { steps: 9 }); await p2.mouse.move(340, 260, { steps: 9 }); await p2.mouse.up(); await shot(p2, 'tel_tableau'); await ret(); await ret(); await ret(); await dock2(215); await shot(p2, 'tel_ia'); await p2.close();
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
// Appels, thèmes et leçon
const pt = await open(430, 900, true); await pt.mouse.click(130, 850); await shot(pt, 'tel_appels_onglet'); await pt.mouse.click(64, 110); await shot(pt, 'tel_reunion'); await pt.mouse.click(215, 40); await pt.waitForTimeout(900);
await pt.mouse.click(48, 850); await pt.waitForTimeout(900); await pt.mouse.click(408, 28); await pt.waitForTimeout(900); await pt.mouse.click(330, 328); await pt.waitForTimeout(900); await pt.mouse.click(320, 170); await shot(pt, 'tel_themes'); await pt.mouse.click(215, 860); await pt.waitForTimeout(3000); await shot(pt, 'tel_theme_profil');
const theme = async (id, then) => { await pt.evaluate(t => localStorage.setItem('flutter.colombe_theme', JSON.stringify(t)), id); await pt.reload(); await pt.waitForTimeout(8000); await shot(pt, 'tel_theme_' + id); if (then) { await pt.mouse.click(215, 372); await shot(pt, 'tel_theme_' + id + '_chat'); } };
await theme('galaxie', true); await theme('aurore'); await theme('neon', true); await theme('ocean'); await theme('braise'); await theme('or', true); await theme('emeraude'); await theme('noir');
const lecon = { title: 'Le cycle de l’eau', intro: 'L’eau du fleuve Congo voyage sans arrêt.', screens: [{ title: 'L’eau fait un tour', text: 'Le soleil chauffe l’eau. Elle monte dans le ciel, forme des nuages, puis retombe en pluie.', kind: 'cycle', items: [['Évaporation', 'Le soleil chauffe l’eau, elle devient vapeur.'], ['Nuages', 'La vapeur se refroidit et forme des gouttes.'], ['Pluie', 'Les gouttes tombent sur la terre.'], ['Fleuve', 'L’eau coule vers le fleuve et l’océan.']].map(([label, detail]) => ({ label, detail, value: 0 })) }, { title: 'La formule de l’eau', text: 'Une molécule d’eau est très petite.', kind: 'formule', items: [{ label: 'H₂O', detail: 'La molécule d’eau', value: 0 }, { label: 'H', detail: 'Deux atomes d’hydrogène', value: 0 }, { label: 'O', detail: 'Un atome d’oxygène', value: 0 }] }], question: { ask: 'Qui chauffe l’eau ?', choices: ['La lune', 'Le soleil', 'Le vent'], right: 1, why: 'Le soleil donne la chaleur.' } };
await pt.evaluate(([k, v]) => { localStorage.setItem('flutter.colombe_theme', '"nuit"'); localStorage.setItem(k, JSON.stringify([v])); }, ['flutter.colombe_lessons_' + me, JSON.stringify({ subject: 'Géographie', lesson: lecon })]);
await pt.reload(); await pt.waitForTimeout(8000); await pt.mouse.click(386, 709); await shot(pt, 'tel_ia_accueil'); await pt.mouse.click(215, 553); await shot(pt, 'tel_lecons'); await pt.mouse.move(215, 600); await pt.mouse.wheel(0, 3000); await pt.waitForTimeout(900); await shot(pt, 'tel_lecons_bas'); await pt.mouse.click(215, 830); await pt.waitForTimeout(1500); await shot(pt, 'tel_lecon'); await pt.close();
const pi = await open(430, 900, true); await pi.mouse.click(386, 709); await pi.waitForTimeout(900); await pi.mouse.click(190, 864); await pi.keyboard.type('Crée l’image d’une colombe dorée'); await pi.waitForTimeout(400); await pi.mouse.click(394, 864); await shot(pi, 'tel_image_ia', 2500); await pi.close();
const pk = await open(430, 900, true); await pk.mouse.click(324, 28); await shot(pk, 'tel_calendrier'); await pk.mouse.move(215, 700); await pk.mouse.wheel(0, 500); await shot(pk, 'tel_calendrier_bas'); await pk.mouse.click(200, 420); await shot(pk, 'tel_calendrier_detail'); await pk.mouse.click(215, 20); await pk.waitForTimeout(900); await pk.mouse.click(330, 858); await shot(pk, 'tel_tache'); await pk.close();
const pn = await open(430, 900, true); await pn.mouse.click(386, 768); await pn.waitForTimeout(900); await pn.mouse.click(215, 748); await shot(pn, 'tel_nouveau_contact'); await pn.mouse.click(215, 60); await pn.waitForTimeout(900); await pn.mouse.click(408, 28); await pn.waitForTimeout(900); await pn.mouse.click(330, 136); await shot(pn, 'tel_contacts'); await pn.close();
const ps = await open(430, 900, true); await ps.mouse.move(215, 600); await ps.mouse.wheel(0, 420); await shot(ps, 'tel_suggestions'); await ps.close();
const p7 = await open(430, 900, true); await p7.mouse.click(215, 448); await shot(p7, 'tel_coche'); await p7.close();
const p8 = await open(430, 900, true);
const film = await p8.context().newCDPSession(p8), vues = []; film.on('Page.screencastFrame', f => { vues.push(f.data); film.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {}); });
await film.send('Page.startScreencast', { format: 'jpeg', quality: 60 }); await p8.waitForTimeout(500); vues.length = 0; await p8.mouse.click(300, 90); await p8.waitForTimeout(1500); await film.send('Page.stopScreencast'); console.log('ONDE images', vues.length);
for (const [n, k] of [[1, .15], [2, .35], [3, .6]]) { const d = vues[Math.floor(vues.length * k)] ?? ''; for (let i = 0; i * 6000 < d.length; i++) console.log(`IMG tel_onde${n} ${i} ${d.slice(i * 6000, (i + 1) * 6000)}`); }
await p8.mouse.click(215, 850); await p8.waitForTimeout(1500); await p8.mouse.click(360, 431); await p8.waitForTimeout(1500); await p8.mouse.click(36, 864); await shot(p8, 'tel_ia_joindre');
const choix = p8.waitForEvent('filechooser', { timeout: 6000 }).catch(() => null); await p8.mouse.click(261, 776); const fichier = await choix;
if (fichier) { await fichier.setFiles({ name: 'Exercice de maths.txt', mimeType: 'text/plain', buffer: Buffer.from('Calcule 1/2 + 1/4') }); await shot(p8, 'tel_ia_fichier'); await p8.mouse.click(230, 864); await p8.waitForTimeout(400); await p8.keyboard.type('Comment je commence ?'); await p8.mouse.click(394, 864); await shot(p8, 'tel_ia_reponse'); } else console.log('ERREUR PAGE choix de fichier absent');
await p8.close();
const p9 = await open(430, 900, true); await p9.mouse.click(300, 850); await p9.waitForTimeout(800); await p9.close();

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
// La mémoire et un cours complet
const cours = { subject: 'Intelligence artificielle', level: 'Université', plan: { title: 'Créer une intelligence artificielle', aim: 'À la fin, tu sauras construire et vérifier un petit modèle.', chapters: [['Ce qu’est un modèle', 'Expliquer comment une machine apprend.'], ['Préparer les données', 'Choisir et nettoyer des exemples.'], ['Un premier modèle', 'Entraîner un modèle qui classe des photos.'], ['Mesurer les erreurs', 'Dire si un modèle est fiable.'], ['Une IA juste', 'Reconnaître un modèle injuste.'], ['Ton projet', 'Construire ton propre modèle.']].map(([title, goal]) => ({ title, goal })) }, lessons: {}, done: [0, 1] };
tables.ai_chats = [['Les fractions : 1/2 + 1/4', 4400], ['Écrire une lettre de motivation', 8900], ['À voix haute', 13000]].map(([title, min], i) => ({ id: uid(300 + i), user_id: me, title, updated_at: ago(min) }));
tables.ai_messages = [['assistant', 'Oui ! 3 morceaux sur 4, donc 3/4. On essaie 1/3 + 1/6 ?'], ['user', '3 morceaux ?'], ['assistant', 'Coupe un pain en 4. 1/2, c’est 2 morceaux. Combien de morceaux avec le quart ?'], ['user', 'Explique-moi 1/2 + 1/4']].map(([role, body], i) => ({ id: 10 - i, chat_id: uid(300), user_id: me, role, body, spoken: false }));
tables.ai_memory = [{ user_id: me, enabled: true, notes: 'Étudie les fractions en 6e.\nSait additionner avec le même chiffre en bas.\nExercice en cours : 1/3 + 1/6.\nAime les exemples du marché.' }];
const pm = await open(430, 900, true); await pm.mouse.click(386, 709); await shot(pm, 'tel_ia_reprendre'); await pm.mouse.click(360, 28); await shot(pm, 'tel_ia_discussions'); await pm.mouse.click(180, 420); await shot(pm, 'tel_ia_reprise');
delete tables.ai_chats; await pm.evaluate(([k, v]) => localStorage.setItem(k, JSON.stringify([v])), ['flutter.colombe_courses_' + me, JSON.stringify(cours)]);
await pm.reload(); await pm.waitForTimeout(8000); await pm.mouse.click(386, 709); await pm.waitForTimeout(1500); await pm.mouse.click(215, 553); await pm.waitForTimeout(1500); await pm.mouse.move(215, 600); await pm.mouse.wheel(0, 700); await shot(pm, 'tel_matieres'); await pm.mouse.wheel(0, 3000); await pm.waitForTimeout(900); await pm.mouse.click(215, 830); await shot(pm, 'tel_cours'); await pm.close();
// Parler et montrer : une fausse COLOMBE reçoit vraiment les images
const fausse = await browser.newPage(); await fausse.goto(`http://localhost:8099${base}version.json`);
await fausse.evaluate(async () => { await navigator.mediaDevices.getUserMedia({ audio: true }).catch(() => {}); window.recu = []; window.repond = async sdp => { const pc = window.pc = new RTCPeerConnection(); pc.ondatachannel = e => { window.canal = e.channel; e.channel.onmessage = m => window.recu.push(JSON.parse(m.data)); }; await pc.setRemoteDescription({ type: 'offer', sdp }); await pc.setLocalDescription(await pc.createAnswer()); await new Promise(r => { if (pc.iceGatheringState === 'complete') r(); pc.onicegatheringstatechange = () => pc.iceGatheringState === 'complete' && r(); setTimeout(r, 4000); }); return pc.localDescription.sdp; }; });
voix.repond = sdp => fausse.evaluate(s => window.repond(s), sdp);
const dit = text => fausse.evaluate(t => { for (const e of [{ type: 'response.created' }, { type: 'response.output_audio_transcript.delta', delta: t }, { type: 'response.output_audio_transcript.done', transcript: t }, { type: 'response.done', response: { output: [{ type: 'message' }] } }, { type: 'output_audio_buffer.stopped' }]) window.canal?.send(JSON.stringify(e)); }, text);
const vus = async nom => console.log('MONTRE', nom, JSON.stringify(await fausse.evaluate(() => window.recu.splice(0).map(e => e.type + (e.item?.content ? ' ' + e.item.content.map(c => c.type + ':' + (c.text ?? c.image_url).length).join(',') : '')))));
const pf = await open(430, 900, true); await pf.mouse.click(386, 709); await pf.waitForTimeout(1500); await pf.mouse.click(394, 864); await pf.waitForTimeout(9000); await dit('Oui, je t’écoute.'); await shot(pf, 'tel_voix_prete'); await vus('debut');
await pf.mouse.click(179, 847); await shot(pf, 'tel_montrer'); await pf.mouse.click(215, 590); await pf.waitForTimeout(6000); await dit('Je vois la page de COLOMBE. Que veux-tu comprendre ?'); await shot(pf, 'tel_voix_ecran'); await vus('ecran');
await fausse.evaluate(() => window.canal?.send(JSON.stringify({ type: 'input_audio_buffer.speech_started' }))); await pf.waitForTimeout(3000); await vus('parole');
await pf.mouse.click(179, 847); await pf.waitForTimeout(1500); const choixPdf = pf.waitForEvent('filechooser', { timeout: 9000 }).catch(() => null); await pf.mouse.click(215, 666); const pdf = await choixPdf;
if (pdf) { const page = (n, t) => `BT /F1 40 Tf 60 700 Td (${t}) Tj 0 -70 Td /F1 24 Tf (Page ${n} : 1/2 + 1/4 = 3/4) Tj ET`; const objets = ['<</Type/Catalog/Pages 2 0 R>>', '<</Type/Pages/Kids[3 0 R 5 0 R]/Count 2>>', ...[[1, 'Les fractions'], [2, 'Exercices']].flatMap(([n, t], i) => [`<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents ${4 + i * 2} 0 R/Resources<</Font<</F1 7 0 R>>>>>>`, `<</Length ${page(n, t).length}>>stream\n${page(n, t)}\nendstream`]), '<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold>>'];
  let corps = '%PDF-1.4\n'; const places = objets.map((o, i) => { const p = corps.length; corps += `${i + 1} 0 obj${o}endobj\n`; return p; }); const xref = corps.length; corps += `xref\n0 8\n0000000000 65535 f \n${places.map(p => String(p).padStart(10, '0') + ' 00000 n \n').join('')}trailer<</Size 8/Root 1 0 R>>\nstartxref\n${xref}\n%%EOF`;
  await pdf.setFiles({ name: 'Cours de maths.pdf', mimeType: 'application/pdf', buffer: Buffer.from(corps, 'latin1') }); await pf.waitForTimeout(9000); await dit('Cette page parle des fractions. Une moitié et un quart font trois quarts. On continue ?'); await shot(pf, 'tel_voix_pdf'); await vus('pdf'); } else console.log('ERREUR PAGE choix du PDF absent');
await pf.close(); await fausse.close(); delete voix.repond;
await browser.close();
const navigateur = await chromium.launch(); const open2 = async (w, h) => { const page = await navigateur.newPage({ viewport: { width: w, height: h }, locale: 'fr-FR' }); await page.route(/supabase\.co/, answer); await page.routeWebSocket(/supabase\.co/, () => {}); await page.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(session)); await page.goto(`http://localhost:8099${base}`); await page.waitForTimeout(9000); return page; };
const pc = await open2(1360, 820); await shot(pc, 'pc_messages'); await pc.mouse.click(300, 372); await shot(pc, 'pc_conversation'); await pc.mouse.click(56, 525); await shot(pc, 'pc_tableau'); await pc.mouse.click(56, 665); await shot(pc, 'pc_aide'); await pc.mouse.click(56, 105); await pc.waitForTimeout(900); await pc.mouse.click(345, 28); await shot(pc, 'pc_calendrier'); await pc.close();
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
