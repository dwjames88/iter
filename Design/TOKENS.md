# Iter design tokens

`Design/tokens.json` is the single source (Design Tokens Community Group format). Everything else is derived from it:

- `Packages/Iter/Sources/IterUI/Tokens/TokenValues.swift`, **generated** by `scripts/tokens.sh` (the `iter-tokens` tool, target `IterTokensTool`). It is marked GENERATED and is never edited by hand; a test in `IterUITests` fails when it differs from what the generator writes from `tokens.json`;
- the Swift API in `IterUI` (`IterColor`, `IterFont`, `IterSpace`, `IterGrid`, `IterRadius`, `IterSize`, `IterStroke`, `IterEvent` (also `IterChip`), `IterRamp`, `IterTone`, `IterText`, `GlassGeometry`), which reads the registry at run time and contains no literals;
- `Packages/Iter/Sources/IterUI/Tokens/LegacyTokens.swift`: what the old screens still read and DESIGN.md section 5 removes from `tokens.json` (the switch scores, the old type names, `radius/panel`, the control heights, the low-confidence opacity). Those values live in code, not in the registry, until phase 2 deletes the old screens and this file;
- optionally, `scripts/tokens.sh assets` writes `Tokens/*.colorset` and `AccentColor.colorset` for an asset catalogue (nothing reads them yet).

To change a token: edit `Design/tokens.json`, run `scripts/tokens.sh` (generate), then `scripts/tokens.sh check` (exit 0 when in sync) and `swift test --filter IterUITests`. `scripts/tokens.sh format` rewrites `tokens.json` in its canonical layout.

## The identity, in one paragraph

Everything is First Light. The palette is warm espresso ink, cream paper and a coral accent, used throughout: the interface accent, selection, focus, links, route lines, map pins, the sun marker, the logo dot and the app icon. The coral is used with restraint: it marks the one thing that acts or is selected, the route and the sun. The Light Index is a continuous ramp from white (no light) to a deep orange of its own (score 100), with ink on top. Status colours have their own hues and always come with an icon: warning is violet, danger is raspberry. Text, separators and the app's own backgrounds are our First Light inks and paper, not system colours. The system colours in the registry are `background/systemWindow`, for snapshot stand-ins, and `map/userLocation` (system blue), for the simulated location dot.

## Colour role rules (what each colour must never be used for)

Coral is used with restraint. It is for the one thing that acts or is selected, the route and the sun. It is never a score, a status, an error or a large fill behind text. Small text in the accent uses `accent/text`; small text on a coral fill uses `accent/emphasis`.

| Colour | Is for | Must never be |
|---|---|---|
| `accent/primary` (First Light coral) | Selection stroke, primary actions, focus, icons that act, large text | A score, a rating, "good", "done" or "success". A status or an error. A large fill behind text. Small text (use `accent/text`). |
| `accent/text` | Accent-coloured words: links, small labels | A fill. |
| `accent/emphasis` | A fill behind small text: the Best tag, stop numbers (`accent/onAccent` on it is 6.00:1) | A large fill, or a fill behind anything but small `accent/onAccent` text. |
| `accent/hover`, `accent/pressed`, `accent/disabled` | The matching states of a custom control's accent fill or icon | Anything but a state. |
| `selection/fill` | The fill of a selected row, day or window in the app's own views, always with an `accent/primary` stroke | A fill for anything not selected. |
| `route/active`, `route/inactive` | Route lines, trip connectors, the switchback device | Pin colours for data, or any rating. Coral here means "the way", never "good light". |
| `control/edge` | The boundary of a control where its fill alone does not mark it: a text field's box (3:1 or better on paper and on a module) | A route, a divider (`separator/default`), or a fill. |
| `map/userLocation` | The simulated user-location dot (`-IterLocation`), with a white ring; real locations use MapKit's own blue dot | Anything else; it is the one blue in the app. |
| `map/pin`, `map/pinInactive` | The selected spot pin and the stops of the day being looked at; the other stops and unselected stand-in pins | A rating. |
| `brand/dot` | The logo dot | Anything but the logo. |
| `map/sun` | The sun marker | A score, a status, a button, a large fill, text. It is not part of the ramp. |
| `map/moon` | The moon marker | A status. |
| `light/ramp/*` | The Light Index fill: five stops (0, 25, 50, 75, 100) of a continuous colour ramp by score | Green, red or a flat band colour. Anything that is not a Light Index value. |
| `light/rampText/*` | Score, symbol and time on the ramp fill: `ink`, `onBright` or `inverse` by the fill's luminance | Text on any other ground. |
| `*HC` colours (`accent/primaryHC`, `accent/textHC`, `accent/emphasisHC`, `text/secondaryHC`, `status/warningHC`, `status/dangerHC`, `route/activeHC`, `map/moonHC`, `map/pinInactiveHC`) | The value of the token without the suffix under Increase Contrast. The base token carries the pair in its `highContrast` extension; `IterColor.color(for:)` and `IterTone` resolve it | Anything but the pair. A token with no HC pair keeps its value. |
| `map/casing`, `map/plate` | The halo under pins, routes and light lines and the light bar's casing; the fill of clusters, labels and the imagery plate | Text colour. |
| `status/warning` (violet) | A warning, always with an icon and words | Amber (that is the ramp), coral, green. |
| `status/danger` (raspberry) | A failure or destructive action, always with an icon and words | Coral. It is kept 40 degrees or more (OKLCH) from the accent so it never reads as the brand. |
| `status/noForecast` (neutral grey) | The hollow ring and dashed arc: no forecast | A "low score". Unknown is not poor. |
| `sky/*` | The timeline's sky bands | Light Index fills (golden sky is not "Great"). |
| `cloud/*` | Cloud layers by altitude | Anything else. |
| `text/*`, `separator/default`, `background/window`, `background/control`, `background/content` | First Light ink and paper: everything the app draws itself. Text tokens are `IterInk`, which falls back to the system's hierarchical style in a selected system-list row; the UI kit's components use `IterText`, which is the system's vibrant `.primary` and `.secondary` on glass and the text tokens on an opaque ground | Replaced by system colours in the app's own views. |
| `background/systemWindow` | Snapshot stand-ins of system-drawn surfaces (sidebar, Settings) | The ground of the app's own content. |

