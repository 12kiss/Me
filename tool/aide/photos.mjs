// Photographie chaque étape des guides (assets/guides.json) dans la vraie application.
import { mkdir, readFile } from 'node:fs/promises';
import { browser, open, server } from '../apercu/scene.mjs';

const guides = JSON.parse(await readFile('assets/guides.json', 'utf8')), out = 'build/aide';
await mkdir(out, { recursive: true });
const film = async guide => {
  const page = await open(430, 900, guide.start !== 'dehors', 2);
  for (const [i, step] of guide.steps.entries()) {
    await page.waitForTimeout(900);
    await page.screenshot({ path: `${out}/${guide.id}-${i + 1}.png` });
    if (!step.tap || step.stop) continue;
    await page.mouse.move(...step.tap); await page.mouse.down(); await page.waitForTimeout(step.long ? 800 : 60); await page.mouse.up();
    await page.waitForTimeout(900);
    if (step.type) { await page.keyboard.type(step.type); await page.waitForTimeout(900); }
  }
  await page.close(); console.log('GUIDE', guide.id, guide.steps.length);
};
const rest = [...guides];
await Promise.all([0, 1, 2].map(async () => { while (rest.length) await film(rest.shift()); }));
await browser.close(); server.close();
