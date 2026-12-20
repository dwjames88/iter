# Panel screen references

The six key screens of the panel (K1 Home, K2 Suggestions, K3 Results, K4 Place card, K5 Trip, K6 Go) at the fixed sample clock
(Mon 7 Dec 2026, 6:20 PM in Moab), drawn offscreen by `Tests/IterScreensTests/Panel/PanelReferenceTests.swift`. No glass, no map: the canvas
holds the panel's content only. File names: `<screen>-<size>[-<detent>]-<light|dark>-<12h|24h>[-ax3][-ios].png`.

- `-ios` files: drawn at phone widths 402 and 375 (inspector 400) on the iOS 27.2 Simulator ("Iter Rebuild"), Xcode 27.3 SDK.
- files without it: the Mac sidebar column (300), the inspector (440), the floating card (360) and the docked card (280), on macOS 27.3.
- Record only with `ITER_SNAPSHOT_RECORD=1`; without it the test compares and a missing reference is a failure.

**Mac:** `cd Packages/Iter && swift test -j 2 --filter 'IterScreensTests\.PanelReferenceTests'` (an exact filter: `PanelSnapshotTests` also matched the old
`BuilderPanelSnapshotTests`, which rewrites tracked references when recording).

**iOS:** the repository's `scripts/test-ios-package.sh IterScreensTests` runs the whole target, and the old screen tests would record references into
`Design/snapshots/rebuild/` (they have no `-ios` ones). The Panel tests run alone from a throwaway package that links `Packages/Iter` by path and
holds symlinks to `Panel/*.swift` and `Support/{Snapshot,ImageDiff,Pixels}.swift` as one test target, `PanelRenderTests`:

```
// Package.swift: platforms macOS/iOS 26.0; dependency .package(path: "<repo>/Packages/Iter"); one .testTarget "PanelRenderTests" depending on the
// products IterScreens, IterFeatures, IterGoActivity, IterModel, IterUI, IterConditions.
xcodebuild build-for-testing -scheme PanelRender-Package -destination "platform=iOS Simulator,id=<Iter Rebuild 27.2>" -derivedDataPath dd -jobs 2
# then, as scripts/test-ios-package.sh does: simctl spawn <udid> .../Agents/xctest dd/Build/Products/Debug-iphonesimulator/PanelRenderTests.xctest
# with SIMCTL_CHILD_ITER_PANEL_REPO=<repo> (where the references go) and SIMCTL_CHILD_ITER_SNAPSHOT_RECORD=1 to record.
```
