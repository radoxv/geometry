# DRIFT Governance — Owner Activation

Pinned upstream: https://github.com/rad-ox/drift/tree/2d527eae15e500cf60a4269af2bfd74d0adc1a34.
Schema `0.3`; verify CLI release compatibility (`tools/drift/cli-version`).
Bridge and verifier are MIT; CLI binary license is distinct. The mutation gate
requires the `mutation_attest` capability. The local gate uses the vendored
bridge (`tools/drift/bridges/drift_v`), not an upstream source checkout.

1. Start with `make drift-gate`; check `verified`, not merely `bound`. For
   protected activation, run negative and missing-evidence checks against
   isolated copies, and validate on the actual toolchain.
2. Read upstream `docs/ci-governance.md`. Use `python3 tools/drift_setup.py governance`
   to copy upstream MIT templates into `governance/` (inactive). Review and adapt
   test/build hooks. Keep acceptance evidence outside the PR write perimeter.
3. Configure `core@1` and `require_signed_approval = true`, create
   `tools/drift/allowed_signers` from owner public keys outside `.drift/`,
   owner-seal config, and owner-sign contracts (`drift approve ...`). Never
   store private keys in the repository.
4. Enforce required checks, independent review, no stale approvals, and no
   self-merge. Never run PR code under `pull_request_target` with secrets.
5. Run adversarial regressions: deleted test, weakened assertion, unapproved
   contract modification, missing/forged evidence, attempted policy downgrade.
   Green is not proof of no defects.

Protect `tools/drift/cli.sha256`, `tools/drift/cli-version`,
`tools/drift/revision`, `tools/v-commit`, `tools/verify_drift.py`,
`tools/test.py`, and all evidence generators in the owner-controlled workflow.
