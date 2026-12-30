# Distance cards and monthly leaderboards

## Proposal · Insights (WS8)

How far have I walked in the time Moves knows about? How do this month's walks compare with my friends'? These are separate questions. One shows a personal record. The other needs permission to share one number with a group.

* Put **Distance cards** near the top of Insights, including the empty state. Open on Walking. Switch to Running, Cycling, or Travel with one tap. Show distance since the first recorded year, the current lap around Earth, full laps, and distance to the next lap. The globe is the same illustration for everyone. It has no relationship to where someone lives.
* Make the card itself the share preview. The system share sheet can send an image, or a link a friend can read and forward without Moves. No sign-in or real name required. Leave out places, GPS fixes, photos, Health records, timestamps, device IDs, and route metadata. A shared copy can be saved or forwarded.
* Give friends a **monthly leaderboard** for a single activity. Creating one and sharing a score are separate decisions. An invite opens the board without posting. The person picks a nickname, sees the exact month and total, and taps to post. Tap again to update after a walk or a correction. Never update in the background. Give the organizer separate actions to invite people, share standings for viewing, and close the board. Let each participant remove their score.
* Count the same trips and mixed-mode parts as Insights. Use the existing equatorial lap length from Year in review. Group by the day filed on the timeline. A new month starts empty. Never upload the underlying timeline or count a run toward a walking score. Treat results as a friendly comparison, with no claim of verification.
* Use [real card studies](design/distance/index.html) to decide the look. Orbit shows progress directly in a ring. Atlas emphasizes mileage and Track uses a running-track motif. The rest of the app keeps the existing rounded typography and system controls.
* Check the first walk, an exact lap, multiple laps, a month boundary, tied scores, revoked links, offline errors, and two people sharing the same board. Inspect synthetic cards, long names, large text, and browser sharing on both narrow and wide screens. A phone installation and a public deployment are separate from simulator and local service checks.

## What ships in build 124

Open **Insights → Distance cards**. Choose an activity, a period, and a look. The preview is the picture you share. The app remembers the look. Each visit starts with Walking, all time, and no extra stat. The globe uses Natural Earth boundaries already in Moves and always shows the same side of Earth.

| Look | What it shows | Try it with sample data |
| --- | --- | --- |
| Orbit | A ring fills in as you travel one equatorial lap. At exactly one lap, it stays full. | [Walking and active days](https://okgodoit.github.io/Moves/#card=Walking.215710.2017.2026&unit=km&stat=days.1420) |
| Atlas | A large distance on a cream page with a globe at the edge. | [All travel and time moving](https://okgodoit.github.io/Moves/#card=Travel.550622.2026.2026&unit=km&look=Atlas&stat=time.31020) |
| Track | A yellow track and the equivalent number of 42.195 km marathons. This is a distance comparison, regardless of activity. | [Running and a streak](https://okgodoit.github.io/Moves/#card=Running.713.2026.2026&unit=km&look=Track&stat=streak.12&month=202612) |

**Use the timeline.** Choose all time, this month, or one of your recorded years. Travel includes every nonstationary mode, including flights. The others count only their own activity. An optional highlight replaces the distance to the next lap or marathon. Active days and longest streak count days with at least 500 meters of that activity. Time moving adds the duration of segments with distance. Best day shows the largest daily total without the date. The app sums the underlying distances before rounding to the nearest 100 meters. It uses the same precision for the 40,075 km equatorial lap.

**Share a card.** Send a 4∶5 image or a link. The [web creator](https://okgodoit.github.io/Moves/) also accepts manually entered numbers. A friend can change the design or units, save a 1200 × 1500 PNG, or forward the link. The link includes the selected activity, rounded distance, period, units, design, and at most one highlight. It contains no other timeline statistics.

**Compare with friends.** Tap **Compare with friends** for the selected activity. This always uses the current month, regardless of the period on your personal card. Enter a nickname, review the standings, and share the link. Friends can open the [example board](https://okgodoit.github.io/Moves/#monthly=202612&mode=Walking&score=2360.Mika&score=2340.Lena&score=2340.Jordan) without an account. On a current board they can add a total by hand or tap **Open in Moves** on iOS to get the number from their own timeline. Sharing makes a new copy. Reusing a nickname replaces that row in the new copy. Tied distances share a rank. In a group chat, start from the newest link. Two people who reply to the same link will have different standings.

**Privacy.** No sharing on launch, on opening Insights, or on new fixes. No changes to the timeline store, capture, integrations, or private iCloud mirror. The default viewer is four static files served from GitHub Pages. The part after the # holds the visible information. Static hosting gets ordinary web requests, including the visitor’s IP address. The card and scores stay in the fragment, which is accessible to anyone with the link, the browser, its history, and the messaging app. There is no password or revocation for a copy. The viewer has no analytics or third-party assets. Browsers can store preview links in history even before they are sent. The link is a snapshot anyone can edit. Link previews in chats may be generic. Share the image for artwork in the conversation.

**Time.** A new monthly board uses the current UTC month number so people can join the same board across time zones. Each person's count uses the matching local calendar dates where the activity happened, as filed in Insights. Past snapshots can be read and forwarded. There is no automatic roll-forward of names or totals.

## Optional shared service

There is also an ASP.NET Core 10 and PostgreSQL implementation under Web for one shared set of standings. It is disabled when MOVES_BOARD_HOST is empty, which is the tracked default. Set that build setting to a dedicated HTTPS host in Config/Moves.local.xcconfig only after the service is available. A simulator Debug launch with SIMCTL_CHILD_MOVES_LOCAL_DISTANCE=1 uses 127.0.0.1 port 5184 for both cards and boards. A custom URL can never pick a server or post.

* Creating a board sends an activity and random credentials. The organizer can send an invite, a view-only link, or close the board. Merely viewing never posts a score. An invitation can be forwarded. There is no user directory or contact upload.
* Each participant posts a nickname and one rounded total for the displayed month. A member can update or remove their score. The server stores a hash of the random edit credential. The credential stays in the device-only Keychain or the browser’s local storage. There is no account recovery if storage is cleared. Manage each score where it was posted.
* Old scores stop showing at the UTC month boundary. An hourly job removes them and drops groups inactive for 90 days. The server gets ordinary connection metadata and submitted fields. The service is separate from the timeline. A group is for friendly comparison and cannot certify distances.
* To test locally, use a fresh PostgreSQL database, set ConnectionStrings__Moves for Npgsql, and run dotnet run --project Web --urls http://127.0.0.1:5184, then node --test Web/boards.test.mjs. EF migrations apply at startup. No third-party JavaScript or client build step is required.
* Web/deploy/install.sh takes an SSH destination and DNS name. It expects a Debian host with .NET 10, Caddy importing /etc/caddy/conf.d/*.caddy, PostgreSQL peer authentication, rsync, and sudo. It creates a dedicated role and database, installs a systemd unit, switches the release symlink, and checks health. Incorporate the database into host backups and monitoring before operating it. The static viewer workflow never deploys this service.

## Verification

[See the screen checks](VISUAL-QA.md#december-30--distance-cards-and-friends--build-124) and the [synthetic screenshots](qa/2026-12-30-distance/). DistanceProgressTests covers month boundaries, mixed activities, lap rounding, optional highlights, and the fields in forwarded links. Web/boards.test.mjs exercises the optional service with separate organizer, friend, and viewer credentials.
