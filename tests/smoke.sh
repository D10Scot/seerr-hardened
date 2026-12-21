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
# seerr's mail path: its direct nodemailer (10.2.1) transport must work with email-templates (render a seerr template, send via jsonTransport).
docker exec "${CONTAINER}" node -e "
const Email = require('email-templates');
const nodemailer = require('nodemailer');
const email = new Email({
  message: { from: { name: 'Seerr', address: 'seerr@example.com' } },
  send: true,
  preview: false,
  transport: nodemailer.createTransport({ jsonTransport: true }),
});
email.send({
  template: '/app/dist/templates/email/test-email',
  message: { to: 'user@example.com' },
  locals: { body: 'smoke', applicationUrl: 'http://localhost:5055', applicationTitle: 'Seerr', logoUrl: undefined, recipientName: 'user', recipientEmail: 'user@example.com' },
}).then((r) => {
  const m = JSON.parse(r.message);
  if (!m.html || !m.html.includes('smoke')) throw new Error('rendered mail missing body');
  console.log('email render+send ok');
}).catch((e) => { console.error(e); process.exit(1); });
"
