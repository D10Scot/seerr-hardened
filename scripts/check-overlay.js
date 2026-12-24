'use strict';
// Gate for the overlay lockfile (KD-001). The build installs lock/ instead of upstream's package.json and pnpm-lock.yaml.
//   node check-overlay.js before <upstream dir> <lock dir>   upstream is what lock/ was generated from, and lock/ differs
//                                                            from it only as listed below
//   node check-overlay.js installed <upstream dir> <lock dir>   the frozen install used lock/
// The expected difference is written out here, not generated with lock/, so a change to it is reviewed as code.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const OVERRIDES = {
  'email-templates>preview-email': '-',
  'email-templates>nodemailer': '10.2.1',
  'cross-spawn@7': '7.1.2',
  'parse5@7': '8.1.1',
  'tar@7': '8.1.8',
  'domutils@3': '4.1.2',
};
// Our one source patch: domutils 4 dropped the domhandler re-exports css-select and cheerio-select call. pnpm records the
// sha256 of the patch file in the lockfile.
const PATCH = { name: 'domutils@4.1.2', path: 'patches/domutils@4.1.2.patch', sha256: '64a3e3eea54c19dd3d08f9caed2a091903aa890f5408eea03b21758d060b72c3' };
const PATCHED = `4.1.2(patch_hash=${PATCH.sha256})`;
// Versions that must be installed, and names of which no other version may be. parse5 6 belongs to a type-only dependency;
// domutils 2.8.0 is what the dependents that declare ^2 get.
const REQUIRED = ['tar@8.1.8', 'cross-spawn@7.1.2', 'parse5@8.1.1', 'nodemailer@10.2.1', 'domutils@4.1.2'];
const ONLY = { tar: ['8.1.8'], 'cross-spawn': ['7.1.2'], parse5: ['8.1.1', '6.0.1'], nodemailer: ['10.2.1'], 'preview-email': [], mailparser: [], domutils: ['4.1.2', '2.8.0'] };

