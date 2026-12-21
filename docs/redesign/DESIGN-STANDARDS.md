# Iter redesign: design standards

Written 6 December 2026 for the rebuild of Iter (Mac, iPhone, iPad). These are the rules a design or a build is held to. They come from Apple's current guidance, the SDK on the build Mac, and a teardown of Flighty. They do not replace `Design/GLASS-RULES.md`, `TOKENS.md`, `COMPONENTS.md` or `HIERARCHY.md`. Section 5 says where those files agree with Apple and where they do not.

The owner's brief, kept in view throughout: the functionality of the Mac and iOS Maps apps, design inspiration from Flighty, accurate, fast, full of detail, and built to Liquid Glass as Apple's Human Interface Guidelines (HIG) describe it. Since 21 December 2026 Iter is "a roadtrip planner througha and through, while allowing for location saving for photographers" (the owner's words): two modes, Plan and Go, with Search and Light as capabilities used in both (DESIGN.md 0.1). The earlier four stages (Find, Conditions, Build, Go) are no longer the structure.

## How to read this

- **MUST** means a screen that breaks the rule fails review. **SHOULD** means break it only with a written reason in the screen spec.
- Each rule gives its **Apple source** (a URL), the **API** that implements it, and **Check**: how a reviewer confirms it on a rendered screen.
- **[26.0]** means the API exists at Iter's deployment target. **[27+]** means "27+, above Iter's deployment target, usable behind an availability check" (`if #available(iOS 27, macOS 27, *)`) with a 26 fallback. Every MUST rule can be met on 26.0.
- **UNVERIFIED** marks anything not confirmed from an Apple page, the SDK, or (for Flighty) a cited source. Section 7 lists them all.
- Declarations quoted in Appendix A come from the SDKs below. Apple pages were read on 6 December 2026 through the HIG's own JSON (`developer.apple.com/tutorials/data/design/human-interface-guidelines/<page>.json`). Each page's change log was read, so the dates below are Apple's.

### Baseline

| | |
|---|---|
| Build Mac | macOS 27.2.1 (26B131) |
| Xcode | Xcode.app 27.2: `iPhoneOS27.2.sdk`, `MacOSX27.2.sdk` (ground truth for declarations). Xcode-beta 27.0 is also installed |
| 26 check | `MacOSX26.5.sdk` (Command Line Tools), used to confirm an API exists in a 26 SDK |
| Iter's floor | `MACOSX_DEPLOYMENT_TARGET 26.0`, `IPHONEOS_DEPLOYMENT_TARGET 26.0` (`project.yml`, `project-ios.yml`) |
| Current systems | iOS, iPadOS and macOS 27.x. The brief said 26. The lead corrected it on 6 Dec 2026 |

---

## 0. What changed: 26.0, the 26.x point releases, 27

| When | Change | Source |
|---|---|---|
| 26.0 (Jun 2025) | Liquid Glass introduced. HIG pages for materials, toolbars, tab bars, sidebars, search, layout and motion gained Liquid Glass guidance | Change logs on each HIG page, e.g. [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) |
| 26.1 | `GlassButtonStyle.init(_ glass: Glass)` (pick the glass for a glass button). `tabViewBottomAccessory(isEnabled:content:)` (show or hide the accessory). Toolbar `visibilityPriority` reaches macOS 26.1 (declared in the 27.2 SDK but absent from the 26.5 SDK, so it needs Xcode 27 to compile) | SDK, Appendix A |
| 26.1 | A user setting for the look of Liquid Glass. Apple's HIG says people can "choose a preferred look for Liquid Glass" in Settings. That it shipped as Clear/Tinted in 26.1 comes from press: [MacRumors](https://www.macrumors.com/2025/10/20/ios-26-1-transparency-option-liquid-glass/) (secondary source) | [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) |
| Dec 2025 HIG | Liquid Glass guidance updated for Toolbars, Color, Buttons and Tab bars. Live Activities and Widgets rewritten (Live Activities now also show in the Mac menu bar and CarPlay) | Change logs: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Color](https://developer.apple.com/design/human-interface-guidelines/color), [Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities) |
| Mar 2026 HIG | Sheets: button placement (Cancel leading, Done trailing; Done always paired with Cancel or Back) | [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets) |
| 26.4 | **Reduce Bright Effects** (`accessibilityReduceHighlightingEffects`) and `accessibilityPrefersCrossFadeTransitions`. `ToolbarContent.hidden(_:)` on iOS 26.4 (hide the item, not its content) | SDK; [doc](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducehighlightingeffects) |
| 27.0 (Jun 2026) | A Liquid Glass slider in Settings from "ultraclear" to "fully tinted". Apple also says "more uniform refraction and improved contrast" | [apple.com/os/ios](https://www.apple.com/os/ios/) |
| 27.0 | `UIDesignRequiresCompatibility` is ignored when building for 27. The old look can no longer be kept | [Apple doc](https://developer.apple.com/documentation/bundleresources/information-property-list/uidesignrequirescompatibility) |
| 27.0 | SwiftUI: `toolbarMinimizationBehavior`, `TabRole.prominent`, `ToolbarOverflowMenu`, `visibilityPriority` (iOS), `topBarPinnedTrailing`, `crossFade` navigation transition, `presentationPlacement` (a sheet on the leading or trailing edge), `defaultTabBarPlacement`, `GeometryProxy.concentricCornerRadii`. AppKit: `NSGlassEffectView.effectIsInteractive`, `NSViewCornerConfiguration` | [SwiftUI updates](https://developer.apple.com/documentation/updates/swiftui), [AppKit updates](https://developer.apple.com/documentation/updates/appkit), SDK |
| Jun 2026 HIG | Tab bars (terminology, art). Sidebars (icon colours follow the accent; the adaptable style clarified). Search fields (search as a tab: a "standard tab" or a "button appearance"). Menus (item icons). Scroll views: **prefer the automatic scroll edge effect style** (2025 guidance said soft on iOS, hard on macOS) | Change logs on each page |
| 27.1, 27.2 | `ToolbarVerticalCompressionBehavior` (27.1, for iPhone Duo bars on the vertical axis). `toolbarTitleAlignment` (27.2) | SDK |
| Sep–Oct 2026 HIG | Layout "updated to reflect current best practices" (9 Sep 2026). Designing for macOS: **touch input on Mac** ("larger tap targets and controls that expand on touch… keeping control size and density the same"), 28 Oct 2026. Live Activities: limited-width layouts (fit compact and minimal inside a 28 pt circle) | [Layout](https://developer.apple.com/design/human-interface-guidelines/layout), [Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos), [Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities) |
| 27.0.1–27.2.1 | No Liquid Glass changes found in Apple's sources for these point releases. **UNVERIFIED** (one design blog says the same, not Apple) | — |

Note: the WWDC25 code sample `.rect(corner: .containerConcentric)` ([session 323](https://developer.apple.com/videos/play/wwdc2025/323/)) is **not** in the shipping SDK. `containerConcentric` appears nowhere in the 26.5 or 27.2 interfaces. The shipping spelling is `.rect(corners: .concentric)` or `ConcentricRectangle()`.

### What raising the floor to 27 would buy for the design (for the owner and designer to decide; not decided here)

1. **An iPad floating panel without custom layout.** `presentationPlacement(.leading)` puts a system sheet on the leading edge over the map, the Maps-style panel (iOS only).
2. **Navigation bars that get out of the way.** `toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)` on long Conditions and Build pages.
3. **A distinct Go tab.** `TabRole.prominent` gives one tab a separate trailing position and prominent treatment.
4. **Toolbars that degrade gracefully.** `visibilityPriority`, `ToolbarOverflowMenu` and `topBarPinnedTrailing` keep Share and Add to Trip visible as the bar narrows, without a hand-built More menu on iPhone.
5. **Exact concentric radii in custom drawing.** `GeometryProxy.concentricCornerRadii` for the score chip and stop cards nested in system containers. On the Mac, `NSViewCornerConfiguration` for AppKit views.
6. **Interactive AppKit glass.** `NSGlassEffectView.effectIsInteractive` for the Mac map control stack, if it stays in AppKit.
7. **A calmer sheet entrance.** The `crossFade` navigation transition (iOS), which also suits Reduce Motion.
8. **iPad opening as a sidebar.** `defaultTabBarPlacement(.sidebar)` so iPad opens with the sidebar instead of the tab bar.
9. **One less code path.** No 26 fallback branches. 26 users would lose the app; the share of 26 users is **UNVERIFIED**.

What it does **not** buy: the 27 slider, readability and refraction changes come from the system for every app on a 27 device, whatever Iter's floor is.

---

## 1. Liquid Glass rules

### 1.1 Which layer glass belongs to

**G1 MUST. Glass lives only in the functional layer that floats above content: toolbars, the tab bar, sidebars, sheets, popovers, menus, the map control stack and floating buttons.** Rows, cards, the place card body, score chips, the day timeline, pins, routes and text stay in the content layer. The one exception is a system control whose knob turns to glass while it is being touched (slider, toggle).
- Apple: [HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials) (do not use Liquid Glass in the content layer); [Meet Liquid Glass, WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (keep table views and content out of glass); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).
- API: system containers (`NavigationStack`, `NavigationSplitView`, `TabView`, `.toolbar`, `.sheet`, `.inspector`) [26.0]. Custom: `glassEffect(_:in:)` [26.0], `NSGlassEffectView` [26.0].
- Check: point at every surface with a glass rim, lensing or specular highlight and ask whether it is a control or navigation element floating over content. A glass card, row, chip or text block fails. In a scrolled list, nothing inside the scrolling area may show lensing.

**G2 MUST. Use system components first. Custom glass only on the few most important custom controls.** For Iter that means the map control stack, the Search Here button and the iPhone photo overlays. Apple asks for custom glass to be used sparingly. Iter's own budget (not Apple's number): at most two custom glass clusters on a screen.
- Apple: [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) ("use Liquid Glass effects sparingly"); [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views).
- API: `.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)` [26.0], `GlassButtonStyle(_:)` [26.1], AppKit `NSButton.BezelStyle.glass` [26.0].
- Check: count the custom glass clusters on the screen (anything not drawn by a system bar, sheet, sidebar or menu). More than two fails Iter's budget.

**G3 MUST. Do not put custom backgrounds, colours or blur views behind system bars, split views, sheets or popovers.** They cover the system glass and its scroll edge effect. Remove `presentationBackground`, tinted `toolbarBackground`, and `NSVisualEffectView` inside popovers. `toolbarBackgroundVisibility(.hidden, …)` is allowed only where Apple's default would show a background on content that must run under the bar.
- Apple: [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (reduce custom backgrounds; audit sheet and popover backgrounds); [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars); [WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/) (remove `presentationBackground`).
- API: (remove) `presentationBackground`; `toolbarBackgroundVisibility(_:for:)` [iOS 18 / macOS 15].
- Check: scroll content under each bar. The content must blur and fade under the bar. A flat colour strip or a hard opaque band that Apple's default would not draw fails.

**G4 MUST. Use public glass APIs only.** Private selectors, KVC on `_`-prefixed keys and private "variants" of `NSGlassEffectView` are out. They are not Apple's documented behaviour, can change in any release, and App Review requires public APIs. Iter today sets a private `_variant = 17` on `NSGlassEffectView` (`Packages/Iter/Sources/IterScreens/Find/FindCardLayout.swift`), so this rule needs an owner decision (section 5).
- Apple: [NSGlassEffectView](https://developer.apple.com/documentation/appkit/nsglasseffectview) (public: `contentView`, `cornerRadius`, `tintColor`, `style` = `.regular` or `.clear`); [App Review Guidelines 2.5.1](https://developer.apple.com/app-store/review/guidelines/#software-requirements).
- Check: code review. `grep -rn "_variant\|NSSelectorFromString\|setValue(.*forKey: \"_" Packages Mac iOS` returns nothing.

### 1.2 Glass on glass

**G5 MUST. No custom glass on top of glass.** No glass capsule inside a glass sidebar, sheet, card or panel, and no glass buttons on a panel that is already glass. Things that sit on glass use fills, transparency and vibrancy (`.foregroundStyle(.secondary)`, `.fill.tertiary`). System bar items inside a system sheet or popover are the system's composition and are allowed.
- Apple: [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) ("always avoid glass on glass"; use fills, transparency and vibrancy for elements on top); [WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/) (glass cannot sample other glass); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (avoid layering glass elements on each other).
- API: `GlassEffectContainer` [26.0]; vibrant `foregroundStyle` levels.
- Check: inside any glass surface, look for a second rim or specular edge. Under Increase Contrast, nested glass shows as a bordered shape inside a bordered shape, which fails.

**G6 MUST. Neighbouring custom glass shapes share one `GlassEffectContainer`.** Pieces of one cluster (map controls, previous/next) go in one container, so they render in one pass, sample the same backdrop and can morph.
- Apple: [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (combine custom effects for performance). AppKit: `NSGlassEffectContainerView` (header: merges nearby glass and batches rendering).
- API: `GlassEffectContainer(spacing:content:)` [26.0], `glassEffectUnion(id:namespace:)` [26.0], `NSGlassEffectContainerView` [26.0].
- Check: neighbouring glass buttons match in brightness and refraction. No seam where one button samples the other. Shapes merge at rest only where the spec says one capsule.

### 1.3 Regular and clear

**G7 MUST. Regular glass by default, and always for anything carrying much text** (sidebars, panels, popovers, the iPhone sheet, the Mac map card).
- Apple: [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) (regular blurs and adjusts luminosity; use it for alerts, sidebars and popovers); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (regular works at any size over any content).
- API: `Glass.regular` [26.0]; `NSGlassEffectView.Style.regular` [26.0].
- Check: every text-bearing glass surface stays legible over the brightest and the busiest map region in the sample set (satellite over snow, city labels).

**G8 MUST. Clear glass only when all three hold: the backdrop is media-rich (a photo, the image strip, Look Around), a dimming layer will not harm it, and the content on the glass is bold and bright.** Over bright media add a dark dimming layer of about 35 % behind the glass. Never mix regular and clear in one cluster. Over the map, standard or satellite, use regular. Calling satellite imagery "not media" is Iter's reading, not Apple's (**UNVERIFIED**).
- Apple: [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) (35 % dimming over bright content); [Glass.clear](https://developer.apple.com/documentation/swiftui/glass/clear) (add a dimming layer); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (the three conditions; never mix).
- API: `Glass.clear` [26.0]; `Color.black.opacity(0.35)` under the control; `NSGlassEffectView.Style.clear` [26.0].
- Check: over the brightest photo in the sample set, controls on clear glass have a visible dim behind them, and their symbols read at arm's length. No clear glass touches the map.

### 1.4 Tint and colour on glass

**G9 MUST. Colour on glass is for the one primary action of a view, or a status indicator, and nothing else.** Colour the background of the primary action (accent fill), not its symbol or label. Do not tint several controls.
- Apple: [Color, "Liquid Glass color"](https://developer.apple.com/design/human-interface-guidelines/color); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (tint only primary elements; if everything is tinted nothing stands out); [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (one prominent action, trailing).
- API: `.buttonStyle(.glassProminent)` [26.0]; `Glass.tint(_:)` [26.0]; AppKit `NSToolbarItem.Style.prominent` [26.0].
- Check: count coloured glass backgrounds on screen. More than one fails, and a coloured symbol on plain glass fails unless it is a status.

**G10 MUST. Labels and symbols on bars stay monochrome over a colourful content layer.** Iter's content is colourful: the map, the light ramp, coral routes. So toolbar and tab bar labels stay monochrome, with no coral glyphs on glass bars.
- Apple: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars), [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) (avoid a label colour similar to the content background; prefer the default monochrome appearance).
- API: default; avoid `.tint(…)` on bar items. On Mac, `NSToolbarItem.backgroundTintColor` [26.0] is not used.
- Check: in light and dark, over a coral route and an orange ramp chip under the bar, every bar glyph is black or white.

**G11 SHOULD. Any custom colour used in a control has light, dark and increased-contrast variants.**
- Apple: [Adopting Liquid Glass, Controls](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility).
- API: asset-catalogue colour with High Contrast appearances; `colorSchemeContrast` [iOS 13 / macOS 10.15].
- Check: turn on Increase Contrast. The coral accent fill and its label visibly change to the high-contrast variant.

### 1.5 Shapes and concentric radii

**G12 MUST. Corner radii are derived, not picked.** Nested shapes are concentric with their container: the inner radius equals the outer radius minus the inset. Controls near an iPhone screen edge are capsules with extra margin. On iPad and Mac, panels are concentric with the window. A shape that must work both nested and alone uses a concentric shape with a fallback radius.
- Apple: [WWDC25 356, Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356/) (fixed, capsule and concentric shapes; watch for pinched or flared corners); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (concentric shapes); [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (custom bar items concentric with bar corners); [Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities) (concentric margins).
- API: `ConcentricRectangle` [26.0], `.rect(corners: .concentric, isUniform:)` [26.0], `containerShape(_:)` [26.0], `containerCornerOffset(_:sizeToFit:)` [26.0]; [27+] `GeometryProxy.concentricCornerRadii`; [macOS 27+] `NSViewCornerConfiguration`. Note: `.containerConcentric` from the WWDC25 sample does not exist in the SDK.
- Check: overlay the outer and inner outlines at 400 %. The corner centres share a point within 1 pt. No inner corner is tighter or looser than its container's curve.

**G13 SHOULD. Standard control sizes and metrics, not hard-coded ones.** Use the extra-large size only for a prominent action. On the Mac, `prefersCompactControlSizeMetrics` restores the pre-26 metrics for dense areas, and only there.
- Apple: [Adopting Liquid Glass, Controls](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/).
- API: `controlSize(_:)` with `.extraLarge` [iOS 17 / macOS 14]; `buttonBorderShape(_:)`; `NSView.prefersCompactControlSizeMetrics` [macOS 26].
- Check: compare a control with the same control in a stock system app (Settings, Maps). Heights match.

### 1.6 Toolbars and grouping

**G14 MUST. Group toolbar items by function and frequency. At most three groups. Text-labelled items never share a background with symbol items. Separate groups with a fixed spacer. Hide an item with the item API, not by emptying its content.**
- Apple: [Toolbars, "Item groupings"](https://developer.apple.com/design/human-interface-guidelines/toolbars); [Adopting Liquid Glass, "Menus and toolbars"](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/).
- API: `ToolbarSpacer(.fixed)` [26.0], `sharedBackgroundVisibility(_:)` [26.0], `ToolbarContent.hidden(_:)` [iOS 26.4; macOS `toolbarItemHidden` 15].
- Check: count glass capsules in the bar (three or fewer). No capsule mixes a word with a symbol. No empty glass capsule anywhere.

**G15 MUST. At most one prominent toolbar action, on the trailing side.** It is used for Done, Save or Add to Trip.
- Apple: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars).
- API: `.buttonStyle(.glassProminent)` in a `ToolbarItem`; `NSToolbarItem.Style.prominent` [26.0].
- Check: one tinted bar item at most, and it is the trailing one.

**G16 MUST (Mac). Every toolbar command also exists in the menu bar, with its keyboard shortcut.**
- Apple: [Toolbars, macOS](https://developer.apple.com/design/human-interface-guidelines/toolbars); [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar).
- API: `.commands { CommandMenu … }`, `keyboardShortcut(_:modifiers:)`.
- Check: for each toolbar item, find the menu item. Standard shortcuts (⌘F Find, ⌘, Settings, ⌘N New) are not repurposed ([Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)).

**G17 SHOULD. Bar items are system symbols without borders, and every icon has an accessibility label. The window title is under 15 characters and never the app name.**
- Apple: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).
- API: `Label("Share", systemImage: "square.and.arrow.up")`, `accessibilityLabel(_:)`.
- Check: VoiceOver reads a name for every bar icon. No circled or outlined symbol variants appear in bars.

**G18 SHOULD. Let the system build overflow.** No hand-made overflow menu on Mac or iPad. On iPhone, a More menu holds only the less important actions.
- Apple: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (the system adds overflow on macOS and iPadOS; don't add one manually).
- API: [27+] `visibilityPriority(_:)` (macOS 26.1 per its declaration, but it needs the 27 SDK), `ToolbarOverflowMenu`, `topBarPinnedTrailing`.
- Check: narrow the Mac window to its minimum. Items collapse into the system's overflow chevron, and Share and the primary action stay visible.

### 1.7 Tab bars: minimise and accessory

**G19 MUST. The tab bar is for navigation between top-level sections, never for actions.** Add Spot, Start Trip and Share are toolbar or content actions, not tabs.
- Apple: [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars).
- API: `TabView` with `Tab(…)` [iOS 18].
- Check: tapping any tab changes section and never performs an action.

**G20 MUST. Keep the tab bar visible and stable across sections. Never hide or disable a tab, and explain an empty section instead.** A modal that covers the tab bar is the only exception. This is in tension with the current iPhone layout (D6: at peek the tab bar collapses to the selected tab), which section 5 raises as an owner decision.
- Apple: [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars).
- API: `TabView`; empty states with `ContentUnavailableView` [iOS 17].
- Check: at every sheet detent and in every section, all tabs can be reached in one tap, or the spec records an accepted exception.

**G21 MUST. Search in a tab bar uses the search role.** The system places it at the trailing end. Choose the "standard tab" style (a landing page with suggestions) for Find, where browsing matters.
- Apple: [Search fields, "Search as a tab"](https://developer.apple.com/design/human-interface-guidelines/search-fields) (June 2026 wording); [Adopting Liquid Glass, Search](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).
- API: `Tab(role: .search)` with `.searchable` on the `TabView` [iOS 18]; `tabViewSearchActivation(_:)` [26.0].
- Check: the search tab sits apart, at the trailing end, and opens a landing page with recent and suggested searches.

**G22 SHOULD. Minimise the tab bar on scroll only on long scrolling content. Use the bottom accessory only for persistent, app-wide status, such as Go's "Leave by 05:20 for Mesa Arch".** Never put a screen-specific action there. Adapt the accessory's content when it goes inline.
- Apple: [Tab bars, iOS](https://developer.apple.com/design/human-interface-guidelines/tab-bars); [WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/) (the accessory is for persistent features; a checkout-style action belongs with its content); [tabViewBottomAccessory(isEnabled:content:)](https://developer.apple.com/documentation/swiftui/view/tabviewbottomaccessory(isenabled:content:)).
- API: `tabBarMinimizeBehavior(_:)` [iOS 26], `tabViewBottomAccessory(content:)` [iOS 26], `tabViewBottomAccessory(isEnabled:content:)` [iOS 26.1], `@Environment(\.tabViewBottomAccessoryPlacement)` [26.0]; [27+] `TabRole.prominent`.
- Check: scroll a long list. The tab bar shrinks and the accessory moves inline with a shortened text that still names the next leave-by time. Tapping a tab or scrolling to the top restores it.

**G23 SHOULD (iPad). Use a tab bar that can turn into a sidebar, with at most five default tabs.**
- Apple: [Tab bars, iPadOS](https://developer.apple.com/design/human-interface-guidelines/tab-bars); [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars).
- API: `.tabViewStyle(.sidebarAdaptable)` [iOS 18]; [27+] `defaultTabBarPlacement(_:)`.
- Check: on iPad the tab bar sits near the top, with a button that turns it into a sidebar.

### 1.8 Sidebars and inspectors

**G24 MUST. Sidebars and inspectors are the system's (`NavigationSplitView`, `.inspector`), unpainted, floating over content that runs beneath them.** The map is full-bleed under the sidebar and inspector. `backgroundExtensionEffect()` is only for a non-scrolling hero image beside a sidebar (one instance). It is never applied to the map, which is already full-bleed.
- Apple: [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars); [Adopting Liquid Glass, Navigation](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (split views for sidebar and inspector; check safe areas; extend content beneath); [backgroundExtensionEffect()](https://developer.apple.com/documentation/swiftui/view/backgroundextensioneffect()) (use with discretion, a single instance).
- API: `NavigationSplitView` [iOS 16 / macOS 13], `inspector(isPresented:content:)`, `inspectorColumnWidth(min:ideal:max:)` [iOS 17 / macOS 14], `backgroundExtensionEffect()` [26.0], AppKit `NSSplitViewItem.automaticallyAdjustsSafeAreaInsets` [macOS 26], `NSBackgroundExtensionView` [macOS 26].
- Check: collapse and expand the sidebar. The map content visibly continues under the sidebar's glass, with no hard edge at the sidebar boundary. Attribution and controls stay inside the safe area.

**G25 SHOULD. At most two levels in a sidebar. Nothing critical at the bottom of a sidebar or window (Mac). Sidebar can be hidden but is shown by default. Sidebar icons follow the system accent unless a fixed colour carries meaning.**
- Apple: [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars) (June 2026: icon colours); [Layout, macOS](https://developer.apple.com/design/human-interface-guidelines/layout); [Windows](https://developer.apple.com/design/human-interface-guidelines/windows).
- API: `.listStyle(.sidebar)`; `DisclosureGroup`.
- Check: change the Mac accent colour in System Settings. Sidebar icons follow it, except deliberate meaning colours.

### 1.9 Sheets and detents

**G26 MUST. iPhone and iPad sheets are system sheets with system or custom detents, a visible grabber when resizable, and no custom background.** A half sheet is inset and translucent. At full height it becomes more opaque by itself. Supporting the medium detent gives progressive disclosure.
- Apple: [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets); [Adopting Liquid Glass, Windows and modals](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/).
- API: `presentationDetents(_:selection:)` [iOS 16], `presentationDragIndicator(_:)` [iOS 16], `presentationBackgroundInteraction(.enabled(upThrough:))` [iOS 16.4], `interactiveDismissDisabled(_:)` [iOS 15]; [27+] `presentationPlacement(_:)`.
- Check: at the medium detent the map shows round the sheet's inset corners. At the large detent the sheet reads as near-opaque. The grabber is visible and VoiceOver can operate it.

**G27 MUST. One sheet at a time. In single-view sheets Cancel is leading and Done trailing. Done is always paired with Cancel or Back, and Cancel, Done and Back never all appear together.**
- Apple: [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets) (March 2026 update).
- API: `ToolbarItem(placement: .cancellationAction)`, `.confirmationAction`.
- Check: open every sheet. Button placement matches, and no sheet opens another sheet on top of itself.

**G28 SHOULD. Sheets and popovers grow out of the control that opened them.**
- Apple: [WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (menus pop from their button).
- API: `matchedTransitionSource(id:in:)` [iOS 18 / macOS 15] with `navigationTransition(.zoom(sourceID:in:))` (zoom: iOS 18, macOS unavailable); [iOS 27+] `.crossFade`.
- Check: slow animations (Simulator ▸ Debug ▸ Slow Animations). The sheet expands from the tapped button.

**G29 MUST (Mac). Mac sheets are modal, sized to their content and placed on their window. Repeated input with observation uses a panel or the inspector, not a sheet.**
- Apple: [Sheets, macOS](https://developer.apple.com/design/human-interface-guidelines/sheets); [Panels](https://developer.apple.com/design/human-interface-guidelines/panels).
- Check: while a sheet is open, other Iter windows can still come forward.

### 1.10 Scroll edge effects

**G30 MUST. Let system bars provide the scroll edge effect and prefer the automatic style. Use one effect per view, keep effect heights consistent across split panes, and use the effect only where floating UI sits over scrolling content.** Custom bars register with `safeAreaBar`. Use `hard` only for dense multi-control top bars or pinned column headers.
- Apple: [Scroll views, "Scroll edge effects"](https://developer.apple.com/design/human-interface-guidelines/scroll-views) (June 2026: prefer automatic); [ScrollEdgeEffectStyle](https://developer.apple.com/documentation/swiftui/scrolledgeeffectstyle); [Layout](https://developer.apple.com/design/human-interface-guidelines/layout) (use the scroll edge effect, not a solid or semi-opaque background, to lift controls).
- API: `scrollEdgeEffectStyle(_:for:)`, `scrollEdgeEffectHidden(_:for:)`, `safeAreaBar(edge:alignment:spacing:content:)` [26.0].
- Check: scroll each list under its bar. One soft blur or fade, no double band. In a split view, the edge effects line up across panes.

### 1.11 Search placement

**G31 MUST. Search goes where each platform puts it, using the system field.**
- iPhone: a search tab (G21), or a search field in the bottom toolbar if there is no tab bar.
- iPad and Mac: `.searchable` on the split view (trailing toolbar). Use `.sidebar` placement only when search filters what the sidebar shows, or a search item in the sidebar for a dedicated discovery area.
- Never a hand-drawn glass capsule.
- Search starts as people type and offers recents and suggestions. The placeholder says what can be found and done, whole at every width ("Search or plan a trip"; DESIGN.md 2.1).
- Apple: [Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields) (June 2026); [Adopting Liquid Glass, Search](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [Maps](https://developer.apple.com/design/human-interface-guidelines/maps) (search plus category filters).
- API: `searchable(text:placement:prompt:)` [iOS 15 / macOS 12], `SearchFieldPlacement.sidebar` [macOS], `searchToolbarBehavior(.minimize)` [iOS 26], `searchSuggestions`.
- Check: on iPhone, tapping search raises the field above the keyboard. On Mac, the field is the system's, with the system clear button and focus ring, and ⌘F focuses it.

### 1.12 Morphing and transitions between glass elements

**G32 MUST. Glass changes shape by morphing, not by fading or swapping.** Elements that appear or disappear within a container's spacing morph with `matchedGeometry`. Farther ones use `materialize`. Menus pop from their button. A plain `.opacity` transition on glass fails.
- Apple: [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) (use `matchedGeometry` and `materialize` for consistency); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (glass materialises by modulating lensing; it does not fade).
- API: `glassEffectID(_:in:)`, `glassEffectTransition(_:)`, `GlassEffectTransition.matchedGeometry`, `.materialize` [26.0].
- Check: with slow animations, Search Here appearing next to the control stack grows out of the neighbouring glass. Nothing flashes or cross-fades as a flat layer.

**G33 MUST. Morphs and camera moves give way under Reduce Motion.** Custom morphs, map camera flights and the score count-up become a cross-fade or an instant change. System glass already damps its own elastic motion.
- Apple: [Accessibility, Motion](https://developer.apple.com/design/human-interface-guidelines/accessibility) (replace x/y/z transitions with fades; avoid animating into and out of blurs); [Motion](https://developer.apple.com/design/human-interface-guidelines/motion); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/).
- API: `@Environment(\.accessibilityReduceMotion)` [iOS 13]; `accessibilityPrefersCrossFadeTransitions` [26.4].
- Check: turn on Reduce Motion, select a spot and change days. The map jumps or fades without flying, and the sheet appears without a zoom.

### 1.13 Legibility over busy or bright content (the map, photos)

**G34 MUST. Controls over the map stay distinct from it.** Use regular glass. Never give a map control a label colour close to the map's (no coral glyph over coral routes). Custom non-glass controls on the map get a thin stroke or light shadow. When many custom annotations sit on the map, use the muted map emphasis so Iter's data stands out.
- Apple: [Maps](https://developer.apple.com/design/human-interface-guidelines/maps) (contrast between custom controls and the map; muted emphasis for information-rich content); [Color, Liquid Glass color](https://developer.apple.com/design/human-interface-guidelines/color).
- API: `.mapStyle(.standard(elevation:emphasis: .muted, pointsOfInterest:showsTraffic:))` [iOS 17 / macOS 14]; `mapControls(_:)`, `MapUserLocationButton`, `MapCompass`, `MapScaleView`, `MapPitchToggle` [iOS 17 / macOS 14].
- Check: pan the map under each control over a city, desert, snow (satellite) and night (dark mode). Every glyph is identifiable at a glance.

**G35 MUST. At rest, glass does not overlap text it would make unreadable.** Move or resize the content instead: for example, inset the map camera so the selected pin and its label are not under the sheet or a control.
- Apple: [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) (avoid intersections in steady states); [Color](https://developer.apple.com/design/human-interface-guidelines/color) (the resting state must be legible).
- API: `safeAreaPadding`/`contentMargins` on the `Map`; camera insets from the sheet height.
- Check: select a pin at each detent. The pin and its label are fully visible and clear of glass.

**G36 MUST. The Apple Maps logo and legal link stay visible.** Keep 7 pt at the sides and 10 pt above and below. With a sheet, place them 10 pt above the sheet's lowest resting position. They may be covered for a moment, never permanently.
- Apple: [Maps](https://developer.apple.com/design/human-interface-guidelines/maps).
- API: `Map` safe-area insets; `mapControlVisibility(_:)` for controls only, not the legal mark.
- Check: at the smallest detent, the logo and Legal link show above the sheet.

### 1.14 Reduce Transparency, Increase Contrast, Reduce Motion and the user's glass setting

**G37 MUST. Every custom glass element and every custom material is checked under each setting.** System glass adapts by itself: frostier under Reduce Transparency, mostly black or white with a contrasting border under Increase Contrast, less elastic under Reduce Motion. Custom drawing must follow:
- Reduce Transparency: custom translucent fills (for example `isOnGlass` fills) become opaque.
- Increase Contrast: accent, ramp and status colours switch to high-contrast variants.
- Reduce Bright Effects (26.4): no custom shimmer or flash.
- The Liquid Glass look setting: check at both ends (Clear and Tinted on 26.1+, ultraclear to fully tinted on 27).
- Apple: [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/); [Materials](https://developer.apple.com/design/human-interface-guidelines/materials); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (test with these settings); [accessibilityReduceTransparency](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency); [accessibilityReduceHighlightingEffects](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducehighlightingeffects).
- API: `accessibilityReduceTransparency`, `accessibilityReduceMotion`, `colorSchemeContrast`, `accessibilityDifferentiateWithoutColor` [iOS 13 / macOS 10.15]; `accessibilityReduceHighlightingEffects` [26.4].
- Check: render each screen in eight states: light, dark, Reduce Transparency, Increase Contrast, Reduce Motion, Differentiate Without Colour, glass fully tinted, and glass ultraclear (27). Nothing becomes unreadable and no custom surface stays see-through under Reduce Transparency.

### 1.15 Performance cost and limits

**G38 MUST. Glass is rendered work, so keep it few and batched.** Group custom glass in containers (G6). Never put glass in scrolling cells (it is also a layer error, G1). Use at most one `backgroundExtensionEffect` per screen. Do not change glass shapes on every frame of a map camera move. Apple gives no numeric limit. Iter's own budgets are 60 fps on iPhone, 120 fps on ProMotion, and no hitch over one frame during map pans with glass on screen; measure them with the Hitches and SwiftUI instruments. `docs/PERFORMANCE.md` holds Iter's current measurements.
- Apple: [Applying Liquid Glass to custom views, "Optimize performance"](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) (too many containers or effects degrade performance; limit effects on screen); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (combine effects; profile); [backgroundExtensionEffect()](https://developer.apple.com/documentation/swiftui/view/backgroundextensioneffect()).
- API: `GlassEffectContainer`, `NSGlassEffectContainerView` (batches similar glass views).
- Check: Instruments ▸ Animation Hitches while panning the Find map with the sheet at medium. No hitches attributable to glass. The frame rates above are Iter's targets, not Apple's numbers.

---

## 2. Conventions for a map-first app, per platform

What "the functionality of Maps" means for Iter, from the HIG. Where a statement describes how Apple's Maps app looks rather than what the HIG says, it is marked **UNVERIFIED**, because no apps were launched for this document.

### 2.1 All platforms (HIG Maps)

- The map is interactive: pan, zoom and rotate as in Maps. Nothing non-interactive sits permanently over it. ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps))
- Search plus category filters help people find places. In Iter that is Find's request field plus window and category chips. ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps))
- Mark selection with distinct styling, an outline plus a colour change, and cluster overlapping pins so they expand as people zoom. ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps))
- Annotations match the app's style (a tint and a two- or three-character glyph or image). ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps))
- Place cards. On iOS the full callout appears as a sheet; on iPadOS and macOS as a popover. Do not duplicate what Iter already shows, and keep the place visible while the card is open. A place card shown outside a map must include a map. ([Maps, Place cards](https://developer.apple.com/design/human-interface-guidelines/maps); API `mapItemDetailSelectionAccessory(_:)`, `mapItemDetailSheet(item:displaysMap:)`, `mapItemDetailPopover(…)` [iOS 18 / macOS 15])
- Apple Maps logo and legal link stay visible (G36).
- Use the muted emphasis when Iter's annotations (ramp-coloured pins, routes) must stand out. ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps))

### 2.2 iPhone: a sheet over the map

- **Map full-bleed**, under the status bar and the sheet. Controls (map style, layers, locate, compass) sit in one glass stack top-trailing below the status bar, in one `GlassEffectContainer` (G6, G34).
- **One persistent, non-modal system sheet** with detents. The small detent shows the title or search and the next fact. The medium detent holds the list, with the map still interactive (`presentationBackgroundInteraction(.enabled(upThrough: .medium))`). The large detent is the full list or detail and is opaque. The sheet keeps its grabber and cannot be swiped away while it is the app's main surface (`interactiveDismissDisabled`). ([Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets): a nonmodal sheet in iOS; medium detent for progressive disclosure.) That Apple's Maps app works this way on iOS 27 is **UNVERIFIED**.
- **The map camera follows the sheet**: the visible map region is what is above the sheet, so the selected spot is never under it (G35).
- **Search**: a search tab (G21) or a bottom search field. Today Iter's tab bar sits inside the sheet (D6). The HIG has no guidance for a tab bar inside a sheet, and D6 collapses it at peek, which conflicts with G20. **Owner decision needed** (section 5).
- **Opened place** pushes inside the sheet, with the system Close and previous/next in the sheet's toolbar.
- **Go** uses a Live Activity, the Lock Screen and the Dynamic Island. Live Activities suit events of up to eight hours, so one per day or per leg, never one per multi-day trip ([Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities)).
- Targets 44 × 44 pt (section 3).

### 2.3 iPad: sidebar or floating panel

- **Layout follows the size class, not the device.** In compact width (Slide Over, narrow windows) iPad uses the iPhone layout. Functionality never changes with size, only how much shows. ([Layout, Size classes](https://developer.apple.com/design/human-interface-guidelines/layout))
- **Navigation**: a tab bar that converts to a sidebar (`.sidebarAdaptable`), with at most five default tabs ([Tab bars, iPadOS](https://developer.apple.com/design/human-interface-guidelines/tab-bars)), or a `NavigationSplitView` sidebar when Iter wants a sidebar only ([Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)).
- **The list or detail beside the map**, three ways:
  - On 26.0: a split-view column or `.inspector` over a full-bleed map.
  - [27+]: a system sheet on the leading edge with `presentationPlacement(.leading)`, which is the closest system match to Maps' floating panel. That Maps on iPad uses a leading floating panel is **UNVERIFIED**.
  - Never a hand-built floating card with its own drag gesture.
- **Search**: trailing toolbar field, or at the top of the column it filters ([Search fields, iPadOS and macOS](https://developer.apple.com/design/human-interface-guidelines/search-fields)). With only a virtual keyboard, a dedicated search area does not focus its field automatically.
- **Windows resize fluidly**, so design for narrow, intermediate and wide ([Split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [Windows](https://developer.apple.com/design/human-interface-guidelines/windows)).
- **Keyboard and pointer**: the same shortcuts as the Mac. Hover effects come from the system.

### 2.4 Mac: sidebar, inspector, toolbar, menus, keyboard, window sizes

- **Sidebar** (`NavigationSplitView`): Find, Locations, Trips, with at most two levels. It collapses automatically as the window narrows, shows by default, and is toggled from the View menu and the toolbar ([Sidebars, macOS](https://developer.apple.com/design/human-interface-guidelines/sidebars)).
- **Map**: full-bleed under the toolbar and beside or under the sidebar (G24).
- **Inspector**: Build's trip builder in the system `.inspector` on the trailing edge, shown and hidden from a trailing toolbar button and a View-menu command ([Adopting Liquid Glass, Navigation](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars): trailing items include inspector buttons).
- **Toolbar**: leading for the sidebar toggle and title; centre for common controls that collapse into overflow; trailing for the inspector toggle, search, More and the one primary action. At most three groups (G14, G15). Every item is also in the menu bar (G16).
- **Menus and keyboard**: all commands in the menu bar. Standard shortcuts keep their meaning. Arrow keys move through lists and stops ([The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), [Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)).
- **Place details**: a popover from the pin (the full callout appears as a popover on macOS, [Maps](https://developer.apple.com/design/human-interface-guidelines/maps)), or the sidebar card.
- **Window sizes**: Apple gives no pixel numbers for Mac windows. It asks for sensible minimum and maximum sizes, panes that never shrink until the divider vanishes, and no critical controls at the bottom of a window ([Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [Layout, macOS](https://developer.apple.com/design/human-interface-guidelines/layout)). Iter's numbers (`layout/windowMinWidth` 761, `windowMinHeight` 600, sidebar 280–320, inspector 280–420 tokens, 480–680 in the trip builder) are Iter's own. Test at 761 × 600, 960 × 640, 1280 × 820 and full screen.
- **Touch on Mac (27)**: on a Mac with a touch display, keep the same density for pointer use but let controls expand on touch ([Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos), Oct 2026). How Iter's map pins expand on touch is **UNVERIFIED** (no touch Mac tested).
- **Live Activities from the iPhone** appear in the Mac menu bar ([Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities)). Go's Live Activity must read well there too.

---

## 3. Type, colour and accessibility standards

### 3.1 Type

**T1 MUST. Text uses the system text styles.** On iPhone and iPad all text scales with Dynamic Type, including the accessibility sizes, so text can grow to at least 200 %. macOS does not support Dynamic Type ([Typography](https://developer.apple.com/design/human-interface-guidelines/typography)). On the Mac use the text styles at their macOS sizes (body 13). Check: iOS at AX5; nothing clips, overlaps or truncates in a scrolling region ([Typography, Supporting Dynamic Type](https://developer.apple.com/design/human-interface-guidelines/typography)). API: `Font.TextStyle`, `.font(.body)`; cap a fixed-size surface only with `dynamicTypeSize(_:)` and give it a large-text alternative.

**T2 MUST. No text below the platform minimum:** iOS and iPadOS 11 pt, macOS 10 pt. Thin weights go larger ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [Typography](https://developer.apple.com/design/human-interface-guidelines/typography)). Check: measure the smallest text on each screen.

**T3 MUST (Iter standard). Times, durations, distances, scores and countdowns use tabular (monospaced) digits so columns line up and changing values do not jitter.** Values that change in place animate with the numeric text transition, not a slide, and not at all under Reduce Motion. The HIG has no explicit tabular-digit rule (**UNVERIFIED as an Apple rule**). This is Iter's standard, built on the SF fonts' tabular figures. API: `monospacedDigit()` [iOS 15 / macOS 12, [doc](https://developer.apple.com/documentation/swiftui/view/monospaceddigit())], `contentTransition(.numericText(countsDown:))` [iOS 16 / macOS 13]. Check: stack 05:11 over 18:48 over 21:00. The colons align.

**T4 MUST. The hierarchy is carried by text style and weight, with one display number per module.** Use emphasised weights from the style's table rather than new sizes ([Typography](https://developer.apple.com/design/human-interface-guidelines/typography), Dec 2025 emphasised weights). Live Activities use medium weight or heavier for key text ([Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities)).

**T5 SHOULD. Keep typefaces to a minimum.** SF Pro throughout. New York only for place and trip names, if kept ([Typography](https://developer.apple.com/design/human-interface-guidelines/typography); the HIG lists NY on macOS for Catalyst apps, and its use in a native SwiftUI Mac app is not addressed, **UNVERIFIED**).

**T6 MUST. Section headers use title-style capitalisation, never forced capitals.** ([Adopting Liquid Glass, Organization and layout](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass))

### 3.2 Colour

**C1 MUST. Contrast** is 4.5:1 for text up to 17 pt, and 3:1 for text 18 pt and over or bold text of any size, in light and dark. If the default falls short, Increase Contrast must provide a scheme that meets it ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Non-text graphics that carry meaning get 3:1 (WCAG 1.4.11, Iter's standard). Check: Accessibility Inspector's contrast audit on each screen and each appearance.

**C2 MUST. Never colour alone.** The light score is a number plus the window symbol plus the ramp fill. Status is a colour plus an icon plus words. A tight leg is a word plus an icon plus a colour. Low confidence is shown by a visible mark or word, not opacity alone ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Check: render in greyscale and with Differentiate Without Colour. Every state stays distinguishable.

**C3 MUST. System-drawn surfaces keep system colours.** Iter's own colours carry light, dark and high-contrast variants (G11; [Color](https://developer.apple.com/design/human-interface-guidelines/color)). Widgets survive the tinted and clear appearances, where the system desaturates colour, so mark the key value with `widgetAccentable(_:)` ([Widgets](https://developer.apple.com/design/human-interface-guidelines/widgets)).

**C4 SHOULD. Do not put similar colours in the content layer and on controls above it.** No coral labels over coral routes ([Color, Liquid Glass color](https://developer.apple.com/design/human-interface-guidelines/color)).

### 3.3 Targets, VoiceOver and layout under longer text

**A1 MUST. Hit targets** are 44 × 44 pt by default on iOS and iPadOS (28 × 28 minimum), and 28 × 28 pt by default on macOS (20 × 20 minimum). Leave about 12 pt round bezelled controls and about 24 pt round unbezelled ones ([Accessibility, Mobility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). On a touch Mac, controls expand on touch (section 2.4). Check: overlay hit areas (the Accessibility Inspector's frames). Every target meets the default, or the spec justifies the minimum.

**A2 MUST. VoiceOver.**
- Every icon has a label ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)).
- The score chip reads as one element: "Sunset, 18:09, score 82, Great, high confidence".
- Headings carry the header trait.
- Drive legs read as "Drive 1 hour 12 minutes to Mesa Arch, leave by 05:20".
- Charts (the light timeline, the sky rose) have a summary label and, where they hold data, an audio graph ([VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover), [Charts](https://developer.apple.com/design/human-interface-guidelines/charts)).
- API: `accessibilityLabel(_:)`, `accessibilityAddTraits(.isHeader)` [iOS 14 / macOS 11].
- Check: swipe through each screen with VoiceOver. Every element speaks once, in reading order, with no unlabelled "button".

**A3 MUST. Layout survives longer text.** No fixed widths around words. Rows grow. At large sizes, glyphs and timestamps stack under the text instead of crowding it ([Typography](https://developer.apple.com/design/human-interface-guidelines/typography); [Layout](https://developer.apple.com/design/human-interface-guidelines/layout): text length varies by locale). Iter's test strings (Iter's standard): German labels at about 1.4 × English length, place names of 40 characters ("Glacier Point Road Overlook, Yosemite NP"), and right-to-left. API: `ViewThatFits` [iOS 16 / macOS 13]. Check: run with the pseudo-language "Double-Length" and with Arabic. Nothing truncates that cannot be opened in full.

**A4 MUST. Motion is optional** and never the only carrier of information. Reduce Motion is honoured (G33). Live Activity animations stay at two seconds or less ([Motion](https://developer.apple.com/design/human-interface-guidelines/motion), [Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities)).

---

## 4. Flighty teardown

Method and limits: Flighty's site, App Store listing, Apple's Design Award and developer-news pieces, Flighty's help centre and published reviews were read on 6 December 2026. The App Store screenshots could not be viewed (the tools return page text only), no binaries were downloaded and the app was not run. So visual details such as exact colours and layouts that only screenshots would show are **UNVERIFIED** unless a source below states them. The owner's two screenshots described in `Design/IOS-REFERENCE.md` are not in the repository.

### 4.1 Observed facts, with sources

**What it is, and the design intent**
- Apple Design Award 2023, Interaction. The jury cites Live Activities and Dynamic Island integration, "key information where you need it most", live maps, and "a look that mirrors time-honored airport design conventions". [ADA 2023](https://developer.apple.com/design/awards/2023/)
- Founder Ryan Jones: the departure board is the real-world analogy, one line per flight, and boards have had 50 years to work out what matters. The goal is for the app to feel "almost boringly obvious", because travel is stressful. [Behind the Design: Flighty](https://developer.apple.com/news/?id=970ncww4); [Spotlight on: The Dynamic Island](https://developer.apple.com/news/?id=mis6swzt) (28 Oct 2022)
- Design process: the team sketches about 20 concepts per problem before choosing. [Behind the Design](https://developer.apple.com/news/?id=970ncww4)

**Main screens, layout and density**
- iPhone: a map with the flight path fills the top of the screen. Details sit in a card that peeks from the bottom: one swipe to half height (with a haptic), another to near full. iPad: map with a narrow left column. [MacStories review](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/) (an older review, about 2019 judging by its image file names; layout may have changed, **UNVERIFIED** for 2026)
- Basics come first (date, airline, times, terminal and gate), then ambient "Good to Know" context (weather, time-zone change), then deeper sections: Arrival Forecast, Where's My Plane?, Detailed Timeline and Record of Changes. [MacStories](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/)

**The timeline**
- A detailed timeline gives scheduled and actual times for gate departure, taxi, takeoff, landing and air time. Its taxi estimate (about 25 min) matched the result in a reviewer's flight. [Thrifty Traveler](https://thriftytraveler.com/reviews/flighty-pro-app/) (updated 15 Oct 2026)
- When to Leave (v4.12, launched 11 Nov 2026) is "a personalised plan from door to departure… in one simple timeline". It works backward from departure: Apple Maps drive time with predicted traffic, then airport steps (bag drop, security, lounge and others, nine in all), each with an editable duration. [Flighty help](https://flighty.com/help/when-to-leave-for-airport); [Euronews, 12 Nov 2026](https://www.euronews.com/2026/11/12/when-should-you-leave-for-the-airport-this-app-can-tell-you-exactly-when); [App Store, v4.12.2](https://apps.apple.com/us/app/flighty-live-flight-tracker/id1358823008)

**Times and numbers**
- Revised times are shown against the original: "New Departure: 8:28pm (was 11:30pm)". Early arrivals are shown relative to schedule: "6:32am (22m early)". [flighty.com](https://flighty.com)
- Delay length is stated plainly ("Delayed 45m"). [flighty.com](https://flighty.com)
- The exact type sizes and weights of headline times are **UNVERIFIED** (screenshots not viewed).

**Status colours**
- Green text means on time or early. A red banner says "Flight is canceled", with crossed-out times. [Thrifty Traveler](https://thriftytraveler.com/reviews/flighty-pro-app/)
- Connections are labelled in words (for example "Tight") and coloured red to green by risk. The method is explained and adjusted per airport and per domestic or international connection. [Thrifty Traveler](https://thriftytraveler.com/reviews/flighty-pro-app/)
- "Simple, brightly-colored iconography" shows on time or delayed at a glance. [MacStories](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/)

**Progressive disclosure, and what shows when**
- Information is time-dependent: once you have departed, you no longer need the departure gate. [Spotlight on: The Dynamic Island](https://developer.apple.com/news/?id=mis6swzt)
- The website groups features by phase: Preflight, At the airport, After landing. [flighty.com](https://flighty.com)
- Notifications follow the journey: a "flight plan filed" alert the day before, terminal and gate two hours before, optional delay, gate and aircraft-change alerts, an hour-to-landing alert, and the baggage carousel after landing. [Thrifty Traveler](https://thriftytraveler.com/reviews/flighty-pro-app/)

**Data freshness and honesty**
- It tracks the inbound aircraft 25 hours ahead ("Where's My Plane"). It predicts delays from late-arriving aircraft up to six hours before the airline announces them. [flighty.com](https://flighty.com); [App Store](https://apps.apple.com/us/app/flighty-live-flight-tracker/id1358823008)
- Arrival Forecast shows how often the flight arrives early, on time or late, with the sample size (59 flights in one example). [Thrifty Traveler](https://thriftytraveler.com/reviews/flighty-pro-app/)
- Airport Intelligence explains airport conditions in plain language (v4.9). [App Store](https://apps.apple.com/us/app/flighty-live-flight-tracker/id1358823008)
- When to Leave keeps checking drive times. It sends a "Leave Soon" alert, then "Time to Leave" 20 minutes later, and sends an update if traffic gets much worse. It also flags public holidays. [Euronews](https://www.euronews.com/2026/11/12/when-should-you-leave-for-the-airport-this-app-can-tell-you-exactly-when). The departure location is never sent to Flighty. [Flighty help](https://flighty.com/help/when-to-leave-for-airport)

**Live Activity, Dynamic Island, widgets**
- The Live Activity starts automatically three hours before departure. The Lock Screen shows ETA, gate, seat and key details, and reflects delays and gate changes. The compact Dynamic Island shows a countdown to departure and the gate. Big changes expand the banner. After takeoff, progress is estimated without internet. [9to5Mac, 24 Oct 2022](https://9to5mac.com/2022/10/24/flighty-dynamic-island-iphone-live-activities/)
- Once the plane pushes back, the Dynamic Island switches to progress bars and counters, and the minimal presentation is a circular chart of the flight's duration, because "we have to assume that we won't see them again until they land". [Spotlight on: The Dynamic Island](https://developer.apple.com/news/?id=mis6swzt)
- v4.11.0 refined the Dynamic Island with a departure countdown, a gate badge and an in-flight progress arc. v4.7.0 redesigned the Live Activity with a visual flight path and added CarPlay. [App Store](https://apps.apple.com/us/app/flighty-live-flight-tracker/id1358823008)
- Lock Screen and Home Screen widgets show a countdown, then gate, on-time status and baggage carousel on the day. [Thrifty Traveler](https://thriftytraveler.com/reviews/flighty-pro-app/); live widgets are Pro, free widgets refresh less often. [App Store](https://apps.apple.com/us/app/flighty-live-flight-tracker/id1358823008)

**Small moments of delight**
- Haptic snap of the card. [MacStories](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/)
- Custom notification tones that vary by urgency. [MacStories](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/)
- Passport: flights, miles and stats as "shareable custom artwork". [Behind the Design](https://developer.apple.com/news/?id=970ncww4)
- Live-sharing the flight path and ETA with people who do not have the app. [ADA 2023](https://developer.apple.com/design/awards/2023/)

**Known weak spot**
- Locked Pro sections show blurred placeholder data, which a reviewer calls a poor experience. [MacStories](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/)

### 4.2 Why it works (interpretation; not sourced fact)

1. **One real-world model.** The departure board gives every screen one test: what would the board show now? That keeps density high but legible. Each line has one subject, one time and one status.
2. **Time is the organising axis.** Everything (screens, alerts, the Live Activity) is keyed to "how long until the next thing". People stop doing arithmetic ("29 minutes now"), which is exactly what Jones says he wanted to remove.
3. **Deltas, not just values.** "8:28pm (was 11:30pm)" and "22m early" answer the question people actually have: did it change, and by how much?
4. **Status is redundant.** Colour plus a word ("Tight", "Delayed 45m", "canceled") plus an icon. It survives a glance, sunlight and colour blindness.
5. **It plans for failure and offline.** Countdowns and progress keep working when data stops, and the design is judged by its worst day.
6. **It shows its working.** Sample sizes, reasons for predictions and plain-language airport notes make bold numbers believable.
7. **Disclosure by phase.** What you need now is on top; what you will need later is not shown yet.
8. **Restraint, then one flourish.** Most screens are plain. The personality goes into a few places (Passport art, notification tones, the progress arc).

### 4.3 Patterns that transfer to Iter

Each pattern is inspiration translated to Iter's own problem: light, not flights.

| # | Pattern | Iter mode or capability | How it reads in Iter |
|---|---|---|---|
| 1 | **The day as one timeline** | Plan, Go | A vertical day spine: leave-by time, drive leg (duration and distance), arrive, set-up buffer, light window (start to end with its score chip), next leave-by. Scheduled versus current times when traffic or forecast shifts |
| 2 | **Tight leg, flagged like a tight connection** | Plan | A leg whose arrival plus set-up leaves less than the buffer before the window is labelled "Tight" (or "Misses sunrise by 12 min") in words, with an icon and status colour. The method is in a disclosure ("drive 1 h 12 m + set-up 20 m vs window 06:02") |
| 3 | **Countdown to the next light window** | Go, Light | "Golden hour in 1 h 14 min" in tabular digits, switching to "Ends in 18 min" during the window. On the Lock Screen and in the Dynamic Island, never in-app chrome that points at the Island |
| 4 | **Leave-by, worked backward** | Plan, Go | Like When to Leave: window start − set-up time − walk-in − drive time (Apple Maps with predicted traffic) = leave-by. Each step is editable, and the plan is one timeline |
| 5 | **Two-stage leave alert, updated by traffic** | Go | "Leave soon" ahead of time, then "Time to leave", then a new alert only if the drive grows meaningfully. The thresholds are Iter's to choose and document |
| 6 | **Deltas against the plan** | Plan, Go | "Sunset score 74 (was 82)", "Leave 05:05 (was 05:20)". The old value is struck through, with words beside it, never colour alone |
| 7 | **Phase-based disclosure** | All | Before the trip: plan and outlook. Trip day: next stop, leave-by, sky now. During a window: what is happening, ends in. After: what you shot (later). The sheet's small detent shows only the current phase's one line |
| 8 | **Departure-board row** | Search, Plan | One line per spot or stop, with one subject, one time and one score chip, columns aligned on tabular digits across rows (HIERARCHY's lanes already do this) |
| 9 | **Live Activity per day, not per trip** | Go | Starts a set time before the first leave-by and ends after the last window. Compact view: window symbol and countdown. Expanded: next stop, leave-by, drive, score. Lock Screen: a timeline strip. Within the HIG's eight-hour guidance |
| 10 | **Minimal presentation that survives offline** | Go | A circular progress ring of the drive or the light window, computed on the device from known times, so it keeps going without signal in canyons. Show the time of the last update |
| 11 | **Show the working** | Light | Every score has a "Why 82" disclosure: factors, source, forecast age, and how often this window scored above 70 here (with sample size) once history exists |
| 12 | **Plain-language conditions** | Light | Like Airport Intelligence: "Low cloud clears by 06:30; high cloud to the west may light up" from the factors, labelled as generated text |
| 13 | **Freshness stamp on every number** | Light, Go | "Forecast 42 min old · MET Norway". Stale data greys and says so. Already in Iter's rules; make it visible in the timeline too |
| 14 | **Status in words plus icon plus colour** | All | "On schedule", "Tight", "Misses window", "No forecast yet" in violet or raspberry status tokens with icons. Never ramp colours for status |
| 15 | **Good to Know, ambient context below the answer** | Search, Light | Under the main fact: sunrise azimuth, moon phase, tide (later), road or park notes, each a quiet row with an icon |
| 16 | **Card that snaps with a haptic** | iPhone shell | Sheet detents give a light haptic at each snap. That the system sheet already does this is **UNVERIFIED**; add only if it does not |
| 17 | **Shareable trip ETA** | Go | Share "where I am and when I reach the next spot" with a person who has no app (a link or message). Later, and privacy-reviewed |
| 18 | **One flourish** | Go, Plan | After a trip: the route and windows caught as a trip card. Iter's own artwork, in First Light colours, kept to one place |
| 19 | **Widgets that read in tinted and clear** | Go | Next window and leave-by. The key number is `widgetAccentable` so it survives the desaturated appearances |

### 4.4 What must not be copied

- **Marks and artwork**: the Flighty name and logo, the app icon and its alternates, the flip-board icon art, Passport artwork, plane and route illustrations, night-lights map imagery, custom notification sounds.
- **Exact layouts**: do not reproduce a Flighty screen's composition, proportions or card order one to one. Iter's layouts come from Apple's system components (sections 1–2) and Iter's own hierarchy.
- **Words and names**: "Where's My Plane", "Good to Know", "When to Leave", "Leave Soon", "Time to Leave", "Tight Connection", "Passport", "Airport Intelligence", "Flighty Friends", "Arrival Forecast". Iter writes its own ("Leave by", "Worth knowing", "Light history").
- **Hues**: Flighty's green-for-good and red-for-late. Iter's rules ban green-for-good, and its status colours are violet and raspberry with icons.
- **Paywall patterns**: blurred placeholder sections.
- **Product features that are not Iter's problem**: delay prediction and friend networks.

Inspiration, not imitation: transfer the principle (time as the axis, deltas, redundant status, phase disclosure, offline-first live surfaces), never the surface.

`Design/IOS-REFERENCE.md` conflicts with these standards in places. Its pattern 8 (all-caps tracked overline) breaks T6 and GLASS-RULES "Copy". Pattern 2 (custom sheet) is superseded by D6. Pattern 10 (fixed 56 pt numerals) breaks T1. Pattern 12 (outlined two-up cards) clashes with HIERARCHY's "no decorative borders". It also says "copy layout patterns", which section 4.4 narrows to principles.

---

## 5. The repository's rules against Apple's

Verdicts: **Agrees**, **Stricter** (Iter asks more than Apple; fine), **Contradicts** (with the Apple source), **No Apple rule** (Iter's own choice; neutral), **Internal conflict** (contradicts another Iter file).

### 5.1 `Design/GLASS-RULES.md`

| Rule | Verdict | Apple source and note |
|---|---|---|
| Glass only via `.glassEffect`, `.glass`, `.glassProminent`, or `NSGlassEffectView` "in its sidebar variant" | **Contradicts** in the last part | The "sidebar variant" is a private `_variant = 17` set by KVC (`FindCardLayout.swift`). Public `NSGlassEffectView.Style` has only `.regular` and `.clear` ([NSGlassEffectView](https://developer.apple.com/documentation/appkit/nsglasseffectview); SDK header). Private API: [App Review 2.5.1](https://developer.apple.com/app-store/review/guidelines/#software-requirements). The rest agrees ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)) |
| No custom glass, hand-drawn blur or frost; no `regularMaterial` over maps or photos | Agrees | [Materials](https://developer.apple.com/design/human-interface-guidelines/materials). **Internal conflict**: COMPONENTS lists `regularMaterial` for the Add Spot banner, clusters, unscored pins and image-strip labels |
| Groups of glass in a `GlassEffectContainer`; never glass on glass | Agrees | [Applying Liquid Glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views); [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/) |
| No global tint; glass follows system tint; accent only on the main action | Agrees | [Color, Liquid Glass color](https://developer.apple.com/design/human-interface-guidelines/color) |
| Glass in the navigation and controls layer; rows, cards, place actions and text out of it | Agrees | [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) |
| Controls over photos: clear glass with the 35 % dim | Agrees, slightly stricter | Apple says *consider* 35 % when content is bright and none when dark ([Materials](https://developer.apple.com/design/human-interface-guidelines/materials)). Always dimming is allowed |
| Map pins and clusters are solid plates, never material | Agrees | Pins are content; Apple puts no glass in content ([Materials](https://developer.apple.com/design/human-interface-guidelines/materials)). **Internal conflict** with COMPONENTS (`regularMaterial` pins) |
| Geometry "measured from Apple Maps": 32 pt corner buttons, 27.5 pt card corner, 37 pt sidebar search, 39–52 pt action tiles, 44 pt chips | **Contradicts** in method | Apple asks for concentric shapes derived from the container and standard control metrics, not hard-coded values ([WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/); [Adopting Liquid Glass, Controls](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)). Measured values drift when the system changes (27 changed refraction and contrast). Keep the numbers only as test expectations, and use `ConcentricRectangle`, `controlSize` and system button shapes in code |
| Panels, imagery and prominent buttons use `ConcentricRectangle` | Agrees | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| Sidebar search: a 37 pt glass capsule inside the sidebar | **Contradicts** | It is custom glass inside the glass sidebar, so glass on glass ([WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/)), and a hand-built field instead of the system one ([Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)). Use `.searchable(placement: .sidebar)` or the toolbar field. Placement at the top of the sidebar is allowed only when search filters sidebar content |
| Sidebar 280 pt on the paper background | **Contradicts** in part | Apple: the sidebar is glass and the system's appearance; custom backgrounds in split views should go ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)). The width is fine (no Apple rule) |
| Sidebar bottom bar of plain borderless buttons (info, +), no glass | **Contradicts** in placement | "Avoid putting critical information or actions at the bottom of a sidebar" ([Sidebars, macOS](https://developer.apple.com/design/human-interface-guidelines/sidebars); [Windows](https://developer.apple.com/design/human-interface-guidelines/windows)). "+" is a creation action. Move it to the toolbar or menu bar, or keep it but duplicate it there. No glass: agrees |
| Action tiles: one style per row, main action filled with accent | Agrees | One prominent action ([Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Color](https://developer.apple.com/design/human-interface-guidelines/color)) |
| Filter chips 44 pt, system toggle buttons, monochrome | Agrees | 44 pt target ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)) |
| Map controls in one stack; Windy and Add Spot share a glass capsule there, not in the toolbar | Agrees, with a caution | One cluster in one container agrees (G6). Add Spot is an *action* sharing a capsule with a *link* to Windy; group by function ([Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)) |
| System components for everything; do not rebuild them | Agrees | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| Mac: full-bleed map under the toolbar, list on a floating glass card over the map (Explore, Locations) | Agrees in layer | A floating list panel is navigation-layer glass (regular variant for text, [Materials](https://developer.apple.com/design/human-interface-guidelines/materials)). Its glass must be public (row 1) |
| Mac trip view: sidebar, map, Trip Builder in the system `.inspector`; panel without fill; cards solid | Agrees | [Adopting Liquid Glass, Navigation](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| …"only the Share and More buttons in the header card are glass" | **Contradicts** | Glass buttons on a solid content card are glass in the content layer ([Materials](https://developer.apple.com/design/human-interface-guidelines/materials)). The card also sits inside the glass inspector. Put Share and More in the window toolbar's trailing group, or make them plain buttons |
| iOS: large-title navigation bars; title, count, More and Share in the bar's glass group | Agrees | [Toolbars, iOS](https://developer.apple.com/design/human-interface-guidelines/toolbars) (large titles) |
| An opened place pushed in the sheet with system Close and previous/next | Agrees | [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (standard Close and Back) |
| iPhone: full-screen map, one floating system sheet (peek, half, full) with the tab bar at its foot; system detents | Agrees for the sheet; **open question** for the tab bar | Sheet: [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets). A tab bar inside a sheet is not covered by the HIG, and at peek D6 collapses it to the selected tab, which conflicts with "make sure the tab bar is visible" and "don't hide tab bar buttons" ([Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)). **Owner decision** |
| iPad: one glass column; header and close are system glass buttons | Agrees, if the column is a system column or sheet | [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views). On 27+, consider `presentationPlacement(.leading)` |
| One prominent action per view; standard control sizes; 44 pt on iOS | Agrees | [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars); [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| Surfaces on glass read `isOnGlass` and use translucent fills, not opaque paper | Agrees | Fills and vibrancy on glass ([WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/)). Add: those fills go opaque under Reduce Transparency (G37) |
| In the iPhone sheet screens drop their paper; at full height the sheet is solid | Agrees | The system makes a full-height sheet more opaque ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)). Do not force a solid fill yourself (G3) |
| Colours only from tokens; no raw hex | No Apple rule | Fine. Add high-contrast variants (G11) |
| Imagery inset and concentric with its card | Agrees | [WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/) |
| Title-style capitalisation; no all-caps overlines | Agrees | [Adopting Liquid Glass, Organization and layout](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass). **Internal conflict** with IOS-REFERENCE pattern 8 |
| Verb labels; no full stops in buttons; say what the thing is | No Apple rule here | Consistent with HIG writing guidance (not re-read for this document, **UNVERIFIED**) |
| Checklist: checked light and dark, Mac and the iOS layout touched | Agrees, not enough | Add Reduce Transparency, Increase Contrast, Reduce Motion, the glass look setting and AX text sizes (G37, T1) |
| D6: one always-presented system `.sheet` with `TabView` inside | Agrees in using system pieces; see the iPhone row above | — |

### 5.2 `Design/TOKENS.md`

| Rule | Verdict | Apple source and note |
|---|---|---|
| One source (`tokens.json`), generated Swift, no literals | No Apple rule | Good practice |
| Identity: First Light ink, paper and coral; text, separators and backgrounds are First Light, not system colours | **Contradicts** in part | Apple prefers system colours because they adapt to Increase Contrast and appearance ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [Color](https://developer.apple.com/design/human-interface-guidelines/color)). Custom inks are allowed for the app's own content if they meet contrast and provide high-contrast variants. Tokens have light and dark only |
| Coral used with restraint; never a score, status or large fill behind text | Agrees, stricter | [Color, Liquid Glass color](https://developer.apple.com/design/human-interface-guidelines/color) |
| `accent/primary` 4.18:1 for fills, icons, large text; `accent/text` for small text | Agrees | 3:1 for 18 pt and over or bold, 4.5:1 below ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)) |
| `map/userLocation` system blue only for the simulated dot; MapKit's own dot otherwise | Agrees | [Maps](https://developer.apple.com/design/human-interface-guidelines/maps) |
| Light ramp is a fill colour only, never green or red; luminance monotonic, so order survives greyscale | Agrees, stricter | Not colour alone ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)) |
| Ramp text: light mode ink below 100 and white at 100; dark mode white on every chip, "under 4.5:1… a design-mandated exception" (2.57:1 at 100, about 3.4–3.95:1 at 75) | **Contradicts** | Text up to 17 pt needs 4.5:1, bold needs 3:1. White on the dark 100 stop (2.57:1, or 2.32:1 in COMPONENTS) fails even the bold threshold, and the light-weight 7–10 pt times need 4.5:1 ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Apple's minimum fallback is a compliant scheme under Increase Contrast. TOKENS has none |
| Hairline round fills below score 45 so pale chips read as shapes | Agrees | 3:1 for meaningful graphics (WCAG 1.4.11, Iter's standard) |
| Status colours (violet warning, raspberry danger) always with icon and words; green unused; success is ink and a check | Agrees, stricter | [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| Contrast table checked in tests (text 4.5, graphics 3) | Agrees | [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility). Add dark-ramp text and Increase Contrast rows |
| `text/tertiary` 2.73:1, decoration and placeholders only | Agrees, stricter | — |
| Spacing scale and grid tokens | No Apple rule | Apple asks for standard system spacing for controls ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)). Keep Iter's grid inside content, not round system controls |
| `size/hitTarget` 28 "smallest click target for any control" | Agrees on Mac; **contradicts** on iOS if used there | macOS default 28 pt; iOS default 44 pt ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Rename it per platform |
| `size/control/height` 28, `heightLarge` 36 for custom controls | **Contradicts** in method | Use system `controlSize`, not fixed heights ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)) |
| `radius/badge` 6, `control` 8, `card` 12, `panel` 16, `event/radius/*` | **Contradicts** for nested or floating containers | Panels and nested cards should be concentric (G12). Fixed radii are fine for standalone content shapes such as the score chip, which Apple calls fixed shapes ([WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/)) |
| `event/time/*` 7, 8, 10 pt, thin or light; `event/score/*` fixed sizes "not Dynamic Type" | **Contradicts** | iOS minimum 11 pt, macOS 10 pt, larger again for thin weights; meaningful text must scale with Dynamic Type on iOS ([Typography](https://developer.apple.com/design/human-interface-guidelines/typography), [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). The chip needs a Dynamic Type layout (it can grow, or stack at AX sizes) |
| `event/lowConfidenceOpacity` 0.85 | **Contradicts** | A 15 % fade is the only visual sign of low confidence; information needs more than a subtle visual ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Add a mark or a word |
| Type tokens map to system text styles, with weights and monospaced digits | Agrees | [Typography](https://developer.apple.com/design/human-interface-guidelines/typography). Monospaced digits: Iter's standard T3 |
| `type/title/spot` New York for place names | No Apple rule; **UNVERIFIED** | The HIG names NY for Catalyst on macOS. Native SwiftUI use is not addressed |
| Layout tokens (sidebar 280–320, list, detail and inspector minimums, window min 761 × 600) | No Apple rule | Apple asks for sensible minimums and visible dividers ([Split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [Windows](https://developer.apple.com/design/human-interface-guidelines/windows)). Agrees in spirit |
| Route casing 7 under line 4 "so it reads over the map" | Agrees | Contrast between custom elements and the map ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps)) |
| Focus ring 3 pt, offset 2 | **Contradicts** for system controls | System controls draw their own focus. Use a custom ring only on custom controls, matching the system ring ([Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards); exact focus-ring guidance **UNVERIFIED**) |
| Where First Light stops: sidebar, toolbar, Settings, sheets and standard controls keep system materials and colours; coral only through the accent | Agrees | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass). **Internal conflict** with GLASS-RULES "sidebar on the paper background" |
| App icon, in-app logo | Not reviewed here | App icons now use layers and Icon Composer, with light, dark, clear and tinted appearances ([Adopting Liquid Glass, App icons](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons), Oct 2026) |

### 5.3 `Design/COMPONENTS.md`

| Rule | Verdict | Apple source and note |
|---|---|---|
| ScoreChip: one fill, symbol over time and score; fixed sizes from `event/*`, not Dynamic Type | **Contradicts** (Dynamic Type and minimum size) | See the TOKENS rows. The concept (symbol, time and number together, colour redundant) agrees with [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| ScoreChip ink: white on dark chips under 4.5:1 "design-mandated exception" | **Contradicts** | [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| ScoreChip low confidence at 0.85 opacity; band word and confidence not drawn | **Contradicts** for confidence | Opacity alone. The band word omitted is fine, because the number carries it |
| Window word as tooltip and VoiceOver label | Agrees | [VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover) |
| WeatherStatusBanner: one banner for no data; never a fake low score | Agrees | Honest states. Banners over the map are floating UI, so use system glass or an inline row, not `regularMaterial` |
| Controls: system controls only in sheets and Settings; grouped Form; system Cancel and default buttons; `.tint(nil)` at the sheet root | Agrees | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) (grouped forms); [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets). The 20 pt sheet margin is Iter's |
| "What stays custom": event unit, pins, Best capsule, image-strip captions, whole-row buttons | Agrees | Custom content in the content layer. Row-as-button needs a 44 pt height on iOS (A1) |
| System components table: `HSplitView` for Explore (list, map) | **Contradicts** in part | Apple recommends `NavigationSplitView` / `NSSplitViewController` for fluid resizing and glass sidebars and inspectors ([Adopting Liquid Glass, Windows](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)). `HSplitView` is not named. **UNVERIFIED** whether it gets the same treatment |
| Toolbar: unified title bar; window title is the section name | Agrees | [Toolbars, Titles](https://developer.apple.com/design/human-interface-guidelines/toolbars) (not the app name; under 15 characters) |
| `searchable` toolbar field in Explore and Locations | Agrees | [Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields). **Internal conflict** with the GLASS-RULES custom sidebar search |
| `ContentUnavailableView` for empty and error states | Agrees | [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars) (explain empty sections) |
| Map: standard style, flat, POI hidden, zoom, compass, scale, custom annotations | Agrees | [Maps](https://developer.apple.com/design/human-interface-guidelines/maps). Consider muted emphasis (G34) |
| Materials: `regularMaterial` for the Add Spot banner, clusters, unscored pins, image-strip labels; `bar` for a footer | **Contradicts** in part; **internal conflict** | Standard materials in the content layer are allowed by Apple ([Materials](https://developer.apple.com/design/human-interface-guidelines/materials)), so pins and caption labels are acceptable to Apple but break GLASS-RULES. The Add Spot banner floats over the map as transient control UI, so Apple's split puts it in the glass layer, and its 1 pt coral outline is a custom border on floating UI ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)). `bar` footer: a bottom bar in a Mac window holds little and nothing critical ([Windows](https://developer.apple.com/design/human-interface-guidelines/windows)) |
| Buttons: prominent for the single primary action; bordered secondary; borderless inline; plain for rows | Agrees | [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) |
| SidebarSearchField: 37 pt Liquid Glass capsule in the sidebar | **Contradicts** | Same as GLASS-RULES (glass on glass; custom search field) |
| SidebarBottomBar: 14 pt glyphs, 24 pt hit target, at the bottom of the sidebar | **Contradicts** in placement; agrees in size | macOS minimum 20 pt, default 28 pt ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Bottom of sidebar: see GLASS-RULES |
| Trip Builder: `BuilderType` fixed sizes (title 26, caption 10…) "a dense planning surface" | Agrees on Mac (10 pt is the Mac minimum); **contradicts** on iPhone and iPad (10 < 11, no Dynamic Type) | [Typography](https://developer.apple.com/design/human-interface-guidelines/typography). The trip builder is shared with iPhone and iPad per COMPONENTS |
| Card corner `GlassGeometry.cardCorner` 27.5, inner card 22 | **Contradicts** in method | Derive concentric radii (G12) |
| Header card is solid, not glass | Agrees | [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) |
| Selection: 1.5 pt accent stroke instead of the system list highlight | No Apple rule; caution | System selection adapts to accent, focus and Increase Contrast. A custom stroke must do the same. **UNVERIFIED** that the system highlight "could not be restyled" |
| "Find hotels" uses `status/warning` | **Internal conflict** | TOKENS restricts warning to warnings |
| Keyboard: arrow keys move through stops | Agrees | [Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards) |
| TripRouteMap: nothing floats over the map | Agrees | — |
| ExploreLightPanel: fades in, no slide, none with Reduce Motion | Agrees | [Accessibility, Motion](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| SearchHereControl: one system `.glass` capsule button in a container, over the list | Agrees | [Applying Liquid Glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views). It floats, so it is control-layer glass. Make sure it morphs (G32) |
| TimeScrubber: Mac 16 pt thumb in a 28 pt hit area; iOS 28 pt thumb in a 44 pt hit area | Agrees | [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| SkyRose: one VoiceOver element with a full spoken description | Agrees | [VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover); consider an audio graph for data ([Charts](https://developer.apple.com/design/human-interface-guidelines/charts)) |
| Cross-cutting 1: every score paired with its window in one unit | Agrees | Not colour alone |
| Cross-cutting 2: no weather is one banner, never a low score | Agrees | — |
| Cross-cutting 3: the unit is the whole rating; a legend explains colours | Agrees | Number plus symbol plus colour |
| Cross-cutting 4: coral restraint | Agrees | [Color](https://developer.apple.com/design/human-interface-guidelines/color) |
| Cross-cutting 5: warnings violet with icon; failure raspberry with icon and words; no green | Agrees | [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| Cross-cutting 6: "Sample data" once per screen | No Apple rule | — |
| Cross-cutting 7: source wherever weather appears; attribution in Settings | Partly **UNVERIFIED** | Apple's WeatherKit attribution rules are not checked here. Apple Maps attribution must stay on the map (G36) |
| Cross-cutting 8: confidence shown; low confidence fades (85 %, outlook 80 % / 60 %) | **Contradicts** | Fade alone ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)) |
| Cross-cutting 9: times are the spot's own and monospaced | Agrees | T3 (Iter's standard) |
| Cross-cutting 10: system chrome stays system | Agrees | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| Cross-cutting 11: never reorder or change a plan automatically; every edit undoable | No Apple rule | Consistent with user control |
| Cross-cutting 12: model's words labelled | No Apple rule | Good practice |

### 5.4 `Design/HIERARCHY.md`

| Rule | Verdict | Apple source and note |
|---|---|---|
| Five type levels, nothing else | Agrees, stricter | [Typography](https://developer.apple.com/design/human-interface-guidelines/typography) (text styles convey hierarchy) |
| "Sizes are the macOS defaults of the text style (Dynamic Type still applies)" | **Contradicts** as written | macOS does not support Dynamic Type; iOS sizes differ (body 17, not 13) ([Typography](https://developer.apple.com/design/human-interface-guidelines/typography)). State sizes per platform |
| One quiet style for metadata; primary versus secondary by weight and colour together | Agrees | [Typography](https://developer.apple.com/design/human-interface-guidelines/typography) |
| Module titles: subheadline semibold, secondary, leading symbol, no upper-casing | Agrees | Title-style ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)) |
| 8 pt spacing grid; 16 pt insets; lanes; first-baseline alignment | No Apple rule; agrees in spirit | Alignment and indentation convey hierarchy ([Layout](https://developer.apple.com/design/human-interface-guidelines/layout)) |
| Row heights: single 32, double 48, minimum | Agrees on Mac; **contradicts** on iOS for tappable rows | 44 pt default target on iOS ([Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)). Lists also got taller rows in 26 ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)) |
| Section header: one treatment, 8 below, 24 above | Agrees | — |
| Module card: one subject, one strong fact, radius 12, padding 16, no border | Agrees in content; radius see TOKENS | — |
| Dividers or whitespace, not both; no decorative borders | Agrees, stricter | [WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/) (hierarchy through layout and grouping, not extra borders) |
| Selection is a fill, and on the map scale plus shadow; never a coral outline round a callout | Partly **contradicts** on the map | HIG Maps: show selection with "an outline and color variation" ([Maps](https://developer.apple.com/design/human-interface-guidelines/maps)). Scale alone also weakens under Reduce Motion. Add a colour or outline change on the selected pin (it can be ink, not coral) |
| `text/tertiary` never carries information | Agrees, stricter | — |
| Light ramp only inside the event unit and pin dot | Agrees | — |
| Coral marks only what acts or is selected | Agrees | [Color](https://developer.apple.com/design/human-interface-guidelines/color) |
| Standard controls in default styles; tabs as full-width equal segmented control (Mac `FullWidthSegmentedPicker` wraps `NSSegmentedControl`) | Agrees | [Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls) (consistent segment widths). On macOS 27, `NSSegmentedControl.role` exists. Its design meaning was not checked (**UNVERIFIED**) |

### 5.5 Decisions this raises for the owner (not decided here)

1. **The private Mac glass variant** (`_variant = 17`). Either replace it with public `NSGlassEffectView` (`.regular`) or the system sidebar and inspector, or accept the risk in writing. G4 says MUST for the rebuild.
2. **The iPhone tab bar inside the sheet** (D6): it collapses at peek. Options:
   - Accept it as a Maps-like exception and record it.
   - Keep all tabs visible at peek.
   - Drop the tab bar for a single sheet with search, plus section switching in the sheet (UNVERIFIED that this is how Maps does it).
3. **Dark-mode score chip contrast** and the **fixed-size chip text**: both fail Apple's minimums today.
4. **Hard-coded measured radii** against concentric shapes.

---

## 6. Review checklist

Answer yes or no against a rendered screen or a screen spec. Any "no" on a MUST-backed item fails the screen.

**Glass**
1. Is every glass surface a control or navigation element floating above content (no glass rows, cards, chips or text blocks)? (G1)
2. Are there at most two custom glass clusters on the screen? (G2)
3. Is there no custom background, colour band or blur behind system bars, sheets or popovers? (G3)
4. Is all glass public API (no private variants)? (G4)
5. Is there no glass on top of glass (no glass capsule in a glass sidebar, card or sheet)? (G5)
6. Do neighbouring custom glass pieces share one container and match in brightness? (G6)
7. Is text-bearing glass the regular variant? (G7)
8. Is clear glass used only over photos or imagery, with a dim behind it, and never over the map? (G8)
9. Is at most one control tinted, with the colour on its background, not its glyph? (G9)
10. Are bar glyphs monochrome over the colourful map and ramp? (G10)
11. Are nested corners concentric (no pinched or flared inner corners)? (G12)

**Layout**
12. Are there three or fewer toolbar groups, with no text and symbol sharing one background? (G14)
13. Is there at most one prominent bar action, on the trailing side? (G15)
14. (Mac) Is every toolbar command also in the menu bar with a shortcut? (G16)
15. Is the tab bar used only to navigate, with every tab reachable and none hidden or disabled? (G19, G20)
16. Does content run under the sidebar and inspector, with nothing important at the bottom of a sidebar or Mac window? (G24, G25)
17. Are sheets system sheets with a grabber, system detents, no custom background, and correct Cancel and Done placement? (G26, G27)
18. Does the layout follow the size class, with iPad compact width using the iPhone layout? (§2.3)
19. Does the Mac window work at 761 × 600 with no clipped column and sensible overflow? (§2.4, G18)

**Type**
20. Is all text in system text styles, with no text below 11 pt (iOS) or 10 pt (Mac)? (T1, T2)
21. At AX5 (iOS), does nothing clip, overlap or truncate in a scrolling region? (T1, A3)
22. Do all times, durations, distances, scores and countdowns use tabular digits? (T3)
23. Does each module have exactly one display-size number? (T4)
24. Are section headers title-style, never forced capitals? (T6)
25. Does the screen survive double-length pseudo-language and right-to-left? (A3)

**Colour**
26. Is body-size text at least 4.5:1 and large or bold text at least 3:1, in light and dark? (C1)
27. Does every state survive greyscale and Differentiate Without Colour (score, status, tight leg, confidence)? (C2)
28. Is low confidence shown by a mark or word, not only by fading? (C2)
29. Do custom colours switch to high-contrast variants under Increase Contrast? (G11, C3)
30. Is coral used only for the one action, selection, route and sun, never a score or status? (C4, TOKENS)
31. Do widgets keep their key number in the tinted and clear appearances? (C3)

**Motion**
32. Does glass appear and disappear by morphing or materialising, never a flat fade? (G32)
33. Under Reduce Motion, do camera flights, morphs and count-ups become fades or instant changes? (G33)
34. Does sheet and popover motion start from the control that opened it? (G28)
35. Can every animation be interrupted, with no waiting for it to finish? ([Motion](https://developer.apple.com/design/human-interface-guidelines/motion))
36. Under Reduce Bright Effects, is there no custom shimmer or flash? (G37)

**Accessibility**
37. Are iOS targets at least 44 × 44 pt and Mac targets at least 28 × 28 pt, or justified at the minimum? (A1)
38. Does VoiceOver read every icon with a name and every score chip as one sentence? (A2)
39. Do headings have the header trait and follow reading order? (A2)
40. Under Reduce Transparency, does every custom translucent surface turn opaque? (G37)
41. Is the screen readable with the Liquid Glass setting at both ends (Clear and Tinted, or ultraclear and fully tinted on 27)? (G37)
42. Do charts (timeline, rose) have a spoken summary? (A2)

**Map**
43. Is the map interactive everywhere it appears, with nothing non-interactive permanently over it? (§2.1)
44. Is every map control legible over city, desert, snow (satellite) and night? (G34)
45. Is the selected pin distinct by outline or colour, not by scale alone? (§2.1, HIERARCHY)
46. Do overlapping pins cluster and expand on zoom? (§2.1)
47. Are the Apple Maps logo and legal link visible above the sheet's lowest resting position? (G36)
48. Is the selected spot never under the sheet or a control at any detent? (G35)

**Density of detail**
49. Does each row read like a departure-board line: one subject, one time, one score, aligned across rows? (§4.3 #8)
50. Does every number show its source and age, or have one tap to it? (§4.3 #11, #13)
51. Are changed values shown as deltas against the plan, in words, not colour alone? (§4.3 #6)
52. Does the small sheet detent show only the current phase's single most important line? (§4.3 #7)
53. Is a tight or impossible leg flagged in words with its arithmetic one tap away? (§4.3 #2)
54. Is there a countdown to the next leave-by or light window wherever time is the question? (§4.3 #3)
55. Is nothing copied from Flighty: name, artwork, copy, hues or one-to-one layout? (§4.4)

---

## 7. UNVERIFIED items

1. Whether the 27.0.1–27.2.1 point releases changed Liquid Glass (no Apple source found).
2. That the 26.1 Liquid Glass setting is "Clear/Tinted" (Apple confirms a setting exists; the 26.1 detail is from MacRumors).
3. macOS 27 sidebar changes reported by press (sidebars reaching the window edge, icon colour). Only the icon-colour change is confirmed (HIG Sidebars, June 2026).
4. Anything about how Apple's Maps app looks or behaves on iOS 27, iPadOS 27 or macOS 27 (no apps were launched): the persistent sheet, the iPad leading panel, the search position.
5. Calling satellite imagery "not media" for the clear variant (G8).
6. A WWDC26 design session on Liquid Glass: none was found; the 27 changes come from Apple's update pages, the SDK and apple.com.
7. Tabular digits as an Apple rule (T3 is Iter's standard).
8. New York in a native SwiftUI Mac app (T5).
9. Whether `HSplitView` gets the Liquid Glass split-view treatment.
10. Exact focus-ring guidance; WeatherKit attribution rules; HIG writing-style rules.
11. Flighty visuals that only screenshots show (exact type sizes, colours, layouts in 2026). The MacStories layout description is from about 2019.
12. Whether the system sheet already gives a haptic at each detent (§4.3 #16).
13. The share of Iter users still on 26 (the cost of raising the floor).
14. `visibilityPriority` declares macOS 26.1 but is absent from the 26.5 SDK. That it runs on macOS 26.1 when built with Xcode 27 is from the declaration only, not tested.
15. How Iter's pins and controls behave on a touch-display Mac.

---

## Appendix A. API declarations (quoted from the SDK)

From `iPhoneOS27.2.sdk` SwiftUI and SwiftUICore `.swiftinterface` (namespace prefixes trimmed), `MacOSX27.2.sdk` AppKit headers, and `_MapKit_SwiftUI`. The availability line is the declaration's own or its enclosing extension's. "In 26.5 SDK" was checked against `MacOSX26.5.sdk` for the 27-era items.

**Glass**
- `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) @available(visionOS, unavailable)` `func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `struct Glass : Equatable, Sendable` with `static var regular: Glass`, `static var clear: Glass`, `static var identity: Glass`, `func tint(_ color: Color?) -> Glass`, `func interactive(_ isEnabled: Bool = true) -> Glass` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `struct GlassEffectContainer<Content> : View where Content : View` with `init(spacing: CGFloat? = nil, @ContentBuilder content: () -> Content)` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `func glassEffectID(_ id: (some (Hashable & Sendable))?, in namespace: Namespace.ID) -> some View` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `func glassEffectUnion(id: (some (Hashable & Sendable))?, namespace: Namespace.ID) -> some View` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `func glassEffectTransition(_ transition: GlassEffectTransition) -> some View`; `struct GlassEffectTransition : Sendable` with `static var matchedGeometry`, `static var materialize`, `static var identity` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `struct GlassButtonStyle : PrimitiveButtonStyle` with `init()` and `@available(iOS 26.1, macOS 26.1, tvOS 26.1, watchOS 26.1, *) init(_ glass: Glass)`; `static var glass: GlassButtonStyle` [26.0; `init(_:)` 26.1]
- `@available(iOS 26.0, macOS 26.0, …)` `struct GlassProminentButtonStyle : PrimitiveButtonStyle` [26.0]
- AppKit: `API_AVAILABLE(macos(26.0)) @interface NSGlassEffectView : NSView` with `contentView`, `cornerRadius`, `tintColor`, `style` (`NSGlassEffectViewStyleRegular`, `NSGlassEffectViewStyleClear`); `@property BOOL effectIsInteractive API_AVAILABLE(macos(27.0));` [26.0; interactive 27+]
- AppKit: `API_AVAILABLE(macos(26.0)) @interface NSGlassEffectContainerView : NSView` with `contentView`, `spacing` [26.0]
- AppKit: `NSBezelStyleGlass API_AVAILABLE(macos(26.0)) = 16` [26.0]

**Shapes**
- `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)` `struct ConcentricRectangle : Shape, Animatable` with `init()`, `init(corners: Edge.Corner.Style, isUniform: Bool = false)` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `extension Shape where Self == ConcentricRectangle { static func rect(corners: Edge.Corner.Style, isUniform: Bool = false) -> Self }`; `Edge.Corner.Style.concentric` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `func containerShape(_ shape: some RoundedRectangularShape) -> some View` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `func containerCornerOffset(_ edges: Edge.Set, sizeToFit: Bool = false) -> some View` [26.0]
- `@available(anyAppleOS 27.0, *)` `extension GeometryProxy { var concentricCornerRadii: RectangleCornerRadii? }` [27+] (absent from 26.5 SDK)
- AppKit: `API_AVAILABLE(macos(27.0)) @interface NSViewCornerConfiguration : NSObject` [27+]
- `@available(iOS 17.0, macOS 14.0, …)` `ControlSize.extraLarge`; `@available(iOS 15.0, macOS 12.0, …)` `func buttonBorderShape(_ shape: ButtonBorderShape) -> some View`
- AppKit: `@property BOOL prefersCompactControlSizeMetrics API_AVAILABLE(macos(26.0));` (NSView)

**Toolbars**
- `@available(iOS 26.0, macOS 26.0, *)` `struct ToolbarSpacer : ToolbarContent, CustomizableToolbarContent`; `SpacerSizing.fixed`, `.flexible` [26.0]
- `@available(iOS 26.0, macOS 26.0, *)` `extension ToolbarContent { func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent }` [26.0]
- `@available(iOS 26.4, macOS 15.0, tvOS 27.2, watchOS 27.2, visionOS 26.4, *)` `extension ToolbarContent { func hidden(_ hidden: Bool = true) -> some ToolbarContent }` [iOS 26.4]
- `@available(iOS 27.0, macOS 26.1, watchOS 27.0, tvOS 27.0, visionOS 27.0, *)` `extension ToolbarContent { func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent }` [iOS 27+; macOS 26.1, not in 26.5 SDK]
- `@available(iOS 27.0, visionOS 27.0, *) @available(macOS, unavailable)` `func toolbarOverflowMenu<C>(@ContentBuilder content: () -> C) -> some View`; `static let topBarPinnedTrailing: ToolbarItemPlacement` [27+]
- `@available(anyAppleOS 27.0, *)` `func toolbarMinimizationBehavior(_ behavior: ToolbarMinimizationBehavior, for bars: ToolbarPlacement...) -> some View`; `ToolbarMinimizationBehavior.onScrollDown`, `.onScrollUp` (macOS unavailable) [27+]
- `@available(iOS 27.2, *)` `func toolbarTitleAlignment(_ alignment: ToolbarTitleAlignment) -> some View` [27.2+]
- `@available(iOS 18.0, macOS 15.0, …)` `func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View`
- AppKit: `NSToolbarItem.Style` (`NSToolbarItemStylePlain`, `NSToolbarItemStyleProminent`) `API_AVAILABLE(macos(26.0), ios(26.0))`; `@property (nullable, copy) NSColor* backgroundTintColor API_AVAILABLE(macos(26.0));`

**Tab views**
- `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)` `func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View`; `TabBarMinimizeBehavior.automatic`; `@available(iOS 26.0, *) @available(macOS, unavailable)` `.onScrollDown`, `.onScrollUp`, `.never` [iOS 26]
- `@available(iOS 26.0, *) @available(macOS, unavailable)` `func tabViewBottomAccessory<Content>(@ContentBuilder content: () -> Content) -> some View` [iOS 26]
- `@available(iOS 26.1, *) @available(macOS, unavailable)` `func tabViewBottomAccessory<Content>(isEnabled: Bool, @ContentBuilder content: () -> Content) -> some View` [iOS 26.1]
- `@available(iOS 26.0, macOS 26.0, …)` `enum TabViewBottomAccessoryPlacement { case inline, expanded }`; `var tabViewBottomAccessoryPlacement: TabViewBottomAccessoryPlacement?` [26.0]
- `@available(iOS 18.0, macOS 15.0, …)` `TabRole.search`; `@available(anyAppleOS 27.0, *)` `static var prominent: TabRole` [27+]
- `@available(iOS 26.0, macOS 26.0, *)` `func tabViewSearchActivation(_ activation: TabSearchActivation) -> some View` [26.0]
- `@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, *)` `static var sidebarAdaptable: SidebarAdaptableTabViewStyle`; `@available(anyAppleOS 27.0, *)` `func defaultTabBarPlacement(_ defaultPlacement: AdaptableTabBarPlacement) -> some View` [27+]

**Sidebars, inspectors, search, scroll edges**
- `@available(iOS 16.0, macOS 13.0, …)` `struct NavigationSplitView<Sidebar, Content, Detail> : View`
- `@available(iOS 17.0, macOS 14.0, *)` `func inspector<V>(isPresented: Binding<Bool>, @ContentBuilder content: () -> V) -> some View`; `func inspectorColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View`
- `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)` `func backgroundExtensionEffect() -> some View`; `func backgroundExtensionEffect(isEnabled: Bool) -> some View` [26.0]
- AppKit: `API_AVAILABLE(macos(26.0)) @interface NSBackgroundExtensionView : NSView`; `NSSplitViewItem` `@property BOOL automaticallyAdjustsSafeAreaInsets API_AVAILABLE(macos(26.0));`
- `func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: Text? = nil) -> some View` (iOS 15 / macOS 12); `SearchFieldPlacement.sidebar` (`@available(iOS 15.0, macOS 12.0, *)`)
- `@available(iOS 26.0, macOS 26.0, …)` `func searchToolbarBehavior(_ behavior: SearchToolbarBehavior) -> some View`; `@available(iOS 26.0, visionOS 26.0, *) @available(macOS, unavailable)` `static var minimize: SearchToolbarBehavior` [iOS 26]
- `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)` `func scrollEdgeEffectStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) -> some View`; `func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View`; `struct ScrollEdgeEffectStyle` with `.automatic`, `.hard`, `.soft` [26.0]
- `@available(iOS 26.0, macOS 26.0, …)` `func safeAreaBar(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ContentBuilder content: () -> some View) -> some View` [26.0]

**Sheets and transitions**
- `@available(iOS 16.0, macOS 13.0, …)` `func presentationDetents(_ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> some View`; `func presentationDragIndicator(_ visibility: Visibility) -> some View`
- `@available(iOS 16.4, macOS 13.3, …)` `func presentationBackgroundInteraction(_ interaction: PresentationBackgroundInteraction) -> some View`; `static func enabled(upThrough detent: PresentationDetent) -> PresentationBackgroundInteraction`
- `@available(iOS 15.0, macOS 12.0, …)` `func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View`
- `@available(anyAppleOS 27.0, *)` `func presentationPlacement(_ placement: PresentationPlacement) -> some View`; `PresentationPlacement.leading`, `.center`, `.trailing` (macOS unavailable) [27+]
- `@available(iOS 18.0, macOS 15.0, …)` `func matchedTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some View`; `func navigationTransition(_ style: some NavigationTransition) -> some View`
- `@available(iOS 18.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) @available(macOS, unavailable)` `static func zoom(sourceID: some Hashable, in namespace: Namespace.ID) -> ZoomNavigationTransition`
- `@available(iOS 27.0, watchOS 27.0, tvOS 27.0, visionOS 27.0, *) @available(macOS, unavailable)` `static var crossFade: CrossFadeNavigationTransition` [27+]

**Accessibility, type, layout**
- `@available(iOS 13.0, macOS 10.15, …)` `EnvironmentValues`: `var accessibilityReduceTransparency: Bool`, `var accessibilityReduceMotion: Bool`, `var colorSchemeContrast: ColorSchemeContrast`, `var accessibilityDifferentiateWithoutColor: Bool`
- `@available(iOS 26.4, macOS 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)` `var accessibilityReduceHighlightingEffects: Bool` ("Reduce Bright Effects"); `var accessibilityPrefersCrossFadeTransitions: Bool` [26.4]
- `@available(iOS 15.0, macOS 12.0, …)` `func monospacedDigit() -> some View`; `@available(iOS 13.0, macOS 10.15, …)` `func monospacedDigit() -> Font`
- `func contentTransition(_ transition: ContentTransition) -> some View` (iOS 16 / macOS 13); `static func numericText(countsDown: Bool = false) -> ContentTransition`
- `func dynamicTypeSize<T>(_ range: T) -> some View where T : RangeExpression, T.Bound == DynamicTypeSize`
- `@available(iOS 16.0, macOS 13.0, …)` `struct ViewThatFits<Content> : View`
- `@available(iOS 14.0, macOS 11.0, …)` `func accessibilityAddTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Self, AccessibilityAttachmentModifier>`
- WidgetKit: `@available(iOS 16.0, watchOS 9.0, macOS 13.0, visionOS 26.0, *)` `func widgetAccentable(_ accentable: Bool = true) -> some View`

**MapKit for SwiftUI**
- `@available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *)` `static func standard(elevation: MapStyle.Elevation = .automatic, emphasis: MapStyle.StandardEmphasis = .automatic, pointsOfInterest: PointOfInterestCategories = .all, showsTraffic: Bool = false) -> MapStyle`; `static func imagery(elevation:)`; `static func hybrid(elevation:pointsOfInterest:showsTraffic:)`
- `@available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *)` `func mapControls(@ViewBuilder _ content: () -> some View) -> some View`; `func mapControlVisibility(_ visibility: Visibility) -> some View`; `struct MapUserLocationButton`, `struct MapCompass`; `@available(iOS 17.0, macOS 14.0, tvOS 17.0, *)` `struct MapScaleView`, `struct MapPitchToggle`
- `@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)` `func mapItemDetailSelectionAccessory(_ style: MapItemDetailSelectionAccessoryStyle? = .automatic) -> some MapContent`; `func mapItemDetailSheet(item: Binding<MKMapItem?>, displaysMap: Bool = true) -> some View`; `func mapItemDetailPopover(item: Binding<MKMapItem?>, displaysMap: Bool = true, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds)) -> some View`

## Appendix B. Sources

Apple, design and documentation (all read 6 Dec 2026):
- HIG pages, all at `https://developer.apple.com/design/human-interface-guidelines/` plus the page name: [materials](https://developer.apple.com/design/human-interface-guidelines/materials), [color](https://developer.apple.com/design/human-interface-guidelines/color), [layout](https://developer.apple.com/design/human-interface-guidelines/layout), [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [tab-bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars), [sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars), [sheets](https://developer.apple.com/design/human-interface-guidelines/sheets), [search-fields](https://developer.apple.com/design/human-interface-guidelines/search-fields), [maps](https://developer.apple.com/design/human-interface-guidelines/maps), [typography](https://developer.apple.com/design/human-interface-guidelines/typography), [sf-symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols), [motion](https://developer.apple.com/design/human-interface-guidelines/motion), [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [voiceover](https://developer.apple.com/design/human-interface-guidelines/voiceover), [live-activities](https://developer.apple.com/design/human-interface-guidelines/live-activities), [widgets](https://developer.apple.com/design/human-interface-guidelines/widgets), [designing-for-macos](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos), [designing-for-ios](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios), [designing-for-ipados](https://developer.apple.com/design/human-interface-guidelines/designing-for-ipados), [buttons](https://developer.apple.com/design/human-interface-guidelines/buttons), [split-views](https://developer.apple.com/design/human-interface-guidelines/split-views), [windows](https://developer.apple.com/design/human-interface-guidelines/windows), [scroll-views](https://developer.apple.com/design/human-interface-guidelines/scroll-views), [menus](https://developer.apple.com/design/human-interface-guidelines/menus), [the-menu-bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), [keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards), [panels](https://developer.apple.com/design/human-interface-guidelines/panels), [segmented-controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls), [charts](https://developer.apple.com/design/human-interface-guidelines/charts), [app-icons](https://developer.apple.com/design/human-interface-guidelines/app-icons).
- [Liquid Glass overview](https://developer.apple.com/documentation/technologyoverviews/liquid-glass); [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass); [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views); [Glass.clear](https://developer.apple.com/documentation/swiftui/glass/clear); [ScrollEdgeEffectStyle](https://developer.apple.com/documentation/swiftui/scrolledgeeffectstyle); [backgroundExtensionEffect()](https://developer.apple.com/documentation/swiftui/view/backgroundextensioneffect()); [tabViewBottomAccessory(isEnabled:content:)](https://developer.apple.com/documentation/swiftui/view/tabviewbottomaccessory(isenabled:content:)); [TabRole.prominent](https://developer.apple.com/documentation/swiftui/tabrole/prominent); [PresentationPlacement](https://developer.apple.com/documentation/swiftui/presentationplacement); [ToolbarMinimizationBehavior](https://developer.apple.com/documentation/swiftui/toolbarminimizationbehavior); [accessibilityReduceHighlightingEffects](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducehighlightingeffects); [accessibilityReduceTransparency](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency); [UIDesignRequiresCompatibility](https://developer.apple.com/documentation/bundleresources/information-property-list/uidesignrequirescompatibility); [SwiftUI updates](https://developer.apple.com/documentation/updates/swiftui); [AppKit updates](https://developer.apple.com/documentation/updates/appkit); [NSGlassEffectView](https://developer.apple.com/documentation/appkit/nsglasseffectview); [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#software-requirements).
- WWDC25: [219 Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/); [356 Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356/); [323 Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/323/).
- [apple.com/os/ios](https://www.apple.com/os/ios/) (iOS 27 Liquid Glass slider and readability).
- Secondary: [MacRumors on iOS 26.1](https://www.macrumors.com/2025/10/20/ios-26-1-transparency-option-liquid-glass/); [TechCrunch, 8 Jun 2026](https://techcrunch.com/2026/06/08/apple-is-tweaking-its-controversial-liquid-glass-design).

Flighty: [flighty.com](https://flighty.com); [App Store listing](https://apps.apple.com/us/app/flighty-live-flight-tracker/id1358823008); [ADA 2023](https://developer.apple.com/design/awards/2023/); [Behind the Design: Flighty](https://developer.apple.com/news/?id=970ncww4); [Spotlight on: The Dynamic Island](https://developer.apple.com/news/?id=mis6swzt); [9to5Mac, 24 Oct 2022](https://9to5mac.com/2022/10/24/flighty-dynamic-island-iphone-live-activities/); [Flighty help: When to Leave](https://flighty.com/help/when-to-leave-for-airport); [Euronews, 12 Nov 2026](https://www.euronews.com/2026/11/12/when-should-you-leave-for-the-airport-this-app-can-tell-you-exactly-when); [Thrifty Traveler review](https://thriftytraveler.com/reviews/flighty-pro-app/); [MacStories review](https://www.macstories.net/reviews/flighty-a-pro-level-ios-app-for-frequent-travelers/).
