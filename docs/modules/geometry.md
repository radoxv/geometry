# Module `geometry` (Root)

Import: `import geometry` · Error code block: `180000..180999` · Contract:
`.drift/contracts/geometry-core.toml`

## Responsibility

Root module `geometry` provides explicit-unit 2D/3D Euclidean primitives,
Shewchuk exact adaptive geometric predicates, validated OGC Simple Features
2D polygons and convex hulls, unbounded negative-coordinate spatial hashing,
and a 2D R-tree with Morton-ordered bulk loading and exact branch-and-bound
k-NN search.

## Explicit Length Units

All coordinates carry a validated linear length `kernels.units.Unit`
(`u.is_valid() && !u.is_affine() && u.dimension().equals(Dimension{length: 1})`).
Non-length units (e.g. seconds, scalar), affine units, and zero-value `Unit{}`
are rejected with `err_invalid_unit` (`180001`). Binary operations require
exact matching length units (`a.unit().scale() == b.unit().scale()`) and reject
mismatches with `err_unit_mismatch` (`180002`); use `convert(target)` for
explicit unit conversion.

## Public API Summary

### Primitives (`geometry.v`, `bounds.v`)
- `pub const version = '0.3.0'`
- `Point2` (0-heap value): `new_point2(x, y, unit) !Point2`, `is_valid()`,
  `x()`, `y()`, `unit()`, `convert(target) !Point2`,
  `distance(other) !units.Quantity` (overflow/underflow-safe `math.hypot`).
- `Point3` (0-heap value): `new_point3(x, y, z, unit) !Point3`, `is_valid()`,
  `x()`, `y()`, `z()`, `unit()`, `convert(target) !Point3`,
  `distance(other) !units.Quantity` (overflow/underflow-safe 3-arg scaled `math.hypot`).
- `Segment2` (0-heap value): `new_segment2(start, end) !Segment2` (rejects
  mismatched units and zero-length degenerate segments with `err_degenerate`),
  `start()`, `end()`, `unit()`, `length() !units.Quantity`, `bounds() !Bounds2`.
- `Bounds2` / `Bounds3` (0-heap values): `new_bounds2`, `bounds2_from_points`,
  `new_bounds3`, `bounds3_from_points` (enforcing `min <= max` and finite
  coordinates), `intersects`, `contains_point`, `contains_bounds`, `union`,
  `intersection`, `expand`, `area() !units.Quantity` (`Dimension{length: 2}`),
  `volume() !units.Quantity` (`Dimension{length: 3}`),
  `distance_to_point(p) !units.Quantity`, `convert(target)`.

### Exact Predicates (`predicates.v`)
Implemented with Shewchuk adaptive floating-point expansion arithmetic on fixed
stack storage (0 heap allocations). Coordinates are power-of-2 normalized when
exponent magnitude would risk overflow or subnormal underflow; extreme exponent
spans where exact products cannot be represented without underflow/overflow
fail closed with `err_overflow` (`180009`) rather than returning an unreliable
floating-point sign.

- `enum Orientation { unset, clockwise, collinear, counter_clockwise }`
- `enum CircleRelation { unset, inside, on_boundary, outside }`
- `enum SegmentIntersectionKind { unset, disjoint, proper, touching, collinear_overlap }`
- `orient2d(a, b, c Point2) !Orientation`
- `incircle(a, b, c, d Point2) !CircleRelation` — normalizes sign by
  `orient2d(a, b, c)` (permutation-invariant in `(a, b, c)`) and rejects
  collinear `(a, b, c)` with `err_degenerate` (`180006`).
- `point_on_segment(p Point2, seg Segment2) !bool`
- `segment_intersection(s1, s2 Segment2) !SegmentIntersection` — exact
  classification; returns approximate intersection coordinates for `.proper`
  and exact shared endpoint for `.touching`.