Green is not used anywhere, and in particular never for "good". Success is ink with a check icon.

## Light Index ramp

The Light Index fill is a **continuous ramp by score** (0 to 100), not five flat bands: **score 0 is "no light"** (white in light appearance; the dark surface, just above the window, in dark appearance) and **score 100 is the ramp's own deepest orange** (`#C9502A` light, `#E68A62` dark), which is not `accent/primary`. The more vibrant the orange, the better the light. `IterColor.ramp(score:)` (Int or Double, clamped to 0...100, a dynamic light/dark colour on macOS and iOS) interpolates linearly in sRGB between five stop tokens, `light/ramp/0`, `/25`, `/50`, `/75` and `/100`; `IterRamp.fill(score:dark:)` is the same arithmetic as plain numbers, for tests. There is no band API: the score is the only input. Used by the score chip, the map pin dots, the cluster dot and the legend.

| Stop | Light | Dark | Reads as |
|---|---|---|---|
| 0 | `#FFFFFF` | `#1E1410` | no light: white / dark surface |
| 25 | `#FFEED9` | `#4A2E22` | cream / deep ember |
| 50 | `#FFCFA1` | `#8A4A32` | peach / burnt orange |
| 75 | `#E98A5A` | `#C4663F` | orange |
| 100 | `#C9502A` | `#E68A62` | deep orange / bright terracotta |

Luminance moves one way along the ramp (down in light, up in dark), so order survives greyscale (tested every 0.25 points).

**Text.** The text colour on a chip is chosen from the **fill's relative luminance**, in both appearances (DESIGN 4.1): `light/rampText/ink` (`#1E0F0A`) when the luminance is 0.21 or more; `light/rampText/onBright` (black) from 0.179 to 0.21, where neither ink nor white reaches 4.5:1; `light/rampText/inverse` (white) below 0.179. `IterRamp.textTone` is the one place that says so. It holds 4.5:1 at every score: the worst cases are 4.62 (light, score 96) and 4.58 (dark, near 66.5); at 0, 50 and 100 it is 18.62, 13.03, 4.66 in light and 18.06, 6.76, 7.25 in dark. The old switch-score tokens are gone.

**Hairline.** Fills below score `event/hairlineBelowScore` (45) are too close to the ground (white and pale peach on paper, the dark surface on the dark window) to read as a shape, so the unit and its legend swatch get a `separator/default` hairline. Higher scores have no stroke.


## Contrast numbers (WCAG 2.x, checked in tests)

Window grounds are First Light paper: light `#FFF8F0`, dark `#150C0A`. Cards are `#FFFDF9` / `#1F1512`. The system window (`background/systemWindow`, `#ECECEC` / `#1E1E1E`) is only where the system draws, such as Settings.

| Pair | Light | Dark | Rule |
|---|---|---|---|
| `text/primary` on `background/window` | 17.68 | 17.78 | text 4.5 |
| `text/primary` on `background/control` | 18.33 | 16.48 | text 4.5 |
| `text/secondary` on `background/window` | 6.22 | 8.52 | text 4.5 |
| `text/secondary` on `background/control` | 6.45 | 7.90 | text 4.5 |
| `text/secondary` on `background/systemWindow` | 5.54 | 7.36 | text 4.5 (Settings) |
| `text/primary` on `background/module` | 15.82 | 15.47 | text 4.5 |
| `text/secondary` on `background/module` | 5.56 | 7.41 | text 4.5 |
| `light/blueHour` on `background/window` | 7.11 | 7.94 | graphic 3 |
| `light/blueHour` on `background/module` | 6.36 | 6.91 | graphic 3 |
| `text/tertiary` on `background/window` | 2.73 | 3.65 | decoration only |
| `accent/text` on `background/window` | 5.70 | 8.30 | text 4.5 |
| `accent/text` on `background/control` | 5.91 | 7.70 | text 4.5 |
| `accent/text` on `background/systemWindow` | 5.08 | 7.18 | text 4.5 |
| `accent/primary` on `background/window` | 4.18 | 8.30 | graphic 3, large text 3 |
| `accent/primary` on `background/control` | 4.34 | 7.70 | graphic 3 |
| `accent/primary` on `background/systemWindow` | 3.73 | 7.18 | graphic 3 (system controls) |
| `accent/onAccent` on `accent/emphasis` | 6.00 | 8.30 | text 4.5 |
| `accent/onAccent` on `accent/primary` | 4.40 | 8.30 | icons and large text 3 |
| `text/primary` on `selection/fill` | 15.47 | 13.81 | text 4.5 |
| `text/secondary` on `selection/fill` | 5.44 | 6.62 | text 4.5 |
| `accent/text` on `selection/fill` | 4.98 | 6.45 | text 4.5 |
| `focus/ring` on `background/window` | 4.18 | 8.30 | graphic 3 |
| `route/active` on `background/window` | 4.18 | 8.30 | graphic 3 |
| `route/inactive` on `background/window` | 3.64 | 4.20 | graphic 3 |
| `map/pin` on `background/window` | 4.18 | 8.30 | graphic 3 |
| `map/pinInactive` on `background/window` | 4.28 | 4.91 | graphic 3 |
| `map/sun` on `background/window` | 4.18 | 8.30 | graphic 3 |
| `status/warning` on `background/window` | 6.21 | 8.78 | text 4.5 |
| `status/warning` on `background/control` | 6.44 | 8.14 | text 4.5 |
| `status/danger` on `background/window` | 7.14 | 7.81 | text 4.5 |
| `status/danger` on `background/control` | 7.40 | 7.24 | text 4.5 |
| `status/noForecast` on `background/window` | 4.81 | 6.89 | graphic 3 |
| `brand/dot` on `background/window` | 4.18 | 8.30 | logo (exempt) |
| Chip text on the ramp, worst score (rule of DESIGN 4.1) | 4.62 (score 96) | 4.58 (score 66.5) | text 4.5 |
| `status/warning` on `background/module` | 5.56 | 7.64 | text 4.5 |
| `status/danger` on `background/module` | 6.39 | 6.79 | text 4.5 |
| `accent/primaryHC` on paper; white on it | 6.52; 6.86 | 10.27 | text 4.5 |
| `text/secondaryHC` on paper | 10.15 | 11.98 | text 4.5 |
| White on `accent/emphasisHC` (ink on it in dark) | 8.89 | 10.27 | text 4.5 |
| `status/warningHC`, `status/dangerHC` on paper | 9.05; 9.78 | 11.91; 10.40 | text 4.5 |
| `route/activeHC`, `map/moonHC` against `map/casing` | 6.86; 9.26 | 10.27; 15.86 | graphic 3 |
| Light bar outline with its casing (ink beside card colour) | 18.33 | 16.48 | graphic 3 |

