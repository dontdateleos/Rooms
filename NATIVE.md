# Rooms in Swift

> **The web app is gone.** `index.html` used to be the whole app and the reference for how
> everything behaves; it, `demo.js` and `tools/native-gen.mjs` were removed once the Swift
> app was on the store. Where this file says "as index.html does", the answer now lives in
> the Swift code and its tests (`Reference.swift` holds what the web app answered). The old
> files are in the git history before December 2026.

The plan for moving Rooms from the Capacitor web app (`index.html`) to a native SwiftUI
app. The web app stays the reference for how everything should behave until the Swift
app replaces it. Written 17 Dec 2026, from the code as of commit 373837e.

## Decisions (change them here if they change)

| | Decision |
|---|---|
| Scope | The pillars only. Every screen must make one of three things easier: logging, seeing what your people are logging, or finding the next thing. Anything `PILLARS_ONLY` switches off in `index.html` is not ported. |
| Web and PWA | Frozen once the Swift app ships: it keeps running for anyone on it, bug fixes only, no new features. |
| Release | Same App Store listing, same bundle id (`com.touringgroup.rooms`), shipped as an update. Accounts, entries and lists carry over because the backend doesn't change. |
| Backend | Unchanged. Supabase for data and auth, the Cloudflare worker for posters, search and push. No schema changes unless a screen truly needs one. |
| App Review | Never submitted without the owner's explicit OK. TestFlight is fine. |

## What the app is (pillars look)

