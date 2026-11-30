# Known defects

## Upstream defects carried

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| UD-001 | Upstream tags are lightweight and the release commit is unsigned; there is no upstream SLSA provenance and no GitHub attestation. | `gh api repos/seerr-team/seerr/git/ref/tags/v3.5.2` type `commit`; release commit `verification.reason: unsigned`; `gh api .../attestations/<digest>` 404 (2026-11-30) | Source integrity is "pinned commit" only. | open (upstream) | 2026-11-30 |
| UD-002 | Upstream's lockfile resolves `nodemailer@7.0.13` and `9.1.1` (under `email-templates`), each with fixable HIGH advisories (GHSA-2x7j-588g-ccc2, -p6gq-j5cr-w38f, -r7g4-qg5f-qqm2, -v53p-9fqp-m79j, -prgh-xp8r-p3m5). | osv-scanner 2.7.0 on `pnpm-lock.yaml` at 18a90b4e, `_notes/seerr-research.md` section 7 | A scan of upstream's own tree fails the HIGH gate. Mitigated here by KD-005. | open (upstream, not yet reported) | 2026-11-30 |

## Known gaps in this repository

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| KD-001 | OSV-Scanner on lockfiles is not implemented in the central pipeline (central KD-006). `pnpm-lock.yaml` is shipped in the image at `/usr/share/doc/seerr/` and `node_modules` carries `package.json` files, which is what Trivy and Grype read. Whether each scanner reads them is observed per run in `scan`. | `Dockerfile` | A vulnerable npm package could pass if a scanner does not see it. | open | 2026-11-30 |
| KD-002 | Workflows and the Renovate preset reference the central repo at PR-branch head `95b140a1f87e5d61e8f87c9a2d9cecb8a5322592` (central PR #1, not merged, no release tag); the `# v0.0.0` comment and preset tag are placeholders. Checker C03 online fails until central is merged and callers are re-pinned to a SHA on central `main`. | `.github/workflows/*.yml`, `renovate.json` | `lint / result` fails and Renovate cannot resolve the preset until central is merged and tagged. | open, blocked on central PR | 2026-11-30 |
| KD-003 | Dependency install scripts are skipped (`--ignore-scripts`), including the root `npx only-allow pnpm` preinstall (fetches an unpinned package) and `@swc/core`, `sharp`, `cypress`. Only `sqlite3` and `bcrypt` are rebuilt, explicitly, from source. `sharp` and libvips use prebuilt optional npm packages (`@img/*`) at lockfile integrity; building libvips from source was judged out of proportion. | `Dockerfile` (install stage) | Relies on sharp working without its install script (checked by `tests/smoke.sh`). Prebuilt binaries are trusted at npm-registry integrity. | accepted | 2026-11-30 |
| KD-006 | The image runs as `65532:65532`. Upstream's image runs as `node` (1000), so an existing `/app/config` volume must be chowned, or run with `--user 1000:1000` and a recorded reason. | `_notes/seerr-research.md` section 5 | A migrated volume is unreadable until chowned. | decided at deploy time | 2026-11-30 |
| KD-007 | `/app/config/DOCKER` sentinel is shipped as upstream does. A fresh named volume copies it, which suppresses seerr's "config is not on a volume" warning. | `Dockerfile` | Cosmetic. | accepted | 2026-11-30 |

## Deviations from STANDARD.md

KD-004 (STANDARD 10.3: pinned versions outside a Renovate-annotated ARG) and KD-005 (STANDARD 6.2: altered upstream lockfile) are recorded here and as `hardening.yaml` `exceptions`. The other KD items are known gaps and unobserved claims.

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| KD-004 | The pnpm tarball and Node headers tarball are pinned by literal URL and sha256 in the `Dockerfile`, which Renovate does not update. The build asserts pnpm equals upstream's `packageManager` version, so an upstream pnpm bump fails the build until the pin is updated by hand. Headers are for 22.23.5 while the runtime is a DHI digest that moves; safe because both add-ons are N-API. | `Dockerfile` | An upstream release that bumps pnpm needs a manual PR; not silent. | accepted; exception expires 2027-02-26 | 2026-11-30 |
| KD-005 | **Deviation from the upstream lockfile.** The build adds `pnpm.overrides.nodemailer = 10.2.1` (the version seerr depends on directly) and runs `pnpm install --lockfile-only`, then fails unless the only added lockfile lines are `nodemailer: 10.2.1`. The 10.2.1 resolution and integrity entry already exist in upstream's lockfile (the direct dependency), so no new hash is introduced. Whether `email-templates`, `mailparser` and `preview-email` work with nodemailer 10 in seerr's send path is not observed; the smoke test does not send mail. | `Dockerfile` (override stage); override trial on a copy of the lockfile 2026-11-30 changed only nodemailer entries | Fixes UD-002 without an exception entry. Possible email regressions. Remove when upstream bumps. | open, needs the owner's approval (STANDARD 6.2 allows an altered lockfile only when upstream has none); exception expires 2027-02-26 | 2026-11-30 |
