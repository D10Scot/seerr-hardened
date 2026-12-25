# seerr-hardened

- **Mode:** S (source build)
- **SLSA claim:** Designed for L3, not observed: the published image's signature, provenance and SBOMs verify, but claiming L3 is the repository owner's decision, not yet made.
- **Image:** `ghcr.io/d10scot/seerr`

Hardened, rebuilt-from-source packaging of [seerr-team/seerr](https://github.com/seerr-team/seerr), built by the
central pipeline in [D10Scot/hardened-images](https://github.com/D10Scot/hardened-images).
Runs as `65532:65532` on a read-only root filesystem with all capabilities dropped, on the Docker Hardened Images Node 22
runtime (no shell, no package manager, no npm).

## Status

The first image was published from `main` at `6baf11c` (build run [51628956965](https://github.com/D10Scot/seerr-hardened/actions/runs/51628956965), amd64 and arm64):

`ghcr.io/d10scot/seerr@sha256:37fc8987423eae0fc394294313d8c5e67d33cb37fa89ee38ba1b5a5288453aba`

It was tagged `latest`, `3.5.2` and `3.5.2-6baf11c`. On 2026-12-24 its signature, provenance and per-platform SPDX SBOMs
verified, and it could be pulled anonymously. A later build moves the tags, so pin and verify by digest. The shipped
`domutils` carries a source patch of ours: see [docs/known-defects.md](docs/known-defects.md) KD-008.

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
    security_opt: ["no-new-privileges:true"]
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

The central, self-hosted Renovate (shared preset
`renovate/image.json`) is designed to open pull requests for base digests, the upstream version and GitHub Actions.
The preset intends base digest and app patch bumps to automerge once the required checks are green; minor, major,
Action and security-alert bumps wait for review. No update pull request from it has been observed here yet. The workflows schedule a rebuild (Mondays 03:00 UTC) and a rescan (Mondays 05:00 UTC) each week; neither has run on schedule yet.

## Differences from the upstream image

- Built from source at a pinned commit; `sqlite3` and `bcrypt` are compiled in the build rather than downloaded as binaries.
- Dependencies come from a corrected copy of upstream's lockfile (`lock/`, KD-001): newer `tar`, `cross-spawn`, `parse5`
  and `domutils`, one `nodemailer`, and no email preview. Real email delivery is untested (KD-011).
- `domutils` 4.1.2 is modified (`patches/`, KD-008). The SBOM and scanners report it as 4.1.2, but its `dist/index.js`
  differs from the npm release by one added line.
- Each new seerr release fails the build until `sh scripts/gen-lock.sh` is run and the result reviewed.
- Debian 13 (glibc) DHI Node 22 runtime instead of Alpine; no shell, `npm` or `apk`.
- Runs as `65532:65532`. A `/app/config` volume created by the upstream image (owned by uid 1000) must be chowned first.
- `/app/.next/cache` needs a writable mount (tmpfs above); the root filesystem is read-only.
- Packages the running server does not use (among them `tar` and `cross-spawn`) are deleted from the image,
  so the shipped lockfile lists more than is installed (KD-009).
- A `HEALTHCHECK` using the bundled Node runtime probes `/api/v1/status`.

## Licence

The packaging in this repository is MIT licensed ([LICENSE](LICENSE)).

Upstream [seerr-team/seerr](https://github.com/seerr-team/seerr) is MIT licensed (Copyright (c) 2020 sct). MIT has no source-offer
obligation; its one obligation is that the copyright and permission notice travel with copies of the software, which this image
satisfies by shipping upstream's `LICENSE` at `/usr/share/doc/seerr/LICENSE`. The image also redistributes the npm packages
the server installs, plus tree-shaken code inside the Next.js client bundle; every installed package's licence and
NOTICE files are shipped under `/usr/share/doc/seerr/third-party/`, alongside the overlay `pnpm-lock.yaml`.
