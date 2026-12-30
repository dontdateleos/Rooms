-- Rooms — full schema
-- film · tv · book · game, in one log.
-- Run this once, top to bottom, on a fresh Supabase project.
-- Sections are numbered by the version that introduced them; later ALTERs
-- assume the earlier tables exist, so don't reorder.
-- if you already ran the film-only schema, see the migration block at the bottom.

create extension if not exists pgcrypto;

-- ---------- who ----------
create table if not exists profiles (
  id uuid primary key references auth.users on delete cascade,
  handle text unique not null check (handle ~ '^[a-z0-9_]{2,24}$'),
  bio text,
  created_at timestamptz default now()
);

-- ---------- the things ----------
-- id is namespaced by source: film:496243, tv:1396, book:OL27448W, game:1942
create table if not exists works (
  id text primary key,
  kind text not null check (kind in ('film','tv','book','game')),
  title text not null,
  year text,
  cover text,             -- full url or a source-relative path
  creator text,           -- director · showrunner · author · studio
  length int,             -- minutes · minutes/episode · pages · hours
  meta jsonb,             -- genres, countries, episode counts
  credits jsonb,          -- role -> names, for the breakdown lines
  updated_at timestamptz default now()
);
create index if not exists works_kind_idx on works (kind);

-- ---------- your entries ----------
create table if not exists entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  work_id text not null references works on delete cascade,
  rated_on date not null default current_date,
  score int not null check (score between 1 and 10),   -- half-stars; 10 is five
  note text,
  loved text[],                                        -- craft keys + person:Name
  breakdown jsonb,                                     -- only at four stars and up
  context jsonb,                                       -- per-kind tickboxes
  created_at timestamptz default now()
);
create index if not exists entries_user_idx on entries (user_id, rated_on desc);
create index if not exists entries_work_idx on entries (work_id);
create index if not exists entries_loved_idx on entries using gin (loved);
-- "just me": counts in your own stats and year, and nobody else ever sees it
alter table entries add column if not exists private boolean not null default false;

-- ---------- rooms ----------
create table if not exists rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text unique not null,
  created_by uuid references profiles on delete set null,
  created_at timestamptz default now()
);
create table if not exists room_members (
  room_id uuid references rooms on delete cascade,
  user_id uuid references profiles on delete cascade,
  joined_at timestamptz default now(),
  primary key (room_id, user_id)
);

-- ---------- shelves ----------
create table if not exists lists (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references profiles on delete cascade,
  name text not null,
  created_at timestamptz default now()
);
create table if not exists list_items (
  list_id uuid references lists on delete cascade,
  work_id text references works on delete cascade,
  added_at timestamptz default now(),
  primary key (list_id, work_id)
);

-- ---------- the ten ----------
create table if not exists top_lists (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references profiles on delete cascade,
  name text not null default 'all time',
  unique (owner, name)
);
create table if not exists top_list_items (
  top_list_id uuid references top_lists on delete cascade,
  work_id text references works on delete cascade,
  rank int not null,
  primary key (top_list_id, work_id)
);

-- ---------- the talk ----------
create table if not exists reactions (
  entry_id uuid references entries on delete cascade,
  user_id uuid references profiles on delete cascade,
  primary key (entry_id, user_id)
);
create table if not exists replies (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid references entries on delete cascade,
  user_id uuid references profiles on delete cascade,
  body text not null check (length(body) between 1 and 600),
  created_at timestamptz default now()
);

-- ---------- who can see what ----------
create or replace function my_room_ids()
returns setof uuid language sql security definer stable set search_path = public as $$
  select room_id from room_members where user_id = auth.uid()
$$;

create or replace function shares_room(other uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select exists (select 1 from room_members where user_id = other and room_id in (select my_room_ids()))
$$;

alter table profiles enable row level security;
alter table works enable row level security;
alter table entries enable row level security;
alter table rooms enable row level security;
alter table room_members enable row level security;
alter table lists enable row level security;
alter table list_items enable row level security;
alter table top_lists enable row level security;
alter table top_list_items enable row level security;
alter table reactions enable row level security;
alter table replies enable row level security;

drop policy if exists profiles_write on profiles;
create policy profiles_write on profiles for insert to authenticated with check (id = auth.uid());
drop policy if exists profiles_update on profiles;
create policy profiles_update on profiles for update to authenticated using (id = auth.uid());

-- works are a shared catalogue: anyone signed in may read or add
drop policy if exists works_read on works;
create policy works_read on works for select to authenticated using (true);
drop policy if exists works_write on works;
create policy works_write on works for insert to authenticated with check (true);
drop policy if exists works_update on works;
create policy works_update on works for update to authenticated using (true);

drop policy if exists entries_mine on entries;
create policy entries_mine on entries for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists rooms_read on rooms;
create policy rooms_read on rooms for select to authenticated using (id in (select my_room_ids()));
drop policy if exists members_read on room_members;
create policy members_read on room_members for select to authenticated using (room_id in (select my_room_ids()));

drop policy if exists lists_mine on lists;
create policy lists_mine on lists for all to authenticated
  using (owner = auth.uid()) with check (owner = auth.uid());
drop policy if exists list_items_mine on list_items;
create policy list_items_mine on list_items for all to authenticated
  using (list_id in (select id from lists where owner = auth.uid()))
  with check (list_id in (select id from lists where owner = auth.uid()));

drop policy if exists top_read on top_lists;
create policy top_read on top_lists for select to authenticated
  using (owner = auth.uid() or shares_room(owner));
drop policy if exists top_mine on top_lists;
create policy top_mine on top_lists for all to authenticated
  using (owner = auth.uid()) with check (owner = auth.uid());
drop policy if exists topi_read on top_list_items;
create policy topi_read on top_list_items for select to authenticated
  using (top_list_id in (select id from top_lists where owner = auth.uid() or shares_room(owner)));
drop policy if exists topi_mine on top_list_items;
create policy topi_mine on top_list_items for all to authenticated
  using (top_list_id in (select id from top_lists where owner = auth.uid()))
  with check (top_list_id in (select id from top_lists where owner = auth.uid()));


-- ---------- the calls ----------


-- everything the room screen needs, in one call
create or replace function room_entries(p_room uuid)
returns table (
  id uuid, user_id uuid, handle text, work_id text, kind text, rated_on date,
  score int, note text, loved text[], breakdown jsonb, context jsonb,
  title text, year text, cover text, creator text
)
language sql security definer stable set search_path = public as $$
  select e.id, e.user_id, p.handle, e.work_id, w.kind, e.rated_on,
         e.score, e.note, e.loved, e.breakdown, e.context,
         w.title, w.year, w.cover, w.creator
  from entries e
  join profiles p on p.id = e.user_id
  join works w on w.id = e.work_id
  where e.user_id in (select user_id from room_members where room_id = p_room)
    and p_room in (select my_room_ids())
    and (not e.private or e.user_id = auth.uid())
  order by e.created_at desc
$$;

-- ---------- coming from the film-only schema ----------
-- run this once if you already have data in films/watches/clubs:
--
-- insert into works (id, kind, title, year, cover, creator, length, meta, credits)
--   select 'film:'||tmdb_id, 'film', title, year,
--          case when poster <> '' then 'https://image.tmdb.org/t/p/w342'||poster end,
--          crew->>'director', runtime,
--          jsonb_build_object('genres', to_jsonb(genres)), crew
--   from films on conflict (id) do nothing;
--
-- insert into entries (user_id, work_id, rated_on, score, note, loved, breakdown, context)
--   select user_id, 'film:'||tmdb_id, watched_on, score, note, loved, breakdown,
--          jsonb_build_object('first', first_watch, 'where', venue, 'with', company)
--   from watches;
--
-- rooms/clubs: the old `clubs` table becomes `rooms`, the old `strands` becomes `clubs`.

-- ---------- v6: following ----------
create table if not exists follows (
  follower uuid references profiles on delete cascade,
  followee uuid references profiles on delete cascade,
  created_at timestamptz default now(),
  primary key (follower, followee),
  check (follower <> followee)
);
alter table follows enable row level security;
drop policy if exists follows_read on follows;
create policy follows_read on follows for select to authenticated using (true);
-- profiles and public entries are readable by everyone signed in (the hall); rooms stay private
drop policy if exists profiles_read on profiles;
create policy profiles_read on profiles for select to authenticated using (true);
alter table entries add column if not exists room_only boolean not null default false;



-- ---------- v9: avatars ----------
alter table profiles add column if not exists avatar jsonb;

-- ---------- v10: a shelf you can arrange ----------
-- null means never dragged; those fall in behind the placed ones, oldest first
alter table list_items add column if not exists position int;

-- ---------- v11: a room you can leave ----------
-- membership is protected by the room's own policies, so leaving goes through a
-- function the same way joining does

/* ---------- v12: let the room see itself ----------
   Presence rides on the realtime socket and needs nothing here, but the live
   arrival of an entry does: postgres_changes only fires for tables in the
   publication. RLS still applies, so a client is only ever told about rows it
   was already allowed to read. Safe to re-run. */
do $$ begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'entries')
  then execute 'alter publication supabase_realtime add table public.entries'; end if;
end $$;

/* the payload of an update/delete carries only the primary key unless we ask for
   the whole row; inserts are complete either way, and full is what the client wants. */
alter table public.entries replica identity full;

/* ---------- v13: the founder ----------
   A column on its own would be worthless: profiles_update is `using (id = auth.uid())`
   with no column restriction, so any signed-in person could set their own flag through
   the API and wear the ring. The trigger refuses the change whenever the caller is a
   web client, which leaves the SQL editor — running as postgres — as the only way in.

   To grant it, once, from the dashboard:
     update profiles set founder = true where handle = 'your_handle';
*/
alter table profiles add column if not exists founder boolean not null default false;

-- security invoker: under definer, current_user is the owner and the check never fires
create or replace function guard_founder() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then new.founder := false;
    else new.founder := old.founder; end if;
  end if;
  return new;
end $$;

drop trigger if exists profiles_guard_founder on profiles;
create trigger profiles_guard_founder before insert or update on profiles
  for each row execute function guard_founder();

/* ---------- v14: things that haven't come out yet ----------
   The app has always sent a release date when it had one — every upcoming title
   carries one — but works had nowhere to put it, so PostgREST rejected the whole
   row and nothing dated could be added to a shelf at all. Text rather than date
   because the client compares it as a string ("2026-11-04" > today()) and an odd
   value from a source should not be able to fail an insert. Safe to re-run. */
alter table works add column if not exists release text;

/* ---------- v15: what you're in the middle of ----------
   The app has only ever known two states: on the shelf, meaning you mean to get to it,
   and logged, meaning you're done. Everything that takes longer than one sitting — a
   season, a novel, a game you'll be at for a month — has had nowhere to live, and the
   most present-tense thing about a person was invisible to the room they're in.

   Its own table rather than a second list, because a list cannot answer "where are you
   up to" and because list_items is private by RLS: `lists_mine` is `for all` on
   `owner = auth.uid()`, so nobody could ever see anybody else's. The read policy here
   matches entries exactly — yourself, or somebody you share a room with — so this is
   visible to precisely the people who can already see what you rate.

   `at` is free text on purpose. "episode 4", "page 200", "act II", "just started" —
   the shape of progress differs per medium and per person, and a number would force
   a fidelity nobody has. Safe to re-run. */
create table if not exists nows (
  user_id uuid not null references profiles on delete cascade,
  work_id text not null references works on delete cascade,
  started_on date not null default current_date,
  at text,
  updated_at timestamptz default now(),
  primary key (user_id, work_id)
);
create index if not exists nows_user_idx on nows (user_id, updated_at desc);

alter table nows enable row level security;
drop policy if exists nows_mine on nows;
create policy nows_mine on nows for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

/* the room should see somebody pick a book up without waiting for a reload */
do $$ begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'nows')
  then execute 'alter publication supabase_realtime add table public.nows'; end if;
end $$;
alter table nows replica identity full;

/* ---------- v16: handing something to somebody ----------
   Every social act in this app has been a broadcast: you log, and the room sees it.
   Nothing was ever aimed at one person, and "you have to watch this" said to one friend
   is the commonest thing anybody does about films. It is also the only thing here that
   happens on a day nobody finished anything.

   It lands in a queue rather than on their shelf. The shelf is described to its owner as
   everything they mean to get to, and somebody else does not get to decide what they
   meant. Accepting moves it across; declining removes it and is never reported back,
   because a decline anybody can see is a decline nobody makes.

   The accepted row is also the record of where a title came from — no column on entries
   and nothing to stamp at save time, because the handover already says who and when.
   Safe to re-run. */

/* A one-way follow must not buy the right to put things in front of somebody: follows is
   readable by all and writable by anybody about anybody, so on its own it is an open door.
   A shared room is an invite code you handed out; a mutual follow is two decisions. */
create or replace function can_hand_to(target uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select target <> auth.uid() and (
    shares_room(target)
    or (exists (select 1 from follows where follower = auth.uid() and followee = target)
        and exists (select 1 from follows where follower = target and followee = auth.uid())))
$$;

create table if not exists handovers (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null references profiles on delete cascade,
  recipient uuid not null references profiles on delete cascade,
  work_id text not null references works on delete cascade,
  note text,
  created_at timestamptz default now(),
  acted_at timestamptz,
  accepted boolean,
  unique (sender, recipient, work_id),
  check (sender <> recipient)
);
create index if not exists handovers_in_idx on handovers (recipient, created_at desc);
create index if not exists handovers_out_idx on handovers (sender, created_at desc);

alter table handovers enable row level security;
drop policy if exists handovers_send on handovers;
create policy handovers_send on handovers for insert to authenticated
  with check (sender = auth.uid() and can_hand_to(recipient));
drop policy if exists handovers_answer on handovers;
create policy handovers_answer on handovers for update to authenticated
  using (recipient = auth.uid()) with check (recipient = auth.uid());
drop policy if exists handovers_unsend on handovers;
create policy handovers_unsend on handovers for delete to authenticated
  using (sender = auth.uid() and acted_at is null);

/* RLS grants a row, not a column, so the update policy above would also let a recipient
   rewrite the note they were sent or move it to somebody else. Answering is all they may
   actually do. */
create or replace function handovers_answer_only() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() = old.recipient and auth.uid() <> old.sender then
    new.sender := old.sender; new.recipient := old.recipient;
    new.work_id := old.work_id; new.note := old.note; new.created_at := old.created_at;
  end if;
  return new;
end $$;
drop trigger if exists handovers_guard on handovers;
create trigger handovers_guard before update on handovers
  for each row execute function handovers_answer_only();

do $$ begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'handovers')
  then execute 'alter publication supabase_realtime add table public.handovers'; end if;
end $$;
alter table handovers replica identity full;


/* ============================================================================
   v17 — a bell, and the quiet thing it turned up
   ============================================================================
   Two problems, one of which was already live.

   1. Agreement had no clock. reactions is (entry_id, user_id) and nothing more,
      so "who agreed with me since I last looked" was a question the table could
      not answer. A column with a default is enough; existing rows are stamped
      at the moment this runs, and the app only ever asks about rows newer than
      the first time you opened the bell, so nobody gets a week of backlog.

   2. entries_read was widened in v13 so anything not marked room_only is
      readable by anyone signed in. The things hanging off an entry were never
      widened with it. That was invisible until the Same button started drawing
      outside rooms, and then it was bad in a specific way: you could write a
      reaction to a stranger's review — reactions_mine only checks that the row
      is yours — but you could not read it back. The count said nothing, your
      own agreement looked untaken, and tapping again collided with the row you
      had already written.

      So the rule lives with the entry now, and these two follow it rather than
      keeping their own out-of-date copy of it.
   ============================================================================ */

alter table reactions add column if not exists created_at timestamptz default now();



/* the bell asks one question on every load — "reactions on my entries, newest
   first" — and without this it is a scan of every reaction in the table */
create index if not exists reactions_entry_time on reactions (entry_id, created_at desc);


/* ============================================================================
   v18 — room_only finally means something, so the rows hanging off an entry
         have to respect it
   ============================================================================
   The column has existed since v13 and nothing ever set it, so every entry
   anybody has written has been public. The app can now keep one inside a room,
   which makes a gap in reactions_mine worth closing: it only ever checked that
   the row was yours, never that the entry was one you are allowed to see. You
   cannot read a room-only entry you are not in, so you cannot find its id — but
   "they cannot find it" is not the same as "they cannot write to it", and the
   second is the one worth being true.
   ============================================================================ */



/* ============================================================================
   v19 — closing your own account
   ============================================================================
   Apple requires that an account made in an app can be deleted from inside that
   app, and it is the right thing regardless of who is asking. Everything hangs
   off profiles, which hangs off the auth user, so one delete takes the lot —
   entries, reactions, follows, top lists, club votes, what you were in the
   middle of, and anything anybody handed you.

   Two things it has to do by hand. Rooms survive their maker (created_by is set
   null, not cascaded) so a room you started outlives you if anybody else is
   still in it — but a room with nobody left in it is closed behind you, the same
   rule leave_room already follows. And the rooms have to be gathered BEFORE the
   memberships go, because afterwards there is nothing left to say which they
   were.

   Deleting from auth.users needs more than the caller has, which is what
   security definer is for. It is scoped to auth.uid() and nothing else, so it
   cannot be pointed at anybody else's account.
   ============================================================================ */

create or replace function delete_me() returns void
language plpgsql security definer set search_path = public, auth as $$
declare
  me uuid := auth.uid();
  was uuid[];
begin
  if me is null then raise exception 'not signed in'; end if;

  select coalesce(array_agg(room_id), '{}') into was from room_members where user_id = me;
  delete from room_members where user_id = me;
  delete from rooms r where r.id = any(was)
    and not exists (select 1 from room_members m where m.room_id = r.id);

  delete from auth.users where id = me;
end $$;

revoke all on function delete_me() from public, anon;
grant execute on function delete_me() to authenticated;

-- ---------- v20: a show is a thing with things inside it ----------
-- A season and an episode are works under a work, on the same namespacing the ids
-- already use: tv:1396 -> tv:1396:s4 -> tv:1396:s4e7. That means entries needs no new
-- column to point at one: the foreign key already lands on works.id.
alter table works add column if not exists parent_id text references works(id) on delete cascade;
create index if not exists works_parent_idx on works (parent_id) where parent_id is not null;

-- Parts log, but they never broadcast. One binge is sixty rows, and a feed that carried
-- them would be somebody's week of Severance and nothing else. Every feed filters on
-- this, so it has to be cheap and it has to be indexable — which rules out joining works
-- on every feed query. Hence a column on entries.
--
-- It is set by a trigger rather than by the client, because a flag the app is trusted to
-- pass is a flag that will one day be passed wrong, and the wrong way round is a flood
-- nobody can put back.
alter table entries add column if not exists part boolean not null default false;

create or replace function entries_mark_part() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.part := coalesce((select w.parent_id is not null from works w where w.id = new.work_id), false);
  return new;
end $$;

drop trigger if exists entries_part_trg on entries;
create trigger entries_part_trg before insert or update of work_id on entries
  for each row execute function entries_mark_part();

-- anything logged before v20 is a whole thing, which the default already says
create index if not exists entries_whole_idx on entries (created_at desc) where not part;

-- ---------- v20: seen ----------
-- A tick is not an opinion. "I have watched up to here" is the thing a weekly show
-- actually needs, and it is not a score — forcing it through entries would mean
-- inventing a rating for an episode nobody wanted to rate.
create table if not exists seen (
  user_id uuid not null references profiles on delete cascade,
  work_id text not null references works on delete cascade,
  seen_on date not null default current_date,
  primary key (user_id, work_id)
);
create index if not exists seen_user_idx on seen (user_id, seen_on desc);