### Polygons & Convex Hull (`polygon.v`)
- `enum PointLocation { unset, outside, on_boundary, inside }`
- `enum Winding { unset, clockwise, counter_clockwise }`
- `Polygon2` (single-owner simple single-ring polygon, idempotent `destroy()`;
  polygons with interior holes belong to `geometry.geo`): `new_polygon2(vertices []Point2) !Polygon2`
  validates `>= 3` vertices (trimming at most one closing duplicate when
  `len >= 4`), matching units, non-zero/non-backtracking edges, and simple
  non-self-touching/non-self-intersecting ring using exact `orient2d`
  (automatically accelerating duplicate and simplicity validation to
  `O(N log N)` via sorted indices and exact Shamos–Hoey sweep for `n >= 32`,
  matching the pairwise check on all rings with representable exact predicates).

### Sweep-Line Segment Intersection (`sweep.v`)
Exact multi-segment intersection detection and reporting backed by Shewchuk
adaptive expansion predicates (handling vertical segments, horizontal segments,
collinear overlaps, duplicate segments, shared endpoints, T-junctions,
multi-way star junctions, and near-tangent coordinates without floating-point
event-order corruption):

- `SegmentPairIntersection` (0-heap value): `is_valid()`, `index_a() int`,
  `index_b() int` (`index_a < index_b`), `intersection() SegmentIntersection`.
- `has_segment_intersections(segments []Segment2) !bool` — `O(N log N)` exact
  Shamos–Hoey detection.
- `count_segment_intersections(segments []Segment2) !int` — `O((N + K) log N)`
  exact Bentley–Ottmann pair count.
- `find_segment_intersections_into(segments []Segment2, mut dst []SegmentPairIntersection) !int`
  — `O((N + K) log N)` exact Bentley–Ottmann reporting in canonical ascending
  `(index_a, index_b)` order; strictly error-atomic (leaves `dst` untouched on
  `err_buffer_too_small`, invalid segments, unit mismatch, or predicate overflow).
- Methods: `is_valid()`, `len()`, `unit()`, `vertices_view() []Point2`
  (read-only borrowed slice; never mutate or free), `bounds() !Bounds2`,
  `signed_area() !f64` (origin-shifted Neumaier compensated Shoelace via
  `kernels.numeric.Accumulator`), `area() !units.Quantity`,
  `perimeter() !units.Quantity`, `winding() !Winding` (exact `orient2d` at the
  lexicographically minimum extreme vertex, immune to translation cancellation),
  `contains_point(p Point2) !PointLocation` (exact winding number via `orient2d`),
  `destroy()`.
- `convex_hull(points []Point2) !Polygon2` — Andrew's monotone chain using
  exact `orient2d` (rejects `< 3` non-collinear points with `err_degenerate`).

### Rotating Calipers (`calipers.v`)
All rotating-calipers operations run in `O(H)` time with strictly 0 heap
allocations (operating solely on vertex indices over `Polygon2`), preserve
explicit `units.Unit`, accept CCW or CW rings and weakly convex polygons with
collinear perimeter vertices, handle parallel opposite edges exactly via
Shewchuk `Exp16`/`Exp512` adaptive sign predicates, and fail closed with
`err_not_convex` (`180011`) on non-convex polygons or `err_uninitialized`/
`err_degenerate`/`err_invalid_coords`/`err_overflow` on invalid geometry.

- `PolygonDiameter` (0-heap value): `is_valid()`, `point_a()`, `point_b()`,
  `index_a()`, `index_b()`, `unit()`, `distance() !units.Quantity`.
- `PolygonWidth` (0-heap value): `is_valid()`, `edge_start()`, `edge_end()`,
  `antipodal_point()`, `edge_start_index()`, `edge_end_index()`,
  `antipodal_index()`, `normal_x()`, `normal_y()`, `unit()`,
  `distance() !units.Quantity`.
- `OrientedBox2` (0-heap canonical value with `width >= height > 0`,
  `angle_rad in [0, pi)` and `[0, pi/2)` when `width == height` in `f64`, CCW
  corners `0..3`): `is_valid()`, `center()`, `axis_u_x()`, `axis_u_y()`,
  `axis_v_x()`, `axis_v_y()`, `angle_rad()`, `unit()`, `width() !units.Quantity`,
  `height() !units.Quantity`, `area() !units.Quantity` (`Dimension{length: 2}`),
  `perimeter() !units.Quantity`, `corner(index int) !Point2`,
  `corners() ![4]Point2`, `bounds() !Bounds2` (`corner`, `corners`, and
  `bounds` fail closed with `err_overflow` if extreme translation or aspect
  ratio collapses the four `f64` corners).
