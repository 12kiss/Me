import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const headers = { "Content-Type": "application/json" };
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });

  const authorization = request.headers.get("Authorization") ?? "";
  const token = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  if (!token) return json(401, { error: "authentication_required" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const openAiKey = Deno.env.get("OPENAI_API_KEY");
  if (!supabaseUrl || !anonKey || !serviceKey || !openAiKey) {
    return json(503, { error: "assistant_not_configured" });
  }

  const authClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: authData, error: authError } = await authClient.auth.getUser(token);
  if (authError || !authData.user) return json(401, { error: "invalid_session" });

  let body: { prompt?: unknown };
  try {
    body = await request.json();
  } catch {
    return json(400, { error: "invalid_json" });
  }
  const prompt = typeof body.prompt === "string" ? body.prompt.trim() : "";
  if (!prompt || prompt.length > 4000) {
    return json(400, { error: "prompt_must_be_1_to_4000_characters" });
  }

  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const windowStart = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  const { count, error: countError } = await admin
    .from("colombe_ai_usage")
    .select("id", { count: "exact", head: true })
    .eq("user_id", authData.user.id)
    .gte("created_at", windowStart);
  if (countError) return json(503, { error: "quota_check_unavailable" });
  if ((count ?? 0) >= 30) return json(429, { error: "daily_limit_reached" });

  const { error: usageError } = await admin.from("colombe_ai_usage").insert({
    user_id: authData.user.id,
    input_chars: prompt.length,
  });
  if (usageError) return json(503, { error: "quota_record_unavailable" });

  const response = await fetch("https://api.openai.com/v1/responses", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${openAiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model: Deno.env.get("OPENAI_MODEL") ?? "gpt-4o-mini",
      instructions:
        "Tu es COLOMBE IA, un assistant pédagogique francophone. Explique clairement, adapte le niveau à la question, encourage l'apprentissage. Ne prétends pas connaître les documents que l'utilisateur n'a pas fournis. Refuse toute demande dangereuse. N'invente pas de faits; indique tes incertitudes.",
      input: prompt,
      max_output_tokens: 900,
      store: false,
    }),
  });
  if (!response.ok) return json(502, { error: "assistant_provider_error" });

  const result = await response.json();
  const answer = (result.output ?? [])
    .flatMap((item: { content?: Array<{ type?: string; text?: string }> }) => item.content ?? [])
    .filter((part: { type?: string }) => part.type === "output_text")
    .map((part: { text?: string }) => part.text ?? "")
    .join("\n")
    .trim();
  if (!answer) return json(502, { error: "empty_assistant_response" });
  return json(200, { answer });
});
