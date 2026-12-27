import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

// Le temps qu'il fait dans une ville connue. Une copie par ville reste dans la base :
// le service météo reçoit au plus une demande toutes les trois heures par ville, et
// jamais l'adresse ni la position d'une personne. Données : MET Norway, CC BY 4.0.
const headers = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers });

type Hour = { t: string; c: number; s: string | null; r: number };

// deno-lint-ignore no-explicit-any
const lighten = (data: any): Hour[] =>
  // deno-lint-ignore no-explicit-any
  (data?.properties?.timeseries ?? []).slice(0, 48).flatMap((x: any) => {
    const c = x?.data?.instant?.details?.air_temperature;
    if (typeof c !== "number" || typeof x.time !== "string") return [];
    const next = x.data.next_1_hours ?? x.data.next_6_hours;
    return [{ t: x.time, c, s: next?.summary?.symbol_code ?? null, r: next?.details?.precipitation_amount ?? 0 }];
  });

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const authorization = request.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return json(401, { error: "authentication_required" });
  const url = Deno.env.get("SUPABASE_URL"), anonKey = Deno.env.get("SUPABASE_ANON_KEY"), serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return json(503, { error: "not_configured" });
  const auth = { persistSession: false, autoRefreshToken: false };
  const { data: who, error: whoError } = await createClient(url, anonKey, { auth }).auth.getUser(authorization.slice(7));
  if (whoError || !who.user) return json(401, { error: "invalid_session" });

  const body = await request.json().catch(() => null);
  const place = typeof body?.place === "string" ? body.place : "";
  if (!/^[a-z]{2,40}$/.test(place)) return json(400, { error: "invalid_place" });

  const admin = createClient(url, serviceKey, { auth });
  const { data: known, error } = await admin.rpc("colombe_weather_take", { p_place: place });
  if (error) return json(503, { error: "unavailable" });
  if (known.off) return json(200, { off: true });
  if (known.unknown) return json(404, { error: "unknown_place" });
  let hours: Hour[] = known.hours ?? [];

  if (known.refresh) {
    try {
      const ask: Record<string, string> = { "User-Agent": "COLOMBE/0.1 https://colombeapp.com" };
      if (known.last_modified && hours.length) ask["If-Modified-Since"] = known.last_modified;
      const reply = await fetch(
        `https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=${Number(known.lat).toFixed(4)}&lon=${Number(known.lon).toFixed(4)}`,
        { headers: ask, signal: AbortSignal.timeout(9000) },
      );
      if (reply.status === 203) console.warn("meteo: version bientôt retirée");
      const expires = new Date(reply.headers.get("expires") ?? "");
      const until = (Number.isNaN(expires.getTime()) ? new Date() : expires).toISOString();
      const stamp = reply.headers.get("last-modified") ?? known.last_modified ?? null;
      if (reply.status === 304) {
        await reply.body?.cancel();
        await admin.rpc("colombe_weather_keep", { p_place: place, p_hours: null, p_expires: until, p_last_modified: stamp });
      } else if (reply.ok) {
        const fresh = lighten(await reply.json());
        if (fresh.length) {
          hours = fresh;
          await admin.rpc("colombe_weather_keep", { p_place: place, p_hours: fresh, p_expires: until, p_last_modified: stamp });
        }
      } else {
        await reply.body?.cancel();
        console.warn("meteo:", reply.status);
      }
    } catch (_) {
      // L'ancienne copie reste bonne : elle contient déjà les heures à venir.
    }
  }
  return json(200, { place, name: known.name, hours });
});
