# The App Store listing

Ready to paste into App Store Connect → the app → **App Store** tab.
The character counts are checked against Apple's limits.

## Name (29/30)
Print Run: Movie & TV Tracker

(Plain "Print Run" is held by another developer, and Apple counts "PrintRun" as the same name, so
the name carries what the app does. "Movie" and "tracker" are the words people search. The icon on
the phone says Print Run. Set in App Store Connect on 2026-12-21; "Print Run 1/1" before that.)

## Subtitle (30/30)
Diary for books, games & shows

## Promotional text (162/170)
Can be changed any time without a new build.

Log every film, show, book and game in a few taps, see what your people made of it, and find what to get to next. Bring your Letterboxd or Goodreads log with you.

## Keywords (100/100)
Comma-separated, no spaces. Words already in the name and subtitle are left out, since Apple
counts those anyway. No other apps' names: Apple rejects those (guideline 2.3.7).

```
film,films,movies,log,watchlist,review,rating,friends,club,reading,series,journal,ranked,cinema,list
```

## Description

Print Run is a small, private place for you and your friends to keep track of everything you watch, read and play, and to see what everyone else made of it.

LOG IT IN A FEW TAPS
Films, TV, books and games, side by side. Drag across the stars in half stars, tap what made it or what went wrong, add a line if you want one. Seasons and episodes too, and a shark for the season where it all went downhill.

YOUR PEOPLE
Make a room with the people whose taste you trust and share the code. The Feed shows what they finished, what they gave it and what they said. React, reply, or tap Me too when you've seen it as well.

WHAT YOU'RE ON
Home keeps what you're in the middle of up top: tick off an episode or move your page on, or log it when you're done. Up next holds everything you mean to get to, tells you when something lands on your streaming services, and picks one when you can't decide.

YOUR FAVOURITES, IN ORDER
Your Journal keeps every one in order, and Ranked keeps your favourites in the order you'd defend. Change your stars and it asks where it goes now; Sharpen asks a few quick this-or-that questions to settle the close calls.

RUNS, AWARDS AND YOUR YEAR
Make runs of things worth getting through together. Your room gets monthly awards, and December brings your year in review, ready to share.

ON YOUR HOME SCREEN
Widgets for your room and what you're on, and a Live Activity while you're watching.

BRING YOUR LOG
Import your ratings from Letterboxd, Goodreads, Steam, TV Time or Trakt in one go.

YOUR ROOMS ARE YOURS
A room is only seen by the people in it. Report and block are always one tap away, and you can close your account from Settings.

## What's new in this version
(For 2.1.0. A draft: not submitted, waiting on an OK.)

Can't decide? Spin. Flick through your Up next from Home and see where it stops. Say how long you've got if you like.

Your year in review is on Home through January.

Easier to start on your own. Search opens on things you've probably seen, so your first three take a minute. Home gets out of the way once you've logged three things, and Feed opens on everyone until you have people of your own.

Bring your log in one go. Hand over the zip from Letterboxd or Trakt just as it came, or your Goodreads file, and Print Run works out what's in it.

Rooms can tell you when someone finishes something. You'll be asked once, in the room.

If you log shows a season or an episode at a time, your year in review counts them now. When your best five are tied, your Ranked order decides.

## Screenshots
`store/screenshots/iphone-6.9-1.jpg` to `-6.jpg`, 1320×2868: the **6.9" Display** slot, in order
(Apple scales them for the smaller iPhones). Each is the native app's demo on an iPhone Pro Max
simulator, launched with `-demo -drawn` so every poster and still is a drawn one and other
people's artwork stays out of the listing, then framed with a caption on orange:
1 Your movie & TV watchlist · 2 A movie diary in a few taps · 3 See what friends watched and read ·
4 Rank films, shows, books & games · 5 Monthly awards for your film club · 6 Your TV tracker on your Home Screen.
The captions carry the words people search, since Apple reads screenshot text for search
(not uploaded yet, they go up with the next version).
To make them again, run the "Native store screenshots" workflow, save its six pictures to a folder, then
`python3 tools/store-shots/frame.py <folder>` frames them and `recaption.py` beside it puts the captions on.

## The rest of the page
| Field | Value |
| --- | --- |
| Category | Primary **Entertainment**, secondary **Social Networking** |
| Price | Free |
| Support URL | https://thinkswim.com.au/printrun-support.html |
| Contact email | support@thinkswim.com.au |
| Marketing URL | https://thinkswim.com.au/print-run.html |
| Privacy Policy URL | https://thinkswim.com.au/printrun-privacy.html |
| Copyright | 2026 Thinkswim |
| Age rating | Answer the questionnaire honestly: no violence, sex, drugs, gambling or horror content of the app's own. **User-generated content: yes**, with reporting, blocking and a word filter. Expect 13+ (Apple's rating for apps where people post to each other). |
| App Privacy | Section 1 of `STORE.md` has every answer. |

## App Review Information
- **Sign-in required:** yes. Give them a demo account (email and password) with a room, a few
  friends and some entries in it. Apple won't make one, and an app they can't get into is rejected.
- **Notes for the reviewer** (paste, then fill in the account):

> Print Run is a private log of films, TV, books and games, shared with small rooms of friends.
> Sign in with the demo account above. It is in a room called Movie Night with two test
> accounts (demo_mia and demo_tom) who have logged a few things, and it follows them, so the
> room, the Feed tab and the suggestions have something in them.
> Terms of use (no tolerance for objectionable content or abusive users) are agreed to on the
> sign-in screen: https://thinkswim.com.au/printrun-terms.html
> Reporting and blocking: in the Feed, tap ••• on anyone's post for "Report this post" and "Block".
> Press and hold a reply to report it. A profile (tap their face) has Report and Block too.
> Blocks are undone from Settings → Blocked (tap your character, top right, then Settings).
> Deleting an account: tap your character, top right, then Settings → Close your account.
> Notifications are optional and only sent for things in your own rooms.
