export default {
  async fetch(request, env) {
    const headers = { "Content-Type": "application/json", "Cache-Control": "no-store" };
    const reply = (status, data) => new Response(JSON.stringify(data), { status, headers });
    if (request.method !== "POST") return reply(405, { message: "Méthode refusée." });
    if (!env.STRAVA_CLIENT_ID || !env.STRAVA_CLIENT_SECRET) return reply(503, { message: "Service indisponible." });
    if (Number(request.headers.get("content-length") || 0) > 4096) return reply(413, { message: "Requête trop grande." });
    let body;
    try {
      const raw = await request.text();
      if (raw.length > 4096) return reply(413, { message: "Requête trop grande." });
      body = JSON.parse(raw);
    } catch { return reply(400, { message: "Requête invalide." }); }
    const fields = new URLSearchParams({ client_id: env.STRAVA_CLIENT_ID, client_secret: env.STRAVA_CLIENT_SECRET });
    if (body.grant_type === "authorization_code" && typeof body.code === "string" && body.code.length < 2048) {
      fields.set("grant_type", "authorization_code");
      fields.set("code", body.code);
    } else if (body.grant_type === "refresh_token" && typeof body.refresh_token === "string" && body.refresh_token.length < 2048) {
      fields.set("grant_type", "refresh_token");
      fields.set("refresh_token", body.refresh_token);
    } else return reply(400, { message: "Autorisation invalide." });
    try {
      const response = await fetch("https://www.strava.com/oauth/token", { method: "POST", body: fields });
      if (!response.ok) return reply(401, { message: "Autorisation Strava refusée." });
      const result = await response.json();
      return reply(200, { access_token: result.access_token, refresh_token: result.refresh_token, expires_at: result.expires_at });
    } catch { return reply(502, { message: "Strava est indisponible." }); }
  }
};
