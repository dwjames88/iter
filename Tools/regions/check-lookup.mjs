#!/usr/bin/env node
// The state lookup of IterCosts (StateOutlines.swift) in JavaScript, over the generated table. The Swift is a transcription of
// `lookup` below, and the points are those of StateOutlinesTests.swift (test-points.mjs).
//
//   node Tools/regions/check-lookup.mjs Packages/Iter/Sources/IterCosts/Resources/Regions/state-outlines.bin [points|grid|all]
//
// Everything that decides an answer is integer arithmetic on the table's own grid (products stay below 2^53), so JavaScript and
// Swift agree exactly; the only floating point is the distance in metres of a miss, which is compared with the tolerance.
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

export const TOLERANCE = 2000          // metres, the ruling's figure; REGIONS-NOTES.md gives the measurement behind it
const METRES_PER_DEGREE = 111_195

const SCALE = 100_000

/** `Ring.read`: the ring whose header is at `at`, or null unless all of it is in `w`, it is closed, its vertices are in its box and its box is on the earth. */
function readRing(w, at) {
  if (!(at + 5 <= w.length && w[at + 4] >= 4 && at + 5 + 2 * w[at + 4] <= w.length)) return null
  const ring = { minX: w[at], minY: w[at + 1], maxX: w[at + 2], maxY: w[at + 3], start: at + 5, count: w[at + 4] }
  if (!(ring.minX >= -18_000_000 && ring.maxX <= 18_000_000 && ring.minY >= -9_000_000 && ring.maxY <= 9_000_000
    && w[ring.start] === w[ring.start + 2 * ring.count - 2] && w[ring.start + 1] === w[ring.start + 2 * ring.count - 1])) return null
  for (let v = 0; v < ring.count; v++) {
    const x = w[ring.start + 2 * v], y = w[ring.start + 2 * v + 1]
    if (!(x >= ring.minX && x <= ring.maxX && y >= ring.minY && y <= ring.maxY)) return null
  }
  return ring
}

/** `StateOutlines.init(data:)`: the bytes as states of rings, or an Error('malformed') for anything that is not the layout described in build-state-outlines.mjs. */
export function parse(bytes) {
  const malformed = () => new Error('malformed')
  if (bytes.length < 12 || bytes.length % 4 !== 0) throw malformed()
  const w = new Int32Array(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length))
  if (!(w[0] === 1 && w[1] === SCALE && w[2] > 0)) throw malformed()
  const states = []
  let at = 3
  for (let s = 0; s < w[2]; s++) {
    if (!(at + 2 <= w.length && w[at + 1] > 0 && [w[at] >> 8, w[at] & 0xff].every(c => c >= 65 && c <= 90))) throw malformed()
    const rings = []
    let k = at + 2
    for (let r = w[at + 1]; r > 0; r--) {
      const ring = readRing(w, k)
      if (!ring) throw malformed()
      rings.push(ring)
      k = ring.start + 2 * ring.count
    }
    states.push({ code: String.fromCharCode(w[at] >> 8, w[at] & 255), rings })
    at = k
  }
  if (at !== w.length) throw malformed()
  return { words: w, scale: SCALE, states }
}

export const load = path => parse(readFileSync(path))

/** Even-odd crossing test on the grid, exact. A point on an edge counts as east of a vertical edge and north of a horizontal one. */
function ringContains(w, ring, x, y) {
  let inside = false
  for (let k = 1; k < ring.count; k++) {
    const xi = w[ring.start + 2 * k], yi = w[ring.start + 2 * k + 1], xj = w[ring.start + 2 * k - 2], yj = w[ring.start + 2 * k - 1]
    if ((yi > y) !== (yj > y)) {
      const left = (x - xi) * (yj - yi), right = (xj - xi) * (y - yi)
      if (yj > yi ? left < right : left > right) inside = !inside
    }
  }
  return inside
}

