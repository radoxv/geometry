# Changelog

All notable changes to `radoxv/geometry` are documented in this file.
Release timestamps live in Git tags and GitHub Releases.

## [Unreleased]

- Initial `0.1.0` Phase-07 library implementation across three modules:
  - `geometry`: explicit-unit `Point2`/`Point3`, `Bounds2`/`Bounds3`,
    `Segment2`, Shewchuk exact adaptive `orient2d`/`incircle`/segment
    intersection, validated simple `Polygon2` and `convex_hull`,
    negative-coordinate spatial-hashing `Grid[T]`, and 2D `RTree[T]` with
    Morton-ordered bulk loading and exact k-NN search.
  - `geometry.geo`: explicit-axis `Crs` (CRS84, EPSG:4326, EPSG:3857,
    EPSG:4978 ECEF, WGS 84 UTM zones 1..60 N/S, local ENU), WGS 84 ellipsoidal
    and spherical geodesics, antimeridian-aware `GeoBounds`, bounded RFC 7946
    GeoJSON parser/reader/encoder built on `codec.json`, and Hilbert/Morton
    CRS-checked `SpatialIndex[T]`.
  - `geometry.spatial`: 0-heap `FrameId`, Hamilton right-handed unit
    `Quaternion` (including SLERP and geodesic angular distance), SO(3)
    `Rotation`, frame-tagged `Pose`, and frame-checked SE(3) `Transform`
    composition and chain evaluation.
