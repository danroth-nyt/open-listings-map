-- ============================================================
-- Building details for the map (owner, managing agent, last sale,
-- renovation permits, HPD violations) and target buildings with no
-- listing in the feeds.
--
-- Reads the enrich schema (HPD registrations, ACRIS deeds, HPD
-- violations, DOB permits, PLUTO). The enrich schema itself stays
-- closed to the API; these two functions are the only way in, and
-- only signed-in users (role "authenticated") can call them.
--
-- Run once in the Supabase SQL editor. Safe to re-run.
-- Roll back with:
--   drop function if exists public.map_building_details();
--   drop function if exists public.map_target_buildings(text[], int);
-- ============================================================

-- 1. One row per listing address with its building details.
--    "address" is the raw address exactly as the listings feed has it,
--    so map.html can look a pin's address up without re-normalizing.
create or replace function public.map_building_details()
returns table (
    address            text,
    bbl                text,
    units              int,
    building_class     text,
    owner_company      text,
    owner_buildings    bigint,
    managing_agent     text,
    head_officer       text,
    last_deed_recorded date,
    last_deed_amount   numeric,
    last_deed_buyers   text,
    reno_permits_12m   bigint,
    reno_last          date,
    open_violations    int,
    open_class_c       int,
    violations_12m     int,
    small_building     boolean
)
language sql
stable
security definer
set search_path = ''
as $$
    with addrs as (
        select distinct v.address
        from marts.unified_listings_vw v
        where v.address is not null and trim(v.address) <> ''
    )
    select
        a.address,
        lb.bbl,
        lb.units,
        lb.building_class,
        lb.owner_company,
        lb.owner_buildings,
        lb.managing_agent,
        lb.head_officer,
        lb.last_deed_recorded,
        lb.last_deed_amount,
        lb.last_deed_buyers,
        lb.reno_permits_12m,
        lb.reno_last,
        lb.open_violations,
        lb.open_class_c,
        lb.violations_12m,
        lb.small_building
    from addrs a
    join enrich.listing_buildings lb
      on lb.listing_addr = upper(regexp_replace(regexp_replace(trim(a.address),
             ',?\s*\d{5}$', ''), '\s+', ' ', 'g'))
    where lb.bbl is not null;
$$;

-- 2. Target buildings: small rentals (6 to 30 units, co-ops and condos
--    left out) in the given zips with no listing in the BLDG/Solil feeds,
--    scored the same way as the "Winning your own buildings" analysis:
--      sold in the last 18 months     +3
--      apartment renovation permits   +2  (last 12 months)
--      owner holds 3 or fewer bldgs   +2
--      10 or more units               +1
create or replace function public.map_target_buildings(
    p_zips      text[] default array['10028', '10128'],
    p_min_score int    default 6
)
returns table (
    bbl                text,
    address            text,
    zip                text,
    units              int,
    building_class     text,
    owner_company      text,
    owner_buildings    bigint,
    managing_agent     text,
    last_deed_recorded date,
    last_deed_amount   numeric,
    reno_permits_12m   bigint,
    reno_last          date,
    open_violations    int,
    open_class_c       int,
    score              int,
    reasons            text[],
    latitude           double precision,
    longitude          double precision
)
language sql
stable
security definer
set search_path = ''
as $$
    with reno as (
        select d.bbl, count(*) as n, max(d.issued_date) as last
        from enrich.dob_permits d
        where d.work_type = any (array['General Construction', 'Plumbing'])
          and d.issued_date >= current_date - 365
          and d.job_description ~* '(apartment|apt|unit|kitchen|bath|combin|renovat)'
        group by d.bbl
    ),
    listed as (
        select distinct lb.bbl from enrich.listing_buildings lb where lb.bbl is not null
    ),
    b as (
        select
            s.bbl,
            s.house_number || ' ' || s.street_name as address,
            s.zip,
            s.unit_count as units,
            s.building_class,
            s.owner_company,
            s.owner_buildings,
            s.managing_agent,
            s.last_deed_recorded,
            s.last_deed_amount,
            coalesce(r.n, 0) as reno_permits_12m,
            r.last as reno_last,
            s.open_violations,
            s.open_class_c,
            s.last_deed_recorded >= current_date - 548 as sold_18m,
            coalesce(r.n, 0) > 0 as renovating,
            coalesce(s.owner_buildings, 99) <= 3 as small_owner,
            s.unit_count >= 10 as ten_plus,
            p.latitude::double precision as latitude,
            p.longitude::double precision as longitude
        from enrich.building_signals s
        join enrich.pluto_lots p on p.bbl = s.bbl
        left join reno r on r.bbl = s.bbl
        where s.zip = any (p_zips)
          and s.unit_count between 6 and 30
          and coalesce(s.building_class, '') !~ '^(C6|C8|D0|D4|R)'
          and s.bbl not in (select l.bbl from listed l)
          and p.latitude is not null
    )
    select
        b.bbl, b.address, b.zip, b.units, b.building_class, b.owner_company,
        b.owner_buildings, b.managing_agent, b.last_deed_recorded,
        b.last_deed_amount, b.reno_permits_12m, b.reno_last,
        b.open_violations, b.open_class_c,
        (case when coalesce(b.sold_18m, false) then 3 else 0 end
         + case when b.renovating then 2 else 0 end
         + case when b.small_owner then 2 else 0 end
         + case when b.ten_plus then 1 else 0 end) as score,
        array_remove(array[
            case when coalesce(b.sold_18m, false) then 'Sold in last 18 months' end,
            case when b.renovating then 'Renovation permits in last 12 months' end,
            case when b.small_owner then 'Owner holds 3 or fewer buildings' end,
            case when b.ten_plus then '10+ units' end
        ], null) as reasons,
        b.latitude, b.longitude
    from b
    where (case when coalesce(b.sold_18m, false) then 3 else 0 end
         + case when b.renovating then 2 else 0 end
         + case when b.small_owner then 2 else 0 end
         + case when b.ten_plus then 1 else 0 end) >= p_min_score
    order by score desc, b.units desc;
$$;

-- 3. Only signed-in users can call them (same rule as the rest of the map).
revoke all on function public.map_building_details() from public, anon;
revoke all on function public.map_target_buildings(text[], int) from public, anon;
grant execute on function public.map_building_details() to authenticated;
grant execute on function public.map_target_buildings(text[], int) to authenticated;

-- Make the API pick up the new functions right away.
notify pgrst, 'reload schema';
