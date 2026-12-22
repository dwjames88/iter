// Copied unchanged, apart from this header and its usage line, from the web road-trip planner (Roadtrip-Planner,
// scripts/epa/build-epa-data.mjs). Reads the EPA's vehicles.csv (https://www.fueleconomy.gov/feg/epadata/vehicles.csv.zip) and writes
// years.json and one {year}.json per model year into <outDir>: the files Tools/epa/pack-epa.sh packs into IterCosts/Resources/EPA.
// Writes nothing else. Provenance and refresh steps: docs/research/EPA-DATA.md of that repository.
// Usage: node Tools/epa/build-epa-data.mjs <vehicles.csv> <outDir>
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

// RFC 4180: quoted fields may hold commas, doubled quotes and newlines.
export function parseCsv(text) {
  const rows = [];
  let row = [], field = '', quoted = false;
  if (text.charCodeAt(0) === 0xfeff) text = text.slice(1);
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c !== '"') field += c;
      else if (text[i + 1] === '"') { field += '"'; i++; }
      else quoted = false;
    } else if (c === '"') quoted = true;
    else if (c === ',') { row.push(field); field = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++;
      row.push(field); rows.push(row); row = []; field = '';
    } else field += c;
  }
  if (field !== '' || row.length) { row.push(field); rows.push(row); }
  return rows;
}

const DRIVE = { 'Front-Wheel Drive': 'FWD', 'Rear-Wheel Drive': 'RWD', 'All-Wheel Drive': 'AWD', '4-Wheel Drive': '4WD',
  '4-Wheel or All-Wheel Drive': '4WD/AWD', 'Part-time 4-Wheel Drive': 'Part-time 4WD', '2-Wheel Drive': '2WD' };
const GAS = new Set(['Regular Gasoline', 'Premium Gasoline', 'Midgrade Gasoline']);

// atvType decides ev/phev/hybrid; everything else follows the primary fuel (so FFV, Bifuel and untagged cars are gas).
// Natural gas and hydrogen fit none of the five kinds -> null (row dropped and counted).
export function kindOf(atvType, fuel) {
  if (atvType === 'EV') return 'ev';
  if (atvType === 'Plug-in Hybrid') return 'phev';
  if (atvType === 'Hybrid') return 'hybrid';
  if (fuel === 'Diesel') return 'diesel';
  return GAS.has(fuel) ? 'gas' : null;
}

const collator = new Intl.Collator('en', { numeric: true });
const byKey = ([a], [b]) => collator.compare(a, b);
const pos = (s) => (Number(s) > 0 ? Number(s) : null);
const at = (map, key, init) => map.get(key) ?? map.set(key, init()).get(key);

const clusters = (items) => {
  const m = new Map();
  for (const it of items) at(m, it.e.trim, () => []).push(it);
  return [...m.values()].filter((g) => g.length > 1);
};

// Colliding labels get engine / transmission / class / induction / fuel descriptors, but only ones that tell them apart; EPA id is the last resort.
function uniqueTrims(items) {
  for (let k = 0; k < items[0].extra.length; k++)
    for (const g of clusters(items))
      if (new Set(g.map((i) => i.extra[k])).size > 1) for (const { e, extra } of g) if (extra[k]) e.trim += `, ${extra[k]}`;
  let byId = 0;
  for (const g of clusters(items)) for (const { e } of g) { e.trim += ` [EPA ${e.id}]`; byId++; }
  return byId;
}

export function build(rows) {
  const [head, ...data] = rows;
  const stats = { read: 0, written: 0, dropped: {}, trimsById: 0 };
  const drop = (why) => { stats.dropped[why] = (stats.dropped[why] ?? 0) + 1; };
  const years = new Map(); // year -> make -> model -> [{ e: entry, extra: descriptors }]
  for (const cells of data) {
    if (cells.length === 1 && cells[0] === '') continue;
    stats.read++;
    const r = Object.fromEntries(head.map((h, i) => [h, cells[i] ?? '']));
    const year = Number(r.year), kind = kindOf(r.atvType, r.fuelType1);
    const [city, hwy, comb] = [r.city08, r.highway08, r.comb08].map((s) => (Number.isInteger(Number(s)) ? pos(s) : null));
    if (!year || !r.make || !r.model || !r.id) { drop('missing year/make/model/id'); continue; }
    if (!kind) { drop(`unsupported fuel (atvType "${r.atvType}", fuelType1 "${r.fuelType1}")`); continue; }
    if (!city || !hwy || !comb) { drop('zero or non-integer MPG'); continue; }
    const engine = kind === 'ev' ? 'Electric' : [pos(r.displ) && `${r.displ} L`, pos(r.cylinders) && `${r.cylinders} cyl`].filter(Boolean).join(', ');
    const e = { id: Number(r.id), trim: [engine, r.trany, DRIVE[r.drive] ?? r.drive].filter(Boolean).join(', '),
      fuel: r.fuelType1, kind, city, hwy, comb,
      kwh100: kind === 'ev' || kind === 'phev' ? pos(r.combE) : null,
      range: kind === 'ev' ? pos(r.range) : kind === 'phev' ? pos(r.rangeA) : null };
    at(at(at(years, year, () => new Map()), r.make, () => new Map()), r.model, () => []).push({ e, extra: [r.eng_dscr, r.trans_dscr, r.VClass, r.tCharger && 'Turbo', r.sCharger && 'Supercharged', r.fuelType1, r.startStop === 'Y' && 'Start-stop'] });
    stats.written++;
  }
  const files = new Map();
  for (const [year, makes] of years) {
    const sorted = [...makes].sort(byKey).map(([make, models]) => [make, Object.fromEntries([...models].sort(byKey).map(([model, items]) => {
      stats.trimsById += uniqueTrims(items);
      return [model, items.map((i) => i.e).sort((a, b) => collator.compare(a.trim, b.trim))];
    }))]);
    files.set(year, { year, makes: Object.fromEntries(sorted) });
  }
  return { files, stats };
}

function main(csvPath, outDir) {
  if (!csvPath || !outDir) throw new Error('usage: build-epa-data.mjs <vehicles.csv> <outDir>');
  const { files, stats } = build(parseCsv(readFileSync(csvPath, 'utf8')));
  mkdirSync(outDir, { recursive: true });
  const write = (name, v) => { const s = JSON.stringify(v); writeFileSync(join(outDir, name), s); return Buffer.byteLength(s); };
  const years = [...files.keys()].sort((a, b) => b - a);
  let total = write('years.json', years), big = ['', 0];
  for (const y of years) {
    const n = write(`${y}.json`, files.get(y));
    total += n;
    if (n > big[1]) big = [`${y}.json`, n];
  }
  const makes = new Set([...files.values()].flatMap((f) => Object.keys(f.makes)));
  const dropped = Object.entries(stats.dropped);
  console.log(`rows read: ${stats.read}\nrows written: ${stats.written}\nrows dropped: ${dropped.reduce((s, [, n]) => s + n, 0)}`);
  for (const [why, n] of dropped) console.log(`  ${n} x ${why}`);
  console.log(`years: ${years.length} (${years.at(-1)}-${years[0]})\nmakes: ${makes.size}\ntrims disambiguated by EPA id: ${stats.trimsById}`);
  console.log(`output: ${years.length + 1} files, ${total} bytes; largest ${big[0]} (${big[1]} bytes)`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main(...process.argv.slice(2));
