// Un vrai appel entre deux navigateurs : est-ce que ça sonne, est-ce qu'on s'entend ?
import { server, me, session, user, b64, exp, answer, browser, base, uid } from './scene.mjs';

const samuel = uid(12), appels = new Map(), prises = new Set();
const shot = async (page, name, wait = 800) => {
  await page.waitForTimeout(wait);
  const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64');
  for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`);
};
// Un faux salon : ce qu'une personne envoie arrive à l'autre, comme sur le vrai serveur.
const salon = ws => {
  const prise = { ws, salles: new Set() }; prises.add(prise); ws.onClose(() => prises.delete(prise));
  ws.onMessage(raw => {
    let m; try { m = JSON.parse(raw); } catch { return; }
    const liste = Array.isArray(m), [jr, ref, topic, event, payload] = liste ? m : [m.join_ref, m.ref, m.topic, m.event, m.payload];
    const dire = (p, j, r, e, d) => p.ws.send(JSON.stringify(liste ? [j, r, topic, e, d] : { join_ref: j, ref: r, topic, event: e, payload: d }));
    if (event === 'broadcast') { for (const p of prises) if (p !== prise && p.salles.has(topic)) dire(p, null, null, 'broadcast', payload); return; }
    if (event === 'phx_join') prise.salles.add(topic);
    if (event === 'phx_leave') prise.salles.delete(topic);
    dire(prise, jr, ref, 'phx_reply', { status: 'ok', response: event === 'phx_join' ? { postgres_changes: (payload?.config?.postgres_changes ?? []).map((c, i) => ({ ...c, id: i + 1 })) } : {} });
  });
};
const ouvrir = async (qui, nom, { sourd = false } = {}) => {
  const page = await browser.newPage({ viewport: { width: 430, height: 900 }, locale: 'fr-FR' }); page.nom = nom;
  page.on('pageerror', e => console.log('ERREUR PAGE', nom, String(e).slice(0, 400)));
  const s = { ...session, access_token: `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: qui, exp, aal: 'aal1', role: 'authenticated', amr: [] })}.exemple`, user: { ...user, id: qui } };
  await page.route(/supabase\.co/, route => {
    const r = route.request(), rpc = new URL(r.url()).pathname.split('/rpc/')[1]; const p = rpc && r.method() === 'POST' ? r.postDataJSON() ?? {} : {}; const a = appels.get(p.p_call_id);
    const rendre = d => route.fulfill({ status: 200, headers: { 'access-control-allow-origin': '*', 'content-type': 'application/json' }, body: JSON.stringify(d) });
    if (r.method() !== 'POST' || !rpc) return answer(route);
    if (rpc === 'colombe_ring') { appels.set(p.p_call_id, { ...p, de: qui, rang: 0, la: true }); return rendre(null); }
    if (rpc === 'colombe_call_rang') { if (a && a.p_target === qui) a.rang = 1; return rendre(null); }
    if (rpc === 'colombe_call_progress') return rendre({ total: a ? 1 : 0, rang: a?.rang ?? 0, refused: 0 });
    if (rpc === 'colombe_call_done') { if (a) a.la = false; return rendre(null); }
    if (rpc === 'colombe_incoming_calls') return rendre([...appels.values()].filter(x => x.la && x.p_target === qui).map(x => ({ call_id: x.p_call_id, conversation_id: x.p_conversation, conversation_title: 'David Exemple', from_user_id: x.de, host_user_id: x.de, group_call: x.p_group, offer: x.p_offer })));
    return answer(route);
  });
  await page.routeWebSocket(/supabase\.co/, sourd ? () => {} : salon);
  const jour = new Date(), date = `${jour.getFullYear()}-${String(jour.getMonth() + 1).padStart(2, '0')}-${String(jour.getDate()).padStart(2, '0')}`;
  await page.addInitScript(([k, d]) => localStorage.setItem(k, JSON.stringify(d)), ['flutter.colombe_day_closed_' + qui, date]);
  await page.addInitScript(x => {
    localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', x); window.pcs = []; window.sons = [];
    const V = window.RTCPeerConnection; window.RTCPeerConnection = class extends V { constructor(...a) { super(...a); window.pcs.push(this); } };
    const joue = HTMLMediaElement.prototype.play; HTMLMediaElement.prototype.play = function () { const n = /sons\/(\w+)/.exec(this.currentSrc || this.src)?.[1]; if (n && window.sons.at(-1) !== n) window.sons.push(n); return joue.call(this); };
  }, JSON.stringify(s));
  await page.goto(`http://localhost:8099${base}`); await page.waitForTimeout(9000); return page;
};
const etat = async (page, quand) => { const e = await page.evaluate(async () => { const pc = window.pcs.at(-1); if (!pc) return { sons: window.sons }; let son = 0, image = 0; if (pc.connectionState !== 'closed') for (const s of (await pc.getStats()).values()) if (s.type === 'inbound-rtp') s.kind === 'audio' ? son += s.bytesReceived : image += s.framesDecoded ?? 0; return { lien: pc.connectionState, signal: pc.signalingState, son, image, sons: window.sons }; }); console.log('APPEL', quand, page.nom, JSON.stringify(e)); return e; };

