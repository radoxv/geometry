# Module `geometry.geo`

Import: `import geometry.geo` · Error code block: `181000..181999` · Contract:
`.drift/contracts/geometry-geo.toml`

## Responsibility

`geometry.geo` provides explicit-CRS geographic and projected coordinate
transformations, WGS 84 ellipsoidal and spherical geodesics, antimeridian-aware
bounding boxes, a bounded RFC 7946 GeoJSON subset parser/encoder built directly
on `codec.json`, and a native degree-domain Hilbert/Morton `SpatialIndex[T]`.

## Honest Scope Boundaries

- Pure-V deterministic EPSG/Snyder/Krüger/Bowring implementations for the
  **WGS 84** family: OGC:CRS84, EPSG:4326, EPSG:3857 (Web Mercator),
  EPSG:4978 (ECEF), WGS 84 UTM zones 1..60 North/South (EPSG:32601–32660 /
  32701–32760), and Local Tangent Plane ENU.
- No external `libproj` C library or grid-shift tables (NADCON/NTv2 datum shifts
  between arbitrary historical datums are out of scope).
- **RFC 7946 GeoJSON subset:** supports `FeatureCollection` and single `Feature`
  (normalized into a 1-feature `FeatureCollection` in OGC:CRS84), `Point`,
  `MultiPoint`, `LineString`, `Polygon` (exterior + interior rings), optional
  3D elevation (`has_z`), string feature IDs, and scalar properties (`null`,
  `bool`, `i64`, `f64`, `string`). Unsupported forms (`MultiLineString`,
  `MultiPolygon`, `GeometryCollection`, `"geometry": null`, numeric feature IDs,
  nested object/array property values) fail closed with `err_invalid_geojson`
  (`181006`). Legacy GeoJSON 2008 `crs` members are unsupported and out-of-range
  WGS 84 coordinates fail closed with `err_invalid_coords` (`181003`).

## Public API Summary

### CRS & Geodesics (`geo/crs.v`)
- `enum AxisOrder { unset, lon_lat, lat_lon, east_north, geocentric_xyz }`
- `enum Hemisphere { unset, north, south }`
- `enum CrsKind { unset, crs84, epsg4326, epsg3857, epsg4978_ecef, wgs84_utm, local_enu }`
- `enum GeodesicModel { unset, wgs84_ellipsoid, mean_sphere_haversine }`
- `Crs` (0-heap value):
  - `crs_wgs84_lon_lat()` (OGC:CRS84, `(lon, lat)` degrees, `epsg_code() == 0`)
  - `crs_epsg4326()` (EPSG:4326, `(lat, lon)` degrees, `epsg_code() == 4326`)
  - `crs_epsg3857()` (EPSG:3857, `(E, N)` meters; latitude domain `[-85.05112877980659°, +85.05112877980659°]`)
  - `crs_wgs84_ecef()` (EPSG:4978, `(X, Y, Z)` meters)
  - `crs_utm(zone int, hemisphere Hemisphere) !Crs` (`zone in 1..60`, `hemisphere != .unset`)
  - `crs_local_enu(origin GeoPoint) !Crs` (requires geographic WGS 84 `origin`, `epsg_code() == 0`)
  - `is_valid()`, `kind()`, `axis_order()`, `epsg_code() int`, `equals(other Crs) bool`,
    `transform(point GeoPoint, target Crs) !GeoPoint`.
- `GeoPoint` (0-heap value): `new_geo_point(crs, c0, c1) !GeoPoint`,
  `new_geo_point_3d(crs, c0, c1, c2) !GeoPoint`, `is_valid()`, `crs()`,
  `c0()`, `c1()`, `c2()`, `has_z()`.
- `geodesic_distance(a GeoPoint, b GeoPoint, model GeodesicModel) !units.Quantity`
  (meters; Vincenty iterative ellipsoid failing closed with `err_convergence`
  if non-convergent near antipodal singularities — never silently falling back
  to sphere — or Haversine mean sphere `R = 6_371_008.8 m`; requires geographic
  WGS 84 CRS on both points).
- `initial_bearing_rad(a GeoPoint, b GeoPoint, model GeodesicModel) !f64`
  (clockwise radians from true north in `[0, 2*pi)`; rejects coincident or
  antipodal pairs).

### Antimeridian `GeoBounds` (`geo/bounds.v`)
- `GeoBounds` (0-heap value): `new_geo_bounds(crs, south, north, west, east) !GeoBounds`
  (requires geographic WGS 84 CRS; arguments are always semantic
  `(south, north, west, east)` regardless of `crs.axis_order()`;
  `-90 <= south <= north <= 90`, `west/east in [-180, 180]`; `west > east`
  denotes an antimeridian-crossing box `[west, 180] U [-180, east]`).
- `is_valid()`, `crs()`, `south()`, `north()`, `west()`, `east()`,
  `crosses_antimeridian() bool`, `contains(p GeoPoint) !bool`,
  `intersects(other GeoBounds) !bool`,
  `split_antimeridian() !(GeoBounds, GeoBounds, bool)` (returns `(west_part, east_part, has_second)`).
