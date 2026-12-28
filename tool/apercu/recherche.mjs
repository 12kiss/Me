// L'accueil sans la liste par ville, puis la recherche directe.
import { open, browser, server, rpc, uid } from './scene.mjs';
const shot = async (page, name, wait = 1800) => { await page.waitForTimeout(wait); const data = (await page.screenshot({ type: 'jpeg', quality: 60 })).toString('base64'); for (let i = 0; i * 6000 < data.length; i++) console.log(`IMG ${name} ${i} ${data.slice(i * 6000, (i + 1) * 6000)}`); };
rpc.colombe_find_people = [{ id: uid(12), display_name: 'Samuel Exemple', username: 'samuel70552', relation: 'school' }, { id: uid(14), display_name: 'Samy Exemple', username: 'samy33445', relation: 'stranger' }];
rpc.colombe_find_communities = [{ id: uid(40), name: 'Samedi Salongo', emoji: '🌿', color: 2, approval: true, joined: false, members: 148, code: 'K7MPX2RQ9T' }];
for (const theme of ['nuit', 'blanc']) { process.env.THEME = theme; const p = await open(430, 1000, true); await shot(p, `ca_ecole_${theme}`, 3000); await p.mouse.wheel(0, 900); await shot(p, `ca_cours_${theme}`); await p.mouse.wheel(0, -2000); await p.waitForTimeout(800); await p.mouse.click(215, 190); await p.waitForTimeout(800); await p.keyboard.type('sam', { delay: 90 }); await shot(p, `ca_un_${theme}`, 2500); await p.close(); }
rpc.colombe_my_listing = { by_name: true, visible: true, pupil: false, city: 'Bunia', country: 'CD' }; rpc.colombe_suggestions = []; const q = await open(430, 1000, true); await shot(q, 'ca_canal_nuit', 3000); await q.close();
await browser.close(); server.close();