/** Squared distance in metres from the point to the nearest edge of the ring. */
function ringDistance2(w, ring, x, y, mx, my) {
  let best = Infinity
  let ax = (w[ring.start] - x) * mx, ay = (w[ring.start + 1] - y) * my
  for (let k = 1; k < ring.count; k++) {
    const bx = (w[ring.start + 2 * k] - x) * mx, by = (w[ring.start + 2 * k + 1] - y) * my
    const dx = bx - ax, dy = by - ay, length = dx * dx + dy * dy
    const along = length > 0 ? Math.min(1, Math.max(0, -(ax * dx + ay * dy) / length)) : 0
    best = Math.min(best, (ax + along * dx) ** 2 + (ay + along * dy) ** 2)
    ;[ax, ay] = [bx, by]
  }
  return best
}

const round = v => Math.sign(v) * Math.round(Math.abs(v))     // half away from zero, as Swift's .rounded()

/** Every state whose outline contains the grid point, in table order. */
export function containing(table, x, y) {
  const { words, states } = table
  return states.filter(s => s.rings.reduce((inside, r) =>
    x >= r.minX && x <= r.maxX && y >= r.minY && y <= r.maxY && ringContains(words, r, x, y) ? !inside : inside, false)).map(s => s.code)
}

/** The nearest outline's state and its distance in metres, or null when none is within the tolerance. */
export function nearest(table, x, y) {
  const { words, states, scale } = table
  const my = METRES_PER_DEGREE / scale, mx = my * Math.cos(y / scale * Math.PI / 180)
  const reachX = TOLERANCE / mx, reachY = TOLERANCE / my
  let best = TOLERANCE ** 2, code = null
  for (const s of states) for (const r of s.rings) {
    if (x < r.minX - reachX || x > r.maxX + reachX || y < r.minY - reachY || y > r.maxY + reachY) continue
    const d2 = ringDistance2(words, r, x, y, mx, my)
    if (d2 < best) { best = d2; code = s.code }
  }
  return code && { code, metres: Math.sqrt(best) }
}

/** The lookup: the state that contains the point, else the nearest within the tolerance, else null. */
export function lookup(table, latitude, longitude) {
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || Math.abs(latitude) > 90 || Math.abs(longitude) > 180) return null
  const x = round(longitude * table.scale), y = round(latitude * table.scale)
  return containing(table, x, y)[0] ?? nearest(table, x, y)?.code ?? null
}

// ---- the checks ---------------------------------------------------------------------------------------------------------------

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [path, what = 'all'] = process.argv.slice(2)
  const table = load(path)
  if (what === 'points' || what === 'all') await points(table)
  if (what === 'grid' || what === 'all') grid(table)
}

async function points(table) {
  const { default: list, capitals } = await import('./test-points.mjs')
  let failed = 0
  for (const p of list) {
    const got = lookup(table, p.lat, p.lon)
    const x = round(p.lon * table.scale), y = round(p.lat * table.scale)
    const inside = Number.isFinite(x + y) ? containing(table, x, y) : []
    const near = inside.length || !Number.isFinite(x + y) ? null : nearest(table, x, y)
    if (got !== p.expect) failed++
    console.log(`${got === p.expect ? 'ok  ' : 'FAIL'} ${p.name.padEnd(44)} ${String(p.lat).padStart(10)} ${String(p.lon).padStart(11)}  expect ${String(p.expect).padEnd(4)} got ${String(got).padEnd(4)}`
      + (inside.length ? ` inside ${inside}` : near ? ` nearest ${near.code} at ${near.metres.toFixed(0)} m` : ' in none, none within tolerance'))
  }
  const wrong = capitals.filter(([code, , lat, lon]) => lookup(table, lat, lon) !== code)
  console.log(`${list.length - failed}/${list.length} points as expected; ${capitals.length - wrong.length}/${capitals.length} state capitals in their own state ${wrong.map(c => c[0])}`)
  if (failed || wrong.length) process.exitCode = 1

  tables()
}

