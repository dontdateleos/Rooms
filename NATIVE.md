# The app

How Print Run looks and behaves, and what the owner has decided. "The owner's pick" marks a
choice made from mocks: don't change one without asking. Code comments that say "as in
index.html" mean the old web app, which is in git before 7b9ff45.

## Decisions (change them here if they change)

| | Decision |
|---|---|
| Release | Same App Store listing and bundle id (`com.touringgroup.rooms`) as the first app, so accounts, entries and lists carried over. |
| Backend | No schema changes unless a screen truly needs one. |
| Dependencies | `supabase-swift` only. No UI libraries. |
| Names | Lists are called **runs** wherever you read them. Rooms are still the group feature. The code says lists and Rooms. |

## The screens

Four tabs, **Home · Feed · Runs · Library**, in a bottom bar with the orange **+** (search, to
log something) in its middle. **You** is the character top right, with the bell beside it.
Views are in `ios/Native/Rooms/Views`, the logic in `ios/Native/RoomsKit`.

| Screen | What it does | View |
|---|---|---|
| Home | What you're on, one question at a time, Tonight, For you, what's out | `HomeTab`, `HomeMore` |
| Feed | Your people's entries, by title; Friends, your rooms, Everyone | `FeedTab`, `RoomViews` |
| Runs | Runs to finish, your people's, yours, picked for you, popular | `ListsTab`, `RunCards`, `RunEditor` |
| Library | Up next, Journal, Ranked | `LibraryTab`, `UpNextMoreView`, `RowHold` |
| Title page | Plot, scores, your people, where to watch, episodes | `TitlePage`, `CreatorPage` |
| Log sheet | Stars, bubbles, words, day | `LogSheet` |
| You | Your page, friends' profiles, settings, year in review, Your AI | `YouViews`, `SettingsViews`, `ReviewViews`, `YourAIView` |
| Search | Films and TV, books, games, and people, in one search | `SearchView` |
| Bell | Follows, faces on what you wrote, friends finishing your Up next | `NotesPage` |

## Look

White and orange, whatever the phone is set to. Colours and type are in `Keynote.swift`, each colour
with a day and a night side; `Paper.swift` says which a screen is in (`.page()`, `.night()`). Accent orange `#FF5A1F`, the studio's: the same
one in the logo, the site and the other apps. Small orange words go on black only; on paper use `#B33407`.

