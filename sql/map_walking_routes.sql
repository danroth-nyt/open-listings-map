-- ============================================================
-- Walking routes for the map: an ordered list of stops that mixes
-- open listings worth previewing with target buildings (no listing)
-- where you can introduce yourself to the super or owner.
--
-- Routes and stops live in the enrich schema, which stays closed to
-- the API. The map reads them through public.map_walking_routes(),
-- which only signed-in users (role "authenticated") can call, the
-- same rule as map_building_details() and map_target_buildings().
--
-- Building details (owner, agent, last deed, permits, violations) and
-- the units listed right now at a listing stop are looked up live, so
-- a stop's popup stays current as the feeds and city data refresh.
-- The "why" notes are written by hand when a route is made.
--
-- Additive and safe to re-run. Roll back with:
--   drop function if exists public.map_walking_routes();
--   drop table if exists enrich.walk_route_stops;
--   drop table if exists enrich.walk_routes;
-- ============================================================

create table if not exists enrich.walk_routes (
    route_id    text primary key,
    name        text not null,
    zip         text,
    color       text not null default '#E65100',
    start_note  text,
    end_note    text,
    summary     text,
    active      boolean not null default true,
    created_at  timestamptz not null default now()
);

create table if not exists enrich.walk_route_stops (
    route_id  text not null references enrich.walk_routes (route_id) on delete cascade,
    stop_no   int  not null,
    kind      text not null check (kind in ('listing', 'target')),
    bbl       text not null,
    label     text not null,
    why       text not null,
    primary key (route_id, stop_no)
);

alter table enrich.walk_routes enable row level security;
alter table enrich.walk_route_stops enable row level security;
revoke all on enrich.walk_routes, enrich.walk_route_stops from anon, authenticated;

create or replace function public.map_walking_routes()
returns table (
    route_id            text,
    route_name          text,
    zip                 text,
    color               text,
    start_note          text,
    end_note            text,
    summary             text,
    stop_no             int,
    kind                text,
    bbl                 text,
    label               text,
    why                 text,
    latitude            double precision,
    longitude           double precision,
    units               int,
    building_class      text,
    owner_company       text,
    owner_buildings     bigint,
    managing_agent      text,
    last_deed_recorded  date,
    last_deed_amount    numeric,
    last_deed_buyers    text,
    reno_permits_12m    bigint,
    reno_last           date,
    open_violations     int,
    open_class_c        int,
    open_units          int,
    open_units_summary  text
)
language sql
stable
security definer
set search_path = ''
as $$
    with latest as (
        select v.source_name, max(v.filename_date) as d
        from marts.unified_listings_vw v
        group by v.source_name
    ),
    cur as (
        select v.*, lb.bbl
        from marts.unified_listings_vw v
        join latest l on l.source_name = v.source_name and l.d = v.filename_date
        join enrich.listing_buildings lb
          on lb.listing_addr = upper(regexp_replace(regexp_replace(trim(v.address),
                 ',?\s*\d{5}$', ''), '\s+', ' ', 'g'))
        where lb.bbl is not null
    ),
    cur_units as (
        select c.bbl,
               count(*)::int as n,
               string_agg(
                   concat_ws(' ',
                       nullif(regexp_replace(coalesce(c.unit_number, ''), '^0+', ''), ''),
                       case when c.bedrooms ~ '^\s*0+(\.0+)?\s*$' then 'studio'
                            when c.bedrooms ~ '^\s*\d' then regexp_replace(c.bedrooms, '\.0+$', '') || 'BR'
                       end,
                       case when regexp_replace(coalesce(c.rent_price, ''), '[^0-9.]', '', 'g') ~ '^\d+(\.\d+)?$'
                            then '$' || to_char(regexp_replace(c.rent_price, '[^0-9.]', '', 'g')::numeric, 'FM999,999')
                       end,
                       '(' || c.source_name || ')'
                   ), ' · ' order by c.unit_number) as summary
        from cur c
        group by c.bbl
    ),
    reno as (
        select d.bbl, count(*) as n, max(d.issued_date) as last
        from enrich.dob_permits d
        where d.work_type = any (array['General Construction', 'Plumbing'])
          and d.issued_date >= current_date - 365
          and d.job_description ~* '(apartment|apt|unit|kitchen|bath|combin|renovat)'
        group by d.bbl
    )
    select
        r.route_id, r.name, r.zip, r.color, r.start_note, r.end_note, r.summary,
        s.stop_no, s.kind, s.bbl, s.label, s.why,
        p.latitude::double precision, p.longitude::double precision,
        coalesce(b.unit_count, p.units_res), b.building_class, b.owner_company,
        b.owner_buildings, b.managing_agent, b.last_deed_recorded,
        b.last_deed_amount, b.last_deed_buyers,
        coalesce(rn.n, 0), rn.last, b.open_violations, b.open_class_c,
        coalesce(u.n, 0), u.summary
    from enrich.walk_routes r
    join enrich.walk_route_stops s on s.route_id = r.route_id
    left join enrich.pluto_lots p on p.bbl = s.bbl
    left join enrich.building_signals b on b.bbl = s.bbl
    left join reno rn on rn.bbl = s.bbl
    left join cur_units u on u.bbl = s.bbl
    where r.active
    order by r.route_id, s.stop_no;
$$;

revoke all on function public.map_walking_routes() from public, anon;
grant execute on function public.map_walking_routes() to authenticated;

-- ------------------------------------------------------------
-- Routes themselves are data, kept out of this public repo. Add one with:
--   insert into enrich.walk_routes (route_id, name, zip, color, start_note, end_note, summary)
--   values ('my-route', 'My walk', '10028', '#E65100', 'Start at ...', 'End at ...', 'One line on the walk');
--   insert into enrich.walk_route_stops (route_id, stop_no, kind, bbl, label, why) values
--   ('my-route', 1, 'target',  '<10-digit BBL>', '123 E 45th St', 'Why this stop'),
--   ('my-route', 2, 'listing', '<10-digit BBL>', '67 E 89th St',  'Why this stop');
-- kind is 'listing' (building with open units in the feeds) or 'target'.
-- Turn a route off with: update enrich.walk_routes set active = false where route_id = 'my-route';
-- ------------------------------------------------------------

notify pgrst, 'reload schema';