- `geodesic_radius_bounds(center GeoPoint, radius_m f64, model GeodesicModel) !GeoBounds`
  (0-heap provably conservative antimeridian- and pole-aware bounding-box
  envelope using WGS 84 global meridional curvature lower bound `M(0) = b^2/a`
  so zero false negatives occur at the equator, poles `±90°`, or antimeridian
  `±180°`).
- `geodesic_distance_to_bounds(point GeoPoint, bounds GeoBounds, model GeodesicModel) !units.Quantity`
  (exact minimum geodesic surface distance in meters from `point` to closed
  `GeoBounds`: `0.0` when contained, single `geodesic_distance` fast path for
  degenerate point boxes, and exact 4-edge/meridian-interior minimization for
  general boxes).

### RFC 7946 GeoJSON Subset Adapter (`geo/geojson.v`)
- `GeoJsonLimits` (contains `json_limits cjson.JsonLimits`, `max_features`,
  `max_coords_per_geometry`, `max_rings_per_polygon`, `max_properties`) with
  `validate() !`.
- `enum GeometryKind { unset, point, multi_point, line_string, polygon }`
- `enum PropertyKind { unset, null_val, bool_val, i64_val, f64_val, string_val }`
- Single-owner containers (idempotent `destroy()`) and accessors/builders:
  - `GeoGeometry`: `new_geo_point_geometry`, `new_geo_multi_point_geometry`,
    `new_geo_line_string_geometry`, `new_geo_polygon_geometry`, `is_valid()`,
    `kind()`, `crs()`, `coord_count()`, `coords_view()`, `ring_count()`,
    `ring_view(index)`, `destroy()`.
  - `FeatureProperty`: `new_property_string`, `new_property_i64`,
    `new_property_f64`, `new_property_bool`, `is_valid()`, `key()`, `kind()`,
    `as_bool()`, `as_i64()`, `as_f64()`, `as_string()`, `destroy()`.
  - `Feature`: `new_feature`, `is_valid()`, `crs()`, `has_id()`, `id()`,
    `geometry()`, `has_bbox()`, `bbox()`, `property_count()`,
    `property_at(index)`, `destroy()`.
  - `FeatureCollection`: `new_feature_collection`, `is_valid()`, `crs()`,
    `len()`, `feature_at(index)`, `destroy()`.
- `parse_geojson(input []u8, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection`
- `read_geojson(path string, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection`
  (reads bounded chunks via `os.open` up to `limits.json_limits.max_bytes`
  without `os.stat`, probing one extra byte so oversize files fail with
  `err_limit_exceeded` rather than parsing a truncated prefix).
- `encode_geojson_into(fc &FeatureCollection, mut dst []u8, limits GeoJsonLimits, esc cjson.EscapePolicy) !int`
  (encodes into a bounded scratch `codec.json.OwnedEncoder` and copies into `dst`
  only after validating size and member limits; `dst` untouched on error).

### Geographic `SpatialIndex[T]` (`geo/spatial_index.v`)
- `enum IndexOrder { unset, hilbert, morton }`
- `hilbert2(x u32, y u32, order u8) !u64`, `unhilbert2(code u64, order u8) !(u32, u32)` (`order in 1..16`).
- `SpatialIndexConfig { crs Crs, max_entries int, max_items int, order IndexOrder }` with `validate() !`.
- Native degree-domain R-tree with checked capacity for up to `2 * cfg.max_items`
  physical split halves and grow-on-demand node/slot buffers (no fake length
  units; antimeridian splits never fail mid-insert).
- `new_spatial_index[T](cfg SpatialIndexConfig) !SpatialIndex[T]`,
  `bulk_load_spatial_index[T](cfg SpatialIndexConfig, items []SpatialIndexItem[T]) !SpatialIndex[T]`.
- `insert(bounds GeoBounds, item T) !`, `count_query(query GeoBounds) !int`,
  `query_into(query GeoBounds, mut dst []SpatialIndexHit[T]) !int`,
  `count_radius(center GeoPoint, radius_m f64, model GeodesicModel) !int`,
  `query_radius_into(center GeoPoint, radius_m f64, model GeodesicModel, mut dst []GeoRadiusHit[T]) !int`,
  `verify_invariants() !` — validates exact CRS tag match, extracts semantic
  `(lon, lat)` per `crs.axis_order()`, splits antimeridian-crossing items and
  queries transparently, handles `-180°/+180°` seam equivalence, deduplicates
  hits by logical insertion ID, and leaves `dst` untouched on error (including
  `err_buffer_too_small` and Vincenty antipodal `err_convergence`). Radius
  queries use `geodesic_radius_bounds` prefiltering followed by exact
  `geodesic_distance_to_bounds` verification and return `GeoRadiusHit[T]` in
  ascending geodesic distance order (ties broken by ascending insertion ID).
- `len()`, `crs()`, `clear()`, `destroy()`.
