#!/usr/bin/env node
// Builds the table of US state outlines that IterCosts bundles (Sources/IterCosts/Resources/Regions).
//
// README
// Source   U.S. Census Bureau, 2025 Cartographic Boundary File (shapefile), States and Equivalent Entities, 1:5,000,000.
//          https://www2.census.gov/geo/tiger/GENZ2025/shp/cb_2025_us_state_5m.zip  (metadata dated 2026-05)
//          Terms: free to use, "acknowledgement must be given to the U.S. Census Bureau as the source". Quoted in full in
//          research/SOURCES-TERMS.md, Part 4, of the trip-costs notes; the credit is registered as LicenceKey.censusBoundaries.
// Input    SHA-256 8a45692bc532dbd38938a1924f445850cef2682ea67d750d7fd2f19cfe836903, 1,120,533 bytes. The script refuses any other file:
//          a new vintage is a deliberate change of URL and hash below, and of the test points that depend on it.
// Re-run   curl -sS -L --max-time 60 -o cb_2025_us_state_5m.zip <URL above>
//          node Tools/regions/build-state-outlines.mjs cb_2025_us_state_5m.zip Packages/Iter/Sources/IterCosts/Resources/Regions
//          The .bin is byte for byte the same on every run; the manifest differs only in builtOn.
// Why the shapefile  It is the file the metadata describes, its coordinates are doubles, and the .dbf carries the USPS code. The KML
//          edition of the same vintage would need an XML parser for no gain. The zip is read here (central directory plus
//          node:zlib), so the hash is of the download itself and nothing is unpacked to disk.
// Kept     The 50 states and DC. Dropped: American Samoa, Guam, the Northern Mariana Islands, Puerto Rico and the U.S. Virgin
//          Islands, for which EIA has no price region.
// Not done No simplification beyond the Census file. Each coordinate is rounded to 1e-5 degree, which moves it by at most 0.56 m
//          (the script prints the measured maximum); consecutive vertices that coincide after rounding are merged.
// Accuracy The file states a scale, not a distance: "The intended display scale for this file is 1:5,000,000", for "visual display at
//          appropriate small scales only", and it "should not be used for ... determining precise geographic area relationships".
//          Measured on 2026-12-21 against the 1:500,000 edition of the same vintage, with 1,000,000 random points that file puts
//          inside a state: 99.957% are inside the same state here; 0.011% are inside a neighbouring state, at most 1.72 km from the
//          right outline; 0.030% are inside none but within 1.84 km of the right one; 0.003% are further (small islands this file
//          leaves out). And the worst coast drift: a vertex of this file is a median 0 m, 99th percentile 0.7 km, at most 8.1 km
//          (the Louisiana marsh coast) from the 500k outline. That is why the lookup takes the nearest outline within 2 km.
//
// Format of state-outlines.bin: little-endian Int32 words, nothing else.
//   version (1), scale (units per degree, 100000; the reader refuses any other), state count
//   per state, sorted by USPS code: code (first letter << 8 | second letter), ring count
//   per ring: minX, minY, maxX, maxY, vertex count (closed: the last vertex is the first), then x, y for each vertex
// x is longitude and y is latitude times scale, rounded. Rings are in the Census file's order. A hole would be a ring inside another
// ring of its state; the lookup counts crossings over all of a state's rings, so it needs no flag (this vintage has none).

import { createHash } from 'node:crypto'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { inflateRawSync } from 'node:zlib'

const SOURCE = 'https://www2.census.gov/geo/tiger/GENZ2025/shp/cb_2025_us_state_5m.zip'
const SHA256 = '8a45692bc532dbd38938a1924f445850cef2682ea67d750d7fd2f19cfe836903'
const NAME = 'cb_2025_us_state_5m'
const SCALE = 100_000
const STATES = new Set('AK AL AR AZ CA CO CT DC DE FL GA HI IA ID IL IN KS KY LA MA MD ME MI MN MO MS MT NC ND NE NH NJ NM NV NY OH OK OR PA RI SC SD TN TX UT VA VT WA WI WV WY'.split(' '))

const [zipPath, outDir] = process.argv.slice(2)
if (!zipPath || !outDir) {
  console.error('usage: node build-state-outlines.mjs cb_2025_us_state_5m.zip <output directory>')
  process.exit(2)
}
const zip = readFileSync(zipPath)
const sha256 = createHash('sha256').update(zip).digest('hex')
if (sha256 !== SHA256) throw new Error(`${zipPath} is not the pinned download: SHA-256 ${sha256}`)

const files = unzip(zip)
const shp = files[`${NAME}.shp`], dbf = files[`${NAME}.dbf`]
const codes = stateCodes(dbf)
const shapes = polygons(shp)
if (codes.length !== shapes.length) throw new Error('the .dbf and the .shp disagree on the feature count')

