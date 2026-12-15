# API Design Standard — radoxv/geometry

`radoxv/geometry` applies V6 Design Standard 0.2 consistently across all three
modules (`geometry`, `geometry.geo`, `geometry.spatial`).

## 1. Naming & Signature Grammar

- **Constructors:** `new_<type>(...) !Type` for fallible validated construction
  (`new_point2`, `new_bounds2`, `new_polygon2`, `new_grid`, `new_rtree`,
  `new_geo_point`, `new_geo_bounds`, `new_spatial_index`, `new_frame_id`,
  `new_unit_quaternion`, `new_rotation`, `new_pose`, `new_transform`).
- **Named presets / identities:** explicit zero-ambiguity constructors such as
  `crs_wgs84_lon_lat()`, `crs_epsg4326()`, `crs_epsg3857()`, `crs_wgs84_ecef()`,
  `quaternion_identity()`, `rotation_identity()`, `pose_identity(frame, unit)`,
  `transform_identity(frame, unit)`.
- **Caller-supplied destination (`*_into`):** canonical parameter order
  `(inputs..., mut dst, policy/limits...)` with canonical parameter name `dst`
  (`query_into(query, mut dst)`, `nearest_into(point, k, mut dst)`,
  `encode_geojson_into(fc, mut dst, limits, esc)`, `name_into(mut dst)`).
- **Config validation:** every `*Config` and `*Limits` struct exposes
  `pub fn (c Cfg) validate() !` checking all explicit positive bounds and
  policies without mutating state.
- **No public `valid` or `initialized` input fields:** zero-value rejection uses
  private validity markers checked by `is_valid() bool` and fallible methods.
- **Policy enums:** every policy, mode, relation, and order enum declares
  `.unset` as its first variant (value 0) and fails closed on `.unset`.

## 2. Explicit Units, CRS, and Frames

1. **Length units (`kernels.units.Unit`):** all coordinates in `geometry` and
   `geometry.spatial` carry a validated linear length `units.Unit`
   (`is_valid() && !is_affine() && dimension().equals(Dimension{length: 1})`).
   Binary operations (`distance`, `intersects`, `orient2d`, `incircle`,
   `Grid`/`RTree` insert/query, `Transform.compose`, `apply_pose`) require
   exact matching units (`a.scale() == b.scale()`); unit conversions are always
   explicit (`convert(target)` / `convert_unit(target)`).
2. **Coordinate Reference Systems (`geo.Crs`):** axis order (`.lon_lat` vs
   `.lat_lon` vs `.east_north` vs `.geocentric_xyz`) is part of the `Crs`
   value. CRS84 (`lon, lat`) and EPSG:4326 (`lat, lon`) are distinct values;
   `crs.transform(point, target)` swaps axes explicitly when converting between
   them.
3. **Physical frames (`spatial.FrameId`):** `Pose` carries an explicit `frame`;
   `Transform` carries explicit `parent_frame` and `child_frame` representing
   the active rigid transform from `child_frame` into `parent_frame`
   (`p_parent = R * p_child + t`). Composition `t_ab.compose(t_bc)` succeeds
   only when `t_ab.child_frame().equals(t_bc.parent_frame())` and units match.

## 3. Disjoint Error Code Registry (`180000..182999`)

Error codes are assigned from the exclusive `geometry` range in the V6 global
error registry. Callers branch on `base.errors.code_of(err)` or
`base.errors.category_of(err)`, never on `err.msg()`.

| Module | Range | Error constants |
| --- | --- | --- |
| `geometry` | `180000..180999` | `180001` `err_invalid_unit`, `180002` `err_unit_mismatch`, `180003` `err_invalid_coords`, `180004` `err_uninitialized`, `180005` `err_invalid_config`, `180006` `err_degenerate`, `180007` `err_limit_exceeded`, `180008` `err_buffer_too_small`, `180009` `err_overflow`, `180010` `err_invariant_violation`, `180011` `err_not_convex` |
| `geometry.geo` | `181000..181999` | `181001` `err_invalid_crs`, `181002` `err_crs_mismatch`, `181003` `err_invalid_coords`, `181004` `err_uninitialized`, `181005` `err_invalid_config`, `181006` `err_invalid_geojson`, `181007` `err_limit_exceeded`, `181008` `err_buffer_too_small`, `181009` `err_io`, `181010` `err_convergence`, `181011` `err_overflow`, `181012` `err_out_of_bounds` |
| `geometry.spatial` | `182000..182999` | `182001` `err_invalid_frame`, `182002` `err_frame_mismatch`, `182003` `err_unit_mismatch`, `182004` `err_invalid_unit`, `182005` `err_invalid_coords`, `182006` `err_uninitialized`, `182007` `err_invalid_policy`, `182008` `err_not_unit`, `182009` `err_not_orthogonal`, `182010` `err_invalid_determinant`, `182011` `err_out_of_bounds`, `182012` `err_buffer_too_small` |

## 4. API Review Checklist

- [ ] Every public verb matches Design Standard 0.2 (`new_*`, `*_into`, `validate`, `is_valid`, `destroy`).
- [ ] Every public `struct`, `enum`, and `fn` has a concise docstring stating units/conventions, failure modes, and allocation/ownership behavior.
- [ ] Zero values and `.unset` enum variants fail closed without partial mutation.
- [ ] `*_into` functions accept `(inputs..., mut dst, ...)` and fail atomically if `dst` is too small.
- [ ] No new interface without at least two concrete implementations or an explicit external boundary.
- [ ] Imports satisfy `make check-imports` with zero cycles and zero forbidden dependencies.
- [ ] Behaviour changes are drafted and verified through DRIFT contracts (owner-approved before release).
