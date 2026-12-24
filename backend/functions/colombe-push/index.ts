// Réveille les appareils par Firebase. Le corps de la demande est ignoré : appeler cette
// fonction sans raison ne fait que vider une file déjà prête. Aucun texte ne part chez Google.
import { createClient } from "npm:@supabase/supabase-js@2";

type Account = { project_id: string; client_email: string; private_key: string };
type Wake = { push_token: string; call: boolean };

const encoder = new TextEncoder();
const base64url = (data: string | ArrayBuffer) => {
  const bytes = typeof data === "string" ? encoder.encode(data) : new Uint8Array(data);
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

let cached: { token: string; until: number } | null = null;

async function accessToken(account: Account): Promise<string> {
  if (cached && cached.until > Date.now()) return cached.token;
  const now = Math.floor(Date.now() / 1000);
  const claims = {
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  };
  const unsigned = `${base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }))}.${base64url(JSON.stringify(claims))}`;
  const pem = account.private_key.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, encoder.encode(unsigned));
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${base64url(signature)}`,
    }),
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error("google_refused");
  }
  const data = await response.json();
  cached = { token: data.access_token, until: Date.now() + (data.expires_in - 300) * 1000 };
  return cached.token;
}

Deno.serve(async () => {
  const answer = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
  let account: Account;
  let token: string;
  try {
    account = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "");
    token = await accessToken(account);
  } catch (error) {
    // Le détail reste dans le journal privé, sans jamais écrire la clé.
    console.error("colombe-push", error instanceof SyntaxError ? "secret_unreadable" : "google_refused");
    return answer(503, { ready: false });
  }

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const { data, error } = await admin.rpc("colombe_push_claim");
  if (error) {
    console.error("colombe-push", "claim", error.code);
    return answer(500, { ready: true });
  }
  const wakes = (data ?? []) as Wake[];
  const gone: string[] = [];
  let failed = 0;
  const send = async (wake: Wake) => {
    try {
      const response = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
        method: "POST",
        headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        body: JSON.stringify({
          message: {
            token: wake.push_token,
            data: { colombe: wake.call ? "call" : "wake" },
            android: { priority: "HIGH", ttl: wake.call ? "60s" : "86400s", collapse_key: wake.call ? "call" : "wake" },
          },
        }),
      });
      const text = await response.text();
      if (response.ok) return;
      if (response.status === 404 || text.includes("UNREGISTERED")) gone.push(wake.push_token);
      else failed++;
    } catch {
      failed++;
    }
  };
  for (let i = 0; i < wakes.length; i += 50) await Promise.all(wakes.slice(i, i + 50).map(send));
  if (gone.length) await admin.rpc("colombe_push_gone", { p_tokens: gone });
  if (failed) console.error("colombe-push", "failed", failed);
  return answer(200, { ready: true });
});
