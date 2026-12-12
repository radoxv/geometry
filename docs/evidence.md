# Evidence and Reproducibility

`tools/drift/run-drift.sh` allocates a fresh `.drift-work/run.*` directory per
invocation after validating the CLI and vendored bridge
(`tools/drift/bridges/drift_v/PROVENANCE.sha256`). Resolved views, the mutant
plan, proof shards, native output, toolchain/commit metadata, and exit code
remain there on success or failure. Do not mix shards across invocations.

For authenticated DRIFT CLI installation, verify the upstream release
(signature/provenance and trust root), then write the verified executable
SHA-256 as one hexadecimal digest in `tools/drift/cli.sha256`. Never derive
the trusted digest from an unverified download.

`bash tools/drift/run-drift.sh pilot` runs the ordinary local gate.
`bash tools/drift/run-drift.sh release` requests the explicit upstream release
phase. Neither establishes trusted workflow provenance or independently
observed acceptance by itself. Missing evidence is a blocker, not a waiver.

Approval status of `.drift/config.toml` and `.drift/contracts/geometry-*.toml`
is queried live via `drift status .drift` and `make drift-gate` rather than
copied into prose. See [docs/governance.md](governance.md).
