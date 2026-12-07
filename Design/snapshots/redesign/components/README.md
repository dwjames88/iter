# Component references of the redesign

One PNG per component, variant and platform: `<component>-<variant>[-ios].png`. Written by `Packages/Iter/Tests/IterUITests`
(`ComponentSnapshot`, `SnapshotVariant`); never by hand.

| Variant | What it draws |
|---|---|
| `light-12h` | light appearance, 12-hour clock (`en_US`) |
| `dark-12h` | dark appearance |
| `contrast-12h` | Increase Contrast (`iterContrastOverride`), light |
| `ax3-12h` | the AX3 text size (`accessibility3`), iOS only: the Mac does not scale text |
| `light-24h` | 24-hour clock (`en_GB`) |

Files without `-ios` are macOS renders at the Mac's metrics; files with `-ios` are iPhone 17 Pro (iOS 26.5) renders at the iOS
metrics. The sample is `docs/redesign/wireframes/SAMPLE-DATA.md`.

```
(cd Packages/Iter && swift test --filter IterUITests)                                   # compare (a missing reference fails)
(cd Packages/Iter && ITER_SNAPSHOT_RECORD_COMPONENTS=1 swift test --filter IterUITests) # record these only (macOS)
ITER_SNAPSHOT_RECORD_COMPONENTS=1 scripts/test-ios-package.sh IterUITests              # record the -ios ones (headless simulator)
```
`ITER_SNAPSHOT_RECORD=1` records every snapshot test of the target, the old ones under `Design/snapshots/rebuild` too; do not use it here.
