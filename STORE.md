# Getting Rooms into the App Store

Written from the code, not from memory. Every "Not Collected" below is something you can
check in `index.html` rather than something we decided to say.

Re-read this against the code before you submit — if a feature landed since, the answers
may have moved. `policy.test.mjs` catches the privacy page drifting; nothing catches this
file, so it is on you.

---

## 1. App Privacy — the nutrition label

App Store Connect → your app → App Privacy. Work down its list; everything not named
below is **Not Collected**.

### Contact Info → Email Address — **Collected**
- Linked to the user: **Yes**
- Used for tracking: **No**
- Purpose: **App Functionality** only

Held by Supabase Auth for sign-in and the six-digit code. Never in the app's own tables,
never shown to another user, never mailed anything else.

### User Content → Other User Content — **Collected**
- Linked to the user: **Yes**
- Used for tracking: **No**
- Purpose: **App Functionality** only

Entries and what you wrote in them, the parts you singled out, lists, your ten, handover
notes, your bio. All of it typed by the person.

### Identifiers → User ID — **Collected**
- Linked to the user: **Yes**
- Used for tracking: **No**
- Purpose: **App Functionality** only

The account's UUID. It is how a row knows whose it is.

### Identifiers → Device ID — **Collected**
- Linked to the user: **Yes** · Used for tracking: **No** · Purpose: **App Functionality** only

The phone's notification token (APNs), kept so notifications reach the right phone. Removed
when Apple says it's gone or notifications are switched off.

### Diagnostics → Crash Data — **Collected** (web app only; the native app, 2.0 on, sends none)
- Linked to the user: **Yes** · Used for tracking: **No** · Purpose: **App Functionality** only

The app's own error reports: what broke and where, so it can be fixed. The account id is
dropped from them when an account is closed.

The native app (2.0 on) has no error reports: it writes to no errors table and has no crash
reporter. The label can say Not Collected here once only native builds are on the store;
keeping Collected over-declares, which Apple accepts. Checked against `Backend.swift`'s
tables on 20 Dec 2026: everything it stores is covered by the four kinds above (reports and
blocks are User Content and User ID).

### Everything else — **Not Collected**

Worth knowing *why*, because App Review may ask:

| Apple's category | Why not |
| --- | --- |
| Location | The app never calls `navigator.geolocation`. The two-letter country code for "where can I watch this" comes from the phone's language setting, stays on the device, and is sent only with a streaming-availability lookup. That is not location data under Apple's definition. |
| Purchases, Financial Info | Nothing is sold in the app today. **This changes the day you add a paid tier.** |
| Contacts | Never requested. |
| Health & Fitness, Sensitive Info | Not applicable. |
| Browsing History | None kept. |
| Search History | Searches are passed to the proxy and forgotten. The proxy caches by *title*, never by person, so there is nothing to attribute to anyone. |
| Usage Data | **There is no analytics in the app at all** — no tag manager, no session recorder, no advertising kit, no pixel, no beacon. `offsite.test.mjs` fails if one is added. |
| Other Data | Nothing left over. |

### Data Used to Track You: **None**
No advertising identifier, no data broker, no cross-app or cross-site tracking, no
third-party SDK of any kind.

### Third-party SDKs
**None.** The type and the Supabase client are served from the app's own address. Nothing
is fetched from a CDN at runtime; `offsite.test.mjs` is the test that keeps it true.

---

## 2. Guideline 1.2 — User-Generated Content

Built in v21. All four are in place; the last one needs your contact address.

- [x] **A way to filter objectionable material** before it is posted. Three lists, checked
      at the point of writing, on entries, replies, handover notes, handles, bios, room
      names and club names. Slurs go from everything. Swearing goes from everything too,
      with one exception: "this film is fucking great" is a review, and refusing it would
      teach people the app is stupid and to write around it — so that one word stays in a
      review and goes from a name, along with all the rest. A name is stricter because
      everybody else has to read it and cannot look away from it.
      Since v25 the same three lists are in the database as `bad_word()` and `bad_name()`,
      enforced by `claim_handle()` and by check constraints on every name column, so the
      filter is not just a sign on a door that anyone with a console can walk past.
      Every pattern is anchored, and there is a short unanchored list for names only with
      the innocent hosts taken out — Scunthorpe, Hitchcock, assassin, shiitake, Moby Dick,
      Pissarro and Fukunaga are ordinary things to write about films, and a filter that
      trips on them is worse than no filter. `names.test.mjs` holds every one of them.