alter table seen enable row level security;
drop policy if exists seen_mine on seen;
-- where you are up to is yours. The show you logged is the part other people see.
create policy seen_mine on seen for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- v21: blocking and reporting ----------
-- Apple's guideline 1.2 asks for four things from an app that carries what people write:
-- a way to filter what goes up, a way to report it, a way to block a person, and a way
-- to reach whoever runs it. Three of them are here; the fourth is on the privacy page.
--
-- Blocking belongs in the row policies and not in the drawing. A block enforced by the
-- app is a block that still delivers every row to the blocked-from person's device and
-- merely declines to paint it — which is not blocking, it is a curtain. Everything below
-- is written so the rows never leave the database.
create table if not exists blocks (
  blocker uuid not null references profiles on delete cascade,
  blocked uuid not null references profiles on delete cascade,
  created_at timestamptz default now(),
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
create index if not exists blocks_blocked_idx on blocks (blocked);

alter table blocks enable row level security;
drop policy if exists blocks_mine on blocks;
-- you can see and change who you have blocked. You cannot see who has blocked you:
-- a list of that is a list of people to go and find.
create policy blocks_mine on blocks for all to authenticated
  using (blocker = auth.uid()) with check (blocker = auth.uid());

-- Symmetrical on purpose. If blocking only worked one way, the person blocked would
-- keep seeing everything and only wonder why the replies stopped — and the person who
-- blocked them would still be reading them, which is not what they asked for.
create or replace function apart_from(other uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select exists (select 1 from blocks b
    where (b.blocker = auth.uid() and b.blocked = other)
       or (b.blocker = other      and b.blocked = auth.uid()))
$$;
revoke all on function apart_from(uuid) from public, anon;
grant execute on function apart_from(uuid) to authenticated;

-- every door a person's writing comes through
drop policy if exists entries_read on entries;
create policy entries_read on entries for select to authenticated
  using ((user_id = auth.uid() or (not private and ((not room_only) or shares_room(user_id))))
    and not apart_from(user_id));

drop policy if exists reactions_read on reactions;
create policy reactions_read on reactions for select to authenticated
  using (not apart_from(reactions.user_id) and exists (
    select 1 from entries e where e.id = reactions.entry_id
      and (e.user_id = auth.uid() or (not e.private and ((not e.room_only) or shares_room(e.user_id))))
      and not apart_from(e.user_id)));

drop policy if exists replies_read on replies;
create policy replies_read on replies for select to authenticated
  using (not apart_from(replies.user_id) and exists (
    select 1 from entries e where e.id = replies.entry_id
      and (e.user_id = auth.uid() or (not e.private and ((not e.room_only) or shares_room(e.user_id))))
      and not apart_from(e.user_id)));

drop policy if exists nows_read on nows;
create policy nows_read on nows for select to authenticated
  using ((user_id = auth.uid() or shares_room(user_id)) and not apart_from(user_id));

drop policy if exists handovers_read on handovers;
create policy handovers_read on handovers for select to authenticated
  using ((sender = auth.uid() or recipient = auth.uid())
    and not apart_from(case when sender = auth.uid() then recipient else sender end));

-- and the one that stops it happening again rather than hiding it afterwards
create or replace function can_hand_to(target uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select target <> auth.uid() and not apart_from(target) and (
    shares_room(target)
    or (exists (select 1 from follows where follower = auth.uid() and followee = target)
        and exists (select 1 from follows where follower = target and followee = auth.uid())))
$$;

-- a block is also an undoing: whatever following there was between you stops
create or replace function block_them(target uuid) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if me is null or target is null or target = me then raise exception 'no'; end if;
  insert into blocks (blocker, blocked) values (me, target) on conflict do nothing;
  delete from follows where (follower = me and followee = target)
                         or (follower = target and followee = me);
  delete from handovers where (sender = me and recipient = target)
                           or (sender = target and recipient = me);
end $$;
revoke all on function block_them(uuid) from public, anon;
grant execute on function block_them(uuid) to authenticated;

-- ---------- v21: reports ----------
-- Insert-only from the app. Nobody reads these through the API — not even the person
-- who sent one, because a readable report is a report somebody can check the status of
-- and then go and argue about. They are read in the SQL editor, by a person, and acted
-- on within a day, which is what the store asks for and what the privacy page says.
create table if not exists reports (
  id uuid primary key default gen_random_uuid(),
  -- nullable on purpose: a report outlives the person who sent it. "not null" here
  -- with "on delete set null" would have made closing your own account fail outright.
  reporter uuid references profiles on delete set null,
  about_user uuid references profiles on delete cascade,
  about_entry uuid references entries on delete cascade,
  reason text not null check (reason in ('abuse','hate','sexual','violence','spam','spoiler','other')),
  note text check (note is null or length(note) <= 400),
  created_at timestamptz default now(),
  check (about_user is not null or about_entry is not null)
);
create index if not exists reports_new_idx on reports (created_at desc);

alter table reports enable row level security;
drop policy if exists reports_send on reports;
create policy reports_send on reports for insert to authenticated
  with check (reporter = auth.uid());

-- ---------- v22: the things you will want to change in a hurry ----------
-- Once this is in an App Store, a one-word change costs a build, an upload and a day or
-- two of review — and a slur list you can only update through App Review is a slur list
-- that is out of date the first time somebody finds a word it does not know. The same
-- goes for the reasons on a report form and for the address on the privacy page.
--
-- So they live in a row instead. The app reads this at startup and falls back to what is
-- baked into the file when it cannot — offline, first paint, or a project where nobody
-- has run this migration. The bundled copy is the floor, never the ceiling.
create table if not exists settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz default now()
);

alter table settings enable row level security;
drop policy if exists settings_read on settings;
-- readable by anyone signed in, writable by nobody through the API. These are edited in
-- the SQL editor, running as postgres, for the same reason the founder flag is.
create policy settings_read on settings for select to authenticated using (true);

-- seeded empty. Add a word without shipping anything:
--   insert into settings (key, value) values ('nope', '["some","patterns"]'::jsonb)
--   on conflict (key) do update set value = excluded.value, updated_at = now();
-- The patterns are case-insensitive regular expressions, matched against the text with
-- spaces, dots, stars and hyphens stripped out. They are ADDED to the bundled list,
-- never replace it, so a bad row here cannot switch the filter off.

-- ---------- v23: one handle each ----------
-- A handle is the only name anybody has here, and it was free to change and free to
-- drop. Change yours and the old one went back in the pool — so anybody could take the
-- name your friends know you by and be mistaken for you in a room. That is the whole
-- attack and it costs nothing to run.
--
-- So a handle stays with whoever had it. Changing yours takes the new one and keeps the
-- old, and nobody else can ever have either.
create table if not exists handles (
  handle text primary key check (handle ~ '^[a-z0-9_]{2,24}$'),
  owner uuid references profiles on delete set null,
  taken_at timestamptz default now()
);
create index if not exists handles_owner_idx on handles (owner);

alter table handles enable row level security;
drop policy if exists handles_read on handles;
-- readable so the app can say "that one is taken" before you press anything. It says
-- nothing about who has it: the owner column is not in what the app asks for, and
-- knowing a name is spoken for is not knowing whose it is.
create policy handles_read on handles for select to authenticated using (true);

-- Names nobody gets. Not a moral list — these are the ones that let somebody pass for
-- the app itself, which is the only impersonation that works on everybody at once.
insert into handles (handle, owner) values
  ('rooms', null), ('admin', null), ('support', null), ('help', null), ('team', null),
  ('staff', null), ('official', null), ('moderator', null), ('mod', null), ('system', null),
  ('root', null), ('security', null), ('billing', null), ('me', null), ('you', null),
  ('anonymous', null), ('deleted', null), ('null', null), ('undefined', null)
on conflict (handle) do nothing;

-- every handle already in use belongs to whoever is using it
insert into handles (handle, owner)
  select handle, id from profiles on conflict (handle) do nothing;

-- Taking one, in a single statement, so two people pressing save at the same moment
-- cannot both be told yes. Raises rather than returning false, because the caller has
-- nothing useful to do with a quiet no.

-- ---------- v23: looking at a room before you are in it ----------
-- An invite link asked for an account before it would show anything, which is a strange
-- thing to ask of somebody who has been sent a link by a friend: sign up, then find out
-- whether it was worth it.
--
-- What comes back is who is in there and how much they have logged. Not a word anybody
-- wrote. The code is the only thing guarding a room, and it is fair to let it prove the
-- room is real — it is not fair to let it publish everybody's writing to anyone who is
-- handed six characters.
-- dropped first: v33 below gives it another column, and a database that already has v33
-- refuses "create or replace" with a different return type, which stopped every re-run here
drop function if exists peek_room(text);

-- ---------- v24: the charts ----------
-- Everybody could see what their room liked and nobody could see what the app liked.
-- The hall worked its rankings out from the last three hundred entries it happened to
-- have fetched, which is fine on the first day and a lie by the second: "the best films
-- this year" computed from three hundred rows is the best of whatever was logged most
-- recently, wearing the word year.
--
-- So the ranking happens where the rows are. One score per person per thing — the most
-- recent word they said, not every rewatch — averaged, then pulled towards the overall
-- mean by a constant, which is what stops a single ten from topping a chart. Rooms-only
-- entries stay out of it, parts stay out of it, and anybody you have blocked stops
-- counting towards what you see.
--
-- It returns no user, no note and no date. A chart is a number and a title.
create or replace function best_of(p_since date default null, p_kind text default null,
                                   p_limit int default 8)
returns table (work_id text, n int, avg numeric, weighted numeric, spread numeric)
language sql security definer stable set search_path = public as $$
  with latest as (
    select distinct on (e.user_id, e.work_id) e.user_id, e.work_id, e.score
      from entries e
     where not e.part and not e.room_only and not e.private
       and (p_since is null or e.rated_on >= p_since)
       and not apart_from(e.user_id)
     order by e.user_id, e.work_id, e.rated_on desc, e.created_at desc
  ), per as (
    select l.work_id, count(*)::int as n, avg(l.score)::numeric as a,
           coalesce(stddev_pop(l.score), 0)::numeric as s
      from latest l join works w on w.id = l.work_id
     where (p_kind is null or w.kind = p_kind) and w.parent_id is null
     group by l.work_id
  ), m as (select avg(a) as mean from per)
  -- Smoothing alone cannot stop a lone ten topping a chart: pulled towards the mean it
  -- is still above everything the mean pulled down, whatever constant you pick. So there
  -- is a floor of two people, and anything under it charts below everything over it
  -- rather than not at all -- on the first week there is nothing else to show.
  select p.work_id, p.n, round(p.a, 2),
         round((p.n * p.a + 1.5 * m.mean) / (p.n + 1.5), 3), round(p.s, 2)
    from per p, m
   order by (p.n >= 2) desc, 4 desc, p.n desc, p.work_id
   limit greatest(1, least(coalesce(p_limit, 8), 50))
$$;
revoke all on function best_of(date, text, int) from public, anon;
grant execute on function best_of(date, text, int) to authenticated;

-- rated_on is what every window is measured against, and nothing was indexed on it
create index if not exists entries_rated_idx on entries (rated_on desc) where not part;

-- ---------- v25: names, and the rest of the swearing ----------
-- The filter lived only in the app, which is one file served off a CDN with its source
-- in a public repository. That is a sign on a door, not a lock: anybody who wants a
-- handle the filter refuses can have one with a single line in a console. A name is the
-- one piece of text everybody else has to read on every screen it appears on, so this
-- is the half that has to hold.
--
-- Three lists, and the middle one is the point. Slurs go from everything. Swearing goes
-- from everything too -- with one exception, because "this is fucking magnificent" is a
-- compliment and refusing it teaches people the app is stupid, which is the fastest way
-- to stop them writing at all. So that one word stays in a review and goes from a name.
--
-- Every pattern is anchored. Scunthorpe, Hitchcock, assassin, classic, shiitake, Moby
-- Dick and Pissarro are ordinary things to write about films, and a filter that trips on
-- them is worse than no filter. The app carries the same three lists and the same
-- anchoring; if you change one, change the other.
create or replace function flat_text(t text) returns text
language sql immutable strict as $$
  select regexp_replace(translate(lower(t), '@4310$57!|', 'aaeiosstii'), '[^a-z]+', ' ', 'g')
$$;
-- the dressing-up stripped out entirely: for a slur written l i k e  t h i s
create or replace function bare_text(t text) returns text
language sql immutable strict as $$
  select regexp_replace(lower(t), '[^a-z0-9]+', '', 'g')
$$;

create or replace function bad_word(t text) returns boolean
language sql immutable as $$
  select case when t is null or t = '' then false else
    bare_text(t) ~* '(n[i1!]+gg?[e3]+r|n[i1!]+gg?a|f[a@4]+gg?[o0]+t|k[i1!]+k[e3]|sp[i1!]+ck|ch[i1!]+nk|tr[a@4]+nn[yie]+|r[e3]+t[a@4]+rd|c[o0][o0]+ns?\y|w[e3]+tb[a@4]+ck|g[o0][o0]+k\y|b[e3]+[a@4]+n[e3]+r\y)'
    or regexp_replace(flat_text(t) || ' ' || bare_text(t),
         'scunthorpe|penistone|lightwater|shiitake|pissarro|assassin|mishit|prickly', '', 'g')
       ~* '(cunt|shit|bitch|bastard|wank|twat|bollock|arsehole|asshole|whore|slut|douche|prick|dickhead|cocksucker|scumbag)'
    or (flat_text(t) || ' ' || bare_text(t)) ~* '\y(c+u+n+t+(s|y|ish)?|(bull|horse|dog|bat|ape|dip)?s+h+i+t+(e|s|y|ty|ter|ting|ed|head|hole|bag|faced)?|b+i+t+c+h+(es|y|in|ing|ed)?|b+a+s+t+a+r+d+s?|w+a+n+k+(er|ers|ing|ed|s)?|t+w+a+t+s?|b+o+l+l+o+c+k+(s|ed|ing)?|p+i+s+s+(ed|ing|er|es|take)?|(ars|ass)e?(hole|holes|wipe|hat|clown)|arses?|wh+o+r+e+(s|house)?|sluts?|douche(bag)?s?|pricks?|dick(head|heads|face|wad|weed)|cock(head|sucker|suckers|face)|jerk *off|sc+u+m+bag+s?)\y'
  end
$$;
-- A name is held to the stricter rule, because it is read by people who did not ask to.
-- And a handle is one word with no spaces in it, so the anchors have nothing to hold on
-- to: fuckinglegend and shitposter walk straight past a list anchored at both ends, and
-- they are exactly what somebody picking a handle will try. So there is a second pass
-- with no anchors, over a much shorter list -- the cores with no innocent host word. No
-- ass (assassin, classic), no cock (Hitchcock, peacock), no dick (Moby Dick), no piss
-- (Pissarro), no fuk (Fukunaga), and no elongation, because s+h+i+t+ matches shiitake
-- and plain 'shit' does not. The towns are the oldest joke in this business and somebody
-- really is from one of them.
create or replace function bad_name(t text) returns boolean
language sql immutable as $$
  select case when t is null or t = '' then false else
    bad_word(t)
    or (flat_text(t) || ' ' || bare_text(t)) ~* '\y((mother|cluster)?f+u+c+k+(s|er|ers|ing|in|ed|up|ups|off|wit|wits|face|head|tard|tards)?|f+u+k+(s|ing|er)?|fck|stfu)\y'
    or regexp_replace(flat_text(t) || ' ' || bare_text(t),
         'scunthorpe|penistone|lightwater|shiitake|pissarro|assassin|mishit|prickly', '', 'g')
       ~* 'fuck'
  end
$$;
grant execute on function flat_text(text), bare_text(text), bad_word(text), bad_name(text) to authenticated, anon;

-- Taking a handle goes through a function, so the check goes in the function. Raising
-- rather than quietly refusing: the caller has nothing useful to do with a silent no.
create or replace function claim_handle(want text) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); holder uuid; had text;
begin
  if me is null then raise exception 'not signed in'; end if;
  want := lower(trim(want));
  if want !~ '^[a-z0-9_]{2,24}$' then raise exception 'two to twenty-four, lowercase, no spaces'; end if;
  if bad_name(want) then raise exception 'that name does not go up here'; end if;
  select owner into holder from handles where handle = want;
  if found and holder is distinct from me then raise exception 'that handle is taken'; end if;
  if not found then insert into handles (handle, owner) values (want, me); end if;
  select handle into had from profiles where id = me;
  update profiles set handle = want where id = me;
  if had is not null and had <> want then
    insert into handles (handle, owner) values (had, me) on conflict (handle) do update set owner = me;
  end if;
end $$;
revoke all on function claim_handle(text) from public, anon;
grant execute on function claim_handle(text) to authenticated;

-- and the rest of it, where the row is written directly. `not valid` on purpose: these
-- check what is written from now on and leave whatever is already there alone -- a name
-- somebody has been using for a month is a job for reporting, not for a failed migration.
alter table profiles drop constraint if exists profiles_handle_clean;
alter table profiles add constraint profiles_handle_clean check (not bad_name(handle)) not valid;
alter table profiles drop constraint if exists profiles_bio_clean;
alter table profiles add constraint profiles_bio_clean check (not bad_name(bio)) not valid;
alter table rooms drop constraint if exists rooms_name_clean;
alter table rooms add constraint rooms_name_clean check (not bad_name(name)) not valid;
alter table lists drop constraint if exists lists_name_clean;
alter table lists add constraint lists_name_clean check (not bad_name(name)) not valid;
alter table top_lists drop constraint if exists top_lists_name_clean;
alter table top_lists add constraint top_lists_name_clean check (not bad_name(name)) not valid;
-- what somebody wrote about a film is held to the looser rule, and still to that one
alter table entries drop constraint if exists entries_note_clean;
alter table entries add constraint entries_note_clean check (not bad_word(note)) not valid;
alter table replies drop constraint if exists replies_note_clean;
alter table replies add constraint replies_note_clean check (not bad_word(body)) not valid;
-- a line you send with something you handed somebody is writing, not a name
alter table handovers drop constraint if exists handovers_note_clean;
alter table handovers add constraint handovers_note_clean check (not bad_word(note)) not valid;


-- v26: three memberships in total, including rooms you create.
-- Apply this section to existing hosted databases before deploying the frontend.
-- Lock the member's profile so simultaneous create/join requests cannot exceed three.
create or replace function enforce_room_membership_limit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform 1 from profiles where id = new.user_id for update;
  if exists (select 1 from room_members where room_id = new.room_id and user_id = new.user_id) then
    return new; -- joining an existing room remains idempotent
  end if;
  if (select count(*) from room_members where user_id = new.user_id) >= 3 then
    raise exception 'You can be in up to three rooms. Leave a room first.';
  end if;
  return new;
end $$;
drop trigger if exists room_members_limit on room_members;
create trigger room_members_limit before insert or update of user_id on room_members
  for each row execute function enforce_room_membership_limit();

-- ---------- v27: finding somebody when you nearly know their handle ----------
-- Finding a person was a substring match against the whole profiles table, fetched onto
-- the device on every keystroke — which is both wrong (get it right or get nothing,
-- for a handle somebody half-remembers and is typing with a thumb) and unsafe (past a
-- few hundred users it silently returns an arbitrary slice, so most people become
-- unfindable with no sign anything is wrong). This does the ranking where the rows are.
--
-- Exact, then starts-with, then contains, then near enough — the order you'd say them
-- out loud — and near enough is trigram similarity, which is what catches the letter
-- you dropped or swapped.
create extension if not exists pg_trgm;
create index if not exists profiles_handle_trgm on profiles using gin (handle gin_trgm_ops);

create or replace function find_people(p_q text, p_limit int default 20)
returns table (id uuid, handle text, bio text, avatar jsonb, score real)
language sql security definer stable set search_path = public as $$
  with q as (select lower(trim(both from regexp_replace(coalesce(p_q, ''), '^@', ''))) as t)
  select p.id, p.handle, p.bio, p.avatar,
         (case when p.handle = q.t then 3.0
               when p.handle like q.t || '%' then 2.0
               when p.handle like '%' || q.t || '%' then 1.0
               else 0.0 end + similarity(p.handle, q.t))::real as score
    from profiles p, q
   where length(q.t) >= 2
     and not apart_from(p.id)
     and p.id <> auth.uid()
     and (p.handle like '%' || q.t || '%' or similarity(p.handle, q.t) > 0.25)
   order by score desc, length(p.handle), p.handle
   limit greatest(1, least(coalesce(p_limit, 20), 50))
$$;
revoke all on function find_people(text, int) from public, anon;
grant execute on function find_people(text, int) to authenticated;

-- ---------- v28: per-room notification preferences ----------
-- (Three other tables landed with this one and were never used: room_invites, room_pins
-- and room_activity. They are dropped further down.)
create table if not exists room_notification_preferences (
  room_id uuid not null references rooms(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  muted boolean not null default false,
  activity boolean not null default true,
  mentions boolean not null default true,
  updated_at timestamptz not null default now(),
  primary key (room_id, user_id)
);


alter table room_notification_preferences enable row level security;

drop policy if exists room_preferences_own on room_notification_preferences;
create policy room_preferences_own on room_notification_preferences for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and room_id in (select my_room_ids()));


create or replace function room_transfer_owner(p_room uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from rooms where id = p_room and created_by = auth.uid()) then raise exception 'only the room owner can transfer ownership'; end if;
  if not exists (select 1 from room_members where room_id = p_room and user_id = p_user) then raise exception 'new owner must be a room member'; end if;
  update rooms set created_by = p_user where id = p_room;
end $$;
revoke all on function room_transfer_owner(uuid, uuid) from public, anon;
grant execute on function room_transfer_owner(uuid, uuid) to authenticated;

-- ---------- watch-together nights ----------
-- Somebody in a room picks a night and two or three things to watch; the room votes
-- (in room_votes, as game 'night:<id>', choice = the work's id) until the night; after
-- it, the app shows how the room rated whichever won. One row per planned night.
create table if not exists room_nights (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  at date not null,
  options text[] not null check (array_length(options, 1) between 2 and 3),
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists room_nights_room_idx on room_nights (room_id, at desc);
alter table room_nights enable row level security;
drop policy if exists room_nights_read on room_nights;
create policy room_nights_read on room_nights for select to authenticated
  using (room_id in (select my_room_ids()));
drop policy if exists room_nights_plan on room_nights;
create policy room_nights_plan on room_nights for insert to authenticated
  with check (created_by = auth.uid() and room_id in (select my_room_ids()));

-- ---------- a room's colour ----------
-- One of the app's pastels, worn by the room's title and its games so each room feels
-- like its own place. (The app offers four; lilac and sky stay allowed here so an older
-- choice never fails the check.) Anyone in the room can change it; the function is the only
-- way to, so the value is always one of the six.
alter table rooms add column if not exists colour text
  check (colour in ('pink','butter','mint','sky','lilac','apricot'));
create or replace function set_room_colour(p_room uuid, p_colour text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_room not in (select my_room_ids()) then raise exception 'not in this room'; end if;
  update rooms set colour = p_colour where id = p_room;
end $$;
revoke all on function set_room_colour(uuid, text) from public, anon;
grant execute on function set_room_colour(uuid, text) to authenticated;

-- ---------- the room's games: a weekly prompt, a monthly bracket ----------
-- The prompt itself isn't stored: it's picked from a fixed list by the room and the
-- week, so everyone in a room gets the same one without anyone writing it down.
-- What is stored is each person's answer (something from their archive and a line
-- pitching it), the bracket's eight (or four) seeds once the first person opens it that
-- month, and votes — one row per person per question, whatever the question is.
create table if not exists room_answers (
  room_id uuid not null references rooms(id) on delete cascade,
  week text not null,                                   -- the Monday, 2026-10-12
  user_id uuid not null references profiles(id) on delete cascade,
  work_id text not null references works(id) on delete cascade,
  pitch text check (char_length(pitch) <= 140),
  created_at timestamptz not null default now(),
  primary key (room_id, week, user_id)
);
create table if not exists room_brackets (
  room_id uuid not null references rooms(id) on delete cascade,
  month text not null,                                  -- 2026-10
  kind text not null check (kind in ('film','tv','book','game')),
  seeds text[] not null check (array_length(seeds, 1) in (4, 8)),
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (room_id, month)
);
create table if not exists room_votes (
  room_id uuid not null references rooms(id) on delete cascade,
  game text not null,                                   -- prompt:2026-10-12 · bracket:2026-10:2:0
  voter uuid not null references profiles(id) on delete cascade,
  choice text not null,                                 -- which answer (its id), or which work
  created_at timestamptz not null default now(),
  primary key (room_id, game, voter)
);
create index if not exists room_votes_room_idx on room_votes (room_id, created_at desc);

alter table room_answers enable row level security;
alter table room_brackets enable row level security;
alter table room_votes enable row level security;

-- Answers are anonymous until the reveal, and that has to hold for anyone reading the
-- network traffic, not just the screen. So nobody can select anyone else's answer rows
-- directly; the room sees them through room_prompt() below, which leaves out whose
-- each one is until the week's votes are in (or it's Sunday, or the week is over).
-- Votes point at an answer's own id rather than at its author for the same reason.
alter table room_answers add column if not exists id uuid not null default gen_random_uuid();
create unique index if not exists room_answers_id_idx on room_answers (id);
drop policy if exists room_answers_read on room_answers;
create policy room_answers_read on room_answers for select to authenticated
  using (user_id = auth.uid());
drop policy if exists room_answers_mine on room_answers;
create policy room_answers_mine on room_answers for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and room_id in (select my_room_ids()));

drop policy if exists room_brackets_read on room_brackets;
create policy room_brackets_read on room_brackets for select to authenticated
  using (room_id in (select my_room_ids()));
drop policy if exists room_brackets_start on room_brackets;
create policy room_brackets_start on room_brackets for insert to authenticated
  with check (created_by = auth.uid() and room_id in (select my_room_ids()));

drop policy if exists room_votes_read on room_votes;
create policy room_votes_read on room_votes for select to authenticated
  using (room_id in (select my_room_ids()));
drop policy if exists room_votes_mine on room_votes;
create policy room_votes_mine on room_votes for all to authenticated
  using (voter = auth.uid()) with check (voter = auth.uid() and room_id in (select my_room_ids()));

-- Every answer in the room since p_since, with user_id filled in only for your own and
-- for weeks that have been revealed. "Revealed" is decided here, on the server's clock
-- (UTC): a past week, a Sunday, or two or more answers with every answerer having voted.
-- `answered` lists who is in for that week — that much is never a secret, only which
-- answer is whose. It's sorted by id, so it says nothing about the order people answered.
create or replace function room_prompt(p_room uuid, p_since text)
returns table (id uuid, week text, user_id uuid, work_id text, pitch text, mine boolean,
               revealed boolean, answered uuid[])
language sql stable security definer set search_path = public as $$
  with a as (
    select ra.*, exists (select 1 from room_votes v where v.room_id = ra.room_id
                           and v.game = 'prompt:' || ra.week and v.voter = ra.user_id) as voted
    from room_answers ra
    where ra.room_id = p_room and ra.week >= p_since
      and p_room in (select my_room_ids())),
  w as (
    select a.week,
      a.week < to_char(current_date - (extract(isodow from current_date)::int - 1), 'YYYY-MM-DD')
        or extract(isodow from current_date) = 7
        or (count(*) >= 2 and bool_and(a.voted)) as open,
      array_agg(a.user_id order by a.user_id) as who
    from a group by a.week)
  select a.id, a.week,
         case when w.open or a.user_id = auth.uid() then a.user_id end,
         a.work_id, a.pitch, a.user_id = auth.uid(), w.open, w.who
  from a join w on w.week = a.week
  order by a.week, a.id;
$$;
revoke all on function room_prompt(uuid, text) from public, anon;
grant execute on function room_prompt(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- push notifications. Each phone that says yes leaves its push address here (through
-- push_save). The worker sends the notification: it checks who's sending with Supabase,
-- then asks push_targets_for() — with the service key, which only it has — for the people
-- that sender shares a room with (or who follow them), leaving out anyone blocked.
create table if not exists push_subs (
  endpoint text primary key,
  user_id uuid not null references profiles(id) on delete cascade default auth.uid(),
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);
create index if not exists push_subs_user_idx on push_subs (user_id);
alter table push_subs enable row level security;
drop policy if exists push_subs_mine on push_subs;
create policy push_subs_mine on push_subs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Only the worker can look up where to send: it signs in with the service key, which never
-- leaves Cloudflare, and passes the sender it has already checked with Supabase. That way
-- nobody can read a friend's push address, or quietly delete it, from the app.
drop function if exists push_targets(uuid, uuid);

-- a phone that has said no since, or been reset: the push service says "gone", so forget it
create or replace function push_gone(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from push_subs where endpoint = p_endpoint;
$$;
revoke all on function push_gone(text) from public, anon, authenticated;
grant execute on function push_gone(text) to service_role;

-- saving this phone's address: one phone, one person — whoever is signed in on it now. Only
-- the real push services' addresses are taken, so the worker never posts anywhere else.
-- v38: or the iPhone app's Apple push token, kept as apns:<hex>, which the worker sends to
-- Apple's own push service (the keys columns are unused for those and hold a dash).
alter table push_subs drop constraint if exists push_subs_endpoint_host;
alter table push_subs add constraint push_subs_endpoint_host check (endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9.-]+\.push\.apple\.com|[a-z0-9.-]+\.notify\.windows\.com)/'
  or endpoint ~ '^apns:[0-9a-f]{64,200}$');

-- ---------------------------------------------------------------------------
-- crash reports. When the app breaks on someone's phone it writes a line here, so it can
-- be fixed before they mention it. Write-only: nobody can read these through the app —
-- look at them in the Supabase dashboard (Table editor → client_errors).
create table if not exists client_errors (
  id bigint generated always as identity primary key,
  user_id uuid default auth.uid(),
  at timestamptz not null default now(),
  msg text not null check (length(msg) <= 500),
  stack text check (length(stack) <= 4000),
  place text check (length(place) <= 200),
  ua text check (length(ua) <= 300),
  ver text check (length(ver) <= 40)
);
alter table client_errors enable row level security;
drop policy if exists client_errors_write on client_errors;
create policy client_errors_write on client_errors for insert to anon, authenticated
  with check (user_id is null or user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- ask the room. "Something short and scary for Friday?" — and the room answers with
-- titles. Seen only by the room; you can take back your own ask or answer, and the one
-- who asked can call it answered.
create table if not exists room_asks (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade default auth.uid(),
  body text not null check (length(body) between 1 and 200),
  closed boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists room_asks_room_idx on room_asks (room_id, created_at desc);
create table if not exists room_ask_answers (
  ask_id uuid not null references room_asks(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade default auth.uid(),
  work_id text not null references works(id),
  note text check (length(note) <= 140),
  created_at timestamptz not null default now(),
  primary key (ask_id, user_id, work_id)
);
alter table room_asks enable row level security;
alter table room_ask_answers enable row level security;
drop policy if exists room_asks_read on room_asks;
create policy room_asks_read on room_asks for select to authenticated using (room_id in (select my_room_ids()));
drop policy if exists room_asks_post on room_asks;
create policy room_asks_post on room_asks for insert to authenticated with check (user_id = auth.uid() and room_id in (select my_room_ids()));
drop policy if exists room_asks_drop on room_asks;
create policy room_asks_drop on room_asks for delete to authenticated using (user_id = auth.uid());
drop policy if exists room_ask_answers_read on room_ask_answers;
create policy room_ask_answers_read on room_ask_answers for select to authenticated
  using (ask_id in (select id from room_asks where room_id in (select my_room_ids())));
drop policy if exists room_ask_answers_post on room_ask_answers;
create policy room_ask_answers_post on room_ask_answers for insert to authenticated
  with check (user_id = auth.uid() and ask_id in (select id from room_asks where room_id in (select my_room_ids()) and not closed));
drop policy if exists room_ask_answers_drop on room_ask_answers;
create policy room_ask_answers_drop on room_ask_answers for delete to authenticated using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- v31: notifications that come to you, and a say over them per room.
-- Two new kinds of message: "activity" (somebody in the room finished something) and
-- "reminders" (the worker's own schedule: this week's question is up, voting's open,
-- watch night tonight, a season about to end). Each person decides per room:
-- everything, just the things for them (muted activity and reminders), or nothing.
alter table room_notification_preferences add column if not exists reminders boolean not null default true;

-- what the sender's device asks for now carries a kind, so a room you've quietened
-- stays quiet. Messages without a kind are about you (a reply, a hand-over) and only
-- "nothing" stops those.
drop function if exists push_targets_for(uuid, uuid, uuid);

-- The weekly question, its voting and watch nights went with the web app, and so did their
-- notifications. These two worked out who to tell.
drop function if exists push_schedule(text, date);
drop function if exists push_targets_room(uuid, text);

-- a season ending is news for anybody who took part in it: everyone with a phone signed
-- up who logged something since it started, unless every room of theirs is quiet
create or replace function push_targets_season(p_since date)
returns table (endpoint text, p256dh text, auth text)
language sql security definer stable set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from push_subs s
  where exists (select 1 from entries e where e.user_id = s.user_id and e.created_at >= p_since)
    and (not exists (select 1 from room_members m where m.user_id = s.user_id)
      or exists (select 1 from room_members m where m.user_id = s.user_id
                  and not exists (select 1 from room_notification_preferences np
                    where np.room_id = m.room_id and np.user_id = s.user_id and (np.muted or not np.reminders))));
$$;
revoke all on function push_targets_season(date) from public, anon, authenticated;
grant execute on function push_targets_season(date) to service_role;

-- v32: a goal for the year ("40 this year"), kept on the profile so the room can see how
-- everyone's doing. One number per year: { "2026": 40 }.
alter table profiles add column if not exists goals jsonb;

-- v33: an invite link shows something of the room — the covers of the last few public
-- things logged in it. Still not a word anybody wrote; a cover is the title's own art.
drop function if exists peek_room(text);

-- v34: likes and replies arrive while you're looking. Both tables join the realtime
-- publication; RLS still decides who is told about which row. Safe to re-run.
do $$ begin
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'reactions')
  then execute 'alter publication supabase_realtime add table public.reactions'; end if;
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'replies')
  then execute 'alter publication supabase_realtime add table public.replies'; end if;
end $$;

-- v35: a reaction can be a face as well as a heart. Null (or 'like') is the heart; the
-- others are laughing, wowed and moved. Still one per person per entry.
alter table reactions add column if not exists kind text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'reactions_kind_check')
  then alter table reactions add constraint reactions_kind_check check (kind is null or kind in ('like','laugh','wow','cry')); end if;
end $$;

-- v36: the shared catalogue keeps its titles, and reactions/replies can only be written
-- where they could be read.
--
-- Anyone signed in adds works and fills in what's missing (details, credits, a cover),
-- which the app needs. What nobody gets to do is rename a title or point a cover at a
-- server of their choosing: once a title is set it stays, and covers come only from the
-- three sources the app searches. NOT VALID so old rows aren't re-checked.
create or replace function works_keep_title() returns trigger language plpgsql as $$
begin
  new.id := old.id; new.kind := old.kind;
  if coalesce(old.title, '') <> '' then new.title := old.title; end if;
  return new;
end $$;
drop trigger if exists works_keep_title on works;
create trigger works_keep_title before update on works for each row execute function works_keep_title();
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'works_cover_source') then
    alter table works add constraint works_cover_source check (cover is null or cover = ''
      or cover ~ '^https://(image\.tmdb\.org|images\.igdb\.com|covers\.openlibrary\.org)/') not valid;
  end if;
