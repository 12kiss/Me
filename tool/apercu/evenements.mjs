// « Belle journée » avec des événements datés, et les réglages de mise à jour.
import { open, browser, server, tables } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const at = (d, h) => { const x = new Date(); x.setDate(x.getDate() + d); x.setHours(h, 0, 0, 0); return x.toISOString(); };
tables.school_events = [...(tables.school_events ?? []), ...[['Mariage de Grâce', 9, 14], ['Réunion des parents', 1, 8], ['Fête de l’école', 16, 10]].map(([title, d, h], i) => ({ id: `ev-${i}`, title, description: '', starts_at: at(d, h), ends_at: at(d, h + 2), user_id: 'x', is_shared: true }))];
for (const theme of ['nuit', 'blanc']) { process.env.THEME = theme; const p = await open(430, 1100, true); await shot(p, `ev_${theme}`, 2500); await p.close(); }
delete process.env.THEME; const petit = await open(320, 900, true); await shot(petit, 'ev_petit', 2500); await petit.close();
await browser.close(); server.close();