- [x] **A way to report an entry or a person.** A Report link on every entry that is not
      yours and on every profile that is not yours. Seven reasons and a free line. Rows
      land in `reports`, which nothing can read through the API — **you read them in the
      SQL editor.** The privacy page promises a person looks within a day; that promise
      is yours to keep.
- [x] **A way to block.** Symmetrical: neither of you sees the other, any following
      between you ends, and anything either handed the other goes. Enforced by
      `apart_from()` inside every read policy, so the rows never leave the database — not
      a curtain over something still being delivered. Undone in Settings → Blocked.
- [ ] **Published contact information** reachable from inside the app. The privacy page's
      contact line covers this the moment the two blanks are filled in.

**What you have to actually do:** check the `reports` table. A report mechanism with
nobody reading it is worse than none, and the page says within a day.

```sql
select r.created_at, r.reason, r.note,
       p.handle as about, q.handle as from
  from reports r
  left join profiles p on p.id = r.about_user
  left join profiles q on q.id = r.reporter
 order by r.created_at desc;
```

---

## 3. Other guidelines, and where Rooms stands

| Guideline | Where we are |
| --- | --- |
| **5.1.1(v)** In-app account deletion | **Done.** Settings → Close your account. Needs schema v19 run. |
| **5.1.1(ii)** Data minimisation | Fine. Nothing collected that the app does not use. |
| **1.2** User-generated content | **Done** in v21, bar the contact address. See above. |
| **4.2** Minimum functionality | A wrapped website is the risk. Push notifications, the native share sheet and haptics are the usual answer, and the 34 animations help. |
| **4.8** Sign in with Apple | **Probably not required.** 4.8 bites when an app offers a *third-party or social* login. Rooms has its own email and password account through Supabase, which is first-party, so the requirement should not attach. Worth a second opinion before you rely on it. |
| **3.1.1** In-app purchase | Applies the day you charge. Digital content sold to users must go through Apple's IAP, at Apple's cut. |
| **2.1** App completeness | Give App Review a working demo account in App Review Information. They will not make one. |

---

## 4. The data sources — what their terms ask, and what we do

Checked October 2026 against each source's published terms. **While Rooms is free and earns
nothing, none of them needs a commercial licence.** The moment it earns anything — the paid
tier previewed in Settings, ads, affiliate links — that changes, and the "if it ever charges"
column is the to-do list.

| Source | Free use asks for | Done in the app | If it ever charges |
| --- | --- | --- | --- |
| **TMDB** (film, TV, posters, logos) | Non-commercial use, credit with TMDB's approved logo plus *"This product uses the TMDB API but is not endorsed or certified by TMDB"* in an About/Credits area; their logo less prominent than ours, never recoloured or stretched | Settings → Credits: logo, sentence, link | A written commercial agreement with TMDB (they may charge). TMDB decides what counts as commercial, so email them first. |
| **JustWatch** (where to watch, via TMDB) | Every use credited to JustWatch — TMDB revokes keys that don't | "Via JustWatch" on every where-to-watch block, and in Credits | Covered by the TMDB agreement; check JustWatch's own terms at the same time |
| **IGDB** (games, via Twitch) | Non-commercial use under the Twitch Developer Service Agreement; 4 requests a second, 8 open at once | Credit in Settings → Credits; the worker answers repeat questions from memory and retries once on a 429 | A partnership — free, in exchange for a visible, permanent credit. Ask partner@igdb.com |
| **Open Library** (books) | The data carries no rights claim. The live API asks every app to identify itself (name + contact) and not to be a high-traffic commercial backend | The worker sends `Rooms/1.0 (contact)`; set the contact with `wrangler secret put CONTACT` | Keep traffic cached and modest, or move to their free monthly data dumps |

Things that keep this true:
- **Redeploy the worker** (`wrangler deploy`) after any change to `worker.js` — the app's
  pages update on push, the worker does not.
