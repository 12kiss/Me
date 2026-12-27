// Les communautés. À lancer avec COMMUNAUTE=1.
import { open, browser, server } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const p = await open(430, 1100, true); await shot(p, 'co_accueil'); await p.mouse.click(215, 169); await shot(p, 'co_liste', 2500); await p.mouse.click(215, 105); await shot(p, 'co_page', 2500); await p.mouse.click(360, 28); await shot(p, 'co_code'); await p.close();
const n = await open(430, 1100, true); await n.mouse.click(215, 169); await n.waitForTimeout(2000); await n.mouse.click(215, 268); await shot(n, 'co_nouvelle', 2500); await n.mouse.click(28, 28); await n.waitForTimeout(900); await n.mouse.click(215, 316); await n.waitForTimeout(1500); await n.mouse.click(215, 105); await n.keyboard.type('K7MPX2RQ9T'); await n.waitForTimeout(400); await n.keyboard.press('Enter'); await shot(n, 'co_entrer', 2000); await n.close();
process.env.THEME = 'blanc'; const b = await open(320, 640, true); await b.mouse.click(160, 169); await b.waitForTimeout(2000); await b.mouse.click(160, 105); await shot(b, 'co_blanc', 2500); await b.close();
await browser.close(); server.close();
