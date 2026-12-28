import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

// Payer le tarif de l'école avec M-Pesa, Airtel Money, Orange Money ou une carte, par FlexPay.
// Une réponse reçue de l'extérieur n'est jamais crue : la fonction redemande toujours l'état
// à FlexPay, et la base vérifie le montant et la monnaie avant d'activer l'abonnement.
// Secrets à créer : FLEXPAY_MERCHANT et FLEXPAY_TOKEN.
const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const json = (status: number, body: Record<string, unknown>) => new Response(JSON.stringify(body), { status, headers });

const PAY = Deno.env.get("FLEXPAY_PAY_URL") ?? "https://corporateapi.flexpay.cd/api/rest/v1/paymentService";
const CHECK = Deno.env.get("FLEXPAY_CHECK_URL") ?? "https://apicheck.flexpaie.com/api/rest/v1/check/";
const SITE = "https://colombeapp.com/app/";
// Les opérateurs du Congo, d'après les deux chiffres après +243.
const PREFIX: Record<string, string[]> = { mpesa: ["81", "82", "83"], airtel_money: ["97", "98", "99"], orange_money: ["80", "84", "85", "89"] };

// deno-lint-ignore no-explicit-any
async function flexpay(token: string, url: string, body?: unknown): Promise<any> {
  const response = await fetch(url, {
    method: body ? "POST" : "GET",
    redirect: "error",
    headers: { Authorization: token.startsWith("Bearer ") ? token : `Bearer ${token}`, "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(25000),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok || !result) {
    console.error("colombe-paiement", response.status);
    throw new Error("provider");
  }
  return result;
}

/// Demande à FlexPay ce que ce paiement est devenu, puis l'enregistre s'il est terminé.
// deno-lint-ignore no-explicit-any
async function settle(admin: any, token: string, order: string): Promise<string> {
  const result = await flexpay(token, CHECK + encodeURIComponent(order));
  const paid = result.transaction;
  const state = paid?.status === undefined || paid?.status === null ? "" : String(paid.status);
  if (String(result.code) !== "0" || (state !== "0" && state !== "1")) return "pending";
  const { data, error } = await admin.rpc("colombe_payment_settle", {
    p_order: order,
    p_result: state === "0" ? "paid" : "failed",
    p_amount: Math.round(Number(paid.amount) * 100),
    p_currency: String(paid.currency ?? ""),
  });
  if (error) {
    console.error("colombe-paiement settle", error.message);
    return "review";
  }
  return data;
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const url = Deno.env.get("SUPABASE_URL")!, anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const merchant = Deno.env.get("FLEXPAY_MERCHANT"), token = Deno.env.get("FLEXPAY_TOKEN");
  const auth = { persistSession: false, autoRefreshToken: false };
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth });
  const raw = await request.text();
  if (raw.length > 8192) return json(413, { error: "too_large" });
  // deno-lint-ignore no-explicit-any
  let body: any;
  try {
    body = JSON.parse(raw);
  } catch {
    return json(400, { error: "invalid_json" });
  }

  // L'avis de FlexPay : seulement une invitation à vérifier un paiement que l'on connaît déjà.
  if (new URL(request.url).searchParams.get("avis") === "1") {
    if (!token) return json(503, { error: "not_configured" });
    const order = String(body.orderNumber ?? "");
    const { data: known } = await admin.from("school_payments").select("id").eq("order_number", order).eq("status", "pending").maybeSingle();
    if (known) await settle(admin, token, order).catch(() => "pending");
    return json(200, { received: true });
  }

  const authorization = request.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return json(401, { error: "authentication_required" });
  const mine = createClient(url, anon, { auth, global: { headers: { Authorization: authorization } } });
  const { data: who, error: whoError } = await mine.auth.getUser(authorization.slice(7));
  if (whoError || !who.user) return json(401, { error: "invalid_session" });

  if (body.action === "status") return json(200, { open: Boolean(merchant && token) });
  if (!merchant || !token) return json(503, { error: "not_configured" });
  if (typeof body.payment_id !== "string" || !/^[0-9a-f-]{36}$/i.test(body.payment_id)) return json(400, { error: "invalid_payment" });
  // La base montre ce paiement seulement à la direction de cette école.
  const { data: payment, error } = await mine.from("school_payments")
    .select("id, provider, status, amount_minor, currency, order_number").eq("id", body.payment_id).maybeSingle();
  if (error || !payment) return json(403, { error: "forbidden" });

  if (body.action === "check") {
    if (payment.status !== "pending" || !payment.order_number) return json(200, { status: payment.status });
    try {
      return json(200, { status: await settle(admin, token, payment.order_number) });
    } catch {
      return json(200, { status: "pending" });
    }
  }

  if (body.action !== "start") return json(400, { error: "invalid_action" });
  if (payment.status !== "pending" || payment.order_number) return json(409, { error: "payment_not_pending" });
  if (!["USD", "CDF"].includes(payment.currency)) return json(400, { error: "currency_not_supported" });
  const card = payment.provider === "card";
  const phone = String(body.phone ?? "").replace(/\D/g, "");
  if (!card && (!/^243\d{9}$/.test(phone) || !(PREFIX[payment.provider] ?? []).includes(phone.slice(3, 5)))) {
    return json(400, { error: "phone_invalid" });
  }
  const callback = `${url}/functions/v1/colombe-paiement?avis=1`;
  try {
    const result = await flexpay(token, PAY, {
      merchant, type: card ? "2" : "1", amount: payment.amount_minor / 100, currency: payment.currency, reference: payment.id, callback_url: callback,
      ...(card ? { approve_url: SITE, cancel_url: SITE, decline_url: SITE } : { phone }),
    });
    const order = String(result.orderNumber ?? "");
    if (String(result.code) !== "0" || !order) return json(502, { error: "provider_refused" });
    const { error: failed } = await admin.rpc("colombe_payment_open", { p_id: payment.id, p_order: order });
    if (failed) {
      console.error("colombe-paiement open", failed.message);
      return json(503, { error: "not_saved" });
    }
    if (!card) return json(200, { started: true });
    const page = new URL(String(result.url));
    if (page.protocol !== "https:" || !/(^|\.)(flexpay\.cd|flexpaie\.com)$/.test(page.hostname)) return json(502, { error: "invalid_checkout_url" });
    return json(200, { started: true, url: page.toString() });
  } catch {
    return json(502, { error: "provider_unavailable" });
  }
});
