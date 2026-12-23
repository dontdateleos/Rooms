-- A read-only look at the live database's shape, run by hand from the Actions tab
-- ("Audit the backend"). It prints names and settings only, never a row of anyone's data.
\pset pager off
\pset border 1
\echo '== 1. tables in public without row level security (should be none)'
select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity order by 1;
\echo '== 2. tables with RLS on and no policy (closed to the apps; fine if only functions use them)'
select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
   and not exists (select 1 from pg_policy p where p.polrelid = c.oid) order by 1;
\echo '== 3. policies open to everyone (true) or to people who are not signed in'
select tablename, policyname, cmd, roles::text, left(coalesce(qual, ''), 60) as using_, left(coalesce(with_check, ''), 60) as check_
  from pg_policies where schemaname = 'public'
   and (qual = 'true' or with_check = 'true' or 'anon' = any(roles) or 'public' = any(roles)) order by 1, 2;
\echo '== 4. what someone who is not signed in may do to tables'
select table_name, string_agg(privilege_type, ',' order by privilege_type) as may
  from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon' group by 1 order by 1;
\echo '== 5. functions someone who is not signed in may call'
select p.proname, pg_get_function_identity_arguments(p.oid) as args, p.prosecdef as definer
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') order by 1;
\echo '== 6. definer functions with no search_path set (should be none)'
select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prosecdef
   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%') order by 1;
\echo '== 7. views that run as their owner (should be none)'
select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('v', 'm')
   and not coalesce((select true from unnest(coalesce(c.reloptions, '{}')) o where o = 'security_invoker=true'), false) order by 1;
\echo '== 8. every table and function, to compare with schema.sql'
select 'table ' || c.relname as thing,
       case when s.n_live_tup = 0 then 'empty' when s.n_live_tup < 100 then 'a few' else 'in use' end as rows
  from pg_class c join pg_namespace n on n.oid = c.relnamespace left join pg_stat_user_tables s on s.relid = c.oid
 where n.nspname = 'public' and c.relkind = 'r'
union all
select 'function ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', ''
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
 order by 1;
\echo '== 8b. room codes by length (the short ones are from before codes were made longer)'
select length(code) as letters, count(*) as rooms from rooms group by 1 order by 1;
\echo '== 8c. rooms nobody holds (should be none)'
select count(*) from rooms r where created_by is null or not exists (select 1 from room_members m where m.room_id = r.id and m.user_id = r.created_by);
\echo '== 8d. the other app in this database (sc_): who may call what'
select p.proname, p.prosecdef as definer, has_function_privilege('anon', p.oid, 'execute') as anyone, has_function_privilege('authenticated', p.oid, 'execute') as signed_in
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname ~ '^_?sc_' order by 1;
\echo '== 9. storage buckets and whether they are public'
select id, public from storage.buckets order by 1;
\echo '== 10. tables sent over realtime'
select tablename from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' order by 1;
\echo '== 11. extensions'
select extname, extversion from pg_extension order by 1;
\echo '== 13. exact rows in the six tables up for removal, and whether each club already lives on as a run'
select 'clubs' as t, count(*) from clubs union all select 'club_members', count(*) from club_members union all select 'club_votes', count(*) from club_votes
union all select 'room_invites', count(*) from room_invites union all select 'room_pins', count(*) from room_pins union all select 'room_activity', count(*) from room_activity;
select count(*) as clubs, count(*) filter (where exists (select 1 from theme_lists t where t.from_club = c.id)) as kept_as_a_run,
       count(*) filter (where cardinality(c.items) = 0) as with_nothing_in_them, min(c.created_at)::date as oldest, max(c.created_at)::date as newest from clubs c;