end $$;

drop policy if exists reactions_mine on reactions;
create policy reactions_mine on reactions for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and exists (select 1 from entries e where e.id = reactions.entry_id
    and (e.user_id = auth.uid() or (not e.private and ((not e.room_only) or shares_room(e.user_id))))
    and not apart_from(e.user_id)));
drop policy if exists replies_mine on replies;
create policy replies_mine on replies for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and exists (select 1 from entries e where e.id = replies.entry_id
    and (e.user_id = auth.uid() or (not e.private and ((not e.room_only) or shares_room(e.user_id))))
    and not apart_from(e.user_id)));

-- crash reports stop pointing at you when you close your account: the error stays (it's
-- about the app, not you), the link to who saw it goes.
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'client_errors_user_fk') then
    alter table client_errors add constraint client_errors_user_fk foreign key (user_id)
      references auth.users(id) on delete set null not valid;
  end if;
end $$;

-- v37: lists you make, like Letterboxd's — "Heist films", "Books for a long flight" —
-- with an order if you want one, a line about them, and likes. They're seen by your
-- rooms and the people who follow you (never by somebody you've blocked or who has
-- blocked you), and a list you mark open can be added to by anyone in your rooms.
-- Nothing else in this version needs a table: the line you loved and where you stopped
-- ride in entries.context, the series and creator pages are looked up, and the room's
-- awards are room_votes like the other games. Safe to re-run.
create table if not exists theme_lists (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references profiles on delete cascade,
  title text not null check (char_length(title) between 1 and 60),
  note text check (char_length(note) <= 300),
  ranked boolean not null default false,
  open boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists theme_lists_owner_idx on theme_lists (owner, updated_at desc);
create table if not exists theme_list_items (
  list_id uuid not null references theme_lists on delete cascade,
  work_id text not null references works on delete cascade,
  added_by uuid references profiles on delete set null,
  position int,
  added_at timestamptz not null default now(),
  primary key (list_id, work_id)
);
create index if not exists theme_list_items_list_idx on theme_list_items (list_id, position);
create table if not exists theme_list_likes (
  list_id uuid not null references theme_lists on delete cascade,
  user_id uuid not null references profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (list_id, user_id)
);
alter table theme_lists enable row level security;
alter table theme_list_items enable row level security;
alter table theme_list_likes enable row level security;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'theme_lists_title_clean') then
    alter table theme_lists add constraint theme_lists_title_clean check (not bad_name(title)) not valid; end if;
  if not exists (select 1 from pg_constraint where conname = 'theme_lists_note_clean') then
    alter table theme_lists add constraint theme_lists_note_clean check (not bad_word(note)) not valid; end if;
end $$;

-- who can see a list: its owner, and anyone who shares a room with them or follows them,
-- unless either has blocked the other
create or replace function can_see_list(l uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select exists (select 1 from theme_lists t where t.id = l and (t.owner = auth.uid()
    or ((shares_room(t.owner) or exists (select 1 from follows f where f.follower = auth.uid() and f.followee = t.owner))
        and not apart_from(t.owner))))
$$;
revoke all on function can_see_list(uuid) from public, anon;
grant execute on function can_see_list(uuid) to authenticated;

drop policy if exists theme_lists_read on theme_lists;
create policy theme_lists_read on theme_lists for select to authenticated using (can_see_list(id));
drop policy if exists theme_lists_mine on theme_lists;
create policy theme_lists_mine on theme_lists for all to authenticated
  using (owner = auth.uid()) with check (owner = auth.uid());

drop policy if exists theme_items_read on theme_list_items;
create policy theme_items_read on theme_list_items for select to authenticated using (can_see_list(list_id));
drop policy if exists theme_items_add on theme_list_items;
create policy theme_items_add on theme_list_items for insert to authenticated
  with check (added_by = auth.uid() and exists (select 1 from theme_lists t where t.id = list_id
    and (t.owner = auth.uid() or (t.open and shares_room(t.owner) and not apart_from(t.owner)))));
drop policy if exists theme_items_move on theme_list_items;
create policy theme_items_move on theme_list_items for update to authenticated
  using (exists (select 1 from theme_lists t where t.id = list_id and t.owner = auth.uid()))
  with check (exists (select 1 from theme_lists t where t.id = list_id and t.owner = auth.uid()));
drop policy if exists theme_items_drop on theme_list_items;
create policy theme_items_drop on theme_list_items for delete to authenticated
  using (added_by = auth.uid() or exists (select 1 from theme_lists t where t.id = list_id and t.owner = auth.uid()));

drop policy if exists theme_likes_read on theme_list_likes;
create policy theme_likes_read on theme_list_likes for select to authenticated using (can_see_list(list_id));
drop policy if exists theme_likes_mine on theme_list_likes;
create policy theme_likes_mine on theme_list_likes for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and can_see_list(list_id));

