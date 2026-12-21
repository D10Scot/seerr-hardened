# Known defects

## Upstream defects carried

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| UD-001 | Upstream tags are lightweight and the release commit is unsigned; there is no upstream SLSA provenance and no GitHub attestation. | `gh api repos/seerr-team/seerr/git/ref/tags/v3.5.2` type `commit`; release commit `verification.reason: unsigned`; `gh api .../attestations/<digest>` 404 (2026-11-30) | Source integrity is "pinned commit" only. | open (upstream) | 2026-11-30 |
| UD-002 | Upstream v3.5.2's lockfile has 33 findings (32 distinct advisories) with CVSS 7.0 or higher and a fixed version: `tar@7.5.22` (22), `nodemailer@7.0.13` (4) and `9.1.1` (2), `cross-spawn@7.0.6` (3, one critical), `parse5@7.3.0` (1), `ws@7.5.13` (1, development dependency, not in the image). v3.5.2 is the latest release. On 2026-12-21 upstream `develop` (`324893f`) still had findings in `tar`, `nodemailer`, `cross-spawn` and `parse5`. | osv-scanner 2.7.1 with the central `osvgate` (v0.2.0) on `pnpm-lock.yaml` at `18a90b4`, run by hand 2026-12-21 | The HIGH gate fails on upstream's own tree (KD-008). | open (upstream, not reported by this repository) | 2026-11-30 |

## Known gaps in this repository

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| KD-001 | OSV-Scanner on lockfiles was not implemented in the central pipeline. It is implemented at central v0.2.0: it scans upstream's lockfile at `APP_COMMIT`, not anything the build changes. | central `build-image.yml` scan job at `74b2748` | A build-time lockfile change cannot clear an OSV finding. | fixed (central) | 2026-11-30 |
| KD-002 | Central pin. Workflows and `renovate.json` pointed at an unmerged central commit with a placeholder tag. Now pinned to central release `v0.2.0` (`74b2748e9b77f9d5ce9d1751fbdb2692af2fece5`). | `.github/workflows/*.yml`, `renovate.json`; lint run 50927713589 | None. | fixed | 2026-11-30 |
| KD-003 | Dependency install scripts are skipped (`--ignore-scripts`), including the root `npx only-allow pnpm` preinstall (fetches an unpinned package) and `@swc/core`, `sharp`, `cypress`. Only `sqlite3` and `bcrypt` are rebuilt, explicitly, from source. `sharp` and libvips use prebuilt optional npm packages (`@img/*`) at lockfile integrity; building libvips from source was judged out of proportion. | `Dockerfile` (install stage) | Relies on sharp working without its install script (checked by `tests/smoke.sh`). Prebuilt binaries are trusted at npm-registry integrity. | accepted | 2026-11-30 |
| KD-006 | The image runs as `65532:65532`. Upstream's image runs as `node` (1000), so an existing `/app/config` volume must be chowned, or run with `--user 1000:1000` and a recorded reason. | upstream `Dockerfile` (`USER node:node`) | A migrated volume is unreadable until chowned. | decided at deploy time | 2026-11-30 |
| KD-007 | `/app/config/DOCKER` sentinel is shipped as upstream does. A fresh named volume copies it, which suppresses seerr's "config is not on a volume" warning. | `Dockerfile` | Cosmetic. | accepted | 2026-11-30 |
| KD-005 | A build-time `nodemailer` override altered upstream's lockfile. It was never approved and was removed. It had also stopped building: its guard fired on npm registry metadata added after the upstream lockfile was written. | build run 50927054968 (`GATE lockfile-guard`) | None; the lockfile is built unaltered. | withdrawn | 2026-11-30 |
| KD-008 | **The scan gate is red, so no image can be published.** Trivy reports 31 fixable findings in the image (30 HIGH, 1 CRITICAL: `tar`, `nodemailer`, `cross-spawn`); OSV-Scanner would report 33 on the lockfile (UD-002). Grype and the OSV step have not run in CI because the Trivy gate fails first, and `smoke` is skipped, so the current bases are built but not smoke-tested. No exception entry exists. | build run 50927713590, job `pr / scan` | No published image until the owner approves expiring exceptions or upstream ships fixed versions. | open, owner decision | 2026-12-21 |

## Deviations from STANDARD.md

KD-004 (STANDARD 10.3: pinned versions outside a Renovate-annotated ARG) is recorded here and as a `hardening.yaml` exception. The other KD items are known gaps and unobserved claims.

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| KD-004 | The pnpm tarball and Node headers tarball are pinned by literal URL and sha256 in the `Dockerfile`, which Renovate does not update. The build compares the hash-pinned pnpm (`/opt/pnpm/package.json`) with upstream's `packageManager` version, and sets `npm_config_manage_package_manager_versions=false` so pnpm never downloads the packageManager version itself (pnpm 10.24.0 does by default, which previously let the gate pass on a real bump while running an unpinned pnpm). An upstream pnpm bump therefore fails the build until the pin is updated by hand. Headers are for 22.24.0 while the runtime is a DHI digest that moves; safe because both add-ons are N-API. | `Dockerfile` | An upstream release that bumps pnpm needs a manual PR; not silent. | accepted; exception expires 2027-02-26 | 2026-11-30 |
