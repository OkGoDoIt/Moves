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
| Story | `Story/` | Two looks of the same five chapters at 1080×1920 (cover, countries, cities, getting around, rhythm): `Scrapbook/` and `Neon/`, both built from the models in `YearReviewStoryModels.swift`, so a chapter added to one look belongs in the other too. Style kit, renderer, share |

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
- Frames draw names and numbers only: no raw routes, no heat map. Photos never come from
  stays at Home or Work.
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
