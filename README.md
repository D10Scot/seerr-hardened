# seerr-hardened

- **Mode:** S (source build)
- **SLSA claim:** Designed for L3, not observed: no image has been published and verified yet.
- **Image:** `ghcr.io/d10scot/seerr`

Hardened, rebuilt-from-source packaging of [seerr-team/seerr](https://github.com/seerr-team/seerr), built by the
central pipeline in [D10Scot/hardened-images](https://github.com/D10Scot/hardened-images).
Runs as `65532:65532` on a read-only root filesystem with all capabilities dropped, on the Docker Hardened Images Node 22
runtime (no shell, no package manager, no npm).

## Run

```bash
docker run -d --name seerr \
  --read-only \
  -v seerr-config:/app/config \
  --tmpfs /app/.next/cache:size=256m,mode=1777 \
  --tmpfs /tmp:size=64m,mode=1777 \
  --cap-drop ALL \
  --security-opt no-new-privileges=true \
  --user 65532:65532 \
  -p 127.0.0.1:5055:5055 \
  ghcr.io/d10scot/seerr:latest
```

Compose equivalent:

```yaml
services:
  seerr:
    image: ghcr.io/d10scot/seerr:latest   # pin by digest
    read_only: true
    user: "65532:65532"
    cap_drop: [ALL]
    security_opt: ["no-new-privileges=true"]
    tmpfs:
      - /app/.next/cache:size=256m,mode=1777
      - /tmp:size=64m,mode=1777
    volumes:
      - seerr-config:/app/config
    ports: ["127.0.0.1:5055:5055"]
volumes:
  seerr-config:
```

Verify before running: [docs/VERIFY.md](docs/VERIFY.md).

## How patches arrive

**Inactive until central is merged and tagged** (KD-002): the Renovate preset and the workflow pins reference a
placeholder. Once that is done, Renovate (shared preset `renovate/image.json`) opens pull requests for base digests, the upstream
version and GitHub Actions after a 7-day minimum release age. Base digest and patch bumps automerge
once the required checks are green; minor, major and Action bumps wait for review. A weekly rebuild
and rescan covers the gaps between bumps.

## Differences from the upstream image

- Built from source at a pinned commit; `sqlite3` and `bcrypt` are compiled in the build rather than downloaded as binaries.
- Debian 13 (glibc) DHI Node 22 runtime instead of Alpine; no shell, `npm` or `apk`.
- Runs as `65532:65532`. A `/app/config` volume created by the upstream image (owned by uid 1000) must be chowned first.
- `/app/.next/cache` needs a writable mount (tmpfs above); the root filesystem is read-only.
- `nodemailer` is forced to 10.2.1 (what seerr depends on directly) to clear fixable HIGH advisories in a transitive copy;
  see [docs/known-defects.md](docs/known-defects.md) KD-005.
- A `HEALTHCHECK` using the bundled Node runtime probes `/api/v1/status`.

## Licence

The packaging in this repository is MIT licensed ([LICENSE](LICENSE)).

Upstream [seerr-team/seerr](https://github.com/seerr-team/seerr) is MIT licensed (Copyright (c) 2020 sct). MIT has no source-offer
obligation; its one obligation is that the copyright and permission notice travel with copies of the software, which this image
satisfies by shipping upstream's `LICENSE` at `/usr/share/doc/seerr/LICENSE`. The image also redistributes about 3,000 npm
packages (server dependencies and tree-shaken code inside the Next.js client bundle); every installed package's licence and
NOTICE files are shipped under `/usr/share/doc/seerr/third-party/`, alongside `pnpm-lock.yaml`.
