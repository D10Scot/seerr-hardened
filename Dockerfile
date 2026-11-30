# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# renovate: datasource=github-tags depName=seerr-team/seerr versioning=semver
ARG APP_VERSION=v3.5.2
ARG APP_COMMIT=18a90b4ed962cc56abc9087e305da5c18a3c7275

# Node 22 (binary) comes from the DHI node -dev image; the C toolchain, python3 and git come
# from the DHI buildpack-deps -dev image. Both are Debian 13 with glibc 2.41, so the compiled add-ons match the runtime.
FROM dhi.io/node:22.23.5-debian13-dev@sha256:1882aad19de07f1ea983f6a2eb78f75d39c1d3e40a2fc2a1dada4da373e19ece AS nodedev

FROM dhi.io/buildpack-deps:trixie-debian13-dev@sha256:34f82081f80fa4dc36d700d90c618f9c2095fe9e68b2ec5f6a7f41347573469e AS build
ARG APP_VERSION
ARG APP_COMMIT
COPY --from=nodedev /usr/bin/node /usr/bin/node
COPY --from=nodedev /usr/lib/nodejs /usr/lib/nodejs
# pnpm 10.24.0 (upstream's packageManager) straight from the registry tarball, hash-pinned (sha512 of this file is
# 01ff8ae71b441990...; the registry's own dist.integrity matches). No corepack download, no npx;
# npm_config_manage_package_manager_versions=false stops pnpm re-fetching the packageManager version itself.
ADD --checksum=sha256:196f4bd174ebcbd99786b33452f144cb2dc32ef4e7138ed44491e9d43d702d75 https://registry.npmjs.org/pnpm/-/pnpm-10.24.0.tgz /tmp/pnpm.tgz
# Node headers for node-gyp, so it never downloads them. sqlite3 and bcrypt are N-API add-ons, whose ABI is stable across
# Node 22.x, so these headers need not track the DHI runtime's patch version. Hash from nodejs.org SHASUMS256.txt.
ADD --checksum=sha256:be890e343a72acd49e3b0491aefdc55400ed8a8fa29272d2d1ad19823e80035f https://nodejs.org/dist/v22.23.5/node-v22.23.5-headers.tar.gz /tmp/node-headers.tgz
ENV CI=true HUSKY=0 NEXT_TELEMETRY_DISABLED=1 CYPRESS_INSTALL_BINARY=0 \
    npm_config_manage_package_manager_versions=false \
    npm_config_build_from_source=true npm_config_nodedir=/opt/node-headers/node-v22.23.5 \
    NODE_OPTIONS=--max-old-space-size=4096
RUN set -eux \
 && mkdir -p /opt/pnpm /opt/node-headers /usr/local/bin \
 && tar xzf /tmp/pnpm.tgz -C /opt/pnpm --strip-components=1 \
 && chmod 0755 /opt/pnpm/bin/pnpm.cjs && ln -s /opt/pnpm/bin/pnpm.cjs /usr/local/bin/pnpm \
 && tar xzf /tmp/node-headers.tgz -C /opt/node-headers \
 && test -f "${npm_config_nodedir}/include/node/node_api.h"
# Fetch the pinned upstream source; fail unless the tag still resolves to APP_COMMIT.
WORKDIR /src
RUN set -eux \
 && git clone --depth 1 --branch "${APP_VERSION}" https://github.com/seerr-team/seerr.git . \
 && sed -i 's/"packageManager": *"pnpm@[^"]*"/"packageManager": "pnpm@10.23.0"/' package.json \
 && { test "$(git rev-parse HEAD)" = "${APP_COMMIT}" \
      || { echo "GATE tag-to-commit: ${APP_VERSION} resolves to $(git rev-parse HEAD), not the pinned APP_COMMIT ${APP_COMMIT}" >&2; exit 1; }; } \
 && want_pnpm="$(node -p "require('./package.json').packageManager.split('@')[1].split('+')[0]")" \
 && have_pnpm="$(node -p "require('/opt/pnpm/package.json').version")" \
 && { test "${have_pnpm}" = "${want_pnpm}" \
      || { echo "GATE pnpm-version: pinned pnpm ${have_pnpm} differs from upstream packageManager ${want_pnpm}; update the tarball pin (KD-004)" >&2; exit 1; }; } \
 && { test "$(pnpm --version)" = "${have_pnpm}" \
      || { echo "GATE pnpm-version: the running pnpm is not the hash-pinned ${have_pnpm}, so pnpm switched versions" >&2; exit 1; }; }
