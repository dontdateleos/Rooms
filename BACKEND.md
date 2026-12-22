# Print Run's backend

Three parts, all deployed from this repo by `.github/workflows/backend.yml` when they change.

| Part | File | What it is |
|---|---|---|
| Database | `schema.sql` | Supabase (Postgres). One script, safe to run again and again; the last definition in the file is the one in force. |
| Worker | `worker.js`, `wrangler.toml` | A Cloudflare worker: lookups (TMDB, IGDB, Open Library, Wikidata), the pages links preview as, and notifications. |
| Checks | `tools/db-audit.sql`, `.github/workflows/db-audit.yml` | A read-only look at the live database. Run "Audit the backend" from the Actions tab. |

## What keeps it safe

- **The apps hold one public key.** Everything it can reach is decided in `schema.sql`: every
  table has row level security, and anything more than reading or writing your own rows goes
  through a function that checks who is asking.
- **Not signed in** means two inserts (a crash report, a newsletter address, both with a
  ceiling) and a short list of functions: a room's name from its code, a shared run, a public
  profile, the two Your AI calls and the word filter. The list is at the end of `schema.sql`
  and is set last, so it holds whatever is added above it. New tables and functions start
  closed to them.
- **Signed in** means your own rows, your rooms' rows, and what people have made public.
  Text has an upper size, and the writes that reach other people have an upper rate.
- **The worker holds the secrets** (TMDB, IGDB, the push keys and Supabase's service key),
  set as Cloudflare secrets from GitHub secrets. It answers only the app's origins, asks each
  source only the questions the app asks, limits how often one address may ask, and sends a
  notification only as whoever Supabase says the token belongs to.
- **Nothing secret is in the repo.** The repo is public. Keys live in GitHub → Settings →
  Secrets, and each workflow's token can only read the repo unless it has to commit.

## Names

The app was called Rooms, and the code, database and bundle id still are. The App Store
version in people's hands calls these names, so they stay; this is what each one is on screen.

| In the code and database | In the app |
|---|---|
| `Rooms`, `com.touringgroup.rooms`, worker `rooms` | Print Run |
| `rooms`, `room_members` | Rooms (the one name that didn't change) |
| `works` | Titles: a film, show, book or game |
| `entries` | Logs. `private` is "Just me"; `part` is a season or episode |
| `theme_lists`, `theme_list_items`, "stack", `peek_stack`, `/s/<id>` | Runs |
| `lists`, `list_items` | Up next |
| `nows` | On the go |
| `handovers` | "Tell someone" |
| `seen` | Episodes ticked off |
| `top_lists` | Ranked lists from the web app |
| `ai_keys`, `ai_picks` | Your AI |
| `push_subs` | A phone or browser that said yes to notifications |
| `clue_reminders`, `daily_scores`, `/c/<kind>` | Five Clues (web app only) |
| `clubs`, `club_members`, `club_votes` | Retired. Became runs; read-only |
| `room_invites`, `room_pins`, `room_activity` | Never used by either app |

Workflows: **Native app** builds and tests the Swift app; **Send the Swift app to TestFlight**
uploads it. **Old iPhone app** and **Send to TestFlight** are the web page in a wrapper, from
before the Swift app.

## The other app in this database

Tables and functions starting `sc_` belong to another app and are made somewhere else. It has
no sign-in, so it calls its functions with the public key. Nothing in `schema.sql` changes
them, and the rules at the end of the file skip them by name. If that app moves to its own
project, they can go.

## Changing it

1. Add to the end of `schema.sql` under a new `-- ---------- vNN` heading, written so it can
   run twice.
2. A new function: `security definer set search_path = public`, check `auth.uid()`, then
   `revoke all ... from public, anon` and grant to `authenticated` (or `service_role` only).
3. A new table: `enable row level security` and its policies in the same block.
4. Push. The deploy runs the whole file in one transaction, so a mistake changes nothing.
5. Run "Audit the backend" and read sections 1, 3, 5 and 12.
