// Écrire directement : le bandeau d'une première discussion, et l'âge à l'inscription.
import { open, browser, server, rpc, messages, tables, uid, me } from './scene.mjs';
const shot = async (page, name, wait = 1800) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
for (let i = messages.length - 1; i >= 0; i--) if (messages[i].conversation_id === uid(22) && messages[i].sender_id === me) messages.splice(i, 1);
rpc.colombe_talk = { new: true, mine: false }; let p = await open(430, 1000, true); await p.mouse.click(250, 372); await shot(p, 'ca_ecole_nuit', 3500); await p.close();
for (const m of messages) if (m.conversation_id === uid(22)) m.sender_id = me;
rpc.colombe_talk = { new: true, mine: true }; process.env.THEME = 'blanc'; p = await open(430, 1000, true); await p.mouse.click(250, 372); await shot(p, 'ca_cours_nuit', 3500); await p.close();
p = await open(430, 1000, false); await shot(p, 'ca_un_nuit', 3000); await p.mouse.click(215, 840); await shot(p, 'ca_canal_nuit'); await p.close();
await browser.close(); server.close();
