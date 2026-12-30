// node --test server/
import test from "node:test";
import assert from "node:assert/strict";
import worker, { area, chargers } from "./chargers-worker.js";

const station = (more = {}) => ({
  id: 1, station_name: "GARAGE 1", latitude: 37.78, longitude: -122.41, street_address: "355 Main St", city: "Town", state: "CA", zip: "94102",
  status_code: "E", ev_network: "Net", ev_connector_types: ["J1772"], ev_level2_evse_num: 2, ev_dc_fast_num: null,
  ev_charging_units: [{ charging_level: "2", connectors: { J1772: { power_kw: 6.5, port_count: 1 }, CHADEMO: { power_kw: 99, port_count: 0 } } }], ...more,
});

test("places snap to the grid; others are refused", () => {
  assert.deepEqual(area("37.7812", "-122.4178"), { lat: "37.78", lon: "-122.42" });
  assert.equal(area("48.85", "2.35"), null);
  assert.equal(area(null, null), null);
  assert.equal(area("x", "1"), null);
});

test("units of one site become one charger", () => {
  const fast = station({ id: 2, station_name: "GARAGE 2", status_code: "T", ev_connector_types: ["J1772COMBO"], ev_level2_evse_num: null, ev_dc_fast_num: 4,
    ev_charging_units: [{ charging_level: "dc_fast", connectors: { J1772COMBO: { power_kw: 150, port_count: 1 } } }] });
  const [site, ...rest] = chargers([station(), fast]);
  assert.equal(rest.length, 0);
  assert.deepEqual([site.id, site.open, site.level2, site.level2KW, site.fast, site.fastKW, site.plugs], [1, true, 2, 6.5, 4, 150, ["J1772", "J1772COMBO"]]);
  assert.equal(site.address, "355 Main St, Town, CA 94102");
});

test("other networks, private and unusable stations", () => {
  assert.equal(chargers([station(), station({ id: 2, ev_network: "Other" })]).length, 2);
  assert.equal(chargers([station({ restricted_access: true }), station({ ev_level2_evse_num: null })]).length, 0);
});

test("the key goes out as a header, and a failure isn't cached", async () => {
  const stored = [];
  globalThis.caches = { default: { match: async () => undefined, put: async (k, v) => stored.push(k.url) } };
  const ctx = { waitUntil() {} }, env = { NLR_API_KEY: "secret" };
  const ask = path => worker.fetch(new Request(`https://chargers.example${path}`), env, ctx);
  let sent;
  globalThis.fetch = async (url, options) => { sent = { url, options }; return Response.json({ fuel_stations: [station()] }); };
  const good = await ask("/v1/nearby?lat=37.7812&lon=-122.4178");
  assert.equal((await good.json()).chargers.length, 1);
  assert.equal(sent.options.headers["X-Api-Key"], "secret");
  assert.ok(!sent.url.includes("secret") && sent.url.includes("latitude=37.78&"));
  assert.ok(sent.url.includes("country=all"), "the database leaves Canada out otherwise");
  assert.deepEqual(stored, ["https://chargers.example/v1/nearby?lat=37.78&lon=-122.42&answers=2"]);
  globalThis.fetch = async () => new Response("", { status: 429 });
  assert.equal((await ask("/v1/nearby?lat=40&lon=-100")).status, 503);
  assert.equal(stored.length, 1);
  assert.equal((await ask("/other")).status, 404);
});