// Packages only in the overlay: the exact packages and snapshots blocks, integrity included.
const ADDED_PACKAGES = {
  'cross-spawn@7.1.2': [
    '  cross-spawn@7.1.2:',
    '    resolution: {integrity: sha512-8BPK2r+sKWC8sDinRwLwrFMq2lXTBBwzYYEB9LiCznfMurOi4FOvQflq3XOLGG+HPdMSVpe+k/s96+AtDEOgPg==}',
    "    engines: {node: '>= 8'}",
  ],
  'dom-serializer@3.2.0': [
    '  dom-serializer@3.2.0:',
    '    resolution: {integrity: sha512-qSwy2wBIDAEcElArdIvo2TIarfWJuyKrtmNFPQ43l3ADeEdvXxTcmjFKb+Xw+1ryolATMQLCsecVnypTnFeHKg==}',
    "    engines: {node: '>=20.19.0'}",
  ],
  'domelementtype@3.0.0': [
    '  domelementtype@3.0.0:',
    '    resolution: {integrity: sha512-umCQid3jKbDmVjx8jGaW7uUykm4DEUeyV21hPxNMo2nV955DhUThwqyOIDtreepP31hl84X7G5U9ZfsWvIB3Pg==}',
    "    engines: {node: '>=20.19.0'}",
  ],
  'domhandler@6.0.1': [
    '  domhandler@6.0.1:',
    '    resolution: {integrity: sha512-gYzvtM72ZtxQO0T048kd6HWSbbGCNOUwcnfQ01cqIJ4X2IYKFFHZ5mKvrQETcFXxsRObZulDaKmy//R7TPtsBg==}',
    "    engines: {node: '>=20.19.0'}",
  ],
  'domutils@4.1.2': [
    '  domutils@4.1.2:',
    '    resolution: {integrity: sha512-oSgrKh9KaGyxAsJSThQksmgAExC1H+pns6jiR63KYshmOIO96L5mt77RwcjsVT9SyRH/AyjLOVqORK49HQ+XAg==}',
    "    engines: {node: '>=20.19.0'}",
  ],
  'entities@9.0.0': [
    '  entities@9.0.0:',
    '    resolution: {integrity: sha512-oJFNDJg3kTPwAD1cNn2+WmUq4wFoo09npc3Ydf1D7ED4smRiWrsKnaLxykrTWgyGEcusc87P5dxlAleol9kpkg==}',
    "    engines: {node: '>=20.19.0'}",
  ],
  'parse5@8.1.1': [
    '  parse5@8.1.1:',
    '    resolution: {integrity: sha512-EcR/6WDcU7b2N3vQSxKALCk9lXGtUMQxXio008OEMBE0kavu/7JLfBEeFPzi43nMqVDSbEn3QCK+BMCc9zO//w==}',
  ],
  'tar@8.1.8': [
    '  tar@8.1.8:',
    '    resolution: {integrity: sha512-VXHSeNtzzt82VTI7WeGKcCtH1KiYYYcGk6aghfJpVlIlqxzM6TV9oI7cgJede3gEOkUMDHXBQZ8vnvr7ztvSLw==}',
    "    engines: {node: '>=22'}",
  ],
};
const ADDED_SNAPSHOTS = {
  'cross-spawn@7.1.2': [
    '  cross-spawn@7.1.2:',
    '    dependencies:',
    '      path-key: 3.1.1',
    '      shebang-command: 2.0.0',
    '      which: 2.0.2',
  ],
  'dom-serializer@3.2.0': [
    '  dom-serializer@3.2.0:',
    '    dependencies:',
    '      domelementtype: 3.0.0',
    '      domhandler: 6.0.1',
    '      entities: 9.0.0',
  ],
  'domelementtype@3.0.0': [
    '  domelementtype@3.0.0: {}',
  ],
  'domhandler@6.0.1': [
    '  domhandler@6.0.1:',
    '    dependencies:',
    '      domelementtype: 3.0.0',
  ],
  [`domutils@${PATCHED}`]: [
    `  domutils@${PATCHED}:`,
    '    dependencies:',
    '      dom-serializer: 3.2.0',
    '      domelementtype: 3.0.0',
    '      domhandler: 6.0.1',
  ],
  'entities@9.0.0': [
    '  entities@9.0.0: {}',
  ],
  'parse5@8.1.1': [
    '  parse5@8.1.1:',
    '    dependencies:',
    '      entities: 9.0.0',
  ],
  'tar@8.1.8': [
    '  tar@8.1.8: {}',
  ],
};
const REMOVED_PACKAGES = [
  "'@isaacs/fs-minipass@4.0.1'", "'@selderee/plugin-htmlparser2@0.12.0'", "'@zone-eu/mailsplit@5.4.16'",
  'bundle-name@4.1.1', 'chownr@3.0.0', 'cross-spawn@7.0.6', 'deepmerge-ts@8.0.2', 'default-browser-id@5.0.1',
  'default-browser@5.5.1', 'define-lazy-prop@3.0.0', 'display-notification@3.0.0', 'domutils@3.1.0', 'domutils@3.2.2',
  'encoding-japanese@2.3.0', 'entities@6.0.1', 'escape-string-applescript@3.0.0', 'execa@5.1.1', 'get-port@7.2.0',
  'get-stream@6.0.1', 'he@1.2.0', 'html-to-text@10.0.1', 'htmlparser2@10.1.0', 'human-signals@2.1.0',
  'is-docker@3.0.0', 'is-inside-container@1.0.0', 'is-wsl@3.1.1', 'leac@0.7.0', 'libbase64@1.3.0', 'libmime@5.4.3',
  'libqp@2.1.1', 'linkify-it@5.0.2', 'mailparser@3.9.20', 'nodemailer@7.0.13', 'nodemailer@9.1.1', 'open@10.2.0',
  'p-event@6.0.1', 'p-timeout@6.1.4', 'p-wait-for@5.0.2', 'parse5@7.3.0', 'parseley@0.13.1', 'peberminta@0.10.0',
  'preview-email@3.4.1', 'punycode.js@2.3.1', 'run-applescript@5.0.0', 'run-applescript@7.1.0', 'selderee@0.12.0',
  'tar@7.5.22', 'uc.micro@2.1.0', 'wsl-utils@0.1.0', 'yallist@5.0.0',
];
const REMOVED_SNAPSHOTS = [
  "'@isaacs/fs-minipass@4.0.1'", "'@selderee/plugin-htmlparser2@0.12.0(selderee@0.12.0)'",
  "'@zone-eu/mailsplit@5.4.16'", 'bundle-name@4.1.1', 'chownr@3.0.0', 'cross-spawn@7.0.6', 'deepmerge-ts@8.0.2',
  'default-browser-id@5.0.1', 'default-browser@5.5.1', 'define-lazy-prop@3.0.0', 'display-notification@3.0.0',
  'domutils@3.1.0', 'domutils@3.2.2', 'encoding-japanese@2.3.0', 'entities@6.0.1', 'escape-string-applescript@3.0.0', 'execa@5.1.1',
  'get-port@7.2.0', 'get-stream@6.0.1', 'he@1.2.0', 'html-to-text@10.0.1', 'htmlparser2@10.1.0',
  'human-signals@2.1.0', 'is-docker@3.0.0', 'is-inside-container@1.0.0', 'is-wsl@3.1.1', 'leac@0.7.0',
  'libbase64@1.3.0', 'libmime@5.4.3', 'libqp@2.1.1', 'linkify-it@5.0.2', 'mailparser@3.9.20', 'nodemailer@7.0.13',
  'nodemailer@9.1.1', 'open@10.2.0', 'p-event@6.0.1', 'p-timeout@6.1.4', 'p-wait-for@5.0.2', 'parse5@7.3.0',
  'parseley@0.13.1', 'peberminta@0.10.0', 'preview-email@3.4.1', 'punycode.js@2.3.1', 'run-applescript@5.0.0',
  'run-applescript@7.1.0', 'selderee@0.12.0', 'tar@7.5.22', 'uc.micro@2.1.0', 'wsl-utils@0.1.0', 'yallist@5.0.0',
];
// Snapshots present in both whose dependency edges change: [upstream line, overlay line or null for a dropped line].
const parse5 = [['      parse5: 7.3.0', '      parse5: 8.1.1']];
const crossSpawn = [['      cross-spawn: 7.0.6', '      cross-spawn: 7.1.2']];
const tar = [['      tar: 7.5.22', '      tar: 8.1.8']];
const domutils = [['      domutils: 3.1.0', `      domutils: ${PATCHED}`]];
const EDITED_SNAPSHOTS = {
  'cheerio-select@2.1.0': domutils,
  'cheerio@1.0.0': [...parse5, ...domutils],
  'css-select@5.1.0': domutils,
  'htmlparser2@8.0.2': domutils,
  'htmlparser2@9.1.0': domutils,
  'parse5-htmlparser2-tree-adapter@7.1.0': parse5,
  'parse5-parser-stream@7.1.2': parse5,
  'eslint@9.39.3(jiti@2.6.1)': crossSpawn,
  'execa@4.1.0': crossSpawn,
  'foreground-child@3.2.1': crossSpawn,
  'node-gyp@12.2.0': tar,
  'sqlite3@6.0.1': tar,
  'email-templates@13.0.1': [
    ['      nodemailer: 7.0.13', '      nodemailer: 10.2.1'],
    ['    optionalDependencies:', null],
    ['      preview-email: 3.4.1', null],
  ],
};
// Registry metadata that pnpm records on a re-resolve: exactly these lines, on exactly these packages.
const GLIBC = '    libc: [glibc]';
const MUSL = '    libc: [musl]';
const ADDED_LINES = {
  '@img/sharp-libvips-linux-arm64@1.3.4': GLIBC,
  '@img/sharp-libvips-linux-arm@1.3.4': GLIBC,
  '@img/sharp-libvips-linux-ppc64@1.3.4': GLIBC,
  '@img/sharp-libvips-linux-riscv64@1.3.4': GLIBC,
  '@img/sharp-libvips-linux-s390x@1.3.4': GLIBC,
  '@img/sharp-libvips-linux-x64@1.3.4': GLIBC,
  '@img/sharp-libvips-linuxmusl-arm64@1.3.4': MUSL,
  '@img/sharp-libvips-linuxmusl-x64@1.3.4': MUSL,
  '@img/sharp-linux-arm64@0.35.5': GLIBC,
  '@img/sharp-linux-arm@0.35.5': GLIBC,
  '@img/sharp-linux-ppc64@0.35.5': GLIBC,
  '@img/sharp-linux-riscv64@0.35.5': GLIBC,
  '@img/sharp-linux-s390x@0.35.5': GLIBC,
  '@img/sharp-linux-x64@0.35.5': GLIBC,
  '@img/sharp-linuxmusl-arm64@0.35.5': MUSL,
  '@img/sharp-linuxmusl-x64@0.35.5': MUSL,
  '@next/swc-linux-arm64-gnu@16.4.2': GLIBC,
  '@next/swc-linux-arm64-musl@16.4.2': MUSL,
  '@next/swc-linux-x64-gnu@16.4.2': GLIBC,
  '@next/swc-linux-x64-musl@16.4.2': MUSL,
  '@swc/core-linux-arm64-gnu@1.6.5': GLIBC,
  '@swc/core-linux-arm64-musl@1.6.5': MUSL,
  '@swc/core-linux-x64-gnu@1.6.5': GLIBC,
  '@swc/core-linux-x64-musl@1.6.5': MUSL,
  '@unrs/resolver-binding-linux-arm64-gnu@1.11.1': GLIBC,
  '@unrs/resolver-binding-linux-arm64-musl@1.11.1': MUSL,
  '@unrs/resolver-binding-linux-ppc64-gnu@1.11.1': GLIBC,
  '@unrs/resolver-binding-linux-riscv64-gnu@1.11.1': GLIBC,
  '@unrs/resolver-binding-linux-riscv64-musl@1.11.1': MUSL,
  '@unrs/resolver-binding-linux-s390x-gnu@1.11.1': GLIBC,
  '@unrs/resolver-binding-linux-x64-gnu@1.11.1': GLIBC,
  '@unrs/resolver-binding-linux-x64-musl@1.11.1': MUSL,
  'glob@13.0.6': '    deprecated: Old versions of glob are not supported, and contain widely publicized security vulnerabilities, which have been fixed in the current version. Please update. Support for old versions may be purchased (at exorbitant rates) by contacting i@izs.me',
};

