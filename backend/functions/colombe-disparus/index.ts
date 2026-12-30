// Vide les messages arrivés à leur date : les fichiers d'abord, puis le texte.
// Lancé par l'horloge de la base. Déployer avec verify_jwt = false.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: known } = await admin.rpc("colombe_task_ok", { p_secret: request.headers.get("x-colombe-cron") ?? "" });
  if (known !== true) return json(401, { error: "unauthorized" });
  let done = 0;
  for (let turn = 0; turn < 10; turn++) {
    const { data, error } = await admin.rpc("colombe_vanish_due");
    if (error) return json(503, { error: "list_unavailable", done });
    const due = data as { id: string; path: string | null }[];
    if (!due.length) break;
    const paths = due.map((m) => m.path).filter((p): p is string => !!p);
    for (let start = 0; start < paths.length; start += 100) {
      const some = paths.slice(start, start + 100);
      const files = await admin.storage.from("colombe-files").remove(some);
      if (files.error) return json(502, { error: "files", done });
      const rows = await admin.from("conversation_attachments").delete().in("object_path", some);
      if (rows.error) return json(502, { error: "attachments", done });
    }
    const { data: count, error: kept } = await admin.rpc("colombe_vanish", { p_ids: due.map((m) => m.id) });
    if (kept || !count) return json(502, { error: "messages", done });
    done += count as number;
  }
  return json(200, { done });
});
