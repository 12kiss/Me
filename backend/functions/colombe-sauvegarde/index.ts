import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5";

// La sauvegarde de chaque nuit. Tout est chiffré ici, avant de partir : ni le stockage, ni GitHub ne peuvent lire.
// Deux portes : l'horloge de la base, et le dépôt privé des sauvegardes (carte d'identité signée par GitHub).
// Déployer avec verify_jwt = false.
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const GITHUB = "https://token.actions.githubusercontent.com", DEPOT = "12kiss/COLOMBE-sauvegardes";
const github = createRemoteJWKSet(new URL(`${GITHUB}/.well-known/jwks`));
const DAYS = 14, PAGE = 1000;

// Serré, puis chiffré (AES-256-GCM) : 12 octets au hasard, puis le contenu.
async function seal(key: CryptoKey, content: Uint8Array): Promise<Uint8Array> {
  const small = new Uint8Array(await new Response(new Blob([content]).stream().pipeThrough(new CompressionStream("gzip"))).arrayBuffer());
  const iv = crypto.getRandomValues(new Uint8Array(12)), box = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, small));
  const all = new Uint8Array(12 + box.length);
  all.set(iv);
  all.set(box, 12);
  return all;
}

// deno-lint-ignore no-explicit-any
type Admin = any;
const must = <T>({ data, error }: { data: T; error: { message: string } | null }): T => {
  if (error) throw new Error(error.message);
  return data;
};

async function save(admin: Admin, key: CryptoKey, day: string) {
  const bucket = admin.storage.from("sauvegardes");
  must(await admin.rpc("colombe_backup_log", { p_id: day }));
  const put = async (name: string, content: unknown) => {
    const body = await seal(key, new TextEncoder().encode(JSON.stringify(content)));
    must(await bucket.upload(`${day}/${name}`, body, { contentType: "application/octet-stream", upsert: true }));
    return body.length;
  };
  const tables = must(await admin.rpc("colombe_backup_tables")) as string[];
  const parts: { table: string; file: string }[] = [];
  let rows = 0, bytes = 0;
  for (const table of tables) {
    let after: string | null = null;
    while (true) {
      const page = must(await admin.rpc("colombe_backup_page", { p_table: table, p_after: after, p_limit: PAGE })) as { rows: unknown[]; last: string | null; count: number };
      if (!page.count) break;
      const file = `${String(parts.length + 1).padStart(5, "0")}.bin`;
      bytes += await put(file, page.rows);
      parts.push({ table, file });
      rows += page.count;
      after = page.last;
      if (page.count < PAGE) break;
    }
  }
  // Le plan vient en dernier : sans lui, la sauvegarde n'est pas finie.
  bytes += await put("plan.bin", { at: new Date().toISOString(), tables: tables.length, rows, parts });
  must(await admin.rpc("colombe_backup_log", { p_id: day, p_tables: tables.length, p_rows: rows, p_bytes: bytes }));

  // Les sauvegardes de plus de deux semaines s'en vont.
  const old = new Date(Date.now() - DAYS * 86400000).toISOString().slice(0, 10);
  for (const folder of must(await bucket.list("", { limit: 1000 })) as { name: string }[]) {
    if (!/^\d{4}-\d\d-\d\d$/.test(folder.name) || folder.name >= old) continue;
    const files = must(await bucket.list(folder.name, { limit: 1000 })) as { name: string }[];
    if (files.length) must(await bucket.remove(files.map((file) => `${folder.name}/${file.name}`)));
  }
  return { day, tables: tables.length, rows, bytes };
}

Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const admin: Admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  const task = request.headers.get("x-colombe-cron") ?? "", bearer = (request.headers.get("Authorization") ?? "").replace(/^Bearer /, "");
  let away = false;
  if (task) {
    const { data } = await admin.rpc("colombe_task_ok", { p_secret: task });
    if (data !== true) return json(401, { error: "unauthorized" });
  } else {
    try {
      const { payload } = await jwtVerify(bearer, github, { issuer: GITHUB, audience: "colombe-sauvegarde" });
      // Si le dépôt devient public un jour, la porte se ferme.
      away = payload.repository === DEPOT && payload.repository_visibility === "private" && payload.ref === "refs/heads/main" && ["schedule", "workflow_dispatch"].includes(String(payload.event_name));
    } catch {
      away = false;
    }
    if (!away) return json(401, { error: "unauthorized" });
  }
  try {
    const secret = must(await admin.rpc("colombe_backup_key")) as string;
    if (!/^[0-9a-f]{64}$/.test(secret ?? "")) return json(503, { error: "not_configured" });
    const key = await crypto.subtle.importKey("raw", Uint8Array.from(secret.match(/../g)!, (x) => parseInt(x, 16)), "AES-GCM", false, ["encrypt"]);
    if (!away) return json(200, await save(admin, key, new Date().toISOString().slice(0, 10)));

    const body = await request.json().catch(() => ({}));
    const bucket = admin.storage.from("sauvegardes");
    if (body.what === "liste") {
      const days = (must(await bucket.list("", { limit: 1000 })) as { name: string }[]).map((x) => x.name).filter((x) => /^\d{4}-\d\d-\d\d$/.test(x)).sort();
      const day = days.at(-1);
      if (!day) return json(404, { error: "no_backup" });
      const files: string[] = [];
      for (let offset = 0; ; offset += 1000) {
        const some = must(await bucket.list(day, { limit: 1000, offset })) as { name: string }[];
        files.push(...some.map((x) => x.name));
        if (some.length < 1000) break;
      }
      return files.includes("plan.bin") ? json(200, { day, files }) : json(409, { error: "unfinished" });
    }
    if (body.what === "fichiers") return json(200, { files: must(await admin.rpc("colombe_backup_files", { p_since: body.since ?? null, p_after: String(body.after ?? ""), p_limit: 1000 })) });
    const send = (content: Uint8Array | Blob) => new Response(content as BodyInit, { headers: { "Content-Type": "application/octet-stream" } });
    if (body.what === "morceau" && /^\d{4}-\d\d-\d\d\/[\w.]+$/.test(String(body.name))) return send(must(await bucket.download(String(body.name))) as Blob);
    if (body.what === "fichier" && body.bucket !== "sauvegardes") {
      // Le nom du fichier est chiffré avec lui : première ligne, puis le contenu.
      const file = new Uint8Array(await (must(await admin.storage.from(String(body.bucket)).download(String(body.name))) as Blob).arrayBuffer());
      const head = new TextEncoder().encode(`${body.bucket}/${body.name}\n`), all = new Uint8Array(head.length + file.length);
      all.set(head);
      all.set(file, head.length);
      return send(await seal(key, all));
    }
    if (body.what === "fini" && /^\d{4}-\d\d-\d\d$/.test(String(body.day))) {
      must(await admin.rpc("colombe_backup_log", { p_id: body.day, p_away: true }));
      return json(200, { ok: true });
    }
    return json(400, { error: "invalid" });
  } catch (cause) {
    console.error("colombe-sauvegarde", cause instanceof Error ? cause.message.slice(0, 200) : "unknown");
    return json(500, { error: "failed" });
  }
});
