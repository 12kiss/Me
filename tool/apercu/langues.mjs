// Les mêmes pages dans les langues complètes : reste-t-il du français ?
import { open, browser, server } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
for (const langue of ['en', 'ln']) {
  process.env.LANGUE = langue; const p = await open(430, 1500, true);
  await shot(p, `la_${langue}_accueil`); await p.mouse.click(300, 1450); await shot(p, `la_${langue}_ecole`, 2500); await p.mouse.click(380, 1450); await shot(p, `la_${langue}_profil`, 2500); await p.close();
}
process.env.LANGUE = 'sw'; const s = await open(430, 900, true); await s.mouse.click(46, 372); await shot(s, 'la_photo', 2000); await s.keyboard.press('Escape'); await s.waitForTimeout(900); await s.mouse.click(215, 372); await shot(s, 'la_sw_discussion', 2500); await s.close();
await browser.close(); server.close();
