# Changelog

All notable changes to `radoxv/geometry` are documented in this file.
Release timestamps live in Git tags and GitHub Releases.

## [Unreleased]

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
