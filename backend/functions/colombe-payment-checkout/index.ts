import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Content-Type": "application/json",
};
const reply = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: cors });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return reply(405, { error: "method_not_allowed" });
  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const gateway = Deno.env.get("PAYMENT_GATEWAY_URL");
  const token = Deno.env.get("PAYMENT_GATEWAY_TOKEN");
  const hosts = (Deno.env.get("PAYMENT_CHECKOUT_HOSTS") ?? "").split(",").map(s => s.trim()).filter(Boolean);
  if (!url || !anon || !gateway || !token || !hosts.length) return reply(503, { error: "gateway_not_configured" });
  let gatewayUrl: URL;
  try {
    gatewayUrl = new URL(gateway);
    if (gatewayUrl.protocol !== "https:") throw new Error();
  } catch { return reply(503, { error: "invalid_gateway_configuration" }); }
  const authorization = req.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return reply(401, { error: "authentication_required" });
  const client = createClient(url, anon, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: user, error: authError } = await client.auth.getUser(authorization.slice(7));
  if (authError || !user.user) return reply(401, { error: "invalid_session" });
  let id: unknown;
  try { id = (await req.json()).payment_id; } catch { return reply(400, { error: "invalid_json" }); }
  if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id)) return reply(400, { error: "invalid_payment" });
  // RLS restricts this row to the school's administrators or the platform owner.
  const { data: payment, error } = await client.from("school_payments")
    .select("id,provider,status,amount_minor,currency").eq("id", id).maybeSingle();
  if (error || !payment) return reply(403, { error: "forbidden" });
  if (payment.status !== "pending") return reply(409, { error: "payment_not_pending" });
  try {
    const response = await fetch(gatewayUrl, {
      method: "POST", redirect: "error",
      headers: { "Authorization": "Bearer " + token, "Content-Type": "application/json", "Idempotency-Key": payment.id },
      body: JSON.stringify({ payment_id: payment.id, provider: payment.provider,
        amount_minor: payment.amount_minor, currency: payment.currency, mode: "sandbox" }),
    });
    if (!response.ok) return reply(502, { error: "gateway_unavailable" });
    const result = await response.json();
    const checkout = new URL(result.checkout_url);
    if (checkout.protocol !== "https:" || !hosts.includes(checkout.hostname)) {
      return reply(502, { error: "invalid_checkout_url" });
    }
    return reply(200, { checkout_url: checkout.toString() });
  } catch { return reply(502, { error: "gateway_unavailable" }); }
});