-- a list moves to the top of everyone's view when something goes on or comes off it,
-- whoever did the adding (which is why this runs as the table's owner)
create or replace function theme_list_touch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update theme_lists set updated_at = now() where id = coalesce(new.list_id, old.list_id);
  return null;
end $$;
drop trigger if exists theme_list_touch on theme_list_items;
create trigger theme_list_touch after insert or delete on theme_list_items
  for each row execute function theme_list_touch();

-- the line you loved is read by the room like the note is, so it's held to the same rule
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'entries_line_clean') then
    alter table entries add constraint entries_line_clean check (not bad_word(context->>'line')
      and char_length(coalesce(context->>'line', '')) <= 300) not valid; end if;
end $$;

-- ---------- stacks ----------
-- The Challenges tab is gone and lists have the tab instead, under the name Stacks. A stack
-- is public now, the way a Letterboxd list is: anyone signed in can read it, unless one of
-- you has blocked the other. It can carry an end date, which is what a club was: a list
-- your room adds to, with a deadline. Each club becomes a stack once (from_club keeps
-- that to once, so this is safe to re-run). Safe to re-run.
alter table theme_lists add column if not exists due date;
alter table theme_lists add column if not exists from_club uuid unique;

create or replace function can_see_list(l uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select exists (select 1 from theme_lists t where t.id = l and (t.owner = auth.uid() or not apart_from(t.owner)))
$$;
revoke all on function can_see_list(uuid) from public, anon;
grant execute on function can_see_list(uuid) to authenticated;

create index if not exists theme_lists_updated_idx on theme_lists (updated_at desc);
create index if not exists theme_list_likes_list_idx on theme_list_likes (list_id);

-- (Clubs were copied into runs here, once. The clubs tables are dropped further down.)

-- ---------- the daily puzzle ----------
-- Five Clues: one title a day, the same for everybody, picked by the app from a fixed list
-- by the date. What's kept is how you did: how many clues it took and whether you got it.
-- Your rooms can see it, which is what the room's weekly table adds up. Safe to re-run.
create table if not exists daily_scores (
  user_id uuid not null references profiles(id) on delete cascade,
  game text not null default 'clues',
  day date not null,
  clues int not null check (clues between 1 and 6),
  solved boolean not null,
  created_at timestamptz not null default now(),
  primary key (user_id, game, day)
);
create index if not exists daily_scores_day_idx on daily_scores (game, day);
alter table daily_scores enable row level security;
drop policy if exists daily_scores_read on daily_scores;
create policy daily_scores_read on daily_scores for select to authenticated
  using (user_id = auth.uid() or (shares_room(user_id) and not apart_from(user_id)));
drop policy if exists daily_scores_mine on daily_scores;
create policy daily_scores_mine on daily_scores for insert to authenticated
  with check (user_id = auth.uid() and day between current_date - 1 and current_date + 1);

-- ---------- party games ----------
-- A round of one of the room's party games: Fake Blurb, Bad Pitch, Title Mash, Who Rated
-- It? and Hot Take Court. Somebody starts one, everyone answers on their own phone in their
-- own time, then everyone votes. Answers are anonymous until the reveal the same way the
-- weekly question's are: nobody can read anyone else's rows, and room_rounds_for() hands
-- them back with the names left off until the round is revealed. Who Rated It? has a
-- secret (whose review it is), so that round is started by start_who(), which picks the
-- review on the server and keeps the name where only the reveal can read it.
-- Votes go in room_votes as game 'round:<id>'; 'roundgo:<id>' is someone calling time on
-- the answers. Safe to re-run.
create table if not exists room_rounds (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  game text not null check (game in ('blurb','pitch','mash','who','court')),
  payload jsonb not null default '{}',
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists room_rounds_room_idx on room_rounds (room_id, created_at desc);
create table if not exists round_secrets (
  round_id uuid primary key references room_rounds(id) on delete cascade,
  answer text not null
);
create table if not exists round_answers (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references room_rounds(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 200),
  created_at timestamptz not null default now(),
  unique (round_id, user_id)
);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'round_answers_clean') then
    alter table round_answers add constraint round_answers_clean check (not bad_word(body)) not valid; end if;
end $$;
alter table room_rounds enable row level security;
alter table round_secrets enable row level security;
alter table round_answers enable row level security;

drop policy if exists room_rounds_read on room_rounds;
create policy room_rounds_read on room_rounds for select to authenticated
  using (room_id in (select my_room_ids()));
drop policy if exists room_rounds_start on room_rounds;
create policy room_rounds_start on room_rounds for insert to authenticated
  with check (created_by = auth.uid() and room_id in (select my_room_ids()) and game <> 'who');

drop policy if exists round_answers_read on round_answers;
create policy round_answers_read on round_answers for select to authenticated using (user_id = auth.uid());
drop policy if exists round_answers_mine on round_answers;
create policy round_answers_mine on round_answers for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and exists (select 1 from room_rounds r where r.id = round_id and r.room_id in (select my_room_ids())));

-- Who Rated It?: a review somebody in the room wrote (not "just me", not imported, with
-- something to it), and the name kept back
-- p_kind narrows it to films, shows, books or games (null is any)
drop function if exists start_who(uuid);
create or replace function start_who(p_room uuid, p_kind text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e record; rid uuid;
begin
  if p_room not in (select my_room_ids()) then raise exception 'not your room'; end if;
  select en.id, en.user_id, en.work_id, en.note, en.score into e
  from entries en join room_members m on m.user_id = en.user_id and m.room_id = p_room
  where not en.private and not coalesce(en.part, false) and en.note is not null and char_length(en.note) between 15 and 400
    and coalesce(en.context->>'imported', '') = '' and coalesce(en.context->>'before', '') = ''
    and en.created_at > now() - interval '240 days'
    and (p_kind is null or en.work_id like p_kind || ':%')
    and not exists (select 1 from room_rounds r where r.room_id = p_room and r.game = 'who' and r.payload->>'entry' = en.id::text)
  order by random() limit 1;
  if not found then raise exception 'nothing to guess yet'; end if;
  insert into room_rounds (room_id, game, payload, created_by)
    values (p_room, 'who', jsonb_build_object('entry', e.id, 'work', e.work_id, 'note', e.note, 'score', e.score, 'kind', coalesce(p_kind, 'any')), auth.uid())
    returning id into rid;
  insert into round_secrets (round_id, answer) values (rid, e.user_id::text);
  return rid;
end $$;
revoke all on function start_who(uuid, text) from public, anon;
grant execute on function start_who(uuid, text) to authenticated;

-- The room's rounds of the last three weeks, each with its answers. A name comes back on
-- an answer only once the round is revealed (or it's yours); so does Who Rated It?'s secret.
-- Revealed: two days old, or everyone but one has voted.
create or replace function room_rounds_for(p_room uuid)
returns table (id uuid, game text, payload jsonb, created_by uuid, created_at timestamptz,
               revealed boolean, secret text, answers jsonb, answered uuid[])
language sql stable security definer set search_path = public as $$
  with r as (
    select rr.*,
      (rr.created_at < now() - interval '48 hours'
        or (select count(*) from room_votes v where v.room_id = rr.room_id and v.game = 'round:' || rr.id)
           >= greatest(2, (select count(*) from room_members m where m.room_id = rr.room_id) - 1)) as open
    from room_rounds rr
    where rr.room_id = p_room and p_room in (select my_room_ids()) and rr.created_at > now() - interval '21 days')
  select r.id, r.game, r.payload, r.created_by, r.created_at, r.open,
    case when r.open then (select s.answer from round_secrets s where s.round_id = r.id) end,
    coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'body', a.body, 'mine', a.user_id = auth.uid(),
        'user_id', case when r.open or a.user_id = auth.uid() then a.user_id end) order by a.id)
      from round_answers a where a.round_id = r.id), '[]'::jsonb),
    coalesce((select array_agg(a.user_id order by a.user_id) from round_answers a where a.round_id = r.id), '{}')
  from r order by r.created_at desc;
$$;
revoke all on function room_rounds_for(uuid) from public, anon;
grant execute on function room_rounds_for(uuid) to authenticated;

-- ---------- plainer words for what you loved ----------
-- The words you pick for what you loved used to be a critic's (the directing, the editing,
-- the pacing). They're everyday words now, and old entries move over to the new ones so
-- taste and the room's charts keep counting them together. Only entries that still hold
-- an old word are touched, so this is safe to re-run.
create or replace function love_word(k text, kind text) returns text language sql immutable as $$
  select case
    when k in ('the directing', 'the sets', 'the look', 'the art') then 'how it looked'
    when k = 'the editing' then 'kept me hooked'
    when k = 'the atmosphere' then 'the vibe'
    when k = 'the dialogue' then 'great lines'
    when k in ('the season', 'the structure') then 'the story'
    when k = 'the cast' then 'the acting'
    when k = 'the voice' then 'the writing'
    when k = 'the controls' then 'how it plays'
    when k = 'the sound' then 'the music'
    when k = 'the writing' and kind in ('film', 'tv') then 'the story'
    when k = 'the pacing' then case kind when 'book' then 'couldn''t put it down' when 'game' then 'couldn''t stop playing' else 'kept me hooked' end
    else k end
$$;
-- one row at a time, so an old row that a newer check would refuse (a word that wasn't
-- banned when it was written) is skipped rather than stopping the whole update
do $$ declare r record; begin
  for r in select e.id from entries e where e.loved is not null
      and exists (select 1 from unnest(e.loved) x where love_word(x, split_part(e.work_id, ':', 1)) <> x) loop
    begin
      update entries e set loved = (select array_agg(distinct love_word(x, split_part(e.work_id, ':', 1))) from unnest(e.loved) x) where e.id = r.id;
    exception when check_violation then null;
    end;
  end loop;
end $$;

-- ---------- how everyone did at Five Clues today ----------
-- The Feed shows each day's puzzle with a line on how everyone got on: how many played, how
-- many got it, and by which clue. Counts only, never who. Safe to re-run.
create or replace function clues_today(p_day date)
returns table (game text, played int, solved int, avg_clues numeric)
language sql stable security definer set search_path = public as $$
  select d.game, count(*)::int, (count(*) filter (where d.solved))::int, round(avg(d.clues) filter (where d.solved), 1)
  from daily_scores d where d.day = p_day and d.game like 'clues%' group by d.game
$$;
revoke all on function clues_today(date) from public, anon;
grant execute on function clues_today(date) to authenticated;

-- ---------- reporting a stack or a party-game answer ----------
-- Stacks are public now and party answers are written for the room, so both can be
-- reported the way a person or an entry can. Safe to re-run.
alter table reports add column if not exists about_list uuid references theme_lists on delete cascade;
alter table reports add column if not exists about_answer uuid references round_answers on delete cascade;
alter table reports drop constraint if exists reports_check;
alter table reports drop constraint if exists reports_about;
alter table reports add constraint reports_about
  check (num_nonnulls(about_user, about_entry, about_list, about_answer) >= 1);

-- ---------- saving somebody else's stack ----------
-- A stack you like but didn't make can be kept: it shows under Yours. Only you see what
-- you've saved. Safe to re-run.
create table if not exists theme_list_saves (
  list_id uuid not null references theme_lists on delete cascade,
  user_id uuid not null references profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (list_id, user_id)
);
alter table theme_list_saves enable row level security;
drop policy if exists theme_saves_mine on theme_list_saves;
create policy theme_saves_mine on theme_list_saves for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and can_see_list(list_id));

-- ---------- a shared stack's link preview ----------
-- What a chat app shows for a shared stack link: its name and note, who made it, how many
-- things, and the first few posters. Stacks are public, so this is no more than anyone
-- signed in can already see. Safe to re-run.
create or replace function peek_stack(p_id uuid)
returns table (title text, note text, handle text, n int, covers text[])
language sql stable security definer set search_path = public as $$
  select t.title, t.note, p.handle,
    (select count(*) from theme_list_items i where i.list_id = t.id)::int,
    array(select w.cover from theme_list_items i join works w on w.id = i.work_id
          where i.list_id = t.id and w.cover is not null order by i.position nulls last limit 4)
  from theme_lists t join profiles p on p.id = t.owner where t.id = p_id
$$;
revoke all on function peek_stack(uuid) from public;
grant execute on function peek_stack(uuid) to anon, authenticated;

-- ---------- the week on Rooms: totals for the founder's weekly report ----------
-- What people logged, added up across everyone, for the weekly video and the newsletter.
-- Only the founder can ask for it. It never names anyone: a title only shows once at
-- least p_min different people logged it (never fewer than 5), and "just me" logs,
-- episode logs, imports and things logged from before never count. Safe to re-run.
-- p_days makes it any span: 7 for the week, the month's length for Room Service. The span
-- before it (for "up from") is the same length.
drop function if exists weekly_trends(date, int);
create or replace function weekly_trends(p_from date, p_min int default 5, p_days int default 7)
returns jsonb language plpgsql security definer stable set search_path = public as $$
declare k int := greatest(coalesce(p_min, 5), 5); n_days int := least(greatest(coalesce(p_days, 7), 1), 31);
  a timestamptz := p_from::timestamptz; b timestamptz := (p_from + n_days)::timestamptz;
  out jsonb;
begin
  if not exists (select 1 from profiles where id = auth.uid() and founder) then raise exception 'not allowed'; end if;
  with e as (
    select x.user_id, x.work_id, x.score, x.loved, x.created_at >= a as now_wk from entries x
    where x.created_at >= a - make_interval(days => n_days) and x.created_at < b and not x.private and not x.part and not x.room_only
      and (x.context->>'before') is distinct from 'true' and (x.context->>'imported') is distinct from 'true'),
  cur as (select * from e where now_wk), prev as (select * from e where not now_wk),
  per as (select c.work_id, count(distinct c.user_id) n, round(avg(c.score)::numeric / 2, 2) avg, round(stddev_pop(c.score)::numeric / 2, 2) spread,
            (select count(distinct p.user_id) from prev p where p.work_id = c.work_id) before
          from cur c group by c.work_id having count(distinct c.user_id) >= k),
  w as (select per.*, jsonb_build_object('id', wk.id, 'kind', wk.kind, 'title', wk.title, 'year', wk.year, 'cover', wk.cover, 'creator', wk.creator,
           'n', per.n, 'avg', per.avg, 'spread', per.spread, 'before', per.before) j, wk.kind
        from per join works wk on wk.id = per.work_id)
  select jsonb_build_object(
    'from', p_from, 'min', k,
    'logs', (select count(*) from cur), 'people', (select count(distinct user_id) from cur),
    'logs_before', (select count(*) from prev),
    'by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select wk.kind, count(*) n from cur join works wk on wk.id = cur.work_id group by wk.kind) t),
    'top', (select coalesce(jsonb_agg(j order by n desc, avg desc), '[]') from (select * from w order by n desc, avg desc limit 10) t),
    'top_kind', (select coalesce(jsonb_object_agg(kind, l), '{}') from (select kind, jsonb_agg(j order by n desc, avg desc) l from
                  (select *, row_number() over (partition by kind order by n desc, avg desc) r from w) t where r <= 5 group by kind) t2),
    'rising', (select coalesce(jsonb_agg(j order by n - before desc), '[]') from (select * from w where n > before order by n - before desc limit 5) t),
    'best', (select coalesce(jsonb_agg(j order by avg desc), '[]') from (select * from w order by avg desc, n desc limit 5) t),
    'worst', (select coalesce(jsonb_agg(j order by avg), '[]') from (select * from w order by avg, n desc limit 5) t),
    'divisive', (select coalesce(jsonb_agg(j order by spread desc), '[]') from (select * from w where spread >= 1 order by spread desc limit 5) t),
    'loved', (select coalesce(jsonb_agg(jsonb_build_object('word', word, 'n', n) order by n desc), '[]') from
               (select l word, count(distinct user_id) n from cur, unnest(coalesce(loved, '{}')) l where l not like 'person:%' and l not like 'own:%'
                group by l having count(distinct user_id) >= k order by n desc limit 6) t),
    'stacks', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'n', n,
                  'covers', (select coalesce(jsonb_agg(c), '[]') from (select wk.cover c from theme_list_items i join works wk on wk.id = i.work_id
                             where i.list_id = t.id and wk.cover is not null order by i.position nulls last limit 4) cc)) order by n desc), '[]') from
               (select tl.id, tl.title, count(distinct s.user_id) n from theme_lists tl join
                  (select list_id, user_id, created_at from theme_list_saves union all select list_id, user_id, created_at from theme_list_likes) s on s.list_id = tl.id
                where s.created_at >= a and s.created_at < b group by tl.id, tl.title having count(distinct s.user_id) >= k order by n desc limit 5) t)
  ) into out;
  return out;
end $$;
revoke all on function weekly_trends(date, int, int) from public, anon;
grant execute on function weekly_trends(date, int, int) to authenticated;

-- The Monday nudge about this report stopped when the page it opened went with the web app.
-- The report itself stays.
drop function if exists push_targets_founders();

-- ---------- the monthly newsletter ----------
-- Saying yes keeps a row here, nothing more; the address it goes to is the one on the
-- account, looked up only when the founder exports the list. Saying no deletes the row.
create table if not exists newsletter (
  user_id uuid primary key references profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table newsletter enable row level security;
drop policy if exists newsletter_mine on newsletter;
create policy newsletter_mine on newsletter for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- the newsletter, from the website ----------
-- The website's sign-up box: somebody without the app leaves an address and that's all.
-- Anyone may add one; nobody can read the list back through the API (no select policy).
-- The founder's export (newsletter_list) takes these along with the app's switches.
create table if not exists newsletter_web (
  email text primary key check (char_length(email) <= 254 and email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,24}$'),
  created_at timestamptz not null default now()
);
alter table newsletter_web enable row level security;
drop policy if exists newsletter_web_add on newsletter_web;
create policy newsletter_web_add on newsletter_web for insert to anon, authenticated with check (true);
grant insert on newsletter_web to anon, authenticated;
create or replace function newsletter_list()
returns table (email text, joined timestamptz)
language plpgsql security definer stable set search_path = public, auth as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and founder) then raise exception 'not allowed'; end if;
  return query select distinct on (lower(x.email)) x.email, x.joined from (
      select u.email::text as email, n.created_at as joined from public.newsletter n join auth.users u on u.id = n.user_id where u.email is not null
      union all select w.email, w.created_at from public.newsletter_web w) x
    order by lower(x.email), x.joined;
end $$;

