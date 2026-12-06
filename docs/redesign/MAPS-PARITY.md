# Maps parity: what Apple Maps does, what Iter can use, and what to build

Research for the Iter redesign. The owner's ask: "Rebuild with functionality that of the mac and ios maps app, supplement with design inspiration from Flighty. keep the original goals in sight, make it accurate, fast, full of details and liquid glass design standards from which youve gleaned standards and best practices from Apple's Human Interface Guidelines."

This file covers Apple Maps and MapKit only. Flighty patterns are in [Design/IOS-REFERENCE.md](../../Design/IOS-REFERENCE.md) and the glass rules are in [Design/GLASS-RULES.md](../../Design/GLASS-RULES.md).

Written 6 December 2026. Research only: no source code was changed.

## How to read this

**Which OS versions.** This Mac runs macOS 27.2.1 (build 26B131). `Xcode.app` is 27.2, with the `MacOSX27.2.sdk` and `iPhoneOS27.2.sdk` SDKs (`Xcode-beta.app` is 27.0). Iter's deployment targets are macOS 26.0 and iOS 26.0 (`project.yml` line 21, `project-ios.yml` lines 33, 69 and 90). With the lead's agreement:
- **The Maps app** is described as it ships now, on macOS 27 and iOS 27, because that is the Maps the owner uses. Where 26 differs, it says so.
- **The API columns** treat 26.0 as Iter's floor. An API marked **27+** is above Iter's deployment target and can only be used behind `if #available(iOS 27, macOS 27, *)`.
- §6 lists what raising the floor to 27 would buy. That decision belongs to the owner.

**Evidence tags.**

| Tag | Meaning |
|---|---|
| **SDK** | Read from the 27.2 SDK on this Mac (`.swiftinterface` or ObjC header). The declaration is quoted in §7. |
| **Apple** | Read from an Apple page. The URL is given beside the claim. |
| **EST** | My estimate, for example a size or detent height. Measure it before you build to it. |
| **UNVERIFIED** | I could not confirm it from an Apple page or the SDK. It is from memory or a non-Apple source, which is named. |

**Where the SDK files are.**

| What | Path |
|---|---|
| iOS SwiftUI MapKit | `/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS27.2.sdk/System/Library/Frameworks/_MapKit_SwiftUI.framework/Modules/_MapKit_SwiftUI.swiftmodule/arm64e-apple-ios.swiftinterface` |
| Mac SwiftUI MapKit | `…/MacOSX27.2.sdk/System/Library/Frameworks/_MapKit_SwiftUI.framework/Versions/A/Modules/_MapKit_SwiftUI.swiftmodule/arm64e-apple-macos.swiftinterface` |
| MapKit ObjC headers | `…/MapKit.framework/Headers/*.h` |
| GeoToolbox | `…/GeoToolbox.framework/Modules/GeoToolbox.swiftmodule/` |
| App Intents (for the Maps schemas) | `…/AppIntents.framework` |

---

## 1. Anatomy of Maps as it ships now

### 1.1 iPhone (iOS 27)

