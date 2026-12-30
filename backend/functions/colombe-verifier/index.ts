// Contrôle un bulletin ou un reçu imprimé. Ouvert sans connexion : il faut le code du QR, impossible à deviner.
// Le nom de l'élève est raccourci. Déployer avec verify_jwt = false.
import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const body = await request.json().catch(() => null);
  const code = String(body?.code ?? "").replace(/[^0-9A-Za-z]/g, "");
  if (!/^[0-9A-Fa-f]{24}$/.test(code)) return json(200, { found: null });
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data, error } = await admin.rpc("colombe_check_seal", { p_code: code });
  if (error) {
    console.error("colombe-verifier", error.code);
    return json(503, { error: "unavailable" });
  }
  return json(200, { found: data });
});