let rings = 0, vertices = 0, merged = 0, maxError = 0
const states = codes.flatMap((code, i) => (STATES.has(code) ? [{ code, rings: shapes[i].map(quantised) }] : []))
if (states.length !== STATES.size) throw new Error(`${states.length} of the ${STATES.size} states and DC are in the file`)
states.sort((a, b) => (a.code < b.code ? -1 : 1))
const words = [1, SCALE, states.length]
for (const { code, rings: list } of states) {
  words.push(code.charCodeAt(0) << 8 | code.charCodeAt(1), list.length)
  for (const ring of list) {
    const xs = ring.map(p => p[0]), ys = ring.map(p => p[1])
    words.push(Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys), ring.length, ...ring.flat())
    rings++
    vertices += ring.length
    // The lookup does not wrap longitude, which is only right while no outline is within a tolerance of the antimeridian.
    if (Math.max(...xs.map(Math.abs)) > 179.9 * SCALE) throw new Error(`${code} has a vertex within 0.1 degree of the antimeridian`)
  }
}
const table = Buffer.from(Int32Array.from(words).buffer)
mkdirSync(outDir, { recursive: true })
writeFileSync(`${outDir}/state-outlines.bin`, table)
writeFileSync(`${outDir}/state-outlines.json`, JSON.stringify({
  source: 'U.S. Census Bureau, 2025 Cartographic Boundary File, States and Equivalent Entities, 1:5,000,000 (shapefile)',
  url: SOURCE, vintage: 2025, inputSHA256: sha256, inputBytes: zip.length, builtOn: new Date().toISOString().slice(0, 10),
  features: states.length, rings, vertices, scale: SCALE, bytes: table.length, droppedTerritories: codes.filter(code => !STATES.has(code)).sort(),
}, null, 2) + '\n')
console.log(`${states.length} states, ${rings} rings, ${vertices} vertices, ${table.length} bytes; ${merged} duplicate vertices merged;`
  + ` largest rounding error ${(maxError * 111_195 / SCALE).toFixed(2)} m`)

/** Rounds a ring to the table's grid and drops vertices that now coincide with the one before. */
function quantised(ring) {
  const out = []
  for (const [lon, lat] of ring) {
    const x = Math.round(lon * SCALE), y = Math.round(lat * SCALE)
    maxError = Math.max(maxError, Math.abs(x - lon * SCALE), Math.abs(y - lat * SCALE))
    const last = out[out.length - 1]
    if (last && last[0] === x && last[1] === y) merged++
    else out.push([x, y])
  }
  if (out.length < 4 || out[0][0] !== out.at(-1)[0] || out[0][1] !== out.at(-1)[1]) throw new Error('a ring is not a closed ring of at least three vertices')
  return out
}

/** The USPS code of each record, in file order. */
function stateCodes(dbf) {
  const count = dbf.readUInt32LE(4), headerLength = dbf.readUInt16LE(8), recordLength = dbf.readUInt16LE(10)
  let at = -1, width = 0, offset = 1
  for (let o = 32; dbf[o] !== 0x0d; o += 32) {
    const name = dbf.toString('latin1', o, o + 11).replace(/\0.*/, ''), length = dbf[o + 16]
    if (name === 'STUSPS') [at, width] = [offset, length]
    offset += length
  }
  if (at < 0) throw new Error('no STUSPS field')
  return Array.from({ length: count }, (_, i) => dbf.toString('latin1', headerLength + i * recordLength + at, headerLength + i * recordLength + at + width).trim())
}

/** Every record of a polygon shapefile as a list of rings of [longitude, latitude]. */
function polygons(shp) {
  const view = new DataView(shp.buffer, shp.byteOffset, shp.byteLength)
  const records = []
  for (let o = 100; o < shp.length; o += 8 + view.getInt32(o + 4) * 2) {
    if (view.getInt32(o + 8, true) !== 5) throw new Error('not a polygon record')
    const partCount = view.getInt32(o + 44, true), pointCount = view.getInt32(o + 48, true)
    const starts = Array.from({ length: partCount }, (_, i) => view.getInt32(o + 52 + 4 * i, true)).concat(pointCount)
    const points = o + 52 + 4 * partCount
    records.push(starts.slice(1).map((end, i) => Array.from({ length: end - starts[i] }, (_, k) => {
      const at = points + 16 * (starts[i] + k)
      return [view.getFloat64(at, true), view.getFloat64(at + 8, true)]
    })))
  }
  return records
}

/** The entries of a zip by name, read through its central directory. */
function unzip(buffer) {
  const entries = {}
  const end = buffer.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]))
  let o = buffer.readUInt32LE(end + 16)
  for (let n = buffer.readUInt16LE(end + 10); n > 0; n--) {
    const method = buffer.readUInt16LE(o + 10), size = buffer.readUInt32LE(o + 20), nameLength = buffer.readUInt16LE(o + 28)
    const extraLength = buffer.readUInt16LE(o + 30), commentLength = buffer.readUInt16LE(o + 32), local = buffer.readUInt32LE(o + 42)
    const start = local + 30 + buffer.readUInt16LE(local + 26) + buffer.readUInt16LE(local + 28)
    const data = buffer.subarray(start, start + size)
    entries[buffer.toString('utf8', o + 46, o + 46 + nameLength)] = method === 0 ? data : inflateRawSync(data, { maxOutputLength: 1 << 26 })
    o += 46 + nameLength + extraLength + commentLength
  }
  return entries
}
