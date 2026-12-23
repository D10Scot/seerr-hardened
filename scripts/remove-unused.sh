#!/bin/sh
# Build stage, run in /src after `pnpm prune --prod` (KD-009). Deletes packages the running server does not use, so their
# code is not shipped. pnpm-lock.yaml is not touched. scripts/check-removed.js states separately what must be gone.
#   tar, node-gyp                    install-time only (sqlite3 deps/extract.js, node-gyp builds)
#   cross-spawn, foreground-child    reached only from glob's command line (bin.mjs), not the glob library
#   preview-email and its own deps   email preview, which seerr turns off; email-templates loads it inside try/catch.
#                                    The overlay lockfile (KD-001) no longer installs it; kept here as a second check.
# Kept on purpose: parse5 (cheerio loads it).
set -eu
cd node_modules/.pnpm
rm -rf tar@* node-gyp@* cross-spawn@* foreground-child@* execa@* run-applescript@5.* display-notification@* \
  preview-email@* mailparser@* nodemailer@9.*
# sqlite3 build tree: keep the compiled add-on, drop objects, static libraries and the unpacked SQLite source.
for b in sqlite3@*/node_modules/sqlite3/build; do
  find "${b}" -type f ! -path "${b}/Release/node_sqlite3.node" -delete
  find "${b}" -depth -type d -empty -delete
  test -f "${b}/Release/node_sqlite3.node"
done
cd ..
# Also clears the links left by the Dockerfile's earlier @next+swc deletion.
find . -xtype l -delete
