# SLSA statement

- **Mode:** S (source build). Upstream [seerr-team/seerr](https://github.com/seerr-team/seerr) is public MIT source with a
  hash-bearing `pnpm-lock.yaml`. DHI has no seerr image (Mode W impossible: `dhi.io/v2/seerr/tags/list` returns 404 with a valid
  token). Mode R (repackaging upstream's signed image) is strictly weaker, see below.
- **SLSA claim:** Designed for L3, not observed: the published image's signature, provenance and SBOMs verify, but claiming L3 is the repository owner's decision, not yet made.
  What has been verified is listed below.
- **Verified on the first published image** (2026-12-24, `ghcr.io/d10scot/seerr@sha256:37fc8987423eae0fc394294313d8c5e67d33cb37fa89ee38ba1b5a5288453aba`,
  build run [51628956965](https://github.com/D10Scot/seerr-hardened/actions/runs/51628956965)):
  - cosign signature on the index;
  - SLSA provenance on the index: signer `D10Scot/hardened-images/.github/workflows/publish-image.yml` at
    `d51fee34dd3a6a018070d9a54e611533af68d0ba`, source ref `refs/heads/main`, source digest
    `6baf11c6b60d04e86943e977c99b1dd49d4d1e75`, GitHub-hosted runner;
  - SPDX SBOM attestations on the amd64 and arm64 manifests;
  - anonymous pull.
- **Upstream assurance (observed 2026-11-30):**
  - Upstream's image `ghcr.io/seerr-team/seerr` carries a keyless cosign signature that verifies (identity
    `seerr-team/seerr/.github/workflows/release.yml@refs/tags/vX.Y.Z`), plus a Trivy CycloneDX attestation. It has **no SLSA
    provenance** (`provenance: false`), signing runs inside the same non-isolated workflow that builds, and the signed digest is
    resolved from a mutable tag after a rebuild. Its amd64 `sqlite3` native binary is downloaded from GitHub releases by
    `prebuild-install` with no hash, so the signature does not cover that input.
  - The upstream tag is lightweight and the release commit is unsigned. Source integrity is therefore "pinned commit"
    (`APP_COMMIT`; the build fails if tag `APP_VERSION` stops resolving to it). Upstream makes no SLSA claim.
  - DHI base images (node runtime, node `-dev`, buildpack-deps `-dev`) are checked on every build against their SLSA Build L3
    provenance and VSA (`verify-bases` job summary).
- **Why not a higher mode:** Mode S is the highest. A Mode R repackage would inherit upstream's unhashed native download, the
  musl/alpine runtime with a shell and package manager, and could not patch Node, OpenSSL or the npm tree on our schedule.
- **Build inputs beyond the lockfile:** the pnpm 10.24.0 tarball and the Node 22 headers tarball are fetched with
  `ADD --checksum=sha256:...` (hash in the Dockerfile); `sqlite3` and `bcrypt` are compiled from source (no prebuilt binary is
  used for them); `sharp`/libvips prebuilt optional packages are accepted at lockfile integrity (see KD-003).
- **Overlay lockfile:** the build installs `lock/`, generated from upstream's files at `APP_COMMIT` by `scripts/gen-lock.sh`,
  not upstream's own lockfile. `scripts/check-overlay.js` limits the difference to listed packages (KD-001).
- **Source patch:** `patches/domutils@4.1.2.patch`, pinned by sha256, adds one line to `domutils`' `dist/index.js`
  (KD-008). The SBOM reports the package as 4.1.2 although it differs from the npm release. The gate's limits are KD-012.
- **Deviations:** see [known-defects.md](known-defects.md) (KD-004: two build inputs pinned by literal hash; KD-001, a changed
  lockfile; KD-008, a patched dependency).

Signing and attestation happen only inside `D10Scot/hardened-images/.github/workflows/publish-image.yml`,
on GitHub-hosted runners, keyless via GitHub OIDC. This repository can influence the build only
through the declared inputs of that workflow.
