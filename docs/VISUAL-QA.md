# Visual quality review

Polish is part of completing a feature. Automated behavior tests and rendered UI
inspection answer different questions; neither substitutes for the other.

## Review coverage

Use synthetic demo history on small, standard, and large iPhones. Check portrait,
landscape, normal and enlarged text, and both light and dark appearances where
colors are changed. Verify iPad compatibility when shared sizing changes. Mac is
a separately deferred product, and Duo is currently low priority.

Check these flows with real taps, scrolling, typing, and submission:

- Timeline: day navigation, selection, short stops, mode menu, Undo, and review.
- Details: place names and notes, path choices, route editing, and keyboard access.
- Map: range picker, layers, scrubber, and trip creation.
- Places: search, long names, confirmation, details, and occupancy.
- Insights: units, charts, year selection, connections, and trips.
- Settings: permissions, calendar setup, import progress/errors, and exports.

Inspect the resulting screenshot at readable scale. Names must not collapse into
letter columns; controls must not compete for the same space; each navigation
action needs one disclosure indicator; forms must remain usable with the keyboard
open; scrollable content must reach clear of the tab bar. Do not invent new visual
motifs to fix sizing problems. Match the existing typography, colors, cards, and
spacing.

## November 9 record

Build 44 is installed on G17 and is the walking-test baseline. Its portrait
timeline was inspected on the physical phone before and after updating. Current
capture was observed. Device screenshots remain in private staging.

The Duo review exposed cramped row allocation and oversized detail overlays.
Timeline allocation, intact mode labels, duplicate arrows, and locale speed units
were corrected. The timeline was visually inspected wide and in tabletop pose,
and selection survived folding/rotation. The final bounded detail card and
short-display map sizing compiled, but were not visually signed off on Duo before
the user prioritized the G17 installation.

### Ordinary iPhone follow-up

The dedicated iPhone 17e simulator uses synthetic demo history. Inspected:

| Flow | Observed result |
|---|---|
| Portrait timeline | Place names, two-line journey names, mode labels, and one disclosure arrow remain readable. |
| Landscape timeline | Removing the repeated section heading makes more space for journeys. Touch scrolling reaches the final visit and returns to the first. |
| Map and range selection | Landscape map controls stay separate; choosing This week updates the range. |
| Places search | Typing Bondi filters correctly with the software keyboard visible; tapping the result opens its detail page. |
| Place detail | Map, visit totals, and occupancy chart render coherently in portrait. |
| Journey note | Entering and saving a note worked; rotating preserved the draft. Added bottom scroll-content margin; a touch drag was observed bringing the note and Save above the tab bar. The full editor remains scrollable instead of reducing its viewport. |

Evidence is under `docs/qa/2026-11-09/`: `phone-portrait-timeline.png`,
`phone-landscape-timeline-after.png`, `phone-search-keyboard.png`, and
`phone-landscape-detail-before.png`.

The Mac locked before a final detail screenshot could be saved; the unobstructed note and Save state was observed in the tool screenshot.

This is a recorded pass over representative flows, not an exhaustive sign-off.
The remaining matrix includes the shortest supported iPhone, large iPhones,
maximum accessibility text, dark appearance, secondary sheets, and the final
combined upstream feature build. Duo remains lower priority. Each new or changed
surface must receive its own rendered interaction check before it is called done.

The final compact-layout source (`0b4ae17e`) passed its full suite: 392 tests,
zero failures, and zero runtime warnings. Fifteen checks were skipped because the
isolated worktree lacks optional private import fixtures and calendar permission;
the copied-phone store-preservation test passed. Result bundle:
`/tmp/Moves-phone-polish-final-tests.xcresult`. The broader integration chat owns
the combined merge and pre-push suite. These post-walk polish changes are not yet
installed on G17; build 44 remains the verified phone baseline.

## November 25 record: Settings → Photos and the photo-history import

Inspected on iPhone 18 Pro Max (iOS 27.0) with 4,000 synthetic geotagged photos
loaded into the simulator library:

