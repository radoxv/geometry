# Mathematical Laws & Independent Oracles

Every module in `radoxv/geometry` pairs unit tests with deterministic,
pinned-seed law tests (`*_laws_test.v`) verified against independent reference
oracles.

## 1. Root Module `geometry` (`geometry_laws_test.v`)

1. **Metric axioms for `Point2.distance` and `Point3.distance`:**
   - Identity of indiscernibles: `d(a, a) == 0`.
   - Symmetry: `d(a, b) == d(b, a)` (bit-exact via symmetric `math.abs(dx)`).
   - Triangle inequality: `d(a, c) <= d(a, b) + d(b, c) + tol` across extreme
     scales (`1e-150` through `1e+150`, verifying no intermediate squaring
     overflow/underflow).
   - Unit equivariance: `d(a.convert(u2), b.convert(u2)) ≈ d(a, b).convert(u2)`.
2. **Shewchuk exact `orient2d` laws (exact, zero tolerance):**
   - Antisymmetry under swap: `orient2d(a, b, c) == -orient2d(a, c, b)`.
   - Cyclic invariance: `orient2d(a, b, c) == orient2d(b, c, a) == orient2d(c, a, b)`.
   - Independent exact integer oracle: on integer lattice points scaled by
     powers of two (including near-collinear triplets where naive `f64`
     determinant loses all significant bits), `orient2d` matches exact widened
     multi-precision integer cross-product sign bit-for-bit.
   - Degeneracy robustness: Shewchuk perturbation grids `(1 + k*eps, 1 + m*eps)`
     around collinear diagonals yield consistent monotonic signs.
3. **Shewchuk exact `incircle` laws:**
   - Permutation invariance over non-collinear `(a, b, c)`: all 6 permutations of
     `(a, b, c)` produce the identical `CircleRelation` for `d`.
   - Exact cocircular boundary: all 4 vertices of any axis-aligned rectangle or
     Pythagorean-triple circle return `.on_boundary`; strict inward/outward
     1-ULP perturbations return `.inside`/`.outside`.
4. **Segment intersection, OGC `Polygon2` / `convex_hull`, and rotating calipers laws:**
   - Symmetry of `segment_intersection(s1, s2)` and `segment_intersection(s2, s1)`.
   - Convex hull idempotence: `convex_hull(hull.vertices)` preserves the exact
     hull vertex cycle and area; every input point is `.inside` or
     `.on_boundary` of the hull; input permutation invariance.
   - Polygon winding reversal negates `signed_area()` and preserves `area()`.
   - **Rotating calipers `O(H^2)` differential oracle:** across acute/obtuse/
     needle triangles, squares and rectangles with parallel opposite edges,
     regular even and odd polygons (`H = 3..256`), weakly convex polygons with
     collinear perimeter vertices, seeded random hulls, and extreme scales
     (`1e-150`, `1e+150`), `O(H)` `diameter`, `width`, `min_area_bounding_box`,
     and `min_perimeter_bounding_box` match the exhaustive `O(H^2)` all-pairs /
     all-edge-directions oracle; every OBB encloses all vertices, touches all
     4 sides, satisfies `width <= obb.height <= obb.width <= diameter`,
     `poly.area <= min_area_obb.area <= min(2 * poly.area, aabb.area)`,
     `poly.perimeter <= min_perim_obb.perimeter`, and is invariant under CW
     reversal and cyclic vertex shifts.
5. **Spatial index exact recall & structural invariants (`Grid[T]` & `RTree[T]`):**
   - **Differential oracle:** for random positive and **negative** coordinate
     boxes (straddling `x = 0`, `y = 0`, and cell boundaries `-k * cell_size`),
     `Grid.query_into` and `RTree.query_into` return the **exact same set** of
     hits as an O(N) brute-force linear scan oracle, with zero duplicates.
   - **R-tree containment invariant:** after every dynamic `insert` and after
     `bulk_load`, `RTree.verify_invariants()` proves every parent node MBR
     contains all child node MBRs and all leaves lie at uniform depth.
   - **Exact k-NN oracle:** `RTree.nearest_into(p, k)` matches brute-force sorted
     exact AABB distances in ascending distance order across both Morton and
     `BulkLoadPolicy.str` bulk-loaded trees (preserving original insertion IDs
     for deterministic equal-distance tie-breaking across uniform, clustered,
     and skewed distributions).
   - **Sweep-line differential oracle (`sweep.v` & `new_polygon2`):**
     `has_segment_intersections`, `count_segment_intersections`, and
     `find_segment_intersections_into` match `O(N^2)` exhaustive pairwise
     `segment_intersection` across star junctions, vertical/horizontal/collinear
     overlaps, duplicate segments, T-junctions, `1e12`-translated near-tangent
     bundles, disjoint parallel diagonals, and seeded random integer/float sets;
     large-ring (`N >= 32`) `new_polygon2` Shamos–Hoey validation matches the
     `O(N^2)` ring oracle.
   - **Error atomicity:** failed `insert` or undersized `query_into` leaves
     container state and `dst` unchanged.

## 2. Submodule `geometry.geo` (`geo/geo_laws_test.v`)