const [mode, upstream, lock] = process.argv.slice(2);
const read = (dir, file) => fs.readFileSync(path.join(dir, file), 'utf8');
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const problems = [];
function finish(gate, ok) {
  if (problems.length) {
    for (const p of problems.slice(0, 20)) console.error(`GATE ${gate}: ${p}`);
    process.exit(1);
  }
  console.log(`${gate}: ok (${ok})`);
}

// pnpm's block YAML: top-level sections, each a map of entries indented by two spaces, kept as their lines.
function parse(text) {
  const sections = {};
  let section = null;
  let entry = null;
  for (const line of text.split('\n')) {
    if (!line.trim()) continue;
    if (!line.startsWith(' ')) {
      const name = line.split(':')[0];
      if (sections[name]) problems.push(`section ${name} appears twice`);
      section = sections[name] = new Map([['', [line]]]);
      entry = null;
    } else if (/^ {2}\S/.test(line)) {
      let key = line.trim().replace(/:( \{\})?$/, '');
      if (!['packages', 'snapshots'].includes(section.get('')[0].split(':')[0])) key = line.trim().split(': ')[0].replace(/:$/, '');
      key = key.replace(/^'(.*)'$/, '$1');
      if (section.has(key)) problems.push(`entry ${key} appears twice`);
      entry = [line];
      section.set(key, entry);
    } else {
      (entry || section.get('')).push(line);
    }
  }
  return sections;
}