-- ---------- heads-ups on a title ----------
-- Anybody signed in can flag something in a title from a fixed list (animal harm, gore,
-- and so on), once each, and take it back. Everybody signed in can read the flags, but
-- only as counts, through work_warning_counts: nobody can read who flagged what.
create table if not exists work_warnings (
  work_id text not null references works on delete cascade,
  user_id uuid not null references profiles on delete cascade,
  warning text not null check (warning in ('Animal harm','Death of a child','Sexual violence','Abuse','Suicide','Self-harm','Gore',
    'Drug use','Racism','Jump scares','Flashing lights','Car crash')),
  created_at timestamptz not null default now(),
  primary key (work_id, user_id, warning)
);
create index if not exists work_warnings_work_idx on work_warnings (work_id);
alter table work_warnings enable row level security;
drop policy if exists work_warnings_read on work_warnings;
create policy work_warnings_read on work_warnings for select to authenticated using (user_id = auth.uid());
drop policy if exists work_warnings_mine on work_warnings;
create policy work_warnings_mine on work_warnings for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on work_warnings to authenticated;
create or replace function work_warning_counts(p_work text)
returns table (warning text, n int, mine boolean)
language sql security definer stable set search_path = public as $$
  select w.warning, count(*)::int, bool_or(w.user_id = auth.uid())
  from work_warnings w where w.work_id = p_work group by w.warning order by count(*) desc
$$;
revoke all on function work_warning_counts(text) from public, anon;
grant execute on function work_warning_counts(text) to authenticated;

-- ---------- new episodes ----------
-- When the app sees a new episode coming for a show you're watching, has queued or logged
-- lately, it writes the date here (yours only). The worker asks once a day, in the
-- evening, who has one out that day and tells them. Only your own rows are visible.
create table if not exists episode_alerts (
  user_id uuid not null references profiles on delete cascade,
  work_id text not null references works on delete cascade,
  air_date date not null,
  label text check (char_length(label) <= 20),
  title text check (char_length(title) <= 80),
  sent_on date,
  primary key (user_id, work_id)
);
create index if not exists episode_alerts_day_idx on episode_alerts (air_date);
alter table episode_alerts enable row level security;
drop policy if exists episode_alerts_mine on episode_alerts;
create policy episode_alerts_mine on episode_alerts for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on episode_alerts to authenticated;
-- who to tell today, one row per phone per show; marks them sent so nobody hears twice
create or replace function push_targets_episodes(p_day date)
returns table (endpoint text, p256dh text, auth text, work_id text, title text, label text)
language plpgsql security definer set search_path = public as $$
begin
  return query with due as (
      update episode_alerts a set sent_on = p_day
      where a.air_date = p_day and (a.sent_on is distinct from p_day)
      returning a.user_id, a.work_id, a.title, a.label)
    select s.endpoint, s.p256dh, s.auth, d.work_id, d.title, d.label
    from due d join push_subs s on s.user_id = d.user_id;
end $$;
revoke all on function push_targets_episodes(date) from public, anon, authenticated;
grant execute on function push_targets_episodes(date) to service_role;

-- ---------- your poster, your backdrop ----------
-- The cosmetic extras: a poster you picked for a title (shown only to you) and a still
-- behind your page. Images only from the three cover hosts. "supporter" is for the paid
-- tier when there is one; like founder, only the dashboard can set it.
alter table profiles add column if not exists covers jsonb;
alter table profiles add column if not exists backdrop text;
alter table profiles add column if not exists supporter boolean not null default false;
do $$ begin
  -- films and shows from TMDB, games from IGDB
  alter table profiles drop constraint if exists profiles_backdrop_source;
  alter table profiles add constraint profiles_backdrop_source check (backdrop is null or backdrop ~ '^https://(image\.tmdb\.org|images\.igdb\.com)/') not valid;
  if not exists (select 1 from pg_constraint where conname = 'profiles_covers_size') then
    alter table profiles add constraint profiles_covers_size check (covers is null or (jsonb_typeof(covers) = 'object' and pg_column_size(covers) < 20000)) not valid;
  end if;
end $$;
-- security invoker: under definer, current_user is the owner and the check never fires
create or replace function guard_supporter() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then new.supporter := false;
    else new.supporter := old.supporter; end if;
  end if;
  return new;
end $$;
drop trigger if exists profiles_guard_supporter on profiles;
create trigger profiles_guard_supporter before insert or update on profiles
  for each row execute function guard_supporter();
-- ---------- a public profile page ----------
-- A page on the web anybody can open, at the worker's /u/<handle>, for a link in a bio.
-- Off until its owner turns it on in settings. It shows their favourites, their top five,
-- what they've logged lately and this year's counts: never an entry set to just them or
-- room only, and nothing about their rooms. Spoilers are cut out here, so that text never
-- leaves the database. Safe to re-run.
alter table profiles add column if not exists public_page boolean not null default false;
create or replace function public_profile(p_handle text)
returns json
language sql stable security definer set search_path = public as $$
  with p as (
    select id, handle, bio, avatar, created_at from profiles
     where handle = lower(trim(p_handle)) and public_page
  ), pub as (
    -- only what anybody signed in could already see
    select e.* from entries e join p on p.id = e.user_id
     where not e.private and not e.room_only
  ), shown as (
    -- a work can be shown if it, or a season of it, has one of those entries
    select pub.work_id as id from pub
    union select w.parent_id from pub join works w on w.id = pub.work_id where w.parent_id is not null
  ), favs as (
    select distinct on (w.kind) w.kind, w.title, w.year, w.cover
      from p join top_lists t on t.owner = p.id and t.name in ('rank:film', 'rank:tv', 'rank:book', 'rank:game')
      join top_list_items i on i.top_list_id = t.id
      join works w on w.id = i.work_id and w.kind = substr(t.name, 6)
     where w.id in (select id from shown)
     order by w.kind, i.rank
  ), top as (
    select w.kind, w.title, w.year, w.cover, i.rank
      from p join top_lists t on t.owner = p.id and t.name = 'all time'
      join top_list_items i on i.top_list_id = t.id
      join works w on w.id = i.work_id
     where w.id in (select id from shown)
     order by i.rank limit 5
  ), recent as (
    select w.kind, w.title, w.year, w.cover, pub.score, pub.rated_on, pub.created_at,
           nullif(left(btrim(regexp_replace(coalesce(pub.note, ''), '\|\|.+?\|\|', '[spoiler]', 'g')), 400), '') as note
      from pub join works w on w.id = pub.work_id
     -- the favourites picked at sign-up are taste, not something just logged
     where not pub.part and (pub.context->>'before') is distinct from 'true'
     order by pub.rated_on desc, pub.created_at desc limit 12
  ), counts as (
    select w.kind, count(distinct coalesce(w.parent_id, w.id))::int as n
      from pub join works w on w.id = pub.work_id
     where pub.rated_on >= date_trunc('year', current_date)::date and (pub.context->>'before') is distinct from 'true'
     group by w.kind
  )
  select json_build_object(
    'handle', p.handle,
    'bio', p.bio,
    'colour', case when p.avatar->>'col' ~ '^[0-9]$' then (p.avatar->>'col')::int end,
    'since', p.created_at::date,
    'year', extract(year from current_date)::int,
    'logged', (select count(*) from pub where not pub.part)::int,
    'counts', (select coalesce(json_object_agg(kind, n), '{}'::json) from counts),
    'favourites', (select coalesce(json_agg(json_build_object('kind', kind, 'title', title, 'year', year, 'cover', cover)
        order by array_position(array['film', 'tv', 'book', 'game'], kind)), '[]'::json) from favs),
    'top', (select coalesce(json_agg(json_build_object('kind', kind, 'title', title, 'year', year, 'cover', cover)
        order by rank), '[]'::json) from top),
    'recent', (select coalesce(json_agg(json_build_object('kind', kind, 'title', title, 'year', year, 'cover', cover,
        'score', score, 'on', rated_on, 'note', note) order by rated_on desc, created_at desc), '[]'::json) from recent))
  from p
$$;
revoke all on function public_profile(text) from public;
grant execute on function public_profile(text) to anon, authenticated;
-- ---------- read-alongs ----------
-- Somebody in a room starts a book, a show or a game for everyone to go through together,
-- each at their own pace. Everyone moves their own marker: chapters for a book, episodes
-- for a show, parts or hours for a game. A note is tagged with the point its writer was
-- at, and stays shut for anyone who hasn't got that far: nobody can read another person's
-- notes directly, and along_notes_for() hands the words back only once you've caught up,
-- so they never reach a phone that's behind. One running along per room; ending one sets
-- ended_at. Safe to re-run.
create table if not exists room_alongs (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  work_id text not null references works(id) on delete cascade,
  unit text not null check (unit in ('chapter','episode','part','hour')),
  total int not null check (total between 1 and 999),
  ends_on date,
  ended_at timestamptz,
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists room_alongs_one_on on room_alongs (room_id) where ended_at is null;
create index if not exists room_alongs_room_idx on room_alongs (room_id, created_at desc);
create table if not exists along_progress (
  along_id uuid not null references room_alongs(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  at int not null default 0 check (at between 0 and 999),
  updated_at timestamptz not null default now(),
  primary key (along_id, user_id)
);
create table if not exists along_notes (
  id uuid primary key default gen_random_uuid(),
  along_id uuid not null references room_alongs(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  at int not null check (at between 0 and 999),
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists along_notes_along_idx on along_notes (along_id, created_at);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'along_notes_clean') then
    alter table along_notes add constraint along_notes_clean check (not bad_word(body)) not valid; end if;
end $$;
alter table room_alongs enable row level security;
alter table along_progress enable row level security;
alter table along_notes enable row level security;

-- anyone in the room can see it, start one, or end it; only whoever started it can delete it
drop policy if exists room_alongs_read on room_alongs;
create policy room_alongs_read on room_alongs for select to authenticated
  using (room_id in (select my_room_ids()));
drop policy if exists room_alongs_start on room_alongs;
create policy room_alongs_start on room_alongs for insert to authenticated
  with check (created_by = auth.uid() and room_id in (select my_room_ids()) and ended_at is null);
drop policy if exists room_alongs_change on room_alongs;
create policy room_alongs_change on room_alongs for update to authenticated
  using (room_id in (select my_room_ids())) with check (room_id in (select my_room_ids()));
-- what changes after the start: how many there are, the end date, and ending it
revoke update on room_alongs from anon, authenticated;
grant update (total, ends_on, ended_at) on room_alongs to authenticated;

-- everyone's marker is visible to the room; you only move your own
drop policy if exists along_progress_read on along_progress;
create policy along_progress_read on along_progress for select to authenticated
  using (exists (select 1 from room_alongs a where a.id = along_id and a.room_id in (select my_room_ids())));
drop policy if exists along_progress_mine on along_progress;
create policy along_progress_mine on along_progress for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and exists (select 1 from room_alongs a where a.id = along_id and a.room_id in (select my_room_ids())));

-- your own notes only; everyone else's come through along_notes_for()
drop policy if exists along_notes_read on along_notes;
create policy along_notes_read on along_notes for select to authenticated using (user_id = auth.uid());
drop policy if exists along_notes_write on along_notes;
create policy along_notes_write on along_notes for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from room_alongs a where a.id = along_id and a.room_id in (select my_room_ids())));
drop policy if exists along_notes_drop on along_notes;
create policy along_notes_drop on along_notes for delete to authenticated using (user_id = auth.uid());

-- An along's notes, oldest first. The words come back only when you've reached the point
-- they were written at (or they're yours); otherwise body is null and open is false.
create or replace function along_notes_for(p_along uuid)
returns table (id uuid, user_id uuid, at int, body text, created_at timestamptz, open boolean)
language sql stable security definer set search_path = public as $$
  with mine as (select coalesce((select p.at from along_progress p where p.along_id = p_along and p.user_id = auth.uid()), 0) as at)
  select n.id, n.user_id, n.at,
    case when n.at <= mine.at or n.user_id = auth.uid() then n.body end,
    n.created_at, (n.at <= mine.at or n.user_id = auth.uid())
  from along_notes n, mine
  where n.along_id = p_along
    and exists (select 1 from room_alongs a where a.id = p_along and a.room_id in (select my_room_ids()))
    and not apart_from(n.user_id)
  order by n.created_at;
$$;
revoke all on function along_notes_for(uuid) from public, anon;
grant execute on function along_notes_for(uuid) to authenticated;

-- ---------- the best places ----------
-- Where people saw a film or got a book rides in an entry's context (venue, venueKind,
-- venueRate). This adds them up across everyone's public entries, matched ignoring case
-- and spacing, for the Feed's "best places": a place needs two different people, and
-- "just me" and room-only entries never count. Nobody's name comes back.
create or replace function top_venues(p_kind text)
returns table (name text, people int, avg numeric)
language sql security definer stable set search_path = public as $$
  with v as (
    select e.user_id, trim(e.context->>'venue') as venue,
      lower(regexp_replace(trim(e.context->>'venue'), '[^a-zA-Z0-9]+', ' ', 'g')) as k,
      case when (e.context->>'venueRate') ~ '^[1-5]$' then (e.context->>'venueRate')::int end as rate
    from entries e
    where not e.private and not e.room_only and e.context->>'venueKind' = p_kind
      and coalesce(trim(e.context->>'venue'), '') <> '' and char_length(e.context->>'venue') <= 60)
  select mode() within group (order by venue), count(distinct user_id)::int, round(avg(rate), 2)
  from v group by k having count(distinct user_id) >= 2
  order by avg(rate) desc nulls last, count(distinct user_id) desc limit 20
$$;
revoke all on function top_venues(text) from public, anon;
grant execute on function top_venues(text) to authenticated;

-- ---------- how Rooms is doing: growth and errors, for the founder's Monday report ----------
-- Counts only, never names. Active means did something that week: logged, said where
-- they're up to, replied, or played Five Clues. "Still here" follows the people who
-- joined four weeks before the week, and asks how many of them were active in it.
-- "Came through an invite" is somebody new who joined a room they didn't make within a
-- week of signing up. Errors are the app's own reports from phones, grouped by message.
create or replace function founder_health(p_from date)
returns jsonb language plpgsql security definer stable set search_path = public as $$
declare a timestamptz := p_from::timestamptz; b timestamptz := (p_from + 7)::timestamptz; out jsonb;
begin
  if not exists (select 1 from profiles where id = auth.uid() and founder) then raise exception 'not allowed'; end if;
  with act as (
      select user_id, created_at as t from entries where created_at >= a - interval '35 days' and created_at < b
      union all select user_id, updated_at from nows where updated_at >= a - interval '35 days' and updated_at < b
      union all select user_id, created_at from replies where created_at >= a - interval '35 days' and created_at < b
      union all select user_id, created_at from daily_scores where created_at >= a - interval '35 days' and created_at < b),
    wk as (select distinct user_id from act where t >= a and t < b),
    prev as (select distinct user_id from act where t >= a - interval '7 days' and t < a),
    cohort as (select id from profiles where created_at >= a - interval '28 days' and created_at < a - interval '21 days'),
    fresh as (select id, created_at from profiles where created_at >= a and created_at < b),
    invited as (select distinct f.id from fresh f join room_members m on m.user_id = f.id join rooms r on r.id = m.room_id
      where m.joined_at < f.created_at + interval '7 days' and r.created_by is distinct from f.id),
    errs as (select msg, count(*)::int as n, count(distinct user_id)::int as people from client_errors
      where at >= a and at < b group by msg order by count(*) desc limit 5)
  select jsonb_build_object(
    'active', (select count(*) from wk),
    'active_before', (select count(*) from prev),
    'people', (select count(*) from profiles where created_at < b),
    'new', (select count(*) from fresh),
    'invited', (select count(*) from invited),
    'cohort', (select count(*) from cohort),
    'cohort_back', (select count(*) from cohort c join wk w on w.user_id = c.id),
    'errors', (select count(*) from client_errors where at >= a and at < b),
    'error_people', (select count(distinct user_id) from client_errors where at >= a and at < b),
    'top_errors', coalesce((select jsonb_agg(jsonb_build_object('msg', left(msg, 160), 'n', n, 'people', people)) from errs), '[]'::jsonb))
  into out;
  return out;
end $$;
revoke all on function founder_health(date) from public, anon;
grant execute on function founder_health(date) to authenticated;

-- ---------- a one-time shuffle of everybody's animal ----------
-- Almost everyone ended up with the same animal on the same tile, so the Feed was a row of
-- identical faces. Once, and only once (the settings row below marks it done, so running
-- this file again changes nothing), every existing profile gets a random animal, a random
-- tile from the nine and, two times in three, a random colourway. The shape and colour the
-- app checks a saved animal against are kept where valid. Anyone can pick again on You.
do $$
declare
  animals text[] := array['horse','donkey','bull','dog','bear','panda','chicken','pig','crocodile','goat','ram','parrot','flamingo','zebra','giraffe','unicorn'];
  colourways text[] := array['lime','sunset','ocean','forest','lilac','mono'];
  shapes text[] := array['cube','box','ball','can','cone','pill','arch','ghost','step','drop','tri','cloud','bun','blob','clover'];
begin
  if exists (select 1 from settings where key = 'avatars_shuffled_v1') then return; end if;
  update profiles p set avatar =
    (coalesce(p.avatar, '{}'::jsonb) - 'tile' - 'cw' - 'pal' - 'auto')
    || jsonb_build_object(
      'shape', case when p.avatar->>'shape' = any(shapes) then p.avatar->>'shape' else 'cube' end,
      'col', case when coalesce(p.avatar->>'col', '') ~ '^[0-8]$' then (p.avatar->>'col')::int else 0 end,
      'animal', animals[1 + floor(random() * 16)::int],
      'bg', floor(random() * 9)::int)
    || case when random() < 2.0 / 3 then jsonb_build_object('cw', colourways[1 + floor(random() * 6)::int]) else '{}'::jsonb end
  -- a few old profiles predate the name and picture rules, which are checked again on any
  -- update; those keep their animal rather than stopping the whole shuffle
  where bad_name(p.handle) is not true and bad_name(p.bio) is not true
    and (p.backdrop is null or p.backdrop ~ '^https://(image\.tmdb\.org|images\.igdb\.com)/')
    and (p.covers is null or (jsonb_typeof(p.covers) = 'object' and pg_column_size(p.covers) < 20000));
  insert into settings (key, value) values ('avatars_shuffled_v1', to_jsonb(now()));
end $$;

-- ---------- v60: room codes that can't be guessed ----------
-- A code is the only thing guarding a room. Six hex characters could be worked through;
-- new codes are eight characters from 31 (no 0/O, 1/I/L), about 850 billion of them. The
-- room's owner can change it ("New code"), which turns the old one and its links off.
-- Someone the owner removed can't come back in with the code, and anyone guessing codes is
-- stopped after twenty tries an hour. Safe to re-run.
create or replace function room_code() returns text language plpgsql volatile set search_path = public as $$
declare abc text := 'abcdefghjkmnpqrstuvwxyz23456789'; b bytea := decode(replace(gen_random_uuid()::text, '-', ''), 'hex'); c text := ''; i int;
begin
  for i in 0..7 loop c := c || substr(abc, 1 + (get_byte(b, i) % 31), 1); end loop;
  return c;
end $$;
revoke all on function room_code() from public, anon, authenticated;

create table if not exists room_bans (
  room_id uuid not null references rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (room_id, user_id)
);
alter table room_bans enable row level security;

create table if not exists join_tries (
  user_id uuid not null,
  at timestamptz not null default now()
);
create index if not exists join_tries_user_at on join_tries (user_id, at);
alter table join_tries enable row level security;

create or replace function create_room(p_name text)
returns rooms language plpgsql security definer set search_path = public as $$
declare r rooms; c text;
begin
  loop
    c := room_code();
    exit when not exists (select 1 from rooms where lower(code) = c);
  end loop;
  insert into rooms (name, code, created_by) values (p_name, c, auth.uid()) returning * into r;
  insert into room_members (room_id, user_id) values (r.id, auth.uid());
  return r;
end $$;

