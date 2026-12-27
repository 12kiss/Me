// Les écrans montrés sur colombeapp.com, pris dans la vraie application du jour, avec des données d'exemple.
import { mkdir } from 'node:fs/promises';
import { ago, base, browser, me, open, server, tables, uid } from '../apercu/scene.mjs';

const out = 'build/ecrans'; await mkdir(out, { recursive: true });
const msg = (n, sender, body, minutes, more = {}) => ({ ...tables.messages[0], id: uid(n), conversation_id: uid(21), sender_id: sender, body, created_at: ago(minutes), reply_to: null, ...more });
const amina = uid(11);
tables.messages = [...tables.messages.filter(m => m.conversation_id !== uid(21)),
  msg(71, amina, 'Bonjour ! Le cours commence à 10 h.', 58), msg(72, me, 'J’arrive 👍', 55), msg(73, amina, 'N’oublie pas l’exercice 3, il est noté.', 47),
  msg(74, me, 'Je l’ai fini hier soir avec COLOMBE IA.', 44, { reply_to: uid(73) }), msg(75, amina, 'Bravo ! Elle t’a donné la réponse ?', 40), msg(76, me, 'Non, elle m’a posé des questions jusqu’à ce que je trouve 😄', 38),
  msg(77, amina, 'C’est encore mieux. On révise les fractions samedi ?', 20), msg(78, me, 'Oui, on fait une réunion vidéo à quatre.', 12), msg(79, amina, 'D’accord 😂', 5)];
const item = (label, detail) => ({ label, detail, value: 0 });
const lecon = { subject: 'Géographie', lesson: { title: 'Le cycle de l’eau', intro: 'L’eau du fleuve Congo voyage sans arrêt.', screens: [
  { title: 'L’eau fait un tour', text: 'Le soleil chauffe l’eau. Elle monte dans le ciel, forme des nuages, puis retombe en pluie.', kind: 'cycle', items: [item('Évaporation', 'Le soleil chauffe l’eau, elle devient vapeur.'), item('Nuages', 'La vapeur se refroidit et forme des gouttes.'), item('Pluie', 'Les gouttes tombent sur la terre.'), item('Fleuve', 'L’eau coule vers le fleuve et l’océan.')] },
  { title: 'Une molécule', text: 'Une goutte en contient énormément.', kind: 'formule', items: [item('H₂O', 'La molécule d’eau')] }],
  question: { ask: 'Qui chauffe l’eau ?', choices: ['La lune', 'Le soleil', 'Le vent'], right: 1, why: 'Le soleil donne la chaleur.' } } };
const shot = async (page, name, wait = 1600) => { await page.waitForTimeout(wait); await page.screenshot({ path: `${out}/${name}.png` }); console.log('ECRAN', name); };
const tap = async (page, x, y, wait = 1200) => { await page.mouse.click(x, y); await page.waitForTimeout(wait); };
const prefs = async (page, values) => { await page.evaluate(v => { for (const [k, x] of Object.entries(v)) localStorage.setItem('flutter.' + k, JSON.stringify(x)); }, values); await page.reload(); await page.waitForTimeout(8000); };
const home = page => page.goto(`http://localhost:8099${base}`).then(() => page.waitForTimeout(8000));
const saved = { ['colombe_lessons_' + me]: [JSON.stringify(lecon)] };

const tel = async () => {
  const p = await open(430, 900, true, 1.4);
  await shot(p, 'e-liste'); await tap(p, 215, 300); await shot(p, 'e-chat'); await tap(p, 28, 32);
  await tap(p, 130, 850); await shot(p, 'e-appels'); await tap(p, 300, 850); await shot(p, 'e-ecole');
  await tap(p, 110, 217); await shot(p, 'e-devoirs'); await tap(p, 28, 28); await tap(p, 110, 352); await shot(p, 'e-presences'); await tap(p, 28, 28);
  await tap(p, 48, 850); await tap(p, 386, 709); await shot(p, 'e-ia'); await tap(p, 215, 367); await shot(p, 'e-voix', 700); await p.close();
};
const lecture = async () => {
  const p = await open(430, 900, true, 1.4); await prefs(p, saved);
  await tap(p, 386, 709); await tap(p, 215, 553); await p.mouse.move(215, 600); await p.mouse.wheel(0, 1200); await p.waitForTimeout(900); await tap(p, 215, 830); await shot(p, 'e-lecon'); await p.close();
};
const ciels = async ids => {
  const p = await open(430, 900, true, 1.4);
  for (const id of ids) { await prefs(p, { colombe_theme: id }); await shot(p, 'th-' + id, 500); }
  if (ids.includes('nuit')) { await tap(p, 408, 28); await tap(p, 330, 328); await shot(p, 'e-themes'); }
  await p.close();
};
// Barre de gauche de l'ordinateur : une place tous les 70 points.
const large = async (sign, w, h) => {
  const p = await open(w, h, true); const rail = n => tap(p, 46, 105 + 70 * n);
  await tap(p, 250, 300); await shot(p, `${sign}-chat`); await rail(1); await shot(p, `${sign}-appels`); await rail(3); await shot(p, `${sign}-ecole`);
  await prefs(p, saved); await rail(7);
  await p.screenshot({ path: `${out}/essai-${sign}.png` });
  await tap(p, (w + 92) / 2, sign === 'p' ? 560 : 550); await p.mouse.move((w + 92) / 2, 400); await p.mouse.wheel(0, 2000); await p.waitForTimeout(900); await shot(p, `essai2-${sign}`, 100); await tap(p, (w + 92) / 2, h - 66); await shot(p, `${sign}-lecon`); await p.close();
};
await Promise.all([tel().then(lecture), ciels(['nuit', 'galaxie', 'aurore']).then(() => large('p', 1360, 820)), ciels(['neon', 'ocean', 'braise']).then(() => large('t', 1024, 768)), ciels(['or', 'emeraude', 'noir'])]);
await browser.close(); server.close();
