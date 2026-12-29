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
  and is set last, so every deploy closes whatever was added above it. Something made in the
  database any other way starts open to them, because the other app needs it that way.
- **Signed in** means your own rows, your rooms' rows, and what people have made public.
  Text has an upper size, and the writes that reach other people have an upper rate. The
  database says when something was added, not the phone.
- **Titles are shared.** Anyone signed in can add one, so each hour the worker looks up the next
  few at their source and saves what they're really called (`works_to_check`, `work_checked`).
  From then on only the worker changes its title, or any year, cover or maker the source gave.
- **A report keeps a copy** of what it's about, so it outlives the post.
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
| `lists`, `list_items` | Up next. Private to its owner; `room_wants` tells a room's sharers (`room_members.share_next`) which titles two or more of them have |
| `nows` | On the go |
| `handovers` | "Tell someone" |
| `seen` | Episodes ticked off |
| `top_lists` | Your order in Ranked, one list per kind (`rank:film`) |
| `ai_keys`, `ai_picks` | Your AI |
| `push_subs` | A phone or browser that said yes to notifications |
| `daily_scores`, `/c/<kind>` | Five Clues, a game in the old web app. Old scores are kept, and old links say it has finished |

## The other app in this database

Tables and functions starting `sc_` belong to another app and are made somewhere else. It has
no sign-in, so it calls its functions with the public key. Nothing in `schema.sql` changes
them, and the rules at the end of the file skip them by name. The app is Dot Points; "Dot Points
database" in the Actions tab added its delete function and its daily 90-day clean-up, by hand. If that app moves to its own
project, they can go.

## Changing it

1. Add to the end of `schema.sql` under a new `-- ---------- vNN` heading, written so it can
   run twice.
2. A new function: `security definer set search_path = public`, check `auth.uid()`, then
   `revoke all ... from public, anon` and grant to `authenticated` (or `service_role` only).
3. A new table: `enable row level security` and its policies in the same block. If it holds something
   people type or tap, add it to `export_me()` (Settings → Download everything) too.
4. Push. The deploy runs the whole file in one transaction, so a mistake changes nothing.
5. Run "Audit the backend" and read sections 1, 3, 5 and 12.
