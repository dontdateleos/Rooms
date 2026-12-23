# Print Run and the App Store

What we tell Apple, and what the data sources ask of us. Every "Not Collected" below is
something you can check in the code. Nothing tests this file or the privacy page, so if a
feature has landed since, read them against the code before you submit.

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
| Location | The app never asks for it. The two-letter country code for "where can I watch this" comes from the phone's language setting, stays on the device, and is sent only with a streaming-availability lookup. That is not location data under Apple's definition. |
| Purchases, Financial Info | Nothing is sold in the app today. **This changes the day you add a paid tier.** |
| Contacts | Never requested. |
| Health & Fitness, Sensitive Info | Not applicable. |
| Browsing History | None kept. |
| Search History | Searches are passed to the proxy and forgotten. The proxy caches by *title*, never by person, so there is nothing to attribute to anyone. |
| Usage Data | **There is no analytics in the app at all** — no tag manager, no session recorder, no advertising kit, no pixel, no beacon. |
| Other Data | Nothing left over. |

### Data Used to Track You: **None**
No advertising identifier, no data broker, no cross-app or cross-site tracking, no
third-party SDK of any kind.

### Third-party SDKs
**None.** The type and the Supabase client are served from the app's own address. Nothing
is fetched from a CDN at runtime.

---

## 2. Guideline 1.2 — User-Generated Content

All four are in place.

- [x] **A way to filter objectionable material** before it is posted. Three lists, checked
      at the point of writing, on entries, replies, handover notes, handles, bios, room
      names. Slurs go from everything. Swearing goes from everything too,
      with one exception: "this film is fucking great" is a review, and refusing it would
      teach people the app is stupid and to write around it — so that one word stays in a
      review and goes from a name, along with all the rest. A name is stricter because
      everybody else has to read it and cannot look away from it.
      The same three lists are in the database as `bad_word()` and `bad_name()`,
      enforced by `claim_handle()` and by check constraints on every name column, so the
      filter is not just a sign on a door that anyone with a console can walk past.
      Every pattern is anchored, and there is a short unanchored list for names only with
      the innocent hosts taken out — Scunthorpe, Hitchcock, assassin, shiitake, Moby Dick,
      Pissarro and Fukunaga are ordinary things to write about films, and a filter that
      trips on them is worse than no filter.
- [x] **A way to report an entry or a person.** A Report link on every entry that is not
      yours and on every profile that is not yours. Seven reasons and a free line. Rows
      land in `reports`, which nothing can read through the API — **you read them in the
      SQL editor.** The privacy page promises a person looks within a day; that promise
      is yours to keep.
- [x] **A way to block.** Symmetrical: neither of you sees the other, any following
      between you ends, and anything either handed the other goes. Enforced by
      `apart_from()` inside every read policy, so the rows never leave the database — not
      a curtain over something still being delivered. Undone in Settings → Blocked.
- [x] **Published contact information** reachable from inside the app: Settings → About →
      Contact us.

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

## 3. Other guidelines, and where Print Run stands

| Guideline | Where we are |
| --- | --- |
| **5.1.1(v)** In-app account deletion | **Done.** Settings → Close your account. |
| **5.1.1(ii)** Data minimisation | Fine. Nothing collected that the app does not use. |
| **1.2** User-generated content | **Done.** See above. |
| **4.8** Sign in with Apple | **Probably not required.** 4.8 bites when an app offers a *third-party or social* login. Print Run has its own email and password account through Supabase, which is first-party, so the requirement should not attach. Worth a second opinion before you rely on it. |
| **3.1.1** In-app purchase | Applies the day you charge. Digital content sold to users must go through Apple's IAP, at Apple's cut. |
| **2.1** App completeness | Give App Review a working demo account in App Review Information. They will not make one. |

---

## 4. The data sources — what their terms ask, and what we do

Checked October 2026 against each source's published terms. **While Print Run is free and earns
nothing, none of them needs a commercial licence.** The moment it earns anything — a paid
tier, ads, affiliate links — that changes, and the "if it ever charges"
column is the to-do list.

| Source | Free use asks for | Done in the app | If it ever charges |
| --- | --- | --- | --- |
| **TMDB** (film, TV, posters, logos) | Non-commercial use, credit with TMDB's approved logo plus *"This product uses the TMDB API but is not endorsed or certified by TMDB"* in an About/Credits area; their logo less prominent than ours, never recoloured or stretched | Settings → Credits: logo, sentence, link | A written commercial agreement with TMDB (they may charge). TMDB decides what counts as commercial, so email them first. |
| **JustWatch** (where to watch, via TMDB) | Every use credited to JustWatch — TMDB revokes keys that don't | "Via JustWatch" on every where-to-watch block, and in Credits | Covered by the TMDB agreement; check JustWatch's own terms at the same time |
| **IGDB** (games, via Twitch) | Non-commercial use under the Twitch Developer Service Agreement; 4 requests a second, 8 open at once | Credit in Settings → Credits; the worker answers repeat questions from memory and retries once on a 429 | A partnership — free, in exchange for a visible, permanent credit. Ask partner@igdb.com |
| **Open Library** (books) | The data carries no rights claim. The live API asks every app to identify itself (name + contact) and not to be a high-traffic commercial backend | The worker sends `PrintRun/2.0 (contact)`; set the contact with `wrangler secret put CONTACT` | Keep traffic cached and modest, or move to their free monthly data dumps |

Things that keep this true:
- **Set `CONTACT`** to a real email address. Until you do, the app's address stands in.
- Cloudflare's shared cache does nothing on a `*.workers.dev` address; the worker's
  in-memory cache does the work there. A custom domain on the worker would add the shared
  cache on top.

---

## 5. Still open

- [ ] Accept Supabase's data processing agreement. The privacy page says a signed one
      exists; make that true.
- [ ] Set yourself a way of seeing new reports. Nothing notifies you today.

---

## 6. Keys

All in GitHub → Settings → Secrets and variables → Actions, never in the repo.

**Signing and App Store Connect:** `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` (the whole
`.p8` file, BEGIN and END lines included), from App Store Connect → Users and Access →
Integrations. The key needs the Admin role: each TestFlight run makes its own certificate and
profiles (`tools/asc-sign.mjs`), so there are none to export or keep.

**Notifications** need one key from Apple, made once:
1. developer.apple.com → Certificates, Identifiers & Profiles → **Keys** → **+**.
2. Name it `Rooms push`, tick **Apple Push Notifications service (APNs)**, Continue → Register.
3. Download the `.p8` (once only) and note its **Key ID**.
4. Add `APNS_KEY_P8` (the whole file) and `APNS_KEY_ID` as secrets.
5. Actions → **Deploy the backend** → Run workflow. It hands the key to the worker.
