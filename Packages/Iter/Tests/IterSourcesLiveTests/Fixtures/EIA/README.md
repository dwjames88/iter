# EIA weekly retail fuel prices

Recorded 2026-12-21 with `curl -sS -L --max-time 30` (GET; the server answers HEAD with 503), no key, no cookies. Not in `manifest.tsv` and not re-recorded by `record.sh`. U.S. Energy Information Administration, U.S. government work, public domain (https://www.eia.gov/about/copyrights_reuse.php). Read by `EIATests.swift`.

| File | Request | Fetched (UTC) | HTTP | Bytes | SHA-256 |
|---|---|---|---|---|---|
| `gas_diesel_rss.xml` | `GET https://www.eia.gov/petroleum/gasdiesel/includes/gas_diesel_rss.xml` | 2026-12-21T23:09:17Z | 200 | 2486 | `216820d1ffeed5421add4ca6f695cf8d95348c1926db475e3288cc7be8c94e55` |
| `pet_pri_gnd_a_epmm_pte_dpgal_w.htm` | `GET https://www.eia.gov/dnav/pet/pet_pri_gnd_a_epmm_pte_dpgal_w.htm` (midgrade) | 2026-12-21T23:09:17Z | 200 | 32538 | `82603d8bb3e3debf28e2caa1933935bb0af63205a5381861d6c607d2cbf8fd13` |
| `pet_pri_gnd_a_epmp_pte_dpgal_w.htm` | `GET https://www.eia.gov/dnav/pet/pet_pri_gnd_a_epmp_pte_dpgal_w.htm` (premium) | 2026-12-21T23:09:17Z | 200 | 32537 | `9aa0813af131b08728bb7fa1c8ebf4ef3a9db48c4df9fc24b6c7a0aafa02f48a` |

All three are for the week of Monday 2026-12-14 and state their publication on Tuesday 2026-12-15: the RSS item's `<pubDate>Tue, 15 Dec 2026 08:38:15 EST</pubDate>` (line 18), each table's `<td class="Update">Release Date: 12/15/2026</td>` (line 756).

The other files are hand-made from those three, one change each, for the fail-closed tests:

| File | Change |
|---|---|
| `rss-truncated.xml` | cut right after "3.098 ... Rocky Mountain" |
| `rss-renamed-heading.xml` | "Regular Gasoline Retail Price" renamed "Regular Gasoline Retail Price, All Formulations" |
| `rss-price-zero.xml`, `rss-price-999.xml` | Rocky Mountain regular 0.000, 999.000 |
| `rss-missing-row.xml` | the Rocky Mountain regular line removed |
| `rss-non-utf8.xml` | bytes FF FE inside "Rocky Mountain" |
| `rss-oversized.xml` | an XML comment before `</rss>` making it `EIAMapping.maxBodyBytes` + 1 bytes |
| `rss-next-week.xml` | a synthetic next release: "Data For 12/21/26", pubDate "Tue, 22 Dec 2026", U.S. regular 3.350, Rocky Mountain regular removed |
| `rss-next-week-regular-broken.xml` | `rss-next-week.xml` with "Regular Gasoline Retail Price" renamed "Regular Gasoline Retail Price, All Formulations" |
| `rss-city-as-state.xml` | the New York state line removed and "New York City" renamed "New York" |
| `rss-figure-na.xml`, `rss-figure-dashes.xml`, `rss-figure-blank.xml` | the figure "NA" for Rocky Mountain, "--" for Florida, blank for Colorado (regular) |
| `rss-pubdate-wrong-weekday.xml` | pubDate "Wed, 15 Dec 2026 …" (a Tuesday) |
| `rss-pubdate-late.xml` | pubDate "Fri, 25 Dec 2026 …" (11 days after the Monday) |
| `midgrade-truncated.htm` | cut after Colorado's newest cell |
| `midgrade-renamed-column.htm` | header "12/14/26" renamed "Week of 12/14/26" |
| `midgrade-price-zero.htm`, `midgrade-price-999.htm` | PADD 4 newest cell 0.000, 999.000 |
| `midgrade-missing-row.htm` | the PADD 4 row removed |
| `midgrade-extra-column.htm` | a seventh header "Change" and a cell after every newest cell |
| `midgrade-extra-cell-padd4.htm` | one extra cell in the PADD 4 row only |
| `midgrade-release-date-garbled.htm` | "Release Date: 2026-12-15" |
| `midgrade-release-date-early.htm` | "Release Date: 12/13/2026" (the day before the Monday) |
| `midgrade-non-utf8.htm` | bytes FF FE inside "Rocky Mountain (PADD 4)" |