1. **CRS round-trip & axis-order laws:**
   - Exact axis swap: `CRS84 -> EPSG:4326 -> CRS84` is bit-exact identity.
   - Web Mercator round-trip (`CRS84 <-> EPSG:3857`) for `|lat| <= 85°`: error
     `<= 1e-11°` (`< 1e-6 m`).
   - ECEF round-trip (`CRS84 <-> EPSG:4978` with height `h in [-500m, 50000m]`):
     horizontal error `<= 1e-11°`, vertical error `<= 1e-7 m`.
   - UTM Krüger round-trip (`CRS84 <-> WGS84 UTM` within ±3° of central
     meridian, `lat in [-80°, 84°]`): position error `<= 1e-3 m` (sub-millimeter).
   - Local ENU round-trip (`CRS84 <-> Local ENU`): error `<= 1e-7 m`; origin
     maps to `(0, 0, 0)`.
2. **Geodesic metric laws (WGS 84 ellipsoid & mean sphere):**
   - Zero self-distance, symmetry `d(a, b) == d(b, a)` within `1e-9 m`,
     triangle inequality, and known WGS 84 reference baselines (equatorial
     quarter-circumference, meridional pole-to-pole half-circumference
     `~20_003_931.4586 m`, and antipodal safeguard).
3. **Antimeridian `GeoBounds` & `SpatialIndex[T]` differential oracle:**
   - For wrapping (`west > east`) and non-wrapping boxes, `GeoBounds.contains`
     and `GeoBounds.intersects` match an independent modular-longitude oracle
     (including `lon = -180°` / `+180°` seam equivalence).
   - `geo.SpatialIndex.query_into` returns the exact set of intersecting items
     compared to brute-force `GeoBounds.intersects`, including items and queries
     crossing the antimeridian, with zero duplicate hits.
   - **Geodesic radius differential oracle (`geodesic_radius_bounds`,
     `geodesic_distance_to_bounds`, `SpatialIndex.query_radius_into`):**
     matches full linear geodesic scan with zero false negatives and exact
     ascending `(distance_m, insertion_id)` ordering across the equator
     (`M(0) = b^2/a < b` meridional curvature boundary), poles (`±90°`,
     `±89.999°`), antimeridian (`±179.999°`, `±180°` seam), non-point
     `GeoBounds` (meridian interior minimum), zero radius, and full-globe radii
     under both `.mean_sphere_haversine` and `.wgs84_ellipsoid`.
   - Hilbert curve bijectivity: `unhilbert2(hilbert2(x, y, order), order) == (x, y)`
     and adjacent codes differ by Manhattan distance 1.
4. **RFC 7946 GeoJSON round-trip:**
   - `parse_geojson(encode_geojson_into(fc))` preserves feature count, geometry
     kind, CRS84 coordinates, and typed properties across Point, MultiPoint,
     LineString, and Polygon (with holes).

## 3. Submodule `geometry.spatial` (`spatial/spatial_laws_test.v`)

1. **SO(3) & Unit Quaternion group laws:**
   - Identity: `q * I == I * q == q`, `R * I == I * R == R`.
   - Inverse: `q * q.inverse() ≈ I`, `R * R.inverse() ≈ I`, `R^T R ≈ I`,
     `det(R) ≈ +1` (tolerance `<= 1e-12`).
   - Associativity: `(q1 * q2) * q3 ≈ q1 * (q2 * q3)` (up to antipodal sign
     `q ~ -q`, angular distance `<= 1e-12 rad`).
   - Norm preservation (isometry): `||q.rotate_vec3(v)|| ≈ ||v||` and
     `q.rotate_vec3(v) ≈ q.to_rotation().rotate_vec3(v)` within `1e-12 * ||v||`.
   - Round-trip conversions: `Quaternion -> Rotation -> Quaternion` and
     `AxisAngle -> Quaternion -> AxisAngle` preserve rotation within `1e-12 rad`
     across all Shepperd trace branches and `pi`-rotation singularities.
   - SLERP boundary & geodesic speed: `slerp(q1, q2, 0) ≈ q1`,
     `slerp(q1, q2, 1) ≈ q2`, `angular_distance(q1, slerp(q1, q2, t)) ≈ t * angular_distance(q1, q2)`.
2. **SE(3) `Transform` & `Pose` group laws:**
   - Identity & inverse: `T_AB.compose(T_AB.inverse()) ≈ I_A`,
     `T_AB.inverse().compose(T_AB) ≈ I_B`.
   - Associativity: `(T_AB * T_BC) * T_CD ≈ T_AB * (T_BC * T_CD)`.
   - Action homomorphism: `T_AB.apply_pose(T_BC.apply_pose(p_C)) ≈ T_AB.compose(T_BC).apply_pose(p_C)`
     and `T_AB.inverse().apply_pose(T_AB.apply_pose(p_B)) ≈ p_B`.
   - Rigid distance preservation: `d(T(p1), T(p2)) ≈ d(p1, p2)`.
   - Frame & unit safety: mismatched `child_frame != parent_frame` or mismatched
     length units always fail closed without mutating anything.
