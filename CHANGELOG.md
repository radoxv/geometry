# Changelog

All notable changes to `radoxv/geometry` are documented in this file.
Release timestamps live in Git tags and GitHub Releases.

## [Unreleased]

- Add a fail-closed Linux CI gate requiring 65% line coverage per executable library source file.

## 0.3.2

- Avoid segment staging on small intersection searches; update vlint, DRIFT, and shared workflows.

- **Tooling (`vlint.toml`):** enable `vlint 0.3.6` rules `mem-spawn-stack-addr-leak = "error"` (`vlang/v#35004`) and `mem-uninit-voidptr-hazard = "warn"` (76/76 rules).
- **CI & Concurrency (`geometry_test.v`, `Makefile`, `.github/workflows/ci.yml`, `docs/testing.md`, `README.md`):** add multi-threaded `spawn` ThreadSanitizer tests under `-gc none`, add `make tsan` and `make check-ci`, and enable `run_tsan: true` in CI.

## 0.3.1
- **`geometry` (`predicates.v`, `sweep.v`, `polygon.v`, `bounds.v`):**
  - Tightened `incircle` Stage-A floating-point filter with a widened Shewchuk constant, per-term exact-zero-aware underflow allowances, a `2^-1068` subnormal rounding floor, and a bit-exact upward power-of-2 retry so subnormal degree-4 permanents (`~1e-78..1e-80`) fall back to exact arithmetic without regressing mixed-scale or tiny-determinant inputs.
  - Hardened `sweep.v` exact crossing fallback paths (`sh_cmp_seg_point`, `bo_exact_cmp_crossing_coord`, `bo_exact_cmp_crossings_axis`, `bo_cmp_seg_at_event`) with direct horizontal/vertical comparisons and bit-exact upward power-of-2 normalization (`sweep_scale_exact`) for `0 < m < 1.0`, eliminating spurious `err_overflow` failures at `1e-45..1e-60` and `1e-130` while preserving mixed-scale and duplicate-horizontal crossings.
  - Upgraded `Polygon2.signed_area()` to exact 0-heap compressed Shewchuk `Exp512` superaccumulation over 106-bit `two_diff` + FMA products with per-product `frexp`/`ldexp` normalization and a canonical permutation-invariant anchor (fixing >106-bit cancellation, wrong-sign thin triangles, extreme-aspect-ratio and mixed-magnitude concave polygons, `1e154` intermediate overflow, and `1e-200` positive-area underflow), aligned `Bounds2.area()`/`Bounds3.volume()` positive underflow rejection and `Polygon2.area()` unit-scale overflow with `err_overflow`, and replaced the underflow-prone dot product in `new_polygon2` backtracking detection with exact coordinate-sign comparison.
- **`geometry.geo` (`geo/crs.v`):**
  - Added fail-closed UTM inverse domain bounds in `utm_to_geodetic` matching the forward `geodetic_to_utm` domain (`|lat| < 89.9°`, `|dlon| <= 45°`, clamping only the `<= 1e-8°` 4th-order Krüger boundary roundoff) so out-of-domain easting/northing coordinates reject with `err_invalid_coords` (`181003`) and every accepted inverse point reprojects cleanly.
  - Fixed `vincenty_inverse_core` convergence tolerance (`min(1e-13, 1e-12 * |lam|)`), recomputed distance intermediates at the final converged longitude, added colatitude-accurate `sin`/`cos` (`90 - |lat|`), exact `sin`/`cos` near `±90°` longitude, and cancellation-free reduced-latitude differencing `atan2((1-f)*sin(dlat), ...)` (eliminating near-pole `89.9°` and `90°`-longitude bearing jumps), and combined metric factors with `deg_to_rad` on tiny separations so subnormal `2^-1074°` distances remain non-zero.
  - Aligned `initial_bearing_rad` with exact polar azimuths, cancellation-free spherical azimuth, normalized tangent-plane azimuth for sub-`1e-8°` mid-latitude / sub-`1e-11°` near-pole separations, degree-domain seam-safe differencing, and `+0.0` normalization.
- **`geometry.spatial` (`spatial/rotation.v`):**
  - Updated `quaternion_normalize` and `quaternion_from_axis_angle` to compute direct unscaled norms in `[1e-140, 1e140]` (preserving subnormal tiny-angle precision down to `2^-1074`), `math.frexp`/`math.ldexp` scaling outside that range (fixing `1e308` norm overflow and `sin(half)/n` underflow), and exact Shewchuk grow-expansion checking at the `1e-300` threshold.
  - Delegated `Quaternion.rotate_vec3` through `Rotation.rotate_vec3` with per-row overflow and subnormal-product upward-scaling fallbacks (`rotate_row_safe`), preserving mixed-magnitude and subnormal vector components identically across quaternion and matrix paths.