| Flow | Observed result |
|---|---|
| Photos card, idle | Both toggles, the "photos used this week" line, and the history row render without clipping. |
| Import sheet, setup | Date pickers, the saved-photos toggle, and counts; the count line names how many saved or imported photos are left out. |
| Import running | Bar, "Importing now", "Imported back through …", and photos checked update per step. 4,005 photos finished in about 12 seconds; build 46 was at 58% after 150 seconds on the same library. |
| Import finished | Card and sheet both show when it finished, how far back it reached, and what it added; survives relaunch. |
| Paused, then Resume | Planted paused job shows a grey bar and "Paused"; Resume runs it to the end. |
| Relaunch mid-import | Planted running job with a cursor in 2023 resumed on launch and imported only photos before the cursor (checked in the store). |
| New photos | Photos added while the app was open were classed as camera photos and counted on the status line; one placed in another country from the demo fixes was refused. |
| Dark appearance, largest text | Card and sheet stay legible; nothing overlaps. |

Not inspected: a small phone (iPhone 17e), landscape, and the final copy of the
status line ("used" in place of "added") and stacked paused buttons, which were
changed after the last screenshots; the simulators were needed elsewhere. The
time-remaining text needs more than two steps to appear and was not seen with
4,000 photos. Evidence is under `docs/qa/2026-11-25/`.

## December 2 record: naming a stay from the timeline

The stay page opened from the timeline now uses the Places tab's naming form (Name,
This is, Nearby with More) for every stay, not only unnamed ones, and says which
saved place the stay counts toward. Inspected on iPhone 17 (iOS 27.0, the else
branch G17 uses) with demo history:

| Flow | Observed result |
|---|---|
| Stay with no saved place | Name, labels with icons, and nearby chips; no saved-place line. |
| Tap a nearby chip | Stay renamed, Undo pill shown, chip checked, "Gyeongbokgung Palace · 1 visit ›" appears. |
| Saved place with two visits, type a new name | "Renames this visit only. Gyeongbokgung Palace keeps its 1 other visit." Done saved it as its own place; the other stay kept its name. |
| Saved-place line | Opens that place's page inside the timeline. |
| Accessibility Large text | Saved-place line wraps and keeps its count; label chips scroll under the card edge. |

Not inspected: a small phone, landscape, the iOS 27.1 arrangement layout, and dark
appearance; one simulator was shared with other sessions. The Name field cuts off a
long name at the largest text sizes, as it did before. Evidence is under
`docs/qa/2026-12-02-visit-naming/`.

## December 10 record: a start nobody sees (build 104)

Build 104 builds no timeline for a process iOS started in the background, and shows the
location dot only while Moves is in front. Inspected on a temporary iPhone 18 Pro
simulator (iOS 27.0) with demo history; a background start was stood in for with
`SIMCTL_CHILD_MOVES_START_UNSEEN=1`:

| Flow | Observed result |
|---|---|
| Normal launch | Timeline and day map appear as in build 103; the launch log has no "timeline waits" line. |
| Unseen start | The launch screen's green and logo, nothing else; the process held 24 MB. |
| Unseen start, another app, back to Moves | Timeline built at once; day paging, Places, and Map all worked. |
| Location allowed, in front | Location dot on the day map and on the Map tab. |
| Away and back | The dot returned on the day map; no errors logged. |

Not inspected: a real background start on the phone (iOS refuses to launch while the
phone is locked), a small phone, landscape, larger text, and dark appearance; nothing in
those layouts changed. Seen and left alone, since build 103 does the same: after a
simulator reboot the demo data arrives late and today's page stays on "Nothing recorded
yet" until the day is changed, because the demo seeder adds a second row for today.
Evidence is under `docs/qa/2026-12-10-background-start/`.

On the phone (build 105, Dec 10): iOS started Moves at 12:09:54 while the phone was locked,
it logged "Started in the background: timeline waits" 1.1 s in, held 14 MB at its first
stop heartbeat (build 103: about 160 MB), and built the timeline when Roger opened it.

