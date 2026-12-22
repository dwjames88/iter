#!/usr/bin/env node
// Writes the fixture of StateOutlinesTests.thousandsOfPointsAgreeWithTheJavaScriptReference: 3,000 fixed points and the state that
// check-lookup.mjs (the JavaScript the Swift lookup transcribes) gives each, as [latitude, longitude, USPS code or null]. Seeded, so the same file
// on every run. Three kinds of point: 1,000 uniform over boxes of the lower 48, Alaska, Hawaii and the Aleutians; 1,700 within 4 km of a vertex of the
// table, so the nearest-outline rule and the 2 km edge are exercised on both sides; 300 on the grid points nearest an edge, where only the integer
// crossing test and its on-the-line rule decide.
// Run: node Tools/regions/make-state-points.mjs Packages/Iter/Sources/IterCosts/Resources/Regions/state-outlines.bin Packages/Iter/Tests/IterCostsTests/Fixtures/state-points.json
import { writeFileSync } from 'node:fs'
import { load, lookup } from './check-lookup.mjs'

const [tablePath, outPath] = process.argv.slice(2)
const table = load(tablePath)
let seed = 20261222
const random = () => {                         // mulberry32
  let t = (seed += 0x6d2b79f5)
  t = Math.imul(t ^ (t >>> 15), t | 1)
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296
}
const vertices = table.states.flatMap(s => s.rings.flatMap(r => Array.from({ length: r.count - 1 }, (_, k) => r.start + 2 * k)))
const point = (lat, lon) => [Number(lat.toFixed(6)), Number(lon.toFixed(6))]
const points = []

const boxes = [[24.4, 49.4, -125, -66.9, 0.85], [51, 71.5, -179.2, -129.9, 0.1], [18.9, 22.3, -160.3, -154.8, 0.03], [51, 53, 172, 179.8, 0.02]]
for (let i = 0; i < 1000; i++) {
  let r = random(), box = boxes[0]
  for (const b of boxes) { if (r < b[4]) { box = b; break } r -= b[4] }
  points.push(point(box[0] + random() * (box[1] - box[0]), box[2] + random() * (box[3] - box[2])))
}
for (let i = 0; i < 1700; i++) {
  const at = vertices[Math.floor(random() * vertices.length)]
  const lat = table.words[at + 1] / table.scale, lon = table.words[at] / table.scale
  const metres = random() * 4000, bearing = random() * 2 * Math.PI
  points.push(point(lat + metres * Math.cos(bearing) / 111_195, lon + metres * Math.sin(bearing) / (111_195 * Math.cos(lat * Math.PI / 180))))
}
for (let i = 0; i < 300; i++) {
  const at = vertices[Math.floor(random() * vertices.length)], t = random()
  const x = Math.round(table.words[at] + t * (table.words[at + 2] - table.words[at]))
  const y = Math.round(table.words[at + 1] + t * (table.words[at + 3] - table.words[at + 1]))
  points.push([Number((y / table.scale).toFixed(5)), Number((x / table.scale).toFixed(5))])
}

const rows = points.map(([lat, lon]) => [lat, lon, lookup(table, lat, lon)])
writeFileSync(outPath, '[\n' + rows.map(r => JSON.stringify(r)).join(',\n') + '\n]\n')
const nobody = rows.filter(r => r[2] === null).length
console.log(`${rows.length} points; ${rows.length - nobody} in a state, ${nobody} in none; ${new Set(rows.map(r => r[2])).size - 1} states`)
