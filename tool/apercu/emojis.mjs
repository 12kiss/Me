// Le clavier d'emojis et les réactions, dans une vraie discussion.
import { open, browser, server } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
const p = await open(430, 900, true); await p.mouse.click(215, 372); await p.waitForTimeout(2500); await p.mouse.click(35, 864); await shot(p, 'em_clavier', 6000);
await p.mouse.click(372, 622); await shot(p, 'em_choix'); await p.mouse.click(20, 622); await p.waitForTimeout(800); await p.keyboard.type('fete'); await shot(p, 'em_cherche', 5000); await p.close();
const r = await open(430, 900, true); await r.mouse.click(215, 372); await r.waitForTimeout(2500); await r.mouse.move(80, 808); await r.mouse.down(); await r.waitForTimeout(900); await r.mouse.up(); await shot(r, 'em_message'); await r.mouse.click(+process.env.PLUS || 345, 560); await shot(r, 'em_reagir', 3000); await r.close();
await browser.close(); server.close();
