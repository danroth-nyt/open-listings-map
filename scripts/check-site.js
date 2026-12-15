// Checks the built _site folder the way GitHub Pages will serve it:
// every page is there, config.js sets a Mapbox key, and every local
// file a page loads (src= or href=) was copied into _site.
// Run after scripts/build-site.sh: node scripts/check-site.js [_site]
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const site = process.argv[2] || '_site';
const problems = [];

for (const page of ['index.html', 'map.html', 'config.js']) {
  if (!fs.existsSync(path.join(site, page))) problems.push(`${page} is missing from ${site}`);
}

const configFile = path.join(site, 'config.js');
if (fs.existsSync(configFile)) {
  const sandbox = { window: {} };
  try {
    vm.runInNewContext(fs.readFileSync(configFile, 'utf8'), sandbox);
    const token = sandbox.window.MAP_CONFIG && sandbox.window.MAP_CONFIG.mapboxToken;
    if (typeof token !== 'string' || !token) problems.push('config.js does not set window.MAP_CONFIG.mapboxToken');
  } catch (e) {
    problems.push(`config.js does not run: ${e.message}`);
  }
}

for (const page of fs.readdirSync(site).filter(f => f.endsWith('.html'))) {
  const html = fs.readFileSync(path.join(site, page), 'utf8');
  for (const m of html.matchAll(/\b(?:src|href)="([^"]+)"/g)) {
    const ref = m[1];
    if (/^(https?:|\/\/|#|mailto:|tel:|javascript:|data:)/i.test(ref) || ref.includes('${')) continue;
    const local = ref.split(/[?#]/)[0];
    if (!local) continue;
    if (!fs.existsSync(path.join(site, local))) problems.push(`${page} loads ${local}, which is not in ${site}`);
  }
}

if (problems.length) {
  problems.forEach(p => console.error('::error::' + p));
  process.exit(1);
}
console.log(`Site in ${site} looks complete`);
