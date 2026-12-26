import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

// Écrit le texte d'un message vocal, une seule fois, pour les membres de la discussion.
const headers = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const authorization = request.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return json(401, { error: "authentication_required" });

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const openAiKey = (Deno.env.get("OPENAI_API_KEY") ?? Deno.env.get("API_key") ?? "").trim();
  if (!url || !anonKey || !serviceKey || !openAiKey) return json(503, { error: "not_configured" });

  const auth = { persistSession: false, autoRefreshToken: false };
  // Avec les droits de la personne : la base refuse les discussions où elle n'est pas.
  const user = createClient(url, anonKey, { auth, global: { headers: { Authorization: authorization } } });
  const { data: who, error: whoError } = await user.auth.getUser(authorization.slice(7));
  if (whoError || !who.user) return json(401, { error: "invalid_session" });

  const body = await request.json().catch(() => null);
  const id = typeof body?.message === "string" ? body.message : "";
  if (!/^[0-9a-f-]{36}$/i.test(id)) return json(400, { error: "invalid_message" });

  const known = await user.rpc("colombe_transcript", { p_id: id });
  if (known.error) return json(503, { error: "unavailable" });
  if (known.data) return json(200, { text: known.data });

  const { data: message } = await user.from("messages").select("media, deleted_at").eq("id", id).maybeSingle();
  if (!message || message.deleted_at || message.media?.kind !== "voice") return json(404, { error: "voice_not_found" });
  if (message.media.gone) return json(410, { error: "voice_gone" });

  const admin = createClient(url, serviceKey, { auth });
  const since = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  const { count, error: countError } = await admin.from("colombe_ai_usage")
    .select("id", { count: "exact", head: true }).eq("user_id", who.user.id).gte("created_at", since);
  if (countError) return json(503, { error: "quota_check_unavailable" });
  const { data: limit } = await admin.rpc("colombe_ai_limit", { p_user: who.user.id });
  if ((count ?? 0) >= (typeof limit === "number" ? limit : 30)) return json(429, { error: "daily_limit_reached" });

  const path = String(message.media.path);
  const { data: file, error: fileError } = await user.storage.from("colombe-files").download(path);
  if (fileError || !file) return json(410, { error: "voice_gone" });
  const { error: usageError } = await admin.from("colombe_ai_usage").insert({ user_id: who.user.id, input_chars: 1 });
  if (usageError) return json(503, { error: "quota_record_unavailable" });

  const write = (model: string) => {
    const form = new FormData();
    form.append("file", file, `vocal.${path.split(".").pop()}`);
    form.append("model", model);
    return fetch("https://api.openai.com/v1/audio/transcriptions", {
      method: "POST",
      headers: { Authorization: `Bearer ${openAiKey}` },
      body: form,
    });
  };
  // Seulement le code d'erreur : ni la clé, ni le vocal.
  const note = async (failed: Response) => {
    const failure = await failed.json().catch(() => null);
    console.error("colombe-transcrire", failed.status, failure?.error?.code ?? "unknown");
  };
  let response = await write(Deno.env.get("OPENAI_TRANSCRIBE_MODEL") ?? "gpt-transcribe");
  if (response.status === 400 || response.status === 403 || response.status === 404) {
    await note(response);
    response = await write("gpt-4o-mini-transcribe");
  }
  if (!response.ok) {
    await note(response);
    return json(502, { error: "provider_error" });
  }
  const text = String((await response.json()).text ?? "").trim();
  if (!text) return json(200, { text: "" });
  const saved = await admin.rpc("colombe_save_transcript", { p_id: id, p_text: text });
  if (saved.error) console.error("colombe-transcrire", "save", saved.error.code);
  return json(200, { text });
});