/** The small tables of StateOutlinesTests.swift: a hole, and every way the reader must refuse a table without trapping. */
function tables() {
  const square = (x0, y0, x1, y1) => [[x0, y0], [x1, y0], [x1, y1], [x0, y1], [x0, y0]]
  const table = states => [1, SCALE, states.length, ...states.flatMap(([code, rings]) => [code.charCodeAt(0) << 8 | code.charCodeAt(1), rings.length, ...rings.flatMap(r => {
    const xs = r.map(v => v[0]), ys = r.map(v => v[1])
    return [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys), r.length, ...r.flat()]
  })])]
  const words = (code, rings) => table([[code, rings]])
  const bytes = w => Buffer.from(Int32Array.from(w).buffer)
  const report = (ok, text) => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${text}`); if (!ok) process.exitCode = 1 }

  // The outer square is 0.1 degree and the hole 0.04 degree, so the hole's middle is 2.2 km from its own edge.
  const holed = parse(bytes(words('HH', [square(0, 0, 10_000, 10_000), square(3_000, 3_000, 7_000, 7_000)])))
  for (const [what, lat, lon, expect] of [['in the ring, outside the hole', 0.01, 0.01, 'HH'], ['in the hole, 0.6 km from its edge (the nearest-outline rule)', 0.05, 0.035, 'HH'],
    ['in the hole, 2.2 km from every edge', 0.05, 0.05, null], ['far outside', 0.05, 0.5, null]]) {
    const got = lookup(holed, lat, lon)
    report(got === expect, `hole: ${what}: ${got}`)
  }

  // A point on the line two outlines share is on the box of both, and the box test includes the box's own edge.
  const sideBySide = parse(bytes(table([['AA', [square(0, 0, 10_000, 10_000)]], ['BB', [square(10_000, 0, 20_000, 10_000)]]])))
  const stacked = parse(bytes(table([['AA', [square(0, 0, 10_000, 10_000)]], ['BB', [square(0, 10_000, 10_000, 20_000)]]])))
  for (const [what, t, lat, lon, expect] of [['side by side, one grid unit west of the line', sideBySide, 0.05, 0.09999, 'AA'], ['side by side, on the line', sideBySide, 0.05, 0.1, 'BB'],
    ['stacked, one grid unit south of the line', stacked, 0.09999, 0.05, 'AA'], ['stacked, on the line', stacked, 0.1, 0.05, 'BB']]) {
    const got = lookup(t, lat, lon)
    report(got === expect, `box edge: ${what}: ${got}`)
  }

  // Indices into the good table: 0 version, 1 scale, 2 states, 3 code, 4 rings, 5-8 box, 9 vertices, 10-19 the five vertices.
  const good = words('HH', [square(0, 0, 10_000, 10_000)])
  const changed = (index, value) => good.map((w, i) => (i === index ? value : w))
  const damaged = [
    ['empty', Buffer.alloc(0)],
    ['not whole words', bytes(good).subarray(0, bytes(good).length - 1)],
    ['header only', bytes(good).subarray(0, 12)],
    ['a ring cut short', bytes(good).subarray(0, bytes(good).length - 4)],
    ['a word too many', bytes([...good, 0])],
    ['another version', bytes(changed(0, 2))],
    ['another scale', bytes(changed(1, 1_000))],
    ['no states', bytes(changed(2, 0))],
    ['a state count past the end', bytes(changed(2, 2))],
    ['a code that is not two capitals', bytes(changed(3, 0))],
    ['a negative ring count', bytes(changed(4, -1))],
    ['a ring count past the end', bytes(changed(4, 2_147_483_647))],
    ['a vertex count past the end', bytes(changed(9, 2_147_483_647))],
    ['a ring of two vertices', bytes(words('HH', [[[0, 0], [1, 1]]]))],
    ['a box that misses a vertex', bytes(changed(5, 5_000))],
    ['an open ring', bytes(changed(18, 5))],
    ['vertices at the ends of Int32, whose products would overflow', bytes(words('HH', [square(-2_147_483_648, -2_147_483_648, 2_147_483_647, 2_147_483_647)]))],
    ['a longitude beyond 180 degrees', bytes(words('HH', [[[0, 0], [18_000_001, 0], [18_000_001, 10_000], [0, 10_000], [0, 0]]]))],
    ['a latitude beyond 90 degrees', bytes(words('HH', [[[0, 0], [10_000, 0], [10_000, 9_000_001], [0, 9_000_001], [0, 0]]]))],
  ]
  parse(bytes(good))
  for (const [name, data] of damaged) {
    let threw = null
    try { parse(data) } catch (error) { threw = error.message }
    report(threw === 'malformed', `damaged table, ${name}: ${threw ?? 'ACCEPTED'}`)
  }
}

function grid(table) {
  const step = 0.02, counts = { one: 0, none: 0, two: 0 }, twos = []
  let total = 0
  for (let lat = 24.4; lat <= 49.4; lat += step) for (let lon = -125; lon <= -66.9; lon += step) {
    const found = containing(table, round(lon * table.scale), round(lat * table.scale))
    total++
    if (found.length === 1) counts.one++
    else if (found.length === 0) counts.none++
    else { counts.two++; if (twos.length < 10) twos.push(`${lat.toFixed(2)},${lon.toFixed(2)} ${found}`) }
  }
  console.log(`CONUS grid, ${step} degree step, lat 24.4..49.4, lon -125..-66.9: ${total} points; in exactly one state ${counts.one}, in none ${counts.none}, in two or more ${counts.two}`)
  if (twos.length) console.log('  in two or more:', twos.join('; '))
  for (const [name, la0, la1, lo0, lo1] of [['Alaska east of 180, lat 51..72', 51, 72, -180, -129], ['Aleutians west of 180, lat 51..54', 51, 54, 172, 180], ['Hawaii', 18.8, 22.4, -160.4, -154.7]]) {
    const c = { one: 0, none: 0, two: 0 }
    for (let lat = la0; lat <= la1; lat += step) for (let lon = lo0; lon <= lo1; lon += step) {
      const n = containing(table, round(lon * table.scale), round(lat * table.scale)).length
      c[n === 1 ? 'one' : n === 0 ? 'none' : 'two']++
    }
    console.log(`${name}: in one ${c.one}, none ${c.none}, two or more ${c.two}`)
  }
  edges(table)
  timing(table)
}

/** Every edge of at least 40 m, tested 15 m to each side: one side must be inside the edge's own state and the other must not. Two states
 *  claiming one side, or neither side in the edge's state, would be a gap or an overlap in the outlines. */
function edges(table) {
  const { words: w, scale, states } = table
  let tested = 0, shared = 0, boundary = 0, bad = 0
  const examples = []
  for (const s of states) for (const r of s.rings) for (let k = 1; k < r.count; k++) {
    const x0 = w[r.start + 2 * k - 2], y0 = w[r.start + 2 * k - 1], x1 = w[r.start + 2 * k], y1 = w[r.start + 2 * k + 1]
    const my = METRES_PER_DEGREE / scale, mx = my * Math.cos((y0 + y1) / 2 / scale * Math.PI / 180)
    const dx = (x1 - x0) * mx, dy = (y1 - y0) * my, length = Math.hypot(dx, dy)
    if (length < 40) continue
    tested++
    const side = sign => containing(table, round((x0 + x1) / 2 - sign * 15 * dy / length / mx), round((y0 + y1) / 2 + sign * 15 * dx / length / my))
    const a = side(1), b = side(-1)
    const own = [a, b].filter(list => list.includes(s.code))
    if (own.length !== 1 || own[0].length !== 1 || [a, b].some(list => list.length > 1)) {
      bad++
      if (examples.length < 8) examples.push(`${s.code} edge at ${(y0 / scale).toFixed(4)},${(x0 / scale).toFixed(4)}: ${a}|${b}`)
    } else if ([a, b].some(list => list.length && !list.includes(s.code))) shared++
    else boundary++
  }
  console.log(`edges of 40 m or more: ${tested}; ${shared} border another state's outline, ${boundary} border no outline (coast, Canada, Mexico), ${bad} neither (gap, overlap or a sliver narrower than 30 m)`)
  if (examples.length) console.log('  e.g.', examples.join('; '))
}

function timing(table) {
  let seed = 7
  const next = () => (seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296
  const points = Array.from({ length: 20000 }, () => [27 + next() * 21, -122 + next() * 52])
  for (const [label, run] of [['a point in the lower 48 box', p => lookup(table, p[0], p[1])], ['a miss 80 km off Florida, inside the bounding box of its biggest ring', () => lookup(table, 27, -83.5)]]) {
    const t0 = performance.now()
    for (const p of points) run(p)
    console.log(`timing, ${label}: ${((performance.now() - t0) / points.length * 1000).toFixed(1)} microseconds per lookup (node, after warm-up)`)
  }
}
