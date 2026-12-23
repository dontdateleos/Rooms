# Print Run

A SwiftUI iPhone app for logging films, shows, books and games with a few friends, plus its
Supabase database and Cloudflare worker. The code, targets, bundle id and database still say
Rooms, its first name. Those names are in versions people already have, so they stay.

## How to work

- Finish what I asked for without checking in on small things, and tell me the plan in a sentence before long work.
- Every screen must make one of three things easier: logging, seeing what my people are logging, or finding the next thing.
- Show me visual options before building anything that isn't already agreed in `NATIVE.md`.
- Features are switched off behind flags, never deleted without my OK.
- Words people read are in sentence case and follow `VOICE.md`.

## Shipping

- Push straight to `main`. **That can put things live:**
  - `schema.sql`, `worker.js`, `wrangler.toml` or `tools/push-keys.mjs` deploys the live database and worker ("Deploy the backend").
  - The site (`index.html`, `privacy.html`, `terms.html`, `releases.json`, `icons/`) goes out through GitHub Pages on any push.
  - `ios/Native` is only built and tested. Nothing reaches a phone from a push.
- TestFlight is fine. It's run by hand: "Send the Swift app to TestFlight", with `upload` on.
- Never submit to App Review without my explicit OK. In the "App Store listing" workflow, `submit`, `apply-submit`, `resubmit` and `rename` all send it to review, and `release` puts an approved version on the store.
- Commit messages end with the attribution lines the session gives. No model names in commits or code.

## Private things

- The repo and its Action logs are public. Never put my email, the Supabase service key, `.p8` keys or passwords in the repo or in chat. Keys live in GitHub secrets.
- Tables and functions starting `sc_` or `_sc_` belong to another app that shares the database. Leave them alone.
- Privacy, legal and App Store wording (`privacy.html`, `terms.html`, `STORE.md`, `store/listing.md`) stays plain and exact. Ask me before changing what it says.

## Build and test

There's no Xcode in a cloud session, so CI is the compiler. The "Native app" workflow runs on a
push that touches `ios/Native`: unit tests, a simulator build, a screenshot of every demo screen
and one drag test. Prove each app change there and send me the screenshots.

```
swift test --package-path ios/Native/RoomsKit      # logic tests, needs Swift
cd ios/Native && xcodegen generate                 # makes Rooms.xcodeproj, needs a Mac
```

After a backend change, run "Audit the backend" from the Actions tab. It only reads.

## Open when you need it

| File | For |
|---|---|
| `NATIVE.md` | How the app looks and behaves, what's been decided, how demo mode and screenshots work |
| `BACKEND.md` | The database and worker: what keeps them safe, code names against on-screen names, how to change them |
| `STORE.md` | App privacy answers, App Store guidelines, data source terms, keys |
| `store/listing.md` | The App Store listing. `tools/asc-listing.mjs` reads it, so keep its headings |
| `VOICE.md` | How the words sound |