const david = await ouvrir(me, 'david'), lui = await ouvrir(samuel, 'samuel'); let rate = 0;
const voit = async page => { await page.locator('flt-semantics-placeholder').dispatchEvent('click').catch(() => {}); await page.waitForTimeout(700); };
const bouton = (page, nom) => page.getByRole('button', { name: nom }).first();
const presse = async (page, nom) => { try { await bouton(page, nom).click({ timeout: 9000 }); } catch { rate++; console.log('APPEL RATÉ bouton absent', page.nom, nom); await shot(page, `tel_absent_${rate}`); } };
const verifie = (nom, ok) => { if (!ok) rate++; console.log('APPEL', ok ? 'OK' : 'RATÉ', nom); };
const dit = async (page, texte, delai = 12000) => page.waitForFunction(t => { const lire = r => [...r.querySelectorAll('*')].some(e => (e.getAttribute('aria-label') ?? '').includes(t) || (e.childElementCount === 0 && (e.textContent ?? '').includes(t)) || (e.shadowRoot && lire(e.shadowRoot))); return lire(document); }, texte, { timeout: delai }).then(() => true, () => false);

await voit(david); await voit(lui); await david.mouse.click(215, 372); await david.waitForTimeout(2500);
// 1. L'appel audio : préparer, chercher, sonner
await david.mouse.click(369, 33); await shot(david, 'tel_appel_1', 1200);
verifie('l’appelant voit « Ça sonne »', await dit(david, 'Ça sonne…', 25000)); await shot(david, 'tel_appel_2'); await shot(lui, 'tel_appel_3');
let e = await etat(david, 'ça sonne'); verifie('tonalité de sonnerie', e.sons.at(-1) === 'sonne'); verifie('sonnerie d’appel reçu', (await etat(lui, 'ça sonne')).sons.at(-1) === 'entrant');
// 2. Répondre : on s'entend dans les deux sens
await presse(lui, 'Répondre'); await lui.waitForTimeout(11000); e = await etat(david, 'répondu'); const f = await etat(lui, 'répondu');
verifie('appel relié', e.lien === 'connected' && f.lien === 'connected'); verifie('le son arrive des deux côtés', e.son > 2000 && f.son > 2000); await shot(david, 'tel_appel_4');
// 3. La vidéo s'active en cours d'appel, d'un côté puis de l'autre
await presse(david, 'Activer la vidéo'); await david.waitForTimeout(5000); verifie('la vidéo arrive chez lui', (await etat(lui, 'vidéo')).image > 5); await shot(lui, 'tel_appel_5');
await presse(lui, 'Activer la vidéo'); await lui.waitForTimeout(5000); verifie('sa vidéo arrive aussi', (await etat(david, 'vidéo')).image > 5); await shot(david, 'tel_appel_6');
await presse(david, 'Couper la vidéo'); await shot(lui, 'tel_appel_7', 1500);
// 3 bis. Le réseau change pendant l'appel : on se retrouve sans raccrocher
const chemin = page => page.evaluate(() => /ice-ufrag:(\S+)/.exec(window.pcs.at(-1).localDescription.sdp)[1]);
const avant = await chemin(david); await david.evaluate(() => { const pc = window.pcs.at(-1); Object.defineProperty(pc, 'connectionState', { configurable: true, get: () => 'disconnected' }); pc.dispatchEvent(new Event('connectionstatechange')); });
verifie('l’écran dit que le réseau est faible', await dit(david, 'on se reconnecte', 4000)); await david.waitForTimeout(9000); await david.evaluate(() => { const pc = window.pcs.at(-1); delete pc.connectionState; pc.dispatchEvent(new Event('connectionstatechange')); }); await david.waitForTimeout(3000);
{ const x = await etat(david, 'repris'), y = x.son; await david.waitForTimeout(3000); verifie('nouveau chemin trouvé, l’appel continue', avant !== await chemin(david) && x.lien === 'connected' && (await etat(david, 'repris 2')).son > y); }
await presse(david, 'Couper le micro'); verifie('l’autre voit le micro coupé', await dit(lui, 'Son micro est coupé', 5000)); await presse(david, 'Remettre le micro');
// 4. Raccrocher ferme l'appel des deux côtés
await presse(david, 'Raccrocher'); verifie('l’autre voit la fin', await dit(lui, 'Appel terminé', 5000)); await lui.waitForTimeout(3500); verifie('plus aucun lien', (await etat(lui, 'fini')).lien === 'closed');
// 5. Refuser
await david.waitForTimeout(1500); await david.mouse.click(369, 33); await dit(lui, 'Appel audio entrant', 25000); await lui.waitForTimeout(1500); await presse(lui, 'Refuser'); verifie('l’appelant voit le refus', await dit(david, 'Appel refusé', 9000)); await shot(david, 'tel_appel_8');
// 6. Rappeler, puis raccrocher avant la réponse : l'autre ne sonne plus
await presse(david, 'Rappeler'); await dit(lui, 'Appel audio entrant', 25000); await lui.waitForTimeout(2500); await presse(david, 'Raccrocher'); await lui.waitForTimeout(4500); verifie('l’écran d’appel se ferme', !(await dit(lui, 'Appel audio entrant', 500))); await shot(lui, 'tel_appel_9');
// 7. Un téléphone éteint : on ne prétend pas qu'il sonne
await lui.close(); await david.waitForTimeout(1500); await david.mouse.click(369, 33); await david.waitForTimeout(24000); verifie('téléphone éteint : pas de fausse sonnerie', await dit(david, 'n’a pas encore sonné', 3000)); await shot(david, 'tel_appel_10'); await etat(david, 'éteint');
await david.setViewportSize({ width: 780, height: 360 }); await shot(david, 'tel_couche', 1200); await david.setViewportSize({ width: 1360, height: 820 }); await shot(david, 'pc_appel', 1200);
console.log('APPEL BILAN', rate === 0 ? 'TOUT PASSE' : `${rate} RATÉ`);
await browser.close(); server.close(); process.exitCode = rate ? 1 : 0;
