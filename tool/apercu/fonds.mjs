// La page des fonds, puis une discussion avec le fond choisi.
import { open, browser, server } from './scene.mjs';
const shot = async (page, name, wait = 1500) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
for (const theme of ['nuit', 'blanc']) {
  process.env.THEME = theme; const p = await open(430, 1000, true); await p.mouse.click(250, 446); await p.waitForTimeout(2000); await p.mouse.click(408, 28); await p.waitForTimeout(900); await p.mouse.click(330, 285); await shot(p, `fp_${theme}_page`, 2500);
  await p.mouse.click(theme === 'nuit' ? 370 : 60, theme === 'nuit' ? 500 : 640); await shot(p, `fp_${theme}_choisi`); await p.mouse.click(28, 28); await shot(p, `fp_${theme}_discussion`); await p.close();
}
await browser.close(); server.close();