// email-templates' snapshot key carries its resolved peers.
const editFor = (key) => EDITED_SNAPSHOTS[key.startsWith('email-templates@13.0.1(') ? 'email-templates@13.0.1' : key];

function compareSection(name, before, after, added, removed, edit, addedLines = {}) {
  const unquote = (k) => k.replace(/^'(.*)'$/, '$1');
  const addedMap = new Map(Object.entries(added).map(([k, v]) => [unquote(k), v]));
  const removedSet = new Set(removed.map(unquote));
  for (const [key, lines] of after) {
    if (!before.has(key)) {
      if (!addedMap.has(key)) problems.push(`${name}: ${key} is added and is not an allowed addition`);
      else if (!same(lines, addedMap.get(key))) problems.push(`${name}: ${key} differs from the pinned block (version or integrity)`);
      continue;
    }
    let want = before.get(key);
    let have = lines;
    if (Object.hasOwn(addedLines, key)) {
      const at = have.indexOf(addedLines[key]);
      if (at < 0) problems.push(`${name}: ${key} lacks the expected line "${addedLines[key].trim().slice(0, 60)}"`);
      else have = have.toSpliced(at, 1);
    }
    for (const [from, to] of (edit && edit(key)) || []) {
      want = want.flatMap((l) => (l === from ? (to === null ? [] : [to]) : [l]));
    }
    if (!same(have, want)) problems.push(`${name}: ${key || '(header)'} differs from upstream in a way that is not allowed`);
  }
  for (const key of before.keys()) if (!after.has(key) && !removedSet.has(key)) problems.push(`${name}: ${key} is removed and is not an allowed removal`);
  for (const key of addedMap.keys()) if (!after.has(key)) problems.push(`${name}: expected addition ${key} is missing`);
  for (const key of removedSet) if (after.has(key)) problems.push(`${name}: ${key} should be gone`);
  for (const key of Object.keys(addedLines)) if (!after.has(key)) problems.push(`${name}: ${key}, which should gain a line, is missing`);
}

