# Release Checklist

1. Verify the pinned V baseline (`.v-version`, `tools/v-commit`), pinned
   Phase-07 dependency tags (`v_deps` in `.github/workflows/ci.yml`), and DRIFT
   pins (`tools/drift/cli-version`, `tools/drift/revision`). Confirm `make check`
   passes locally and shared CI passes on both Linux and Windows.
2. Confirm owner approval on `.drift/config.toml` and all 3 contracts (40 cases)
   in `.drift/contracts/geometry-*.toml` (`make drift-check`, `make drift-gate`,
   `drift sweep .drift/contracts --root . --json`) and vendored bridge
   provenance (`make bridge-provenance`).
3. Verify `v.mod` / `geometry.version` parity, `vlint` policy (`0` diagnostics),
   `-gc none` `make lsan` (`0` leaks), `CHANGELOG.md`, and honest scope
   disclosures (pure-V WGS 84 CRS family without external `libproj`, explicit
   RFC 7946 GeoJSON subset, rigid SO(3)/SE(3) algebra without dynamic TF
   buffers).
4. Before tagging, confirm trusted CI (`ci / ci-gate`) and owner-approved
   release-phase DRIFT evidence are green for the **exact tagged commit SHA**
   (`.github/workflows/release.yml` sets `attach_drift_evidence: true` to
   verify and attach DRIFT release evidence alongside packaging, SLSA
   attestation, and publication). Run
   `tools/harden-github-repo.sh --repo radoxv/geometry --ci-check "ci / ci-gate" --topics "vlang,library,gc-none,geometry,geo,spatial,computational-geometry" --discussions`
   (after `--dry-run` review), then run `make package` and verify both inner
   and outer `SHA256SUMS` manifests in `.build/dist`.
5. Push the owner-authorized annotated tag `vX.Y.Z` so `.github/workflows/release.yml`
   publishes the GitHub Release and SLSA provenance attestation, then run
   Assertide closeout verification over HEAD evidence.
