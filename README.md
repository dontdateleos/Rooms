# Print Run

An iPhone app for logging the films, shows, books and games you finish, with the few
people whose taste you trust. On the App Store as "Print Run: Movie & TV Tracker".

| Where | What |
|---|---|
| `ios/Native` | The app: SwiftUI, with the logic in the `RoomsKit` package and its tests |
| `schema.sql` | The whole database (Supabase), safe to run again |
| `worker.js` | The Cloudflare worker: lookups, notifications, and the pages links land on |
| `index.html`, `privacy.html`, `terms.html` | The small site: a front page and the legal pages |
| `releases.json` | The "Out soon" list the app reads, written by a workflow from `stacks/releases.json` |
| `store/` | The App Store listing and screenshots |

`CLAUDE.md` has how to build, test and ship it, and which file covers what.
