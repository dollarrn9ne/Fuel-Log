// Fuel Log: EV chargers around a place, for the CarPlay charger map.
//
// A Cloudflare Worker of its own (chargers.inputfuellog.app), apart from the
// App Clip relay, so nothing here can break App Clip fill-ups. It keeps the
// database key out of the app and answers repeat questions from a cache: the
// key allows 1,000 requests an hour for everyone together.
//
// Data: Alternative Fuel Stations API, developer.nlr.gov (US and Canada).
// Secret to set in Cloudflare: NLR_API_KEY. Never write it in this file.
//
// GET /v1/nearby?lat=37.78&lon=-122.42
//
// Only the area is received, rounded to about a mile. Nothing is stored about
// who asked, and the car or the log are never sent.

const SOURCE = "https://developer.nlr.gov/api/alt-fuel-stations/v1/nearest.json";
const GRID = 0.02; // degrees, about 1.4 miles
const RADIUS_MILES = 10;
const CACHE_SECONDS = 24 * 60 * 60;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method !== "GET") return reply({ error: "method" }, 405);
    if (url.pathname !== "/v1/nearby") return reply({ error: "not found" }, 404);
    const place = area(url.searchParams.get("lat"), url.searchParams.get("lon"));
    if (!place) return reply({ error: "place" }, 400);

    const cache = caches.default;
    // Raise "answers" when they change, or old ones stay for up to a day.
    const key = new Request(`${url.origin}/v1/nearby?lat=${place.lat}&lon=${place.lon}&answers=2`);
    const cached = await cache.match(key);
    if (cached) return cached;

    const query = new URLSearchParams({
      latitude: place.lat, longitude: place.lon, radius: RADIUS_MILES,
      fuel_type: "ELEC", country: "all", status: "E,T", access: "public", limit: 200,
    });
    let answer;
    try {
      const response = await fetch(`${SOURCE}?${query}`, {
        headers: { "X-Api-Key": env.NLR_API_KEY },
        signal: AbortSignal.timeout(5000),
      });
      if (!response.ok) return reply({ error: "source" }, 503);
      answer = reply({ chargers: chargers((await response.json()).fuel_stations) }, 200, CACHE_SECONDS);
    } catch {
      return reply({ error: "source" }, 503); // The app falls back to Apple Maps.
    }
    ctx.waitUntil(cache.put(key, answer.clone()));
    return answer;
  },
};

function reply(body, status = 200, seconds = 0) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": seconds ? `public, max-age=${seconds}` : "no-store" },
  });
}

/** The grid point nearest to a place in or around the US and Canada, or null. */
export function area(lat, lon) {
  if (!lat || !lon) return null;
  const a = Number(lat), o = Number(lon);
  if (!(a >= 17 && a <= 84 && o >= -180 && o <= -52)) return null;
  const snap = value => (Math.round(value / GRID) * GRID).toFixed(2);
  return { lat: snap(a), lon: snap(o) };
}

/** What the app shows, nearest first. The database lists the units of one
 *  site separately, so those of one network at one address become one. */
export function chargers(stations) {
  const sites = new Map();
  for (const s of stations ?? []) {
    if (s.latitude == null || s.longitude == null || s.restricted_access === true) continue;
    const street = (s.street_address ?? "").trim().toLowerCase();
    const key = street ? `${street}|${s.zip}|${s.ev_network}` : `id${s.id}`;
    let site = sites.get(key);
    if (!site) {
      site = {
        id: s.id, name: s.station_name ?? "", lat: s.latitude, lon: s.longitude,
        address: [s.street_address, s.city, [s.state, s.zip].filter(Boolean).join(" ")].filter(Boolean).join(", "),
        network: s.ev_network && s.ev_network !== "Non-Networked" ? s.ev_network : null,
        pricing: s.ev_pricing ?? null, open: false,
        fast: 0, fastKW: null, level2: 0, level2KW: null, plugs: [],
      };
      sites.set(key, site);
    }
    site.open ||= s.status_code === "E";
    site.fast += s.ev_dc_fast_num ?? 0;
    site.level2 += s.ev_level2_evse_num ?? 0;
    for (const plug of s.ev_connector_types ?? []) if (!site.plugs.includes(plug)) site.plugs.push(plug);
    for (const unit of s.ev_charging_units ?? []) {
      const field = unit.charging_level === "dc_fast" ? "fastKW" : unit.charging_level === "2" ? "level2KW" : null;
      if (!field) continue;
      for (const connector of Object.values(unit.connectors ?? {})) {
        if (connector.port_count > 0 && connector.power_kw > (site[field] ?? 0)) site[field] = connector.power_kw;
      }
    }
  }
  return [...sites.values()].filter(site => site.fast + site.level2 > 0);
}