- **Main action:** an orange pill button with black text; smaller ones are outlined. Haptics on taps that change something.
- **Scores** are half stars stored as integers 1–10, shown as `4½★`, never `4.5★`.
- **Motion** (`Motion.swift`) respects Reduce Motion everywhere. CI's shots keep characters still.
- **The mark** is the owner's square fan (`Shared/FanMark.swift`, measured off their artwork).
- **White and orange** (the owner's pick): the black version's layout, unmoved, on warm white with
  slightly lighter cards. Titles are in light Helvetica Neue, names and small print in the phone's font.
  Tonight and Feed are plain behind a cover, with no blurred colour. `Flags.paper` off brings back
  the black one.
- **Still dark:** Ranked (until the owner has seen it in white: `Flags.paperRanked`, CI's `rankedpaper`
  shot), the opening, the year in review, shared pictures and the widgets.
- **Shown and turned down:** everything on black with the new layout, big dotted figures, orange light,
  grain on covers, cream, coffee, blocks, shelves, one card at a time, a cover lighting the top of each tab.
- **The top of every tab** (the owner's pick): the bright fan under the clock, with the title printed
  on it in black (`TitleFan.swift`), orange wedges on the page's white. It opens from the bottom right,
  so its widest white stripe is on the left, where the words go; the stripe is cut to fit them.
  The bell, your head and "+ New run" are pale buttons at its top right. On Home the title is
  "1 on the go." under the day and how many are up next. Short phones keep it on one line.
  The charcoal fan is kept behind `Flags.titleOnFan`, the first bright band behind `Flags.quietFan`.
- **The +** is an orange pill, 56 by 38, flat, no glow (the owner's call). The whole slot takes the tap.
- **Orange marks what's new for you:** a dot on the Feed tab and a NEW line where the unseen
  posts end, "New episode" (last week) or "Out now" (last fortnight) on Up next covers, and the
  tick on "all caught up".
- **Icons:** a tick or bookmark means on Up next; a star means log it.
- **Characters** are the owner's sixteen flat heads (`Resources/Heads`), each printed in one of
  four inks: orange, blue, yellow or paper. You pick a head and an ink, nothing else. The heads
  stay still (the owner's call: small life, no bouncing); from 28pt up only their eyes move. A
  head saves in the web app's old "colourway-getup" form, so everyone already has one.
  `tools/head-eyes.py` cuts the eyes out.
- **Stamps** (`StampFace`): beside a name a head is a small square stamp, zoomed in, white eyes
  (`tools/head-stamps.py`). Your own top right, bigger ones and the ones you choose from stay whole.

## Home

- What you're on, "Finished it?" and what your AI sent are slim rows sharing one card (the
  owner's pick, A). "Finished it?" has small stars to drag (they log to Everyone, as the log sheet does) and an × that hides it for a week; a
  long press can say you gave up.
- Then Tonight (one thing from Up next to start now, with the reason), For you, Out this week,
  your people, Popular this week and Coming out.
- **Spin**, on the Tonight card, opens a reel you flick (the owner's pick, B; `Spin`, `SpinView`). It's Up
  next without what isn't out, filled out with popular titles when there are fewer than four. Which one it stops on is
  picked evenly before the covers move, never the same one twice running. "How long have you got?" is
  one optional question, and a film of unknown length never claims to fit.
- In December and January an orange card opens your year (the owner's pick, 2B). It goes for that
  year once the review's been opened from anywhere, or the card's closed.
- Each title shows once, in the highest section that wants it (new episodes and what people are
  on can repeat one).
- For you is four rows at most, each a cover, one line of why and a round plus (the owner's pick).
- The round plus is the one way onto Up next, and turns into an orange bookmark once it's there. Only
  the wide card at the top of Runs spells it out.
- For you is what your people loved that *you* haven't seen. The "half of it hasn't seen it"
  rule is only for a room's own picks. A × hides a title from
  Home for a week, whichever row it was in. "Right now" is the last fortnight.
- Your month is a sheet shown once, in the first week of the next month.
- Just finished and Hot take were left out: the Feed covers the first.
- Start steps bring your people in first (open or join a room, send its link, find someone),
  then log three, or bring a log from another app (a grey button). Three logs finishes them, friends or not (the owner's pick, A). After that,
  someone still on their own gets one row to invite somebody, and closing it is for good.

## Feed and rooms

- A title two or more people logged is one group, a run of bare logs by one person is a line,
  anything with words is a card. Posts lead with the title's wide still; a book is its cover on
  a blurred copy of itself.
- Everyone (the owner's pick, A) is public posts from the last week, most talked about first. Until a week has
  40 of them, older public posts follow underneath, newest first, so it never looks empty.
- With nobody to follow and nobody in a room with you, the Feed opens on Everyone with a "Find
  someone" card on top (the owner's pick, A). Friends is still there to tap.
- Imports and what you loved when you joined are history, not news, so they're in no feed and
  no awards. On a season, each score says which episodes it's for, and scores for different
  episodes aren't averaged.
- **What's ahead of you waits** (`Ahead`). While you're partway through something, a post about a part
  you haven't reached says what it's about and where you are, with "Show it", and hides its score,
  words and replies everywhere it appears. Something you haven't started, or have logged, hides nothing.
  A notification leaves the stars and words out when someone in the room is partway through it.
- **Wanted in here** (`WantedHere`, `room_wants`) is what two or more of a room have on Up next, for the
  people who chose to share theirs with it. It's off until each person turns it on, and `privacy.html` says how it works, so change both together.
  A title counts from the day after it was added, so nobody can fill a list to see what comes back.
- Someone else's post has Report and Block in its ••• menu; a reply is reported by pressing and
  holding it; an entry's own page has "Report this". App Review's guideline 1.2 needs all three.
- "+ Me too" on a friend's post fills in their stars and bubbles but logs nothing until you say so.
- Three rooms at most. The room page has who's in it, what each is on now, "Waiting on you"
  (two or more loved it, or one gave it 5★, and you haven't logged it), the latest, then the
  code, the link, the year picture and leaving. The year picture is titles and average stars only,
  never who logged them or how many did (the owner's call): most logs are for the room.
- A room you opened (the owner's call): tap its name to rename it; "Who's in it" takes someone
  out, and its code stops working for them.
- A room with someone else in it offers its notifications in one row (the owner's pick, 1A): our
  words first, then the phone's question. It goes for good once answered, and isn't there if the
  phone's already been asked.
- A room's awards (the owner's pick, 1A) are one low row with the days left beside the month; a
  tap opens them all. They show all month as "so far" and are final through the first week
  after. They never come from a private log.

## Runs

The owner's picks, 1A and 2B. The tab leads with the run you're closest to finishing and the
next thing on it. A run of yours is edited on its own page; nothing saves until Done. Numbers
show on numbered runs and Print Run's own, and new runs start numbered.

## Library

The owner's picks, 1A and 2A. **Ranked's look stays as it is.**

- **Up next** leads with one card for what's moving, then filters that only offer what has
  something behind them, then covers. What you're on isn't in the grid as well. Anything added
  after you've dragged goes on top.
- **Journal** opens on the year as twelve bars that go to their month. A month's episodes of one
  season are gathered into one. Search, kinds and the list view are behind one button.
- **Best by year** (the owner's pick, A: one cover a year): your best of each year things came out,
  apart from the Journal, which is about when you logged it. Your stars, then Ranked, then the newest
  log; what you put down comes last. Gaps show for films and shows only, in the last ten years, below
  your newest. A year's page lists yours, then well-rated ones you haven't logged. The picture to share
  leaves out Just me. **How you get to it isn't decided, so nothing links to it yet.** `ByYear`, `ByYearViews`.
- **Ranked:** drag a row by its grip or hold it anywhere. Anything not yet in your order leads
  (the owner's pick, A): "3 films to place", and Place them asks about each in turn. Placing asks
  only against things with the same stars, four questions at most. Sharpen asks about close pairs.
- Change a log's stars and the title leaves its old place, and the same questions place it again.
  Skip them and it goes by its stars.

## Title page

- Only the buttons you need (the owner's pick): "Watched it" and a grey "Start watching", then "Log
  again" alone once it's logged, with "Start watching" in •••. While you're on it the Watching card
  takes their place, and "Put it down" is in •••. Up next is the bookmark; Tell someone is in •••.
- Something not out yet leads with Up next and its date.
- Your stars show once: your card, with what your people gave it on one line under it (the owner's pick).
- Your people's scores are hidden until you rate. Then "Your people say" counts their bubbles.
- A season is rated under its episodes; an episode you've rated opens your rating instead of
  unticking. The services you pay for come first.
- Wherever a streaming service is named, `JustWatchCredit` sits under it: their terms ask for it.

## Search

- Always starts on All; one tap narrows it to one kind, as in the Journal (the owner's pick).
- Until you've logged three things it opens on "Seen any of these?" (the owner's pick, 3B): twelve
  covers of what nearly everyone knows and you haven't logged (`Catalog.famous`), a tap to rate each. The keyboard waits
  until you tap the box. A show logged by the episode counts as one thing.

## Log sheet

- The owner's picks, A and B: let go of the stars and it's logged, with Undo in a bar under them.
  There's no Save button. What you add after shows at once and is sent when the sheet closes.
- One set of bubbles follows the score (`Reasons`), with "+ other". Pick as many as you like.
  They show as plain words, not "Loved …". The two you use most come first.
- Every log, new or being changed, has Today / Yesterday / a calendar and Rewatch in view (the owner's pick). The calendar
  turns into the date once you've picked one. "My rooms" and "Just me" sit under
  the words, beside Hide a spoiler. With neither on, everyone sees it (the owner's pick, 30 December 2026), and a line
  says who can: under the words, then in the Logged bar once it's logged. An import stays with your rooms. "Still watching it" never loses your place.
- With no signal, a log or a change to one waits on the phone and goes when you're back (`Outbox`).
  A new log's id is made on the phone, so sending it twice still leaves one.
- A show **jumps the shark** when a later season scores 1½★ or more under its best earlier
  season. The sheet picks the bubble for you and says why; taking it off sticks.

## You

Tap your head to change it. Settings is one list that fits a screen, and each row opens its own small
page. "Show older logs to everyone" is there while you have logs only your rooms can see; it asks first and
leaves "Just me" alone. In the bell an orange dot marks what's new, and what one person finished off your Up next within a
day shares a row (the owner's picks). How you rate is the same chart your friends' pages have. The year, the week and the page to share are one card. A count opens the Journal on that kind.
Your year in review opens from here in December and January, and ends on the whole year as one
orange poster to share (the owner's pick, A): your count, five covers and your handle. A
picture you share never names a "Just me" log, though your own totals count it. Ties
in your five best follow your Ranked order, and someone who only logs seasons and episodes gets
their shows instead of an empty year. A room's year stays on offer through January. "Bring your log" (`Importer`)
takes Letterboxd, Goodreads, Steam, TV Time and Trakt: rated rows are logged on their own day,
unrated ones go to Up next or are left out, and anything already logged is left alone. Seen but
never rated (Goodreads' read shelf, Letterboxd's diary and `watched.csv`) is always left out, and a
row with no close match is listed, never guessed.
The page says how to get your log out of each app, then has one button that takes the zip as it
came or a single file (the owner's pick, B; `Zip`). It asks what they are only when the file doesn't say.
"Download everything" (`export_me`) hands over one JSON file, deleted from the phone once it's sent.

## Links and the phone's own bits

- **The iPhone's search and Siri** (`PhoneSearch`, `Findable`): what you're on, Up next and your log are in
  the phone's own search, and "Log Heat in Print Run" opens the log sheet. Siri knows titles you're on or
  have on Up next by name; for anything else, "Log something in Print Run" asks which. It never logs without
  your stars. All of it stays on the phone and goes when you sign out.
- **Out today** (`OutDays`): something on Up next that isn't out yet gets a notification at nine on the day,
  kept by the phone. New episodes still come from the worker.
- We never ask for App Store ratings (the owner's call).

- `/i/`, `/u/`, `/w/` and `/s/` (a run) on the worker, and `printrun://`, open the app.
- A tapped notification goes to the title, the room, the bell or your year (1 December's). Your rooms hear when you finish
  something (the newest replaces the last; never "just me", seasons, episodes or old logs), and
  you hear about reactions, replies and "watch this". Anything a person sends is titled with
  their handle. Off in settings stays off.
- "Tell someone" sends a push the worker writes from the saved row, never from the request.
- The widget, the share extension and the Lock Screen's Watched button hand things over through
  the App Group in `Shared/RoomsShared.swift`. A step taken there is kept on the phone at once
  and sent by the app.
- Holding the + and the app icon's quick actions offer the same steps ("Watched E7", "+10 pages").

## Building it

- **The project is code:** `ios/Native/project.yml`, turned into an Xcode project by XcodeGen on
  CI. Never hand-edit or commit a `.pbxproj`.
- **RoomsKit** has no SwiftUI in it, so its logic can be unit tested, on Linux too. Every write
  goes through `RoomsService`, which has a live and a demo version: a new one needs both.
- **`Reference.swift`** (in the tests) holds the web app's own answers for scores, characters and
  the word filter. It isn't generated any more, so don't regenerate it.
- **Demo mode:** `-demo` loads `Resources/demo.json` with no network for data; its dates move with
  today. `-screen <name>` opens one screen, `-drawn` swaps every poster for a drawn one.
- **Screenshots:** a new screen gets a `Screen` case in `RoomsApp.swift` and its name in `SCREENS`
  in `.github/workflows/native.yml`. The pictures are the run's artifact, and each is printed in
  the log as base64 between `SHOT <name>` markers.
- **The character type is `Blob`,** because `Character` would shadow Swift's own.
- **Store screenshots** come from "Native store screenshots", run by hand with `-drawn`, so other
  people's artwork stays out of the listing.
