# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# renovate: datasource=github-tags depName=seerr-team/seerr versioning=semver
ARG APP_VERSION=v3.5.2
ARG APP_COMMIT=18a90b4ed962cc56abc9087e305da5c18a3c7275

# Node 22 (binary) comes from the DHI node -dev image; the C toolchain, python3 and git come
# from the DHI buildpack-deps -dev image. Both are Debian 13 with glibc 2.41, so the compiled add-ons match the runtime.
FROM dhi.io/node:22.24.0-debian13-dev@sha256:81de9014ffefec0ee5a632c38de60f74dae7f7865fca88edfd54f0d221614935 AS nodedev

FROM dhi.io/buildpack-deps:trixie-debian13-dev@sha256:05de3d491e384e199b9da8df632e8f61b17ab31f25e1895e73f85df093268b4a AS build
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
ADD --checksum=sha256:f4a0e9f27df462f6a72eadc685fc5088fe2824191cdc8a370e1c24c3144a8e12 https://nodejs.org/dist/v22.24.0/node-v22.24.0-headers.tar.gz /tmp/node-headers.tgz
ENV CI=true HUSKY=0 NEXT_TELEMETRY_DISABLED=1 CYPRESS_INSTALL_BINARY=0 \
    npm_config_manage_package_manager_versions=false \
    npm_config_build_from_source=true npm_config_nodedir=/opt/node-headers/node-v22.24.0 \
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
 && { test "$(git rev-parse HEAD)" = "${APP_COMMIT}" \
      || { echo "GATE tag-to-commit: ${APP_VERSION} resolves to $(git rev-parse HEAD), not the pinned APP_COMMIT ${APP_COMMIT}" >&2; exit 1; }; } \
 && want_pnpm="$(node -p "require('./package.json').packageManager.split('@')[1].split('+')[0]")" \
 && have_pnpm="$(node -p "require('/opt/pnpm/package.json').version")" \
 && { test "${have_pnpm}" = "${want_pnpm}" \
      || { echo "GATE pnpm-version: pinned pnpm ${have_pnpm} differs from upstream packageManager ${want_pnpm}; update the tarball pin (KD-004)" >&2; exit 1; }; } \
 && { test "$(pnpm --version)" = "${have_pnpm}" \
      || { echo "GATE pnpm-version: the running pnpm is not the hash-pinned ${have_pnpm}, so pnpm switched versions" >&2; exit 1; }; }
# Overlay lockfile (KD-001): build lock/ in place of upstream's package.json and pnpm-lock.yaml. The first gate fails when
# upstream's two files are not the ones lock/ was generated from, or lock/ differs from them by more than the allowed
# packages. Every new seerr release fails here until `sh scripts/gen-lock.sh` is run and the result reviewed.
COPY lock/package.json lock/pnpm-lock.yaml lock/upstream.sha256 /opt/lock/
COPY scripts/check-overlay.js /opt/scripts/
COPY patches/ /opt/patches/
RUN set -eux \
 && node /opt/scripts/check-overlay.js before /src /opt/lock \
 && cp /opt/lock/package.json /opt/lock/pnpm-lock.yaml /src/ \
 && cp -R /opt/patches /src/patches
# Frozen install with no lifecycle scripts (this skips the root `npx only-allow` preinstall, which would fetch an unpinned
# package, and every dependency's install script). The two native add-ons are then compiled from source, explicitly.
RUN set -eux \
 && pnpm install --frozen-lockfile --ignore-scripts \
 && node /opt/scripts/check-overlay.js installed /src /opt/lock \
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
# Production tree: devDependencies pruned, unused packages removed (KD-009), next's build-time SWC binaries and source
# maps dropped, runtime cache dir empty. The last line loads the main users of what was touched, from the shipped tree.
COPY scripts/remove-unused.sh scripts/check-removed.js scripts/load-check.js /opt/scripts/
RUN set -eux \
 && pnpm prune --prod --ignore-scripts \
 && rm -rf node_modules/.pnpm/@next+swc-* .next/cache \
 && find node_modules .next -name '*.map' -type f -delete \
 && sh /opt/scripts/remove-unused.sh \
 && node -e "require('sqlite3');require('bcrypt');require('sharp')" \
 && mkdir -p /out/app /out/writable/config /out/writable/.next/cache \
 && cp -a dist .next node_modules public package.json seerr-api.yml next.config.mjs /out/app/ \
 && printf '{"commitTag": "%s"}\n' "${APP_COMMIT}" > /out/app/committag.json \
 && touch /out/writable/config/DOCKER \
 && node /opt/scripts/check-removed.js /out/app \
 && node /opt/scripts/load-check.js /out/app

FROM dhi.io/node:22.24.0-debian13@sha256:2ac174d23a1a3a804c2f1dd82ef87a291259f4162a584346d2c436f73960c05f
ARG APP_VERSION
ARG APP_COMMIT
LABEL org.opencontainers.image.source="https://github.com/D10Scot/seerr-hardened" \
      org.opencontainers.image.title="seerr" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${APP_COMMIT}"
WORKDIR /app
COPY --from=build /out/app/ /app/
# Only the two writable directories belong to the app user; one COPY each, so /app and /app/.next stay root-owned.
COPY --from=build --chown=65532:65532 /out/writable/config/ /app/config/
COPY --from=build --chown=65532:65532 /out/writable/.next/cache/ /app/.next/cache/
COPY --from=build /src/LICENSE /usr/share/doc/seerr/LICENSE
COPY --from=build /out/licenses/ /usr/share/doc/seerr/third-party/
# The overlay lockfile, which is what was installed (less KD-009).
COPY --from=build /src/pnpm-lock.yaml /usr/share/doc/seerr/pnpm-lock.yaml
USER 65532:65532
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 TZ=UTC
EXPOSE 5055
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:5055/api/v1/status').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
ENTRYPOINT ["node", "dist/index.js"]
