// Seeded random trips run through the web planner's own planTrip (read-only import). Writes inputs in the Swift API's terms plus the
// figures the web code produced, for the Swift test to reproduce. Only what IterCosts has is written: distances, prices, nights and the
// leg, day and trip figures; no durations or minutes (Iter has its own) and no calendar day count (Iter has `Trip.dayCount`).
// About 40% of the gas-family trips are in the web's station mode (SPEC §11.6): each leg then has its own price from synthetic stations,
// emitted as the leg's own price and becoming `CostLeg.priceMilli`; a third of those have no trip price at all and every leg priced,
// so a known fuel total without a trip price is compared too (the web needs at least 3 fresh stations for a leg price, STATION_MIN_COUNT). In the fixed-price mode no leg carries a price of its own, so the trip's
// price is what runs. Left out on purpose: a station result still "pending" (the web calls that leg's cost unknown, where `priceMilli: nil` means "use the trip's
// price"), and a station-mode trip with no legs (the web says 0 whatever the fixed price; IterCosts needs the trip's price to say 0).
// Run: node make-web-differential.mjs <out.json> [trips]
import { writeFileSync } from 'node:fs';
const WEB = '/Users/designbyjdw/Developer/Active/Roadtrip-Planner';
const { planTrip, legPairs } = await import(`${WEB}/public/js/lib/plan/index.js`);
const out = process.argv[2], N = Number(process.argv[3] ?? 160);
let s = 0x2026_1221 >>> 0;
const rnd = () => { s = (s + 0x6D2B79F5) >>> 0; let t = s; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1)), chance = p => rnd() * 100 < p, pick = xs => xs[int(0, xs.length - 1)];
const cases = [];
for (let n = 0; n < N; n++) {
  const k = int(0, 9), stops = [];
  for (let i = 0; i <= k; i++) {
    const overnight = i > 0 && chance(25);
    stops.push({ id: `S${i}`, type: overnight ? 'overnight' : 'stop', skipped: false, name: `S${i}`, address: '', placeId: `P${i}`, lat: 40 + i * 0.37, lng: -100 - i * 0.51,
      tz: 'America/Denver', state: 'CO', dwellMin: 0, notes: '',
      overnight: overnight ? { nights: int(1, 3), departTime: null, lodging: chance(30) ? null : { priceCents: chance(20) ? null : int(0, 50000) } } : null });
  }
  const kinds = ['gas', 'diesel', 'hybrid', 'phev', 'ev', null], kind = pick(kinds);
  const stationMode = Boolean(kind && kind !== 'ev' && k >= 1 && chance(40));
  const allPriced = stationMode && chance(35);   // no trip price, every leg routed and priced by stations, and an MPG on file
  const h = (a, b) => chance(10) && !allPriced ? null : int(a, b) / 100;
  const car = kind && { kind, mpg: { city: h(300, 9000), hwy: h(300, 9000), comb: h(300, 9000) }, kwh100: kind === 'ev' ? h(1500, 6000) : kind === 'phev' ? 26 : null, grade: 'regular' };
  const basis = pick(['comb', 'hwy', 'custom']), customMpg = chance(10) && !allPriced ? null : int(300, 9000) / 100;
  const gasMilli = allPriced || chance(15) ? null : int(0, 6000), kwhMilli = chance(15) ? null : int(0, 600);
  const trip = { startDate: '2027-06-12', dayStart: '08:00', maxDriveHours: 8, carId: kind ? 'c' : null, stops,
    fuel: { mpgBasis: basis, customMpg, usdPerKwh: kwhMilli == null ? null : kwhMilli / 1000, gas: gasMilli == null ? null : { usdPerGal: gasMilli / 1000 } } };
  const legs = {}, stations = {};
  if (stationMode) trip.fuel.priceMode = 'stations';
  const FETCHED = 2_000_000_000_000, STALE = FETCHED - 700_000_000;
  for (const p of legPairs(trip)) {
    if (stationMode) {
      const r = rnd(), count = int(allPriced ? 3 : 1, 5), fresh = () => allPriced || chance(80);
      stations[p.key] = r < 0.1 && !allPriced ? { status: 'error', error: { code: 'upstream_error' } }
        : { status: 'ok', fetchedAt: FETCHED, stations: Array.from({ length: count }, (_, i) => ({ name: `St${i}`, prices: { regular: { milli: int(2500, 5200), updatedAt: fresh() ? FETCHED - int(0, 600_000_000) : STALE } } })) };
    }
    const r = allPriced ? 0 : rnd();
    if (r < 0.88) legs[p.key] = { key: p.key, status: 'ok', distanceMeters: chance(10) ? pick([999965, 999966, 5311, 805, 0, 16012, 16013]) : int(0, 1500000), durationSec: 0 };
    else if (r < 0.94) legs[p.key] = { key: p.key, status: 'no_route' };
  }
  const plan = planTrip({ trip, legs, car, stations });
  const gas = plan.fuel.mode === 'gas', energy = o => gas ? o.gal10 : plan.fuel.mode === 'ev' ? o.kwh10 : null;
  cases.push({
    legs: plan.legs.map(l => { const r = legs[legPairs(trip)[l.index].key]; return r?.status === 'ok' ? [l.dayIndex, r.distanceMeters, 1, stationMode ? l.price?.milli ?? null : null] : [l.dayIndex, 0, 0, null]; }),
    lodging: plan.days.filter(d => d.nights > 0).map(d => [d.index, d.nights, d.lodgingCents]),
    vehicle: car && { kind: car.kind, city: car.mpg.city, hwy: car.mpg.hwy, comb: car.mpg.comb, kwh: car.kwh100 },
    fuel: { basis, custom: customMpg, gas: gasMilli, kwh: kwhMilli },
    stationMode,
    unit: gas ? 'gallons' : plan.fuel.mode === 'ev' ? 'kwh' : null, phev: plan.fuel.note === 'phevGasOnly',
    legsOut: plan.legs.map(l => [l.mi10, energy(l), l.cents]),
    daysOut: plan.days.map(d => [d.mi10, energy(d), d.fuelCents, d.nights, d.lodgingCents]),
    totals: [plan.totals.mi10, energy(plan.totals), plan.totals.fuelCents, plan.totals.lodgingCents, plan.totals.unpricedNights, plan.totals.totalCents, plan.totals.nights],
  });
}
writeFileSync(out, JSON.stringify({ source: 'planTrip of public/js/lib/plan (Roadtrip-Planner), seeded', cases }));
const unknown = cases.filter(c => c.totals[5] == null).length, count = f => cases.filter(f).length;
const noPriceKnown = count(c => c.stationMode && c.fuel.gas == null && c.totals[5] != null);
console.log(`${cases.length} trips: no vehicle ${count(c => c.unit == null)}, EV ${count(c => c.unit === 'kwh')}, gas-family fixed price ${count(c => c.unit === 'gallons' && !c.stationMode)}, gas-family station mode ${count(c => c.stationMode)} (${count(c => c.stationMode && c.fuel.gas == null)} with no trip price, ${noPriceKnown} of those with a known fuel total; ${count(c => c.legs.some(l => l[3] != null))} trips with leg prices); ${unknown} unknown totals, ${cases.length - unknown} known; legs ${cases.reduce((a, c) => a + c.legs.length, 0)}`);
