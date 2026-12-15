// Logic tests for map.html. Runs the page in jsdom with fake Mapbox and
// Supabase objects, so no keys, network or real listing data are needed.
// All names, addresses and numbers below are made up.
//
// Run: npm test   (or: node tests/map.test.js map.html)
const fs = require('fs');
const path = require('path');
const { JSDOM } = require('jsdom');
const assert = require('assert');

const mapFile = process.argv[2] || path.join(__dirname, '..', 'map.html');
const html = fs.readFileSync(mapFile, 'utf8')
  .replace(/<script src=[^>]*><\/script>/g, '')
  .replace(/<link[^>]*>/g, '');

// The page decides "sold recently" from today's date, so pin the clock.
const FIXED_NOW = Date.parse('2026-12-15T12:00:00Z');

const F = (addr, unit, rent, bed, status, lng, lat) => ({ feature: { type: 'Feature',
  geometry: { type: 'Point', coordinates: [lng, lat] },
  properties: { address: addr, unit, rent, bed, bath: '1', source: 'BLDG', status, contact: null, contactName: null, keysAccess: null } } });
const listings = [
  F('100 East 80th Street', '0001A', '$3000.00', '1', 'existing', -73.9489, 40.7715),
  F('20 West 56th Street', '0002B', '$4000.00', '1', 'addition', -73.9767, 40.7631),
  F('200 East 44th Street', '0010C', '$8000.00', '1', 'existing', -73.9726, 40.7513),
  F('200 East 44th Street', '0020D', '$12000.00', '2', 'existing', -73.9726, 40.7513),
  F('900 Grand Concourse', '0003E', '$3500.00', '2', 'existing', -73.9213, 40.8282),
  F('150 MOTT STREET,10013', '2A', '$4100', '2', 'addition', -73.99, 40.72),
];
const details = [
  { address: '100 East 80th Street', bbl: '1099990041', units: 30, building_class: 'C1', owner_company: 'BLDG 100 EAST 80TH STREET LLC', owner_buildings: 1, managing_agent: 'EXAMPLE MANAGEMENT CO. INC.', head_officer: 'Test Officer', last_deed_recorded: '2024-01-09', last_deed_amount: 0, last_deed_buyers: 'BLDG 100 EAST 80TH LLC', reno_permits_12m: 0, reno_last: null, open_violations: 1, open_class_c: 1, violations_12m: 5, small_building: true },
  { address: '20 West 56th Street', bbl: '1099980064', units: 17, building_class: 'C7', owner_company: 'TEST 20 WEST 56TH STREET LLC', owner_buildings: 1, managing_agent: 'EXAMPLE MANAGEMENT CO., INC.', head_officer: 'Test Officer Two', last_deed_recorded: '2024-01-09', last_deed_amount: 0, last_deed_buyers: null, reno_permits_12m: 2, reno_last: '2026-01-30', open_violations: null, open_class_c: null, violations_12m: null, small_building: true },
  { address: '200 East 44th Street', bbl: '1099977501', units: 429, building_class: null, owner_company: null, owner_buildings: null, managing_agent: null, head_officer: null, last_deed_recorded: null, last_deed_amount: null, last_deed_buyers: null, reno_permits_12m: 0, reno_last: null, open_violations: null, open_class_c: null, violations_12m: null, small_building: false },
  { address: '150 Mott Street, 10013', bbl: '1099960001', units: 20, building_class: 'C7', owner_company: 'SAMPLE HOLDINGS LLC', owner_buildings: 4, managing_agent: 'SAMPLE MANAGEMENT LLC', head_officer: null, last_deed_recorded: '2026-06-15', last_deed_amount: 4600000, last_deed_buyers: 'SAMPLE HOLDINGS LLC', reno_permits_12m: 1, reno_last: '2026-09-01', open_violations: 2, open_class_c: 0, violations_12m: 2, small_building: true },
];
const targets = [
  { bbl: '1099950013', address: '300 EAST 81 STREET', zip: '10028', units: 17, building_class: 'C7', owner_company: 'ABC 300E81 LLC', owner_buildings: 1, managing_agent: 'Example Property Services,LLC', last_deed_recorded: '2025-10-07', last_deed_amount: 5300000, reno_permits_12m: 6, reno_last: '2026-10-01', open_violations: 1, open_class_c: 0, score: 8, reasons: ['Sold in last 18 months', 'Renovation permits in last 12 months', 'Owner holds 3 or fewer buildings', '10+ units'], latitude: 40.7743, longitude: -73.9528 },
  { bbl: '1099940038', address: '1600 3 AVENUE', zip: '10128', units: 16, building_class: 'C7', owner_company: 'Sample Co., LTD', owner_buildings: 1, managing_agent: 'Sample Road Management', last_deed_recorded: '2026-10-09', last_deed_amount: 10850000, reno_permits_12m: 0, reno_last: null, open_violations: 4, open_class_c: 0, score: 6, reasons: ['Sold in last 18 months', 'Owner holds 3 or fewer buildings', '10+ units'], latitude: 40.7837, longitude: -73.9507 },
];

