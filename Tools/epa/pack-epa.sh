#!/bin/sh
# Packs the files of build-epa-data.mjs into the bundle IterCosts reads (Sources/IterCosts/Resources/EPA): years.json as it is, every
# {year}.json as {year}.json.lzfse, and a MANIFEST.json with the source and each file's size and SHA-256. Each packed file is decoded
# again and compared with its input before the manifest is written.
# Usage: Tools/epa/pack-epa.sh <jsonDir> <outDir> <vehicles.csv.zip> <vehicles.csv> <fetchedFrom>
# Reads <jsonDir>, the zip and the csv; writes only <outDir>, which must not exist yet. <fetchedFrom> says where the zip came from.
# Nothing that varies from run to run is written (no date), so the same inputs give the same files on any day.
# Measured on the 2026-11-20 file (44 year files, 8,276,469 bytes of JSON): lzfse 792,149 bytes, zlib 776,249, lzma 543,904, lz4 1,469,635.
# LZFSE stays: lzma is 31% smaller (248 KB) for about 0.6 ms more a year, and zlib only 2% smaller.
set -eu
[ $# -eq 5 ] || { echo "usage: $0 <jsonDir> <outDir> <vehicles.csv.zip> <vehicles.csv> <fetchedFrom>" >&2; exit 2; }
json=$1 out=$2 zip=$3 csv=$4 from=$5
tool=/usr/bin/compression_tool
years=$(node -e 'for (const y of JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))) console.log(y)' "$json/years.json")
mkdir "$out"
cp "$json/years.json" "$out/years.json"
for y in $years; do
  "$tool" -encode -a lzfse -i "$json/$y.json" -o "$out/$y.json.lzfse"
  [ "$("$tool" -decode -a lzfse -i "$out/$y.json.lzfse" | shasum -a 256)" = "$(shasum -a 256 < "$json/$y.json")" ] || { echo "$y: decoded file differs from its input" >&2; exit 1; }
done
node - "$json" "$out" "$zip" "$csv" "$from" <<'EOF'
const { readFileSync, writeFileSync } = require('node:fs');
const { createHash } = require('node:crypto');
const { execFileSync } = require('node:child_process');
const [json, out, zip, csv, from] = process.argv.slice(2);
const sha = (buf) => createHash('sha256').update(buf).digest('hex');
const entriesOf = (file) => Object.values(file.makes).reduce((n, models) => n + Object.values(models).reduce((m, rows) => m + rows.length, 0), 0);
const [, month, day, year] = execFileSync('/usr/bin/unzip', ['-l', zip], { encoding: 'utf8' }).match(/(\d\d)-(\d\d)-(\d{4}) \d\d:\d\d\s+vehicles\.csv$/m);
const info = (buf) => ({ bytes: buf.length, sha256: sha(buf) });
const years = JSON.parse(readFileSync(`${json}/years.json`, 'utf8'));
const yearsFile = info(readFileSync(`${out}/years.json`));
const files = [{ name: 'years.json', ...yearsFile }];
for (const y of years) {
  const raw = readFileSync(`${json}/${y}.json`);
  const parsed = JSON.parse(raw);
  if (parsed.year !== y) throw new Error(`${y}.json holds the year ${parsed.year}`);
  const packed = info(readFileSync(`${out}/${y}.json.lzfse`));
  files.push({ name: `${y}.json.lzfse`, year: y, entries: entriesOf(parsed), ...packed, jsonBytes: raw.length, jsonSHA256: sha(raw) });
}
const total = (key) => files.reduce((n, f) => n + (f[key] ?? 0), 0);
const csvBuf = readFileSync(csv), zipBuf = readFileSync(zip);
const manifest = {
  format: 'years.json, then one {year}.json.lzfse for each year in it: the JSON of Tools/epa/build-epa-data.mjs, compressed with compression_tool -a lzfse',
  source: { epaFileDate: `${year}-${month}-${day}`, zipName: 'vehicles.csv.zip', zipBytes: zipBuf.length, zipSHA256: sha(zipBuf),
            csvName: 'vehicles.csv', csvBytes: csvBuf.length, csvSHA256: sha(csvBuf), fetchedFrom: from },
  yearCount: years.length, firstYear: Math.min(...years), lastYear: Math.max(...years),
  entries: total('entries'), jsonBytes: yearsFile.bytes + total('jsonBytes'), packedBytes: total('bytes'),
  files,
};
writeFileSync(`${out}/MANIFEST.json`, JSON.stringify(manifest, null, 2) + '\n');
console.log(`${years.length} years, ${manifest.entries} entries, ${manifest.jsonBytes} bytes of JSON -> ${manifest.packedBytes} bytes packed`);
EOF
