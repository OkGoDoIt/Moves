# Year in review

A shareable 9:16 story for one calendar year, made from the timeline after a few
clarifying questions, shared as pictures or as a video. Built and checked on the Mac in
December 2026 against the scrapbook mockups and a copy of Roger's own history.

## Layout

| Part | Where | What |
|---|---|---|
| Contract | `YearReviewContract.swift` | Every value type the parts exchange: `YearReviewStats`, `YearReviewQuestion`, `YearReviewAnswers`, `ConfirmedFlight`, `YearReviewRules` |
| Copy | `YearReviewCopy.swift`, `YearReviewCopy.json`, `YearReviewFlowCopy.json` | Every word on screen, as key → text with `{placeholders}`. Edit the JSON, not the views |
| Data | `Data/` | Reads the store on its own context, applies answers and confirmed flights, builds stats and questions. `Airports.tsv` is OurAirports (public domain); it often names the suburb an airport stands in, so `AirportCities.tsv`, kept by hand, names the city it serves (Athens, not Spata-Artemida). Names are only shown: flights are told apart by airport code |
| Flow | `Flow/` | Entry from Insights → intro → questions → "Check the facts" → story. Flight confirmations file import |
| Story | `Story/` | Two looks of the same six chapters at 1080×1920 (cover, countries, cities, getting around, on foot, rhythm): `Scrapbook/` and `Neon/`, both built from the models in `YearReviewStoryModels.swift`, so a chapter added to one look belongs in the other too. Style kit, renderer, share |
| Flight video | `FlightFilm/`, `FlightFilmCopy.json` | The year's flights over a 3D globe. See below |
| Stamp outlines | `CountryOutlines.json` | One detailed outline per country (Natural Earth 10m, public domain), built by `Scripts/build-country-outlines.py`. The map borders are too coarse for a country on its own |

## Rules

- A city counts only after 16 hours there (`YearReviewRules.minimumCityStay`); a country
  only with such a city or 16 hours itself. An airport transit counts nothing. Time there
  is its stops plus the time between two stops in the same city, up to 30 hours
  (`YearReviewTuning.longestFilledGap`): measured by stops alone, San Francisco came to
  12 days of Roger's 103.
- At most five questions, each asked only if its answer can move a headline number by 5%:
  flights Moves found that no confirmation covers, the largest groups of trips with no
  known way of travel (by country and speed), long slow "trips" that look like drift, and
  what to call the top cities. The reasoning is at the top of `Data/YearReviewQuestions.swift`.
- Answers and confirmed flights live in Application Support/YearReview. **This feature
  never writes to the timeline store.**
- Hours and weekdays are shown only when 60% of ground time has a known way of travel.
- Every country the year touched gets a passport stamp, a layover or a short stay
  included (`YearReviewStats.transitCountries`: stays under 16 hours, and the airports of
  counted flights). They get a stamp, never a count.
- The cities chapter lists the cities by name, most days first (`YearReviewListLayout`).
- The walking chapter prefers Apple Health's steps and walking distance (read a month at
  a time by `YearReviewHealthLoader`) and falls back to the timeline's walking and running.
  The intro offers Health access when Moves has never asked.
- Frames draw names and numbers only: no raw routes, no heat map.
- **Never pick from the person's photo library on their behalf** (Roger, Dec 14). A
  polaroid shows a well-known photo of the city: the lead picture of its English Wikipedia
  article, else the article's first other photo (`YearReviewCityPhotos`, cached in Caches;
  only the city's name goes out). The person can put one of their own photos on it from
  the story menu → Choose photos, which lists up to 36 photos taken there (never at Home or
  Work); the choice is kept in the answers (`cityPhotos`).
- Distances follow the phone until the person picks Miles, Kilometers, or both from the
  button beside Share (`YearReviewUnitsChoice`, UserDefaults). Both shows every distance
  in the two units at the same size: big figures on two lines (`YearReviewFormat.bothParts`),
  sentences as "848 mi / 1,365 km".
- Confirmed flights come from a JSON file made outside the app (`{"flights":[{"date":
  "2026-03-14","flight":"XX 12","from":"SFO","to":"NRT","depart_local":…,"status":"flown"}]}`).
  A person's real ledger is private and must never be committed here.
- **Flights the timeline has no trip for** are worked out from the stays on both sides of
  the gap (`Data/YearReviewFlightGaps.swift`; why and when is at the top of the file).
  Photo-built history stores a flight only when its average speed over the whole silence
  between two photos is a flight's, so a long flight with a quiet day at one end was
  missing: 8 of 26 in 2026. They count, are asked about in "Are these your flights?", and
  take a confirmation, like recorded ones. A jump that may have been a drive or a train is
  offered switched off. Air totals, the flight count, and the flight video include them;
  Insights and the active days stay with what the timeline recorded. To look at the
  flights of a store copy year by year: `YearReviewFlightGapsTests.testListTheFlightsOfAStoreCopy`.

## Video

`YearReviewVideoRenderer` (in `Story/YearReviewRenderer.swift`) writes the look on screen as
an H.264 MP4 at 1080 × 1920, 30 fps: each still held 4.2 s with a 2% push-in, the next laid
on from below in 0.7 s, the last held 5 s. It is made from the same stills as the pictures.

## Flight video

`FlightFilm/` makes the year's flights into a video over a 3D globe, in one of two layouts
(Customize → Layout):

- **Route by route**, the default. Roger asked on Dec 27, 2026 for a version that is easier
  to read, with the city and the route shown larger and longer. The camera frames one
  flight and stays with it, the destination stands in big letters at the top with the codes
  under it, and the flight's own distance counts up over the year's. About 2.5 s a flight.
