# Print Run

An iPhone app for logging the films, shows, books and games you finish, with the few
people whose taste you trust. On the App Store as "Print Run: Movie & TV Tracker".
The code, targets and bundle id still say Rooms, its first name.

| Where | What |
|---|---|
| `ios/Native` | The app: SwiftUI, with the logic in the `RoomsKit` package and its tests |
| `schema.sql` | The whole database (Supabase), safe to run again |
| `worker.js` | The Cloudflare worker: lookups, notifications, and the pages links land on |
| `index.html`, `privacy.html`, `terms.html` | The small site: a front page and the legal pages |
| `releases.json` | The "Out soon" list the app reads, written by a workflow from `stacks/releases.json` |
| `store/` | The App Store listing and screenshots |

Read `NATIVE.md` for how the app is put together and `BACKEND.md` for the database, the
worker and how they are kept safe.

Every push to `main` that touches the app is built and tested by the "Native app"
workflow. A push that touches `schema.sql` or `worker.js` goes live through "Deploy the
backend". "Audit the backend" asks the live worker and database what they should refuse.
