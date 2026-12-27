// Une vraie conversation avec une fausse COLOMBE : ce qu'on lui montre lui arrive-t-il ?
import { voix, server, browser, open } from './scene.mjs';
import { fausse, dit, vus, donnePdf } from './fausse.mjs';

const shot = async (page, name, wait = 1800) => {
  await page.waitForTimeout(wait);
  const data = (await page.screenshot({ type: 'jpeg', quality: 55 })).toString('base64');
  for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`);
};
// Parler et montrer : une fausse COLOMBE reçoit vraiment les images
const pf = await open(430, 900, true); await pf.mouse.click(386, 709); await pf.waitForTimeout(1500); await pf.mouse.click(394, 864); await pf.waitForTimeout(9000); await dit('Oui, je t’écoute.'); await shot(pf, 'tel_voix_prete'); await vus('debut');
await donnePdf(pf);
  await pf.mouse.click(179, 847); await pf.waitForTimeout(1500); await pf.mouse.click(215, 620); await pf.waitForTimeout(9000); await dit('Cette page parle des fractions. Une moitié et un quart font trois quarts. On continue ?'); await shot(pf, 'tel_voix_pdf'); await vus('pdf'); await pf.mouse.click(247, 610); await pf.waitForTimeout(4000); await shot(pf, 'tel_voix_page2'); await vus('page 2'); }
await pf.mouse.click(179, 847); await shot(pf, 'tel_montrer'); await pf.mouse.click(215, 538); await pf.waitForTimeout(6000); await dit('Je vois la page de COLOMBE. Que veux-tu comprendre ?'); await shot(pf, 'tel_voix_ecran'); await vus('ecran');
await fausse.evaluate(() => window.canal?.send(JSON.stringify({ type: 'input_audio_buffer.speech_started' }))); await pf.waitForTimeout(3000); await vus('parole');
await pf.close(); await fausse.close(); delete voix.repond;
await browser.close(); server.close();
