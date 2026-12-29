import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

// Cours en direct : la base décide qui entre, ce serveur signe le billet LiveKit.
// Les réglages LiveKit viennent du coffre Supabase et ne sortent jamais d'ici.
const headers = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Max-Age": "7200",
};
const json = (status: number, body: Record<string, unknown>) => new Response(JSON.stringify(body), { status, headers });
const known = ["live_ended", "live_not_started", "live_removed", "live_full", "live_waiting", "Forbidden"];
type Keys = { url: string; key: string; secret: string };

const encode = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
async function sign(keys: Keys, claims: Record<string, unknown>, seconds: number): Promise<string> {
  const part = (value: unknown) => encode(new TextEncoder().encode(JSON.stringify(value)));
  const now = Math.floor(Date.now() / 1000);
  const head = `${part({ alg: "HS256", typ: "JWT" })}.${part({ iss: keys.key, nbf: now - 10, exp: now + seconds, ...claims })}`;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(keys.secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return `${head}.${encode(new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(head))))}`;
}
async function room(keys: Keys, action: string, name: string, body: Record<string, unknown>): Promise<number> {
  const video = action === "CreateRoom" ? { roomCreate: true } : action === "DeleteRoom" ? { roomCreate: true, room: name } : { roomAdmin: true, room: name };
  const answer = await fetch(`${keys.url.replace(/^ws/, "http").replace(/\/$/, "")}/twirp/livekit.RoomService/${action}`, {
    method: "POST", headers: { Authorization: `Bearer ${await sign(keys, { video }, 60)}`, "Content-Type": "application/json" }, body: JSON.stringify(body),
  });
  await answer.body?.cancel();
  return answer.status;
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const authorization = request.headers.get("Authorization") ?? "";
  const url = Deno.env.get("SUPABASE_URL")!, options = { auth: { persistSession: false, autoRefreshToken: false } };
  let body: { session?: unknown; act?: unknown; user?: unknown };
  try {
    body = await request.json();
  } catch {
    return json(400, { error: "invalid_json" });
  }
  const session = String(body.session ?? ""), act = String(body.act ?? ""), user = String(body.user ?? "");
  const id = /^[0-9a-f-]{36}$/;
  if (!id.test(session) || !["join", "talk", "mute", "remove", "end"].includes(act)) return json(400, { error: "live_invalid" });

  // Au nom de la personne : les règles de la base s'appliquent.
  const mine = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { ...options, global: { headers: { Authorization: authorization } } });
  const { data: who, error: whoError } = await mine.auth.getUser(authorization.replace(/^Bearer /, ""));
  if (whoError || !who.user) return json(401, { error: "authentication_required" });
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, options);
  const { data: keys } = await admin.rpc("colombe_live_keys");
  if (!keys?.url || !keys?.key || !keys?.secret) return json(503, { error: "live_not_configured" });
  const refuse = (message: string) => json(403, { error: known.find((word) => message.includes(word)) ?? "live_unavailable" });

  if (act === "join") {
    const { data, error } = await mine.rpc("colombe_live_join", { p_session: session });
    if (error) return refuse(error.message);
    // Un petit groupe est une salle à part : on s'y parle, sans caméra.
    const group = Number(data.group) || 0, place = group > 0 ? `${session}-${group}` : session;
    if (data.host || group > 0) {
      const made = await room(keys, "CreateRoom", place, { name: place, empty_timeout: 300, departure_timeout: 60, max_participants: 95 });
      if (made !== 200) return json(502, { error: "live_unavailable" });
    }
    const token = await sign(keys, {
      sub: who.user.id, name: data.name,
      // Un élève écoute et regarde. Il ne parle que si le professeur lui donne le micro ; sa caméra reste fermée.
      video: {
        roomJoin: true, room: place, canSubscribe: true, canPublish: data.host === true || group > 0, canPublishData: false, canUpdateOwnMetadata: false,
        ...(data.host === true ? {} : { canPublishSources: ["microphone"] }),
      },
    }, 600);
    return json(200, { url: keys.url, token, host: data.host === true, group });
  }
  if (act === "end") {
    const { error } = await mine.rpc("colombe_live_end", { p_session: session });
    if (error) return refuse(error.message);
    const { data: held } = await admin.from("school_live_sessions").select("rooms").eq("id", session).maybeSingle();
    await Promise.all(Array.from({ length: 1 + (held?.rooms ?? 0) }, (_, i) => {
      const place = i ? `${session}-${i}` : session;
      return room(keys, "DeleteRoom", place, { room: place });
    }));
    return json(200, { ok: true });
  }
  if (!id.test(user)) return json(400, { error: "live_invalid" });
  const { error } = await mine.rpc("colombe_live_manage", { p_session: session, p_user: user, p_act: act });
  if (error) return refuse(error.message);
  const { data: seat } = await admin.from("school_live_attendance").select("room").eq("session_id", session).eq("user_id", user).maybeSingle();
  const place = seat?.room ? `${session}-${seat.room}` : session;
  const done = act === "remove"
    ? await room(keys, "RemoveParticipant", place, { room: place, identity: user })
    : await room(keys, "UpdateParticipant", place, { room: place, identity: user, permission: { can_subscribe: true, can_publish: act === "talk", can_publish_sources: ["MICROPHONE"], can_publish_data: false } });
  return done === 200 || done === 404 ? json(200, { ok: true }) : json(502, { error: "live_unavailable" });
});