**Map canvas**
- The map fills the screen, and everything else floats over it.
- **Map views:** Explore, Driving, Transit and Satellite. "In select cities, Maps provides enhanced detail for elevation, roads, trees, buildings, landmarks, and more." (Apple, [Set up Maps on iPhone](https://support.apple.com/guide/iphone/set-up-maps-iph10d7bdf26/ios))
- **Interactive globe.** Zoomed far out, the map becomes a globe (Apple, [apple.com/maps](https://www.apple.com/maps/)).

**Map controls, top right**
- **Map Modes button.** "The button at the right of a map indicates if the current map is for exploring, driving, riding transit, or in satellite view." Tapping it opens a chooser that you dismiss with Close. (Apple, [Set up Maps](https://support.apple.com/guide/iphone/set-up-maps-iph10d7bdf26/ios))
- **Location button.** It has three states: Tracking Off, then Tracking On (north up), then Tracking On With Heading. Tapping Tracking On With Heading, or the Compass, returns to north up. (Apple, same page)
- **Compass.** It appears after you rotate the map; tapping it resets to north (Apple, [Explore maps with immersive views](https://support.apple.com/guide/iphone/explore-maps-with-immersive-views-ipha937272d1/ios)).
- **2D/3D button.** "To switch to 3D, tap 3D. To return to a flat map, tap 2D." (Apple, same page) You can also tilt by dragging two fingers up or down, or swiping up with two fingers.
- **Look Around button.** It sits "near the bottom of a map", only where imagery exists (Apple, same page).
- **Weather icon.** It appears once you zoom in far enough. It shows current conditions and, in some regions, the air quality index. Touch and hold it for the hourly forecast; tapping that opens Weather. (Apple, [Get weather info](https://support.apple.com/guide/iphone/get-weather-info-iphbe0a968ca/ios)) Which corner it sits in is not stated: on device it is the bottom trailing corner above the sheet (UNVERIFIED).
- **Exact layout UNVERIFIED.** The controls form a vertical glass stack at the top right. The order (Map Modes above Location) and the 3D button sharing the stack are from memory. Apple's pages give only "at the right of a map".

**Search surface (the sheet)**
- One persistent sheet floats over the map and holds the search field. Below the field are **Find Nearby** categories (for example Restaurants and Grocery Stores) and guides (Apple, [Get started with Maps](https://support.apple.com/guide/iphone/get-started-with-maps-iph6ef6ef377/ios) and [Find nearby](https://support.apple.com/guide/iphone/find-nearby-attractions-restaurants-services-iphbaf51b2c0/ios)).
- **Places** (the collection the iOS 18 era called "Library") is reached from the sheet. Pinned places "appear as a row of icons in your Places when you open the Maps app". (Apple, [Mark a location with a pin](https://support.apple.com/guide/iphone/mark-a-location-with-a-pin-iphfa7286b57/ios) and [Add places and notes](https://support.apple.com/guide/iphone/add-places-and-notes-to-your-places-iph6838243e8/ios))
- **Your picture or initials** opens account items such as **Offline Maps** (Apple, [Download offline maps](https://support.apple.com/guide/iphone/download-offline-maps-iphcfb5f5bc6/ios)). It sits beside the search field (UNVERIFIED).
- **iOS 27 additions.** In select US cities you can search "Local Lists" and get collections "based on what people view, share, and interact with most" (Apple, [Find nearby](https://support.apple.com/guide/iphone/find-nearby-attractions-restaurants-services-iphbaf51b2c0/ios)). Non-Apple sources add "Trending Restaurants" and more "Suggested Places" on the search screen (UNVERIFIED by Apple: [MacRumors iOS 27 Maps guide](https://www.macrumors.com/guide/ios-27-maps/), [9to5Mac, 29 July 2026](https://9to5mac.com/2026/07/29/apple-maps-in-ios-27-makes-my-favorite-recent-feature-even-better/)).

**Sheet detents (all EST)**
- *Collapsed:* the search field row only, at about 80–100 pt above the home indicator.
- *Medium:* the system `.medium`, which is "about half of the fully expanded height" (Apple, [HIG Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)).
- *Large:* full height, with the map still peeking at the top.
- The map stays interactive behind the sheet at the collapsed and medium detents (UNVERIFIED that it stays interactive at medium).
- On iOS 26 and 27 the sheet uses Liquid Glass and its corners follow the display corners (UNVERIFIED).

**Place card**
- Tapping a place (a city, landmark, pin or search result) opens its place card, which takes over the same sheet.
- At the top: Directions, and a **More** button for Add to Places, Add to Guides and Add to Contacts.
- Scrolling down shows the address, phone, website, customer reviews "and more". Some places have App Clip buttons.
- (Apple, [Get information about places](https://support.apple.com/guide/iphone/get-information-about-places-iph8c9c2528b/ios))
- **Share** sits "at the top of the card" for a dropped pin (Apple, [Mark a location with a pin](https://support.apple.com/guide/iphone/mark-a-location-with-a-pin-iphfa7286b57/ios)).
- A dropped-pin card offers directions, a download of the surrounding area, and Move. "Only one pin appears at a time, unless you save them." (Apple, same page)
- Per apple.com, place cards carry hours, photos and payment types (Apple, [apple.com/maps](https://www.apple.com/maps/); that page reads as older than iOS 27).

**Directions, the route card and navigation**
- **Get directions:** tap Plan or Directions, choose Driving, Walking, Transit or Cycling, then tap Go. Several route options show, each with time and distance, and route colour shows traffic. (Apple, [Get started](https://support.apple.com/guide/iphone/get-started-with-maps-iph6ef6ef377/ios) and [Get driving directions](https://support.apple.com/guide/iphone/get-driving-directions-ipha84a94043/ios))
- **Options** sits below Directions. It holds Avoid (tolls, highways) and "Leave at" or "Arrive by" with a date and time. "The estimated travel time may change based on predicted traffic." (Apple, [Get driving directions](https://support.apple.com/guide/iphone/get-driving-directions-ipha84a94043/ios))
- **Stops:** "You can add up to 14 stops along your route." You reorder them by dragging the reorder handle and delete them by swiping left. Add Stop also appears on place cards. (Apple, [Change or add stops](https://support.apple.com/guide/iphone/change-or-add-stops-to-your-route-iph837d13d03/ios))
- **During navigation:** an Overview Mode button and a Turn-by-Turn Mode button. Tapping the route card lists the upcoming turns and has Share at the bottom. (Apple, [View a route overview](https://support.apple.com/guide/iphone/view-a-route-overview-or-a-list-of-turns-iph1b3553719/ios))
- **Share ETA** works for driving, cycling and walking and updates automatically "if there are major delays". Contacts on a pinned place get it automatically when you start navigation there. (Apple, [Share your ETA](https://support.apple.com/guide/iphone/share-your-estimated-time-of-arrival-iph65c86df8c/ios))

**Other surfaces**
- **Custom routes and hikes:** "customize a walking path to plan a hike". In US national parks you can filter hikes by length, elevation and route type. Routes show "distance, elevation profile, estimated time" and can be saved for offline use with notes. (Apple, [Save walks or hikes](https://support.apple.com/guide/iphone/save-walks-or-hikes-iph3d7ebd491/ios))
- **Offline maps:** described under §2.
- **Visited Places and Preferred Routes** ("Your route") are settings under Location Services (Apple, [Set up Maps](https://support.apple.com/guide/iphone/set-up-maps-iph10d7bdf26/ios)).

### 1.2 iPad (iPadOS 27)

- **Search panel at the top leading corner.** "The search field is in the top left, with results from a search query listed below." Another caption reads: "On the left is the search field, categories for nearby services, City Guides, and recommended guides." (Apple, [Get information about places on iPad](https://support.apple.com/guide/ipad/get-information-about-places-ipad58171d60/ipados) and [Get started with Maps on iPad](https://support.apple.com/guide/ipad/get-started-with-maps-ipadd541a6af/ipados))
- **The panel is a floating card, not a docked sidebar** (UNVERIFIED). It resizes vertically like the iPhone sheet. Older iPad guides spoke of "lengthen or shorten the search card"; the current page could not be read.
- **Panel width (EST):** about 320–375 pt in full-screen landscape. In compact width the iPad uses the iPhone sheet (UNVERIFIED).
- **3D:** "Tap 3D near the top right." (Apple, [Explore maps with immersive views on iPad](https://support.apple.com/guide/ipad/explore-maps-with-immersive-views-on-ipad-ipadddf3602e/ipados))
- **Look Around:** the button sits near the bottom of the map. The view opens above the map and has Enter Full Screen and Exit Full Screen buttons, plus Hide Labels. (Apple, same page)
- **Route options** show "a Steps button to see detailed directions" (Apple, [Use Maps on iPad](https://support.apple.com/guide/ipad/use-maps-ipad927bce1c/ipados)).
- **Mac to iPad hand-off.** You can plan a route on the Mac and send it with **File ▸ Share ▸ Send to [device]**. Handoff works from iPad to Mac. (Apple, same page)

### 1.3 Mac (macOS 27 "Golden Gate")

The Maps User Guide for Mac is labelled "for macOS 27" ([welcome page](https://support.apple.com/guide/maps/welcome/mac)).

**Window**
- A system sidebar on the leading side, with the map filling the rest of the window.
- **Show or hide the sidebar** with the Sidebar button or Control-Command-S (Apple, [Keyboard shortcuts](https://support.apple.com/guide/maps/keyboard-shortcuts-and-gestures-mps36380d1ed/mac)).

**Sidebar**
- **Search field at the top:** "Click the search field at the top of the sidebar." (Apple, [Search for locations](https://support.apple.com/guide/maps/search-for-locations-and-places-mps724f1a39a/mac))
- **Find Nearby** categories sit below it. Search results have "Search Nearby at the top of the search results". (Apple, same page)
- **Pinned** lists your pins. Each has an Info button for rename and Home, Work or School. (Apple, [Mark places with pins](https://support.apple.com/guide/maps/mark-places-with-pins-mps940f50a65/mac))
- **Saved Places:** "click Saved Places in the sidebar" (Apple, [Save places](https://support.apple.com/guide/maps/save-places-mpsa4871840a/mac)).
- **Guides**, and a **Routes** sidebar for saved custom routes (Apple, [Save walks or hikes on Mac](https://support.apple.com/guide/maps/save-walks-or-hikes-mps146bf6544/mac)).

**Map controls**
- **Map view button:** the Explore Map view button sits "near the top right of the map" (Apple, [Change the appearance](https://support.apple.com/guide/maps/change-the-appearance-of-your-maps-mpsaf9c43d8f/mac)).
- **Current Location button:** "near the top right of a map" (Apple, [Set up Maps on Mac](https://support.apple.com/guide/maps/set-up-maps-mps9e1cde143/mac)).
- **Zoom buttons:** "on the right side of the map" (Apple, [Change the appearance](https://support.apple.com/guide/maps/change-the-appearance-of-your-maps-mpsaf9c43d8f/mac)).
- **Compass:** you can drag it to rotate; clicking it returns to north (Apple, same page).
- **Tilt:** "move the slider along the right edge up and down" (Apple, [Explore immersive views](https://support.apple.com/guide/maps/explore-immersive-views-mps9a83e0730/mac)). The shortcuts page says "Use the 3D control near the top right".
- **Look Around:** "on the bottom left, click the Look Around button (or press Command-K)" (Apple, same page). It opens as a panel over the map, with full screen and Hide Labels.

**Place card**
- You click a location to open it. It offers directions, save to places or contacts, and report an issue, and you dismiss it with Close.
- To save, use "the Add button near the bottom of the place card". Notes are under More ▸ Add a Note. Pin is further down the card.
- (Apple, [Search for locations](https://support.apple.com/guide/maps/search-for-locations-and-places-mps724f1a39a/mac) and [Save places](https://support.apple.com/guide/maps/save-places-mpsa4871840a/mac))
- **Where it appears is UNVERIFIED.** On macOS 26 and 27 it is a floating card over the map, beside the sidebar. It is not a popover anchored to the pin.

**Pins and directions**
- **Drop a pin:** Control-click ▸ Mark Location. "You can have only one unsaved, marked location on the map at a time." (Apple, [Mark places with pins](https://support.apple.com/guide/maps/mark-places-with-pins-mps940f50a65/mac))
- **Directions:** "Click the blue Directions or Plan button." Options include Avoid ("tolls, highways, hills, busy roads, and stairs") and Leave At or Arrive By (driving or transit). Multiple stops work for driving, and alternate routes appear on the map. The Info button next to a route shows the steps, and Share sits at the bottom. (Apple, [Get directions on Mac](https://support.apple.com/guide/maps/get-directions-mps4d8a6bd2f/mac))

**Menus and settings**
- **View menu:** Explore, Driving, Transit and Satellite; Show Traffic; Show Labels; Show 3D Map (Apple, [Change the appearance](https://support.apple.com/guide/maps/change-the-appearance-of-your-maps-mpsaf9c43d8f/mac)).
- **File ▸ Share ▸ Send to [device]** (Apple, [Use Maps on iPad](https://support.apple.com/guide/ipad/use-maps-ipad927bce1c/ipados)).
- **Maps ▸ Settings:** Route Planner holds the preferred travel type and the avoid choices. General has "Use Large Labels" and "Always use light map appearance". (Apple, [Set up Maps on Mac](https://support.apple.com/guide/maps/set-up-maps-mps9e1cde143/mac) and [Change the appearance](https://support.apple.com/guide/maps/change-the-appearance-of-your-maps-mpsaf9c43d8f/mac))

**Keyboard shortcuts** (Apple, [Keyboard shortcuts and gestures in Maps on Mac](https://support.apple.com/guide/maps/keyboard-shortcuts-and-gestures-mps36380d1ed/mac)):

| Action | Keys |
|---|---|
| Current location | ⌘L |
| Zoom in / out | ⌘+ / ⌘− |
| Rotate | ⌥← / ⌥→ |
| North up | ⇧⌘↑ |
| Explore / Driving / Transit / Satellite | ⌘1 / ⌘2 / ⌘3 / ⌘4 |
| 3D map | ⌘D |
| Look Around | ⌘K |
| Directions | ⌘R |
| Drop pin at map centre | ⇧⌘D |
| Sidebar | ⌃⌘S |
| Zoom by mouse | double-click in, ⌥-double-click out |

### 1.4 How you move between surfaces (all platforms)

The model is one map and one stack of cards.
1. **Search** puts results on the map and in the list.
2. **Selecting** a result or pin opens its place card in the same surface. On iPhone that is the sheet; on iPad and Mac it is the panel or the card beside the sidebar.
3. **Directions** replaces the place card with the route planner. **Go** replaces that with navigation.
4. **Close or back** steps back down the stack.

The map never navigates away. It only re-frames to show what the top card is about. This summary is my reading of the guide pages cited above.

---

## 2. Feature table

Key to the columns:
- **API:** what a third-party app can call, with its minimum OS from the SDK. "27+" means above Iter's floor.
- **Rel.:** relevance to Iter. **core**, **nice** or **skip**.
- **Iter today:** has, partial or none, with the file. Paths are relative to `Packages/Iter/Sources/` unless they start with `Mac/`, `iOS/` or `Widgets/`.

### 2.1 Search, places and Library

| Feature | iPhone | iPad | Mac | Public API (min OS) | Rel. | Iter today | Limits |
|---|---|---|---|---|---|---|---|
| Typed search | Sheet field | Panel field | Sidebar field | `MKLocalSearch` + `MKLocalSearch.Request(naturalLanguageQuery:region:)`, `.resultTypes` `[.address, .pointOfInterest, .physicalFeature]` (physicalFeature iOS 18 / macOS 15), `.regionPriority = .required` (18/15), `.addressFilter` (18/15) | core | **partial**: `IterSourcesLive/Apple/MapKitPlaceSearch.swift` uses `[.pointOfInterest, .address]` and no `.physicalFeature`, which is the type that finds peaks, lakes and ranges | No published quota; throttled with `MKError.loadingThrottled` ([doc](https://developer.apple.com/documentation/mapkit/mkerror/code/loadingthrottled)) |
| Autocomplete as you type | Yes | Yes | Yes | `MKLocalSearchCompleter` (`queryFragment`, `region`, `resultTypes` incl. `.query`, `.physicalFeature` 18/15, `regionPriority`, `addressFilter`) + `MKLocalSearch.Request(completion:)` | core | **none**: `IterFeatures/Find/FindModel.swift` builds three local suggestions (Lookup, Ask, Feature) and calls no completer | The completer "waits a short amount of time for the query string to stabilize" ([doc](https://developer.apple.com/documentation/mapkit/mklocalsearchcompleter)), so feed it every keystroke. Completions carry no coordinates; resolve the chosen one with `MKLocalSearch` |
| Categories and nearby | Find Nearby chips under the field | Same | Same in sidebar | `MKLocalPointsOfInterestRequest(center:radius:)` / `(coordinateRegion:)` + `MKPointOfInterestFilter(including:)`; `MKPointsOfInterestRequestMaxRadius` | core | **partial**: `IterSourcesLive/Apple/MapKitPOIGazetteer.swift`; `POICategoryMapping.swift` maps beach, castle and viewpoint→`.scenicView` (27+) | Categories are mostly urban. Photographer-useful ones: `.scenicView`, `.restArea`, `.visitorCenter`, `.rangerStation`, `.picnicArea` (all **27+**, SDK); `.hiking`, `.nationalMonument`, `.landmark`, `.castle`, `.fortress` (18); `.nationalPark`, `.park`, `.beach`, `.campground` (13) |
| Place card content | Sheet | Panel | Card | `MKMapItem`: `name`, `phoneNumber`, `url`, `timeZone`, `pointOfInterestCategory`, `identifier` / `alternateIdentifiers` (18/15), `location`, `address`, `addressRepresentations` (26) | core | **has (custom)**: `IterScreens/Find/FindPlaceCard.swift`; `MapItemRecord` in `IterSourcesLive/Apple/MapKitSupport.swift` keeps the identifier | **MKMapItem exposes no ratings, reviews, photos, opening hours, price or payment types** (SDK, `MKMapItem.h`). Only the system detail views show hours and reviews. iOS 27's App Intents `MapsOperatingHoursEntity` and `MapsRating` are Siri schema names, not data access (§2.6). |
| System place detail | n/a | n/a | n/a | `.mapItemDetailSheet(item:displaysMap:)`, `.mapItemDetailPopover(item:…)` (iOS 18 / macOS 15); `MKMapItemDetailViewController(mapItem:displaysMap:)` (18/15) | nice | **none** | Private view hierarchy, "doesn't support subclassing" ([doc](https://developer.apple.com/documentation/mapkit/mkmapitemdetailviewcontroller)). It only knows Apple's data. A good "More from Apple Maps" for Apple POIs |
| Selection accessory (place card attached to a selected pin) | n/a | n/a | n/a | `MapContent.mapItemDetailSelectionAccessory(_:)` (18/15); `View.mapFeatureSelectionAccessory(_:)` (**iOS 18 only, not macOS**). Styles: `.automatic`, `.callout(.full / .compact)`, `.sheet`, `.caption`; UIKit/AppKit `MKSelectionAccessory.mapItemDetail(_:)` incl. `.openInMaps` | nice | **none** | "The system presents the full callout style place card in a popover style in iPadOS and macOS, and as a sheet in iOS" ([HIG Maps](https://developer.apple.com/design/human-interface-guidelines/maps)). Works only on content built from `MKMapItem`, so Iter's own spots get nothing |
| Tap an Apple POI on the base map | Yes | Yes | Yes | SwiftUI `Map(selection: Binding<MapFeature?>)` / `MapSelection<V>` + `.mapFeatureSelectionContent` (**iOS only**); UIKit `MKMapView.selectableMapFeatures` (**iOS only**) | nice | **none** | **macOS has no public way to make Apple's own POIs selectable**, in SwiftUI or AppKit (SDK: `API_UNAVAILABLE(macos)`). On Mac, Iter can only select its own annotations |
| Resolve a stored place later | n/a | n/a | n/a | `MKMapItemRequest(mapItemIdentifier:)` (18/15); `MKMapItemRequest(placeDescriptor:)` and `PlaceDescriptor(item:)` (26, GeoToolbox) | core | **partial**: the identifier is stored, but nothing re-fetches it | Place IDs "are designed to last as long as the place does" and "can be persisted and shared" ([WWDC24 10097](https://developer.apple.com/videos/play/wwdc2024/10097/)) |
| Library / Places | Places: pins, places, guides, routes | Same | Pinned and Saved Places in the sidebar | No access to the user's Maps Places, guides or pins. Apple says pins are end-to-end encrypted ([Mac Set up Maps](https://support.apple.com/guide/maps/set-up-maps-mps9e1cde143/mac)) | core (Iter's own) | **has (own)**: `IterScreens/Library/SavedPlaces.swift`, `AllTrips.swift`; `IterModel/Folder.swift` (one level, for trips or locations) | Build Library yourself; Iter's folders map to Maps' "custom guides" |
| Guides / collections | Your Guides, Favorites always present ([guide](https://support.apple.com/guide/iphone/organize-places-with-custom-guides-iph0a53d4d7f/ios)) | Same | Same | Hand-off only: `https://maps.apple.com/guides` (Unified Map URLs, iOS 18.4 / macOS 15.4) | nice | **partial**: Iter folders | No API to read or write the user's Maps guides |
| Notes on places | Private notes; adding one saves the place ([guide](https://support.apple.com/guide/iphone/add-places-and-notes-to-your-places-iph6838243e8/ios)) | Same | More ▸ Add a Note | None (own model) | core | **has**: `IterModel/Place.swift` `notes` | none |
| Pins (dropped) | Touch and hold; Move to refine; one unsaved pin at a time | Same | Control-click ▸ Mark Location | Own: `MapReader` + `MapProxy.convert(_:from:)` (17/14) | core | **has**: `IterScreens/Find/FindMapView.swift` Add Spot, Adjust Location (crosshair) and pin drag | none |
| Recents | Recent searches and directions; Delete recent directions ([TOC](https://support.apple.com/guide/iphone/get-started-with-maps-iph6ef6ef377/ios)) | Same | Review and clear search history | None (own) | core | **none** (no recents found in `IterFeatures`) | none |

### 2.2 Directions and routes

| Feature | iPhone | iPad | Mac | Public API (min OS) | Rel. | Iter today | Limits |
|---|---|---|---|---|---|---|---|
| Directions, several stops | Up to 14 stops | Same | "Repeat to add more stops" (driving) | `MKDirections.Request` has **one `source` and one `destination`**, with no waypoints even in the 27.2 SDK. Chain one request per leg. | core | **partial**: `IterSourcesLive/Apple/MapKitDirections.swift` does one leg per call; Build chains legs | One request per leg means N−1 requests for N stops, so count against throttling |
| Avoid options | Tolls, highways (+ hills, busy roads, stairs on Mac for the relevant modes) | Same | Same | `tollPreference`, `highwayPreference` = `.avoid` (iOS 16 / macOS 13); `MKRoute.hasTolls`, `hasHighways` | nice | **none** | No API for hills, busy roads, stairs or ferries |
| Alternates | Several routes, each with time and distance | Same | Shown on map | `requestsAlternateRoutes = true` → `MKDirections.Response.routes` | nice | **none**: `requestsAlternateRoutes = false` | none |
| Leave at / arrive by | Options ▸ Leave at / Arrive by | Same | Driving and transit | `departureDate` or `arrivalDate`; `MKETAResponse.expectedDepartureDate`, `expectedArrivalDate` | core | **partial**: `departing:` is used; arrive-by is computed by Iter's scheduler, not asked of MapKit | Traffic-aware within MapKit's horizon only (UNVERIFIED how far ahead) |
| Route preview, steps | Route card, Steps, Overview | Steps button | Info ▸ steps | `MKRoute.steps` → `MKRouteStep.instructions`, `notice`, `distance`, `polyline`; `MKRoute.name`, `advisoryNotices`; `MapPolyline(_ route: MKRoute)` (17/14) | nice | **none**: `IterScreens/Build/TripRouteMap.swift` draws the line only; `MapKitDirections` keeps path, seconds and meters and throws the steps away | No lane guidance, speed limits or traffic-coloured segments in the API |
| Elevation along a route | Cycling and walking routes show an elevation profile; hikes show gain and loss ([apple.com/maps](https://www.apple.com/maps/), [hikes](https://support.apple.com/guide/iphone/save-walks-or-hikes-iph3d7ebd491/ios)) | Same | Same | **None.** `MKRoute` has no elevation (SDK). `MapStyle.Elevation.realistic` is rendering only | nice | **none**; Iter already decodes Terrain Tiles (`aws.terrain-tiles`) for horizons ([DATA-PROVIDERS](../DATA-PROVIDERS.md)) | Build it: sample the route polyline, then Terrain Tiles |
| Turn-by-turn navigation | Yes | Yes | No (send to device) | **No public navigation API.** Hand off with `MKMapItem.openMaps(with:launchOptions:)` or a Unified Map URL | core (hand-off) | **has (hand-off)**: `IterGo/Handoff/NavigationHandoff.swift`, `iOS/Sources/Go/GoTab.swift` | With a directions mode, `openMaps` takes **at most two items** ([doc](https://developer.apple.com/documentation/mapkit/mkmapitem/openmaps(with:launchoptions:))). For multi-stop, use `https://maps.apple.com/directions?…&waypoint=…&waypoint=…&mode=driving&avoid=tolls,highways` (iOS 18.4 / macOS 15.4, [Unified Map URLs](https://developer.apple.com/documentation/mapkit/unified-map-urls)). Iter uses the legacy `?daddr=` form today |
| Share ETA | Driving, cycling, walking; auto-updates ([guide](https://support.apple.com/guide/iphone/share-your-estimated-time-of-arrival-iph65c86df8c/ios)) | Same | n/a | None for third parties to send through Maps. iOS 27 App Intents schema `.maps.shareETA` lets a *navigation app* expose its own share ETA to Siri (**27+**) | skip (Maps does it during hand-off) | **none** | The user starts Share ETA inside Maps after the hand-off |
| Hiking, custom routes, topo, trails | Custom walking routes; US national park hikes; elevation profile; offline save | Same | Routes sidebar | **None.** No trail, topo or custom-route API; `.hiking` POI category only (18) | nice | **none** | Hand-off only. For trail lines, OSM Overpass (already in Iter's source catalogue) under ODbL |

### 2.3 The map itself

| Feature | iPhone | iPad | Mac | Public API (min OS) | Rel. | Iter today | Limits |
|---|---|---|---|---|---|---|---|
| Look Around | Button near bottom; full screen; Hide Labels | Same | Bottom-left button, ⌘K | `LookAroundPreview(initialScene:…)` (iOS 17 / macOS 14); `.lookAroundViewer(isPresented:initialScene:…)` (**iOS 17 only, not macOS**); `MKLookAroundViewController` (iOS 16 / macOS 13); `MKLookAroundSceneRequest(coordinate:)` / `(mapItem:)`; `MKLookAroundSnapshotter` | core | **has (preview)**: `IterScreens/Find/FindImagery.swift`, `IterSourcesLive/Apple/MapKitLookAround.swift` | On Mac, use `MKLookAroundViewController` in an `NSViewControllerRepresentable` for the full viewer. Select cities only |
| Map styles | Explore, Driving, Transit, Satellite | Same | Same (View menu) | `MapStyle.standard(elevation:emphasis:pointsOfInterest:showsTraffic:)`, `.imagery(elevation:)`, `.hybrid(elevation:pointsOfInterest:showsTraffic:)` (17/14); `MKStandardMapConfiguration`, `MKHybridMapConfiguration`, `MKImageryMapConfiguration` (16/13) | core | **partial**: `FindMapGeometry.style` in `IterScreens/Find/FindMapView.swift` (standard, imagery, hybrid, all `.realistic`); the user picks in Settings | **No Transit style and no "Driving" style for apps.** `showsTraffic: true` is the closest to Driving. No dark-map override (it follows the colour scheme) |
| Realistic elevation | Yes | Yes | Yes | `MapStyle.Elevation.realistic`, `MKMapElevationStyle.realistic` | core | **has** | Detailed 3D only in select cities |
| POI filter | n/a | n/a | n/a | `PointOfInterestCategories.including/excluding/all/excludingAll`; `MKPointOfInterestFilter` | core | **none**: POIs are always all | Use it to hide restaurants and keep parks, beaches and viewpoints |
| Muted emphasis | n/a | n/a | n/a | `MapStyle.StandardEmphasis.muted` (17/14) | core | **none** | The HIG recommends muted "if you have a lot of information-rich content that you want to stand out" ([HIG Maps](https://developer.apple.com/design/human-interface-guidelines/maps)). Iter's scored pins are that content |
| Traffic | Driving view | Same | View ▸ Show Traffic | `showsTraffic:` | nice | **none** | none |
| 3D, pitch, camera | Two-finger tilt, 3D button | 3D top right | Tilt slider, ⌘D | `MapCamera(centerCoordinate:distance:heading:pitch:)`, `MapCameraPosition.camera/.region/.rect/.item(_:allowsAutomaticPitch:)/.userLocation(followsHeading:fallback:)`, `.mapCameraKeyframeAnimator(trigger:keyframes:)`, `MapCameraBounds` (17/14) | core | **partial**: `TripRouteMap.swift` sets `interactionModes: [.pan, .zoom, .rotate]` (no pitch); `IterScreens/Go/GoMapCamera.swift` | `.item(_:)` frames an `MKMapItem` the way Maps does (zooms out for large places) ([WWDC23 10043](https://developer.apple.com/videos/play/wwdc2023/10043/)) |
| User location and heading | Off → On → Heading | Same | ⌘L | `UserAnnotation()`, `MapUserLocationButton(scope:)`, `.userLocation(followsHeading: true, fallback:)` | core | **has**: `FindMapView.swift`, `GoMapLayer.swift` | none |
| Compass, scale, pitch, zoom controls | Compass when rotated | Same | Zoom buttons, compass, tilt slider | `MapCompass`, `MapScaleView` (new `alignment:` init 26), `MapPitchToggle` (iOS 17 / macOS 14), `MapPitchSlider` and `MapZoomStepper` (**macOS only**), `.mapControls {}`, `.mapScope(_:)` | core | **partial**: `FindMapView.swift` + `IterUI/Controls/MapControlStack.swift` (location, compass, zoom stepper on Mac, scale) | No pitch control anywhere. No map-style button on the map (it is in Settings) |
| Many annotations, clustering | Maps clusters its POIs | Same | Same | SwiftUI `Map` has **no clustering API** (SDK: no "cluster" in `_MapKit_SwiftUI`). UIKit/AppKit: `MKAnnotationView.clusteringIdentifier`, `displayPriority`, `collisionMode`, `MKClusterAnnotation`, `dequeueReusableAnnotationView(withIdentifier:for:)` (iOS 11 / macOS 10.13) | core | **has (custom)**: `IterFeatures/Find/FindSupport.swift` `cluster(_:region:viewportWidth:)` with precomputed `mapContent` | See §4.1 |
| Overlays (outlines, routes, night side) | n/a | n/a | n/a | `MapPolyline`, `MapPolygon`, `MapCircle`, `.mapOverlayLevel(level:)`, `.stroke`, `.foregroundStyle` (17/14); `MKTileOverlay`, `MKGradientPolylineRenderer` | core | **has**: `FindMapView.swift` area rings, `IterScreens/Maps/DaylightLayer.swift`, `TripRouteMap.swift` | Overlays draw "above roads" by default; `.aboveLabels` hides labels ([HIG Maps](https://developer.apple.com/design/human-interface-guidelines/maps)) |
| `MKMapSnapshotter` | n/a | n/a | n/a | `MKMapSnapshotter(options:)`, `start()`, `MKMapSnapshotter.Options.preferredConfiguration` (17/14) | nice | **none** | "Snapshotter objects don't capture the visual representations of any overlays or annotations that your app creates", so draw them yourself ([doc](https://developer.apple.com/documentation/mapkit/mkmapsnapshotter)). Good for trip thumbnails, share images and widgets |
| Offline maps | Download area; offline directions, ETA, hours and ratings; auto-update; "Only Use Offline Maps" ([guide](https://support.apple.com/guide/iphone/download-offline-maps-iphcfb5f5bc6/ios)) | Same | not in the Mac guide's contents | **None.** Apple's offline data "isn't available to apps" ([Apple forums 765857](https://developer.apple.com/forums/thread/765857)) | core (Go) | **partial**: the trip pack (§10.7 of the blueprint) caches data, legs and lines, not tiles | Hand-off: tell the user to download the trip area in Maps before leaving, with a button that opens `maps.apple.com/frame?center=…&span=…` (UNVERIFIED that any URL opens the download screen directly). In-app tiles go blank offline (UNVERIFIED how much cache MapKit keeps) |
| Weather and air quality on the map | Weather icon when zoomed in; AQI in some regions; hourly on hold | Same | not in the Mac guide's contents | None (no WeatherKit, by the blueprint's rule) | core (Iter's own) | **has (richer)**: Conditions | none |

### 2.4 Platform integration

| Feature | iPhone | iPad | Mac | Public API (min OS) | Rel. | Iter today | Limits |
|---|---|---|---|---|---|---|---|
| Handoff and universal links into Maps | Send to device, Handoff | Same | File ▸ Share ▸ Send to | Unified Map URLs `/place`, `/directions` (with `waypoint`), `/search`, `/look-around`, `/frame`, `/guides` (iOS 18.4 / macOS 15.4); `NSUserActivity.mapItem` (iOS 10 / macOS 10.12); `.userActivity(_:isActive:_:)` | core | **partial**: `NavigationHandoff.appleMapsURL` (legacy `daddr`); `FindPlaceCard.openInMaps()` and `PlacePageScreen` build an `MKMapItem` from a coordinate, **dropping the MapKit identifier** | Pass `place-id=` when the identifier is known, so Maps opens the real place card |
| Drag and drop | n/a | n/a | n/a | `MKMapItem` conforms to `NSItemProviderReading` / `NSItemProviderWriting`; `MKMapItemTypeIdentifier` (SDK); SwiftUI `.draggable` / `.dropDestination` | nice | **partial**: drag in Build and the Library (`Build/BuilderRows.swift`, `Library/SavedPlaces.swift`, `Mac/Sources/Sidebar/SidebarView.swift`) | Dropping an `MKMapItem` from Maps into a trip day is UNVERIFIED (Maps would have to vend one) |
| Mac menus and shortcuts | n/a | n/a | View menu; ⌘1–4, ⌘D, ⌘K, ⌘R, ⌘L, ⇧⌘D, ⌃⌘S | SwiftUI `CommandMenu`, `CommandGroup`, `.keyboardShortcut` | core | **partial**: `Mac/Sources/Shell/ShellCommands.swift` has ⌘1–3 for Find, Trips and Saved Places | **Conflict:** Maps uses ⌘1–4 for map views. Iter uses ⌘1–3 for sections, as Mail and Finder do. Designer decision. ⌘K (Look Around), ⌘L, ⌘D and ⌃⌘S are free in Iter today |
| Siri and App Intents | "Find coffee near me" | Same | Same | App Intents; `PlaceDescriptor` is a system intent value (26, `_GeoToolbox_AppIntents`); `AppSchema` `.maps` domain (`startNavigation`, `shareETA`, `updateNavigationWaypoints`, `stopNavigation`, `reportIncident`, entities `place`, `navigationSession`, `operatingHours`, `rating`) is **27+** | nice | **none** (`AppIntent` not found) | The 27 maps schemas are for apps that navigate. Iter's fit: plain App Intents ("Next leave time", "Start trip") returning `PlaceDescriptor` (26) |
| Widgets and Live Activities | Maps widget; navigation in the Dynamic Island (UNVERIFIED for 27) | Maps widget | Widgets | WidgetKit, ActivityKit; `RelevantContext.location(category:)` with an `MKPointOfInterestCategory` (26, `_RelevanceKit_MapKit`) | core | **has**: `Widgets/Sources/Extension/GoLiveActivityWidget.swift`, `GoNextWidget.swift` | Maps' own navigation Live Activity cannot be read by other apps |

### 2.5 What Apple keeps to itself, and the best hand-off for each

| Apple keeps | Best hand-off or substitute |
|---|---|
| **Turn-by-turn navigation.** No public API. `MKRoute.steps` gives text instructions but no guidance engine. | Unified Map URL `/directions` with `waypoint` for the rest of the day, or `MKMapItem.openMaps` for one leg. Keep Iter running for leave-by and the Live Activity (as the blueprint plans). |
| **Offline maps.** Not open to apps. | A "Download this trip's area in Maps" checklist item before departure. Iter's own data pack for conditions. |
| **Ratings, reviews, photos, hours.** Not in `MKMapItem`. | `.mapItemDetailSheet` / `.mapItemDetailPopover` / `mapItemDetailSelectionAccessory`, or `/place?place-id=` into Maps. |
| **Selecting Apple's POIs on macOS.** Not available. | Search or category results as Iter annotations, or an "Open in Maps" row. |
| **The user's Places, pins, guides, Visited Places, routes.** Not readable. | Iter's own Library. Import via `MKMapItem` drag-drop or shared Maps links (shortened `maps.apple` URLs redirect with HTTP 301 to the full URL, per [Unified Map URLs](https://developer.apple.com/documentation/mapkit/unified-map-urls)). |
| **Hiking trails, topo, custom routes, elevation profiles.** | OSM trails and Terrain Tiles (already in Iter), or hand-off to Maps. |
| **Transit and "Driving" map views, Share ETA, multi-stop `MKDirections`.** | `showsTraffic`; chained legs; ETA sharing inside Maps after hand-off. |

---

## 3. The Maps-parity set for Iter

These are the behaviours that make an app feel like Maps, in priority order. Each is written as a test a person can observe.

"Sheet" means the iPhone sheet. "Panel" means the iPad floating card and the Mac sidebar or inspector. Iter's sections (Find, Trips, Saved, Go) take the place of Maps' single search-and-Places sheet.

1. **One live map.**
   - Switching between Find, Trips, Saved and Go never shows a blank or reloading map.
   - The map keeps its camera unless the new content is off screen.
2. **Selection survives the sheet.** With a place selected, dragging the sheet down to its smallest detent:
   - keeps the pin selected;
   - keeps the map interactive;
   - leaves the place's name visible in the collapsed sheet.
3. **The map frames around the sheet.** With the sheet at any detent, the selected pin is never hidden behind the sheet, the panel or the map controls. The map pans only when the pin would be hidden, and never zooms out.
4. **The Apple logo and Legal link.** These stay visible above the sheet's lowest resting position, about 10 pt above it ([HIG Maps](https://developer.apple.com/design/human-interface-guidelines/maps)). They stay fixed to the map while the sheet moves.
5. **Search suggests while you type.**
   - Typing "Mesa" shows place and query suggestions within about 300 ms of the last keystroke (EST target).
   - Suggestions come from Apple (`MKLocalSearchCompleter`) and are mixed with Iter's own "Ask Iter" row.
   - Each suggestion shows title and subtitle, with the typed characters highlighted (`titleHighlightRanges`).
6. **Search shows results on the map and in the list at once.**
   - Pressing Return puts pins on the map and rows in the sheet or panel.
   - The camera frames all results.
   - Tapping a row selects the same pin, and tapping a pin scrolls to and highlights the same row.
7. **Search finds natural features.** Searching "Half Dome" or "Lake Tahoe" returns the physical feature, not only businesses (`resultTypes` includes `.physicalFeature`).
8. **Nearby chips.**
   - Under the empty search field there is a row of chips: Viewpoints, Beaches, Parks, Trailheads, and so on.
   - Tapping one fills the visible map with matching places and leaves the field showing the chip's name.
   - Dragging the map offers "Search this area" rather than re-searching on its own.
9. **Place card in the same surface.**
   - Selecting a place replaces the list with its card in the same sheet or panel, without pushing a new screen.
   - Close returns to the list with the list's scroll position kept.
10. **Place card header actions.** A row of 3–5 equal glass buttons sits in the header: Add to Trip, Save, Directions (Open in Maps), Share and More. Each acts on that place without leaving the card.
11. **Back and close are predictable.** Esc on Mac, or swiping the card down on iPhone, steps back exactly one level:
    - route → place card;
    - place card → results;
    - results → empty search.
12. **Touch and hold drops a pin.**
    - Touch and hold (iPhone, iPad) or Control-click ▸ Drop Pin (Mac) drops one temporary pin and opens its card.
    - The card has Move, Save and Directions.
    - Dropping another temporary pin replaces the first unless it was saved.
13. **Moving a pin.** Move shows a fixed crosshair while the map moves under it. Done commits; Cancel and Esc restore the pin exactly.
14. **Map controls in the Maps position.**
    - Top trailing, a vertical glass stack: map style, location (Off → Follow → Heading), and 2D/3D.
    - The compass appears only when the map is rotated, and tapping it returns to north.
    - On Mac, zoom buttons and a tilt control sit on the right edge.
    - The controls never sit under the sheet at any detent.
15. **Map style chooser.**
    - The style button opens a small glass chooser: Explore (standard, muted emphasis), Driving (standard plus traffic), Satellite (hybrid) and Imagery.
    - The choice persists.
    - On Mac the same choices are in the View menu with ⌘ shortcuts.
16. **Look Around from the card.**
    - When imagery exists, the place card shows a Look Around preview.
    - Tapping it opens the full viewer: iPhone and iPad full screen; Mac a panel with ⌘K.
    - Where there is no imagery the slot is absent, not empty.
17. **Route preview before you go.** For a trip day or a single place, the map shows:
    - the route line;
    - drive time and distance per leg;
    - alternates as thinner, unselected lines that you can tap to choose;
    - a steps list one tap away.
18. **Leave-at and arrive-by are first-class.** Every drive row shows "Leave by 17:42" and "Arrive 18:20". Changing the arrive-by time of a stop moves its leave-by within one second, with "typical traffic" labelled when MapKit has no departure-time estimate.
19. **Avoid tolls and highways.** A trip-level option avoids tolls and highways. Legs recompute, and a leg that still uses tolls shows a badge (`hasTolls`).
20. **Navigate hands off the whole day.** On a trip day, Navigate opens Apple Maps with:
    - the next stop as destination;
    - the remaining stops as waypoints (up to Maps' 14-stop limit);
    - the trip's avoid choices.

    Iter's Live Activity keeps counting down.
21. **Recents.** The empty search sheet lists the last 10 searched or opened places and queries. Swiping one away deletes it; "Clear" clears them all.
22. **Saved and pinned places on the map.** Saved places show on the map with their own glyph at every zoom level, and are never clustered away. Saving from the card updates the glyph immediately.
23. **Clustering without flicker.**
    - 2,000 result pins pan at 60 fps on an iPhone 15-class device (EST target).
    - Clusters split as you zoom.
    - Tapping a cluster zooms to its members.
    - A selected pin is never absorbed into a cluster.
24. **Mac keyboard parity.**
    - ⌘L shows your location.
    - ⌘+ and ⌘− zoom.
    - ⇧⌘↑ returns to north.
    - ⌘K opens Look Around for the selected place.
    - ⇧⌘D drops a pin at the map centre.
    - ⌃⌘S toggles the sidebar.
    - Double-click zooms in; ⌥-double-click zooms out.
25. **Share opens the real place.** Share on a place card produces a `maps.apple.com/place?…` link. It uses `place-id` when Iter knows the MapKit identifier, so the recipient sees Apple's card, not a bare coordinate.
26. **The location button works before permission.** Tapping it with location denied shows the system prompt or a one-line explanation, never a frozen camera. `MapCameraPosition.userLocation(fallback:)` keeps the current view.
27. **Offline honesty.** In Go with no network, the map shows the last route line and stops, an "Offline: download this area in Maps" banner, and ETAs labelled as offline estimates.
28. **Dark and light.** The map, glass controls and sheet follow the system appearance together, with no frame where the map is light and the chrome dark.

---

## 4. API notes and pitfalls on OS 26 and 27

### 4.1 SwiftUI `Map` against MKMapView for many annotations

- **SwiftUI `Map` has no clustering, collision or display-priority API.** The `_MapKit_SwiftUI` interface on 27.2 has no "cluster" symbol. Iter already clusters in the model (`FindSupport.cluster`), which is the right call for SwiftUI.
- **Every `Annotation` is a live SwiftUI view.** Keep them cheap:
  - make the content `Equatable`, as `FindPinView` is;
  - show only what is in the viewport, as `model.setViewport` does;
  - prefer `Marker` for plain pins.
- **Do not create values in `body` that change every frame.** Iter's own note in `FindMapView.swift`: a fresh `Date()` per body made MapKit report a camera change forever, which caused a 100 % CPU loop.
- **When to move to MKMapView** (`UIViewRepresentable` / `NSViewRepresentable`): when you need
  - system clustering (`clusteringIdentifier`, `MKClusterAnnotation`);
  - `displayPriority` and `collisionMode`;
  - annotation view reuse;
  - `MKMapView.selectableMapFeatures` (iOS only);
  - the UIKit/AppKit selection accessory delegate `mapView(_:selectionAccessoryFor:)` (iOS 18 / macOS 15).

  The cost is losing `MapCameraPosition`, `.mapControls` and `mapScope`. Recommendation: stay on SwiftUI `Map` for Find, Trips and Go. Measure 2,000 pins before deciding (acceptance test 23). This is my judgement, not Apple's.
- **Overlays.** `MapPolyline`, `MapPolygon` and `MapCircle` are cheap. For thousands of trail lines, merge them into a few `MKMultiPolyline` overlays in MKMapView, or into one `MapPolyline` per style. Avoid one per segment (EST: not benchmarked).

### 4.2 Selection

- **Hashable selection works on both platforms:** `Map(position:bounds:interactionModes:selection:scope:content:)` with `Binding<SelectedValue?>`, and `.tag(_:)` on content (iOS 17 / macOS 14).
- **Selecting Apple's own POIs is iOS only:** `Map(… selection: Binding<MapFeature?> …)` and `MapSelection<V>` with `MapSelectableContentView`. These are `@available(macOS, unavailable)` in the Mac interface, as are `mapFeatureSelectionContent`, `mapFeatureSelectionDisabled` and `mapFeatureSelectionAccessory`. `MKMapView.selectableMapFeatures` is also `API_UNAVAILABLE(macos)`.
  - **Design consequence:** on Mac, tapping a park label on the base map does nothing in any third-party app. Plan the Mac Find flow around search and chips.
- **`mapItemDetailSelectionAccessory` works only on content built from an `MKMapItem`** (`Marker(item:)`, `Annotation(item:…)`) (WWDC24 10097). Iter's own places would need an `MKMapItem` resolved from their stored identifier.
- **Annotation titles.** `.annotationTitles(.hidden)` stops MapKit drawing a second label beside a custom pin. Iter already does this.

### 4.3 Camera position and animation

- **`MapCameraPosition`** has `.automatic`, `.region`, `.rect`, `.item(_:allowsAutomaticPitch:)`, `.camera` and `.userLocation(followsHeading:fallback:)`.
  - `positionedByUser` becomes true once the user moves the map. Use it to stop auto-framing.
  - Set `.automatic` again to re-frame on new results. (SDK; [WWDC23 10043](https://developer.apple.com/videos/play/wwdc2023/10043/))
- **Animation.** Wrap position changes in `withAnimation`. For scripted fly-tos, for example "fly to the next stop" in Go, use `.mapCameraKeyframeAnimator(trigger:keyframes:)`.
- **Camera callbacks.** `.onMapCameraChange(frequency: .onEnd)` fires once a gesture ends. `.continuous` fires during it, so use it only for live UI such as Iter's crosshair, never for network requests. Apple's own advice for throttling is "waiting for the user to finish panning the map before issuing a request" ([forums 786947](https://developer.apple.com/forums/thread/786947)).
- **Insets.** Use `.safeAreaPadding` or `safeAreaInset` so that `.automatic` and `.item` framing avoid the sheet and panel. Iter already passes `insets` into `FindMapView`. On iPhone, feed the live sheet height (`PhoneShell` already measures it) into the map's bottom safe area.

### 4.4 Sheets with background interaction over a map (iPhone)

- **Declarations:**
  - `presentationDetents(_:selection:)` (iOS 16)
  - `PresentationDetent.height(_:)` and `.fraction(_:)` (iOS 16)
  - `presentationBackgroundInteraction(.enabled(upThrough:))` (iOS 16.4)
- **Iter today.** `iOS/Sources/Shell/PhoneShell.swift` keeps one system sheet always presented, with detents `.height(200)`, `.medium` and `.large` (`iOS/Sources/Shell/IOSShell.swift`). Interaction passes through up to `.medium`, and the `TabView` sits inside the sheet.
- **Peek height.** Maps' collapsed detent is lower than 200 pt (EST 80–100 pt). Consider a smaller peek holding only the search field, with the tab bar in the larger detents. That is a design decision.
- **A second sheet from inside the always-on sheet** must be presented from the top-most presented view. `IOSRoot` already handles this. Per the HIG, "Display only one sheet at a time" ([HIG Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)): put place cards inside the sheet, not in a new sheet.
- **`mapItemDetailSheet` from inside the always-on sheet** presents a sheet over a sheet (UNVERIFIED how it looks). Prefer `mapItemDetailSelectionAccessory(.callout(.compact))` or an "Open in Maps" row on iPhone.
- **27 SDK change.** In apps built with the 27.0 SDK, `controlSize`, `buttonSizing`, `buttonRepeatBehavior`, `menuIndicatorVisibility` and `ButtonBorderShape` reset to defaults inside sheets and popovers ([iOS 27 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes)). Re-apply them inside Iter's always-on sheet.
- **iOS 26 fix.** Non-edge-attached sheets with `.navigationTransition(.zoom…)` no longer present as full-screen covers by mistake ([iOS 26 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-26-release-notes)).

### 4.5 Inspectors and sidebars on Mac and iPad

- **Declarations:** `inspector(isPresented:content:)` and `inspectorColumnWidth(min:ideal:max:)` (iOS 17 / macOS 14).
- **Iter today:** the Trip Builder is the inspector (`Mac/Sources/Shell/DetailView.swift` min 480, ideal 560, max 680; `iOS/Sources/Screens/PadDetail.swift` 380 / 440 / 560). The map runs under the toolbar with `.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)`.
- **Maps itself uses the leading sidebar** for search, places and directions, and a card for the place. Iter puts search in the sidebar on Mac (`SidebarSearchField`) and the builder in the trailing inspector. That keeps Maps' leading-sidebar habit and adds a trailing inspector Maps does not have, which is acceptable.
- **`backgroundExtensionEffect()` (26)** lets the map extend under a glass sidebar, the way Maps' map shows through the sidebar edge (SDK; the visual match is UNVERIFIED).
- **Mac-only map controls:** `MapZoomStepper` and `MapPitchSlider` are `@available(iOS, unavailable)`. Put them in the right-edge stack on Mac to match Maps.

### 4.6 Search completer and request limits

- **No published numbers.** Apple: "Specific details about the rate limiting are not documented, and are subject to change … defer your next request for a little while … waiting for the user to finish panning" ([forums 786947](https://developer.apple.com/forums/thread/786947)). `MKDirections`: "make requests only when you plan to present the corresponding route information to the user" ([doc](https://developer.apple.com/documentation/mapkit/mkdirections)).
- **"50 per minute" is folklore.** It comes from developer forum anecdotes, not from Apple, so do not design to it.
- **The completer debounces itself.** Set `queryFragment` on each keystroke; do not add a second debounce larger than about 150 ms.
- **Resolving suggestions costs one request each.** Only resolve a completion when it is tapped or Return is pressed.
- **Directions.** One request per leg, so a 6-stop day costs 5 requests. Cache legs by (from, to, departure bucket), as the blueprint plans. Prefer `calculateETA()` for live refresh, as the blueprint plans. Transit is "Only supported for ETA calculations" (SDK header comment on `MKDirectionsTransportTypeTransit`).
- **Iter already guards this.** `MapKitThrottle` in `IterSourcesLive/Apple/MapKitSupport.swift` keeps spacing and a per-minute cap, and maps `loadingThrottled` to `.rateLimited`.

### 4.7 What changed in 26.x and 27.x that matters here

- **26.0:**
  - `MKMapItem.location`, `.address`, `.addressRepresentations` and `init(location:address:)`.
  - `MKPlacemark` and `init(placemark:)` deprecated.
  - `MKGeocodingRequest` and `MKReverseGeocodingRequest` (`CLGeocoder` deprecated per [WWDC25 204](https://developer.apple.com/videos/play/wwdc2025/204/)).
  - `PlaceDescriptor` and `MKMapItemRequest(placeDescriptor:)`.
  - `MapScaleView(alignment:scope:)`.
  - `RelevantContext.location(category:)`.
  - Liquid Glass APIs: `glassEffect`, `GlassEffectContainer`, `ToolbarSpacer`, `tabViewBottomAccessory`, `tabBarMinimizeBehavior`, `backgroundExtensionEffect`, `scrollEdgeEffectStyle`, `searchToolbarBehavior`.

  Iter already uses the new `MKMapItem(location:address:)`.
- **26.4:** `PlaceDescriptor: CustomStringConvertible` (SDK). I found no MapKit entries in the 26.1, 26.2 or 26.4 release notes I read.
- **27.0:**
  - New POI categories: `airportTerminal`, `automotiveDealership`, `commercialVehicleDealership`, `informationBooth`, `motorbikeDealership`, `picnicArea`, `rangerStation`, `restArea`, `scenicView`, `ticketOffice`, `visitorCenter`.
  - `PlaceDescriptor: IntentValueConvertible`.
  - The App Intents `AppSchema` `.maps` domain.
  - The MapKit and SwiftUI MapKit interfaces show **no other** 27-dated declarations (SDK grep for `ios(27` / `iOS 27`).
  - Release notes fix Siri ignoring values in `maps.startNavigation` and `maps.reportIncident` schemas, and `PlaceDescriptorEntity` in `@UnionValue` ([iOS 27 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes)).
- **27.2:** no Maps or MapKit entries found in the release notes.

---

## 5. What Iter adds on top of Maps, and where each could live

These are suggestions only; the designer decides.

| Iter feature | Maps has nothing like it | Suggested home in a Maps-like structure |
|---|---|---|
| **Light windows** (sunrise, sunset, golden and blue hour, night, per spot and day) | Maps shows weather only | **On the map:** each pin's tint carries the next window's score band (the Flighty pattern in `Design/IOS-REFERENCE.md` §1). **On the place card:** a "When to go" row directly under the header actions, before facts, as Maps puts hours high. **In the collapsed sheet:** the selected place's next window and score. |
| **Sky Index** (0–100 with source, age and gaps) | No | **Score chip** in the card header next to the name. **Detail section** with sources and ages, the way Maps keeps details lower in the card. **Map layer toggle** in the map-style chooser ("Score pins by: Sunrise / Sunset / Night"), the way Maps' chooser holds Traffic. |
| **Trip days** (day-by-day stops with leave-by) | Multi-stop routes, but no days, dwell or light | **Mac and iPad:** the trailing inspector (already built); the map shows the selected day's route, other days dimmed. **iPhone:** the Trips tab in the sheet, with a day selector as chips at the top of the sheet. The route card, the steps list and Navigate act per day. |
| **Leave-by and the Go countdown** | ETA and Share ETA during navigation | **Live Activity and Dynamic Island** (built). **In-app:** the collapsed sheet shows the next leave-by when a trip is active, as Maps' collapsed sheet shows "Your route". |
| **Conditions refresh, sources and data age** | No | Footer of the place card and of the Go card, "Updated 12 min ago · NOAA, MET Norway", the way Maps shows its data sources and legal text at the bottom. |
| **Ask Iter** (on-device AI discovery) | iOS 27 has natural-language search in Maps (UNVERIFIED, non-Apple sources) | The first suggestion row under the search field, above Apple completer rows, with a distinct glyph. Results arrive with citations on their cards. |
| **Own spots** (draggable pins, adjust location) | Pins with Move | The same as Maps' pin card (acceptance tests 12–13), plus a "Shoot from here" bearing line (an Iter idea, not Maps). |
| **Horizon profiles from Terrain Tiles** | No | A small horizon silhouette strip on the place card under the light windows. On Mac, a "Horizon" toggle in the View menu. |

---

## 6. What raising Iter's floor to 27 would buy

This is for the owner and designer to decide. Today the floor is 26.0.

| 27-only API (SDK) | What it gives Iter | Without 27 (on 26) |
|---|---|---|
| `MKPointOfInterestCategory.scenicView`, `.restArea`, `.visitorCenter`, `.rangerStation`, `.picnicArea`, `.informationBooth` | Apple-sourced viewpoints, rest stops and visitor centres for Find chips and for planning breaks between stops | Already handled with `#available` in `POICategoryMapping.swift`. On 26 these come from OSM Overpass only. No custom code needed beyond what exists. |
| `AppSchema` `.maps` intents and entities | Siri and Apple Intelligence integration as a navigation-type app | Plain App Intents and App Shortcuts (16+), with `PlaceDescriptor` as a parameter (26). Iter does not navigate, so the 27 schemas fit poorly anyway. |
| `PlaceDescriptor: IntentValueConvertible` | Places convert cleanly between intents | `PlaceDescriptor` is already a system intent value on 26 via `_GeoToolbox_AppIntents`. |
| SwiftUI 27 additions (`ToolbarItemVisibilityPriority` and other toolbar and tab items in the interface) | Finer toolbar overflow control | Not needed for Maps parity (not studied in depth). |
| 27.0 SDK sheet and popover environment reset | Not a feature: a behaviour change tied to building with the 27 SDK, whatever the floor | Applies already whenever Iter builds with Xcode 27. |

**Bottom line from the SDK.** In MapKit, 27 adds only POI categories. Everything needed for Maps parity is available at 26.0 or earlier, so raising the floor buys little for maps. It would remove a few `#available` branches.

---

## 7. Declarations quoted from the 27.2 SDK

Module prefixes are trimmed (`SwiftUICore::`, `_MapKit_SwiftUI::`, `MapKit::`, `Swift::`).

### SwiftUI MapKit (`_MapKit_SwiftUI`, iOS interface unless noted)

```swift
// Map with selection, both platforms
@available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *)
public init<SelectedValue, C>(position: Binding<MapCameraPosition>, bounds: MapCameraBounds? = nil, interactionModes: MapInteractionModes = .all, selection: Binding<SelectedValue?>, scope: Namespace.ID? = nil, @MapContentBuilder content: () -> C) where Content == MapContentView<SelectedValue, C>, SelectedValue : Hashable, C : MapContent

// Map selecting Apple's own features, iOS only
@available(iOS 17.0, *) @available(macOS, unavailable)
public init<C>(position: Binding<MapCameraPosition>, bounds: MapCameraBounds? = nil, interactionModes: MapInteractionModes = .all, selection: Binding<MapFeature?>, scope: Namespace.ID? = nil, @MapContentBuilder content: () -> C)
@available(iOS 18.0, macOS 15.0, visionOS 2.0, watchOS 11.0, tvOS 18.0, *)
public struct MapSelection<SelectionValue> : MapSelectable where SelectionValue : Hashable
@available(iOS 17.0, *) @available(macOS, unavailable)
public struct MapSelectableContentView<SelectionValue, Content> : View where SelectionValue : MapSelectable, Content : MapContent
@available(iOS 17.0, *) @available(macOS, unavailable)
public func mapFeatureSelectionContent(@MapContentBuilder content: @escaping (MapFeature) -> some MapContent) -> some View

// Camera
@available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *)
public struct MapCameraPosition : Equatable {
  public static var automatic: MapCameraPosition
  public static func camera(_ camera: MapCamera) -> MapCameraPosition
  public static func region(_ region: MKCoordinateRegion) -> MapCameraPosition
  public static func rect(_ rect: MKMapRect) -> MapCameraPosition
  public static func item(_ item: MKMapItem, allowsAutomaticPitch: Bool = true) -> MapCameraPosition
  public static func userLocation(followsHeading: Bool = false, fallback: MapCameraPosition) -> MapCameraPosition
  public var positionedByUser: Bool
}
public init(centerCoordinate: CLLocationCoordinate2D, distance: Double, heading: Double = 0, pitch: Double = 0)   // MapCamera
public func mapCameraKeyframeAnimator(trigger: some Equatable, @KeyframesBuilder<MapCamera> keyframes: @escaping (MapCamera) -> some Keyframes<MapCamera>) -> some View
public func onMapCameraChange(frequency: MapCameraUpdateFrequency = .onEnd, _ action: @escaping (MapCameraUpdateContext) -> Void) -> some View
public struct MapCameraUpdateContext { public let camera: MapCamera; public let region: MKCoordinateRegion; public let rect: MKMapRect }
public init(centerCoordinateBounds: MKCoordinateRegion, minimumDistance: Double? = nil, maximumDistance: Double? = nil)  // MapCameraBounds

// Styles
@available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *)
public static func standard(elevation: MapStyle.Elevation = .automatic, emphasis: MapStyle.StandardEmphasis = .automatic, pointsOfInterest: PointOfInterestCategories = .all, showsTraffic: Bool = false) -> MapStyle
public static func imagery(elevation: MapStyle.Elevation = .automatic) -> MapStyle
public static func hybrid(elevation: MapStyle.Elevation = .automatic, pointsOfInterest: PointOfInterestCategories = .all, showsTraffic: Bool = false) -> MapStyle
// MapStyle.Elevation: .automatic .flat .realistic   MapStyle.StandardEmphasis: .automatic .muted

// Controls
public func mapControls(@ViewBuilder _ content: () -> some View) -> some View
public func mapControlVisibility(_ visibility: Visibility) -> some View
public func mapScope(_ scope: Namespace.ID) -> some View
public init(scope: Namespace.ID? = nil)   // MapCompass, MapUserLocationButton, MapPitchToggle (iOS 17, macOS 14, tvOS 17)
@available(iOS, unavailable) public struct MapPitchSlider : View   // macOS 14
@available(iOS, unavailable) public struct MapZoomStepper : View   // macOS 14
@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, *)
public init(alignment: HorizontalAlignment = .leading, scope: Namespace.ID? = nil)   // MapScaleView

// Content
public init(item: MKMapItem) where Label == Text   // Marker (iOS 17 / macOS 14)
@available(iOS 18.0, macOS 15.0, visionOS 2.0, watchOS 11.0, tvOS 18.0, *)
public init(item: MKMapItem, anchor: UnitPoint = .center, accessoryAnchor: UnitPoint = .center, @ViewBuilder content: () -> Content) where Label == Text   // Annotation
public init(_ route: MKRoute)   // MapPolyline
public func mapOverlayLevel(level: MKOverlayLevel) -> some MapContent
public func annotationTitles(_ visibility: Visibility) -> some MapContent

// Place detail
@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
public func mapItemDetailSheet(item: Binding<MKMapItem?>, displaysMap: Bool = true) -> some View
public func mapItemDetailPopover(item: Binding<MKMapItem?>, displaysMap: Bool = true, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds)) -> some View
@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
public func mapItemDetailSelectionAccessory(_ style: MapItemDetailSelectionAccessoryStyle? = .automatic) -> some MapContent
@available(iOS 18.0, visionOS 2.0, *) @available(macOS, unavailable)
public func mapFeatureSelectionAccessory(_ style: MapItemDetailSelectionAccessoryStyle? = .automatic) -> some View
// MapItemDetailSelectionAccessoryStyle: .automatic .callout .callout(.automatic|.full|.compact) .sheet .caption

// Look Around
@available(iOS 17.0, macOS 14.0, *)
public init(initialScene: MKLookAroundScene?, allowsNavigation: Bool = true, showsRoadLabels: Bool = true, pointsOfInterest: PointOfInterestCategories = .all, badgePosition: MKLookAroundBadgePosition = .topLeading)   // LookAroundPreview
@available(iOS 17.0, *) @available(macOS, unavailable)
public func lookAroundViewer(isPresented: Binding<Bool>, initialScene: MKLookAroundScene?, allowsNavigation: Bool = true, showsRoadLabels: Bool = true, pointsOfInterest: PointOfInterestCategories = .all, onDismiss: (() -> Void)? = nil) -> some View

// Proxy
public func convert(_ point: CGPoint, from space: some CoordinateSpaceProtocol) -> CLLocationCoordinate2D?   // MapProxy
public func camera(framing item: MKMapItem, allowPitch: Bool = true) -> MapCamera
```

### MapKit ObjC headers (`iPhoneOS27.2.sdk/…/MapKit.framework/Headers`)

```objc
// MKDirectionsRequest.h: one source, one destination; no waypoints
@property (nonatomic, strong, nullable) MKMapItem *source;
@property (nonatomic, strong, nullable) MKMapItem *destination;
@property (nonatomic) BOOL requestsAlternateRoutes NS_AVAILABLE(10_9, 7_0);
@property (nonatomic, copy, nullable) NSDate *departureDate NS_AVAILABLE(10_9, 7_0);
@property (nonatomic, copy, nullable) NSDate *arrivalDate NS_AVAILABLE(10_9, 7_0);
@property (nonatomic) MKDirectionsRoutePreference tollPreference API_AVAILABLE(ios(16.0), tvos(16.0), macos(13.0), watchos(9.0));
@property (nonatomic) MKDirectionsRoutePreference highwayPreference API_AVAILABLE(ios(16.0), tvos(16.0), macos(13.0), watchos(9.0));
// MKDirectionsTypes.h
MKDirectionsTransportTypeTransit NS_ENUM_AVAILABLE(10_11, 9_0) = 1 << 2, // Only supported for ETA calculations
MKDirectionsTransportTypeCycling API_AVAILABLE(ios(14.0), macos(11.0), watchos(7.0), tvos(14.0), visionos(1.0)) = 1 << 3,
// MKDirectionsResponse.h: MKRoute
@property (nonatomic, readonly) NSArray<NSString *> *advisoryNotices;
@property (nonatomic, readonly) NSArray<MKRouteStep *> *steps;
@property (nonatomic, readonly) BOOL hasTolls API_AVAILABLE(ios(16.0), tvos(16.0), macos(13.0), watchos(9.0));
@property (nonatomic, readonly) NSString *instructions; // MKRouteStep

// MKMapItem.h: what a map item exposes (nothing about ratings, photos or hours)
@property (nonatomic, nullable, readonly) MKMapItemIdentifier *identifier API_AVAILABLE(ios(18.0), visionos(2.0), tvos(18.0), macos(15.0), watchos(11.0));
@property (nonatomic, readonly) CLLocation *location API_AVAILABLE(ios(26.0), visionos(26.0), tvos(26.0), macos(26.0), watchos(26.0));
@property (nonatomic, readonly, nullable) MKAddress *address API_AVAILABLE(ios(26.0), …);
@property (nonatomic, readonly, nullable) MKAddressRepresentations *addressRepresentations API_AVAILABLE(ios(26.0), …);
@property (nonatomic, copy, nullable) NSString *name;
@property (nonatomic, copy, nullable) NSString *phoneNumber;
@property (nonatomic, strong, nullable) NSURL *url;
@property (nonatomic, copy, nullable) NSTimeZone *timeZone NS_AVAILABLE(10_11, 9_0);
@property (nonatomic, copy, nullable) MKPointOfInterestCategory pointOfInterestCategory API_AVAILABLE(ios(13.0), macos(10.15), tvos(13.0), watchos(6.0));
+ (BOOL)openMapsWithItems:(NSArray<MKMapItem *> *)mapItems launchOptions:(nullable NSDictionary<NSString *, id> *)launchOptions API_UNAVAILABLE(tvos);
@interface MKMapItem (MKMapItemDragAndDropSupport) <NSItemProviderReading, NSItemProviderWriting>

// MKLocalSearchRequest.h / MKLocalSearchCompleter.h
MKLocalSearchResultTypePhysicalFeature API_AVAILABLE(ios(18.0), visionos(2.0), tvos(18.0), macos(15.0), watchos(11.0)) = 1 << 2
@property (nonatomic, assign) MKLocalSearchRegionPriority regionPriority API_AVAILABLE(ios(18.0), visionos(2.0), tvos(18.0), macos(15.0), watchos(11.0));
@property (nonatomic, copy, nullable) MKAddressFilter *addressFilter API_AVAILABLE(ios(18.0), …);
@property (nonatomic, copy) NSString *queryFragment;   // MKLocalSearchCompleter, macos(10.11.4), ios(9.3)
MKLocalSearchCompleterResultTypeQuery = 1 << 2,
- (instancetype)initWithCompletion:(MKLocalSearchCompletion *)completion NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.11.4), ios(9.3), tvos(9.2), watchos(3.0));
// MKLocalPointsOfInterestRequest.h
- (instancetype)initWithCenterCoordinate:(CLLocationCoordinate2D)coordinate radius:(CLLocationDistance)radius NS_DESIGNATED_INITIALIZER;   // ios(14.0), macos(11.0)

// MKPointOfInterestCategory.h (27 additions)
MK_EXTERN MKPointOfInterestCategory const MKPointOfInterestCategoryScenicView API_AVAILABLE(ios(27.0), visionos(27.0), macos(27.0), tvos(27.0), watchos(27.0));
MK_EXTERN MKPointOfInterestCategory const MKPointOfInterestCategoryRestArea API_AVAILABLE(ios(27.0), …);
MK_EXTERN MKPointOfInterestCategory const MKPointOfInterestCategoryVisitorCenter API_AVAILABLE(ios(27.0), …);
MK_EXTERN MKPointOfInterestCategory const MKPointOfInterestCategoryRangerStation API_AVAILABLE(ios(27.0), …);
MK_EXTERN MKPointOfInterestCategory const MKPointOfInterestCategoryPicnicArea API_AVAILABLE(ios(27.0), …);

// MKMapView.h
@property (nonatomic) MKMapFeatureOptions selectableMapFeatures API_AVAILABLE(ios(16.0)) API_UNAVAILABLE(macos, tvos, watchos);
@property (nonatomic, assign) MKFeatureVisibility pitchButtonVisibility API_AVAILABLE(ios(17.0), tvos(17.0), macos(14.0), macCatalyst(17.0)) API_UNAVAILABLE(watchos);
@property (nonatomic) BOOL showsZoomControls API_AVAILABLE(macos(10.9), macCatalyst(13.0)) API_UNAVAILABLE(ios, watchos, tvos);
- (nullable MKSelectionAccessory *)mapView:(MKMapView *)mapView selectionAccessoryForAnnotation:(id<MKAnnotation>)annotation API_AVAILABLE(ios(18.0), macos(15.0), visionos(2.0)) API_UNAVAILABLE(watchos, tvos);
// MKAnnotationView.h
@property (nonatomic, copy, nullable) NSString *clusteringIdentifier API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0)) API_UNAVAILABLE(watchos);

// MKMapItemDetailViewController.h, MKMapItemRequest.h, MKLookAroundViewController.h
API_AVAILABLE(ios(18.0), macos(15.0), visionos(2.0)) @interface MKMapItemDetailViewController : UIViewController / NSViewController
- (instancetype)initWithMapItem:(nullable MKMapItem *)mapItem displaysMap:(BOOL)displaysMap;
- (instancetype)initWithMapItemIdentifier:(MKMapItemIdentifier *)identifier NS_DESIGNATED_INITIALIZER API_AVAILABLE(ios(18.0), visionos(2.0), tvos(18.0), macos(15.0), watchos(11.0));
API_AVAILABLE(ios(16.0), macos(13.0)) API_UNAVAILABLE(watchos, tvos) @interface MKLookAroundViewController : NSViewController

// MKMapSnapshotOptions.h
@property (nonatomic, copy) MKMapConfiguration *preferredConfiguration API_AVAILABLE(ios(17.0), macos(14.0), tvos(17.0), watchos(10.0));
```

### MapKit and GeoToolbox Swift overlays

```swift
// MapKit.swiftinterface
@available(iOS 26.0, macOS 26.0, watchOS 26.0, tvOS 26.0, visionOS 26.0, *)
convenience public init(placeDescriptor: GeoToolbox::PlaceDescriptor)   // MKMapItemRequest
@available(iOS 26.0, macOS 26.0, watchOS 26.0, tvOS 26.0, visionOS 26.0, *)
public init?(item: MapKit::MKMapItem)   // PlaceDescriptor
// GeoToolbox.swiftinterface
@available(iOS 26.0, macOS 26.0, visionOS 26.0, watchOS 26.0, tvOS 26.0, *)
public struct PlaceDescriptor : Sendable, Codable, Equatable {
  public init(representations: [PlaceDescriptor.PlaceRepresentation], commonName: String?, supportingRepresentations: [PlaceDescriptor.SupportingPlaceRepresentation] = [])
}
// _RelevanceKit_MapKit
@available(macOS 26.0, iOS 26.0, watchOS 26.0, tvOS 26.0, visionOS 26.0, *)
public static func location(category: MapKit::MKPointOfInterestCategory) -> RelevanceKit::RelevantContext?
// AppIntents (27)
@available(anyAppleOS 27.0, *) extension AppSchema.MapsIntent { public var startNavigation …; public var shareETA …; public var updateNavigationWaypoints …; public var stopNavigation …; public var reportIncident … }
```

### SwiftUI layout (SwiftUI and SwiftUICore, iOS interface)

```swift
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
public func presentationDetents(_ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> some View
@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
public static func enabled(upThrough detent: PresentationDetent) -> PresentationBackgroundInteraction
@available(iOS 17.0, macOS 14.0, *)
public func inspector<V>(isPresented: Binding<Bool>, @ViewBuilder content: () -> V) -> some View where V : View
public func inspectorColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
public func backgroundExtensionEffect() -> some View
@available(iOS 26.0, *)
public func tabViewBottomAccessory<Content>(@ViewBuilder content: () -> Content) -> some View where Content : View
@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
public static var search: TabRole
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
public func searchSuggestions<S>(@ViewBuilder _ suggestions: () -> S) -> some View where S : View
```

---

## 8. Sources

**Apple user guides**
- **iPhone (iOS 27 guide):**
  - [Get started](https://support.apple.com/guide/iphone/get-started-with-maps-iph6ef6ef377/ios)
  - [Set up Maps](https://support.apple.com/guide/iphone/set-up-maps-iph10d7bdf26/ios)
  - [Use Maps](https://support.apple.com/guide/iphone/use-maps-iph02f94fc1c/ios)
  - [Driving directions](https://support.apple.com/guide/iphone/get-driving-directions-ipha84a94043/ios)
  - [Stops](https://support.apple.com/guide/iphone/change-or-add-stops-to-your-route-iph837d13d03/ios)
  - [Route overview](https://support.apple.com/guide/iphone/view-a-route-overview-or-a-list-of-turns-iph1b3553719/ios)
  - [Walks and hikes](https://support.apple.com/guide/iphone/save-walks-or-hikes-iph3d7ebd491/ios)
  - [Offline maps](https://support.apple.com/guide/iphone/download-offline-maps-iphcfb5f5bc6/ios)
  - [Immersive views](https://support.apple.com/guide/iphone/explore-maps-with-immersive-views-ipha937272d1/ios)
  - [Nearby](https://support.apple.com/guide/iphone/find-nearby-attractions-restaurants-services-iphbaf51b2c0/ios)
  - [Place info](https://support.apple.com/guide/iphone/get-information-about-places-iph8c9c2528b/ios)
  - [Places and notes](https://support.apple.com/guide/iphone/add-places-and-notes-to-your-places-iph6838243e8/ios)
  - [Pins](https://support.apple.com/guide/iphone/mark-a-location-with-a-pin-iphfa7286b57/ios)
  - [Custom guides](https://support.apple.com/guide/iphone/organize-places-with-custom-guides-iph0a53d4d7f/ios)
  - [Share ETA](https://support.apple.com/guide/iphone/share-your-estimated-time-of-arrival-iph65c86df8c/ios)
  - [Weather](https://support.apple.com/guide/iphone/get-weather-info-iphbe0a968ca/ios)
- **iPad (iPadOS 27 guide):**
  - [Get started](https://support.apple.com/guide/ipad/get-started-with-maps-ipadd541a6af/ipados)
  - [Use Maps](https://support.apple.com/guide/ipad/use-maps-ipad927bce1c/ipados)
  - [Place info](https://support.apple.com/guide/ipad/get-information-about-places-ipad58171d60/ipados)
  - [Immersive views](https://support.apple.com/guide/ipad/explore-maps-with-immersive-views-on-ipad-ipadddf3602e/ipados)
- **Mac (macOS 27 guide):**
  - [Welcome](https://support.apple.com/guide/maps/welcome/mac)
  - [Set up](https://support.apple.com/guide/maps/set-up-maps-mps9e1cde143/mac)
  - [Directions](https://support.apple.com/guide/maps/get-directions-mps4d8a6bd2f/mac)
  - [Search](https://support.apple.com/guide/maps/search-for-locations-and-places-mps724f1a39a/mac)
  - [Save places](https://support.apple.com/guide/maps/save-places-mpsa4871840a/mac)
  - [Pins](https://support.apple.com/guide/maps/mark-places-with-pins-mps940f50a65/mac)
  - [Walks and hikes](https://support.apple.com/guide/maps/save-walks-or-hikes-mps146bf6544/mac)
  - [Appearance](https://support.apple.com/guide/maps/change-the-appearance-of-your-maps-mpsaf9c43d8f/mac)
  - [Immersive views](https://support.apple.com/guide/maps/explore-immersive-views-mps9a83e0730/mac)
  - [Keyboard shortcuts](https://support.apple.com/guide/maps/keyboard-shortcuts-and-gestures-mps36380d1ed/mac)
- **Marketing:** [apple.com/maps](https://www.apple.com/maps/). It reads older than iOS 27 (it still lists Flyover); used only where noted.

**Apple developer documentation**
- [MapKit for SwiftUI](https://developer.apple.com/documentation/mapkit/mapkit-for-swiftui)
- [MKDirections](https://developer.apple.com/documentation/mapkit/mkdirections)
- [MKLocalSearchCompleter](https://developer.apple.com/documentation/mapkit/mklocalsearchcompleter)
- [openMaps(with:launchOptions:)](https://developer.apple.com/documentation/mapkit/mkmapitem/openmaps(with:launchoptions:))
- [Unified Map URLs](https://developer.apple.com/documentation/mapkit/unified-map-urls)
- [MKError.Code.loadingThrottled](https://developer.apple.com/documentation/mapkit/mkerror/code/loadingthrottled)
- [MKMapSnapshotter](https://developer.apple.com/documentation/mapkit/mkmapsnapshotter)
- [MKMapItemDetailViewController](https://developer.apple.com/documentation/mapkit/mkmapitemdetailviewcontroller)
- [PlaceDescriptor](https://developer.apple.com/documentation/geotoolbox/placedescriptor)
- Release notes: [iOS 26](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-26-release-notes), [iOS 27](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes)

**Human Interface Guidelines**
- [HIG Maps](https://developer.apple.com/design/human-interface-guidelines/maps)
- [HIG Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)

**WWDC sessions**
- [WWDC23 10043 Meet MapKit for SwiftUI](https://developer.apple.com/videos/play/wwdc2023/10043/)
- [WWDC24 10097 Unlock the power of places with MapKit](https://developer.apple.com/videos/play/wwdc2024/10097/)
- [WWDC25 204 Go further with MapKit](https://developer.apple.com/videos/play/wwdc2025/204/)
- No WWDC26 MapKit session is listed on [developer.apple.com/videos/maps-location](https://developer.apple.com/videos/maps-location).

**Apple Developer Forums**
- [786947 rate limits (Frameworks Engineer)](https://developer.apple.com/forums/thread/786947)
- [765857 offline maps for apps](https://developer.apple.com/forums/thread/765857)

**Non-Apple sources** (used only where marked UNVERIFIED)
- [MacRumors iOS 27 Maps](https://www.macrumors.com/guide/ios-27-maps/)
- [9to5Mac, 29 July 2026](https://9to5mac.com/2026/07/29/apple-maps-in-ios-27-makes-my-favorite-recent-feature-even-better/)

## 9. Still UNVERIFIED

1. The exact order and contents of the iPhone map-control stack, and where the weather icon sits.
2. All sheet detent heights in Maps, and whether the map stays interactive at the medium detent.
3. Whether the iPad search surface is a floating card or a docked sidebar on iPadOS 27, and its width. The current iPad "Search for places" page redirected to the guide's welcome page and could not be read.
4. Where the Mac place card appears (a floating card beside the sidebar is assumed).
5. Where the "picture or initials" account button sits on iPhone.
6. Whether Maps' navigation Live Activity appears on iOS 27 as on earlier versions.
7. The iOS 27 Maps features reported only by non-Apple sources: Trending Restaurants, Suggested Places counts, natural-language routing, and improved offline maps.
8. How far ahead MapKit's traffic-aware `departureDate` estimates reach.
9. How much tile cache MapKit keeps for third-party apps offline.
10. Whether any Maps URL opens the offline-download screen directly.
11. Whether `mapItemDetailSheet` presented from inside an always-on sheet looks right on iPhone.
12. Whether Maps vends an `MKMapItem` when you drag a place out of Maps into another app.
13. The performance figures in acceptance tests 5 and 23. They are targets, not measurements.
