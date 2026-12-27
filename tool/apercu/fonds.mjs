// Les couleurs des icônes et le fond des discussions.
import { open, browser, server } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
for (const theme of ['nuit', 'blanc']) {
  process.env.THEME = theme; const p = await open(430, 1000, true); await shot(p, `fo_${theme}_accueil`); await p.mouse.click(300, 950); await shot(p, `fo_${theme}_ecole`, 2500); await p.mouse.click(380, 950); await shot(p, `fo_${theme}_profil`, 2500); await p.close();
  const d = await open(430, 1000, true); await d.mouse.click(250, 446); await shot(d, `fo_${theme}_discussion`, 2500); await d.mouse.click(408, 28); await shot(d, `fo_${theme}_menu`); await d.close();
  const r = await open(430, 1100, true); await r.mouse.click(408, 28); await r.waitForTimeout(900); await r.mouse.click(330, 376); await shot(r, `fo_${theme}_affichage`); await r.close();
}
await browser.close(); server.close();