The app is called **Print Run** on the phone (home screen, share sheet, widget, copy); the
code, targets and bundle ids keep the Rooms name, and rooms are still the group feature.
Lists are called **runs** wherever you read them (the owner's call, after Print Run); the code
still says lists.

Four tabs: **Home · Feed · Runs · Library** in a bottom bar with the orange **+** (log
something) in its middle (the owner chose this over a top-right +, December 2026), **You**
from the avatar top right, the bell beside it, and find people top right on Feed. Forced
dark ("Keynote" look).

| Screen | What it does | Where it is in `index.html` (search for) |
|---|---|---|
| Home | What you're on as a big still card with "Watched E7" for shows; the ask-once "Finished X?" card that rates with a drag; Up next row; **For you** (titles your people loved, who and how close, what you'd likely give it, list reasons, + Up next) | `function renderHome`, `heroNowHTML`, `askHTML`, `wireAsk`, `homePicks`, `paintForYou`, `listWhys` |
| Feed | Your people's entries **grouped by title** (faces and scores dealt in), big single cards with the score once, quotes; filter by room | `renderFeed`/`#tab-people`, `feedGroups`, `groupHTML`, `slipHTML`, `dealFaces` |
| Lists | Recommended for you (scored from your ratings, friends, likes), From your people, Yours, Popular; search; + New list. A list page shows seen x of y, your score or + Up next, "Add N unseen to Up next" | `renderListsTab`, `listsPool`, `listRecs`, `lrowHTML`, `lrecHTML`, `openThemeList`, `openCurated`, `ROOMS_STACKS` (Rooms' own lists, defined in code) |
| Library | Three views: **Up next** (your queue), **Journal** (everything you've logged, by month, grid or list), **Ranked** (your order per kind, drag a row by its grip or hold it anywhere and the rest close up around it, hold and let go to place it again, "Sharpen" to compare pairs) | `renderShelf`, `renderArchive`, `rankRowHTML`, `wireGrips`, `rankInsert`, `rankCache` |
| Title page | Sheet: poster opens into it, still, plot, numbers (you, your people, logged it, agree), Watched it / Up next / Watching / More, your people's scores (hidden until you rate), where to watch, In lists, More like this, series, episodes for TV; slim bar once scrolled | `async function openWork`, `paintLike`, `likeFallback`, `paintInLists`, `paintSeries`, `paintEps5`, `sheetBar` |
| Log sheet | Stars by drag (half stars, stored 1–10), optional note, Save appears once rated, "Still watching it" / "Not now"; logged flies to Library | `function openLog` |
| You | Character and username, counts, favourites, your lists, settings | `renderYou`/`#ytChange`, `openProfile` (friends' profiles use the same) |
| Search / add | One search over films and TV (TMDB), books (Open Library), games (IGDB) through the worker | `const SOURCES`, `doSearch`, `ensureWork` |
| Sign in | Email + password, or a one-time code by email | `function renderAuth`, `sb.auth.*` |
| Characters | 48 avatar images in `icons/blob/c{character}-{outfit}.webp` on a coloured square; `profiles.avatar` jsonb holds the choice | `const avatar`, `markSVG`, `AV_TONE` |

Scores are half stars stored as integers 1–10 (10 = five stars). The pillars look shows
them as `4½★`, never `4.5★` (`starNum`).

## Backend facts

- Supabase project: `https://caaxycmobhssxclrakim.supabase.co`. The anon key is in
  `index.html` (search `createClient`); it's public by design, row level security does
  the guarding. The service key is only in GitHub secrets and never goes in the app.
- Worker: `https://rooms.jordandf1.workers.dev` (`worker.js`). Routes the app uses:
  `/3/...` TMDB, `/igdb/...` IGDB, `/ol/...` Open Library, `/wd/series` Wikidata series,
  `/push/key`, `/push/send`, share pages `/c/ /s/ /u/ /i/`. Native push already goes
  through APNs in the worker (`apnsSend`); the app saves its token (`apnsSave` in
  `index.html`).
- Pillar tables: `profiles` (handle, bio, avatar jsonb, covers, backdrop, public_page),
  `works` (id like `film:123`, kind film/tv/book/game, title, year, cover, creator,
  length, meta jsonb, credits jsonb, release, parent_id for seasons/episodes),
  `entries` (user_id, work_id, rated_on, score 1–10, note, loved[], breakdown, context
  jsonb, private, room_only, part), `nows` (what you're on), `lists` + `list_items`
  (Up next is your list), `theme_lists` + `theme_list_items` + `theme_list_likes` +
  `theme_list_saves` (Lists), `follows`, `rooms` + `room_members`, `reactions`,
  `replies`, `seen`, `blocks`, `push_subs`. Full definitions: `schema.sql`.
- The entry select the app uses everywhere: search `const ENTRY_SEL`.
- RPCs the pillars need: `claim_handle`, `find_people`, `join_room`, `create_room`,
  `leave_room`, `block_them`, `delete_me`, `push_save`, `weekly_trends`.

## What's already native (keep, move into the new app)

`ios/App/` (about 900 lines of Swift):
- `RoomsWidget/` Home Screen widget and the Lock Screen Live Activity ("Watched E7"
  button), `Look.swift` holds their styling.
- `RoomsShare/` share extension: share a link from another app to log it.
- `App/RoomsShared.swift` the App Group (`group.rooms.shared`) handoff between the app,
  widget and extension. `App/RoomsNative.swift` is the Capacitor bridge
  (`takeShared`, `takeTicks`, `setWidget`, `startActivity`, `endActivity`); in Swift
  these become plain calls.

## Look (Keynote)

Forced dark. Backgrounds `#000`, cards `#1c1c1e`, raised `#2c2c2e`, hairlines
`#2c2c2e`/`#3a3a3c` at 0.5pt. Text white, secondary `#8e8e93`, tertiary `#636366`.
Accent orange `#FF5B1C` (the site's; four inks for the heads: orange, blue `#2D69FE`, yellow `#FFC21C`, paper `#E4DCCA`), "you'd likely" yellow `#FFD60A`. System font (SF Pro).
Titles 28–34 bold, section heads 20 bold, rows 16 semibold over 13 regular grey.
White pill buttons with black text for the main action. Haptics on taps that change
something. Motion: poster opens into its page, logged flies to Library with a +1, E7 rolls
to E8, faces deal in, tabs slide; everything respects Reduce Motion.
The web's keyframes are played by `Rooms/Views/Motion.swift` (same poses, same timings):
characters' eyes blink and glance (see the heads below); stars pop in and land;
tabs pop and bounce again; Library says +1; toasts squish; hearts pop and burst; Home's
headline slams in; a tab's page rises as you switch to it. CI's shots keep characters still.
The mark is the owner's square fan (`Shared/FanMark.swift`, measured off their artwork: a block
1.23 wide to 1 tall, three wedges fanning out of its bottom-left corner); the app icon is it in
cream on black, and the widget and Live Activity draw the same `LogoTile`.
The bar's + (search, to log) sits in the middle of the tab bar as an orange pill the same
as a slim pill (56 by 38) in the app's orange, flat, no glow (the owner's call); the whole slot takes the tap.

**Bringing a log from another app** (`openImport`, `readImport`, `readTrakt`, `runImport`). The native importer is
`Importer` in RoomsKit (parses the CSV or Trakt JSON, half stars to tens, deduped rows, what each row becomes) and `ImportView`
in the app. You reach it from Settings ("Bring your log") and from the getting-started steps on Home ("Or bring your log from
Letterboxd, Goodreads or Steam"). As on the web, each row is matched by catalog search (the right year first, or Trakt's TMDB id),
rated rows are logged on their own day with `context.imported`, unrated rows go to Up next or are left out, unrated TV Time
shows are picked up as watching, and anything already logged is left alone. A Letterboxd export arrives as a zip; Files opens
it, and then you choose ratings.csv.

**Re-rating moves the ranking.** Change a log's stars and close the sheet (`rerated`). The title leaves its old place in
Ranked for the run of titles at its new stars, and the same "which do you like more?" questions place it among them, over the
title page if that's where you are. If you skip or swipe the questions away, it goes by its stars, and its pairs come back
into Sharpen. In Up next's editing mode, a tap anywhere off a poster's × settles the posters, and the shake now comes from
a clock that stops dead. In Ranked, anything not yet in your order leads (the owner's pick, A, from a mock of three): a card
says "3 films to place" with their covers, and Place them asks about each in turn, as Place it does, "1 of 3" and so on;
a skip goes by its stars and swiping the questions away stops, leaving the rest at the top. While there's placing to do,
Sharpen is a quiet link under the list; once everything's placed, the card is "Heat is your number one film" with Sharpen again.
Home's "Finished it?" question is a slim row now, not a picture card (the owner's pick, A, from a mock of three): the
cover, the question, small stars to drag and let go, Watched E7 for a show, and an × that hides it for a week (Stale.now's snooze is a week, not the web app's fortnight);
a long press on the row can say you gave up.

**Title page actions (the owner's pick, B).** "Watched it" (or "Log again"), then a grey "Start watching" pill ("Start reading",
"Start playing"), which turns into an orange "Watching" once you've started; tapping that asks before it puts it down.
Up next moved into the ••• menu, and the ••• button shows an orange bookmark while the title is on Up next.

**Before App Review (guideline 1.2 and the data terms).** Someone else's post in the Feed has a ••• menu with "Report this
post" and "Block"; a reply is reported by pressing and holding it; an entry's own page has "Report this". Reports carry
`about_entry`, and a reply's words go in the note. Settings has an About group: privacy policy, terms, contact, and the
TMDB, JustWatch, IGDB and Open Library credits in the web app's wording. The store listing (`store/listing.md`) is now
Print Run's, and `tools/asc-listing.mjs` reads the version from `ios/Native/project.yml` (2.0.0).

**Everyone (the owner's pick, A).** The Feed's chips run Friends, your rooms, then Everyone: public posts from anyone in the
last week (`everyone`, `room_only = false`, fetched when you open it), the most talked about first, hearts plus replies
counting double (`Feed.everyone`). Reactions and replies on them show at once like any other post. The store's screenshots
come from `store-shots-native.yml`, run by hand, launching the demo with `-drawn` so every poster is the drawn one.
Orange also marks what's new for you: a dot on the Feed tab when your people have logged
since you last opened it (`feedSeen`), a NEW line in the Feed where the unseen posts end,
the progress bar on Home's lead, a "New episode" or "Out now" tag on Up next covers
(`FreshTag`: an episode in the last week, a release in the last fortnight) and a tick on
"You're all caught up".
Also: the opening (`Splash.swift`: on black the fan's bands spread out of the corner one after
another like a hand of cards, the mark settles, PRINT and RUN rise under it as the lockup, then
it swells away; CI's `splash` shot holds its end); your face on
the log sheet answers your stars; the toast carries your face, hopping for good news and
shaking for bad; chips pop; Up next tiles, search hits and the bell's rows deal in; Up next
tiles wobble while you move them; You's counts count up.
And: a title page grows out of the poster you tapped and shrinks back into it (iOS 18's zoom;
iOS 17 slides up as before); pulling a tab down brings your character into the gap, it boings
when you've pulled far enough and hops while it reloads (the spinner is hidden); posters in
the Feed drift a couple of points, three times; empty places show your character dozing (bob,
floating z's, a peek now and then); the Feed ends with it waving: you're all caught up.
Characters are now the owner's sixteen clay heads (Moon, Block, Shroom, Swirl, Drop, Nose,
Arch, Wave, Bob, Zigzag, Bloom, Spool, Coil, Quiff, Curl, Stack), each in its own coloured
circle, at every size (Rooms/Resources/Heads, cut from the owner's picture). There's nothing
else to pick: no colours, outfits or backgrounds. A head saves as the web app's
"colourway-getup" (colourway = its place in a row of eight, the first or second simple outfit =
which row), so everyone already has one and the web app's saves still parse. Your page's
cover takes the head's colour. The heads stay still (the owner's call: small life, no
bouncing). From 28pt up only their eyes move: now and then one blinks or glances aside, and they
blink or look away to react (your stars, a poke where a face stands alone; a tap on a face
inside a button opens what the button opens). Each head is drawn as a bare head (eyes painted
out) under its eyes alone, both made by `tools/head-eyes.py`; a blink squashes the eyes to a line
at that head's eye line (`Blob.eyeLines`).

The log sheet (the owner chose A and B): let go of the stars and it's logged, with Undo in a
bar under them; no Save button, everything after saves itself a moment after you stop (Done,
or swiping the sheet down, sends anything left and the poster flies to Library). Under the
stars is one set of bubbles whose question and words follow the score (`Reasons`: a favourite,
loved it, mixed, let down, went wrong; per kind, from what reviews and drop-off surveys keep
naming), the people who made it in orange in the same set, and "+ other". Pick as many as you
like. Picks show as plain words, not "Loved …".

The bubbles, used more (the owner's picks from ten ideas; not "find by reason", not the web app):
a title page you've rated shows "Your people say", their bubbles counted (`Reasons.tally`), and
each of their rows shows their own; a friend's Feed post for something you haven't logged has
"+ Me too", which logs it with their stars and bubbles at once (context "with"), to nudge; rating
a season 3 half stars or more below your best earlier season picks "jumped the shark" for you,
with a line saying why (`Reasons.sharkNudge`; taking it off sticks); the two reasons you pick
most (twice or more) come first in each list with an orange dot (`Reasons.ordered`); with no
signal, bubbles and a word wait with the log (`Outbox.update`). The year in review's slides
and each award card can be sent as a picture (Stories-shaped, `ShareFrame`); the room's awards
show all month as "so far" with the days left, and are final through the first week after
(`Review.awardsShown`).

The twelve extras the owner said yes to (orange for what's new, and logging from anywhere):
a dot on the Feed tab and a NEW line in the Feed since you last looked; the Home hero's meter in
orange; "New episode" / "Out now" tags on Up next; an orange tick on "all caught up"; holding the
+ offers a step on with what you're on ("Watched E7", "+10 pages"), "Finished it" and search;
the app icon's quick actions offer the same steps; a log made with no signal waits on the phone
("1 log waiting to send") and goes when you're back; search starts with your recent searches and
what your people logged this week; the widget shows people's badges and an orange step button,
and the Lock Screen's Watched button is orange. A step taken on the widget or the Lock Screen is
kept on the phone at once and sent by the app (straight away if it's running, else when it opens).

Jumped the shark (the owner picked B and C, and asked that they swipe): a show "jumps the
shark" for someone when a later season scores 1½★ or more under its best earlier season
(season logs, or the average of that season's episode logs). Your year in review opens from
You in December and January: full-screen slides you swipe or tap through (you, what you
finished, your best five, the show that jumped the shark for you, your room's worst of the
year, what you walked away from, the end). Each room's monthly awards (Best, Most argued,
Jumped the shark, Gave up) sit at the top of its Feed for the first week of the next month,
as a row of cards you swipe across.

## How to build it here (no Xcode in the session)

- **Project as code:** an XcodeGen `project.yml` in `ios/Native/`, generated on CI
  (`brew install xcodegen`). Never hand-edit a `.pbxproj` from Linux.
- **Targets:** `Rooms` (app, iOS 17+, SwiftUI, Observation), `RoomsWidget`, `RoomsShare`,
  `RoomsKitTests`. Shared code (models, API, scoring, formatting) in a local Swift
  package `RoomsKit` so its logic can be unit tested.
- **Dependencies:** `supabase-swift` only. Images through `AsyncImage` plus a small disk
  cache. No UI libraries.
- **Demo mode:** a `-demo` launch argument that loads seeded people, entries and lists
  from `ios/Native/Rooms/Resources/demo.json` with no network for data (covers still load).
  `node tools/native-gen.mjs` writes that file from `demo.js` (pillar tables only), along
  with the name filter's word lists and `Reference.swift`, the answers index.html's own
  `starNum`, `avHash`/`blobOf`/`blobBg` and `willNotPost`/`willNotName` give, which the
  RoomsKit tests must match. CI fails if the generated files are stale. Dates in the demo
  move with today.
- **Screenshots:** `.github/workflows/native.yml` (separate from `ios.yml`, which keeps
  building the Capacitor app untouched) runs the RoomsKit tests, builds for the simulator
  and launches `-demo -screen <name>` for every screen: `signin claim home feed lists
  library you styles` (`styles` is the Keynote look on one page), and from phase 2
  `search title titletv titlenew watching log logged` (search for "mann"; Heat, The Wire
  and The Insider's pages; The Leftovers while you're on it; the log sheet on The Insider,
  and changing your log of Past Lives), and from phase 3 `feedroom entry` (The Pit's feed;
  your Zone of Interest log opened from its face, with rue's heart and the replies), and
  from phase 4 `homenow foryou list listmine curated newlist` (`home` itself shows the
  ask-once card for The Leftovers; `homenow` has it put off so Home leads with the still;
  For you; mo's list, yours, and Rooms' own "Scary, but good"; + New list), and from
  phase 5 `journal journallist ranked rankask settings character profile` (`library` is
  Up next; the Journal as a grid and as a list; your film order; Sharpen's first
  question; Settings; the character picker; mo's page), and from phase 6 `room newroom
  findpeople`, `bell`, `upnextmore` (The Pit's room sheet; + Room; "cas" in search finding cass). The PNGs are an artifact,
  and each is also printed into the log as base64 between `SHOT <name>` markers.
- **Unit tests:** `swift test --package-path ios/Native/RoomsKit` (the `RoomsKitTests`
  target). RoomsKit has no SwiftUI in it, so it also builds and tests on Linux.
- **Logging in RoomsKit:** `Catalog` is where titles come from (`WorkerCatalog` live,
  `DemoCatalog` offline over demo.json); `RoomsService` does the writes (`ensureWork`
  with a part's show and season saved first, `save`, `deleteEntry`, `setUpNext`,
  `startNow`/`stopNow`, `setSeen`) in both the live and demo services. Seasons and
  episodes you've rated are kept apart in `Snapshot.myParts`, as `myParts` in index.html.
- **Feed in RoomsKit:** `Feed.rows` lays it out (a title two or more people logged is a
  `.group`, a run of up to four bare logs by one person a `.line`, anything with words a
  `.card`); Friends is the people you follow plus everyone in your rooms; a room's feed
  includes you. Reactions are one row per person per entry (`react`, nil takes it back).
  A face in the web app wears the reaction's expression; the native characters are
  pictures, so they carry a small mark instead (heart, smile, gasp, tear).
- **Home and Lists in RoomsKit (`Picks.swift`):** `Picks.room` is `roomPicks` (each
  member's latest score, giving up counts as two stars at most, `corr` similarity, a guess
  for everyone who hasn't seen it, the room's number leaning on the least happy person),
  checked against index.html's own answers over the demo (`Reference.roomPicks`).
  `Picks.home` is `homePicks`; `Stale.now` is `staleNow` (the snooze is kept on the
  phone); `Lists.pool`, `recs`, `whys` are `listsPool`, `listRecs`, `listWhys`;
  `Curated.all` is `ROOMS_STACKS`, found once by name and year and kept on the phone.
  `Snapshot.taste` holds every room member's whole-thing scores (live: one query of up
  to 5000, as `roomPicks` does). "Popular this week" (TMDB, Open Library, IGDB) is at the bottom of Home
  again, by the owner's pick (D). Home also has three new parts, picked by the owner from a
  mock of five: Tonight (`Tonight.picks`: one thing from Up next to start now, weighted by your
  people's best score and whether it's on your services, with the reason said and Another to
  go to the next one; it takes the old Up next list's place), Out this week (arrivals on your
  services and this week's episodes, the same data as Up next's Heads up and This week on TV),
  and Your month (`MonthSoFar.of`: the count against last month, a bar a week, best of the month, the
  mix of kinds), which the owner then moved off Home into a sheet shown once, in the first week of the next
  month, for the month just gone (`MonthReview`). Coming out, the web app's "Most anticipated · add to Up next"
  (`renderWaiting`, `OutSoon`), is back at the bottom of Home: releases.json's hand-picked first, then TMDB's
  and IGDB's most hyped in turn, eight at most over 120 days, soonest first, each with a + for Up next. Just finished and Hot take were left out (the Feed covers the first). Not ported: reordering, the list editor (end date, who can add),
  Share, Report, Make a post and "Watch it with the room" on a list's page.
- **Library and You in RoomsKit:** `Library.upNext` is your list plus anything you're
  on that isn't on it, in your order once you've moved one; `Library.journal` groups whole
  things by month. `Rank` is `ensureMyRank`/`rankInsert`/`sharpenRank`: a `top_lists` row
  called `rank:film` and so on, seeded from your scores; placing asks only against things
  with the same stars, four questions at most; Sharpen asks ten neighbour pairs, closest
  scores first, and remembers answered pairs on the phone. Sharpen is broken in the web
  app and works here. `People` has the match (the same `corr` as For you, so a person's
  "72% match" agrees with Home), how someone rates, and where you meet. `SharedLink.read`
  turns a shared TMDB link into the title, and Letterboxd, Goodreads, Steam, Backloggd or
  plain words into a search.
- **Library, after its audit** (the owner's picks: 1A, 2A, Ranked's look kept): Up next leads
  with one card for what's moving (what you're on with its one button, arrivals on your
  services, this week's episodes; three lines, the rest behind "n more"), then one row of
  filters that only offers what has something behind it, then covers; what you're on isn't
  in the grid as well. Anything added after you've dragged goes on top. The Journal opens on
  the year as twelve bars that go to their month; it has seasons, and a month's episodes of
  one season gathered into one; search, kinds and the list view are behind one button. In
  Ranked, `RowHold` puts its own recognisers on the page's scroll view so a held row can take
  the page with it past the edge; `RoomsUITests` drags one with a real finger on CI.
- **The phone's own bits:** the widget (`RoomsWidget`), the share extension
  (`RoomsShare`) and `Shared/RoomsShared.swift` came from the old wrapper app, which has
  since been removed. `NativeBits.swift` writes the widget's
  snapshot, starts, updates and ends the Live Activity, takes Lock Screen "Watched" ticks
  and shared links when the app comes forward, and saves the APNs token with `push_save`
  (`apns:` + hex, as the Capacitor app did). Not ported: daily clue reminders, episode
  alerts, the newsletter, public page, backdrop, password change, Save the card,
  followers and following lists, marks.
- **Rooms and people (phase 6, option A for both):** rooms live in the Feed: "+ Room"
  after your rooms opens one (`create_room`) or joins with a code (`join_room`), three at
  most; the room's faces open the room (who's in it, the code, Send the link through the
  worker's `/i/` page, Copy the code, Leave via `leave_room`, which closes it if you're the
  last). The one search finds people too (`find_people`), up to three above the titles,
  with Follow. The invite link opens the web app until the native app has universal links.
- **Parity pass (phase 6, after the first TestFlight build):** the Feed's posts lead with
  the title's wide still again, name and score inside it (`stillHTML`; a book, or anything
  without a still, is its cover on a blurred copy of itself; older titles' stills are
  fetched once, `findBackdrop`). Home's headline is as big as the web app's. The bell
  (`openNotes`): new follows with Follow back, faces on what you wrote, friends finishing
  something on your Up next; the last month, what's new since you last looked lit and
  counted on the bell. Under Up next: This week on TV (`nextEpisodes`) and Next in a
  series you've started (`paintSeriesNext`). You opens on the big card in your colour
  (`youhero`). "What you subscribe to" in Settings (`SERVICES`, kept on the phone);
  Up next looks once a day at where its films and shows stream (`svcFill`): "on Netflix"
  under a tile, an "On your services" filter, and Heads up (`arrivedHTML`) when something
  turns up on one of yours, said once, until you wave it off. Not
  ported: the separate Find button (+ already finds people as well as titles).
- **Names:** the character type is `Blob` (as `blobOf` in index.html), because `Character`
  would shadow Swift's own.
- **TestFlight:** `.github/workflows/testflight-native.yml` archives the native project
  with manual signing and the App Store Connect key in secrets. The old wrapper app
  (`ios/App`, Capacitor) and its workflows were removed once 2.0 was on the store.
- **Before every push:** the build and unit tests pass on CI, screenshots reviewed.

## Phases

Each phase ends with screenshots sent to the owner before moving on.

1. **Foundation.** `ios/Native/` with project.yml, RoomsKit (models for the pillar
   tables, Supabase client, worker client, score formatting), Keynote styles, tab bar,
   sign in, demo mode, the screenshot workflow.
2. **Logging.** Search and add, the title page, the log sheet, Watching / Up next.
3. **Feed.** Grouped by title, single cards, faces and scores, reactions and replies,
   room filter.
4. **Home and Lists.** What you're on, the ask-once card, For you (port the scoring from
   `roomPicks`/`paintForYou`), the Lists tab and list pages.
5. **Library and You.** Up next, Journal, Ranked with drag and Sharpen, You, friends'
   profiles, settings, push (APNs token to `push_save`), widget, Live Activity and share
   extension moved in.
6. **Switch.** TestFlight builds come from the native project; the owner uses it; parity
   check against this list; then, with the owner's OK only, App Review.

## After 2.0 (built December 2026)

- **From a title page:** Add to a run, Tell someone (a handover into their bell, with a push
  the worker writes from the saved row, never from the request), Share as a picture (log,
  week, room year), Send a link (`/w/<id>`, opens the app). Up next is the bookmark beside
  logging; Tell someone is in •••.
- **Creator pages:** a director's or author's work, what you've seen of it, Up next on the rest.
- **Links:** `/i/`, `/u/`, `/w/` on the worker and `printrun://` open the app (associated
  domains). A tapped notification ending `#work=<id>` opens that title.
- **Room page:** who's in it, what each is on now, "Waiting on you" (two or more loved it, or
  one gave it 5★, and you haven't logged it), the latest from in there, then the code, the
  link, the year picture and leaving. Titles open and log inside the room's sheet.
- **Log sheet:** a new log has Today / Yesterday / another day and Rewatch under the stars.
- **Start steps:** bring your people in first (open or join a room, send its link, find
  someone), then log three.
- **Icons:** a tick or bookmark means on Up next; a star means log it.
- **Push text:** anything a person sends is titled with their handle.
- **Home's sums:** each title once, in the highest section that wants it (new episodes and
  what people are on can repeat one). For you is what your people loved that *you* haven't
  seen; the "half of it hasn't seen it" rule is only for a room's own picks. No match % until
  you share three. Tonight counts a friend's bad score against a title. × hides a title from
  Home for a week, whichever row it was in. "Right now" is the last fortnight.
- **Top of Home (the owner's pick, A):** the counts are one line,
  and every row with a question in it (finished it, what you're on, what your AI sent) shares
  one card. "Watched E9" knows how long the season is.
- **Feed's sums:** imports and what you loved when you joined are history, not news, so they're
  in no feed and no awards. A room's awards come from its whole month, and never from a private
  log. A feed loads older posts as you reach the bottom, never shows a gap, and says "caught
  up" only at the end. On a season, each person's score says which episodes it's for, and
  scores for different episodes aren't averaged.
- **A room's awards (the owner's pick, 1A):** one low row with the days left beside the month;
  a tap opens them all, with who gave what, sharing and the cut-out number. The orange New line stays as it was.
- **The top of every tab:** the fan as a band from edge to edge (the owner's pick, C), square
  corners, right under the clock, with the bell and your head sitting on it.
- **Runs (the owner's picks, 1A and 2B):** the tab leads with the run you're closest to finishing
  and the next thing on it, then your people's, yours, ones picked for you, popular. A run of
  yours is edited on its own page; nothing saves until Done. Numbers show on numbered runs and
  Print Run's own, and new runs start numbered. A run opens from anywhere, fetched if it isn't
  loaded, and search asks for everyone's. Shared links are `/s/<id>`, which opens the web page
  for now: add `/s/*` to the worker's appLinks once the version that reads it is out, since
  older ones would open and do nothing.
- **Me too** fills in their stars but logs nothing until you say so.
- **Notifications:** your rooms hear when you finish something (the newest replaces the last, so
  an evening is one buzz; never "just me", seasons, episodes or old logs), and you hear about
  reactions, replies and "watch this". A tap goes to the title, the room or the bell. Off in
  settings stays off.
- **The title page:** something not out leads with Up next and its date. A season is rated under
  its episodes; an episode you've rated opens your rating instead of unticking. Your people's
  lines open their log. The services you pay for come first and open.
- **The log sheet:** "Just me" sits under the words, beside Hide a spoiler. What you add after the stars shows at once and
  the rest is fetched when the sheet closes. "Still watching it" never loses your place.
- **You:** the year, the week and the page to share are one card. A count opens the Journal on that kind.
- **A room you opened** (the owner's call): tap its name to rename it; "Who's in it" takes someone
  out, and its code stops working for them. Search rows have a star that goes straight to the stars.

## Rules carried over

- Commit messages end with the two attribution lines the session gives; no model names
  in commits or code.
- Never put the owner's email, the Supabase service key, `.p8` keys or passwords in the
  repo or in chat.
- Sentence case in the UI. Features switched off behind flags, never deleted.
- Show visual options before building anything new that wasn't already agreed.
