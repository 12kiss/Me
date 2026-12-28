// L'atelier photo, la photo d'école demandée, et le bulletin imprimé.
import { open, browser, server, tables, uid, school, me, ago } from './scene.mjs';
import { execSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
const put = (name, data) => { for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); put(name, (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64')); };
try { execSync('pdftoppm -r 80 -jpeg -singlefile build/bulletin.pdf bulletin'); put('ph_bulletin', readFileSync('bulletin.jpg').toString('base64')); } catch (e) { console.log('ERREUR PDF', String(e).slice(0, 300)); }
const p = await open(430, 1000, true); await p.mouse.click(250, 446); await p.waitForTimeout(2000); await p.mouse.click(344, 967); await shot(p, 'ph_menu');
for (const y of [835, 800, 860, 770]) { const choix = p.waitForEvent('filechooser', { timeout: 2500 }).catch(() => null); await p.mouse.click(169, y); const c = await choix; if (c) { await c.setFiles(process.env.PHOTO); break; } }
await shot(p, 'ph_atelier', 5000); await p.mouse.click(215, 800); await shot(p, 'ph_filtre'); await p.mouse.click(215, 918); await shot(p, 'ph_reglages'); await p.mouse.click(355, 918); await shot(p, 'ph_cadrer'); await p.close();
tables.school_memberships[0].created_at = ago(60 * 24); const s = await open(430, 1000, true); await s.mouse.click(300, 950); await shot(s, 'ph_ecole', 2500); await s.close();
tables.school_memberships[0].created_at = ago(60 * 24 * 9); process.env.THEME = 'blanc'; const b = await open(430, 1000, true); await b.mouse.click(300, 950); await shot(b, 'ph_ecole_obligatoire', 2500); await b.mouse.click(380, 950); await shot(b, 'ph_profil', 2500); await b.close();
await browser.close(); server.close();
