#!/bin/sh
# Extra probes, run by the central smoke job against the already-running hardened container.
# Proves the native add-ons compiled in the build load and work under the hardened flags.
set -eu
docker exec "${CONTAINER}" node -e "
const bcrypt = require('bcrypt');
const sqlite3 = require('sqlite3');
const sharp = require('sharp');
const h = bcrypt.hashSync('smoke', 4);
if (!bcrypt.compareSync('smoke', h)) throw new Error('bcrypt compare failed');
const db = new sqlite3.Database(':memory:');
db.get('select sqlite_version() as v', (e, r) => {
  if (e) throw e;
  console.log('sqlite', r.v);
  sharp({create: {width: 4, height: 4, channels: 3, background: '#000'}}).png().toBuffer()
    .then(b => { if (!b.length) throw new Error('sharp empty'); console.log('sharp ok'); })
    .catch(err => { console.error(err); process.exit(1); });
});
"
# committag.json (which the version endpoint serves) must hold a full 40-hex commit. This does not compare it with the
# image's org.opencontainers.image.revision label; the Dockerfile writes both from the same APP_COMMIT.
docker exec "${CONTAINER}" node -e "
const c = require('/app/committag.json').commitTag;
if (!/^[0-9a-f]{40}\$/.test(c)) throw new Error('bad commitTag ' + c);
"
# The overlay lockfile (KD-001): versions in the running image and in the lockfile it ships. tar and cross-spawn are
# build-time only here (KD-009), so they are asserted absent; the build asserts the versions it installed
# (scripts/check-overlay.js). Next's own bundled copies are not covered (KD-010).
docker exec "${CONTAINER}" node -e "
const fs = require('fs');
const path = require('path');
const { createRequire } = require('module');
const app = createRequire('/app/package.json');
const templates = createRequire(app.resolve('email-templates'));
const cheerio = createRequire(createRequire(templates.resolve('juice')).resolve('cheerio'));
const cssSelect = createRequire(createRequire(cheerio.resolve('cheerio-select')).resolve('css-select'));
const cheerioParser = createRequire(cheerio.resolve('htmlparser2'));
const textParser = createRequire(createRequire(templates.resolve('html-to-text')).resolve('htmlparser2'));
const version = (load, name) => {
  let dir = path.dirname(load.resolve(name));
  for (;;) {
    const file = path.join(dir, 'package.json');
    if (fs.existsSync(file)) {
      const pkg = JSON.parse(fs.readFileSync(file, 'utf8'));
      if (pkg.name === name) return pkg.version;
    }
    if (dir === path.dirname(dir)) throw new Error('no package.json for ' + name);
    dir = path.dirname(dir);
  }
};
for (const [from, load, name, want] of [
  ['the app', app, 'nodemailer', '10.2.1'],
  ['email-templates', templates, 'nodemailer', '10.2.1'],
  ['cheerio', cheerio, 'parse5', '8.1.1'],
  ['cheerio', cheerio, 'domutils', '4.1.2'],
  ['css-select', cssSelect, 'domutils', '4.1.2'],
  ['the htmlparser2 that cheerio loads', cheerioParser, 'domutils', '4.1.2'],
  ['the htmlparser2 that html-to-text loads', textParser, 'domutils', '4.1.2'],
]) {
  const have = version(load, name);
  if (have !== want) throw new Error(from + ' loads ' + name + ' ' + have + ', not ' + want);
}
const dirs = fs.readdirSync('/app/node_modules/.pnpm');
if (dirs.length < 500) throw new Error('only ' + dirs.length + ' entries in node_modules/.pnpm');
for (const dir of dirs) {
  if (/^(preview-email|mailparser|tar|cross-spawn)@/.test(dir)) throw new Error(dir + ' is in the image');
  if (/^nodemailer@/.test(dir) && !/^nodemailer@10\\.2\\.1(_|\$)/.test(dir)) throw new Error(dir + ' is in the image');
  // 2.8.0 is for the dependents that declare ^2; no 3.x may be present.
  if (/^domutils@/.test(dir) && !/^domutils@(4\\.1\\.2_patch_hash=[0-9a-f]+|2\\.8\\.0)\$/.test(dir)) throw new Error(dir + ' is in the image');
}
const lock = fs.readFileSync('/usr/share/doc/seerr/pnpm-lock.yaml', 'utf8');
for (const entry of ['nodemailer@10.2.1', 'tar@8.1.8', 'cross-spawn@7.1.2', 'parse5@8.1.1', 'domutils@4.1.2']) {
  if (!lock.includes('\n  ' + entry + ':')) throw new Error('shipped lockfile lacks ' + entry);
}
if (lock.includes('\n  domutils@3.')) throw new Error('shipped lockfile still lists domutils 3');
if (lock.includes('\n  preview-email@')) throw new Error('shipped lockfile still lists preview-email');
console.log('overlay versions ok');
"
# Mail: render every seerr template with email-templates and seerr's direct nodemailer, into jsonTransport. Nothing is
# sent, so delivery over SMTP (and TLS, auth and PGP) is not tested.
# Nor is CSS inlining: email-templates does not apply <style> blocks by default and seerr's templates link no stylesheet.
docker exec "${CONTAINER}" node -e "
const fs = require('fs');
const Email = require('email-templates');
const nodemailer = require('nodemailer');
const root = '/app/dist/templates/email';
const email = new Email({
  message: { from: { name: 'Seerr', address: 'seerr@example.com' } },
  send: true,
  preview: false,
  transport: nodemailer.createTransport({ jsonTransport: true }),
});
const locals = {
  body: 'smoke-body', applicationUrl: 'http://localhost:5055', applicationTitle: 'smoke-title', logoUrl: undefined,
  recipientName: 'user', recipientEmail: 'user@example.com', event: 'smoke-event', mediaName: 'smoke-media',
  mediaExtra: [{ name: 'Requested', value: 'x' }], extra: [{ name: 'Reported', value: 'x' }], imageUrl: undefined,
  timestamp: 'now', requestedBy: 'user', reportedBy: 'user', issueDescription: 'smoke-issue',
  issueComment: 'smoke-comment', issueType: 'video', actionUrl: 'http://localhost:5055/x',
  password: 'not-a-real-password', resetPasswordLink: 'http://localhost:5055/reset',
};
const names = fs.readdirSync(root).sort();
const expected = ['generatedpassword', 'media-issue', 'media-request', 'resetpassword', 'test-email'];
if (names.join() !== expected.join()) throw new Error('email templates are ' + names.join() + '; update this test');
(async () => {
  for (const name of names) {
    const sent = await email.send({ template: root + '/' + name, message: { to: 'user@example.com' }, locals });
    const m = JSON.parse(sent.message);
    if (!m.subject || !m.subject.includes('smoke-title')) throw new Error(name + ': bad subject ' + m.subject);
    if (!m.html || !m.html.includes('smoke-title')) throw new Error(name + ': html not rendered');
    if (name === 'test-email' && !m.html.includes('smoke-body')) throw new Error('rendered mail missing body');
    console.log('email rendered', name);
  }
})().catch((e) => { console.error(e); process.exit(1); });
"