create or replace function join_room(p_code text)
returns rooms language plpgsql security definer set search_path = public as $$
declare r rooms;
begin
  if (select count(*) from join_tries where user_id = auth.uid() and at > now() - interval '1 hour') >= 20 then
    raise exception 'Too many tries. Wait a while and try again.';
  end if;
  select * into r from rooms where lower(code) = lower(trim(p_code));
  if r.id is null then
    -- kept, so it can't be an exception (that would undo the insert): no room comes back
    insert into join_tries (user_id) values (auth.uid());
    delete from join_tries where at < now() - interval '1 day';
    return null;
  end if;
  if exists (select 1 from room_bans where room_id = r.id and user_id = auth.uid()) then
    raise exception 'no room with that code';
  end if;
  insert into room_members (room_id, user_id) values (r.id, auth.uid()) on conflict do nothing;
  return r;
end $$;

create or replace function room_remove_member(p_room uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from rooms where id = p_room and created_by = auth.uid()) then raise exception 'only the room owner can remove members'; end if;
  if p_user = auth.uid() then raise exception 'owner cannot remove themselves'; end if;
  delete from room_members where room_id = p_room and user_id = p_user;
  insert into room_bans (room_id, user_id) values (p_room, p_user) on conflict do nothing;
end $$;
revoke all on function room_remove_member(uuid, uuid) from public, anon;
grant execute on function room_remove_member(uuid, uuid) to authenticated;

-- a new code for the room; the old one, and every link made with it, stops working
create or replace function room_new_code(p_room uuid)
returns rooms language plpgsql security definer set search_path = public as $$
declare r rooms; c text;
begin
  if not exists (select 1 from rooms where id = p_room and created_by = auth.uid()) then raise exception 'Only whoever opened the room can change its code.'; end if;
  loop
    c := room_code();
    exit when not exists (select 1 from rooms where lower(code) = c);
  end loop;
  update rooms set code = c where id = p_room returning * into r;
  return r;
end $$;
revoke all on function room_new_code(uuid) from public, anon;
grant execute on function room_new_code(uuid) to authenticated;

-- ---------- v61: your AI ----------
-- You can let an assistant (Grok, Claude, anything that makes web requests) read your own
-- log and send you picks. You make a key in the app; only its hash is kept here, and the
-- assistant passes it to ai_read and ai_send. It sees your logs, Up next, runs and what's on
-- the go, read live; never your people, your rooms or your email. Nothing it sends changes
-- anything: each pick waits in ai_picks until you take it or let it go in the app.
-- Safe to re-run.
create table if not exists ai_keys (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  label text not null default 'My AI' check (char_length(label) between 1 and 40),
  can_read boolean not null default true,
  key_hash text not null unique,
  created_at timestamptz not null default now(),
  last_used_at timestamptz,
  revoked boolean not null default false
);
create index if not exists ai_keys_user_idx on ai_keys (user_id, created_at desc);
alter table ai_keys enable row level security;
drop policy if exists ai_keys_own on ai_keys;
create policy ai_keys_own on ai_keys for select to authenticated using (user_id = auth.uid());

create table if not exists ai_picks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  key_id uuid references ai_keys on delete set null,
  from_label text,
  action text not null check (action in ('up_next','log','run')),
  kind text check (kind in ('film','tv','book','game')),
  title text not null check (char_length(title) between 1 and 200),
  year text check (char_length(year) <= 10),
  work_id text check (char_length(work_id) <= 80),
  score int check (score between 1 and 10),
  day date,
  note text check (char_length(note) <= 600),
  reason text check (char_length(reason) <= 300),
  run text check (char_length(run) <= 60),
  status text not null default 'waiting' check (status in ('waiting','taken','passed')),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists ai_picks_user_idx on ai_picks (user_id, status, created_at desc);
alter table ai_picks enable row level security;
drop policy if exists ai_picks_read on ai_picks;
create policy ai_picks_read on ai_picks for select to authenticated using (user_id = auth.uid());

-- a new key; the raw key comes back once and is never kept
create or replace function create_ai_key(p_label text, p_read boolean)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare raw text; l text := nullif(trim(coalesce(p_label, '')), '');
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if (select count(*) from ai_keys where user_id = auth.uid() and not revoked) >= 10 then
    raise exception 'That''s ten keys. Revoke one first.';
  end if;
  if l is not null and bad_name(l) then raise exception 'Give it another name.'; end if;
  raw := 'prk_' || encode(gen_random_bytes(24), 'hex');
  insert into ai_keys (user_id, label, can_read, key_hash)
  values (auth.uid(), left(coalesce(l, 'My AI'), 40), coalesce(p_read, true), encode(digest(raw, 'sha256'), 'hex'));
  return raw;
end $$;
revoke all on function create_ai_key(text, boolean) from public, anon;
grant execute on function create_ai_key(text, boolean) to authenticated;

create or replace function revoke_ai_key(p_id uuid)
returns void language sql security definer set search_path = public as $$
  update ai_keys set revoked = true where id = p_id and user_id = auth.uid();
$$;
revoke all on function revoke_ai_key(uuid) from public, anon;
grant execute on function revoke_ai_key(uuid) to authenticated;

-- taking a pick or letting it go
create or replace function decide_ai_pick(p_id uuid, p_taken boolean)
returns void language sql security definer set search_path = public as $$
  update ai_picks set status = case when p_taken then 'taken' else 'passed' end, decided_at = now()
  where id = p_id and user_id = auth.uid() and status = 'waiting';
$$;
revoke all on function decide_ai_pick(uuid, boolean) from public, anon;
grant execute on function decide_ai_pick(uuid, boolean) to authenticated;

create or replace function _ai_key(p_token text, p_read boolean)
returns ai_keys language plpgsql security definer set search_path = public, extensions as $$
declare k ai_keys;
begin
  select * into k from ai_keys where key_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex') and not revoked;
  if k.id is null then raise exception 'That key doesn''t work. Make a new one in Print Run: Settings, Your AI.'; end if;
  if p_read and not k.can_read then raise exception 'This key can send picks but can''t read the log.'; end if;
  update ai_keys set last_used_at = now() where id = k.id;
  return k;
end $$;
revoke all on function _ai_key(text, boolean) from public, anon, authenticated;

-- what the assistant reads: your own log, live
create or replace function ai_read(p_token text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k ai_keys; u uuid; shelf uuid;
begin
  k := _ai_key(p_token, true); u := k.user_id;
  select id into shelf from lists where owner = u order by created_at limit 1;
  return jsonb_build_object(
    'about', 'Your Print Run log. stars are out of 5 in halves. Send picks with ai_send; each one waits for a tap in the app.',
    'today', current_date,
    'logs', coalesce((select jsonb_agg(x order by x->>'day' desc) from (
        select jsonb_strip_nulls(jsonb_build_object('work_id', w.id, 'title', w.title, 'kind', w.kind, 'year', w.year,
          'by', w.creator, 'stars', round(e.score / 2.0, 1), 'day', e.rated_on, 'note', e.note, 'loved', e.loved)) x
        from entries e join works w on w.id = e.work_id
        where e.user_id = u and not e.part order by e.rated_on desc, e.created_at desc limit 500) s), '[]'::jsonb),
    'up_next', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('work_id', w.id, 'title', w.title, 'kind', w.kind, 'year', w.year, 'added', i.added_at::date)) order by i.added_at desc)
        from list_items i join works w on w.id = i.work_id where i.list_id = shelf), '[]'::jsonb),
    'on_the_go', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('work_id', w.id, 'title', w.title, 'kind', w.kind, 'up_to', n.at, 'since', n.started_on)))
        from nows n join works w on w.id = n.work_id where n.user_id = u), '[]'::jsonb),
    'runs', coalesce((select jsonb_agg(jsonb_build_object('title', l.title, 'items',
          coalesce((select jsonb_agg(w.title order by i.position nulls last, i.added_at) from theme_list_items i join works w on w.id = i.work_id where i.list_id = l.id), '[]'::jsonb)))
        from theme_lists l where l.owner = u), '[]'::jsonb),
    'your_picks', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('action', p.action, 'title', p.title, 'status', p.status, 'sent', p.created_at::date)) order by p.created_at desc)
        from (select * from ai_picks where user_id = u order by created_at desc limit 30) p), '[]'::jsonb)
  );
end $$;
revoke all on function ai_read(text) from public;
grant execute on function ai_read(text) to anon, authenticated;

-- what the assistant sends: one pick, which waits for you
create or replace function ai_send(p_token text, p_pick jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k ai_keys; a text; t text; kd text; st numeric; sc int; dy date; pid uuid;
begin
  k := _ai_key(p_token, false);
  if jsonb_typeof(p_pick) is distinct from 'object' then raise exception 'p_pick must be an object.'; end if;
  a := lower(coalesce(p_pick->>'action', ''));
  if a not in ('up_next','log','run') then raise exception 'action must be up_next, log or run.'; end if;
  t := nullif(trim(coalesce(p_pick->>'title', '')), '');
  if t is null then raise exception 'A pick needs a title.'; end if;
  kd := lower(nullif(p_pick->>'kind', ''));
  if kd is not null and kd not in ('film','tv','book','game') then raise exception 'kind must be film, tv, book or game.'; end if;
  if a = 'log' then
    begin st := (p_pick->>'stars')::numeric; exception when others then st := null; end;
    if st is null or st <= 0 or st > 5 then raise exception 'A log needs stars from 0.5 to 5.'; end if;
    sc := greatest(1, least(10, round(st * 2)::int));
    begin dy := (p_pick->>'day')::date; exception when others then dy := null; end;
    if dy is null or dy > current_date + 1 then dy := current_date; end if;
  end if;
  if a = 'run' and nullif(trim(coalesce(p_pick->>'run', '')), '') is null then raise exception 'Say which run, by its title.'; end if;
  if (select count(*) from ai_picks where user_id = k.user_id and status = 'waiting') >= 30 then
    raise exception 'Thirty picks are already waiting. Let them be looked at first.';
  end if;
  if (select count(*) from ai_picks where user_id = k.user_id and created_at > now() - interval '1 day') >= 60 then
    raise exception 'That''s sixty picks today. Try again tomorrow.';
  end if;
  -- the same thing sent again replaces the one still waiting
  delete from ai_picks where user_id = k.user_id and status = 'waiting' and action = a and lower(title) = lower(t)
    and coalesce(run, '') = coalesce(trim(p_pick->>'run'), '');
  insert into ai_picks (user_id, key_id, from_label, action, kind, title, year, work_id, score, day, note, reason, run)
  values (k.user_id, k.id, k.label, a, kd, left(t, 200), left(nullif(p_pick->>'year', ''), 10), left(nullif(p_pick->>'work_id', ''), 80),
          sc, dy, left(nullif(trim(p_pick->>'note'), ''), 600), left(nullif(trim(p_pick->>'reason'), ''), 300), left(nullif(trim(p_pick->>'run'), ''), 60))
  returning id into pid;
  return jsonb_build_object('ok', true, 'id', pid, 'status', 'waiting', 'said', 'Sent. It waits in Print Run until they take it or let it go.');
end $$;
revoke all on function ai_send(text, jsonb) from public;
grant execute on function ai_send(text, jsonb) to anon, authenticated;

-- ---------- v62: a room's symbol ----------
-- One of the app's cut-out symbols (tools/symbols), on the room's pill in the Feed, its page
-- and its code. Anyone in the room can change it, like the colour; the function is the only
-- way to, and the list is Symbols.rooms in the app. A room with none gets one from its id.
alter table rooms add column if not exists symbol text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'rooms_symbol_ok') then
    alter table rooms add constraint rooms_symbol_ok check (symbol is null or symbol in
      ('disco','cloche','popcorn','couch','moon','ticket','cocktail','cup','ghost','cat','shark','flame',
       'note','reel','tome','pad','globe','mountain','heart','star','crown','skull','bolt','bulb')); end if;
end $$;
create or replace function set_room_symbol(p_room uuid, p_symbol text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_room not in (select my_room_ids()) then raise exception 'not in this room'; end if;
  update rooms set symbol = p_symbol where id = p_room;
end $$;
revoke all on function set_room_symbol(uuid, text) from public, anon;
grant execute on function set_room_symbol(uuid, text) to authenticated;

-- ---------- v63: renaming a room ----------
-- Whoever opened the room can rename it, as they can change its code. The name passes the
-- same checks a new room's does (rooms_name_clean), and everyone in it sees the new one.
create or replace function rename_room(p_room uuid, p_name text)
returns rooms language plpgsql security definer set search_path = public as $$
declare r rooms; n text := trim(coalesce(p_name, ''));
begin
  if not exists (select 1 from rooms where id = p_room and created_by = auth.uid()) then raise exception 'Only whoever opened the room can rename it.'; end if;
  if n = '' or char_length(n) > 40 then raise exception 'A room''s name is 1 to 40 letters.'; end if;
  if bad_name(n) then raise exception 'That name doesn''t go up here. Everyone in the room has to read it.'; end if;
  update rooms set name = n where id = p_room returning * into r;
  return r;
end $$;
revoke all on function rename_room(uuid, text) from public, anon;
grant execute on function rename_room(uuid, text) to authenticated;

-- ---------- v64: locks and brakes ----------
-- A pass over the whole backend after an audit. Nothing here changes what the app does for
-- someone using it as intended. It closes the ways round: a handle taken by writing the
-- row directly, a room code found by guessing, rows moved between rooms, text with no
-- upper size, writes with no upper rate, and anything someone who isn't signed in could
-- reach that they have no use for. Safe to re-run.

-- 1. A handle is held through the profile row too, not only through claim_handle. Both apps
-- write the row directly when someone first picks a name; before this, that skipped the
-- list of names that are taken, reserved or retired.
create or replace function profiles_handle_free() returns trigger
language plpgsql security definer set search_path = public as $$
declare holder uuid;
begin
  if new.handle is null or (tg_op = 'UPDATE' and new.handle is not distinct from old.handle) then return new; end if;
  select owner into holder from handles where handle = new.handle;
  if found and holder is distinct from new.id then raise exception 'that handle is taken'; end if;
  return new;
end $$;
create or replace function profiles_handle_keep() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.handle ~ '^[a-z0-9_]{2,24}$' then
    insert into handles (handle, owner) values (new.handle, new.id) on conflict (handle) do nothing;
  end if;
  return null;
end $$;
drop trigger if exists profiles_handle_free on profiles;
create trigger profiles_handle_free before insert or update of handle on profiles
  for each row execute function profiles_handle_free();
drop trigger if exists profiles_handle_keep on profiles;
create trigger profiles_handle_keep after insert or update of handle on profiles
  for each row execute function profiles_handle_keep();

-- 2. Rooms. Someone always holds the room: when whoever opened it leaves or deletes their
-- account, it passes to whoever has been in it longest, so it can still be renamed, given a
-- new code and kept in order.
create or replace function room_hand_on(p_room uuid) returns void
language sql security definer set search_path = public as $$
  update rooms r set created_by = (select m.user_id from room_members m where m.room_id = r.id order by m.joined_at, m.user_id limit 1)
  where r.id = p_room
    and (r.created_by is null or not exists (select 1 from room_members m where m.room_id = r.id and m.user_id = r.created_by))
    and exists (select 1 from room_members m where m.room_id = r.id);
$$;
revoke all on function room_hand_on(uuid) from public, anon, authenticated;
do $$ begin
  perform room_hand_on(id) from rooms r
   where created_by is null or not exists (select 1 from room_members m where m.room_id = r.id and m.user_id = r.created_by);
end $$;

create or replace function leave_room(p_room_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  delete from room_members where room_id = p_room_id and user_id = auth.uid();
  -- the last one out closes the room behind them; its clubs cascade with it
  delete from rooms r where r.id = p_room_id
    and not exists (select 1 from room_members m where m.room_id = r.id);
  perform room_hand_on(p_room_id);
end $$;

-- Looking a room up by its code, before you're in it. It used to answer anyone as often as
-- they asked, which made a code something to guess at. Now a wrong guess is counted: twenty
-- an hour for someone signed in (shared with joining), and for people who aren't signed in,
-- forty a minute between all of them. Over that it says nothing until the count falls.
alter table join_tries alter column user_id drop not null;
create index if not exists join_tries_at on join_tries (at);
create or replace function peek_room(p_code text)
returns table (name text, members int, logged bigint, handles text[], covers text[])
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); rid uuid; c text := upper(trim(coalesce(p_code, '')));
begin
  if c !~ '^[A-Z0-9]{4,16}$' then return; end if;
  if me is not null then
    if (select count(*) from join_tries t where t.user_id = me and t.at > now() - interval '1 hour') >= 20 then return; end if;
  elsif coalesce(auth.role(), '') <> 'service_role' then
    if (select count(*) from join_tries t where t.user_id is null and t.at > now() - interval '1 minute') >= 40 then return; end if;
  end if;
  select r.id into rid from rooms r where upper(r.code) = c limit 1;
  if rid is null then
    if coalesce(auth.role(), '') <> 'service_role' then
      insert into join_tries (user_id) values (me);
      delete from join_tries t where t.at < now() - interval '1 day';
    end if;
    return;
  end if;
  return query
  select r.name,
         (select count(*)::int from room_members m where m.room_id = r.id),
         (select count(*) from entries e
            where e.user_id in (select m.user_id from room_members m where m.room_id = r.id)
              and not e.part and not e.private),
         (select coalesce(array_agg(p.handle order by p.handle), '{}')
            from room_members m join profiles p on p.id = m.user_id where m.room_id = r.id),
         (select coalesce(array_agg(c2.cover), '{}') from (
            select w.cover from entries e join works w on w.id = e.work_id
            where e.user_id in (select m.user_id from room_members m where m.room_id = r.id)
              and not e.part and not e.private and coalesce(e.room_only, false) = false
              and w.cover like 'https://%'
            order by e.created_at desc limit 3) c2)
  from rooms r where r.id = rid;
end $$;
create index if not exists rooms_code_upper on rooms (upper(code));
create index if not exists rooms_code_lower on rooms (lower(code));
-- Rooms opened before codes had eight letters had six, which is few enough to guess at.
-- Each gets a new one, once: after this no code is shorter than eight, so it finds nothing
-- to do. Everyone stays in their room; only invites sent with an old code stop working.
-- A room named before the word filter can hold a name it wouldn't take today, and any
-- change to the row checks the name again. The name isn't what changes here, so that check
-- steps aside for this and comes straight back, the same as it was.
do $$
declare r record; c text;
begin
  if not exists (select 1 from rooms where char_length(code) < 8) then return; end if;
  alter table rooms drop constraint if exists rooms_name_clean;
  for r in select id from rooms where char_length(code) < 8 loop
    loop
      c := room_code();
      exit when not exists (select 1 from rooms where lower(code) = c);
    end loop;
    update rooms set code = c where id = r.id;
  end loop;
  alter table rooms add constraint rooms_name_clean check (not bad_name(name)) not valid;
end $$;

-- 3. Three tables neither app uses: room_invites, room_pins and room_activity, made ahead
-- of screens that were never built. They go, but only while they are empty: if any holds a
-- row, this stops and nothing in the file is applied.
do $$
declare t text; has boolean;
begin
  foreach t in array array['room_invites', 'room_pins', 'room_activity'] loop
    if to_regclass('public.' || t) is not null then
      execute format('select exists (select 1 from %I)', t) into has;
      if has then raise exception '% is not empty, so it stays', t; end if;
    end if;
  end loop;
end $$;
drop function if exists toggle_room_pin(uuid, uuid);
drop function if exists record_room_activity(uuid, text, uuid, jsonb);
drop table if exists room_invites, room_pins, room_activity;

-- The clubs tables go too. Every club was copied into a run when clubs became runs
-- (theme_lists.from_club says which), so this only goes ahead while that is true of every
-- club still here: one that never became a run stops the file.
do $$
declare lost int;
begin
  if to_regclass('public.clubs') is not null then
    execute 'select count(*) from clubs c where not exists (select 1 from theme_lists t where t.from_club = c.id)' into lost;
    if lost > 0 then raise exception '% club(s) never became a run, so clubs stays', lost; end if;
  end if;
end $$;
drop table if exists club_votes, club_members, clubs;


-- 4. The shared catalogue. Anyone signed in still adds titles and fills in what's missing,
-- but a title can't be hung under another one it isn't part of (that hides every log of it
-- from the Feed), and a part stays under what it was put under.
create or replace function works_keep_title() returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' then
    new.id := old.id; new.kind := old.kind;
    if coalesce(old.title, '') <> '' then new.title := old.title; end if;
    if old.parent_id is not null then new.parent_id := old.parent_id; end if;
  end if;
  -- a season's id starts with its show's, an episode's with its season's
  if new.parent_id is not null and not (length(new.id) > length(new.parent_id) and left(new.id, length(new.parent_id)) = new.parent_id) then
    new.parent_id := case when tg_op = 'UPDATE' then old.parent_id else null end;
  end if;
  return new;
end $$;
drop trigger if exists works_keep_title on works;
create trigger works_keep_title before insert or update on works for each row execute function works_keep_title();

-- whether a log is of a part is worked out here on every write, never taken from the app
drop trigger if exists entries_part_trg on entries;
create trigger entries_part_trg before insert or update on entries
  for each row execute function entries_mark_part();

-- 5. What you posted in a room stays in that room, and is yours to change only while
-- you're in it. Before, a row could be moved to a room you were never in.
drop policy if exists room_asks_own on room_asks;
create policy room_asks_own on room_asks for update to authenticated
  using (user_id = auth.uid() and room_id in (select my_room_ids()))
  with check (user_id = auth.uid() and room_id in (select my_room_ids()));
drop policy if exists room_ask_answers_own on room_ask_answers;
create policy room_ask_answers_own on room_ask_answers for update to authenticated
  using (user_id = auth.uid() and ask_id in (select id from room_asks where room_id in (select my_room_ids())))
  with check (user_id = auth.uid() and ask_id in (select id from room_asks where room_id in (select my_room_ids())));
drop policy if exists room_nights_cancel on room_nights;
create policy room_nights_cancel on room_nights for delete to authenticated
  using (created_by = auth.uid() and room_id in (select my_room_ids()));
drop policy if exists room_rounds_end on room_rounds;
create policy room_rounds_end on room_rounds for delete to authenticated
  using (created_by = auth.uid() and room_id in (select my_room_ids()));
drop policy if exists room_alongs_drop on room_alongs;
create policy room_alongs_drop on room_alongs for delete to authenticated
  using (created_by = auth.uid() and room_id in (select my_room_ids()));

-- 6. Blocking. Someone you've blocked can't follow you again. room_entries read a room's logs without looking
-- at blocks, and neither app has called it since entries got their own rules.
drop policy if exists follows_mine on follows;
create policy follows_mine on follows for all to authenticated
  using (follower = auth.uid()) with check (follower = auth.uid() and not apart_from(followee));
drop function if exists room_entries(uuid);

-- The daily Five Clues reminder went with the web app, and so did the morning edition, which
-- only ever went to people who had asked for that reminder.
drop function if exists morning_edition(int);
drop function if exists push_targets_clues(int);
drop table if exists clue_reminders;

-- 7. Notifications. How often one person may send is counted here, where a new sign-in or
-- another copy of the worker can't reset it: thirty in ten minutes, three hundred a day.
create table if not exists push_sends (
  user_id uuid not null,
  at timestamptz not null default now()
);
create index if not exists push_sends_user_at on push_sends (user_id, at);
alter table push_sends enable row level security;
create or replace function push_ok(p_sender uuid) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from push_sends where user_id = p_sender and at > now() - interval '10 minutes') >= 30
     or (select count(*) from push_sends where user_id = p_sender and at > now() - interval '1 day') >= 300 then return false; end if;
  insert into push_sends (user_id) values (p_sender);
  if random() < 0.02 then delete from push_sends where at < now() - interval '2 days'; end if;
  return true;