const R = (no, kind, bbl, label, lat, lng, extra) => Object.assign({ route_id: 'walk-10028', route_name: '10028 walk', zip: '10028', color: '#E65100',
  start_note: null, end_note: null,
  summary: '3 listings to preview and 7 buildings to introduce yourself at.', stop_no: no, kind, bbl, label, why: 'Why ' + label + ' <b>x</b>', latitude: lat, longitude: lng,
  units: 15, building_class: 'C1', owner_company: 'SOME LLC', owner_buildings: 1, managing_agent: 'SAMPLE MGMT CORP', last_deed_recorded: '2026-11-18', last_deed_amount: 11650000,
  last_deed_buyers: 'SAMPLE OWNER LLC', reno_permits_12m: 0, reno_last: null, open_violations: null, open_class_c: null, open_units: 0, open_units_summary: null }, extra || {});
const routeRows = [
  R(2, 'listing', '1099930066', '100 E 81st St', 40.7764853, -73.9590306, { open_units: 1, open_units_summary: '4D 1BR $5,900 (Solil)' }),
  R(1, 'target', '1099920010', '110 E 83rd St', 40.778030, -73.957564),
  R(3, 'target', '1099910029', '150 E 81st St', 40.776106, -73.956944),
  R(4, 'listing', '1099900044', '150-156 E 84th St', 40.7776671, -73.9559175),
];
// A listings-only walk across two zips (rows carry route_kind and stop_zip)
const L = (no, label, zip, lat, lng) => R(no, 'listing', '10998' + no, label, lat, lng, {
  route_id: 'listings-ues', route_name: 'Upper East Side listings', color: '#1565C0', route_kind: 'listings', stop_zip: zip,
  summary: '2 buildings with open units to preview, longest on the list first.', open_units: 1, open_units_summary: '2A 1BR $3,100 (BLDG)' });
routeRows.push(L(2, '10 E 63rd St', '10065', 40.765, -73.970), L(1, '20 E 91st St', '10128', 40.784, -73.957));

