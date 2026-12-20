import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const reply = (status: number, error?: string) => new Response(
  JSON.stringify(error ? { error } : { received: true }),
  { status, headers: { "Content-Type": "application/json" } },
);

// Gateway contract: HMAC-SHA256 hex over timestamp + "." + raw request body.
// The gateway must verify the actual provider's signature before forwarding.
Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return reply(405, "method_not_allowed");
  const secret = Deno.env.get("PAYMENT_WEBHOOK_SECRET");
  const url = Deno.env.get("SUPABASE_URL");
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!secret || !url || !service) return reply(503, "not_configured");
  const timestamp = req.headers.get("X-Colombe-Timestamp") ?? "";
  const signature = req.headers.get("X-Colombe-Signature") ?? "";
  if (!/^\d{10}$/.test(timestamp) || Math.abs(Date.now() / 1000 - Number(timestamp)) > 300 ||
      !/^[a-f0-9]{64}$/i.test(signature)) return reply(401, "invalid_signature");
  const raw = await req.text();
  if (raw.length > 8192) return reply(413, "payload_too_large");
  const bytes = Uint8Array.from(signature.match(/../g)!, s => parseInt(s, 16));
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
  const valid = await crypto.subtle.verify("HMAC", key, bytes, encoder.encode(timestamp + "." + raw));
  if (!valid) return reply(401, "invalid_signature");
  let event;
  try { event = JSON.parse(raw); } catch { return reply(400, "invalid_json"); }
  if (event.status !== "confirmed" || event.mode !== "sandbox" ||
      typeof event.payment_id !== "string" || typeof event.reference !== "string" ||
      !["orange_money", "airtel_money", "mpesa", "card", "other"].includes(event.provider) ||
      !Number.isSafeInteger(event.amount_minor) || event.amount_minor <= 0 ||
      typeof event.currency !== "string" || !/^[A-Z]{3}$/.test(event.currency)) {
    return reply(400, "invalid_event");
  }
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error } = await admin.rpc("colombe_confirm_payment", {
    p_id: event.payment_id, p_provider: event.provider, p_reference: event.reference,
    p_amount: event.amount_minor, p_currency: event.currency,
  });
  return error ? reply(409, "payment_mismatch") : reply(200);
});