end $$;
revoke all on function push_ok(uuid) from public, anon, authenticated;
grant execute on function push_ok(uuid) to service_role;

-- A message straight to one person reaches them if they follow the sender, or the two share
-- a room that person hasn't muted. Before, muting a room didn't stop its members.
create or replace function push_targets_for(p_sender uuid, p_room uuid default null, p_user uuid default null, p_kind text default null)
returns table (endpoint text, p256dh text, auth text)
language sql security definer stable set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from push_subs s
  where s.user_id <> p_sender
    and not exists (select 1 from blocks b where (b.blocker = p_sender and b.blocked = s.user_id)
                                            or (b.blocker = s.user_id and b.blocked = p_sender))
    and (p_room is null or not exists (select 1 from room_notification_preferences np
          where np.room_id = p_room and np.user_id = s.user_id
            and (np.muted or (p_kind = 'activity' and not np.activity) or (p_kind = 'reminders' and not np.reminders))))
    and ((p_room is not null
          and exists (select 1 from room_members m where m.room_id = p_room and m.user_id = p_sender)
          and s.user_id in (select user_id from room_members where room_id = p_room))
      or (p_room is null and p_user is not null and s.user_id = p_user
          and (exists (select 1 from room_members a join room_members b on b.room_id = a.room_id
                        where a.user_id = p_sender and b.user_id = p_user
                          and not exists (select 1 from room_notification_preferences np
                                           where np.room_id = a.room_id and np.user_id = p_user and np.muted))
            or exists (select 1 from follows f where f.follower = p_user and f.followee = p_sender))));
$$;
revoke all on function push_targets_for(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function push_targets_for(uuid, uuid, uuid, text) to service_role;

-- one person's phones and browsers: the ten most recent are kept
create or replace function push_save(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into push_subs (endpoint, user_id, p256dh, auth) values (p_endpoint, auth.uid(), p_p256dh, p_auth)
  on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
  delete from push_subs s where s.user_id = auth.uid()
    and s.endpoint not in (select endpoint from push_subs where user_id = auth.uid() order by created_at desc limit 10);
end $$;
revoke all on function push_save(text, text, text) from public, anon;
grant execute on function push_save(text, text, text) to authenticated;
create or replace function push_subs_cap() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from push_subs where user_id = new.user_id) >= 10 then
    delete from push_subs s where s.user_id = new.user_id
      and s.endpoint in (select endpoint from push_subs where user_id = new.user_id order by created_at limit 1);
  end if;
  return new;
end $$;
drop trigger if exists push_subs_cap on push_subs;
create trigger push_subs_cap before insert on push_subs for each row execute function push_subs_cap();

-- 8. Deleting your account takes the last of it: a game round that quoted your review, the
-- count of codes you tried, anything your phone reported, and your address on the list.
-- Rooms you opened pass to whoever has been in them longest.
create or replace function delete_me() returns void
language plpgsql security definer set search_path = public, auth as $$
declare
  me uuid := auth.uid();
  was uuid[];
  r uuid;
begin
  if me is null then raise exception 'not signed in'; end if;

  select coalesce(array_agg(room_id), '{}') into was from room_members where user_id = me;
  delete from room_members where user_id = me;
  delete from rooms r where r.id = any(was)
    and not exists (select 1 from room_members m where m.room_id = r.id);
  foreach r in array was loop perform room_hand_on(r); end loop;

  delete from room_rounds where id in (select round_id from round_secrets where answer = me::text);
  delete from join_tries where user_id = me;
  delete from push_sends where user_id = me;
  delete from client_errors where user_id = me;
  delete from newsletter_web where lower(email) = (select lower(email) from auth.users where id = me);

  delete from auth.users where id = me;
end $$;
revoke all on function delete_me() from public, anon;
grant execute on function delete_me() to authenticated;

-- 9. An upper size on everything someone types or sends. Far above what either app writes,
-- so nobody meets one by using the app; they stop one account filling the database, and
-- the word filter being run over megabytes. NOT VALID: what's there already is left alone.
do $$
declare x record; def text; nm text;
begin
  for x in select * from (values
      ('entries', 'note', 10000), ('entries', 'context', 16000), ('entries', 'breakdown', 8000), ('entries', 'loved', 4000),
      ('profiles', 'bio', 1000), ('profiles', 'avatar', 4000), ('profiles', 'goals', 8000),
      ('handovers', 'note', 1000), ('nows', 'at', 200), ('rooms', 'name', 80),
      ('lists', 'name', 200), ('top_lists', 'name', 200),
      ('room_votes', 'game', 200), ('room_votes', 'choice', 400), ('daily_scores', 'game', 80),
      ('room_rounds', 'payload', 40000),
      ('room_nights', 'options', 4000), ('room_brackets', 'seeds', 4000),
      ('works', 'title', 500), ('works', 'creator', 500), ('works', 'year', 20), ('works', 'length', 80),
      ('works', 'meta', 60000), ('works', 'credits', 60000)
    ) as t(tbl, col, max)
  loop
    select case when c.data_type in ('text', 'character varying') then format('char_length(%I) <= %s', x.col, x.max)
                else format('pg_column_size(%I) <= %s', x.col, x.max) end
      into def from information_schema.columns c
     where c.table_schema = 'public' and c.table_name = x.tbl and c.column_name = x.col;
    nm := x.tbl || '_' || x.col || '_size';
    if def is not null and not exists (select 1 from pg_constraint where conname = nm) then
      execute format('alter table %I add constraint %I check (%I is null or %s) not valid', x.tbl, nm, x.col, def);
    end if;
  end loop;
end $$;

-- 10. An upper rate on the writes that reach other people. Well above what a person does;
-- a loop hits it in seconds. The message is what the app shows.
create or replace function slow_down() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int; who uuid;
begin
  execute format('select ($1).%I', tg_argv[0]) into who using new;
  if who is null then return new; end if;
  execute format('select count(*) from %I where %I = $1 and %I > now() - interval ''1 hour''', tg_table_name, tg_argv[0], tg_argv[1])
    into n using who;
  if n >= tg_argv[2]::int then raise exception 'That''s a lot at once. Give it a little while and try again.'; end if;
  return new;
end $$;
do $$
declare x record;
begin
  for x in select * from (values
      ('reports', 'reporter', 'created_at', 30), ('replies', 'user_id', 'created_at', 200),
      ('handovers', 'sender', 'created_at', 100), ('follows', 'follower', 'created_at', 300),
      ('room_asks', 'user_id', 'created_at', 60), ('theme_lists', 'owner', 'created_at', 60)
    ) as t(tbl, who, at, max)
  loop
    if (select count(*) from information_schema.columns c where c.table_schema = 'public' and c.table_name = x.tbl and c.column_name in (x.who, x.at)) = 2 then
      execute format('drop trigger if exists slow_down on %I', x.tbl);
      execute format('create trigger slow_down before insert on %I for each row execute function slow_down(%L, %L, %L)', x.tbl, x.who, x.at, x.max);
    end if;
  end loop;
end $$;

-- The two things someone who isn't signed in may write (a crash report, an address for the
-- newsletter) have a ceiling for everyone together, and crash reports are kept sixty days.
create or replace function anon_brake() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  execute format('select count(*) from %I where %I > now() - interval ''1 hour''', tg_table_name, tg_argv[0]) into n;
  if n >= tg_argv[1]::int then raise exception 'Try again later.'; end if;
  return new;
end $$;
create index if not exists client_errors_at on client_errors (at);
drop trigger if exists anon_brake on client_errors;
create trigger anon_brake before insert on client_errors for each row execute function anon_brake('at', '2000');
drop trigger if exists anon_brake on newsletter_web;
create trigger anon_brake before insert on newsletter_web for each row execute function anon_brake('created_at', '200');
delete from client_errors where at < now() - interval '60 days';

-- 11. The lookups nearly every rule makes, indexed. my_room_ids() runs for almost every row
-- the app reads, and room_members was only indexed from the room's side.
create index if not exists room_members_user on room_members (user_id);
create index if not exists replies_entry on replies (entry_id);
create index if not exists replies_user on replies (user_id);
create index if not exists follows_followee on follows (followee);
create index if not exists theme_list_saves_user on theme_list_saves (user_id);
create index if not exists theme_list_likes_user on theme_list_likes (user_id);
create index if not exists lists_owner on lists (owner);

-- ---------- v65: download everything ----------
-- Settings → Download everything: one object holding what the account gave the app, old web
-- app included. Only ever the caller's own: it takes no argument. Other people appear as
-- handles, where you follow, blocked or told them something, and nowhere else. The secrets
-- that work a phone's notifications and an AI key are left out; that they exist is not.
-- What others have reported about you isn't in it. Add a new table that holds something
-- people type or tap here as well as to delete_me().
create or replace function export_me() returns jsonb
language plpgsql security definer stable set search_path = public, auth as $$
declare me uuid := auth.uid(); out jsonb;
begin
  if me is null then raise exception 'not signed in'; end if;
  out := jsonb_build_object(
    'made_at', now(),
    'email', (select u.email from auth.users u where u.id = me),
    'profile', (select to_jsonb(p) from profiles p where p.id = me),
    'handles', (select coalesce(jsonb_agg(to_jsonb(h) - 'owner'), '[]') from handles h where h.owner = me),
    'entries', (select coalesce(jsonb_agg(to_jsonb(e) - 'user_id' || jsonb_build_object('title', w.title, 'kind', w.kind, 'year', w.year) order by e.rated_on, e.created_at), '[]')
                  from entries e join works w on w.id = e.work_id where e.user_id = me),
    'episodes_watched', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id' || jsonb_build_object('title', w.title) order by x.seen_on), '[]')
                  from seen x join works w on w.id = x.work_id where x.user_id = me),
    'on_the_go', (select coalesce(jsonb_agg(to_jsonb(n) - 'user_id' || jsonb_build_object('title', w.title)), '[]')
                  from nows n join works w on w.id = n.work_id where n.user_id = me),
    'lists', (select coalesce(jsonb_agg(jsonb_build_object('name', l.name, 'created_at', l.created_at, 'items',
                  (select coalesce(jsonb_agg(to_jsonb(i) - 'list_id' || jsonb_build_object('title', w.title) order by i.position nulls last, i.added_at), '[]')
                     from list_items i join works w on w.id = i.work_id where i.list_id = l.id))), '[]') from lists l where l.owner = me),
    'ranked', (select coalesce(jsonb_agg(jsonb_build_object('name', t.name, 'items',
                  (select coalesce(jsonb_agg(to_jsonb(i) - 'top_list_id' || jsonb_build_object('title', w.title) order by i.rank), '[]')
                     from top_list_items i join works w on w.id = i.work_id where i.top_list_id = t.id))), '[]') from top_lists t where t.owner = me),
    'runs', (select coalesce(jsonb_agg(to_jsonb(t) - 'owner' || jsonb_build_object('items',
                  (select coalesce(jsonb_agg(to_jsonb(i) - 'list_id' - 'added_by' || jsonb_build_object('title', w.title) order by i.position nulls last, i.added_at), '[]')
                     from theme_list_items i join works w on w.id = i.work_id where i.list_id = t.id))), '[]') from theme_lists t where t.owner = me))
  || jsonb_build_object(
    'added_to_other_runs', (select coalesce(jsonb_agg(jsonb_build_object('run', t.title, 'title', w.title, 'work_id', i.work_id, 'added_at', i.added_at)), '[]')
                  from theme_list_items i join theme_lists t on t.id = i.list_id join works w on w.id = i.work_id where i.added_by = me and t.owner <> me),
    'runs_liked', (select coalesce(jsonb_agg(jsonb_build_object('run', t.title, 'at', x.created_at)), '[]') from theme_list_likes x join theme_lists t on t.id = x.list_id where x.user_id = me),
    'runs_saved', (select coalesce(jsonb_agg(jsonb_build_object('run', t.title, 'at', x.created_at)), '[]') from theme_list_saves x join theme_lists t on t.id = x.list_id where x.user_id = me),
    'reactions', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from reactions x where x.user_id = me),
    'replies', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from replies x where x.user_id = me),
    'following', (select coalesce(jsonb_agg(jsonb_build_object('handle', p.handle, 'since', f.created_at)), '[]') from follows f join profiles p on p.id = f.followee where f.follower = me),
    'followers', (select coalesce(jsonb_agg(jsonb_build_object('handle', p.handle, 'since', f.created_at)), '[]') from follows f join profiles p on p.id = f.follower where f.followee = me),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('handle', p.handle, 'since', b.created_at)), '[]') from blocks b join profiles p on p.id = b.blocked where b.blocker = me),
    'told_someone', (select coalesce(jsonb_agg(jsonb_build_object('from', a.handle, 'to', z.handle, 'title', w.title, 'work_id', h.work_id, 'note', h.note, 'at', h.created_at, 'accepted', h.accepted)), '[]')
                  from handovers h join profiles a on a.id = h.sender join profiles z on z.id = h.recipient join works w on w.id = h.work_id where me in (h.sender, h.recipient)),
    'rooms', (select coalesce(jsonb_agg(jsonb_build_object('name', r.name, 'joined_at', m.joined_at, 'you_opened_it', r.created_by is not distinct from me, 'shares_up_next', m.share_next)), '[]')
                  from room_members m join rooms r on r.id = m.room_id where m.user_id = me),
    'reports_you_sent', (select coalesce(jsonb_agg(jsonb_build_object('reason', x.reason, 'note', x.note, 'at', x.created_at)), '[]') from reports x where x.reporter = me),
    'notifications', (select coalesce(jsonb_agg(jsonb_build_object('kind', case when x.endpoint like 'apns:%' then 'iPhone' else 'browser' end, 'since', x.created_at)), '[]') from push_subs x where x.user_id = me),
    'ai_keys', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id' - 'key_hash'), '[]') from ai_keys x where x.user_id = me),
    'ai_picks', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from ai_picks x where x.user_id = me),
    'newsletter', exists (select 1 from newsletter x where x.user_id = me)
                  or exists (select 1 from newsletter_web x join auth.users u on lower(u.email) = lower(x.email) where u.id = me),
    'from_the_old_web_version', jsonb_build_object(
      'content_warnings', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from work_warnings x where x.user_id = me),
      'episode_alerts', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from episode_alerts x where x.user_id = me),
      'game_scores', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from daily_scores x where x.user_id = me),
      'game_answers', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from round_answers x where x.user_id = me),
      'weekly_answers', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from room_answers x where x.user_id = me),
      'votes', (select coalesce(jsonb_agg(to_jsonb(x) - 'voter'), '[]') from room_votes x where x.voter = me),
      'asks', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from room_asks x where x.user_id = me),
      'ask_answers', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from room_ask_answers x where x.user_id = me),
      'read_along_progress', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from along_progress x where x.user_id = me),
      'read_along_notes', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from along_notes x where x.user_id = me),
      'room_notification_settings', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from room_notification_preferences x where x.user_id = me),
      'error_reports', (select coalesce(jsonb_agg(to_jsonb(x) - 'user_id'), '[]') from client_errors x where x.user_id = me)));
  return out;
end $$;
revoke all on function export_me() from public, anon;
grant execute on function export_me() to authenticated;