- **Whole year** is the look he approved from a prototype on Dec 26, 2026 (about 40 s for 27
  flights). It stays as it was, to the pixel; `testTheWholeYearIsTheVideoItWas` holds its
  timing and camera to numbers from build 122. Change it only when asked.

Both start from the neon night globe, 9:16, every label on.

| File | What |
|---|---|
| `FlightFilmOptions` | Every setting, saved as JSON in UserDefaults. A new one needs a default in `init(from:)` |
| `FlightFilmPlan` | Places, legs, timing, camera, and the numbers at any moment, from `YearReviewStats.air` alone. A frame is a function of the plan and a time, so preview, scrubber, and file agree |
| `FlightFilmFraming` | Route by route: the clear part of each shape, when each headline shows, and the camera that frames a flight |
| `FlightFilmGeometry` | Vector math, the four shapes' layouts, the camera |
| `FlightFilmStyle` | The five looks |
| `FlightFilmLines` | Routes and country outlines as straight pieces for the graphics chip |
| `FlightFilmShaders`, `FlightFilmRenderer` | The globe (each pixel's ray against a sphere) and the lines, in Metal |
| `FlightFilmPlaceList` | Where each name of the growing list of places stands at any moment |
| `FlightFilmPainter` | Plane, labels, title, numbers, and the list of places, in Core Graphics on the same buffer |
| `FlightFilmRoutePainter` | Route by route: headline, tags at both airports, centered numbers, a dash for each flight |
| `FlightFilmExporter` | H.264 at 1080, HEVC at 4K, on a queue of its own |
| `FlightFilmModel`, `FlightFilmView`, `FlightFilmSettings` | The screen |

- **Privacy:** airports, cities, countries, and dates only. No recorded route reaches it.
- A layover is under 6 hours, a stopover under 16 (`YearReviewRules.minimumCityStay`).
  Neither adds a country to the count, as in the story. Customize → Layovers can hide
  them, label them (the default), or count them as visits; the choice is this video's alone.
- Customize → List of places (off by default) lists countries, cities, or both as the plane
  first lands there. `FlightFilmPlan.listings` decides what is on it by the same rule as the
  number of countries, so the two always agree; home is in both. When a year is too long for
  the room, names get a little smaller, then a second column starts, then the oldest leave
  and a "+N" counts them.
- **Route by route must stay calm** (Roger, of another film: "moves way too fast and zooms in
  and out too much to follow"). `FlightFilmFraming` caps how fast the camera zooms and the
  ground passes, and a flight or a gap that needs more takes longer; `testTheCameraIsCalm`
  measures it. How close it gets is limited by the Earth pictures (`pointsPerPixel`):
  closer than that they turn to blocks and the coast leaves its outline.
- A headline belongs to its own flight and is gone before the next one's comes. In a video
  held to so few seconds that a flight gets under one, the codes go and some flights pass
  without a name. The growing list stands above the numbers (in 16:9 under the headline),
  so its place is a choice in Whole year only.
- A flight that leaves from somewhere else than the last one landed is joined by a dotted
  line up to 1,500 km; farther than that only the camera moves.
- iOS lets no app draw with Metal in the background: leaving Moves stops an export, and it
  starts over on return.
- The Earth pictures are NASA's Black Marble 2016 and Blue Marble Next Generation (public
  domain), cut by `Scripts/build-globe-textures.py`. The night one keeps only red and blue
  (land shows in blue, lamplight in red). They take up to 90 MB on the graphics chip while
  a flight video screen is open, and go with it.
- Stills of every look and shape, and the default video, from the invented sample year:
  `TEST_RUNNER_FLIGHT_FILM_RENDER_DIR=<folder> xcodebuild test … -only-testing:MovesTests/FlightFilmTests/testRenderStillsToFolder`.
  On screen: `SIMCTL_CHILD_MOVES_START_TAB=insights` and
  `SIMCTL_CHILD_MOVES_OPEN_FLIGHT_VIDEO=2026` with
  `SIMCTL_CHILD_MOVES_FLIGHT_VIDEO_SAMPLE=1` (Debug; the demo days have no flights), or
  `=layovers` or `=busy` for a year with many layovers or 46 round trips.
- The simulator's Metal ends the app when asked for a 16-bit color texture, so the day
  picture takes four bytes a pixel there and two on a phone.

## Checking the frames

- Every frame of every sample year as PNGs, plus a sample video:
  `TEST_RUNNER_YEAR_REVIEW_RENDER_DIR=<folder> xcodebuild test … -only-testing:MovesTests/YearReviewCopyTests/testRenderEveryFrameToFolder`
  (`TEST_RUNNER_YEAR_REVIEW_RENDER_ONLY=sample,onecountry` limits the years).
- Real history: launch the simulator on a copy of a device store with
  `SIMCTL_CHILD_MOVES_SIMULATOR_STORE=<default.store>`, `SIMCTL_CHILD_MOVES_OPEN_YEAR_REVIEW=2026`
  and, in Debug, `SIMCTL_CHILD_MOVES_YEAR_REVIEW_DUMP=<folder>`; the story writes its frames
  there. Another installed Moves (upstream's bundle id) can answer `moves://` links in the
  simulator, so prefer the launch variable to the link.
- Line boxes (`YearReviewLine`) are shorter than Permanent Marker's ascent plus descent, as in
  the mockups' CSS. Fit text to the width only, never to the line box's height, or every
  title shrinks.
