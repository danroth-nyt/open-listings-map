-- ============================================================
-- Walking routes for the map, built from the newest data each time
-- the map loads. A route is just a zip code and a few settings; the
-- stops are picked, ordered and described by public.map_walking_routes():
--
--   * Listing stops: buildings in the zip with open units in the newest
--     BLDG and Solil files (up to max_listings), longest-listed first.
--   * Target stops: small rentals (6 to 30 units, no co-ops/condos) in
--     the zip with nothing listed, scored the same way as
--     map_target_buildings() (sold in 18 months +3, renovation permits
--     in 12 months +2, owner name on 3 or fewer buildings +2, 10+ units
--     +1), score >= min_target_score, best first, filling up to
--     max_stops. Buildings sold together in one deal share one stop.
--   * Listings-only routes (route_kind = 'listings') skip target stops
--     and fill every stop (up to max_stops) with open listings.
--   * A route covers its zip, or every zip in zips when that is set.
--   * Order: a short walk through the stops along the street grid,
--     starting at the northernmost stop (nearest neighbour, then 2-opt).
--   * "Why this stop" notes are written from the same data.
--
-- Routes live in the enrich schema, which stays closed to the API. The
-- map reads them through public.map_walking_routes(), which only
-- signed-in users (role "authenticated") can call, the same rule as
-- map_building_details() and map_target_buildings().
--
-- Additive and safe to re-run. Remove everything with:
--   drop function if exists public.map_walking_routes();
--   drop function if exists enrich.walk_order(double precision[], double precision[]);
--   drop function if exists enrich.walk_label(text);
--   drop table if exists enrich.walk_routes;
-- ============================================================

create table if not exists enrich.walk_routes (
    route_id          text primary key,
    name              text not null,
    zip               text not null,
    color             text not null default '#E65100',
    max_stops         int  not null default 10,
    max_listings      int  not null default 4,
    min_target_score  int  not null default 6,
    active            boolean not null default true,
    created_at        timestamptz not null default now()
);

-- Dec 15 2026: listings-only routes and routes that cover several zips
alter table enrich.walk_routes
    add column if not exists route_kind text not null default 'mixed',
    add column if not exists zips text[];
do $$
begin
    if not exists (select 1 from pg_constraint where conname = 'walk_routes_route_kind_check') then
        alter table enrich.walk_routes
            add constraint walk_routes_route_kind_check check (route_kind in ('mixed', 'listings'));
    end if;
end $$;

alter table enrich.walk_routes enable row level security;
revoke all on enrich.walk_routes from anon, authenticated;

