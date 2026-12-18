# Verification and Testing Strategy

`radoxv/geometry` combines native unit/negative/boundary tests, pinned-seed
mathematical law tests against independent oracles, `-gc none` sanitizer
sweeps, static `vlint` policy enforcement, external consumer probes, and DRIFT
contract verification.

## 1. Test Layout

Every module ships paired native suites:
- `<mod>_test.v` — unit, boundary, degeneracy, negative policy (`.unset` / zero
  value), unit/CRS/frame mismatch, anti-DoS limit, and reference vector tests.
- `<mod>_laws_test.v` — deterministic property, exact-integer differential,
  round-trip, group-axiom, brute-force spatial recall, and error-atomicity
  suites with pinned SplitMix64 seeds (any discovered counterexample is retained
  as a permanent regression case).
- `examples/basic/main.v` — end-to-end runnable public API example compiled and
  executed under both GC default (`make test`) and `-gc none` + ASan/LSan/UBSan
  (`make lsan`).
- `tools/drift/tests/geometry_*_drift_test.v` — DRIFT bridge suites exercising
  the real public API via qualified `import geometry`, `import geometry.geo`,
  and `import geometry.spatial` imports and verifying contract mutants.

## 2. Adversarial & Edge-Case Coverage

- **Exact predicates & degeneracies (`geometry`):** near-collinear 1-ULP
  perturbations, Shewchuk perturbation grids, extreme magnitudes (`1e-150`,
  `1e+150`, overflow fail-closed), collinear `incircle` rejection, zero-length
  segments, overlapping collinear segments, self-intersecting polygons,
  negative-coordinate spatial hashing (`-0.01`, `-1.0`, `-cell_size` exact
  floor boundaries), R-tree split/containment stress, undersized `*_into` `dst`.
- **GIS & GeoJSON (`geometry.geo`):** CRS84 vs EPSG:4326 axis swaps, Web
  Mercator pole rejection (`|lat| > 85.05112877980659°`), UTM zone boundary and
  southern-hemisphere false northing (`10_000_000 m`), antipodal Vincenty
  safeguard, antimeridian-crossing `GeoBounds` (`west > east`), `-180°/+180°`
  seam points, malformed GeoJSON (BOM, lone surrogates, unclosed polygon rings,
  out-of-range coordinates, duplicate keys, depth/feature/coordinate limit caps).
- **Rigid geometry (`geometry.spatial`):** zero-norm and non-unit quaternions,
  antipodal `q` vs `-q` SLERP and equality, `pi`-rotation Shepperd branches,
  non-orthogonal matrices, reflections (`det == -1`), incompatible `FrameId`
  composition, mixed length units, invalid frame names (empty, whitespace,
  control bytes, >63 bytes).

## 3. Local Verification Targets

Run `export V_C_ERROR_BUG_REPORT_DISABLED=1` and then:

| Target | What it verifies |
| --- | --- |
| `make check-imports` | Strictly acyclic Phase-07 DAG; only `base`, `memory`, `kernels`, `collections`, `codec`, and audited `vlib`; no shadowed bare `geo`/`spatial`. |
| `make check-docs` | Version parity (`v.mod`, `geometry.v`, `.v-version`, `vlint.toml`, `README.md`), Markdown links, module doc coverage, DRIFT counts, and `README.md` Quick Start compile check under `-W -gc none -check`. |
| `make ext-probe` | External consumer in `/tmp` importing all 3 modules alongside lower layers under both GC default and `-gc none`. |
| `make fmt` / `make vet` | Exact `v fmt -verify` formatting and zero `v vet` diagnostics across all library, test, and example `.v` files (excluding `tools/`). |
| `make test` | All 6 native unit/law test suites + `examples/basic` under default GC. |
| `make lsan` | All 6 test suites + `examples/basic` compiled and executed directly under `-gc none` + GCC ASan/LSan/UBSan (`0 leaks`). |
| `make lint` | Semantic `vlint.toml` v2 policy check (`gc_none = true`, `v_version` from `.v-version`). |
| `make bridge-provenance` | SHA-256 verification of vendored `tools/drift/bridges/drift_v`. |
| `make drift-check` / `make drift-gate` | DRIFT schema validation, 3 contracts / 40 cases, and contract mutant verification. |
| `make check` | Runs all targets above in sequence. |

Opt-in test-adequacy replay: `make countergreen` requires external
`COUNTERGREEN_DIR` and `COUNTERGREEN_CONFIG` outside the candidate checkout
(never part of `make check` or a push blocker).

## ThreadSanitizer (`make tsan` / `make check-ci`)

- `make tsan` compiles and executes `geometry_test.v geo/geo_test.v spatial/spatial_test.v` under `-gc none -cc gcc -fsanitize=thread` (with `setarch "$(uname -m)" -R` and `TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1`) exercising concurrent `spawn` workers with `0` data races.
- `make check-ci` runs `make check` followed by `make tsan` (matching Linux CI `run_tsan: true`).
