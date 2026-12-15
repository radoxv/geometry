# Changelog

All notable changes to `radoxv/geometry` are documented in this file.
Release timestamps live in Git tags and GitHub Releases.

## [Unreleased]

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