# Deviation KD-005: force the one fixable-HIGH transitive (nodemailer 7.0.13 / 9.1.1 under email-templates) to the version
# seerr itself depends on directly (10.2.1). Only the lockfile entries for nodemailer may change; anything else fails the build.
RUN set -eux \
 && node -e "const fs=require('fs');const p=JSON.parse(fs.readFileSync('package.json','utf8'));p.pnpm.overrides.nodemailer='10.2.1';fs.writeFileSync('package.json',JSON.stringify(p,null,2)+'\n')" \
 && cp pnpm-lock.yaml /tmp/lock.orig \
 && pnpm install --lockfile-only --ignore-scripts \
 && { diff -U0 /tmp/lock.orig pnpm-lock.yaml > /tmp/lock.diff || test $? -eq 1; } \
 && { test -s /tmp/lock.diff || { echo 'GATE lockfile-guard: the nodemailer override changed nothing in the lockfile' >&2; exit 1; }; } \
 && { grep -E '^\+[^+]' /tmp/lock.diff > /tmp/lock.added || true; } \
 && { test -s /tmp/lock.added || { echo 'GATE lockfile-guard: the override added no lockfile lines' >&2; exit 1; }; } \
 && { if grep -vqE '^\+ +nodemailer: 10\.2\.1$' /tmp/lock.added; then echo 'GATE lockfile-guard: unexpected lockfile change beyond nodemailer: 10.2.1' >&2; cat /tmp/lock.diff >&2; exit 1; fi; } \
 && { if grep -qE '^ +nodemailer@(7|9)\.' pnpm-lock.yaml; then echo 'GATE nodemailer-old: nodemailer 7.x or 9.x is still resolved after the override' >&2; exit 1; fi; }
# Frozen install with no lifecycle scripts (this skips the root `npx only-allow` preinstall, which would fetch an unpinned
# package, and every dependency's install script). The two native add-ons are then compiled from source, explicitly.
RUN set -eux \
 && pnpm install --frozen-lockfile --ignore-scripts \
 && find node_modules/.pnpm -path '*/node_modules/bcrypt/prebuilds' -type d -prune -exec rm -rf {} + \
 && pnpm rebuild sqlite3 bcrypt \
 && for d in node_modules/.pnpm/sqlite3@*/node_modules/sqlite3 node_modules/.pnpm/bcrypt@*/node_modules/bcrypt; do \
      if ! test -n "$(find "${d}/build/Release/obj.target" -name '*.o' -print -quit 2>/dev/null)"; then \
        echo "GATE native-build: no compiled object files under ${d}/build/Release/obj.target, so this add-on was not built from source" >&2; exit 1; fi; \
      if test -e "${d}/prebuilds"; then echo "GATE native-build: ${d}/prebuilds exists, a prebuilt binary could be loaded" >&2; exit 1; fi; \
    done \
 && node -e "require('sqlite3');require('bcrypt');require('sharp')"
RUN set -eux && COMMIT_TAG="${APP_COMMIT}" pnpm build && test -f .next/BUILD_ID && test -f dist/index.js
# Licence notices (STANDARD 9.1): every installed package's licence files, a superset of what the client bundle and the
# production tree redistribute.
RUN set -eux \
 && mkdir -p /out/licenses \
 && find node_modules/.pnpm -maxdepth 5 -type f \( -iname 'LICEN[CS]E*' -o -iname 'NOTICE*' -o -iname 'COPYING*' \) > /tmp/lics \
 && while read -r f; do install -D -m 0444 "${f}" "/out/licenses/${f#node_modules/.pnpm/}"; done < /tmp/lics \
 && test -s /tmp/lics
# Production tree: devDependencies pruned, next's build-time SWC binaries and source maps dropped, runtime cache dir empty.
RUN set -eux \
 && pnpm prune --prod --ignore-scripts \
 && rm -rf node_modules/.pnpm/@next+swc-* .next/cache \
 && find node_modules .next -name '*.map' -type f -delete \
 && node -e "require('sqlite3');require('bcrypt');require('sharp')" \
 && mkdir -p /out/app /out/writable/config /out/writable/.next/cache \
 && cp -a dist .next node_modules public package.json seerr-api.yml next.config.mjs /out/app/ \
 && printf '{"commitTag": "%s"}\n' "${APP_COMMIT}" > /out/app/committag.json \
 && touch /out/writable/config/DOCKER

FROM dhi.io/node:22.23.5-debian13@sha256:ada4fa015d781be8258779c4dc8705c67894fed1c18ab3e33d615d3c14a40a45
ARG APP_VERSION
ARG APP_COMMIT
LABEL org.opencontainers.image.source="https://github.com/D10Scot/seerr-hardened" \
      org.opencontainers.image.title="seerr" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${APP_COMMIT}"
WORKDIR /app
COPY --from=build /out/app/ /app/
COPY --from=build --chown=65532:65532 /out/writable/ /app/
COPY --from=build /src/LICENSE /usr/share/doc/seerr/LICENSE
COPY --from=build /out/licenses/ /usr/share/doc/seerr/third-party/
COPY --from=build /src/pnpm-lock.yaml /usr/share/doc/seerr/pnpm-lock.yaml
USER 65532:65532
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 TZ=UTC
EXPOSE 5055
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:5055/api/v1/status').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
ENTRYPOINT ["node", "dist/index.js"]