- Methods on `&Polygon2`:
  - `is_convex() !bool` — O(H) exact convexity and turning-number check (0 heap
    allocations on both `true` and `false` outcomes).
  - `diameter() !PolygonDiameter` — exact maximum vertex-pair distance with
    component-sorted `Exp32` squared-distance near-tie resolution and canonical
    lexicographical `(point_a, point_b)` tie-breaking.
  - `width() !PolygonWidth` — minimum perpendicular distance between parallel
    supporting lines via unnormalized exact-determinant scaling and exact
    `Exp512` rational near-tie comparison with canonical supporting-line angle
    tie-breaking.
  - `min_area_bounding_box() !OrientedBox2` — minimum-area enclosing oriented
    rectangle via unnormalized exact-determinant scaling and exact `Exp512`
    rational near-tie comparison (tie-broken by perimeter, canonical angle, then
    supporting edge).
  - `min_perimeter_bounding_box() !OrientedBox2` — minimum-perimeter enclosing
    oriented rectangle via unnormalized exact-determinant scaling and exact
    `Exp512` rational near-tie comparison (tie-broken by area, canonical angle,
    then supporting edge).

### Spatial Hashing `Grid[T]` (`grid.v`)
- `GridConfig { cell_size f64, unit units.Unit, max_items int, bucket_count int, max_item_cells int, max_query_cells int }` with `validate() !`.
- Maps arbitrary positive and **negative** coordinates via IEEE-754
  `math.floor(coord / cell_size)` (with negative subnormal underflow `-0.0`
  from `coord < 0` explicitly mapped to cell `-1`, and finiteness /
  `[-2^62, 2^62]` range checked before `i64` conversion) and hashes
  `(cell_x, cell_y)` into a chained bucket table stored in `memory.Buffer`.
- `new_grid[T](cfg GridConfig) !Grid[T]`, `insert(bounds Bounds2, item T) !`,
  `count_query(query Bounds2) !int`,
  `query_into(query Bounds2, mut dst []GridHit[T]) !int` (error-atomic,
  deduplicated by insertion ID), `len()`, `unit()`, `cell_size()`, `clear()`,
  `destroy()`.

### 2D `RTree[T]` (`rtree.v`)
- `enum BulkLoadPolicy { unset, morton, str }` (`.unset` fails closed with `err_invalid_config`).
- `RTreeConfig { unit units.Unit, max_entries int, max_items int }`
  (`max_entries in 4..128`, `max_items > 0`) with `validate() !`.
- `new_rtree[T](cfg RTreeConfig) !RTree[T]`: dynamic insertion with quadratic
  split and strict parent-contains-all-children MBR maintenance.
- `bulk_load_rtree[T](cfg RTreeConfig, items []RTreeItem[T]) !RTree[T]`:
  quantizes centroids onto `[0, 65535]^2`, sorts by `collections.spatial.morton2`
  Z-order code, and packs bottom-up into a balanced R-tree (preserved unchanged).
- `bulk_load_rtree_with_policy[T](cfg RTreeConfig, items []RTreeItem[T], policy BulkLoadPolicy) !RTree[T]`:
  explicit opt-in bulk-loading supporting `.morton` (identical to
  `bulk_load_rtree`) and `.str` (recursive Sort-Tile-Recursive X-slice / Y-tile
  packing at every level, preserving original item insertion IDs for identical
  `query_into` hit sets and `nearest_into` `(distance, orig_insertion_id)`
  tie-breaking).
- `insert(bounds Bounds2, item T) !`, `count_query(query Bounds2) !int`,
  `query_into(query Bounds2, mut dst []RTreeHit[T]) !int`,
  `nearest_into(point Point2, k int, mut dst []NearestHit[T]) !int` (exact
  branch-and-bound k-NN ordered by ascending `f64` AABB distance with ties
  broken deterministically by ascending insertion ID), `verify_invariants() !`
  (checks parent MBR containment, exact item count, and uniform leaf depth),
  `len()`, `height()`, `unit()`, `clear()`, `destroy()`.
