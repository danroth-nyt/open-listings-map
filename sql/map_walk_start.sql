-- ============================================================
-- Start point for the walking route links in Google Maps.
--
-- The map's route panel can open the selected walk in Google Maps
-- starting from a saved place (for example home). The address is
-- private, so it lives only in this table, never in the repo or in
-- the deployed site. The enrich schema stays closed to the API; the
-- function below is the only way in, and only signed-in users (role
-- "authenticated") can call it. With no active row, the map shows the
-- stops-only link as before.
--
-- Run once in the Supabase SQL editor. Safe to re-run.
-- Set your own start (run separately, not committed):
--   insert into enrich.walk_start (start_id, label, address)
--   values ('home', 'Home', '<your street address>')
--   on conflict (start_id) do update
--     set address = excluded.address, label = excluded.label, active = true;
-- Turn it off:
--   update enrich.walk_start set active = false where start_id = 'home';
-- Roll back with:
--   drop function if exists public.map_walk_start();
--   drop table if exists enrich.walk_start;
-- ============================================================

create table if not exists enrich.walk_start (
    start_id   text primary key,
    label      text not null,
    address    text not null,
    active     boolean not null default true,
    created_at timestamptz not null default now()
);
alter table enrich.walk_start enable row level security;

create or replace function public.map_walk_start()
returns table (start_id text, label text, address text)
language sql
stable
security definer
set search_path = ''
as $$
    select s.start_id, s.label, s.address
    from enrich.walk_start s
    where s.active
    order by s.created_at
    limit 1
$$;

revoke all on function public.map_walk_start() from public;
revoke all on function public.map_walk_start() from anon;
grant execute on function public.map_walk_start() to authenticated;

notify pgrst, 'reload schema';
