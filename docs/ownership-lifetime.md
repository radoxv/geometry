# Ownership, Lifetime (`-gc none`), and Error Atomicity

This document specifies memory ownership, view lifetimes, error atomicity,
concurrency guarantees, and `vlint` invariants for `radoxv/geometry` under both
**V default GC** and **`-gc none`** (gated at 0 leaks and 0 ASan/UBSan findings
via `make lsan`).

V does not enforce affine ownership or automatic RAII destructors. Accordingly,
`radoxv/geometry` keeps all geometric value types strictly 0-heap and equips
every heap-owning container with an explicit, idempotent `destroy()` method.

## 1. Ownership Matrix (GC Default & `-gc none`)

| Category | Public types | Cleanup under `-gc none` | Copy & concurrency rule |
| --- | --- | --- | --- |
| **0-heap value types** | `geometry`: `Point2`, `Point3`, `Bounds2`, `Bounds3`, `Segment2`, `SegmentIntersection`, `SegmentPairIntersection`, `PolygonDiameter`, `PolygonWidth`, `OrientedBox2`, `Orientation`, `CircleRelation`, `PointLocation`, `Winding`, `SegmentIntersectionKind`, `BulkLoadPolicy`, `GridConfig`, `RTreeConfig`. `geometry.geo`: `AxisOrder`, `Hemisphere`, `CrsKind`, `GeodesicModel`, `Crs`, `GeoPoint`, `GeoBounds`, `GeoJsonLimits`, `GeometryKind`, `PropertyKind`, `IndexOrder`, `SpatialIndexConfig`. `geometry.spatial`: `FrameId`, `EulerOrder`, `Tolerance`, `Quaternion`, `Rotation`, `Pose`, `Transform`. Generic hit/item descriptors (`GridHit[T]`, `RTreeItem[T]`, `RTreeHit[T]`, `NearestHit[T]`, `SpatialIndexItem[T]`, `SpatialIndexHit[T]`, `GeoRadiusHit[T]`) are 0-heap when `T` is a plain value type. | None (0 heap allocations) | Freely copyable immutable values (for generic hit/item wrappers, copyability and lifetime depend on caller payload `T`). |
| **Single-owner heap containers** | `memory.Buffer`-backed: `geometry.Grid[T]`, `geometry.RTree[T]`, `geo.SpatialIndex[T]`. Pre-sized V-slice-backed: `geometry.Polygon2`, `geo.GeoGeometry`, `geo.FeatureProperty`, `geo.Feature`, `geo.FeatureCollection`. | Call `destroy()` once owned use ends (strictly idempotent; frees all owned buffers/slices/nested strings, zeroes metadata, and marks uninitialized). | **Single owner only:** never destroy shallow copies. Read-only query methods do not mutate container fields, but CI runs with `run_tsan: false` and does not gate concurrent multi-thread access. `Grid[T]`, `RTree[T]`, and `SpatialIndex[T]` store shallow copies of `T` and never invoke destructors on `T`; callers must keep any resource referenced by `T` alive through the last hit use. |
| **Borrowed views** | `Polygon2.vertices_view()`, `GeoGeometry.coords_view()`, `GeoGeometry.ring_view(i)`, `Feature.geometry()`, `Feature.id()`, `Feature.property_at(i)`, `FeatureProperty.key()`, `FeatureProperty.as_string()`, `FeatureCollection.feature_at(i)` | **Never mutate or free** | Valid strictly while the owning `Polygon2` / `GeoGeometry` / `Feature` / `FeatureProperty` / `FeatureCollection` remains alive and unmutated. |
| **Owned error & string returns** | `IError` from any `!` API; `FrameId.name() string` | Release errors via `errors.destroy_error(err)` (safe for static-literal errors). `FrameId.name()` allocates a caller-owned string (free it under `-gc none` or prefer 0-heap `FrameId.name_into(mut dst)`). | Single owner. |

## 2. Error Atomicity Matrix