-- "106 EAST 81ST STREET,10028" -> "106 E 81st St"; "1497 3 AVENUE" -> "1497 3rd Ave"
create or replace function enrich.walk_label(addr text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    toks text[];
    res  text[] := '{}';
    nxt  text;
    t    text;
    n    int;
    i    int;
begin
    if addr is null then return null; end if;
    toks := regexp_split_to_array(
        initcap(trim(regexp_replace(regexp_replace(addr, ',?\s*\d{5}$', ''), '\s+', ' ', 'g'))), ' ');
    for i in 1 .. coalesce(array_length(toks, 1), 0) loop
        t := toks[i];
        nxt := toks[i + 1];
        -- a number right before Street/Avenue/Place is a street name: add st/nd/rd/th
        if i > 1 and t ~* '^\d+(st|nd|rd|th)?$'
           and nxt in ('Street', 'Avenue', 'Place', 'St', 'Ave', 'Pl') then
            n := regexp_replace(t, '\D', '', 'g')::int;
            t := n::text || case
                when n % 100 between 11 and 13 then 'th'
                when n % 10 = 1 then 'st'
                when n % 10 = 2 then 'nd'
                when n % 10 = 3 then 'rd'
                else 'th' end;
        elsif i > 1 then
            t := case t
                when 'East' then 'E' when 'West' then 'W'
                when 'Street' then 'St' when 'Avenue' then 'Ave'
                when 'Place' then 'Pl' when 'Boulevard' then 'Blvd'
                else t end;
        end if;
        res := res || t;
    end loop;
    return array_to_string(res, ' ');
end;
$$;

-- Walking order for a handful of points. u = metres uptown along the
-- avenues, v = metres east along the streets; distance on the grid is
-- |du| + |dv|. Starts at the northernmost point, then nearest neighbour,
-- then 2-opt. Returns the 1-based indexes in walking order.
create or replace function enrich.walk_order(u double precision[], v double precision[])
returns int[]
language plpgsql
immutable
set search_path = ''
as $$
declare
    n       int := coalesce(array_length(u, 1), 0);
    ord     int[] := '{}';
    used    boolean[];
    cur     int;
    best    int;
    bestd   double precision;
    d       double precision;
    i       int;
    j       int;
    k       int;
    improved boolean;
    a int; b int; c int; e int;
    dbefore double precision;
    dafter  double precision;
    seg     int[];
begin
    if n <= 2 then
        return (select array_agg(g order by u[g] desc) from generate_series(1, n) g);
    end if;
    used := array_fill(false, array[n]);
    cur := 1;
    for i in 2 .. n loop
        if u[i] > u[cur] then cur := i; end if;
    end loop;
    ord := array[cur];
    used[cur] := true;
    for k in 2 .. n loop
        best := null;
        for i in 1 .. n loop
            if not used[i] then
                d := abs(u[i] - u[cur]) + abs(v[i] - v[cur]);
                if best is null or d < bestd then best := i; bestd := d; end if;
            end if;
        end loop;
        ord := ord || best;
        used[best] := true;
        cur := best;
    end loop;
    -- 2-opt on an open path, first stop fixed
    improved := true;
    while improved loop
        improved := false;
        for i in 2 .. n - 1 loop
            for j in i + 1 .. n loop
                a := ord[i - 1]; b := ord[i]; c := ord[j];
                dbefore := abs(u[a] - u[b]) + abs(v[a] - v[b]);
                dafter  := abs(u[a] - u[c]) + abs(v[a] - v[c]);
                if j < n then
                    e := ord[j + 1];
                    dbefore := dbefore + abs(u[c] - u[e]) + abs(v[c] - v[e]);
                    dafter  := dafter  + abs(u[b] - u[e]) + abs(v[b] - v[e]);
                end if;
                if dafter < dbefore - 1 then
                    select array_agg(ord[x] order by x desc) into seg from generate_series(i, j) x;
                    ord := ord[1:i - 1] || seg || ord[j + 1:n];
                    improved := true;
                end if;
            end loop;
        end loop;
    end loop;
    return ord;
end;
$$;

-- The return columns changed (route_kind, stop_zip), so drop and recreate.
drop function if exists public.map_walking_routes();
create function public.map_walking_routes()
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
    open_units_summary  text,
    route_kind          text,
    stop_zip            text
)
language sql
stable
security definer
set search_path = ''
as $$
    with routes as (
        select w.*, coalesce(w.zips, array[w.zip]) as zip_list
        from enrich.walk_routes w where w.active
    ),
    lbm as materialized (
        select x.listing_addr, x.bbl
        from enrich.listing_buildings x
        where x.bbl is not null
    ),
    -- building_signals is a view that takes a moment, so read it once,
    -- only for the zips the active routes cover.
    sig as materialized (
        select x.*
        from enrich.building_signals x
        where x.zip in (select unnest(r.zip_list) from routes r)
    ),
    latest as (
        select v.source_name, max(v.filename_date) as d
        from marts.unified_listings_vw v
        group by v.source_name
    ),
    first_seen as (
        select v.source_name, v.address, v.unit_number, min(v.filename_date) as d
        from marts.unified_listings_vw v
        group by 1, 2, 3
    ),
    cur as (
        select v.source_name, v.address, v.unit_number, v.bedrooms, v.rent_price,
               lb.bbl, fs.d as first_seen
        from marts.unified_listings_vw v
        join latest l on l.source_name = v.source_name and l.d = v.filename_date
        join lbm lb
          on lb.listing_addr = upper(regexp_replace(regexp_replace(trim(v.address),
                 ',?\s*\d{5}$', ''), '\s+', ' ', 'g'))
        left join first_seen fs
          on fs.source_name = v.source_name and fs.address = v.address
         and fs.unit_number is not distinct from v.unit_number
        where lb.bbl is not null
    ),
    listing_bldgs as (
        select c.bbl,
               min(c.address) as address,
               string_agg(distinct c.source_name, ' and ') as sources,
               count(*) as n,
               min(c.first_seen) as oldest
        from cur c
        group by c.bbl
    ),
    listing_stops as (
        select w.route_id, 'listing'::text as kind, lbd.bbl,
               enrich.walk_label(lbd.address) as label,
               concat_ws(' ',
                   lbd.sources || ' listing' || case when lbd.n > 1 then 's' else '' end || ': '
                       || lbd.n || ' open ' || case when lbd.n = 1 then 'unit' else 'units' end
                       || ', on the list since ' || to_char(lbd.oldest, 'FMMon FMDD') || '.',
                   case when b.unit_count is not null then b.unit_count || '-unit building.' end,
                   case when b.last_deed_recorded >= current_date - 548 and b.last_deed_amount > 0
                        then 'Sold ' || to_char(b.last_deed_recorded, 'FMMon YYYY') || '.' end,
                   'Preview what''s open while you''re here.'
               ) as why,
               p.latitude::double precision as lat, p.longitude::double precision as lng,
               row_number() over (partition by w.route_id order by lbd.oldest, lbd.n desc)::int as rank_no,
               0 as sold_recent,
               p.zip::text as stop_zip
        from routes w
        join listing_bldgs lbd on true
        join enrich.pluto_lots p on p.bbl = lbd.bbl and p.zip = any (w.zip_list)
        left join sig b on b.bbl = lbd.bbl
        where p.latitude is not null
    ),
    reno as (
        select d.bbl, count(*) as n, max(d.issued_date) as last
        from enrich.dob_permits d
        where d.work_type = any (array['General Construction', 'Plumbing'])
          and d.issued_date >= current_date - 365
          and d.job_description ~* '(apartment|apt|unit|kitchen|bath|combin|renovat)'
        group by d.bbl
    ),
    ever_listed as (
        select distinct lb.bbl from lbm lb
    ),
    tgt as (
        select w.route_id, w.min_target_score, s.*,
               coalesce(r.n, 0) as reno_n, r.last as reno_last_d,
               p.latitude::double precision as lat, p.longitude::double precision as lng,
               (case when s.last_deed_recorded >= current_date - 548 then 3 else 0 end
                + case when coalesce(r.n, 0) > 0 then 2 else 0 end
                + case when coalesce(s.owner_buildings, 99) <= 3 then 2 else 0 end
                + case when s.unit_count >= 10 then 1 else 0 end) as score,
               -- buildings sold together in one deal share a stop
               case when s.last_deed_recorded >= current_date - 548 and s.last_deed_amount > 0
                    then s.last_deed_recorded::text || '|' || s.last_deed_amount::text || '|' || s.street_name
                    else s.bbl end as deal_key
        from routes w
        join sig s on s.zip = any (w.zip_list)
        join enrich.pluto_lots p on p.bbl = s.bbl
        left join reno r on r.bbl = s.bbl
        where w.route_kind = 'mixed'
          and s.unit_count between 6 and 30
          and coalesce(s.building_class, '') !~ '^(C6|C8|D0|D4|R)'
          and s.bbl not in (select e.bbl from ever_listed e)
          and p.latitude is not null
    ),
    tgt_groups as (
        select t.route_id, t.deal_key,
               min(t.bbl) as bbl,
               count(*) as nb,
               sum(t.unit_count) as units_sum,
               max(t.score) as score,
               bool_or(t.last_deed_recorded >= current_date - 61 and t.last_deed_amount > 0) as sold_2m,
               max(t.last_deed_recorded) as deed_d,
               max(t.last_deed_amount) as deed_amt,
               max(t.last_registration_date) as reg_d,
               max(t.reno_n) as reno_n,
               max(t.reno_last_d) as reno_last_d,
               max(t.open_class_c) as class_c,
               avg(t.lat) as lat, avg(t.lng) as lng,
               min(t.street_name) as street,
               string_agg(t.house_number, ' & ' order by t.house_number) as houses,
               min(t.zip)::text as stop_zip
        from tgt t
        where t.score >= t.min_target_score
        group by t.route_id, t.deal_key
    ),
    target_stops as (
        select g.route_id, 'target'::text as kind, g.bbl,
               enrich.walk_label(g.houses || ' ' || g.street) as label,
               concat_ws(' ',
                   case when g.nb > 1 then g.nb || ' buildings, ' || g.units_sum || ' units in all.'
                        else g.units_sum || ' units.' end,
                   case when g.deed_d >= current_date - 548 and g.deed_amt > 0
                        then case when g.nb > 1 then 'Sold together ' else 'Sold ' end
                             || to_char(g.deed_d, 'FMMon FMDD, YYYY') || ' for $'
                             || to_char(g.deed_amt / 1000000.0, 'FM990.99') || 'M.'
                        when g.deed_d >= current_date - 548
                        then 'Ownership moved to a new entity ' || to_char(g.deed_d, 'FMMon YYYY') || ', with no sale price.' end,
                   case when g.deed_d >= current_date - 548 and (g.reg_d is null or g.reg_d < g.deed_d)
                        then 'The city registration is older than that deed, so ask the super who manages it now.' end,
                   case when g.reno_n > 0
                        then g.reno_n || ' renovation ' || case when g.reno_n = 1 then 'permit' else 'permits' end
                             || ' in the last 12 months, latest ' || to_char(g.reno_last_d, 'FMMon YYYY') || '.' end,
                   case when g.class_c > 0
                        then g.class_c || ' open serious (Class C) ' || case when g.class_c = 1 then 'violation.' else 'violations.' end end,
                   'Nothing listed: introduce yourself to the super or owner.'
               ) as why,
               g.lat, g.lng,
               row_number() over (partition by g.route_id
                                  order by g.score desc, g.deed_d desc nulls last, g.units_sum desc)::int as rank_no,
               case when g.sold_2m then g.nb::int else 0 end as sold_recent,
               g.stop_zip
        from tgt_groups g
    ),
    picked_listings as (
        select ls.* from listing_stops ls join routes w on w.route_id = ls.route_id
        where ls.rank_no <= case when w.route_kind = 'listings' then w.max_stops
                                 else least(w.max_listings, w.max_stops) end
    ),
    picked_targets as (
        select ts.* from target_stops ts join routes w on w.route_id = ts.route_id
        where w.route_kind = 'mixed'
          and ts.rank_no <= w.max_stops
              - (select count(*) from picked_listings pl where pl.route_id = ts.route_id)
    ),
    walk_stops as (
        select x.route_id, x.kind, x.bbl, x.label, x.why, x.lat, x.lng, x.rank_no, x.sold_recent, x.stop_zip
        from (select * from picked_listings union all select * from picked_targets) x
    ),
    grid as (
        -- metres on the Manhattan grid (avenues run ~29 degrees east of north)
        select ws.*,
               ((ws.lng + 73.96) * cos(radians(40.78)) * 111320) * sin(radians(29))
                 + ((ws.lat - 40.78) * 110540) * cos(radians(29)) as gu,
               ((ws.lng + 73.96) * cos(radians(40.78)) * 111320) * cos(radians(29))
                 - ((ws.lat - 40.78) * 110540) * sin(radians(29)) as gv,
               row_number() over (partition by ws.route_id order by ws.kind, ws.rank_no)::int as idx
        from walk_stops ws
    ),
    orders as (
        select g.route_id,
               enrich.walk_order(array_agg(g.gu order by g.idx), array_agg(g.gv order by g.idx)) as ord
        from grid g
        group by g.route_id
    ),
    numbered as (
        select g.*, array_position(o.ord, g.idx) as stop_no
        from grid g join orders o on o.route_id = g.route_id
    ),
    route_info as (
        select n.route_id,
               count(*) filter (where n.kind = 'listing') as nl,
               count(*) filter (where n.kind = 'target') as nt,
               sum(n.sold_recent) as sold_recent
        from numbered n group by n.route_id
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
    )
    select
        w.route_id, w.name, w.zip, w.color,
        null::text, null::text,
        case when w.route_kind = 'listings' then
            concat_ws(' ',
                ri.nl || ' ' || case when ri.nl = 1 then 'building' else 'buildings' end
                  || ' with open units to preview, longest on the list first.',
                'Stops are picked from the newest BLDG and Solil files each time the map loads.')
        else
            concat_ws(' ',
                ri.nl || ' ' || case when ri.nl = 1 then 'listing' else 'listings' end || ' to preview and '
                  || ri.nt || ' ' || case when ri.nt = 1 then 'building' else 'buildings' end || ' to introduce yourself at.',
                case when ri.sold_recent > 0
                     then ri.sold_recent || ' of the buildings sold in the last two months.' end,
                'Stops are picked from the newest listings and city data each time the map loads.')
        end,
        n.stop_no, n.kind, n.bbl, n.label, n.why,
        n.lat, n.lng,
        b.unit_count, b.building_class, b.owner_company,
        b.owner_buildings, b.managing_agent, b.last_deed_recorded,
        b.last_deed_amount, b.last_deed_buyers,
        coalesce(rn.n, 0), rn.last, b.open_violations, b.open_class_c,
        coalesce(u.n, 0), u.summary,
        w.route_kind, n.stop_zip
    from numbered n
    join enrich.walk_routes w on w.route_id = n.route_id
    join route_info ri on ri.route_id = n.route_id
    left join sig b on b.bbl = n.bbl
    left join reno rn on rn.bbl = n.bbl
    left join cur_units u on u.bbl = n.bbl
    order by w.route_id, n.stop_no;
$$;

revoke all on function public.map_walking_routes() from public, anon;
grant execute on function public.map_walking_routes() to authenticated;
revoke all on function enrich.walk_order(double precision[], double precision[]) from public, anon, authenticated;
revoke all on function enrich.walk_label(text) from public, anon, authenticated;

-- The 10028 route. Add another zip with one more row; turn one off with
--   update enrich.walk_routes set active = false where route_id = '...';
insert into enrich.walk_routes (route_id, name, zip, color)
values ('walk-10028', '10028 walk', '10028', '#E65100')
on conflict (route_id) do nothing;

-- Listings-only starter routes (Dec 15 2026). Open listings are spread
-- thin, so each one covers a few neighbouring zips.
insert into enrich.walk_routes (route_id, name, zip, zips, route_kind, color, max_stops)
values
    ('listings-ues', 'Upper East Side listings', '10028',
     array['10021', '10028', '10065', '10075', '10128'], 'listings', '#1565C0', 10),
    ('listings-midtown-east', 'Midtown East listings', '10022',
     array['10016', '10017', '10022'], 'listings', '#6A1B9A', 10)
on conflict (route_id) do nothing;

notify pgrst, 'reload schema';