## 0.3.0

- **`geometry` (`RTree[T]` STR bulk loading — `rtree.v`):** preserved existing
  Morton `bulk_load_rtree[T]` unchanged and added opt-in `BulkLoadPolicy`
  (`.unset`, `.morton`, `.str`) and
  `bulk_load_rtree_with_policy[T](cfg, items, policy)`:
  - Recursive Sort-Tile-Recursive (STR) X-slice / Y-tile bottom-up packing at
    every tree level with overflow-safe centroids (`0.5 * min + 0.5 * max`) and
    in-place `O(N log N)` introsort.
  - Preserves original item insertion IDs so `nearest_into` equal-distance ties
    and `query_into` hit sets match Morton `bulk_load_rtree` and linear scan
    identically while reducing sibling MBR overlap by up to 93.6% and improving
    range/k-NN throughput across uniform, clustered, and skewed datasets.
- **`geometry` (exact sweep-line segment intersection — `sweep.v`, `polygon.v`):**
  - Added 0-heap `SegmentPairIntersection`, `has_segment_intersections`,
    `count_segment_intersections`, and error-atomic
    `find_segment_intersections_into` in canonical `(index_a < index_b)` order.
  - Exact `O(N log N)` Shamos–Hoey detection and exact `O((N + K) log N)`
    Bentley–Ottmann reporting backed by Shewchuk adaptive expansion predicates
    and compressed rational crossing-event comparison, handling vertical
    segments, horizontal segments, collinear overlaps, duplicate segments,
    T-junctions, multi-way star junctions, and near-tangent coordinates without
    floating-point event-order corruption.
  - Accelerated `new_polygon2` simplicity and duplicate-vertex validation to
    `O(N log N)` for `n >= 32` using sorted vertex indices and exact
    Shamos–Hoey ring sweep (preserving identical accept/reject semantics on all
    rings with representable exact predicates; disjoint edges with extreme
    >900-bit exponent spans are pruned without invoking `orient2d`).
- **`geometry.geo` (geodesic bounding-box prefilter & radius search — `geo/crs.v`, `geo/bounds.v`, `geo/spatial_index.v`):**
  - Added 0-heap `geodesic_radius_bounds(center, radius_m, model)` using the
    provable WGS 84 global meridional curvature lower bound `M(0) = b^2 / a`
    (`~6,335,439.33 m < b`) and spherical cap dominance so zero false negatives
    occur at the equator, poles (`±90°`), or antimeridian (`±180°`).
  - Added exact `geodesic_distance_to_bounds(point, bounds, model)` (0.0 when
    contained, single `geodesic_distance` fast path for point boxes, and exact
    4-edge/meridian-interior minimization for general `GeoBounds`), plus exact
    coincident-pole `0.0 m` handling in `geodesic_distance`.
  - Added `GeoRadiusHit[T]`, `SpatialIndex.count_radius`, and error-atomic
    `SpatialIndex.query_radius_into` (ordered by ascending geodesic distance
    with deterministic insertion-ID tie-breaking; leaves `dst` untouched on
    `err_buffer_too_small` or Vincenty antipodal `err_convergence`).
- **Verification & Contracts:** added unit, fail-closed, and differential oracle
  law tests (`geometry_test.v`, `geometry_laws_test.v`, `geo/geo_test.v`,
  `geo/geo_laws_test.v`) verified with 0 leaks under `-gc none` ASan/LSan/UBSan
  and 0 `vlint` diagnostics; expanded `.drift/contracts/geometry-core.toml`
  (+4 cases) and `.drift/contracts/geometry-geo.toml` (+3 cases) to `3 contracts
  / 47 cases` (`176` contract mutants killed, `0` survived).

## 0.2.0

