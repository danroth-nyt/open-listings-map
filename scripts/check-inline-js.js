// Syntax-checks the JavaScript inside each page's <script> tags, so a
// broken edit fails the pull request instead of blanking the live map.
// Run: node scripts/check-inline-js.js index.html map.html
const fs = require('fs');
const vm = require('vm');

const files = process.argv.slice(2);
let failed = false;

for (const file of files) {
  const html = fs.readFileSync(file, 'utf8');
  let count = 0;
  for (const m of html.matchAll(/<script(\s[^>]*)?>([\s\S]*?)<\/script>/gi)) {
    const attrs = m[1] || '';
    if (/\bsrc=/i.test(attrs)) continue;
    const type = (attrs.match(/\btype=["']?([^"'\s>]+)/i) || [])[1];
    if (type && !/^(text\/javascript|module|application\/javascript)$/i.test(type)) continue;
    count++;
    const line = html.slice(0, m.index).split('\n').length;
    try {
      new vm.Script(m[2], { filename: `${file} (script starting line ${line})` });
    } catch (e) {
      failed = true;
      const where = (e.stack || '').split('\n')[0];
      console.error(`::error file=${file},line=${line}::${e.name}: ${e.message} (${where})`);
    }
  }
  console.log(`${file}: ${count} inline script(s) checked`);
}

process.exit(failed ? 1 : 0);
