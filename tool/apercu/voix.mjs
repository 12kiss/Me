// Une vraie conversation avec une fausse COLOMBE : ce qu'on lui montre lui arrive-t-il ?
import { voix, server, browser, open, base } from './scene.mjs';

const shot = async (page, name, wait = 1800) => {
  await page.waitForTimeout(wait);
  const data = (await page.screenshot({ type: 'jpeg', quality: 55 })).toString('base64');
  for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`);
};
// Parler et montrer : une fausse COLOMBE reçoit vraiment les images
const fausse = await browser.newPage(); await fausse.goto(`http://localhost:8099${base}version.json`);
await fausse.evaluate(async () => { await navigator.mediaDevices.getUserMedia({ audio: true }).catch(() => {}); window.recu = []; window.repond = async sdp => { const pc = window.pc = new RTCPeerConnection(); pc.ondatachannel = e => { window.canal = e.channel; e.channel.onmessage = m => window.recu.push(JSON.parse(m.data)); }; await pc.setRemoteDescription({ type: 'offer', sdp }); await pc.setLocalDescription(await pc.createAnswer()); await new Promise(r => { if (pc.iceGatheringState === 'complete') r(); pc.onicegatheringstatechange = () => pc.iceGatheringState === 'complete' && r(); setTimeout(r, 4000); }); return pc.localDescription.sdp; }; });
voix.repond = sdp => fausse.evaluate(s => window.repond(s), sdp);
const dit = text => fausse.evaluate(t => { for (const e of [{ type: 'response.created' }, { type: 'response.output_audio_transcript.delta', delta: t }, { type: 'response.output_audio_transcript.done', transcript: t }, { type: 'response.done', response: { output: [{ type: 'message' }] } }, { type: 'output_audio_buffer.stopped' }]) window.canal?.send(JSON.stringify(e)); }, text);
const vus = async nom => console.log('MONTRE', nom, JSON.stringify(await fausse.evaluate(() => window.recu.splice(0).map(e => e.type + (e.item?.content ? ' ' + e.item.content.map(c => c.type + ':' + (c.text ?? c.image_url).length).join(',') : '')))));
const pf = await open(430, 900, true); pf.on('console', m => console.log('DIT', m.text().slice(0, 300))); await pf.mouse.click(386, 709); await pf.waitForTimeout(1500); await pf.mouse.click(394, 864); await pf.waitForTimeout(9000); await dit('Oui, je t’écoute.'); await shot(pf, 'tel_voix_prete'); await vus('debut');
await pf.evaluate(() => { const c = HTMLInputElement.prototype.click; HTMLInputElement.prototype.click = function () { console.log('CLIC', this.type, this.accept, navigator.userActivation.isActive, document.hasFocus()); this.addEventListener('cancel', () => console.log('ANNULE')); return c.call(this); }; window.addEventListener('focus', () => console.log('FOCUS')); });
await pf.mouse.click(179, 847); await shot(pf, 'tel_montrer_encore'); const choixPdf = pf.waitForEvent('filechooser', { timeout: 9000 }).catch(() => null); await pf.mouse.click(215, 620); await shot(pf, 'tel_apres_clic', 900); const pdf = await choixPdf; if (!pdf) await shot(pf, 'tel_sans_choix');
if (pdf) { const page = (n, t) => `BT /F1 40 Tf 60 700 Td (${t}) Tj 0 -70 Td /F1 24 Tf (Page ${n} : 1/2 + 1/4 = 3/4) Tj ET`; const objets = ['<</Type/Catalog/Pages 2 0 R>>', '<</Type/Pages/Kids[3 0 R 5 0 R]/Count 2>>', ...[[1, 'Les fractions'], [2, 'Exercices']].flatMap(([n, t], i) => [`<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents ${4 + i * 2} 0 R/Resources<</Font<</F1 7 0 R>>>>>>`, `<</Length ${page(n, t).length}>>stream\n${page(n, t)}\nendstream`]), '<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold>>'];
  let corps = '%PDF-1.4\n'; const places = objets.map((o, i) => { const p = corps.length; corps += `${i + 1} 0 obj${o}endobj\n`; return p; }); const xref = corps.length; corps += `xref\n0 8\n0000000000 65535 f \n${places.map(p => String(p).padStart(10, '0') + ' 00000 n \n').join('')}trailer<</Size 8/Root 1 0 R>>\nstartxref\n${xref}\n%%EOF`;
  await pdf.setFiles({ name: 'Cours de maths.pdf', mimeType: 'application/pdf', buffer: Buffer.from(corps, 'latin1') }); await pf.waitForTimeout(9000); await dit('Cette page parle des fractions. Une moitié et un quart font trois quarts. On continue ?'); await shot(pf, 'tel_voix_pdf'); await vus('pdf'); } else console.log('ERREUR PAGE choix du PDF absent');
await pf.mouse.click(179, 847); await shot(pf, 'tel_montrer'); await pf.mouse.click(215, 538); await pf.waitForTimeout(6000); await dit('Je vois la page de COLOMBE. Que veux-tu comprendre ?'); await shot(pf, 'tel_voix_ecran'); await vus('ecran');
await fausse.evaluate(() => window.canal?.send(JSON.stringify({ type: 'input_audio_buffer.speech_started' }))); await pf.waitForTimeout(3000); await vus('parole');
await pf.mouse.click(179, 847); await shot(pf, 'tel_m3'); const choix2 = pf.waitForEvent('filechooser', { timeout: 9000 }).catch(() => null); await pf.mouse.click(215, 620); const pdf2 = await choix2; if (!pdf2) await shot(pf, 'tel_sans2');
console.log('MONTRE second choix', !!pdf2);
await pf.close(); await fausse.close(); delete voix.repond;
await browser.close(); server.close();