- **Set `CONTACT`** to a real email address. Until you do, the app's address stands in.
- The TMDB logo loads from TMDB's site. Downloading it from TMDB's logos page into `icons/`
  and pointing Credits at that copy would remove one more outside request.
- Cloudflare's shared cache does nothing on a `*.workers.dev` address; the worker's
  in-memory cache does the work there. A custom domain on the worker would add the shared
  cache on top.

---

## 5. Before you can submit

- [x] Fill the two blanks in `privacy.html` (company name, contact email).
- [ ] Accept Supabase's data processing agreement. The privacy page says a signed one
      exists; make that true.
- [ ] Run the whole of `schema.sql` (now v37) in the SQL editor, or let the backend workflow do it.
- [ ] Set yourself a way of seeing new reports. Nothing notifies you today.
- [ ] Decide what goes in `settings` before the first build. Anything you might want to
      change in a hurry belongs there, because after the first release a one-word change
      costs a build, an upload and a day or two of review. Four keys exist: `nope` (extra
      slur patterns), `foul` (swearing, refused in a review as well as a name), `name_only`
      (refused in a name only) and `report_reasons` (the wording on the report form). None
      can weaken what shipped — extra patterns are added to the bundled lists, never
      substituted, and a bad row is ignored, not obeyed.
- [x] 1024×1024 icon, no alpha channel, no rounded corners. Drawn by `tools/icons.cjs` straight into the Xcode project.
- [x] Wrap it — Capacitor. The Xcode project is in `ios/`. Getting it on a real device: section 6.
- [ ] Watch the 34 animations on real hardware. A phone is not a headless Chromium.
- [ ] Apple Developer Program membership, $99/yr.
- [ ] Privacy policy URL in App Store Connect, pointing at the published `privacy.html`.


## 6. Running it on your iPhone

The app is the same page as the website, bundled inside a Capacitor app (`ios/`), so it opens
offline and App Review sees an app. `npm run ios` builds it and opens Xcode.

**Once, on the Mac**
1. Install **Xcode** from the Mac App Store, open it once and let it install the iOS parts.
2. Install **Node** (the LTS from nodejs.org) if `node -v` in Terminal says it isn't there.
3. In Terminal:
   ```
   git clone https://github.com/dontdateleos/Rooms.git
   cd Rooms
   npm install
   npm run ios
   ```
   Xcode opens on the project.
4. In Xcode, click **App** at the top of the left-hand list, then **Signing & Capabilities**.
   Under **Team**, choose **Add an Account…**, sign in with your Apple ID, and pick it.
   If it says the bundle identifier `com.touringgroup.rooms` isn't available, change it to
   something only you would use (and change `appId` in `capacitor.config.json` to match).
5. Plug the iPhone in, unlock it and tap **Trust**. On the phone, turn on
   **Settings → Privacy & Security → Developer Mode** (it restarts).
6. Pick the iPhone at the top of the Xcode window and press **▶ Run**. The first time, the
   phone asks you to trust the developer: **Settings → General → VPN & Device Management**.

A free Apple ID is enough to run it on your own phone (it lapses after a week; Run again).
TestFlight and the App Store need the paid membership.

**After a change:** `git pull`, then `npm run ios` (or `npm run sync` with Xcode already open)
and Run again.

**What the app does differently from the website** (search the page for `NATIVE`): the phone's
own haptics, share sheet and status bar; links it hands out point at the website; cards and
exports go to the share sheet, since an app can't download; notifications come through Apple's
push service (below). Still to come: barcode scanning, and links that open the app.

**Notifications in the app** need one key from Apple, made once:
1. developer.apple.com → Certificates, Identifiers & Profiles → **Keys** → **+**.
2. Name it `Rooms push`, tick **Apple Push Notifications service (APNs)**, Continue → Register.
3. Download the `.p8` (once only) and note its **Key ID**.
4. In GitHub → Settings → Secrets and variables → Actions, add `APNS_KEY_P8` (the whole file)
   and `APNS_KEY_ID`. `APPLE_TEAM_ID` is the one the TestFlight workflow already uses.
5. Actions → **Deploy the backend** → Run workflow. It hands the key to the worker.
