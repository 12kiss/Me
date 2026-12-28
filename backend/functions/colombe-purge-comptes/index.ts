// Efface chaque jour les comptes dont le délai de 30 jours est terminé.
// À appeler par une tâche planifiée avec l'en-tête x-colombe-cron. Déployer avec verify_jwt = false.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const same = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return difference === 0;
};

Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const secret = Deno.env.get("COLOMBE_CRON_SECRET") ?? "";
  if (secret.length < 32) return json(503, { error: "not_configured" });
  if (!same(request.headers.get("x-colombe-cron") ?? "", secret)) return json(401, { error: "unauthorized" });

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: due, error } = await admin.rpc("colombe_accounts_to_purge");
  if (error) return json(503, { error: "list_unavailable" });

  let done = 0;
  const failed: string[] = [];
  for (const id of (due ?? []) as string[]) {
    try {
      // 1. Photos, tant que l'on peut encore recommencer en cas d'erreur.
      const photos = admin.storage.from("profile-photos");
      const listed = await photos.list(id, { limit: 1000 });
      if (listed.error) throw listed.error;
      if (listed.data.length) {
        const removed = await photos.remove(listed.data.map((file) => `${id}/${file.name}`));
        if (removed.error) throw removed.error;
      }
      // Les photos d'école aussi : les bulletins restent, sans visage.
      const faces = await admin.rpc("colombe_purge_school_photos", { p_user: id });
      if (faces.error) throw faces.error;
      if (faces.data?.length) {
        const removed = await admin.storage.from("school-photos").remove(faces.data as string[]);
        if (removed.error) throw removed.error;
      }
      // 2. Fermeture définitive de la connexion : la ligne reste, sans adresse lisible,
      //    pour que le registre de l'école et les anciens messages gardent leur lien.
      const closed = await admin.auth.admin.deleteUser(id, true);
      if (closed.error && closed.error.status !== 404) throw closed.error;
      // 3. Données de la base, puis fichiers partagés.
      const purged = await admin.rpc("colombe_purge_account", { p_user: id });
      if (purged.error) throw purged.error;
      const files = (purged.data ?? []) as string[];
      for (let start = 0; start < files.length; start += 100) {
        const removed = await admin.storage.from("colombe-files").remove(files.slice(start, start + 100));
        if (removed.error) console.error("Fichiers à revoir", id, removed.error.message);
      }
      done++;
    } catch (cause) {
      failed.push(id);
      console.error("Effacement à reprendre", id, cause instanceof Error ? cause.message : String(cause));
    }
  }
  return json(failed.length ? 500 : 200, { done, failed: failed.length });
});
