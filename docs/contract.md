# Behaviour Contracts and DRIFT Assurance

DRIFT schema `0.3` is the sole authoritative source for approved behavioural
contracts (CLI version pin in `tools/drift/cli-version` and source revision in
`tools/drift/revision`). `README.md` and `docs/modules/*.md` document the API;
they never override approved contracts.

## Contract Plan (3 Modules, 40 Cases)

All 3 contracts use the typed `geometry-api@1` profile
(`.drift/profiles/geometry-api@1.toml`), combining concrete positive
golden-vector cases and dedicated negative/rejection cases (`writes = []`,
`then.ok = false`, `then.error_code = "18xxxx"`, `then.category = "invalid_input"`
or `"limit_exceeded"`): 16 cases in `geometry-core` and 12 cases each in
`geometry-geo` and `geometry-spatial`.
- `when.*` fields specify deterministic scenario inputs (`operation`,
  `text_arg`, `text_secondary`, `int_input`, `int_arg`, `int_limit`,
  `float_input`, `samples`, `samples_b`, `flag`);
- `then.*` fields assert observable outputs (`ok`, `int_output`,
  `int_secondary`, `bool_output`, `bool_secondary`, `text_output`, `items`);
- `then.error_code` asserts the stable decimal error code (`180000..182999`, or
  `""` on success) and `then.category` asserts the canonical `base.errors.Code`
  category name — never fragile prose messages.

| Contract file | Module | Code binding | Target properties |
| --- | --- | --- | --- |
| `.drift/contracts/geometry-core.toml` | `geometry` | `geometry.v`, `predicates.v`, `bounds.v`, `polygon.v`, `calipers.v`, `grid.v`, `rtree.v`, `geometry_test.v`, `geometry_laws_test.v` | Positive: extreme-scale `hypot` distance & unit convert, `Bounds2` overlap/intersection/area, Shewchuk exact `orient2d` near-collinear & `incircle`, segment intersection & `Polygon2` winding/hull, O(H) rotating calipers `diameter`/`width`/`min_area_bounding_box`/`min_perimeter_bounding_box`, negative-coordinate `Grid` hashing, `RTree` containment/Morton bulk/k-NN. Negative (`ok = false`, `writes = []`): unit mismatch (`180002`), inverted bounds (`180003`), degenerate `incircle` (`180006`), non-convex polygon (`180011`), atomic `Grid` limit/undersized `dst` (`180007`, `180008`), zero-value fail-closed (`180004`). |
| `.drift/contracts/geometry-geo.toml` | `geometry.geo` | `geo/crs.v`, `geo/bounds.v`, `geo/geojson.v`, `geo/spatial_index.v`, `geo/geo_test.v`, `geo/geo_laws_test.v` | Positive: CRS84↔EPSG:4326 axis swap, golden EPSG:3857 Web Mercator, golden UTM 33N/56S & ECEF/ENU, golden WGS 84 Vincenty & Haversine distances, antimeridian `GeoBounds` contains/split/overlap, RFC 7946 GeoJSON round-trip & Hilbert antimeridian `SpatialIndex`. Negative (`ok = false`, `writes = []`): CRS mismatch (`181002`), Web Mercator pole rejection (`181003`), unset geodesic model (`181005`), unclosed GeoJSON polygon ring (`181006`), `max_features` cap (`181007`), atomic undersized `encode_geojson_into` `dst` (`181008`). |
| `.drift/contracts/geometry-spatial.toml` | `geometry.spatial` | `spatial/spatial.v`, `spatial/rotation.v`, `spatial/pose.v`, `spatial/spatial_test.v`, `spatial/spatial_laws_test.v` | Positive: `FrameId` `name_into`, unit `Quaternion` active 90° rotation/antipodal/SLERP, SO(3) `Rotation` & Shepperd `pi`-branch + REP-103 ZYX Euler vector, `Pose` unit conversion, non-commuting SE(3) `Transform` composition & `apply_pose` (`(3, 6, 4)`), `compose_chain`. Negative (`ok = false`, `writes = []`): invalid `FrameId` (`182001`), atomic undersized `name_into` (`182012`), zero-norm quaternion (`182008`), improper reflection `det == -1` (`182010`), frame mismatch (`182002`), unit mismatch (`182003`). |

## Governance Rules

- **Owner-only approval:** Agents draft and check `.drift/config.toml` and
  `.drift/contracts/geometry-*.toml` but never run `drift approve` on the
  owner's behalf, never hand-edit `[approval]`, and never forge
  `tools/drift/cli.sha256` or observations.
- **No production dependency on DRIFT:** `tools/check_imports.py` rejects any
  `drift_v` import outside `tools/drift/tests/`.
- `verified` proves only the declared predicates under the pinned bridge
  protocol; `killed` measures contract-mutant sensitivity, not an
  implementation-wide mutation score. See [docs/governance.md](governance.md)
  and [docs/evidence.md](evidence.md).
