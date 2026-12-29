// Le registre de l'école vu par le secrétaire, puis l'espace du caissier.
import { open, browser, server, tables, rpc, uid, school } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const touche = async (p, nom) => { const b = p.locator('flt-semantics').getByText(nom).or(p.getByRole('button', { name: nom })).last(); try { await b.scrollIntoViewIfNeeded({ timeout: 6000 }); await b.click({ timeout: 6000, force: true }); } catch (e) { console.log('ERREUR touche', nom, String(e).slice(0, 160)); } await p.waitForTimeout(1500); };
const eleves = [['Amani Kambale', 'M', false], ['Baraka Neema', 'F', false], ['Chance Exemple', 'F', true], ['Divine Exemple', 'F', false]].map(([name, sex, account], i) => ({ id: uid(210 + i), name, role: 'student', account, number: `26-000${i + 1}`, sex, born_on: '2014-03-0' + (i + 1), classes: [uid(52)] }));
rpc.colombe_school_people = { manage: true, admin: false, people: [...eleves, { id: uid(12), name: 'Prof. Exemple', role: 'teacher', account: true, classes: [] }, { id: uid(13), name: 'Caisse Exemple', role: 'cashier', account: true, classes: [] }] };
rpc.colombe_pupil_codes = [{ id: uid(210), name: 'Amani Kambale', number: '26-0001', pupil: 'ABCDEFGHJK', parent: 'MNPQRSTUVW' }];
tables.school_membership_requests = [{ id: uid(300), school_id: school, user_id: uid(11), class_id: uid(52), status: 'pending' }];
tables.school_fees = [{ id: uid(301), school_id: school, class_id: null, title: 'Minerval 2e trimestre', amount: 50, currency: 'USD', due_on: '2027-01-15', cancelled_at: null }];
process.env.THEME = 'nuit';
const ouvre = async role => { tables.school_memberships[0].role = role; const p = await open(430, 1000, true); await p.mouse.click(300, 950); await p.waitForTimeout(3000); await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click()); await p.waitForTimeout(800); return p; };
let p = await ouvre('secretary'); await shot(p, 'ca_ecole_nuit', 500); await touche(p, 'Élèves et personnel'); await shot(p, 'ca_cours_nuit'); await touche(p, 'Amani Kambale'); await shot(p, 'ca_un_nuit'); await touche(p, 'Codes d’accès'); await shot(p, 'ca_canal_nuit'); await p.close();
p = await ouvre('secretary'); await touche(p, 'Élèves et personnel'); await touche(p, 'Coller une liste'); await shot(p, 'ca_lecon_nuit'); await p.close();
p = await ouvre('cashier'); await shot(p, 'ca_ecole_blanc', 500); await touche(p, 'Frais scolaires'); await shot(p, 'ca_cours_blanc'); await p.close();
tables.school_memberships.length = 0; p = await ouvre2(); await shot(p, 'ca_un_blanc', 500); await touche(p, 'J’ai un code de l’école'); await shot(p, 'ca_canal_blanc'); await p.close();
async function ouvre2() { const p = await open(430, 1000, true); await p.mouse.click(300, 950); await p.waitForTimeout(3000); await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click()); await p.waitForTimeout(800); return p; }
await browser.close(); server.close();
