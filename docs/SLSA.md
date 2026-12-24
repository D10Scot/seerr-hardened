# SLSA statement

- **Mode:** S (source build). Upstream [seerr-team/seerr](https://github.com/seerr-team/seerr) is public MIT source with a
  hash-bearing `pnpm-lock.yaml`. DHI has no seerr image (Mode W impossible: `dhi.io/v2/seerr/tags/list` returns 404 with a valid
  token). Mode R (repackaging upstream's signed image) is strictly weaker, see below.
- **SLSA claim:** Designed for L3, not observed: no image has been published and verified yet.
  Publishing runs only from `main`, so nothing is observable until the first pull request merges.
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
- **Deviations:** see [known-defects.md](known-defects.md) (KD-004: two build inputs pinned by literal hash; KD-001, a changed
  lockfile).

Signing and attestation happen only inside `D10Scot/hardened-images/.github/workflows/publish-image.yml`,
on GitHub-hosted runners, keyless via GitHub OIDC. This repository can influence the build only
through the declared inputs of that workflow.