-- 12. Who may reach what, set last so it holds whatever came before it in this file.
-- Someone who isn't signed in gets the two inserts above and the functions listed here, and
-- nothing else: no row of any table, no other function to call. Row level security was
-- already keeping them out; this is the second lock on the same door. Someone signed in
-- keeps exactly what they had, less the rights no app uses (truncate, references, trigger).
do $$
declare f record; had_user boolean; had_service boolean;
begin
  revoke all on all tables in schema public from anon;
  -- reading stays allowed at this level and is answered by the rules above (which give them
  -- no rows), so a page that looks before sign-in gets an empty answer, as it always has
  grant select on all tables in schema public to anon;
  revoke all on all sequences in schema public from anon;
  revoke truncate, references, trigger on all tables in schema public from authenticated;
  for f in select p.oid::regprocedure as sig, p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prokind in ('f', 'p')
              and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
              -- another app keeps its own tables and functions in this database (sc_...). They
              -- aren't this file's to change
              and p.proname !~ '^_?sc_'
  loop
    had_user := has_function_privilege('authenticated', f.oid, 'execute');
    had_service := has_function_privilege('service_role', f.oid, 'execute');
    execute format('revoke all on function %s from public, anon', f.sig);
    if had_user then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if had_service then execute format('grant execute on function %s to service_role', f.sig); end if;
  end loop;
end $$;
grant insert on client_errors, newsletter_web to anon;
grant execute on function peek_room(text), peek_stack(uuid), public_profile(text), ai_read(text), ai_send(text, jsonb),
  bad_word(text), bare_text(text), flat_text(text) to anon;

-- Another app shares this database: its tables and functions start sc_ and are made
-- somewhere else. It has no sign-in, so it calls its functions as someone who isn't signed
-- in. The first run of the block above closed those too; this opens them again and leaves
-- the helpers (_sc_...) as they were. Nothing of that app's is changed from here on, and
-- what is added to the database later starts as Supabase starts it, so that app's next
-- change isn't closed by this one. This file's own additions are closed by the block above,
-- which runs last on every deploy.
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname ~ '^sc_'
  loop
    execute format('grant execute on function %s to anon, authenticated', f.sig);
  end loop;
end $$;
alter default privileges in schema public grant all on tables to anon;
alter default privileges in schema public grant all on sequences to anon;
alter default privileges in schema public grant execute on functions to anon;
revoke all on push_sends from anon, authenticated;

-- ---------- v66: what a room wants to watch ----------
-- Up next is private: lists and list_items answer only their owner. This is the one way round
-- that, and each person opens it for themselves, one room at a time. It gives back titles on
-- two or more of the sharers' lists, never one that's on a single list, and only to someone
-- who shares theirs too. Leaving a room takes the row, and the yes, with it.
alter table room_members add column if not exists share_next boolean not null default false;
create or replace function set_share_next(p_room uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  update room_members set share_next = coalesce(p_on, false) where room_id = p_room and user_id = auth.uid();
  if not found then raise exception 'not in this room'; end if;
end $$;
revoke all on function set_share_next(uuid, boolean) from public, anon;
grant execute on function set_share_next(uuid, boolean) to authenticated;

create or replace function room_wants(p_room uuid)
returns jsonb language plpgsql security definer stable set search_path = public as $$
declare sharing boolean; them uuid[]; wants jsonb := '[]';
begin
  select m.share_next into sharing from room_members m where m.room_id = p_room and m.user_id = auth.uid();
  if not found then raise exception 'not in this room'; end if;
  select coalesce(array_agg(m.user_id order by m.joined_at, m.user_id), '{}') into them
    from room_members m where m.room_id = p_room and m.share_next and not apart_from(m.user_id);
  if sharing then
    -- each person's Up next is their oldest list, as the app reads it
    with shelf as (select distinct on (l.owner) l.id, l.owner from lists l where l.owner = any(them) order by l.owner, l.created_at, l.id),
    picked as (select i.work_id, array_agg(s.owner) as who, max(i.added_at) as at
                 from list_items i join shelf s on s.id = i.list_id
                group by i.work_id having count(*) >= 2
                order by count(*) desc, max(i.added_at) desc limit 20)
    select coalesce(jsonb_agg(jsonb_build_object('work_id', p.work_id, 'who', p.who, 'work', to_jsonb(w))
                              order by cardinality(p.who) desc, p.at desc), '[]')
      into wants from picked p join works w on w.id = p.work_id;
  end if;
  return jsonb_build_object('on', sharing, 'sharers', to_jsonb(them), 'wants', wants);
end $$;
revoke all on function room_wants(uuid) from public, anon;
grant execute on function room_wants(uuid) to authenticated;

-- ---------- v67: what the second audit found ----------
-- Safe to re-run. Every check is NOT VALID: rows already here are put right by the updates
-- beside them, and a save is what gets checked.

-- 1. A number too big for a phone to hold. The app reads these columns as it finds them, so
-- they hold nothing it can't.
create or replace function sane_json(j jsonb) returns boolean language sql immutable as $$
  select j is null or not jsonb_path_exists(j, '$.** ? (@.type() == "number" && (@ > 1000000000000 || @ < -1000000000000))')
$$;
revoke all on function sane_json(jsonb) from public, anon;
grant execute on function sane_json(jsonb) to authenticated, service_role;
update works set meta = case when sane_json(meta) then meta end, credits = case when sane_json(credits) then credits end
 where not sane_json(meta) or not sane_json(credits);
update entries set context = case when sane_json(context) then context end, breakdown = case when sane_json(breakdown) then breakdown end
 where not sane_json(context) or not sane_json(breakdown);
do $$
declare x record;
begin
  for x in select * from (values ('works', 'meta'), ('works', 'credits'), ('entries', 'context'), ('entries', 'breakdown'),
                                 ('profiles', 'goals'), ('profiles', 'avatar'), ('profiles', 'covers')) as t(tbl, col) loop
    if not exists (select 1 from pg_constraint where conname = x.tbl || '_' || x.col || '_sane') then
      execute format('alter table %I add constraint %I check (sane_json(%I)) not valid', x.tbl, x.tbl || '_' || x.col || '_sane', x.col);
    end if;
  end loop;
  -- where you're up to is read by your rooms, so it's held to the same rule as a note
  if not exists (select 1 from pg_constraint where conname = 'nows_at_clean') then
    alter table nows add constraint nows_at_clean check (not bad_word(at)) not valid;
  end if;
end $$;

-- 2. The shared catalogue. Only a season or an episode sits under something, and only under
-- its own show or season. What a title is called is looked up at its source by the worker
-- (works_to_check, work_checked); once it has been, only the worker changes it.
create or replace function is_part_of(id text, parent text) returns boolean language sql immutable as $$
  select coalesce((parent ~ '^tv:[0-9]+$' and id ~ ('^' || parent || ':s[0-9]+(e[0-9]+)?$'))
               or (parent ~ '^tv:[0-9]+:s[0-9]+$' and id ~ ('^' || parent || 'e[0-9]+$')), false)
$$;
revoke all on function is_part_of(text, text) from public, anon;
grant execute on function is_part_of(text, text) to authenticated, service_role;
alter table works add column if not exists checked boolean not null default false;
alter table works add column if not exists checked_at timestamptz;
-- which of its details the source gave: only those are held, so a gap can still be filled in
alter table works add column if not exists known text[] not null default '{}';
create index if not exists works_unchecked_idx on works (checked_at nulls first) where not checked;

create or replace function works_keep_title() returns trigger language plpgsql as $$
declare looked boolean := coalesce(current_setting('app.checking', true), '') = 'on';
begin
  if tg_op = 'UPDATE' then
    new.id := old.id; new.kind := old.kind;
    if not looked then
      new.checked := old.checked; new.checked_at := old.checked_at; new.known := old.known;
      if coalesce(old.title, '') <> '' then new.title := old.title; end if;
      if old.checked then
        if 'year' = any(old.known) then new.year := old.year; end if;
        if 'cover' = any(old.known) then new.cover := old.cover; end if;
        if 'creator' = any(old.known) then new.creator := old.creator; end if;
      end if;
    end if;
    if is_part_of(old.id, old.parent_id) then new.parent_id := old.parent_id; end if;
  elsif not looked then
    new.checked := false; new.checked_at := null; new.known := '{}';
  end if;
  if new.parent_id is not null and not is_part_of(new.id, new.parent_id) then new.parent_id := null; end if;
  return new;
end $$;
-- anything put under what it isn't part of comes out, and its logs count again
update works set parent_id = null where parent_id is not null and not is_part_of(id, parent_id);
update entries e set part = false from works w where w.id = e.work_id and e.part and w.parent_id is null;

-- the next few titles to look up: ones never looked at, then ones still to come out, whose
-- names and posters change
create or replace function works_to_check(p_max int default 20) returns table (id text, kind text)
language sql security definer stable set search_path = public as $$
  select w.id, w.kind from works w
   where w.id ~ '^(film:[0-9]{1,10}|tv:[0-9]{1,10}(:s[0-9]{1,4}(e[0-9]{1,5})?)?|book:OL[0-9]{1,12}W|game:[0-9]{1,10})$'
     and ((not w.checked and (w.checked_at is null or w.checked_at < now() - interval '3 days'))
       or (w.checked and w.checked_at < now() - interval '7 days' and w.release > to_char(now() - interval '14 days', 'YYYY-MM-DD')))
   order by w.checked, w.checked_at nulls first, (w.parent_id is not null), w.updated_at desc
   limit least(greatest(p_max, 1), 40)
$$;
revoke all on function works_to_check(int) from public, anon, authenticated;
grant execute on function works_to_check(int) to service_role;

-- what the source says. Nothing in p_title means it couldn't be found, or didn't answer: it's
-- asked again later, so it can't hold up the rest. A cover from before the rule about where they
-- come from (works_cover_source) goes, or nothing about the title could be saved
create or replace function work_checked(p_id text, p_title text default null, p_year text default null, p_cover text default null, p_creator text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform set_config('app.checking', 'on', true);
  if coalesce(p_title, '') = '' then
    update works set checked_at = now(), cover = case when cover ~ '^https://(image\.tmdb\.org|images\.igdb\.com|covers\.openlibrary\.org)/' then cover end where id = p_id;
  else
    update works set title = left(p_title, 500), year = coalesce(nullif(p_year, ''), year), cover = coalesce(nullif(p_cover, ''), case when cover ~ '^https://(image\.tmdb\.org|images\.igdb\.com|covers\.openlibrary\.org)/' then cover end),
      creator = case when coalesce(p_creator, '') <> '' then left(p_creator, 500) when bad_word(creator) then '' else creator end,
      known = array['title'] || case when p_year <> '' then array['year'] else '{}' end || case when p_cover <> '' then array['cover'] else '{}' end
        || case when p_creator <> '' then array['creator'] else '{}' end,
      checked = true, checked_at = now() where id = p_id;
  end if;
  perform set_config('app.checking', '', true);
end $$;
-- the ones done before it was written down what the source gave are done again
do $$ begin
  perform set_config('app.checking', 'on', true);
  update works set checked = false, checked_at = null where checked and known = '{}';
  perform set_config('app.checking', '', true);
end $$;
revoke all on function work_checked(text, text, text, text, text) from public, anon, authenticated;
grant execute on function work_checked(text, text, text, text, text) to service_role;

-- 3. A report keeps a copy of what it's about, so taking the post down doesn't take the report
-- with it. It still goes if the person it's about closes their account.
alter table reports add column if not exists copy jsonb;
create or replace function reports_keep_copy() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then return new; end if;
  new.copy := null;
  if new.about_entry is not null then
    select jsonb_strip_nulls(jsonb_build_object('post_by', p.handle, 'title', w.title, 'stars', e.score / 2.0, 'note', e.note, 'loved', to_jsonb(e.loved), 'context', e.context)),
           coalesce(new.about_user, e.user_id)
      into new.copy, new.about_user from entries e join profiles p on p.id = e.user_id join works w on w.id = e.work_id where e.id = new.about_entry;
  elsif new.about_list is not null then
    select jsonb_strip_nulls(jsonb_build_object('run_by', p.handle, 'title', l.title, 'note', l.note)), coalesce(new.about_user, l.owner)
      into new.copy, new.about_user from theme_lists l join profiles p on p.id = l.owner where l.id = new.about_list;
  elsif new.about_answer is not null then
    select jsonb_strip_nulls(jsonb_build_object('answer', to_jsonb(a) - 'id')), coalesce(new.about_user, a.user_id)
      into new.copy, new.about_user from round_answers a where a.id = new.about_answer;
  end if;
  if new.about_user is not null then
    new.copy := coalesce(new.copy, '{}') || (select jsonb_strip_nulls(jsonb_build_object('about', p.handle, 'bio', p.bio)) from profiles p where p.id = new.about_user);
  end if;
  return new;
end $$;
drop trigger if exists reports_keep_copy on reports;
create trigger reports_keep_copy before insert on reports for each row execute function reports_keep_copy();
update reports r set copy = jsonb_strip_nulls(jsonb_build_object('note', e.note, 'stars', e.score / 2.0)), about_user = coalesce(r.about_user, e.user_id)
  from entries e where e.id = r.about_entry and r.copy is null;
update reports r set copy = jsonb_strip_nulls(jsonb_build_object('title', l.title, 'note', l.note)), about_user = coalesce(r.about_user, l.owner)
  from theme_lists l where l.id = r.about_list and r.copy is null;
do $$
declare x record;
begin
  for x in select c.conname, a.attname, c.confrelid::regclass as ref from pg_constraint c
             join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
            where c.conrelid = 'reports'::regclass and c.contype = 'f' and c.confdeltype = 'c'
              and a.attname in ('about_entry', 'about_list', 'about_answer') loop
    execute format('alter table reports drop constraint %I', x.conname);
    execute format('alter table reports add constraint %I foreign key (%I) references %s on delete set null', x.conname, x.attname, x.ref);
  end loop;
end $$;

-- 4. Handles. You can see that a name is taken, and whose it is now. Whose it used to be is
-- theirs to know.
drop policy if exists handles_read on handles;
create policy handles_read on handles for select to authenticated
  using (owner is null or owner = auth.uid()
    or exists (select 1 from profiles p where p.id = handles.owner and p.handle = handles.handle));

-- 5. Blocking covers your order in Ranked, and who follows whom is between the two of them.
drop policy if exists top_read on top_lists;
create policy top_read on top_lists for select to authenticated
  using (owner = auth.uid() or (shares_room(owner) and not apart_from(owner)));
drop policy if exists topi_read on top_list_items;
create policy topi_read on top_list_items for select to authenticated
  using (top_list_id in (select id from top_lists where owner = auth.uid() or (shares_room(owner) and not apart_from(owner))));
drop policy if exists follows_read on follows;
create policy follows_read on follows for select to authenticated
  using (follower = auth.uid() or followee = auth.uid());

-- 6. When something was added is the database's to say, not the phone's: the feeds are sorted
-- by it and the upper rates count by it.
create or replace function stamp_time() returns trigger language plpgsql as $$
declare col text; was jsonb; is_ jsonb;
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  is_ := '{}';
  foreach col in array tg_argv loop
    if tg_op = 'INSERT' then is_ := is_ || jsonb_build_object(col, now());
    else
      was := to_jsonb(old);
      -- "last changed" moves to now when a save moves it; "added" never moves
      is_ := is_ || jsonb_build_object(col, case when col = 'updated_at' and to_jsonb(new) -> col is distinct from was -> col then to_jsonb(now()) else was -> col end);
    end if;
  end loop;
  return jsonb_populate_record(new, is_);
end $$;
do $$
declare x record;
begin
  for x in select * from (values ('entries', 'created_at', null), ('replies', 'created_at', null), ('reactions', 'created_at', null),
      ('handovers', 'created_at', null), ('follows', 'created_at', null), ('reports', 'created_at', null), ('list_items', 'added_at', null),
      ('theme_list_items', 'added_at', null), ('theme_lists', 'created_at', 'updated_at'),
      ('lists', 'created_at', null), ('works', 'updated_at', null)) as t(tbl, a, b) loop
    if exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = x.tbl and c.column_name = x.a) then
      execute format('drop trigger if exists a_stamp_time on %I', x.tbl);
      execute format('create trigger a_stamp_time before insert or update on %I for each row execute function stamp_time(%L%s)',
        x.tbl, x.a, case when x.b is null then '' else ', ' || quote_literal(x.b) end);
    end if;
  end loop;
end $$;
update entries set created_at = now() where created_at > now() + interval '1 day';
update theme_lists set updated_at = now() where updated_at > now() + interval '1 day';

-- public logs reach people you've never met, so they have an upper rate as well. What you
-- bring in from another app isn't in that feed and isn't counted. Opening up one that was kept
-- to yourself or your rooms counts as well; one that's already there and sent again doesn't
create or replace function public_brake() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.room_only or new.private or new.part or new.context ? 'imported' then return new; end if;
  if tg_op = 'UPDATE' then
    if not (old.room_only or old.private or old.part or coalesce(old.context ? 'imported', false)) or old.created_at < now() - interval '1 day' then return new; end if;
  elsif exists (select 1 from entries e where e.id = new.id and e.user_id = new.user_id) then return new; end if;
  if (select count(*) from entries e where e.user_id = new.user_id and e.created_at > now() - interval '1 hour'
        and not e.room_only and not e.private and not e.part and not coalesce(e.context ? 'imported', false)) >= 150 then
    raise exception 'That''s a lot at once. Give it a little while and try again.';
  end if;
  return new;
end $$;
drop trigger if exists public_brake on entries;
create trigger public_brake before insert or update on entries for each row execute function public_brake();
-- Everyone asks for the newest public logs, which nothing was indexed for
create index if not exists entries_created_idx on entries (created_at desc);

-- Settings' "Show my older logs to everyone": your own logs that were for your rooms. "Just me"
-- stays with you. One with a word that wouldn't be let up today is left as it was, so it can't
-- stop the rest. Gives back how many were opened
create or replace function open_my_logs() returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  update entries set room_only = false
   where user_id = auth.uid() and room_only and not private
     and not coalesce(bad_word(note), false) and not coalesce(bad_word(context->>'line'), false);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function open_my_logs() from public, anon;
grant execute on function open_my_logs() to authenticated;

-- 7. What a room wants to watch. A title counts from the day after someone adds it, and each
-- person's newest two hundred count, so filling a list to see what comes back is slow going.
create or replace function room_wants(p_room uuid)
returns jsonb language plpgsql security definer stable set search_path = public as $$
declare sharing boolean; them uuid[]; wants jsonb := '[]';
begin
  select m.share_next into sharing from room_members m where m.room_id = p_room and m.user_id = auth.uid();
  if not found then raise exception 'not in this room'; end if;
  select coalesce(array_agg(m.user_id order by m.joined_at, m.user_id), '{}') into them
    from room_members m where m.room_id = p_room and m.share_next and not apart_from(m.user_id);
  if sharing then
    -- each person's Up next is their oldest list, as the app reads it
    with shelf as (select distinct on (l.owner) l.id, l.owner from lists l where l.owner = any(them) order by l.owner, l.created_at, l.id),
    newest as (select i.work_id, i.added_at, s.owner, row_number() over (partition by s.owner order by i.added_at desc, i.work_id) as n
                 from list_items i join shelf s on s.id = i.list_id),
    picked as (select n.work_id, array_agg(n.owner) as who, max(n.added_at) as at
                 from newest n where n.n <= 200 and n.added_at < now() - interval '1 day'
                group by n.work_id having count(*) >= 2
                order by count(*) desc, max(n.added_at) desc limit 20)
    select coalesce(jsonb_agg(jsonb_build_object('work_id', p.work_id, 'who', p.who, 'work', to_jsonb(w))
                              order by cardinality(p.who) desc, p.at desc), '[]')
      into wants from picked p join works w on w.id = p.work_id;
  end if;
  return jsonb_build_object('on', sharing, 'sharers', to_jsonb(them), 'wants', wants);
end $$;
revoke all on function room_wants(uuid) from public, anon;
grant execute on function room_wants(uuid) to authenticated;
revoke all on function reports_keep_copy() from public, anon, authenticated;
revoke all on function stamp_time() from public, anon, authenticated;
revoke all on function public_brake() from public, anon, authenticated;
