// Reads the web dataset (read-only) and writes the Intl.Collator('en',{numeric:true}) order of every distinct make, model and trim.
import { readFileSync, writeFileSync } from 'node:fs';
const [,, src, out] = process.argv;
const coll = new Intl.Collator('en', { numeric: true });
const sets = { makes: new Set(), models: new Set(), trims: new Set() };
for (const y of [2022, 2023, 2024]) {
  const d = JSON.parse(readFileSync(`${src}/${y}.json`, 'utf8'));
  for (const [mk, models] of Object.entries(d.makes)) { sets.makes.add(mk); for (const [md, trims] of Object.entries(models)) { sets.models.add(md); for (const t of trims) sets.trims.add(t.trim); } }
}
const golden = Object.fromEntries(Object.entries(sets).map(([k, s]) => [k, [...s].sort(coll.compare)]));
writeFileSync(out, JSON.stringify(golden));
console.log(Object.entries(golden).map(([k, v]) => `${k}: ${v.length}`).join(', '));
