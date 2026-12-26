// « Nous contacter » : ouvert sans connexion, limité et vérifié. Le message arrive
// dans COLOMBE chez le créateur ; son adresse et son numéro ne sont jamais montrés.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const reply = (status: number, body: Record<string, unknown>) => new Response(JSON.stringify(body), { status, headers: cors });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return reply(405, { error: "method_not_allowed" });
  const raw = await req.text();
  if (raw.length > 12000) return reply(413, { error: "too_long" });
  let data: Record<string, unknown>;
  try { data = JSON.parse(raw); } catch { return reply(400, { error: "invalid" }); }
  if (!data || typeof data !== "object") return reply(400, { error: "invalid" });
  // Champ caché : seul un robot le remplit.
  if (data.site) return reply(200, { ok: true });
  const text = (v: unknown) => typeof v === "string" ? v.replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, " ").trim() : "";
  const name = text(data.name).replace(/\s+/g, " "), email = text(data.email), body = text(data.message);
  if (name.length < 2 || name.length > 80 || email.length > 160 || !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)
    || body.length < 5 || body.length > 2000) return reply(400, { error: "invalid" });
  const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  // L'adresse du réseau n'est pas gardée : seulement une empreinte, pour limiter les envois.
  const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim();
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mark = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(ip)));
  const origin = [...mark.slice(0, 16)].map((b) => b.toString(16).padStart(2, "0")).join("");
  const { error } = await createClient(Deno.env.get("SUPABASE_URL")!, secret, { auth: { persistSession: false } })
    .rpc("colombe_receive_contact", { p_name: name, p_email: email, p_body: body, p_origin: origin });
  if (error) {
    const limited = error.message.includes("contact_limit");
    if (!limited) console.error("contact", error.code);
    return reply(limited ? 429 : 500, { error: limited ? "limit" : "unavailable" });
  }
  return reply(200, { ok: true });
});