| Module | Operations | Observable state after error |
| --- | --- | --- |
| `geometry` | `new_point*`, `new_bounds*`, `new_polygon2`, `convex_hull`, `orient2d`, `incircle`, `segment_intersection`, `Polygon2.is_convex`, `Polygon2.diameter`, `Polygon2.width`, `Polygon2.min_area_bounding_box`, `Polygon2.min_perimeter_bounding_box` | Pure or newly allocated; partial buffers freed on construction failure. Calipers queries are strictly read-only and 0-heap. |
| `geometry` | `Grid.insert`, `RTree.insert`, `RTree.bulk_load` | Two-phase validation & pre-capacity reservation: on unit mismatch, invalid bounds, `max_items`, `max_item_cells`, or allocation overflow, `len()` and indexed contents remain completely unchanged. |
| `geometry` | `Grid.query_into`, `RTree.query_into`, `RTree.nearest_into`, `find_segment_intersections_into` | Count/validate/staging pass runs before writing `dst`: if `dst.len` is too small (`err_buffer_too_small`) or inputs/predicates fail, `dst` is completely untouched. |
| `geometry.geo` | `Crs.transform`, `geodesic_distance`, `geodesic_radius_bounds`, `geodesic_distance_to_bounds`, `GeoBounds.contains/intersects` | Pure 0-heap value operations; no mutable state. |
| `geometry.geo` | `parse_geojson`, `read_geojson` | Partial features/rings/strings are freed via `defer` rollback before returning error; `read_geojson` caps file reads at `limits.json_limits.max_bytes` using `os.open` + bounded `read` without `os.stat`. |
| `geometry.geo` | `encode_geojson_into` | Pre-validates limits and encodes into a bounded scratch `codec.json.OwnedEncoder` before copying into `dst`; if `dst` is too small or JSON/member limits are exceeded, `dst` is completely untouched. |
| `geometry.geo` | `SpatialIndex.insert`, `SpatialIndex.bulk_load`, `SpatialIndex.query_into`, `SpatialIndex.query_radius_into` | `insert`/`bulk_load` validate CRS, bounds, capacity, and antimeridian split capacity before mutating; `query_into` and `query_radius_into` stage/validate all candidates before writing `dst`, leaving `dst` untouched on `err_buffer_too_small` or Vincenty antipodal `err_convergence`. |
| `geometry.spatial` | All `Quaternion`, `Rotation`, `Pose`, `Transform`, `FrameId` operations | Pure 0-heap value operations (except `FrameId.name()`, which allocates an owned string copy); `FrameId.name_into` checks `dst.len` before writing a single byte. |

## 3. V 0.5.3 `-gc none` & `vlint` v2 Invariants

`vlint.toml` enables `gc_none = true` and `v_version = "0.5.3"`
across all modules and examples:

- **Fixed stack scratch for exact predicates:** `predicates.v` uses stack-only
  `[N]f64` arrays without slicing fixed arrays inside loops (avoiding
  `mem-fixed-array-slice-leak` and `mem-loop-alloc`).
- **Pre-sized buffers everywhere:** `Grid`, `RTree`, `Polygon2`, GeoJSON
  parsing, and `SpatialIndex` allocate via `memory.Buffer[T]` or pre-sized
  slices and check `memory.checked_mul_u64`/`checked_add_u64` before sizing.
- **No `os.stat` (`vlang/v#33522`) or `vlib/log` (`vlang/v#33871`):**
  `geo.read_geojson` reads bounded chunks through `os.open` and frees `io.Eof{}`
  boxes via `unsafe { free(err._object) }`.
- **Narrow-scalar Result isolation (`vlang/v#33658`):** where owning structs
  with `defer { x.destroy() }` are live, narrow-scalar `!` unwraps (including
  `Polygon2.is_convex() !bool`) are isolated from borrow-provenance promotion
  so `make lsan` reports 0 leaked bytes across every test binary and example.