## December 10 record: Settings as a native list (build 106)

The Settings home page moves from cards to an inset grouped `List`: every row is a full-width
tap target with the system's own press highlight and one disclosure chevron, and icons take
the tint. The pages under it keep their cards. Inspected on a temporary iPhone 18 Pro
simulator (iOS 27.0):

| Flow | Observed result |
|---|---|
| Default text, top and bottom of the list | Four sections, separators start at the titles, statuses at the trailing edge, one chevron per row. |
| Tap the empty right half of Apple Health | Its page opens; Back returns to the list. |
| Largest accessibility text | Titles wrap, statuses move under them, one chevron per row. The Photos and Connections symbols first overran their 40 pt column and touched the title; the symbol now stops growing at 28 pt. |

Not inspected: a small phone, landscape, and dark appearance. Before:
`before-settings-top-build105.png`; after: `after-settings-top.png`,
`after-settings-bottom.png`, `after-settings-largest-text.png`, under
`docs/qa/2026-12-10-settings-list/`.

## December 22 record: photos as a collage (build 113)

A stay's photos and a trip's photos are one rounded collage instead of a row of
thumbnails that spilled over the text. Inspected on iPhone 17 (iOS 27.0) with a two-day
test store and 78 of Apple's sample pictures, 63 of them in six bursts at one stay:

| Flow | Observed result |
|---|---|
| Stays with 1, 2, 3, 4, 5, and 63 photos | Every block 96 pt high, clear of the text and the chevron. The 63-photo stay shows five different scenes. |
| Two favorites in the 63 | A favorite leads; no heart is drawn. |
| +58, gallery, a photo, swipe, close | Gallery grouped by time, by day on a trip; the photo zooms open and swipes to the next. |
| Open in Photos, with Photos closed | Photos opens on a search for "December 22 2026", the day in Sydney, with a link back to Moves. |
| Trip page and trips list | Collage 150 pt high across the card; the list's cover stays in its square. |
| Dark, accessibility Large text, landscape | Nothing overlaps; the large tile narrows where the column is narrow. |

Not inspected: a small phone, and what the Photos search finds, since the simulator never
finished indexing its library. Seen and left alone: started in landscape, the timeline
showed the previous day's rows under today's heading until the phone was turned (fixed
in the next record).

## December 22 record: the day pager in landscape

In landscape, the second day of the history opened with the first day's map and rows under
its own heading. A history of two days hit it at every landscape launch; a longer one hit
it when the phone was turned on its second day. Pages were first laid out as wide as the
safe area (750 pt) and grew to the full screen (874 pt) after the pager stood on its day,
which threw it back to the first page. Pages now get the full width from the first layout.
Inspected on iPhone 17 (iOS 27.0) with synthetic stores of two, three, and six days whose
stops are named after their day:

| Flow | Before | After |
|---|---|---|
| Launch in landscape, two days (twice) | December 21 under "December 22" | Heading, map, and rows agree. |
| Launch in landscape, three and six days | Agree | Agree. |
| Landscape launch from a link to the second of six days | Not checked | Agree. |
| Turn to landscape on the second of six days | First day's rows, empty map | Agree, and again back in portrait. |
| Page in landscape: swipes, both arrows, Today | Not checked | Every day agrees; no page rests between days. |

Not inspected: other phone sizes, iPad, larger text, and dark appearance; nothing in those
layouts changed. Evidence is under `docs/qa/2026-12-22-landscape-pager/`.

## December 25 record: the flight video (build 120)

The year's flights as a video over a 3D globe, made in the app. Inspected on iPhone 17
(iOS 27.0) and iPhone 17e (iOS 27.2) with an invented year of 20 flights, and once with a
private copy of real history. Stills of every style in every shape were looked at one by
one, with routes over the poles and the Pacific.