function run(rpcFails, opts = {}) {
  return new Promise(resolve => {
    const state = { sources: {}, layers: {}, handlers: [], popups: [], paint: {}, layout: {}, pageErrors: [] };
    const dom = new JSDOM(html, {
      runScripts: 'dangerously', pretendToBeVisual: true,
      beforeParse(window) {
        const RealDate = window.Date;
        class FixedDate extends RealDate {
          constructor(...a) { if (a.length) super(...a); else super(FIXED_NOW); }
          static now() { return FIXED_NOW; }
        }
        window.Date = FixedDate;
        window.matchMedia = () => ({ matches: false, addEventListener() {} });
        window.console = { log() {}, warn() {}, error: (...a) => state.pageErrors.push(a.join(' ')) };
        window.addEventListener('error', e => state.pageErrors.push(String(e.message || e.error)));
        class Map { constructor() { this._load = []; }
          on(ev, a, b) { if (ev === 'load' && !b) { this._load.push(a); setTimeout(() => this._load.forEach(f => f()), 0); } else state.handlers.push([ev, a, b]); }
          loaded() { return false; }
          addSource(id, src) { state.sources[id] = { data: src.data, setData(d) { this.data = d; } }; }
          getSource(id) { return state.sources[id]; }
          addLayer(l) { if (l.id === 'listings-points' && !state.listingsAt) state.listingsAt = Date.now(); state.layers[l.id] = l; state.layout[l.id] = Object.assign({}, l.layout); state.paint[l.id] = Object.assign({}, l.paint); }
          getLayer(id) { return state.layers[id]; }
          removeLayer(id) { delete state.layers[id]; }
          removeSource(id) { delete state.sources[id]; }
          fitBounds(b, o) { state.fit = { b, o }; }
          easeTo(o) { state.ease = o; }
          getZoom() { return 13; }
          setPaintProperty(id, k, v) { state.paint[id][k] = v; }
          setLayoutProperty(id, k, v) { state.layout[id][k] = v; }
          queryRenderedFeatures() { return []; }
          getCanvas() { return { style: {} }; }
          resize() {} setStyle() {}
        }
        class Popup { constructor() {} setLngLat() { return this; } setHTML(h) { this.html = h; return this; } addTo() { state.popups.push(this.html); return this; } remove() {} }
        class LngLatBounds { constructor() { this.pts = []; } extend(p) { this.pts.push(p); return this; } }
        window.mapboxgl = { Map, Popup, LngLatBounds };
        window.MAP_CONFIG = { mapboxToken: 'pk.test' };
        window.fetch = async (url) => { state.fetches = (state.fetches || 0) + 1; state.lastFetch = url;
          if (opts.directionsFail) return { ok: false, json: async () => ({ message: 'Not Authorized' }) };
          return { ok: true, json: async () => ({ routes: [{ distance: 3218.7, duration: 2400, geometry: { type: 'LineString', coordinates: [[-73.957564, 40.778030], [-73.9559175, 40.7776671]] } }] }) }; };
        const q = (data) => { const p = Promise.resolve({ data, error: null }); p.limit = () => p; p.select = () => p; return p; };
        window.supabase = { createClient: () => ({
          auth: { getSession: async () => ({ data: { session: { user: { email: 't@example.com' } } }, error: null }),
                  getUser: async () => ({ data: { user: { id: 'u1' } } }), onAuthStateChange() {}, signOut: async () => ({}) },
          from: (t) => ({ select: () => t === 'map_listings_geojson' ? q(listings) : q([]) }),
          rpc: async (name, args) => {
            if (rpcFails) return { data: null, error: { message: 'Could not find the function' } };
            if (name === 'map_building_details') return { data: details, error: null };
            if (name === 'map_target_buildings') { state.rpcArgs = args; return { data: targets, error: null }; }
            if (name === 'map_walk_start') {
              if (opts.noStart) return { data: [], error: null };
              return { data: [{ start_id: 'home', label: 'Home', address: '1 Example Pl, Testville, NY' }], error: null };
            }
            if (name === 'map_walking_routes') {
              if (opts.slowRoutes) await new Promise(r => setTimeout(r, 250));
              state.routesAt = Date.now();
              return { data: opts.noRoutes ? [] : routeRows, error: null };
            }
          } }) };
      } });
    setTimeout(() => resolve({ dom, state }), 400);
  });
}

function noPageErrors(state, label) {
  assert.deepEqual(state.pageErrors, [], label + ': page logged errors');
}

