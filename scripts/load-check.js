'use strict';
// Build stage: load, from the tree that ships, the main users of what remove-unused.sh touched, and query sqlite3.
// This runs on the build image, not under the hardened runtime flags; tests/smoke.sh does that. Usage: node load-check.js <app dir>
const { createRequire } = require('module');
const path = require('path');

const load = createRequire(path.resolve(process.argv[2], 'package.json'));
for (const name of ['bcrypt', 'sharp', 'typeorm', 'email-templates']) load(name);
const sqlite3 = load('sqlite3');
new sqlite3.Database(':memory:').get('select sqlite_version() as v', (e, row) => {
  if (e) throw e;
  console.log(`load-check: ok (sqlite ${row.v})`);
});