| Flow | Observed result |
|---|---|
| Open from Insights, the story's menu, and `moves://flight-video/2026` | The preview plays within a few seconds; its miles match the story's. |
| Play, pause, drag the slider, change the year | Every frame whole in 60 screenshots in a row (blocks of two frames were mixed before); a year with no flights says so. |
| Customize | The sheet keeps to half the screen and the preview stays above it. Each setting showed in the preview; a change to the title or the ending stops it there, and the next change plays on. |
| Title with the keyboard up | A long title shrinks to fit. The keyboard covers the preview until Return. |
| Landscape, small phone, accessibility Large text | Settings stand beside the preview in landscape; nothing overlaps, and the style names scroll. |
| Save or share | HD, 30 fps, 36 seconds: about 12 seconds to make, 60 MB. Both it and a 15-second 4K, 60 fps video play. |
| Cancel; leave during the export and return | No file is left; the export starts over by itself. |

Export times are from the simulator, where memory peaked near 520 MB for HD. 4K there has no
hardware encoder and says nothing about a phone. Not inspected: a large phone, iPad, and any
physical phone. Evidence, all from the invented year, is under
`docs/qa/2026-12-25-flight-video/`.

## December 26 record: layovers and the list of places (build 122)

Two new settings of the flight video. Stills of every style and shape, with the list at
the top left and at the bottom, were looked at early, midway, late, and at the end, with
an invented year of layovers and one of 46 round trips through 34 countries. The settings were
then used on iPhone 17 (iOS 27.0).

| Flow | Observed result |
|---|---|
| Layovers: hide, label, count as visits | No label, a small LAYOVER label, or a full label with its date. The invented year counts 9 countries in the first two and 14 in the third. |
| List of places: countries and cities, top left | A name comes in when the plane lands. 14 countries are listed at the end, and the count says 14. |
| List at the bottom | Names flow in lines above the numbers; a country stays on the line of its first city. |
| Busy year | Two columns, then "+N" for the names that left. Names overlapped for a moment when the oldest left; they now leave, close up, and come in one after another. |
| Place names off, flags off, long names | The list stands alone, without gaps for flags; a long name ends in "…". |
| City names | An airport carries the city it serves: Milan, Athens, Zagreb, Bucharest, and Ljubljana, not the suburb it stands in. Tokyo, reached by Narita and by Haneda, is listed once. |
| Save | HD, 40 seconds, 68 MB; the list in the file matches the preview. |

At the ending in story shape, the top-left list stands over the left of the globe and city
labels there give way to it. Not inspected: larger text, a large phone, iPad, and any
physical phone. Evidence is under `docs/qa/2026-12-26-flight-video-places/`.

## December 26 record: the flight video, route by route (build 123)

A second layout, now the default. Frames were drawn on the Mac by the app's own plan,
painter, and Metal renderer, from invented years: 30 mixed flights (short hops, Europe,
oceans, the date line), 20 flights, 21 with layovers, and 92 on 46 round trips. They were
looked at one by one and 0.3 seconds apart over several flights in a row.

| Flow | Observed result |
|---|---|
| Three flights in a row, 9:16 | One name at a time: it fades out in 0.2 seconds, and the next fades in after it, at take-off. Both airports stay in view between the headline and the numbers. |
| Motion, 30 flights at Standard | 84 seconds, 2.5 a flight. The view doubles or halves in size at most 1.24 times a second (2.62 in Whole year), and the picture moves at most 1,078 points a second (3,902). |
| Every shape and style | Headline, tags, and numbers read on all five styles. In 16:9 the words stand at the left and the route at the right. |
| Long names | Two lines, never cut off. The code tags give way when there are no codes. |
| List of places | Lines above the numbers; in 16:9 under the headline. The route keeps clear of both. |
| Both units, layovers labeled or hidden, no numbers, no date | The rows close up. A hidden layover has no headline of its own. |
| 92 flights, and videos held to 15 and 30 seconds | Dashes become a bar. Under a second a flight the codes go, and some flights pass without a name. |
| Whole year | 35 videos compared frame by frame with build 122's code: identical. |

Evidence is under `docs/qa/2026-12-26-flight-video-route-by-route/`.