- `accent/primary` `#D9431A` is 4.18:1 on paper. It is for fills, icons, large text and graphics, not small text.
- `accent/text` `#B5360F` is the darker text-accent: 5.70:1 on paper and 5.08:1 on the system window.
- White on `#D9431A` is 4.40:1, so small text on a coral fill uses `accent/emphasis`, where `accent/onAccent` is 6.00:1.
- The text levels are ours. `text/tertiary` is 2.73:1 on paper: decoration and placeholders only, never information.

## Tokens

Every token, its values and its one job. Generated from the registry.

### Colours

| Token | Light | Dark | Increase Contrast (light / dark) | System alias | Single job |
|---|---|---|---|---|---|
| `accent/primary` | `#D9431A` | `#FF8A5C` | `#A82E08` / `#FFA883` |  | First Light coral. Interface accent: fills, icons, selection tint, focus, large text. Not small text on paper (4.18:1; use accent/text). Never a score, a status or an error. |
| `accent/text` | `#B5360F` | `#FF8A5C` | `#A82E08` / `#FFA883` |  | Accent as words (links, small labels) on paper or cards: 5.70:1 light, 8.30:1 dark. |
| `accent/hover` | `#C83D17` | `#FF9E78` |  |  | Accent fill while the pointer is over a custom control. |
| `accent/pressed` | `#B23510` | `#F07A4C` |  |  | Accent fill while a custom control is pressed. |
| `accent/disabled` | `#EBC3B2` | `#5E3426` |  |  | Accent fill or icon on a disabled custom control. Decorative contrast by design; pair with text/quaternary. |
| `accent/emphasis` | `#B5360F` | `#FF8A5C` | `#8A2607` / `#FFA883` |  | Accent fill behind small text (the Best tag, stop numbers): accent/onAccent on it is 6.0:1 light, 8.3:1 dark. |
| `accent/onAccent` | `#FFFFFF` | `#150C0A` |  |  | Text or icon on accent/emphasis (any size) or on accent/primary (icons and large text only: 4.40:1 light). |
| `accent/primaryHC` | `#A82E08` | `#FFA883` |  |  | Increase Contrast value of accent/primary: 6.52:1 on paper light, 10.27:1 dark; white on it 6.86:1 light. |
| `accent/textHC` | `#A82E08` | `#FFA883` |  |  | Increase Contrast value of accent/text. |
| `accent/emphasisHC` | `#8A2607` | `#FFA883` |  |  | Increase Contrast value of accent/emphasis: stop plates, saved pins, prominent buttons. White on it 8.89:1 light; ink on it 10.27:1 dark. |
| `selection/fill` | `#FBE6DB` | `#36221B` |  |  | Selected row, day or window in the app's own views, with an accent/primary stroke. Text on it keeps text/* colours: text/primary 15.47:1 and text/secondary 5.44:1 light, 13.81:1 and 6.62:1 dark; accent/text 4.98:1 light. |
| `focus/ring` | `#D9431A` | `#FF8A5C` |  |  | Keyboard focus ring on custom controls (3:1 or better against the window). Standard controls keep the system ring. |
| `route/active` | `#D9431A` | `#FF8A5C` | `#A82E08` / `#FFA883` |  | The route line, trip connectors and the switchback device for the leg being looked at. Not a rating. |
| `route/inactive` | `#9C7B70` | `#8F6E62` |  |  | Route lines and connectors for legs that are not selected. Warm grey-coral, 3:1 or better on paper. |
| `control/edge` | `#9C7B70` | `#8F6E62` |  |  | The boundary of a control where its fill alone does not mark it: a text field's box. The values of route/inactive, so no new colour: 3.64:1 on background/window and 3.26:1 on background/module light, 4.20:1 and 3.66:1 dark, against 3:1 for a control boundary. |
| `route/activeHC` | `#A82E08` | `#FFA883` |  |  | Increase Contrast value of route/active: the active day's route, 6.86:1 against map/casing light, 10.27:1 dark. |
| `brand/dot` | `#D9431A` | `#FF8A5C` |  |  | The logo's dot (First Light coral). Graphic only, never text. |
| `map/pin` | `#D9431A` | `#FF8A5C` |  |  | Selected spot pin and trip stop pins for the day being looked at. |
| `map/pinInactive` | `#857369` | `#8F7D73` | `#5E4E45` / `#B9A99E` |  | Trip stop pins outside the day being looked at, and unselected stand-in pins. |
| `map/userLocation` | `#007AFF` | `#0A84FF` |  | `systemBlueColor` | The simulated user-location dot (-IterLocation), drawn like the system's blue dot. Real locations use MapKit's own indicator. |
| `map/sun` | `#D9431A` | `#FF8A5C` |  |  | The sun marker on the sky arc and the timeline. The light moment; never a fill behind text. |
| `map/moon` | `#5B6B8C` | `#C8D2EA` | `#3B4763` / `#E3E9F7` |  | The moon marker on the sky arc and the timeline. |
| `map/casing` | `#FFFFFF` | `#150C0A` |  |  | Halo under pins, routes and light lines on the map; the casing of the light bar's outlines and now tick (DESIGN 5.1). |
| `map/plate` | `#FFFDF9` | `#1F1512` |  |  | Fill of map clusters, labels and the imagery plate (DESIGN 5.1). Ink on it is 18.33:1 light, 16.48:1 dark. |
| `map/moonHC` | `#3B4763` | `#E3E9F7` |  |  | Increase Contrast value of map/moon: moon lines, 9.26:1 against map/casing light, 15.86:1 dark. |
| `map/pinInactiveHC` | `#5E4E45` | `#B9A99E` |  |  | Increase Contrast value of map/pinInactive: other-day stop plates. White on it 7.92:1 light; ink on it 8.48:1 dark. |
| `status/warning` | `#7A3EB8` | `#C79BFF` | `#5B2A94` / `#DDBFFF` |  | Something needs attention (a tight schedule, stale forecast). Violet, always with a warning icon. Never amber, coral or green. |
| `status/danger` | `#A3115C` | `#FF77AE` | `#7F0B46` / `#FFA3C8` |  | A destructive action or a failure. Raspberry, always with an icon and words. Kept 40+ deg (OKLCH) from the coral accent so it never reads as the brand. |
| `status/noForecast` | `#6E6E73` | `#9A9AA0` |  |  | No forecast: the hollow ring and dashed arc. Neutral by design; it is never a score colour. |
| `status/warningHC` | `#5B2A94` | `#DDBFFF` |  |  | Increase Contrast value of status/warning: 9.05:1 on paper light, 11.91:1 dark. |
| `status/dangerHC` | `#7F0B46` | `#FFA3C8` |  |  | Increase Contrast value of status/danger: 9.78:1 on paper light, 10.40:1 dark. |
| `sky/night` | `#0B1530` | `#070D1F` |  |  | Timeline band: night. |
| `sky/blueHour` | `#3A4FA0` | `#34468F` |  |  | Timeline band: blue hour and twilight. |
| `sky/golden` | `#F0B35A` | `#C98A2E` |  |  | Timeline band: golden hour. Sky only; the Light Index uses light/ramp. |
| `sky/day` | `#CFE3F2` | `#5E87A8` |  |  | Timeline band: daylight. |
| `cloud/low` | `#8A94A3` | `#9AA3B2` |  |  | Low cloud layer fill in the cloud-by-altitude chart. |
| `cloud/mid` | `#B4BCC8` | `#6F7888` |  |  | Mid cloud layer fill. |
| `cloud/high` | `#DCE1E8` | `#4A5160` |  |  | High cloud layer fill. |
| `light/ramp/0` | `#FFFFFF` | `#1E1410` |  |  | Light Index fill at score 0: no light. White in light mode (always with a hairline); the dark surface in dark mode. The fill is a continuous ramp by score: linear RGB between the stops 0, 25, 50, 75 and 100 (IterColor.ramp(score:)). |
| `light/ramp/25` | `#FFEED9` | `#4A2E22` |  |  | Light Index fill at score 25: a pale cream-peach in light mode, a deep ember in dark mode. |
| `light/ramp/50` | `#FFCFA1` | `#8A4A32` |  |  | Light Index fill at score 50: peach in light mode, burnt orange in dark mode. |
| `light/ramp/75` | `#E98A5A` | `#C4663F` |  |  | Light Index fill at score 75: bright orange. |
| `light/ramp/100` | `#C9502A` | `#E68A62` |  |  | Light Index fill at score 100: the ramp's own deepest orange (not accent/primary). More vibrant is better light; white or the dark brown is no light. |
| `light/rampText/ink` | `#1E0F0A` | `#1E0F0A` |  |  | Score, symbol and time on a score chip when the fill's relative luminance is 0.21 or more: First Light ink #1E0F0A in both appearances (DESIGN 4.1). The rule picks the colour from the fill, not from the appearance; 4.5:1 or better at every score (5.5). |
| `light/rampText/inverse` | `#FFFFFF` | `#FFFFFF` |  |  | Score, symbol and time on a score chip when the fill's relative luminance is under 0.179: white, in both appearances (DESIGN 4.1). |
| `light/rampText/onBright` | `#000000` | `#000000` |  |  | Score, symbol and time on a score chip when the fill's relative luminance is 0.179 to 0.21, where neither ink nor white reaches 4.5:1: black, in both appearances (DESIGN 4.1). |
| `light/blueHour` | `#3A4FA0` | `#8FA4E8` |  |  | Blue-hour window symbol when it stands alone, outside a chip (3:1 graphic on background/window). Inside the event unit the symbol is white. |
| `text/primary` | `#1E0F0A` | `#FFF4E8` |  |  | Primary text: First Light ink (espresso / warm cream). |
| `text/secondary` | `#6B5A51` | `#BBA99D` | `#4A3B33` / `#D9C9BD` |  | Secondary text, 4.5:1 or better on paper, cards and the system window. |
| `text/tertiary` | `#A6958B` | `#7A685E` |  |  | Decoration and placeholders only; never information. |
| `text/quaternary` | `#CDBDB2` | `#4F423B` |  |  | Disabled text. |
| `text/secondaryHC` | `#4A3B33` | `#D9C9BD` |  |  | Increase Contrast value of text/secondary: 10.15:1 on paper light, 11.98:1 dark. |
| `separator/default` | `#E6D6C8` | `#3A2C26` |  |  | Hairlines and dividers, warm. |
| `background/window` | `#FFF8F0` | `#150C0A` |  |  | First Light paper: the ground of the app's own content (spot page, trip builder, trips home, list panels). |
| `background/control` | `#FFFDF9` | `#1F1512` |  |  | Cards and lifted surfaces on paper. |
| `background/content` | `#FFFDF9` | `#1F1512` |  |  | Lists, text areas and pin labels on paper. |
| `background/module` | `#F5EBE0` | `#261B17` |  |  | Module card fill on paper (the Weather-style module: When to go, Light windows). text/primary and text/secondary are 4.5:1 or better on it. |
| `background/systemWindow` | `#ECECEC` | `#1E1E1E` |  | `windowBackgroundColor` | The system window colour, for snapshot stand-ins of system-drawn surfaces (sidebar, settings). Not for the app's own content. |
| `debug/grid` | `#FF2D55` | `#FF6482` |  |  | Debug ▸ Show Layout Grid: the 8 pt grid lines, drawn at debug/gridOpacity. Never shipped in a screen. |
| `debug/lane` | `#00A3BF` | `#4FD8EB` |  |  | Debug ▸ Show Layout Grid: lane bands and their edges, drawn at debug/laneOpacity. |

