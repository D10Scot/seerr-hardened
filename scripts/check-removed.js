'use strict';
// Gate: fails if a package removed by scripts/remove-unused.sh is still anywhere in a node_modules directory (as a
// directory or a link, under its own name or an alias), or if any link there is dangling. Usage: node check-removed.js <app dir>
const fs = require('fs');
const path = require('path');

// name -> major version that must be gone (null: every version)
const REMOVED = new Map([
  ['tar', null], ['node-gyp', null], ['cross-spawn', null], ['foreground-child', null], ['execa', null],
  ['run-applescript', '5'], ['display-notification', null], ['preview-email', null], ['mailparser', null],
  ['nodemailer', '9'],
]);
const problems = [];
let seen = 0;

function inspect(entry, linkName) {
  let pkg = {};
  try {
    pkg = JSON.parse(fs.readFileSync(path.join(entry, 'package.json'), 'utf8'));
  } catch (e) {
    if (e.code !== 'ENOENT' && e.code !== 'ENOTDIR') throw e;
  }
  seen += 1;
  for (const name of new Set([linkName, pkg.name])) {
    if (!REMOVED.has(name)) continue;
    const major = REMOVED.get(name);
    if (major === null || String(pkg.version).split('.')[0] === major) {
      problems.push(`${name}@${pkg.version || 'unknown'} is present at ${entry}`);
    }
  }
}

function walk(dir) {
  for (const d of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, d.name);
    if (d.isSymbolicLink() && !fs.existsSync(full)) problems.push(`dangling link ${full}`);
    const inModules = path.basename(dir) === 'node_modules';
    const inScope = path.basename(dir).startsWith('@') && path.basename(path.dirname(dir)) === 'node_modules';
    if ((inModules && !d.name.startsWith('.') && !d.name.startsWith('@')) || inScope) {
      inspect(full, inScope ? `${path.basename(dir)}/${d.name}` : d.name);
    }
    if (d.isDirectory()) walk(full);
  }
}

walk(path.join(process.argv[2], 'node_modules'));
if (seen < 100) problems.push(`only ${seen} packages found, so the tree was not read`);
if (problems.length) {
  for (const p of problems) console.error(`GATE removed-packages: ${p}`);
  process.exit(1);
}
console.log(`removed-packages: ok (${seen} package entries checked)`);