(async () => {
  // ---------- With building data ----------
  const { dom, state } = await run(false);
  const w = dom.window, d = w.document;
  noPageErrors(state, 'with building data');
  assert(state.layers['listings-points'], 'listings layer added');
  assert(state.layers['targets-points'], 'targets layer added');
  assert.equal(state.layout['targets-points'].visibility, 'none', 'targets hidden at start');
  assert.deepEqual(state.rpcArgs, { p_zips: ['10028', '10128'], p_min_score: 6 });
  const feats = state.sources.listings.data.features;
  const cat = a => feats.find(f => f.properties.address === a).properties.bldgCat;
  assert.equal(feats.length, 5);
  assert.equal(cat('100 East 80th Street'), 'small');
  assert.equal(cat('20 West 56th Street'), 'reno');
  assert.equal(cat('200 East 44th Street'), 'other');
  assert.equal(cat('900 Grand Concourse'), 'none');
  assert.equal(cat('150 MOTT STREET,10013'), 'sold', 'zip suffix + case normalize match');
  d.querySelectorAll('.bldg-control').forEach(el => assert(!el.classList.contains('hidden'), 'controls shown'));

  // popup content
  const props = f => JSON.parse(JSON.stringify(feats.find(x => x.properties.address === f).properties));
  let p = w.createMultiUnitPopupContent(props('100 East 80th Street'));
  assert(p.includes('BLDG 100 East 80th Street LLC'), 'owner name cased: ' + (p.match(/Owner<\/span><span class="bldg-row-value">([^<]*)/) || [])[1]);
  assert(p.includes('Example Management Co. Inc.'), 'agent');
  assert(p.includes('Small · 30 units') && p.includes('1 class C'));
  assert(p.includes('No price recorded'));
  assert(p.includes('bblsearch.asp?borough=1&block=9999&lot=41'));
  p = w.createMultiUnitPopupContent(props('150 MOTT STREET,10013'));
  assert(p.includes('Sold Jun 15, 2026') && p.includes('$4.6M') && p.includes('Same owner name on 4 buildings'), p);
  p = w.createMultiUnitPopupContent(props('200 East 44th Street'));
  assert(p.includes('No HPD registration found'));
  p = w.createMultiUnitPopupContent(props('900 Grand Concourse'));
  assert(!p.includes('bldg-card'), 'no card without data');

  // color mode + legend
  const color = d.getElementById('filter-color-by');
  color.value = 'building'; color.dispatchEvent(new w.Event('change'));
  assert.equal(state.paint['listings-points']['circle-color'][1][1], 'bldgCat');
  assert.equal(d.querySelectorAll('#legend-items .legend-item').length, 5);
  color.value = 'status'; color.dispatchEvent(new w.Event('change'));
  assert.equal(state.paint['listings-points']['circle-color'][1][1], 'status');

  // building filter, then the old "filters never come back" bug
  const bf = d.getElementById('filter-building');
  bf.value = 'small'; bf.dispatchEvent(new w.Event('change'));
  assert.equal(state.sources.listings.data.features.length, 3, 'small = 100 E 80, 20 W 56, Mott');
  bf.value = 'sold'; bf.dispatchEvent(new w.Event('change'));
  assert.equal(state.sources.listings.data.features.length, 1);
  bf.value = ''; bf.dispatchEvent(new w.Event('change'));
  const beds = d.getElementById('filter-beds');
  beds.value = '2'; beds.dispatchEvent(new w.Event('change'));
  assert.equal(state.sources.listings.data.features.find(f => f.properties.address === '200 East 44th Street').properties.unitCount, 1);
  beds.value = ''; beds.dispatchEvent(new w.Event('change'));
  assert.equal(state.sources.listings.data.features.find(f => f.properties.address === '200 East 44th Street').properties.unitCount, 2, 'units come back after clearing');
  assert.match(d.getElementById('filter-results-count').textContent, /5 addresses · 6 units/);

  // targets toggle + popup
  const tg = d.getElementById('filter-targets');
  tg.checked = true; tg.dispatchEvent(new w.Event('change'));
  assert.equal(state.layout['targets-points'].visibility, 'visible');
  assert(d.querySelector('#legend-items .legend-ring'));
  const tClick = state.handlers.find(h => h[0] === 'click' && h[1] === 'targets-points')[2];
  tClick({ point: {}, features: [{ geometry: { coordinates: [1, 2] }, properties: state.sources.targets.data.features[0].properties }] });
  const tp = state.popups.at(-1);
  assert(tp.includes('300 East 81st Street') && tp.includes('score 8 of 8') && tp.includes('Abc 300E81 LLC') && tp.includes('$5.3M'), tp);
  assert.equal(w.prettyAddress('1600 3 AVENUE'), '1600 3rd Avenue');
  assert.equal(w.prettyAddress('100 WEST 111 STREET'), '100 West 111th Street');
  console.log('ok  building details, filters, colors and targets');

  // ---------- Walking route ----------
  const rc = d.getElementById('route-control');
  assert(!rc.classList.contains('hidden'), 'route control shown');
  const rs = d.getElementById('filter-route');
  assert.equal(rs.options.length, 3);
  const groups = Array.from(rs.querySelectorAll('optgroup')).map(g => g.label + ': ' + Array.from(g.children).map(o => o.textContent).join(', '));
  assert.deepEqual(groups, ['Listings only: Upper East Side listings', 'Listings and targets: 10028 walk']);
  assert.equal(rs.options[0].value, '', 'Off first');
  // one kind only -> no groups
  assert(!w.routeOptionsHtml([{ id: 'a', name: 'A', kind: 'mixed' }]).includes('optgroup'));
  assert(!state.layers['route-line'], 'no route until picked');
  rs.value = 'walk-10028'; rs.dispatchEvent(new w.Event('change'));
  await new Promise(r => setTimeout(r, 50));
  assert(state.layers['route-line'] && state.layers['route-stops-circle'] && state.layers['route-stops-label'], 'route layers');
  assert(state.lastFetch.includes('/directions/v5/mapbox/walking/-73.957564,40.778030;-73.959031,40.776485;'), 'stops sorted by stop_no: ' + state.lastFetch);
  const stopFeats = state.sources['route-stops'].data.features;
  assert.deepEqual(stopFeats.map(f => f.properties.stopNo), [1, 2, 3, 4]);
  assert.equal(state.sources['route-line'].data.geometry.coordinates.length, 2, 'uses directions geometry');
  assert(!state.paint['route-line']['line-dasharray'], 'solid on streets');
  const panel = d.getElementById('route-panel');
  assert(!panel.classList.contains('hidden'));
  const ptxt = panel.textContent;
  assert(ptxt.includes('4 stops · 2 listings · 2 targets'), ptxt);
  assert(ptxt.includes('2.0 mi · 40 min walking · about 60 min with 5-min stops'), ptxt);
  assert(ptxt.includes('Listing · 1 open unit') && ptxt.includes('Target · introduce yourself'));
  assert(!ptxt.includes('null') && !ptxt.includes('undefined'), 'no empty start or end notes');
  const link = k => { const a = panel.querySelector(`.route-panel-actions a[data-link="${k}"]`); return a ? new w.URL(a.href) : null; };
  const gl = link('walk-stops');
  assert.equal(gl.searchParams.get('origin'), '110 E 83rd St, New York, NY 10028');
  assert.equal(gl.searchParams.get('waypoints'), '100 E 81st St, New York, NY 10028|150 E 81st St, New York, NY 10028');
  assert.equal(gl.searchParams.get('travelmode'), 'walking');
  assert.equal(gl.searchParams.get('destination'), '150-156 E 84th St, New York, NY 10028');
  // from home: no walk-the-whole-way link, two numbered steps instead
  assert(!link('walk-from-start'), 'no walk-from-home link');
  assert.equal(panel.querySelectorAll('.route-panel-actions a').length, 2);
  const tl = link('transit-to-first');
  assert.equal(tl.origin + tl.pathname, 'https://www.google.com/maps/dir/');
  assert.equal(tl.searchParams.get('origin'), '1 Example Pl, Testville, NY');
  assert.equal(tl.searchParams.get('destination'), '110 E 83rd St, New York, NY 10028');
  assert.equal(tl.searchParams.get('travelmode'), 'transit');
  assert(!tl.searchParams.has('waypoints'), 'no waypoints on transit');
  const steps = Array.from(panel.querySelectorAll('.route-link-step')).map(el => el.textContent);
  assert.deepEqual(steps, ['1. Get thereTransit from home to stop 1 ↗', '2. The walkWalk stops 1 to 4 ↗']);
  assert(!ptxt.includes('Walk it from home') && !ptxt.includes('Walk the stops only'), ptxt);
  // Google takes 9 waypoints: 11 stops fit, 12 don't (the transit link stays)
  const manyStops = n => ({ zip: '10028', stops: Array.from({ length: n }, (_, i) => ({ label: `${i + 1} E 81st St` })) });
  assert(w.googleWalkUrl(manyStops(11)), '11 stops fit');
  assert.equal(w.googleWalkUrl(manyStops(12)), '');
  assert(w.googleTransitToFirstUrl(manyStops(12), { address: 'x' }));
  assert.equal(w.googleTransitToFirstUrl(manyStops(3), null), '');
  assert(d.querySelectorAll('#legend-items .legend-route').length === 2, 'legend rows');
  assert(state.fit, 'fit to route');
  // click a stop in the list
  panel.querySelector('li[data-stop="2"]').dispatchEvent(new w.Event('click'));
  let rp = state.popups.at(-1);
  assert(rp.includes('Stop 2 of 4') && rp.includes('Open now:</strong> 4D 1BR $5,900 (Solil)') && rp.includes('Why 100 E 81st St &lt;b&gt;x&lt;/b&gt;'), rp);
  assert(rp.includes('Next: 3. 150 E 81st St') && rp.includes('travelmode=walking'));
  assert(state.ease && state.ease.zoom === 16);
  // click on the map stop
  const sClick = state.handlers.find(h => h[0] === 'click' && h[1] === 'route-stops-circle')[2];
  sClick({ features: [{ properties: { stopNo: 4 } }] });
  rp = state.popups.at(-1);
  assert(rp.includes('Stop 4 of 4') && rp.includes('Listing · nothing open right now') && rp.includes('No unit here in the newest'));
  assert(!rp.includes('Next:'));
  // turn it off
  rs.value = ''; rs.dispatchEvent(new w.Event('change'));
  await new Promise(r => setTimeout(r, 20));
  assert(!state.layers['route-line'] && !state.sources['route-stops'] && panel.classList.contains('hidden'));
  assert.equal(d.querySelectorAll('#legend-items .legend-route').length, 0);
  // style reload re-adds layers
  rs.value = 'walk-10028'; rs.dispatchEvent(new w.Event('change'));
  await new Promise(r => setTimeout(r, 20));
  assert.equal(state.fetches, 1, 'directions cached');
  delete state.layers['route-line']; delete state.sources['route-line']; delete state.sources['route-stops'];
  ['route-line-casing', 'route-stops-circle', 'route-stops-label'].forEach(k => delete state.layers[k]);
  state.handlers.filter(h => h[0] === 'style.load').forEach(h => h[1]());
  assert(state.layers['route-line'], 're-added after style change');
  console.log('ok  walking route');

  // ---------- Listings-only walk ----------
  rs.value = 'listings-ues'; rs.dispatchEvent(new w.Event('change'));
  await new Promise(r => setTimeout(r, 50));
  const ltxt = panel.textContent;
  assert(ltxt.includes('Upper East Side listings') && ltxt.includes('2 stops · listings only'), ltxt);
  assert(!ltxt.includes('target'), ltxt);
  assert.deepEqual(state.sources['route-stops'].data.features.map(f => f.properties.kind), ['listing', 'listing']);
  assert.equal(state.paint['route-line']['line-color'], '#1565C0');
  const legendTxt = d.getElementById('legend-items').textContent;
  assert.equal(d.querySelectorAll('#legend-items .legend-route').length, 1, 'no target legend row');
  assert(legendTxt.includes('Walk stop: listing') && !legendTxt.includes('Walk stop: target'));
  // each stop keeps its own zip in the Google links
  const lw = link('walk-stops');
  assert.equal(lw.searchParams.get('origin'), '20 E 91st St, New York, NY 10128');
  assert.equal(lw.searchParams.get('destination'), '10 E 63rd St, New York, NY 10065');
  assert.equal(link('transit-to-first').searchParams.get('destination'), '20 E 91st St, New York, NY 10128');
  assert(panel.textContent.includes('Walk stops 1 to 2'));
  // and off again
  rs.value = ''; rs.dispatchEvent(new w.Event('change'));
  await new Promise(r => setTimeout(r, 20));
  assert(!state.layers['route-line'] && panel.classList.contains('hidden'));
  noPageErrors(state, 'listings-only walk');
  console.log('ok  listings-only walk');

  // directions fail -> straight dashed line
  const r3 = await run(false, { directionsFail: true });
  const rs3 = r3.dom.window.document.getElementById('filter-route');
  rs3.value = 'walk-10028'; rs3.dispatchEvent(new r3.dom.window.Event('change'));
  await new Promise(r => setTimeout(r, 50));
  assert(r3.state.paint['route-line']['line-dasharray'], 'dashed fallback');
  assert.equal(r3.state.sources['route-line'].data.geometry.coordinates.length, 4);
  const t3 = r3.dom.window.document.getElementById('route-panel').textContent;
  assert(t3.includes('about ') && t3.includes('didn’t load'), t3);
  // no routes -> control hidden
  const r4 = await run(false, { noRoutes: true });
  assert(r4.dom.window.document.getElementById('route-control').classList.contains('hidden'));
  // slow routes -> listings show first, route control appears when they arrive
  const r5 = await run(false, { slowRoutes: true });
  assert(r5.state.listingsAt && r5.state.listingsAt < r5.state.routesAt, 'map did not wait for routes');
  assert(!r5.dom.window.document.getElementById('route-control').classList.contains('hidden'), 'control after slow routes');
  // no start point stored -> only the stops link, under its old name
  const r6 = await run(false, { noStart: true });
  const rs6 = r6.dom.window.document.getElementById('filter-route');
  rs6.value = 'walk-10028'; rs6.dispatchEvent(new r6.dom.window.Event('change'));
  await new Promise(r => setTimeout(r, 50));
  const a6 = r6.dom.window.document.querySelectorAll('#route-panel .route-panel-actions a');
  assert.equal(a6.length, 1);
  assert.equal(a6[0].dataset.link, 'walk-stops');
  assert(a6[0].textContent.includes('Walk it in Google Maps'));
  noPageErrors(r6.state, 'no start point');
  console.log('ok  walking route fallbacks');

  // ---------- Database functions missing ----------
  const r2 = await run(true);
  const d2 = r2.dom.window.document;
  assert(r2.state.layers['listings-points'], 'map still loads');
  assert(!r2.state.layers['targets-points']);
  assert.equal(r2.state.sources.listings.data.features.length, 5);
  d2.querySelectorAll('.bldg-control').forEach(el => assert(el.classList.contains('hidden'), 'controls hidden: ' + el.id));
  assert(!r2.dom.window.createMultiUnitPopupContent(JSON.parse(JSON.stringify(r2.state.sources.listings.data.features[0].properties))).includes('bldg-card'));
  console.log('ok  map still works without the building functions');
  console.log('All map checks passed');
  process.exit(0);
})().catch(e => { console.error('FAIL', e.message); process.exit(1); });