### Dimensions (points)

| Token | Value | Single job |
|---|---|---|
| `debug/gridOpacity` | 0.12 | Opacity of the layout-grid lines (a ratio, not points). Debug only. |
| `debug/laneOpacity` | 0.18 | Opacity of the layout-grid lane bands (a ratio, not points). Debug only. |
| `space/xxs` | 2 | Half step: icon to label inside a badge. |
| `space/xs` | 4 | Tight gap: inline items. |
| `space/sm` | 8 | Default gap between related items. |
| `space/md` | 12 | Padding inside cards and rows. |
| `space/lg` | 16 | Gap between groups; content margin. |
| `space/sheet` | 20 | Standard macOS sheet margin. |
| `space/xl` | 24 | Gap between sections. |
| `space/xxl` | 32 | Page-level margin and large separations. |
| `grid/unit` | 8 | The layout grid unit. Every gap, inset and row height is a multiple of it. |
| `grid/inset` | 16 | Inset of every module card and list: first lane starts, last lane ends this far from the edge. |
| `grid/lane/gap` | 8 | Gap between lanes in a row. |
| `grid/lane/disclosure` | 16 | Width of the disclosure (chevron) lane. |
| `grid/row/single` | 28 | Mac only: a one-line sidebar row (the system list's 28). iOS rows use grid/row/touch. |
| `grid/row/double` | 40 | Mac only: a two-line sidebar row (40, the Mac PlaceRow). iOS rows use grid/row/touch. |
| `grid/row/touch` | 44 | iOS rows: the minimum row height and touch target. |
| `event/pinShadowRadius` | 4 | Map pin label shadow radius (the pin only; the score chip itself is content and has no shadow). |
| `event/pinShadowRadiusSelected` | 12 | Shadow radius under the selected map pin label. |
| `event/pinScaleSelected` | 1.15 | Scale factor (a ratio, not points) of the selected map pin label, anchored at its pointer. |
| `event/hairlineBelowScore` | 45 | Scores below this get a separator hairline around the score chip, because their fill (white to pale peach) is too close to the ground to read as a shape (a score, not points). |
| `radius/badge` | 6 | Corner radius of Light Index badges and chips. |
| `radius/control` | 8 | Corner radius of custom controls. |
| `radius/card` | 12 | Corner radius of cards and thumbnails. |
| `radius/module/ios` | 16 | A module's corner on iOS: a fixed content shape inside a system panel (DESIGN 5.3). |
| `radius/module/mac` | 12 | A module's corner on the Mac. |
| `size/badge/heightCompact` | 18 | Light Index badge height in dense lists. |
| `size/badge/height` | 22 | Light Index badge height, default. |
| `size/badge/heightLarge` | 28 | Light Index badge height in headers. |
| `size/badge/minWidth` | 28 | Smallest badge width so two-digit scores line up. |
| `size/mapPin` | 28 | Map pin diameter. |
| `size/mapPinSelected` | 36 | Selected map pin diameter. |
| `size/icon/small` | 14 | Small symbol size. |
| `size/icon/medium` | 16 | Default symbol size. |
| `size/icon/large` | 20 | Large symbol size. |
| `size/confidenceMark` | 14 | Confidence mark diameter. |
| `size/imageStripHeight` | 200 | Height of the place image strip (Look Around or satellite) at the top of Explore's light panel and the offline image request. |
| `size/lightRing/small` | 32 | Score ring in rows. |
| `size/lightRing/medium` | 44 | Score ring on cards. |
| `size/lightRing/large` | 64 | Score ring in headers. |
| `size/hitTargetMac` | 28 | Minimum pointer target on the Mac (the renamed size/hitTarget). |
| `size/hitTargetTouch` | 44 | Minimum touch target on iOS. |
| `size/pinPlate/width` | 64 | A result pin's plate: 64 x 28, the compact chip's size, so a score of 100 fits (DESIGN 5.3). |
| `size/pinPlate/height` | 28 | A result pin's plate height. |
| `size/pinPlateSelected/width24` | 106 | A selected result pin's plate with a 24-hour clock: 106 x 32. |
| `size/pinPlateSelected/width12` | 128 | A selected result pin's plate with a 12-hour clock: 128 x 32. |
| `size/pinPlateSelected/height` | 32 | A selected result pin's plate height. |
| `size/clusterPlate/width` | 58 | A cluster's plate: 58 x 28. |
| `size/clusterPlate/height` | 28 | A cluster's plate height. |
| `size/legDirection` | 20 | The leg-direction arrow's circle on a route. |
| `chart/timelineHeight` | 56 | Height of the sky-gradient light timeline. |
| `chart/timelineAxisHeight` | 18 | Height of the timeline's hour axis. |
| `chart/arcHeight` | 168 | Height of the sun and moon arc chart. |
| `chart/arcMarker` | 14 | Sun and moon marker diameter on the arc. |
| `chart/hourlyTintHeight` | 40 | Height of the hourly tint strip. |
| `chart/windowMinWidth` | 4 | Narrowest a light window may be drawn on the timeline. |
| `layout/sidebarMin` | 280 | Sidebar minimum width: equal to the ideal, so the sidebar never squeezes; it collapses instead. |
| `layout/sidebarIdeal` | 280 | Sidebar ideal width. |
| `layout/sidebarMax` | 320 | Sidebar maximum width. |
| `layout/listMin` | 300 | Content list minimum width. |
| `layout/listIdeal` | 360 | Content list ideal width. |
| `layout/listMax` | 520 | Content list maximum width. |
| `layout/listColumnMin` | 340 | Narrowest a list column beside a map may be (Explore, Saved, Scout, the trip plan): the spot name plus the fixed light column still fit. |
| `layout/detailMin` | 420 | Narrowest the map or detail pane beside a list may be, so a map stays usable and the place card fits. |
| `layout/inspectorMin` | 280 | Inspector minimum width. |
| `layout/inspectorIdeal` | 320 | Inspector ideal width. |
| `layout/inspectorMax` | 420 | Inspector maximum width. |
| `layout/imageRequestWidth` | 360 | The point width at which place images are requested and cached (the list column's ideal width); the strip draws them at the column's width. |
| `layout/windowMinWidth` | 761 | Main window minimum width, derived: layout/listColumnMin (340) + layout/detailMin (420) + a 1 pt divider, so with the sidebar collapsed no column clips. The sidebar collapses on its own below layout/sidebarIdeal plus this. |
| `layout/windowMinHeight` | 600 | Main window minimum height. |
| `stroke/hairline` | 0.5 | Hairline border on cards and badges. |
| `stroke/thin` | 1 | Thin stroke: chart axes, outlines. |
| `stroke/regular` | 1.5 | Regular stroke: icons, ring tracks. |
| `stroke/thick` | 2 | Thick stroke: arcs, markers, score rings. |
| `stroke/route` | 4 | Route line width, active leg. |
| `stroke/routeInactive` | 3 | Route line width, inactive leg. |
| `stroke/routeCasing` | 7 | Casing drawn under the route line so it reads over the map. |
| `stroke/dashLength` | 4 | Dash length of the no-forecast arc. |
| `stroke/dashGap` | 3 | Dash gap of the no-forecast arc. |
| `stroke/focusRingWidth` | 3 | Focus ring width. |
| `stroke/focusRingOffset` | 2 | Gap between a control and its focus ring. |
| `module/padding/ios` | 16 | Padding on all four sides of every module, iOS. Module heights are minimums. |
| `module/padding/mac` | 12 | Padding on all four sides of every module, Mac. |
| `timeline/spineGap/ios` | 20 | Timeline: from the end of the time lane to the spine's centre, iOS: the stop plate's radius (13) plus 7. The lane is the measured advance width of the widest time (78 pt with a 12-hour clock), and a time's ink ends about 1.5 pt inside it, so the plate clears the times' ink by 8.5 pt and the spine's centre is 114 pt from the panel's edge. The lane's width is measured, not a token. |
| `timeline/spineGap/mac` | 18 | Timeline: from the end of the time lane to the spine's centre, Mac: the plate's radius (10) plus 8. |
| `timeline/contentGap/ios` | 21 | Timeline: from the spine's centre to the content edge, iOS: the plate's radius (13) plus 8. One content edge for every row; it grows with the plate. |
| `timeline/contentGap/mac` | 17 | Timeline: from the spine's centre to the content edge, Mac: the plate's radius (10) plus 7. |
| `lightBar/height/ios` | 12 | The light bar's height, iOS. |
| `lightBar/height/mac` | 10 | The light bar's height, Mac. |
| `chip/compact/ios/height` | 28 | Score chip, compact, iOS: height at the default text size (scales with Dynamic Type up to accessibility1). |
| `chip/compact/ios/corner` | 9 | Score chip, compact, iOS: corner radius. |
| `chip/compact/ios/padding` | 5 | Score chip, compact, iOS: leading and trailing padding. |
| `chip/compact/ios/gap` | 4 | Score chip, compact, iOS: gap between the time column and the score. |
| `chip/compact/mac/height` | 24 | Score chip, compact, Mac: height at the default text size (scales with Dynamic Type up to accessibility1). |
| `chip/compact/mac/corner` | 8 | Score chip, compact, Mac: corner radius. |
| `chip/compact/mac/padding` | 5 | Score chip, compact, Mac: leading and trailing padding. |
| `chip/compact/mac/gap` | 4 | Score chip, compact, Mac: gap between the time column and the score. |
| `chip/regular/ios/height` | 40 | Score chip, regular, iOS: height at the default text size (scales with Dynamic Type up to accessibility1). |
| `chip/regular/ios/corner` | 12 | Score chip, regular, iOS: corner radius. |
| `chip/regular/ios/padding` | 10 | Score chip, regular, iOS: leading and trailing padding. |
| `chip/regular/ios/gap` | 6 | Score chip, regular, iOS: gap between the time column and the score. |
| `chip/regular/mac/height` | 34 | Score chip, regular, Mac: height at the default text size (scales with Dynamic Type up to accessibility1). |
| `chip/regular/mac/corner` | 10 | Score chip, regular, Mac: corner radius. |
| `chip/regular/mac/padding` | 8 | Score chip, regular, Mac: leading and trailing padding. |
| `chip/regular/mac/gap` | 4 | Score chip, regular, Mac: gap between the time column and the score. |
| `chip/large/ios/height` | 56 | Score chip, large, iOS: height at the default text size (scales with Dynamic Type up to accessibility1). |
| `chip/large/ios/corner` | 16 | Score chip, large, iOS: corner radius. |
| `chip/large/ios/padding` | 16 | Score chip, large, iOS: leading and trailing padding. |
| `chip/large/ios/gap` | 8 | Score chip, large, iOS: gap between the time column and the score. |
| `chip/large/mac/height` | 44 | Score chip, large, Mac: height at the default text size (scales with Dynamic Type up to accessibility1). |
| `chip/large/mac/corner` | 13 | Score chip, large, Mac: corner radius. |
| `chip/large/mac/padding` | 12 | Score chip, large, Mac: leading and trailing padding. |
| `chip/large/mac/gap` | 9 | Score chip, large, Mac: gap between the time column and the score. |

### Type

The iOS columns are the text styles of the iPhone; the Mac columns are what the Mac draws where it differs. iOS text scales with Dynamic Type, macOS does not. New York (serif) is used only by `type/name` and `type/nameSmall`.

| Token | iOS style | iOS weight | Mac style | Mac weight | Design | Monospaced digits | Single job |
|---|---|---|---|---|---|---|---|
| `chip/compact/score` | `subheadline` | bold | `subheadline` | bold | standard | true | Compact chip score: subheadline bold (15 iOS, 11 Mac). |
| `chip/compact/symbol` | `footnote` | semibold | `callout` | semibold | standard | false | Compact chip window symbol: 13 iOS, 12 Mac. |
| `chip/regular/time` | `caption2` | semibold | `caption` | semibold | standard | true | Regular chip time, and its symbol: caption2 semibold (11 iOS), caption on the Mac (10). |
| `chip/regular/score` | `title3` | bold | `title3` | bold | standard | true | Regular chip score: title3 bold (20 iOS, 15 Mac). |
| `chip/large/time` | `footnote` | semibold | `subheadline` | semibold | standard | true | Large chip time, and its symbol: footnote semibold (13 iOS), 11 on the Mac (subheadline). |
| `chip/large/score` | `largeTitle` | bold | `largeTitle` | bold | standard | true | Large chip score: largeTitle bold (34 iOS, 26 Mac). |
| `type/headline` | `headline` | semibold | `headline` | semibold | standard | false | Row titles, section titles. |
| `type/body` | `body` | regular | `body` | regular | standard | false | Body text. Timeline times are body semibold with tabular digits. |
| `type/subheadline` | `subheadline` | regular | `subheadline` | regular | standard | false | Second lines. |
| `type/footnote` | `footnote` | regular | `footnote` | regular | standard | false | Facts, sources, statuses. Semibold for module titles. |
| `type/caption` | `caption` | regular | `caption` | regular | standard | false | Action tile labels; regular or semibold. |
| `type/display` | `largeTitle` | bold | `largeTitle` | bold | standard | true | The one display number of a module (34 iOS, 26 Mac). |
| `type/name` | `title` | bold | `title2` | semibold | serif | false | Place and trip names on their own card: title bold on iOS (28), title2 semibold on the Mac (17), New York. |
| `type/nameSmall` | `title2` | semibold | `title2` | semibold | serif | false | The Next Trip card's name (22 iOS, 17 Mac), New York. |
| `type/timeLarge` | `title2` | semibold | `title2` | semibold | standard | true | A clock time beside a display number (22 iOS, 17 Mac). |
| `type/caption2` | `caption2` | regular | `caption2` | regular | standard | false | Day word under a chip, hour labels; regular or semibold (11 iOS, 10 Mac). |

Spacing is on an 8-pt scale (`space/sm` 8, `space/lg` 16, `space/xl` 24, `space/xxl` 32; the `grid/*` tokens name the lane, inset and row-height steps). 4 (`space/xs`) is only for hairline-tight pairs, such as a symbol and its number inside the event unit. `space/md` (12) and `space/xxs` (2) are kept for old code and are not used in new layout. The score chip's metrics are `chip/<compact|regular|large>/<ios|mac>/*` (height, corner, padding, gap) and `chip/*/time|score|symbol` (type); a chip's width is not a token, it is measured: padding, the leading column (the widest time the clock format can show, or the symbol), the gap, and the score column, which is the width of "100" in the size's score type with tabular digits (`ScoreChipMetrics`). Every chip is that wide for every score, and scores are right-aligned in the column. Platform pairs are `<name>/ios` and `<name>/mac`. `event/pinScaleSelected` and `debug/*Opacity` are ratios stored as dimension tokens. Type uses system fonts only: SF Pro, with New York (`.serif` design) for the spot and trip title voice, and monospaced digits for every number, time and score. Each type token names a `Font.TextStyle`, weight and design, so system sizing and Dynamic Type still apply; the px size in `tokens.json` is the iPhone default for that style, and the `mac` extension carries the Mac style and size, for reference in design tools. No fixed sizes anywhere.

## Where First Light stops

- The sidebar, toolbar, Settings window, sheets (New Trip, Change Dates, Spot editor) and standard controls keep the system's materials and colours and take coral only through the app accent, because Liquid Glass and vibrancy need the system backdrop to stay legible and native.
- First Light paper and ink cover what the app draws itself (content backgrounds, lists, cards, the spot page, the trip builder, badges, pins and routes); in a selected row of a system list the text falls back to the system's colours so it stays readable on the accent fill.

## Using them in code

```swift
ScoreChip(kind: .goldenMorning, time: start, zone: zone, score: 82, size: .regular)   // fill, text colour and width come from the tokens
Label("Tight · 4 min spare", systemImage: "exclamationmark.triangle").foregroundStyle(IterTone.warning)   // resolves Increase Contrast
Text("Mesa Arch").font(IterFont.name)   // a text style; New York only for names
```

No view may contain a literal point value or colour; add a token instead.

## Round trip with a design tool

1. `Design/tokens.json` is the source. Import it into the design tool (Figma reads DTCG as variables; dark values and system aliases are under `$extensions["com.dwjames.iter"]`, so map `dark` to a Dark mode). Colours use `{ colorSpace, components, hex }`; dimensions are `{ value, unit: "px" }`; type styles are composite tokens, with the SwiftUI text style, design and monospaced-digits flag in the extension.
2. Edit values in the tool (or in the file), export them back to the same JSON shape, and replace `Design/tokens.json`. `scripts/tokens.sh format` normalises its layout.
3. `scripts/tokens.sh` regenerates `TokenValues.swift` from the JSON; `scripts/tokens.sh check` exits 1 with a diff summary if it is stale.
4. Run `swift test --filter IterUITests` (contrast, ramp and drift tests catch an edit that breaks 4.5:1 or monotonic order) and commit the JSON and the generated file together.

The tests check that the committed `tokens.json` is in canonical layout and that `TokenValues.swift` is exactly what the generator writes, so they cannot drift apart. `iter-tokens` takes its paths as arguments: `generate|check --json <file> --swift <file>`, `format --json <file>`, `assets --json <file> --out <dir>`. Set `ITER_SCRATCH` to build in another scratch path.

## NightModeReady

Milestone 2 adds a Night mode (red and dim, with greens remapped). The registry is shaped for it: a colour token is a name plus a set of appearance values (today `light` and `dark`), and the API resolves a name through one function (`IterColor.color(for:)`). Adding a night column means adding a field to `ColorToken`, a `night` entry under the DTCG extension, an extra appearance in the colour sets and a branch in that one resolver. No token names or call sites change. The system-aliased tokens, `background/systemWindow` and `map/userLocation`, would need a night override too, since system colours do not know Night mode.

## App icon

Convention for macOS 26 (Apple HIG, "App icons"): icons are square and the system applies the rounded-rectangle mask, so artwork should be unmasked, square layers on a 1024 by 1024 canvas, with the primary content centred and no baked-in shadows, highlights or rounded corners. The older macOS convention (an 824-pt rounded rectangle with a margin and a drop shadow inside the 1024 canvas) is what the new system would double-mask, so we do not use it.

Decision: `Brand/logo/app-icon.svg` is the source, already in First Light colours, with a rounded ground (`rx=230`). `scripts/make-icon.sh` removes the rounding, so the ground is a full-bleed square, and renders that to all ten macOS sizes (16, 32, 128, 256, 512 at 1x and 2x) at exact pixel sizes with AppKit (no windows opened). The mark is vertical and centred, well inside the corners, so masking does not touch it. The icon is First Light: ground `#1E0F0A`, mark `#FFF4E8`, dot `#FF8A5C`, written in `app-icon.svg` itself; the script does not recolour it. `Brand/logo/_retired/` holds the retired gold files and an unused First Light icon with different mark geometry (see its README); no script reads them.

Limitation, to revisit: there are no dark or tinted variants in the PNG `AppIcon.appiconset`, and a PNG-only set does not get the layered Liquid Glass treatment of macOS 26. For that, make an Icon Composer `.icon` file (ground as the background layer, the `i` as a foreground layer, the dot as a second layer) in a later milestone; the full-bleed square is already the right input for it.

## In-app logo

`Logo`, `Symbol` (full colour) and `LogoMono`, `SymbolMono` (template) image sets are vector assets. An asset catalog does not resolve `currentColor`, so the full-colour brand SVGs have the colours written out: First Light ink (`#1E0F0A` light, `#FFF4E8` dark) with the coral dot (`#D9431A` light, `#FF8A5C` dark). `Brand/logo/lockup.svg` and `symbol.svg` are the light files, `lockup-dark.svg` and `symbol-dark.svg` the dark-appearance variants, and `scripts/make-icon.sh` copies them into the image sets unchanged. `favicon-16.svg` is the same geometry with the `#D9431A` dot and `currentColor` ink. The mono files are `currentColor` only; the script writes them out as black templates that take the view's foreground style. Regenerate with `scripts/make-icon.sh`.
