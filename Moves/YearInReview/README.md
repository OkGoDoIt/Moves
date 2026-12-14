# Year in review

A shareable 9:16 story for one calendar year, made from the timeline after a few
clarifying questions, shared as pictures or as a video. Built and checked on the Mac in
December 2026 against the scrapbook mockups and a copy of Roger's own history.

## Layout

| Part | Where | What |
|---|---|---|
| Contract | `YearReviewContract.swift` | Every value type the parts exchange: `YearReviewStats`, `YearReviewQuestion`, `YearReviewAnswers`, `ConfirmedFlight`, `YearReviewRules` |
| Copy | `YearReviewCopy.swift`, `YearReviewCopy.json`, `YearReviewFlowCopy.json` | Every word on screen, as key → text with `{placeholders}`. Edit the JSON, not the views |
| Data | `Data/` | Reads the store on its own context, applies answers and confirmed flights, builds stats and questions. `Airports.tsv` is OurAirports (public domain) |
| Flow | `Flow/` | Entry from Insights → intro → questions → "Check the facts" → story. Flight confirmations file import |
| Story | `Story/` | Two looks of the same six chapters at 1080×1920 (cover, countries, cities, getting around, on foot, rhythm): `Scrapbook/` and `Neon/`, both built from the models in `YearReviewStoryModels.swift`, so a chapter added to one look belongs in the other too. Style kit, renderer, share |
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

## Video

`YearReviewVideoRenderer` (in `Story/YearReviewRenderer.swift`) writes the look on screen as
an H.264 MP4 at 1080 × 1920, 30 fps: each still held 4.2 s with a 2% push-in, the next laid
on from below in 0.7 s, the last held 5 s. It is made from the same stills as the pictures.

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
