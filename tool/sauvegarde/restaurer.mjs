// Remet une sauvegarde dans une base. Voir docs/SAUVEGARDE_RESTAURATION.md
//   node tool/sauvegarde/restaurer.mjs <dossier> [adresse de la base]
// La clé de secours se tape au clavier : elle ne reste ni dans l'historique, ni dans un fichier.
import { createDecipheriv } from 'node:crypto';
import { readFile, readdir, mkdir, writeFile } from 'node:fs/promises';
import { gunzipSync } from 'node:zlib';
import { createInterface } from 'node:readline/promises';
import { dirname, join, resolve, sep } from 'node:path';

/// Un morceau : 12 octets au hasard, puis le contenu serré et chiffré (AES-256-GCM).
export const open = (bytes, key) => {
  const body = bytes.subarray(12, -16), box = createDecipheriv('aes-256-gcm', Buffer.from(key, 'hex'), bytes.subarray(0, 12));
  box.setAuthTag(bytes.subarray(-16));
  return gunzipSync(Buffer.concat([box.update(body), box.final()]));
};

/// Remet les lignes, sans réveiller les alertes ni les contrôles entre tables. [q] lance une requête.
export async function restore(q, pages) {
  await q('set session_replication_role = replica');
  const counts = {};
  for (const { table, rows } of pages) {
    const columns = (await q(`select a.attname as name from pg_attribute a where a.attrelid = $1::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = '' order by a.attnum`, [table])).map(c => `"${c.name.replaceAll('"', '""')}"`).join(', ');
    if (rows.length) await q(`insert into ${table} (${columns}) overriding system value select ${columns} from jsonb_populate_recordset(null::${table}, $1::jsonb) on conflict do nothing`, [JSON.stringify(rows)]);
    counts[table] = (counts[table] ?? 0) + rows.length;
  }
  // Les compteurs repartent après le dernier numéro.
  for (const { t, c, s } of await q(`select a.attrelid::regclass::text as t, a.attname as c, pg_get_serial_sequence(a.attrelid::regclass::text, a.attname) as s from pg_attribute a join pg_class r on r.oid = a.attrelid join pg_namespace n on n.oid = r.relnamespace where n.nspname in ('public','private') and r.relkind = 'r' and a.attnum > 0 and not a.attisdropped and pg_get_serial_sequence(a.attrelid::regclass::text, a.attname) is not null`))
    await q(`select setval($1::regclass, greatest((select coalesce(max("${c}"), 0) from ${t}), 1))`, [s]);
  await q('set session_replication_role = origin');
  return counts;
}

if (process.argv[1]?.endsWith('restaurer.mjs')) {
  const [folder, url] = process.argv.slice(2);
  if (!folder) throw new Error('Donne le dossier de la sauvegarde.');
  const ask = createInterface({ input: process.stdin, output: process.stdout });
  const key = (await ask.question('Clé de secours : ')).trim();
  const plan = JSON.parse(open(await readFile(join(folder, 'plan.bin')), key));
  const pages = [];
  for (const part of plan.parts) pages.push({ table: part.table, rows: JSON.parse(open(await readFile(join(folder, part.file)), key)) });
  const total = pages.reduce((n, p) => n + p.rows.length, 0);
  if (total !== plan.rows) throw new Error(`Sauvegarde incomplète : ${total} lignes sur ${plan.rows}.`);
  console.log(`Sauvegarde du ${plan.at} : ${plan.tables} tables, ${total} lignes. Elle est complète.`);
  // Les fichiers des personnes, quand la copie vient de GitHub.
  const files = await readdir(join(folder, 'fichiers')).catch(() => []), out = resolve(folder, 'fichiers-ouverts');
  for (const name of files) {
    const [head, ...rest] = [open(await readFile(join(folder, 'fichiers', name)), key)], cut = head.indexOf(10);
    const place = resolve(out, head.subarray(0, cut).toString());
    if (!place.startsWith(out + sep) || rest.length) throw new Error('Nom de fichier refusé.');
    await mkdir(dirname(place), { recursive: true }); await writeFile(place, head.subarray(cut + 1));
  }
  if (files.length) console.log(`${files.length} fichiers ouverts dans ${out}. À remettre dans Storage, un dossier par espace.`);
  if (url) {
    if ((await ask.question(`Remettre ces lignes dans ${new URL(url).host} ? Écris OUI : `)) === 'OUI') {
      const { default: pg } = await import('pg'), db = new pg.Client({ connectionString: url }); await db.connect();
      await db.query('begin'); await restore(async (s, p) => (await db.query(s, p)).rows, pages); await db.query('commit'); await db.end(); console.log('Terminé.');
    }
  } else console.log('Rien n’a été écrit. Ajoute l’adresse d’une base pour remettre les lignes.');
  ask.close();
}