if (mode === 'before') {
  const pins = read(lock, 'upstream.sha256').trim().split('\n').map((l) => l.split(/\s+/));
  if (!same(pins.map((p) => p[1]).sort(), ['package.json', 'pnpm-lock.yaml'])) problems.push('lock/upstream.sha256 must list package.json and pnpm-lock.yaml');
  for (const [want, file] of pins) {
    const have = crypto.createHash('sha256').update(fs.readFileSync(path.join(upstream, file))).digest('hex');
    if (have !== want) problems.push(`upstream ${file} is ${have}, but lock/ was generated from ${want}; run: sh scripts/gen-lock.sh`);
  }
  finish('overlay-upstream', 'upstream matches lock/upstream.sha256');

  const pkg = JSON.parse(read(upstream, 'package.json'));
  Object.assign(pkg.pnpm.overrides, OVERRIDES);
  pkg.pnpm.patchedDependencies = { ...pkg.pnpm.patchedDependencies, [PATCH.name]: PATCH.path };
  const patchSha = crypto.createHash('sha256').update(fs.readFileSync(path.join(lock, '..', PATCH.path))).digest('hex');
  if (patchSha !== PATCH.sha256) problems.push(`${PATCH.path} is ${patchSha}, not the pinned ${PATCH.sha256}`);
  // Key order is not significant in package.json.
  const canon = (v) => (v && typeof v === 'object' && !Array.isArray(v)
    ? Object.fromEntries(Object.keys(v).sort().map((k) => [k, canon(v[k])])) : v);
  if (!same(canon(JSON.parse(read(lock, 'package.json'))), canon(pkg))) {
    problems.push('lock/package.json is not upstream package.json plus the allowed overrides');
  }

  const a = parse(read(upstream, 'pnpm-lock.yaml'));
  const b = parse(read(lock, 'pnpm-lock.yaml'));
  const patched = b.patchedDependencies;
  delete b.patchedDependencies;
  const wantPatched = [`  ${PATCH.name}:`, `    hash: ${PATCH.sha256}`, `    path: ${PATCH.path}`];
  if (!patched || patched.size !== 2 || !same(patched.get(PATCH.name), wantPatched)) problems.push('patchedDependencies is not exactly the pinned patch');
  if (!same(Object.keys(a), Object.keys(b))) problems.push('lockfile sections differ');
  for (const name of Object.keys(a)) {
    if (!b[name]) continue;
    if (name === 'overrides') {
      const added = Object.fromEntries(Object.entries(OVERRIDES).map(([k, v]) => {
        return [k, [`  ${k}: ${v === '-' ? "'-'" : v}`]];
      }));
      compareSection(name, a[name], b[name], added, []);
    } else if (name === 'packages') {
      compareSection(name, a[name], b[name], ADDED_PACKAGES, REMOVED_PACKAGES, null, ADDED_LINES);
    } else if (name === 'snapshots') {
      compareSection(name, a[name], b[name], ADDED_SNAPSHOTS, REMOVED_SNAPSHOTS, editFor);
    } else {
      compareSection(name, a[name], b[name], {}, []);
    }
  }
  if (!a.packages || a.packages.size < 500) problems.push('fewer than 500 packages read from the upstream lockfile');
  finish('overlay-diff', `${b.packages.size - 1} packages; only the allowed differences from upstream`);
} else if (mode === 'installed') {
  for (const file of ['package.json', 'pnpm-lock.yaml']) {
    if (read(upstream, file) !== read(lock, file)) problems.push(`${file} in the source tree is not lock/${file}, so upstream's was installed`);
  }
  const dirs = fs.readdirSync(path.join(upstream, 'node_modules/.pnpm'));
  if (dirs.length < 500) problems.push(`only ${dirs.length} entries in node_modules/.pnpm, so the tree was not read`);
  const installed = dirs.map((d) => /^((?:@[^+]+\+)?[^@]+)@([^_(]+)/.exec(d)).filter(Boolean);
  for (const want of REQUIRED) {
    if (!installed.some((m) => `${m[1]}@${m[2]}` === want)) problems.push(`${want} is not installed`);
  }
  for (const [, name, version] of installed) {
    if (Object.hasOwn(ONLY, name) && !ONLY[name].includes(version)) problems.push(`${name}@${version} is installed and the overlay excludes it`);
  }
  if (!dirs.includes(`domutils@4.1.2_patch_hash=${PATCH.sha256}`)) problems.push('domutils 4.1.2 is installed without the pinned patch');
  finish('overlay-installed', `${REQUIRED.join(', ')} installed from lock/`);
} else {
  console.error('usage: node check-overlay.js before|installed <upstream dir> <lock dir>');
  process.exit(2);
}
