# AGENTS.md — radoxv/geometry

Explicit-unit 2D/3D computational geometry, Shewchuk exact predicates, spatial
hashing and R-tree indexes, WGS 84 CRS/GeoJSON GIS, and SO(3)/SE(3) rigid pose
transforms for V (compiler pin in `.v-version` and `tools/v-commit`).
`geometry.v` (with `predicates.v`, `bounds.v`, `polygon.v`, `calipers.v`, `sweep.v`, `grid.v`, `rtree.v`)
is the root module; `geo` (`geometry.geo`) and `spatial` (`geometry.spatial`)
are submodules.

## Read by task

- **Orient:** start with `README.md`, the target module, and its tests. Query
  `drift recall query` when available.
- **Public API:** read `docs/api-design.md` and `docs/modules/<module>.md`.
- **Ownership, `-gc none`, or precision rules:** read
  `docs/ownership-lifetime.md` and `docs/laws.md`.
- **Covered behaviour:** read the relevant `.drift/contracts/geometry-<module>.toml`
  (`geometry-core.toml` for the root) and follow `docs/contract.md`.
- **V compiler or `vlib` bugs:** follow the
  [upstream V guide](https://github.com/radoxv/.github/blob/main/docs/upstream-v.md).

## Hard invariants

- Keep imports acyclic: `radoxv/base`, `radoxv/memory`, `radoxv/kernels`,
  `radoxv/collections`, and `radoxv/codec` are the sole external runtime
  dependencies; DRIFT is test-only. Never import `drift_v`, any upper/lateral
  repository, or shadowed bare `geo`/`spatial` inside the repo. Run
  `make check-imports`.
- Fail closed on `.unset` policies, zero values, non-finite inputs (`NaN`/`Inf`),
  non-length or affine units, mismatched units/CRS/frames, inverted bounds,
  degenerate geometry, reflection matrices (`det != +1`), and limit violations.
  Rejected mutations and `*_into` calls must leave state and `dst` unchanged.
- Error codes live in the exclusive block `180000..182999`: root `geometry`
  (`180000..180999`), `geometry.geo` (`181000..181999`), `geometry.spatial`
  (`182000..182999`). Return static-literal errors via `base.errors.new_literal`.
- Under `-gc none`, keep value types (`Point2`/`Point3`, `Bounds2`/`Bounds3`,
  `SegmentPairIntersection`, `PolygonDiameter`, `PolygonWidth`, `OrientedBox2`,
  `Crs`, `GeoPoint`, `GeoBounds`, `FrameId`, `Quaternion`, `Rotation`, `Pose`,
  `Transform`)
  strictly 0-heap; make every owning container's `destroy()` idempotent
  (`Polygon2`, `Grid[T]`, `RTree[T]`, `GeoGeometry`, `Feature`,
  `FeatureCollection`, `SpatialIndex[T]`). Release owned errors via
  `errors.destroy_error(err)` (and empty `io.Eof{}` boxes via `free(err._object)`),
  isolate narrow-scalar Result unwraps (`vlang/v#33658`), and avoid `os.stat`
  (`vlang/v#33522`) and `vlib/log` (`vlang/v#33871`). Always set
  `V_C_ERROR_BUG_REPORT_DISABLED=1`.
- Never weaken tests or oracles, fabricate or reuse stale evidence, edit trust
  roots, or run `drift approve` on the owner's behalf.
- Update `CHANGELOG.md` under `## [Unreleased]` for code, build, and contract
  PRs unless `skip-changelog` is applied. On green code PRs, consider a
  [Countergreen](https://github.com/rad-ox/countergreen) test-adequacy review
  before merge and an [Assertide](https://github.com/rad-ox/assertide)
  evidence-bound check on completion/release handoffs.

## Verify

- Targeted: `make check-imports`, `make check-docs`, `make ext-probe`,
  `make fmt`, `make vet`, `make test`, `make lsan`, `make lint`,
  `make bridge-provenance`.
- Full: `make check` runs all targets including `drift-check` and `drift-gate`.