- **`geometry` (rotating calipers — `calipers.v`):** added O(H), deterministic,
  0-heap rotating calipers on validated convex `Polygon2` preserving explicit
  `kernels.units.Unit`:
  - `Polygon2.is_convex() !bool` — O(H) exact Shewchuk `orient2d` convexity and
    turning-number check (strictly 0 heap allocations on both `true` and `false`
    outcomes), accepting CCW/CW rings and weakly convex polygons with collinear
    perimeter vertices and failing closed on degenerate/non-finite/
    mismatched-unit inputs.
  - `Polygon2.diameter() !PolygonDiameter` — exact O(H) antipodal sweep with
    full parallel-edge handling and component-sorted `Exp32` squared-distance
    near-tie resolution (`point_a`, `point_b`, `index_a`, `index_b`, `distance`),
    accurate across subnormals (`2^-1074`) and extreme mixed-aspect ratios.
  - `Polygon2.width() !PolygonWidth` — O(H) minimum supporting-line distance
    using unnormalized exact-determinant scaling and exact `Exp512` rational
    near-tie comparison (`edge_start`, `edge_end`, `antipodal_point`, inward
    unit normal, `distance`) with canonical tie-breaking.
  - `Polygon2.min_area_bounding_box() !OrientedBox2` and
    `Polygon2.min_perimeter_bounding_box() !OrientedBox2` — O(H) 4-caliper
    oriented bounding boxes using unnormalized exact-determinant scaling,
    exact `Exp512` rational near-tie comparison, canonical frame normalization
    (`width >= height`, `angle_rad in [0, pi)`, CCW corners `0..3` validated
    for distinct CCW representability, overflow-safe `area()` with
    `Dimension{length: 2}`, `perimeter()`, and `bounds()`).
  - Added error code `err_not_convex` (`180011`) for fail-closed rejection of
    non-convex polygons.
- **Verification, CI & Release:** added `O(H^2)` differential oracle and law
  tests across triangles, rectangles with parallel edges, regular even/odd
  polygons (`H = 3..256`), weakly convex collinear polygons, seeded random
  hulls, CW/cyclic-shift invariance, and `1e±150` scales; expanded
  `.drift/contracts/geometry-core.toml` (+4 cases, `3 contracts / 40 cases`);
  added `bridge-provenance` to `make drift-gate`; enabled
  `attach_drift_evidence: true` in `.github/workflows/release.yml`; updated
  CI dependency pins in `.github/workflows/ci.yml`.

## 0.1.0

Initial open-source Phase-07 release under the MIT License.

- **`geometry` (root):** explicit-unit `Point2`/`Point3`, `Bounds2`/`Bounds3`,
  `Segment2`, Shewchuk exact adaptive Stage-A + expansion `orient2d`/`incircle`/
  segment intersection, validated simple `Polygon2` (error-free compensated
  Shoelace area, exact extreme-vertex `winding()`, exact winding-number
  `contains_point`) and `convex_hull`, negative-coordinate spatial-hashing
  `Grid[T]` with atomic limits, and 2D `RTree[T]` with `collections.spatial.morton2`
  bulk loading, exact branch-and-bound k-NN, and `verify_invariants()`.
- **`geometry.geo`:** explicit-axis WGS 84 `Crs` family (OGC:CRS84, EPSG:4326,
  EPSG:3857 Web Mercator with pole guard, EPSG:4978 ECEF, WGS 84 UTM 1..60 N/S
  4th-order Krüger, local ENU), WGS 84 ellipsoidal (Vincenty) and spherical
  (Haversine) geodesics, antimeridian-aware `GeoBounds` with `±180°` seam
  equivalence, bounded RFC 7946 GeoJSON subset parser/reader/encoder built on
  `codec.json`, and native degree-domain Hilbert/Morton `SpatialIndex[T]` with
  antimeridian splitting and `verify_invariants()`.
- **`geometry.spatial`:** 0-heap `FrameId`, Hamilton right-handed unit
  `Quaternion` (SLERP, antipodal canonicalization, geodesic angular distance),
  SO(3) `Rotation` (reflection rejection, Newton-Schulz polar projection,
  Shepperd branches, REP-103 ZYX & XYZ Euler conversions with gimbal-lock
  canonicalization), frame-tagged `Pose`, and frame-/unit-checked SE(3)
  `Transform` composition and `compose_chain`.
- **Verification & Governance:** acyclic Phase-07 DAG (`base`, `memory`,
  `kernels`, `collections`, `codec` only), 0-leak `-gc none` ASan/LSan/UBSan
  (`make lsan`), 0-diagnostic `vlint` policy v2 (`gc_none = true`), external
  `VMODULES` probe, Windows cross-check, reproducible `make package`, and
  3 owner-approved DRIFT contracts (`3/3 green`, `36/36 verified`, `131`
  contract mutants killed).
