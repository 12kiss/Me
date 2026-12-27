// « Belle journée », le calendrier et les horaires. À lancer avec JOURNEE=1 METEO=1.
import { open, browser, server, tables, answer, session, b64, exp, me, base } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const p = await open(430, 900, true); await shot(p, 'jo_carte');
await p.mouse.click(318, 28); await shot(p, 'jo_calendrier'); await p.mouse.wheel(0, 500); await shot(p, 'jo_calendrier_bas'); await p.close();
const petit = await open(320, 640, true); await shot(petit, 'jo_petit'); await petit.close();
process.env.THEME = 'blanc'; const b = await open(430, 900, true); await shot(b, 'jo_blanc'); await b.close(); delete process.env.THEME;
const large = await open(1366, 768, true); await shot(large, 'jo_pc'); await large.close();
// L'espace de l'élève, puis celui de la direction avec la page Horaires.
const eleve = await open(430, 1500, true); await eleve.mouse.click(300, 1450); await shot(eleve, 'jo_ecole', 2500); await eleve.close();
tables.school_memberships[0].role = 'admin';
const direction = { ...session, access_token: `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: me, exp, aal: 'aal2', role: 'authenticated', amr: [] })}.exemple` };
const d = await browser.newPage({ viewport: { width: 430, height: 1500 }, locale: 'fr-FR' });
d.on('pageerror', e => console.log('ERREUR PAGE', String(e).slice(0, 400)));
await d.route(/supabase\.co/, answer); await d.routeWebSocket(/supabase\.co/, () => {});
await d.addInitScript(s => localStorage.setItem('sb-tcwztbxkuuogwjhtykyl-auth-token', s), JSON.stringify(direction));
await d.goto(`http://localhost:8099${base}`); await d.waitForTimeout(9000); await d.mouse.click(300, 1450); await d.waitForTimeout(2000); await d.mouse.click(215, 1012); await shot(d, 'jo_direction', 2500); await d.mouse.click(319, 462); await shot(d, 'jo_horaires', 2500); await d.mouse.click(180, 150); await shot(d, 'jo_modifier'); await d.close();
await browser.close(); server.close();
