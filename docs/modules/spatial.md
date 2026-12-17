# Module `geometry.spatial`

Import: `import geometry.spatial` *(use `as gspatial` when also importing `collections.spatial`)* · Error code block: `182000..182999` · Contract:
`.drift/contracts/geometry-spatial.toml`

## Responsibility

`geometry.spatial` provides 0-heap rigid 3D geometry and frame-checked pose
representation aligned with ROS2 REP-103 / REP-105 conventions: right-handed
frames, active Hamilton unit quaternions `(w, x, y, z)`, SO(3) rotation
matrices, frame-tagged poses with explicit `kernels.units.Unit` length units,
and SE(3) rigid transforms with strict frame and unit compatibility checks.

## Mathematical Conventions

- **Coordinate frames:** right-handed 3D Cartesian frames identified by
  validated 0-heap `FrameId` values (1..63 ASCII bytes in `[A-Za-z0-9_./:-]`).
- **Hamilton unit quaternions:** `q = w + x*i + y*j + z*k` with `||q|| = 1`,
  active vector rotation `v' = q * (0, v) * q*`, composition `(q1 * q2)(v) = q1(q2(v))`.
  Antipodal quaternions `q` and `-q` represent the same rotation; `canonicalize()`
  maps to the canonical hemisphere (`w > 0`, breaking ties on `x`, `y`, `z`).
  `new_unit_quaternion` enforces `0 < norm_tol < 0.5`.
- **Euler angles (radians):** `roll` rotates about X (`R_x`), `pitch` about Y
  (`R_y`), and `yaw` about Z (`R_z`).
  - `.zyx_intrinsic` (ROS2 REP-103 / fixed-axis XYZ extrinsic):
    `R = R_z(yaw) * R_y(pitch) * R_x(roll)`. `to_euler` returns
    `roll in [-pi, pi]`, `pitch in [-pi/2, pi/2]`, `yaw in [-pi, pi]`; at
    gimbal lock (`|sin(pitch)| >= 1 - 1e-12`), `roll` is fixed to `0.0` and
    `yaw` absorbs the remaining rotation.
  - `.xyz_intrinsic`: `R = R_x(roll) * R_y(pitch) * R_z(yaw)`. `to_euler`
    returns `roll in [-pi, pi]`, `pitch in [-pi/2, pi/2]`, `yaw in [-pi, pi]`;
    at gimbal lock (`|sin(pitch)| >= 1 - 1e-12`), `yaw` is fixed to `0.0` and
    `roll` absorbs the remaining rotation.
- **SO(3) rotation matrices:** 3×3 row-major matrices `R` validated with
  `0 < ortho_tol < 0.5`, `det(R) > 0`, `|det(R) - 1| <= ortho_tol`, and
  `||R^T R - I||_max <= ortho_tol`. Reflections (`det <= 0`) are rejected
  independently with `err_invalid_determinant` (`182010`).
- **SE(3) rigid transform:** `Transform{parent_frame, child_frame, translation, rotation}`
  maps coordinates expressed in `child_frame` into `parent_frame`:
  `p_parent = R * p_child + t`. Composition `T_AB.compose(T_BC) = T_AC`
  requires `T_AB.child_frame().equals(T_BC.parent_frame())` and matching length
  units.

## Public API Summary

### Frames & Tolerances (`spatial/spatial.v`)
- `FrameId` (0-heap inline `[64]u8` value): `new_frame_id(name string) !FrameId`,
  `is_valid()`, `len()`, `equals(other FrameId) bool`, `name() string`,
  `name_into(mut dst []u8) !int`.
- `enum EulerOrder { unset, xyz_intrinsic, zyx_intrinsic }`
- `Tolerance { position_tol f64, angle_tol_rad f64 }` with `validate() !`
  (both strictly positive and finite).

### `Quaternion` & `Rotation` (`spatial/rotation.v`)
- `Quaternion` (0-heap value):
  - `quaternion_identity() Quaternion`
  - `quaternion_normalize(w, x, y, z f64) !Quaternion` (overflow/underflow-safe exponent-scaled normalization, rejects 0/subnormal/non-finite)
  - `new_unit_quaternion(w, x, y, z, norm_tol f64) !Quaternion` (rejects `|norm - 1| > norm_tol`)
  - `quaternion_from_axis_angle(ax, ay, az, angle_rad f64) !Quaternion`
  - `quaternion_from_euler(roll, pitch, yaw f64, order EulerOrder) !Quaternion`
  - `quaternion_from_rotation(r Rotation) !Quaternion` (Shepperd's method)
  - Methods: `is_valid()`, `w()`, `x()`, `y()`, `z()`, `norm()`,
    `conjugate() !Quaternion`, `inverse() !Quaternion`, `canonicalize() !Quaternion`,
    `mul(other Quaternion) !Quaternion`, `rotate_vec3(vx, vy, vz f64) !(f64, f64, f64)`,
    `to_rotation() !Rotation`, `to_axis_angle() !(f64, f64, f64, f64)`,
    `to_euler(order EulerOrder) !(f64, f64, f64)`,
    `angular_distance(other Quaternion) !f64`, `slerp(other Quaternion, t f64) !Quaternion`,
    `approx_equal(other Quaternion, angle_tol_rad f64) !bool`.
- `Rotation` (0-heap value):
  - `rotation_identity() Rotation`
  - `new_rotation(m [9]f64, ortho_tol f64) !Rotation`
  - `rotation_from_quaternion(q Quaternion) !Rotation`
  - Methods: `is_valid()`, `at(row, col int) !f64`, `matrix() [9]f64`,
    `determinant() !f64`, `orthogonality_error() !f64`, `transpose() !Rotation`,
    `inverse() !Rotation`, `mul(other Rotation) !Rotation`,
    `rotate_vec3(vx, vy, vz f64) !(f64, f64, f64)`, `to_quaternion() !Quaternion`,
    `approx_equal(other Rotation, tol f64) !bool`.

### `Pose` & `Transform` (`spatial/pose.v`)
- `Pose` (0-heap value): `new_pose(frame, position, orientation) !Pose`,
  `pose_identity(frame, unit) !Pose`, `is_valid()`, `frame()`, `position()`,
  `orientation()`, `unit()`, `convert_unit(target) !Pose`,
  `approx_equal(other Pose, tol Tolerance) !bool`.
- `Transform` (0-heap value):
  - `new_transform(parent_frame, child_frame, translation, rotation) !Transform`
  - `transform_identity(frame, unit) !Transform`
  - `is_valid()`, `parent_frame()`, `child_frame()`, `translation()`,
    `rotation()`, `unit()`
  - `compose(other Transform) !Transform`
  - `inverse() !Transform`
  - `apply_point(p geometry.Point3, point_frame FrameId) !geometry.Point3`
  - `apply_pose(pose Pose) !Pose`
  - `convert_unit(target) !Transform`
  - `approx_equal(other Transform, tol Tolerance) !bool`.
- Package helpers:
  - `transform(tr Transform, observation Pose) !Pose`
  - `compose_chain(chain []Transform) !Transform`
