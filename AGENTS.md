# Moves — Agent Instructions

This file is shared by Cursor and Claude Code (`CLAUDE.md` is a symlink to it). Read it before changing anything.

Product direction, workstreams, and per-agent task briefs live in **`PLAN.md`**. Pick a workstream there before starting feature work.

Upstream review, selected adaptations, and pending Mac/multi-device integration decisions live in **`UPSTREAM.md`**. A reviewed upstream tip is not necessarily integrated. Preserve the fork’s schema and safety fixes when bringing in upstream work.

## What this repo is

Moves is a **private on-device timeline app** (SwiftUI + SwiftData). It records visits and movement, infers transport mode, and optionally uploads new points to Dawarich, Reitti, GeoPulse, OwnTracks Recorder, or Traccar.

This clone is Roger’s fork of [holgerkrupp/Moves](https://github.com/holgerkrupp/Moves). Signing identity is **not** in tracked files: `Config/Moves.local.xcconfig` (gitignored) sets team `R73F7TNT65` and prefix `com.okgodoit`, while the tracked `Config/Moves.xcconfig` keeps upstream’s `de.holgerkrupp` / `46D3VYP253` defaults. Changes are therefore upstream-safe by construction — **never hardcode a bundle ID, App Group, iCloud container, or team ID anywhere else**.

## Tooling

| Need | Use |
|---|---|
| Xcode | 27.x (this machine: 27.1 / iOS 27.1 SDK). Deployment target is **iOS 26** / watchOS 26. |
| Project | `Moves.xcodeproj`, scheme **Moves** (embeds Widgets + Watch). |
| Simulator default | iPhone 18 Pro, iOS 27.0 (`159ACCC1-78B1-4E1A-9BDE-F1315C3FE5B2`) |
| Physical iPhone | **G17**, iPhone 17, iOS 27.0, UDID `00008150-000534E2368A401C`. Developer Mode is on. |
| Not usable | **SlatePad** (iPad Air 5, iOS 18.7) is below the iOS 26 deployment target. |

SPM package: `CloudDataPresence` from `https://github.com/holgerkrupp/CloudDataPresence` (branch `main`). Xcode resolves it on first build.

`Scripts/generate-icon-previews.sh` is an **always-run** build phase. It refreshes icon picker previews from `Moves/Icons/*.icon` via private CoreUI. If a future Xcode breaks it, export PNGs from Icon Composer into `Moves/Assets.xcassets/iconPreviews` by hand.

Debug builds compile the whole module at once (`SWIFT_COMPILATION_MODE = wholemodule` in the project's Debug settings). Do not turn that off: compiled file by file, a `#Predicate` that compares a model relationship with `nil` (`$0.dayTimeline != nil`) fails in whichever files are rebuilt apart from the model (`requires that 'DayTimeline' conform to 'Equatable'`), while a clean build of the same code passes. It hit `PlacesIndex.swift` and `ReviewInboxView.swift` in simulator and device builds. Tests that read `import-staging/` are skipped in a worktree, where that gitignored folder does not exist, so run the full suite in the main checkout after merging a worktree branch.

## Identity and signing (read this before changing identifiers)

`Config/Moves.xcconfig` is the **single source of truth**. Everything derives from one setting:

```
MOVES_BUNDLE_ID_PREFIX = de.holgerkrupp   # tracked default (upstream)
MOVES_APP_BUNDLE_ID       = $(MOVES_BUNDLE_ID_PREFIX).Moves
MOVES_APP_GROUP_ID        = group.$(MOVES_APP_BUNDLE_ID)
MOVES_ICLOUD_CONTAINER_ID = iCloud.$(MOVES_APP_BUNDLE_ID)
```

It ends with `#include? "Moves.local.xcconfig"`, a gitignored per-developer override (template: `Moves.local.xcconfig.example`). It is wired as the **project-level** base configuration for Debug and Release, so `DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER` no longer appear in `project.pbxproj`.

How each layer reads it:

| Layer | Mechanism |
|---|---|
| Targets | `PRODUCT_BUNDLE_IDENTIFIER = $(MOVES_APP_BUNDLE_ID)` plus a `.widgets` / `.watchkitapp` / `.watchkitapp.widgets` suffix |
| Entitlements | `$(MOVES_APP_GROUP_ID)`, `$(MOVES_ICLOUD_CONTAINER_ID)`, `$(TeamIdentifierPrefix)$(MOVES_APP_BUNDLE_ID)` |
| Info.plist values | `$(PRODUCT_BUNDLE_IDENTIFIER)` for BGTask IDs and `CFBundleURLName`; `MovesAppGroupIdentifier` / `MovesCloudKitContainerIdentifier` keys expose them to Swift |
| Swift | `MovesAppIdentity` (compiled into app, widgets, watch app, watch widgets) reads those Info.plist keys; `MovesAppIdentity.bundleIdentifier` covers log subsystems and BGTask IDs |

Xcode expands `$(SETTING)` in plist and entitlement **values but not dictionary keys**, and `NSUbiquitousContainers` is keyed by the container ID. That one case goes through `INFOPLIST_PREPROCESS = YES` with the macro `MOVES_ICLOUD_CONTAINER_KEY`. Two traps if you touch this:

- `INFOPLIST_OTHER_PREPROCESSOR_FLAGS = -traditional` stops `cpp` from treating the `//` in the plist DOCTYPE as a comment.
- Never name the macro after a build setting the plist also references. `cpp` runs **before** build-setting expansion, so a macro named `MOVES_ICLOUD_CONTAINER_ID` also rewrites the text inside `$(MOVES_ICLOUD_CONTAINER_ID)`, and Xcode then expands a setting that does not exist — silently yielding an empty string.

After changing any of this, check the built plists rather than trusting the build to fail:

```sh
plutil -p ~/Library/Developer/Xcode/DerivedData/Moves-iphone/Build/Products/Debug-iphoneos/Moves.app/Info.plist \
  | rg "Moves(AppGroup|CloudKit)|NSUbiquitousContainers|BGTask" -A2
```

To build under a different account: `cp Config/Moves.local.xcconfig.example Config/Moves.local.xcconfig`, set the prefix and team, then build to a device once with an Apple ID in **Xcode → Settings → Accounts**. Automatic signing registers the App ID, App Group, and iCloud container. First device run may prompt **Trust This Developer**.

A new target (for example the Quick Look extensions) needs its App ID and profile registered once. Xcode 27's command-line `xcodebuild` can report `No Accounts` even while Xcode → Settings → Apple Accounts is signed in; build once from Xcode with destination G17, and `Scripts/install-iphone.sh` then reuses the cached profiles.

Without the iCloud entitlement, Core Data aborts the process (`SIGTRAP` on `com.apple.coredata.cloudkit.queue`) instead of throwing. `MovesApp.allowsCloudKitContainer()` therefore inspects `embedded.mobileprovision` first and falls back to a local-only store. It **fails open** when no profile is embedded, because App Store builds have none and are signed from the project entitlements.

## Build / test / run

From the repo root. Prefer XcodeBuildMCP when it is available (session defaults live in `~/.xcodebuildmcp/config.yaml` and `.xcodebuildmcp/config.yaml`).

**Simulator tests** (unit tests in `MovesTests`; last verified: all passing on iPhone 18 Pro / iOS 27):

```sh
xcodebuild test -project Moves.xcodeproj -scheme Moves \
  -destination 'platform=iOS Simulator,id=159ACCC1-78B1-4E1A-9BDE-F1315C3FE5B2'
```

**Simulator run:** scheme `Moves` → iPhone 18 Pro. Simulator uses an **in-memory** store and seeds demo days (`SimulatorDemoDataSeeder`). Allow Location / Motion when prompted; demo data is already visible.

**Device run:** unlock G17 first (`devicectl` cannot launch while the device is locked), then:

```sh
./Scripts/install-iphone.sh
```

Optional: `DEVICE_UDID=... ./Scripts/install-iphone.sh`.

## Layout (where to edit)

| Area | Files |
|---|---|
| Bundle IDs, App Group, iCloud container, team | `Config/Moves.xcconfig`, `Moves/MovesAppIdentity.swift` |
| App entry, SwiftData / CloudKit container | `Moves/MovesApp.swift` |
| Timeline UI, maps, day paging | `Moves/ContentView.swift`, `Moves/MovesRootView.swift`, `Moves/TimelineTabView.swift`, `Moves/MovesTimelineViews.swift`, `Moves/MovesJumpToDateView.swift`, `Moves/MovesDetailViews.swift` |
| Map tab | `Moves/MapTab/` (`MapTabView`, range pill/sheet/scrubber, layer chips, `MapWindowLoader`, `VisitedCellStore`); `ShareMapAggregate.swift` per-day buckets. Heat and Fog draw only from the tile pyramid (`MapTab/Tiles/`), kept in Application Support because iOS empties Caches; a month never built draws nothing, so first builds are not paused for heat or Low Power Mode. `MapTileBackgroundTask` brings the pyramid up to date while the phone charges and is idle. The pyramid belongs to `ModelContainer.timelineConfiguration`, never `configurations.first` (a set: on some launches that is the map cache store, and every flip wiped the pyramid). |
| Places tab | `Moves/PlacesTab/` (`PlacesTabView`, `PlaceDetailView`, `OccupancyChartView`, `PlacesIndex`); geocode backfill is `Moves/PlaceGeocodeBackfill.swift` |
| Countries and cities | `Moves/InsightsTab/` (`InsightsWorldView`, `InsightsRegionView`, `WorldMapView`, `InsightsGeography`, `WorldCityIndex`). A stay's country and city are worked out offline from the bundled borders and `Moves/WorldCities.tsv` (GeoNames, rebuilt by `Scripts/build-world-cities.py`); geocoded localities are often wards or suburbs, so never list them as cities. |
| Insights tab & search | `Moves/InsightsTab/` (`InsightsTabView`, `InsightsSnapshot`, Connections); `Moves/MovesSearchView.swift`, `Moves/SearchQueryParser.swift`. Visit/journey aggregates remain in `Moves/MovesStatisticsSearchView.swift`. |
| Year in review | `Moves/YearInReview/` (read its `README.md`): questions, "Check the facts", the scrapbook and neon story frames, still and video share. Insights → Year in review; `moves://year-review/<year>`. Never writes the timeline store; answers and confirmed flights live in Application Support/YearReview. Every word is in `YearReviewCopy.json` and `YearReviewFlowCopy.json`. |
| Flight video | `Moves/YearInReview/FlightFilm/` (see "Flight video" in `Moves/YearInReview/README.md`): the year's flights over a 3D globe, previewed live and saved as an MP4. Insights → Flight video, or the story's menu; `moves://flight-video/<year>`. `FlightFilmPlan` decides everything about a moment; the renderer only draws it. Metal shaders are compiled from text at first use, so no Metal toolchain is needed to build. |
| Named trips | `Moves/Trips/` (`TripListView`, `TripDetailView`, `SaveTripSheet`, `TripRangeStats`); `NamedTrip` in `VisitedLocation.swift`. Insights has a Trips row; Map range pill menu → Save as trip; `moves://trip/{uuid}` / `moves://trips`. |
| Corrections, Review inbox, undo pill | `Moves/TimelineItemActions.swift`, `Moves/TimelineEditController.swift`, `Moves/PlaceRenameSheet.swift`, `Moves/EditTimesSheet.swift`, `Moves/SplitSheet.swift`, `Moves/ReviewInboxView.swift`, `Moves/UndoToast.swift`, `Moves/NearbyPlaceSuggester.swift` |
| Route matching / path policy | `Moves/RoadRouteMatcher.swift` (`RoadRouteMatcher`, `RouteMatchPlausibility`, `DirectionsProvider`); Path control in `MovesDetailViews.swift`; Settings → Map Appearance Path level |
| Models + repository | `Moves/VisitedLocation.swift` (`DayTimeline`, `VisitPlace`, `MoveSegment`, `LocationSample`, `KnownPlace`, `PhotoAttachment`, `PlaceCorrectionEvent`, `VisitedCell`, `NamedTrip`) |
| Place learning | `Moves/PlaceLearningEngine.swift` (resolve / learn / negatives / merge / clampRadius); hooked from `DefaultTimelineAssembler.ingestVisit` and `SwiftDataTimelineRepository`. Places tab occupancy, merge, and shrink consume these APIs. |
| Photos | `Moves/Photos/` (`PhotoLibraryService`, `PhotoHistoryImporter`, `PhotoHistoryImportJob`, `PhotoFixes`, `PhotoAttachmentQuery`, Settings → Photos). A stay row and a trip page show photos as one `PhotoCollage`; `PhotoPicks` chooses its five tiles: favorites first, then random photos far apart in time, the same ones every time. Favorites are a signal only, never marked with a heart (Roger's rule). `PhotoTile` draws the picture as an overlay: a `scaledToFill` image in a stack grows past its frame and covers the text around it. `PhotoStills` loads pictures on its own queue. "Open in Photos" uses the undocumented `photos-navigation://search?searchTerm=December 22 2026` (no comma: Photos stops reading there); links to one photo crash Photos on iOS 27.0. Read-only PhotoKit; Limited Library explained in Settings. Never modifies the library. Named trips (WS9b) lens `PhotoAttachment` rows in a date range — they do not copy photos. See "Photos as location" below. |
| Timeline day map | `Moves/TimelineDayMap.swift`: one long-lived `MKMapView` for the whole day pager (`TimelineDayMapModel`), with snapshots standing in on the neighboring pages. Do not go back to one SwiftUI `Map` per day page: those cost a watchdog kill on the phone. The pager (`dayPager` in `ContentView.swift`) measures the full width first and gives it to every page; pages sized with `containerRelativeFrame` grew after the pager was placed and in landscape showed the wrong day. |
| Which day a row belongs to | `Moves/PlaceTimeZone.swift`, `Moves/TimelineDayRepair.swift`. A stay, trip, fix, or photo is filed on the local calendar day of the place where it happened (`dayTimeline(for:at:)`), and a day's times are shown on that day's own clock (`.timelineClock(zone)`). Lists that mix days and places (Places, Search, Connections, Review, trip days, Spotlight entities) format each row with `PlaceClock` on the row's own zone, name the zone ("· PDT") only when it is not the phone's, and label or group a day by `calendarDate(in:)`, never `dayStart` on the phone's clock. Occupancy and Insights hour charts count hours where each stay or trip happened. A moment jump (`requestedJumpMoment`) opens the day filed where the person was then. |
| Timeline lookup / schema upgrade | `Moves/TimelineLocator.swift`, `Moves/TimelineSchemaUpgrader.swift` (version 10; a new step reports progress to `TimelineUpgradeProgress`) |
| Route rendering / speed shading | `Moves/RouteRendering.swift`, `Moves/SpeedProfileBuilder.swift` |
| Settings, export, integrations | `Moves/MovesSettingsView.swift`, `Moves/DawarichSync.swift`, `Moves/WebhookSync.swift` (generic webhook), `Moves/MovesZipArchive.swift` (zip export/import) |
| iCloud status, privacy zones | `Moves/CloudDataPresencePublisher.swift` (Settings → iCloud; also `ICloudSyncSchedule` and `ICloudSyncBackgroundTask`, which decide when the store mirrors: see Battery), `Moves/PrivacyZones.swift` (Home/Work circles on share cards and exports) |
| Imports | `Moves/Import/` (Google Timeline: `GoogleTimelineImporter`, `GoogleTimelineDocument`, streaming `Records.json` scanner, zip reader); `Moves/OnboardingFlow.swift`; `Moves/TimelineArchiveImport.swift` (Moves GPX+GeoJSON+CSV+zip); `Moves/LocationLogImport.swift` + `Moves/RouteFileImport.swift` (any timestamped GPX/TCX/KML log → stays, moves, speed-based modes, geocoded names; bulk writer is `importLocationLog` in `VisitedLocation.swift`). Real-file fixtures live in gitignored `import-staging/` and `MovesTests/Fixtures/`; Google Timeline unit fixtures are `MovesTests/Fixtures/GoogleTimeline/`. |
| Location capture, motion, route tracking | `Moves/LocationChange.swift` (`MovesLocationCaptureManager`), `Moves/CapturePolicy.swift`, `Moves/CaptureIngestPipeline.swift`. Balanced and Detailed stop standard location updates at a settled stop once the departure circle is registered and Background App Refresh is available. Region exit, visits, and significant changes can wake capture. While a trip is followed or a coarse keep-alive session is needed, Core Location gets **no distance filter** (`CaptureConfiguration.asksForEveryFix`; `CaptureDistanceGate` filters in the app): using a distance filter together with significant-change monitoring left three fixes every five to eight minutes of a walk on the phone. A healthy trip logs a "Trip heartbeat" every 60 s; gaps of minutes mean the app was suspended. The pipeline is one serial queue; fixes are written past a job that has stalled, and every lookup that can hang in the background (place names, Core Motion) goes through `BoundedWait`. The capture manager writes "Trip heartbeat" and "Stop heartbeat" lines to `DiagnosticsLog` (`Library/Caches/Diagnostics/moves.log` in the App Group container); read those first when a walk or drive is missing. Everyday capture, at every level, never shows the blue location indicator in the Dynamic Island and never holds a `CLBackgroundActivitySession` (iOS shows the indicator for as long as one is held); only manual Route Tracking may (`CaptureConfiguration.showsLocationIndicator`, guarded by `CapturePolicyTests`). This is Roger's hard rule. Builds 67–72 broke it, and an install that killed the app mid-trip left the pill showing all day until a restart. |
| Stops and trips from stored fixes | `Moves/SampleStayInference.swift`; `reconcileSampleStays` in `VisitedLocation.swift`, driven by `DefaultTimelineAssembler`. It rebuilds the last week on every location batch, so it must leave corrected, imported, and reviewed items alone, and `RemovedTimelineSpan` records what the person removed so fixes don't bring it back. A check on a stored trip (`shouldDeleteAutomaticMove`, `storedTripRefresh`) must use the evidence the trip was built with (steps, path, parts), or every pass retires the trip and builds it again. |
| Timeline assembly / transport inference | `DefaultTimelineAssembler` in the location/timeline sources; tests in `MovesTests/TimelineAssemblerTests.swift` |
| Background memory | `Moves/MemoryRelief.swift`: a second after the scene goes to the background, and on every memory warning, owners of rebuildable state observe `movesReleaseRebuildableMemory` (Map bitmaps, ranges, and tile connections; day-map snapshots and routes; Places and Insights rows) and keep only what is on screen, then freed pages are returned; capture heartbeats return them again while away. Insights and Places wait for the return instead of re-reading history on saves made while away. MapKit's tile and label caches (40–60 MB) cannot be released: SwiftUI does not remove views while the scene is in the background, and a posted memory warning does not purge them. Each release logs "Released rebuildable memory … → … MB". |
| App Intents / Siri / Action button | `Moves/MovesAppIntents.swift` |
| Widgets + Live Activity | `Moves Widgets/` (route Canvas from `TimelineWidgetSnapshot.routePoints`; Live Activity uses the mode palette) |
| Watch companion GPS | `Moves Watch App/` (today’s route uses mode color assets); `Moves/WatchRouteTransferQueue.swift` serializes durable transfers |
| Adaptive / iPhone Duo layouts | `ContentView.swift` (`LandscapeSplitView`, `MovesDetailArrangement`), `MovesDetailViews.swift`, `MovesTimelineViews.swift`; design and verification in `duo.md` |
| Optional calendar sync | `Moves/CalendarSync.swift`; Settings → Calendar. Dedicated Moves calendar, names and times only, explicit account/start-date selection, off by default. |

Keep capture, Live Activity, uploads, and SwiftData writes **independent of view identity**. Fold/open/rotation must not tear down `MovesLocationCaptureManager`.

## Visual quality

Polish is a release requirement, including on normal iPhones. Inspect rendered
screens, not only accessibility labels or passing tests. Check small, standard,
and large phone sizes, portrait and landscape, larger text, keyboard-visible
forms, long names, empty states, and populated history. Exercise the main tabs,
details, corrections/Undo, search, and changed settings/import flows. Keep labels
readable, touch targets usable, disclosure arrows singular, and maps visible
beside their controls. Save before/after evidence using synthetic data; keep real
phone screenshots private. Report exactly what was inspected and what remains.
Further iPhone Duo work is low priority; Roger's everyday iPhone experience takes
precedence. See `docs/VISUAL-QA.md` for the current coverage record.

## Product constraints

- Timeline data stays on-device; CloudKit is the user’s **private** container, not a public database.
- Automatic integration uploads send **new** points only; backfilling local history needs an explicit per-destination confirm.
- Export (GPX / GeoJSON / CSV) and App Intent export require user action; export via Siri/Shortcuts requires device authentication.
- Spotlight `IndexedEntityQuery` donates place name + visit time only — never coordinates or comments.
- Background modes: visit monitoring + significant location changes; temporary high-accuracy route tracking is opt-in and shows a Live Activity.

## Battery

Measure before changing capture. A sysdiagnose (`xcrun devicectl device sysdiagnose`) holds
iOS's own ledger in `logs/powerlogs/*.PLSQL` (sqlite): `PLLocationAgent_EventForward_ClientStatus`
lists every location request Moves made with the accuracy iOS saw, `PLLocationAgent_EventBackward_GPSPower`
when the GPS chip ran, `PLCoalitionAgent_EventInterval_CoalitionInterval` the processor time,
and `PLBatteryAgent_EventBackward_Battery` the current drawn. Settings → Battery is too coarse.
What that record showed on Roger's phone (Dec 2026, builds 93–103):

- A standard session at 100 m with no distance filter keeps the GPS chip on and delivers a
  fix every second, all day. Lowering accuracy does not rest the chip; only stopping the
  session does. At a settled stop with the departure circle registered, updates are stopped.
- A map that shows the blue dot (`MKMapView.showsUserLocation`, `UserAnnotation()`,
  `CLLocationUpdate.liveUpdates()`) asks for best accuracy for as long as the process runs,
  over whatever capture asked for. Each of them is on only while the scene is in front.
- iOS ends the app at most stops and starts it again in the background when the person
  leaves, about eight times a day. Nothing that start does may assume a screen: the
  timeline's views are not built until the scene first comes forward (`SceneForeground`),
  the last full-week rebuild and the photo check's state are kept between launches
  (`WeekRebuildRecord`, `PhotoRecentPassGate.Record`), and the widgets and the watch follow
  the stay rebuild (`afterRebuild`), not the timeline view's saves. A start nobody saw
  logs "Started in the background: timeline waits" and holds about 24 MB; the timeline
  with its map holds several times that. The simulator cannot start an app in the
  background: launch with `SIMCTL_CHILD_MOVES_START_UNSEEN=1`, open another app, and
  come back, and the first time in front stands in for that start.
- The log itself was the biggest reader (Dec 22, build 110). `DiagnosticsLog` filled its file
  from `OSLogStore`, which goes through the whole phone's log on every read: 2.5 GB and about
  5 seconds of processor time, by a helper (`OSLogService`) billed to Moves, at 5 and 30
  seconds into every start and every five minutes of a trip, 80–100 GB a day. Lines were
  still lost when iOS ended the app between reads. Log with `MovesLogger`, which appends each
  line to the file as it is logged; a plain `Logger` line never reaches the file. Never read
  `OSLogStore` in the app. To see a helper's cost, record the phone with
  `xcrun xctrace record --template "Activity Monitor" --device <udid> --all-processes`.
- The iCloud mirror was the biggest cost on battery (Dec 10, build 106): every mirrored row
  carries about 3 KB of sync metadata (`ANSCKRECORDMETADATAENCODEDRECORDASSET`, 1.57 GB of
  a 1.8 GB store, while the timeline itself is about 80 MB), every save during a trip
  started an upload (one every 30–60 s), and imports or uploads that iOS cut off in the
  background (`NSCocoaErrorDomain` 134419) started over and wrote 1.5–4 GB each time Moves
  was opened, 15.5 GB in one afternoon. The mirror's own run log is the `ANSCKEVENT`
  table in the store (type 1 import, 2 export, with error domain and code); uploading went
  from under an hour a week to 39 hours the week the photo-history and Google imports
  landed. Sync is now low priority (`ICloudSyncSchedule`, Roger's rule): a process opens
  the store with the mirror only on the charger, on Wi-Fi, out of Low Power Mode, and
  eight hours or more after the last complete sync; `ICloudSyncBackgroundTask` asks iOS
  for such a launch during downtime and keeps it up until the mirror is quiet. Every other
  process is local-only and the store's change history carries its changes to the next
  mirrored launch. Do not open the store with the mirror unconditionally again. A power
  log's `PLCoalitionAgent_EventInterval_CoalitionInterval` row for Moves shows the cost
  directly: `byteswritten` and `bytesread` per five minutes.
- Route matching (directions requests) runs only on the charger.
- Spotlight is sent only the stays that changed: `SpotlightIndexRecord` keeps what it last
  received for each stay. Up to build 110 one new stay re-donated all 23,000, about 50
  seconds of `searchd` at most openings.
- Ask PhotoKit for photos by date and nothing else, and check the kind in code. Up to build
  117 the fetch also said `mediaType == image OR mediaType == video`, which made `assetsd`
  go through the whole library: 10 to 12 seconds for the last three days of 381,000 items
  on Roger's phone, up to 2.6 GB a look, against 4 milliseconds by date alone (timed on the
  phone, Dec 22). Time a new kind of fetch on the phone; the simulator's small library
  hides this. With Moves closed and off the charger there is at most one look an hour
  (`PhotoRecentPassGate`); opening Moves or plugging in looks sooner. Any change to the
  library asks for a look, a screenshot too, so a look reads the last days first and stops
  there when they hold no photo the last full look did not weigh (105 of 235 looks in
  December). The log has each look's time.
- Place names and addresses (`PlaceGeocodeBackfill`) are looked up newest first. Off the
  charger only the last two weeks are; the thousands of older spots photo history left are
  for the charger and the overnight task, which up to build 112 skipped addresses. Work
  that runs for minutes plans on a context it lets go of first: this one held all 24,000
  stays, 100 MB, at every opening.
- A throttled or debounced publisher a view listens to is a `static let` with `.share()`.
  Built in `body`, it is replaced on each redraw: its limit starts over (the Spotlight read
  of every stay was not held to its half minute) and the change it was holding is lost
  (today's page stayed on "Nothing recorded yet", the header on old totals). Listen to
  `ICloudSyncSchedule.arrivals`, not `NSPersistentStoreRemoteChange`, which the store also
  posts for the app's own saves.
- The timeline tables had no indexes up to build 111 (194,000 fixes, 146,000 photos), so
  storing one fix read the whole table twice, on the main thread: 255 photo fixes took 28
  seconds on the phone. SwiftData applies `#Index` only when it creates or migrates a store,
  and adding one does not count as a change that needs migrating (a test that opens a copy
  of the store with another schema does migrate it, and so hides what the app's store
  lacks). So every index is declared twice: `#Index` on the model for new stores, and
  `TimelineStoreIndexes.all` for the rest, which `addMissing` adds before the store opens.
  A test compares the two lists. A new lookup by a property that neither lists reads the
  whole table.
- Nothing that must happen on time may need one of Swift's shared worker threads. On
  Dec 13 and 17 something blocked all of them (most likely the old log reads; not proven)
  and rebuilds stood still for 10 and 25 minutes, along with every `Task.sleep`, the limits
  on the rebuild's own questions, and the settle check that rests the GPS. A task that has
  waited, on the main actor too, passes through one of those threads before it goes on, so a
  timer alone is not enough. Capture's timers are `CaptureTimer` (main queue, no task),
  `BoundedWait` keeps time on its own queue, capture's long tasks (the pipeline and the
  rebuild) start with `CaptureExecutor` as their preferred executor, and code that blocks
  (PhotoKit, file coordination) runs on a queue of its own, never in a plain actor or a
  detached task. `WorkerThreadWatch` logs "Worker threads have not answered" if it happens
  again, with what capture was doing.
- The capture policy itself was not the waste: on build 103 the sessions that looked like
  false starts were a real departure underground, where fixes are too poor to show movement.
  Do not shorten the settle times on that evidence.
- iOS can report leaving the departure circle on one bad Wi-Fi fix a few hundred meters off
  (Dec 22, twice in ten minutes, 20 seconds after settling). `CaptureStateMachine.neverLeft`
  settles again after a minute of good fixes at the settled point; vague fixes never count,
  so a real departure underground is still followed. Such exits were about 3% of GPS time in
  two weeks. They mattered more to the timeline: the bad fixes drew a 1.5 km detour and hid
  the stop. `SampleStayInference.vagueJumps` leaves them out of the stay rebuild (about 50
  jumps in 194,000 stored fixes).
- Copying the phone's store to the Mac and installing took about 0.5 Wh in nine minutes and
  the display fell from 27% to 19%. Back up and install only while the phone is charging.
- `Scripts/install-iphone.sh` builds the Debug configuration with the optimizer on.

## Store safety

Never hold a model across a delete on another context: touching a row another context deleted aborts the process (`SwiftData/BackingData.swift: This model instance was invalidated`), and nothing can catch it. Long background reads copy values out of a prefetched fetch (see `ShareMapAggregateBuilder`). Use `MovesApp.sharedContainer()`; a second container means a second CloudKit mirror on one file. Anything that deletes rows in bulk at launch goes in `TimelineSchemaUpgrader`, which holds back the timeline UI and background work until it finishes.

The stay rebuild runs on its own context while the timeline is on screen, so it **retires
rows instead of deleting them** (`TimelineRetirement`, `retire(_:)` in `VisitedLocation.swift`).
A retired stay or trip is kept, detached, has no `dayTimeline`, and carries a mark (a trip's
`retired-` dedupe key, a stop's `"retired"` review state). `purgeRetiredRowsIfAny` deletes
marked rows at the next launch, before any view exists; a row with no day and no mark may be
one iCloud is still bringing in and is never purged. Three rules follow:

- Every fetch of `VisitPlace` or `MoveSegment` leaves retired rows out: use
  `FetchDescriptor.live(sortBy:)` or add `&& $0.dayTimeline != nil` to the predicate.
- Code that awaits keeps ids, not rows, and looks the row up again afterwards
  (`livePlace(id:)`, `RoadRouteMatcher.matchedCoordinates(moveID:in:)`).
- New code that removes automatic rows outside the launch upgrade retires them. Only
  actions the person takes on the view's own context delete.

To check a change against real history before it reaches a phone, back up the device (`xcrun devicectl device copy from --domain-type appGroupDataContainer --domain-identifier group.<bundle id> --source / --destination import-staging/device-backup-<date>/group-container`, which is gitignored). `StoreResilienceTests` then runs against that copy. Launching the simulator with `SIMCTL_CHILD_MOVES_SIMULATOR_STORE=<path to a copy of default.store>` opens that copy instead of demo data.

## Photos as location

`PhotoCaptureClassifier` tells a photo taken with the library owner's camera from one that
was saved, received, or imported: a camera photo's `addedDate` matches its capture time.
PhotoKit has no "taken on this device" flag, and screenshots and shared albums are dropped
at the fetch.

That rule alone cannot tell the owner's phone from a partner's in an iCloud Shared Library
(public PhotoKit exposes neither the library scope nor the camera model). `OwnDeviceLedger`
does it from the camera's file counter (`IMG_4317`): each device counts upward on its own,
screenshots share the counter and mark the owner's run, and a run alongside the owner's is
another device. Measured on a 381,000-item library with Shared Library ground truth (2023
on): 1.4% of the other phone's photos kept, 0.8% of the owner's dropped. When it cannot
tell (no file names, or no screenshots) `PhotoOriginLedger` falls back to the
added-when-taken rule.

Photos added long after they were taken (a Google Photos move brought 110,000 of them into
that library) are judged by `PhotoOriginLedger`, which puts everything on one counter
ordered by capture time. Backups keep the number (`IMG_4317(1).HEIC`), so older phones
continue the owner's run. A copy of a photo already there is skipped; a photo without a
counter is used only when it came in a large backup and predates the owner's counter. Two
rules keep wrong places out: where two runs put the owner in two places at once, the run
with fewer screenshots is dropped whole (`OwnDeviceLedger.contestedRuns`), and
`PhotoTrailFilter` drops fixes vaguer than 100 m and ones that need an impossible speed.
Known-wrong places left in that library: 85 of 182,000 photos used. Imports and the Google
Photos move left copies whose capture time is off by whole hours (`IMG_8306(2).JPG`, Beijing
time read as Pacific); they split the owner's run and a whole Nov 2017 trip was judged
another phone's. `ShiftedCopies` finds them (same number and place, whole quarter hours
apart, the copy its counter neighbors don't surround) and the same shift on the trip's
other photos; they count as duplicates. To see why the ledger decided anything, replay it on
the Mac against `~/Pictures/Photos Library.photoslibrary/database/Photos.sqlite` (same
library; asset UUIDs differ from the phone's): compile `OwnDeviceLedger.swift`,
`PhotoOriginLedger.swift`, and `PhotoAsset.swift` with `swiftc` and a small reader. Raise
`PhotoHistoryJob.currentRules` when the rules change; a finished import made by older rules
reads the library again by itself. Videos with a location count like photos (rules 4; three
videos were all that placed Roger in Brussels, Sep 2016), and a photo attached to a day but no
stay joins the stay an import pass makes or matches. The ledger is cached in
Caches while an import is under way, nowhere else. `OwnCameraRoster` reads the camera model from
originals already on the phone (first kilobytes only, never from iCloud), labels the
owner's phones over the years, drops a model that is a stranger to its month, and makes a
new model wait for three photos in a row before its fixes are used. Do not replace this
with private PhotoKit property sets without asking Roger: he chose public API only.

- **History.** `PhotoHistoryJob` (UserDefaults, never the timeline store) records the range
  and how far back the import has got. `PhotoHistoryImportRunner` runs it newest photo
  first, about 1,500 photos per step, one save per step; a step grows until it ends between
  outings so no stay is cut in two. Starting takes one tap and covers the whole library;
  from then on only the person's own Pause stops it. `PhotoLibraryController` runs steps
  while it holds a `WorkGrant` (on screen, a continued-processing task, an idle processing
  task, or the seconds after leaving or a location wake; see `PhotoHistoryBackgroundTask`)
  and the phone is charging (Roger's rule: the import is hard on the battery),
  each under a background-task assertion (a suspended write in the App Group container is a
  `0xdead10cc` kill). Photos that keep stopping a step are taken in smaller steps and after
  six tries passed over. New `PhotoHistoryJob` fields must decode with a default, or an
  update loses the import. `PhotoHistoryImporter.importStep` reads a
  step's visits, attachments, and removal tombstones once; do not reintroduce per-photo
  fetches or per-stay saves, which made the first importer take minutes per thousand
  photos. History samples are `.photoLibrary` and still never feed stay inference.
- **New photos.** Each look at the library (scene active, a PhotoKit change, or a new
  location batch, at most every three minutes, or every hour with Moves closed on battery)
  passes recent camera photos through
  `PhotoFixPlausibility`, which checks them against the phone's own fixes, and hands the
  accepted ones to `MovesLocationCaptureManager.ingestPhotoFixes` as `.cameraPhoto`
  samples. Those do feed stay inference, and are never uploaded automatically. A shared
  iCloud library or another device on the account can still pass the camera test; the
  plausibility check is the only guard.

## Google Timeline import

Semantic Location History is Google's own reading of `Records.json`, so it wins: a Records
fix inside any semantic visit or trip is covered wherever it lies, Records fill only the
gaps between them, each gap is segmented on its own, and in each hour only the device with
the most fixes is kept (a tablet at home otherwise draws zigzags). A `placeVisit`'s
`childVisits` are not imported: they cover the parent's hours. Google leaves coordinates out
of some visits, often confirmed Home/Work ones (56 in Roger's export, 252 hours); the
adjoining trip's end or start places them, else the likeliest `otherCandidateLocations`. After saving, photo-built
stops and trips the history covers are retired (`retirePhotoInferredItems`), except ones
the person named, commented on, confirmed, or dismissed; one the history matched becomes
`.imported` instead. A segment or Records move with no way of travel known that lasts over
six hours is a gap, not a trip (`ImportedHistoryGap`): Google writes these placeholders with
no activity and no path, one for five months in Roger's export, and they claim no hours so
Records can fill them. Google's own long walks and drives have a mode and stay. No trip runs
from a stop back to itself. Upgrade step 10 took both out of history already imported, but
the photo stops an earlier import had retired under them (59 in Sep–Oct 2012, inside the
181-day placeholder) were already gone; the photo-history re-read (rules 4) builds them again.
Check a change with the opt-in full run
(`TEST_RUNNER_MOVES_GOOGLE_FULL=1`, `GoogleTimelineFullImportTests`) against the export in
`import-staging/GoogleTimeline/full-2024-12/`: on build 81, 4 minutes on the Mac, 408 MB
peak, re-import adds nothing.

## Git hygiene

The upstream tree committed `build/`, `.DS_Store`, and `xcuserdata/`. This fork has a `.gitignore` for those; do not add more DerivedData or `*.xcuserstate`. Do not `git rm --cached` the historical `build/` tree unless the user asks for a cleanup commit.

`Config/Moves.local.xcconfig` is gitignored and holds this machine’s team ID and bundle prefix. Never commit it, and never move its values into a tracked file.

### Branches and unlanded work

`main` is the only long-lived branch, here and on GitHub, and the main checkout stays on it.
Agents are often interrupted and leave their work uncommitted. In December 2026 a finished
Settings rework sat uncommitted in the main checkout for days while builds 103–105 shipped
without it, and was nearly thrown away as a stale copy. So:

- **Start of every session:** run `./Scripts/unlanded-work.sh`. It lists uncommitted edits
  in every checkout, stashes, and branches (local or GitHub) with commits `main` lacks.
  Treat everything it finds as someone's unfinished work: read it, finish it, verify it,
  and land it, unless it is already on `main` in substance (check behavior, not diffs:
  rebases renumber builds and later commits rewrite the same lines). Ask Roger only when
  the work conflicts with something on `main` or its intent is unclear. Never discard
  uncommitted work you have not read; when in doubt, save it as a patch under
  `import-staging/` first.
- **While working:** use your own worktree and branch off `main`. Commit as you go, with
  `WIP:` commits if need be, so an interruption leaves commits, not loose edits. Never
  stash work you mean to keep.
- **Landing:** rebase on `main`, bump `CURRENT_PROJECT_VERSION`, fast-forward `main`, push
  `main`, then delete your branch (local and on GitHub) and remove your worktree.
- **End of every session:** run the script again. It must report nothing of yours. Work you
  could not finish is committed on a branch you pushed to GitHub, and your final report
  names that branch.


## Upstream integration maintenance

Read `UPSTREAM.md` before pulling upstream again. Reviewed tip is not merged ancestry.
The local `DurableImportQueue` owns route/Google/archive imports. A running import holds a
continued-processing task (`importNow.*`), so it goes on after the person leaves, but only
while Low Power Mode is off (Roger's rule; turning it on stops the import until Moves is
next open). Work the
system or a relaunch interrupted starts again by itself the next time Moves is open; only
the person's own Pause waits for Resume, and a job cut off three times in a row stops as
failed. Re-running must preserve corrections and removal tombstones. `DetailedExploration`
uses original ground observations plus separately stored undated Fog coverage. Coverage
exports obey privacy zones. `Packages/RouteFileKit` and `Packages/FogOfWorldKit` are
vendored upstream source, with fork adaptations recorded in `UPSTREAM.md`; Quick Look
extensions have no timeline-store or capture access. Native Mac/multiple-device work is
deferred. The process-owned `MovesRuntime` must outlive view rotation/navigation.
