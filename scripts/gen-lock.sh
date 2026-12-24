#!/bin/sh
# Regenerates lock/package.json, lock/pnpm-lock.yaml and lock/upstream.sha256 (KD-001) from the upstream commit and the
# pnpm tarball pinned in the Dockerfile. Needs git, node (22 or later), curl and network access. Installs nothing.
# Usage: sh scripts/gen-lock.sh
#
# Dependencies the overrides newly pull in are resolved as of RESOLVE_CUTOFF, so a later run gives the same result.
# It is also the cooldown: it must be at least 7 days old (STANDARD 6.2), and the script refuses a younger one.
# Move it forward only when an override needs a release newer than this.
set -eu
RESOLVE_CUTOFF=2026-12-16T00:00:00Z

# Minutes since the cutoff, which is what pnpm takes.
age=$(node -e 'process.stdout.write(String(Math.floor((Date.now() - Date.parse(process.argv[1])) / 60000)))' "${RESOLVE_CUTOFF}")
test "${age}" -ge $((7 * 24 * 60)) \
  || { echo "gen-lock: RESOLVE_CUTOFF ${RESOLVE_CUTOFF} is less than 7 days old; releases that new are not adopted" >&2; exit 1; }

repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

commit=$(sed -n 's/^ARG APP_COMMIT=\([0-9a-f]\{40\}\)$/\1/p' "${repo}/Dockerfile")
pnpm_url=$(sed -n 's|^ADD --checksum=sha256:[0-9a-f]\{64\} \(https://registry\.npmjs\.org/pnpm/-/pnpm-[0-9.]*\.tgz\) .*|\1|p' "${repo}/Dockerfile")
pnpm_sha=$(sed -n 's|^ADD --checksum=sha256:\([0-9a-f]\{64\}\) https://registry\.npmjs\.org/pnpm/.*|\1|p' "${repo}/Dockerfile")
test -n "${commit}" && test -n "${pnpm_url}" && test -n "${pnpm_sha}"

git -C "${tmp}" init -q src
git -C "${tmp}/src" fetch -q --depth 1 https://github.com/seerr-team/seerr.git "${commit}"
git -C "${tmp}/src" checkout -q FETCH_HEAD
test "$(git -C "${tmp}/src" rev-parse HEAD)" = "${commit}"
( cd "${tmp}/src" && shasum -a 256 package.json pnpm-lock.yaml ) > "${tmp}/upstream.sha256"

curl -fsSL -o "${tmp}/pnpm.tgz" "${pnpm_url}"
echo "${pnpm_sha}  ${tmp}/pnpm.tgz" | shasum -a 256 -c - >/dev/null
mkdir "${tmp}/pnpm" "${tmp}/home"
tar xzf "${tmp}/pnpm.tgz" -C "${tmp}/pnpm" --strip-components=1

node -e '
const fs = require("fs");
const p = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
p.pnpm.patchedDependencies = { ...p.pnpm.patchedDependencies, "domutils@4.1.2": "patches/domutils@4.1.2.patch" };
Object.assign(p.pnpm.overrides, {
  "email-templates>preview-email": "-",
  "email-templates>nodemailer": "10.2.1",
  "cross-spawn@7": "7.1.2",
  "parse5@7": "8.1.1",
  "tar@7": "8.1.8",
  "domutils@3": "4.1.2",
});
fs.writeFileSync(process.argv[1], JSON.stringify(p, null, 2) + "\n");
' "${tmp}/src/package.json"

cp -R "${repo}/patches" "${tmp}/src/patches"

# A clean environment, so no user npm or pnpm configuration changes the result.
( cd "${tmp}/src" && env -i PATH="${PATH}" HOME="${tmp}/home" CI=true npm_config_manage_package_manager_versions=false \
    node "${tmp}/pnpm/bin/pnpm.cjs" install --lockfile-only --ignore-scripts --config.engine-strict=false \
      --config.minimumReleaseAge="${age}" --store-dir "${tmp}/store" --cache-dir "${tmp}/cache" )

mkdir -p "${repo}/lock"
cp "${tmp}/src/package.json" "${tmp}/src/pnpm-lock.yaml" "${tmp}/upstream.sha256" "${repo}/lock/"
echo "wrote ${repo}/lock; now update scripts/check-overlay.js if the set of changed packages differs"
