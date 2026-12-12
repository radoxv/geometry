module spatial

import base.errors
import math

// Quaternion is a 0-heap Hamilton right-handed unit quaternion (w, x, y, z) representing an
// active 3D rotation v' = q * (0, v) * q*. Zero value Quaternion{} is invalid and fails closed.
pub struct Quaternion {
	wv    f64
	xv    f64
	yv    f64
	zv    f64
	valid bool
}

// quaternion_identity returns the identity unit quaternion (1, 0, 0, 0).
pub fn quaternion_identity() Quaternion {
	return Quaternion{
		wv:    1.0
		valid: true
	}
}

fn norm4_scaled(w f64, x f64, y f64, z f64) f64 {
	return math.hypot(math.hypot(w, x), math.hypot(y, z))
}

fn clamp_unit(v f64) f64 {
	if v > 1.0 {
		return 1.0
	}
	if v < -1.0 {
		return -1.0
	}
	return v
}

fn clean_neg_zero(v f64) f64 {
	return if v == 0.0 { 0.0 } else { v }
}

// quaternion_normalize constructs a unit Quaternion by normalizing (w, x, y, z) with overflow-safe scaled hypot.
// Rejects non-finite components and zero/subnormal norm with err_invalid_coords / err_not_unit.
pub fn quaternion_normalize(w f64, x f64, y f64, z f64) !Quaternion {
	if !math.is_finite(w) || !math.is_finite(x) || !math.is_finite(y) || !math.is_finite(z) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'quaternion components must be finite')
	}
	n := norm4_scaled(w, x, y, z)
	if n == 0.0 || !math.is_finite(n) || n < 1e-300 {
		return errors.new_literal(err_not_unit, .invalid_input, 'quaternion norm cannot be normalized')
	}
	nw := w / n
	nx := x / n
	ny := y / n
	nz := z / n
	if !math.is_finite(nw) || !math.is_finite(nx) || !math.is_finite(ny) || !math.is_finite(nz) {
		return errors.new_literal(err_not_unit, .invalid_input, 'normalized quaternion components must be finite')
	}
	return Quaternion{
		wv:    nw
		xv:    nx
		yv:    ny
		zv:    nz
		valid: true
	}
}

// new_unit_quaternion validates that 0 < norm_tol < 0.5 and ||(w, x, y, z)|| is within norm_tol of 1.0,
// returning the normalized unit Quaternion. Rejects zero/subnormal norms and out-of-range norm_tol.
pub fn new_unit_quaternion(w f64, x f64, y f64, z f64, norm_tol f64) !Quaternion {
	if !math.is_finite(w) || !math.is_finite(x) || !math.is_finite(y) || !math.is_finite(z) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'quaternion components must be finite')
	}
	if !math.is_finite(norm_tol) || norm_tol <= 0.0 || norm_tol >= 0.5 {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'norm_tol must be in (0, 0.5)')
	}
	n := norm4_scaled(w, x, y, z)
	if n == 0.0 || !math.is_finite(n) || math.abs(n - 1.0) > norm_tol {
		return errors.new_literal(err_not_unit, .invalid_input, 'quaternion norm is not within tolerance of 1.0')
	}
	return quaternion_normalize(w, x, y, z)
}

// quaternion_from_axis_angle constructs a unit Quaternion from a non-zero 3D axis and right-handed angle_rad.
pub fn quaternion_from_axis_angle(ax f64, ay f64, az f64, angle_rad f64) !Quaternion {
	if !math.is_finite(ax) || !math.is_finite(ay) || !math.is_finite(az)
		|| !math.is_finite(angle_rad) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'axis and angle must be finite')
	}
	n := math.hypot(math.hypot(ax, ay), az)
	if n == 0.0 || !math.is_finite(n) || n < 1e-300 {
		return errors.new_literal(err_not_unit, .invalid_input, 'rotation axis must be non-zero')
	}
	half := 0.5 * angle_rad
	s := math.sin(half) / n
	c := math.cos(half)
	return quaternion_normalize(c, ax * s, ay * s, az * s)
}

// quaternion_from_euler constructs a unit Quaternion from Euler angles (roll about X, pitch about Y,
// yaw about Z, in radians) under explicit EulerOrder (.zyx_intrinsic: R_z(yaw)*R_y(pitch)*R_x(roll);
// .xyz_intrinsic: R_x(roll)*R_y(pitch)*R_z(yaw)).
pub fn quaternion_from_euler(roll f64, pitch f64, yaw f64, order EulerOrder) !Quaternion {
	if order == .unset {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'euler order must be specified')
	}
	if !math.is_finite(roll) || !math.is_finite(pitch) || !math.is_finite(yaw) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'euler angles must be finite')
	}
	qx := Quaternion{
		wv:    math.cos(0.5 * roll)
		xv:    math.sin(0.5 * roll)
		valid: true
	}
	qy := Quaternion{
		wv:    math.cos(0.5 * pitch)
		yv:    math.sin(0.5 * pitch)
		valid: true
	}
	qz := Quaternion{
		wv:    math.cos(0.5 * yaw)
		zv:    math.sin(0.5 * yaw)
		valid: true
	}
	if order == .zyx_intrinsic {
		q_zy := qz.mul(qy)!
		return q_zy.mul(qx)
	}
	q_xy := qx.mul(qy)!
	return q_xy.mul(qz)
}

// quaternion_from_rotation converts a validated SO(3) Rotation into a unit Quaternion via Shepperd's method.
pub fn quaternion_from_rotation(r Rotation) !Quaternion {
	if !r.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	m00 := r.m[0]
	m01 := r.m[1]
	m02 := r.m[2]
	m10 := r.m[3]
	m11 := r.m[4]
	m12 := r.m[5]
	m20 := r.m[6]
	m21 := r.m[7]
	m22 := r.m[8]
	trace := m00 + m11 + m22
	mut w := 0.0
	mut x := 0.0
	mut y := 0.0
	mut z := 0.0
	if trace > 0.0 {
		s := math.sqrt(trace + 1.0) * 2.0
		w = 0.25 * s
		x = (m21 - m12) / s
		y = (m02 - m20) / s
		z = (m10 - m01) / s
	} else if m00 > m11 && m00 > m22 {
		s := math.sqrt(1.0 + m00 - m11 - m22) * 2.0
		w = (m21 - m12) / s
		x = 0.25 * s
		y = (m01 + m10) / s
		z = (m02 + m20) / s
	} else if m11 > m22 {
		s := math.sqrt(1.0 + m11 - m00 - m22) * 2.0
		w = (m02 - m20) / s
		x = (m01 + m10) / s
		y = 0.25 * s
		z = (m12 + m21) / s
	} else {
		s := math.sqrt(1.0 + m22 - m00 - m11) * 2.0
		w = (m10 - m01) / s
		x = (m02 + m20) / s
		y = (m12 + m21) / s
		z = 0.25 * s
	}
	return quaternion_normalize(w, x, y, z)
}

// is_valid reports whether q is a validly constructed unit Quaternion.
pub fn (q Quaternion) is_valid() bool {
	return q.valid
}

// w returns the scalar part of q.
pub fn (q Quaternion) w() f64 {
	return q.wv
}

// x returns the i-axis vector component of q.
pub fn (q Quaternion) x() f64 {
	return q.xv
}

// y returns the j-axis vector component of q.
pub fn (q Quaternion) y() f64 {
	return q.yv
}

// z returns the k-axis vector component of q.
pub fn (q Quaternion) z() f64 {
	return q.zv
}

// norm returns the overflow-safe Euclidean norm of q (0.0 if invalid).
pub fn (q Quaternion) norm() f64 {
	if !q.valid {
		return 0.0
	}
	return math.hypot(math.hypot(q.wv, q.xv), math.hypot(q.yv, q.zv))
}

// conjugate returns the unit quaternion conjugate (w, -x, -y, -z).
pub fn (q Quaternion) conjugate() !Quaternion {
	if !q.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	return Quaternion{
		wv:    q.wv
		xv:    -q.xv
		yv:    -q.yv
		zv:    -q.zv
		valid: true
	}
}

// inverse returns the inverse unit rotation q^-1 (equal to conjugate for unit quaternions).
pub fn (q Quaternion) inverse() !Quaternion {
	return q.conjugate()
}

// canonicalize maps q to its canonical antipodal hemisphere (w > 0, tie-breaking on x, y, z).
pub fn (q Quaternion) canonicalize() !Quaternion {
	if !q.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	neg := q.wv < 0.0 || (q.wv == 0.0
		&& (q.xv < 0.0 || (q.xv == 0.0 && (q.yv < 0.0 || (q.yv == 0.0 && q.zv < 0.0)))))
	if neg {
		return Quaternion{
			wv:    clean_neg_zero(-q.wv)
			xv:    clean_neg_zero(-q.xv)
			yv:    clean_neg_zero(-q.yv)
			zv:    clean_neg_zero(-q.zv)
			valid: true
		}
	}
	return Quaternion{
		wv:    clean_neg_zero(q.wv)
		xv:    clean_neg_zero(q.xv)
		yv:    clean_neg_zero(q.yv)
		zv:    clean_neg_zero(q.zv)
		valid: true
	}
}

// mul composes active rotations q * other and re-normalizes to unit length.
pub fn (q Quaternion) mul(other Quaternion) !Quaternion {
	if !q.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	w := q.wv * other.wv - q.xv * other.xv - q.yv * other.yv - q.zv * other.zv
	x := q.wv * other.xv + q.xv * other.wv + q.yv * other.zv - q.zv * other.yv
	y := q.wv * other.yv - q.xv * other.zv + q.yv * other.wv + q.zv * other.xv
	z := q.wv * other.zv + q.xv * other.yv - q.yv * other.xv + q.zv * other.wv
	return quaternion_normalize(w, x, y, z)
}

// rotate_vec3 actively rotates 3D vector (vx, vy, vz) by unit quaternion q.
pub fn (q Quaternion) rotate_vec3(vx f64, vy f64, vz f64) !(f64, f64, f64) {
	if !q.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	if !math.is_finite(vx) || !math.is_finite(vy) || !math.is_finite(vz) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'vector components must be finite')
	}
	max_v := math.max(math.abs(vx), math.max(math.abs(vy), math.abs(vz)))
	if max_v == 0.0 {
		return 0.0, 0.0, 0.0
	}
	_, exp := math.frexp(max_v)
	sx := math.ldexp(vx, -exp)
	sy := math.ldexp(vy, -exp)
	sz := math.ldexp(vz, -exp)
	tx := 2.0 * (q.yv * sz - q.zv * sy)
	ty := 2.0 * (q.zv * sx - q.xv * sz)
	tz := 2.0 * (q.xv * sy - q.yv * sx)
	srx := sx + q.wv * tx + (q.yv * tz - q.zv * ty)
	sry := sy + q.wv * ty + (q.zv * tx - q.xv * tz)
	srz := sz + q.wv * tz + (q.xv * ty - q.yv * tx)
	rx := math.ldexp(srx, exp)
	ry := math.ldexp(sry, exp)
	rz := math.ldexp(srz, exp)
	if !math.is_finite(rx) || !math.is_finite(ry) || !math.is_finite(rz) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'rotated vector overflow')
	}
	return rx, ry, rz
}

// to_rotation converts q to its equivalent SO(3) 3x3 Rotation matrix.
pub fn (q Quaternion) to_rotation() !Rotation {
	return rotation_from_quaternion(q)
}

// to_axis_angle extracts unit axis (ax, ay, az) and angle in [0, pi] radians (identity yields (1, 0, 0, 0)).
pub fn (q Quaternion) to_axis_angle() !(f64, f64, f64, f64) {
	qc := q.canonicalize()!
	vnorm := math.hypot(math.hypot(qc.xv, qc.yv), qc.zv)
	if vnorm < 1e-15 {
		return 1.0, 0.0, 0.0, 0.0
	}
	angle := 2.0 * math.atan2(vnorm, qc.wv)
	return qc.xv / vnorm, qc.yv / vnorm, qc.zv / vnorm, angle
}

// to_euler extracts (roll, pitch, yaw) in radians for explicit EulerOrder (see EulerOrder docstring for
// axis binding, output ranges, and gimbal-lock canonicalization).
pub fn (q Quaternion) to_euler(order EulerOrder) !(f64, f64, f64) {
	if !q.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	if order == .unset {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'euler order must be specified')
	}
	r := q.to_rotation()!
	if order == .zyx_intrinsic {
		sinp := clamp_unit(-r.m[6])
		if math.abs(sinp) >= 1.0 - 1e-12 {
			pitch := if sinp >= 0.0 { math.pi * 0.5 } else { -math.pi * 0.5 }
			yaw := math.atan2(-r.m[1], r.m[4])
			return 0.0, pitch, yaw
		}
		pitch := math.asin(sinp)
		roll := math.atan2(r.m[7], r.m[8])
		yaw := math.atan2(r.m[3], r.m[0])
		return roll, pitch, yaw
	}
	sinp := clamp_unit(r.m[2])
	if math.abs(sinp) >= 1.0 - 1e-12 {
		pitch := if sinp >= 0.0 { math.pi * 0.5 } else { -math.pi * 0.5 }
		roll := math.atan2(r.m[7], r.m[4])
		return roll, pitch, 0.0
	}
	pitch := math.asin(sinp)
	roll := math.atan2(-r.m[5], r.m[8])
	yaw := math.atan2(-r.m[1], r.m[0])
	return roll, pitch, yaw
}

// angular_distance returns the exact geodesic rotation angle in [0, pi] radians between q and other (q ~ -q).
pub fn (q Quaternion) angular_distance(other Quaternion) !f64 {
	if !q.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	inv := q.inverse()!
	rel := inv.mul(other)!
	vnorm := math.hypot(math.hypot(rel.xv, rel.yv), rel.zv)
	return 2.0 * math.atan2(vnorm, math.abs(rel.wv))
}

// slerp performs shortest-arc spherical linear interpolation from q to other for t in [0, 1].
pub fn (q Quaternion) slerp(other Quaternion, t f64) !Quaternion {
	if !q.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	if !math.is_finite(t) || t < 0.0 || t > 1.0 {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'slerp parameter t must be in [0, 1]')
	}
	mut dot := q.wv * other.wv + q.xv * other.xv + q.yv * other.yv + q.zv * other.zv
	mut ow := other.wv
	mut ox := other.xv
	mut oy := other.yv
	mut oz := other.zv
	if dot < 0.0 {
		ow = -ow
		ox = -ox
		oy = -oy
		oz = -oz
		dot = -dot
	}
	if dot > 1.0 - 1e-12 {
		s0 := 1.0 - t
		return quaternion_normalize(s0 * q.wv + t * ow, s0 * q.xv + t * ox, s0 * q.yv + t * oy,
			s0 * q.zv + t * oz)
	}
	theta := math.acos(clamp_unit(dot))
	sin_t := math.sin(theta)
	s0 := math.sin((1.0 - t) * theta) / sin_t
	s1 := math.sin(t * theta) / sin_t
	return quaternion_normalize(s0 * q.wv + s1 * ow, s0 * q.xv + s1 * ox, s0 * q.yv + s1 * oy,
		s0 * q.zv + s1 * oz)
}

// approx_equal reports whether angular_distance(q, other) <= angle_tol_rad (handling q ~ -q antipodal equivalence).
pub fn (q Quaternion) approx_equal(other Quaternion, angle_tol_rad f64) !bool {
	if !math.is_finite(angle_tol_rad) || angle_tol_rad <= 0.0 {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'angle tolerance must be positive and finite')
	}
	d := q.angular_distance(other)!
	return d <= angle_tol_rad
}

// Rotation is a 0-heap validated SO(3) 3x3 row-major rotation matrix satisfying R^T R = I and det(R) = +1.
// Zero value Rotation{} is invalid (is_valid() == false) and fails closed.
pub struct Rotation {
	m     [9]f64
	valid bool
}

// rotation_identity returns the 3x3 SO(3) identity matrix.
pub fn rotation_identity() Rotation {
	return Rotation{
		m:     [f64(1.0), 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]!
		valid: true
	}
}

fn matrix_orthogonality_error(m [9]f64) f64 {
	mut max_err := 0.0
	for i := 0; i < 3; i++ {
		for j := 0; j < 3; j++ {
			dot := m[i] * m[j] + m[3 + i] * m[3 + j] + m[6 + i] * m[6 + j]
			target := if i == j { 1.0 } else { 0.0 }
			err := math.abs(dot - target)
			if !math.is_finite(err) {
				return math.inf(1)
			}
			if err > max_err {
				max_err = err
			}
		}
	}
	return max_err
}

fn matrix_determinant(m [9]f64) f64 {
	return m[0] * (m[4] * m[8] - m[5] * m[7]) - m[1] * (m[3] * m[8] - m[5] * m[6]) +
		m[2] * (m[3] * m[7] - m[4] * m[6])
}

fn newton_schulz_step(r [9]f64) [9]f64 {
	mut b := [9]f64{}
	for i := 0; i < 3; i++ {
		for j := 0; j < 3; j++ {
			g := r[i] * r[j] + r[3 + i] * r[3 + j] + r[6 + i] * r[6 + j]
			target := if i == j { 3.0 } else { 0.0 }
			b[i * 3 + j] = target - g
		}
	}
	mut next := [9]f64{}
	for i := 0; i < 3; i++ {
		for j := 0; j < 3; j++ {
			next[i * 3 + j] = 0.5 * (r[i * 3] * b[j] + r[i * 3 + 1] * b[3 + j] +
				r[i * 3 + 2] * b[6 + j])
		}
	}
	return next
}

// new_rotation validates that 0 < ortho_tol < 0.5, row-major 3x3 matrix m is finite,
// proper (det(R) > 0 and |det(R) - 1| <= ortho_tol, rejecting reflections with err_invalid_determinant),
// and orthogonal (||R^T R - I||_max <= ortho_tol), projecting onto exact SO(3) when needed.
pub fn new_rotation(m [9]f64, ortho_tol f64) !Rotation {
	if !math.is_finite(ortho_tol) || ortho_tol <= 0.0 || ortho_tol >= 0.5 {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'ortho_tol must be in (0, 0.5)')
	}
	for v in m {
		if !math.is_finite(v) {
			return errors.new_literal(err_invalid_coords, .invalid_input, 'rotation matrix entries must be finite')
		}
	}
	ortho_err := matrix_orthogonality_error(m)
	if !math.is_finite(ortho_err) || ortho_err > ortho_tol {
		return errors.new_literal(err_not_orthogonal, .invalid_input, 'rotation matrix is not orthogonal')
	}
	det := matrix_determinant(m)
	if !math.is_finite(det) || det <= 0.0 || math.abs(det - 1.0) > ortho_tol {
		return errors.new_literal(err_invalid_determinant, .invalid_input, 'rotation matrix determinant must be +1')
	}
	mut proj := [m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8]]!
	if ortho_err > 1e-14 || math.abs(det - 1.0) > 1e-14 {
		for _ in 0 .. 6 {
			proj = newton_schulz_step(proj)
		}
		for v in proj {
			if !math.is_finite(v) {
				return errors.new_literal(err_not_orthogonal, .invalid_input, 'rotation matrix is not orthogonal')
			}
		}
		proj_err := matrix_orthogonality_error(proj)
		if !math.is_finite(proj_err) || proj_err >= 1e-12 {
			return errors.new_literal(err_not_orthogonal, .invalid_input, 'rotation matrix is not orthogonal')
		}
		proj_det := matrix_determinant(proj)
		if !math.is_finite(proj_det) || proj_det <= 0.0 || math.abs(proj_det - 1.0) >= 1e-12 {
			return errors.new_literal(err_invalid_determinant, .invalid_input, 'rotation matrix determinant must be +1')
		}
	}
	return Rotation{
		m:     proj
		valid: true
	}
}

// rotation_from_quaternion converts a validated unit Quaternion into its SO(3) Rotation matrix.
pub fn rotation_from_quaternion(q Quaternion) !Rotation {
	if !q.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized quaternion')
	}
	x := q.xv
	y := q.yv
	z := q.zv
	w := q.wv
	xx := x * x
	yy := y * y
	zz := z * z
	xy := x * y
	xz := x * z
	yz := y * z
	xw := x * w
	yw := y * w
	zw := z * w
	m := [
		1.0 - 2.0 * (yy + zz),
		2.0 * (xy - zw),
		2.0 * (xz + yw),
		2.0 * (xy + zw),
		1.0 - 2.0 * (xx + zz),
		2.0 * (yz - xw),
		2.0 * (xz - yw),
		2.0 * (yz + xw),
		1.0 - 2.0 * (xx + yy),
	]!
	return Rotation{
		m:     m
		valid: true
	}
}

// is_valid reports whether r is a validly constructed SO(3) Rotation.
pub fn (r Rotation) is_valid() bool {
	return r.valid
}

// at returns element (row, col) for row, col in 0..2, failing with err_out_of_bounds otherwise.
pub fn (r Rotation) at(row int, col int) !f64 {
	if !r.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	if row < 0 || row > 2 || col < 0 || col > 2 {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'rotation matrix index out of bounds')
	}
	return r.m[row * 3 + col]
}

// matrix returns a copy of the row-major [9]f64 matrix storage.
pub fn (r Rotation) matrix() [9]f64 {
	return r.m
}

// determinant returns det(r) (near +1.0 for every valid SO(3) Rotation).
pub fn (r Rotation) determinant() !f64 {
	if !r.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	return matrix_determinant(r.m)
}

// orthogonality_error returns max_{i,j} |(R^T R - I)_{ij}|.
pub fn (r Rotation) orthogonality_error() !f64 {
	if !r.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	return matrix_orthogonality_error(r.m)
}

// transpose returns R^T (equal to inverse for SO(3)).
pub fn (r Rotation) transpose() !Rotation {
	if !r.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	return Rotation{
		m:     [r.m[0], r.m[3], r.m[6], r.m[1], r.m[4], r.m[7], r.m[2], r.m[5], r.m[8]]!
		valid: true
	}
}

// inverse returns R^-1 = R^T.
pub fn (r Rotation) inverse() !Rotation {
	return r.transpose()
}

// mul composes rotations r * other in SO(3).
pub fn (r Rotation) mul(other Rotation) !Rotation {
	if !r.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	mut c := [9]f64{}
	for i := 0; i < 3; i++ {
		for j := 0; j < 3; j++ {
			v := r.m[i * 3] * other.m[j] + r.m[i * 3 + 1] * other.m[3 + j] +
				r.m[i * 3 + 2] * other.m[6 + j]
			if !math.is_finite(v) {
				return errors.new_literal(err_invalid_coords, .invalid_input, 'rotation product overflow')
			}
			c[i * 3 + j] = v
		}
	}
	if matrix_orthogonality_error(c) > 1e-13 {
		c = newton_schulz_step(c)
		for v in c {
			if !math.is_finite(v) {
				return errors.new_literal(err_invalid_coords, .invalid_input, 'rotation product overflow')
			}
		}
	}
	return Rotation{
		m:     c
		valid: true
	}
}

// rotate_vec3 actively rotates 3D vector (vx, vy, vz) by matrix r.
pub fn (r Rotation) rotate_vec3(vx f64, vy f64, vz f64) !(f64, f64, f64) {
	if !r.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	if !math.is_finite(vx) || !math.is_finite(vy) || !math.is_finite(vz) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'vector components must be finite')
	}
	max_v := math.max(math.abs(vx), math.max(math.abs(vy), math.abs(vz)))
	if max_v == 0.0 {
		return 0.0, 0.0, 0.0
	}
	_, exp := math.frexp(max_v)
	sx := math.ldexp(vx, -exp)
	sy := math.ldexp(vy, -exp)
	sz := math.ldexp(vz, -exp)
	srx := r.m[0] * sx + r.m[1] * sy + r.m[2] * sz
	sry := r.m[3] * sx + r.m[4] * sy + r.m[5] * sz
	srz := r.m[6] * sx + r.m[7] * sy + r.m[8] * sz
	rx := math.ldexp(srx, exp)
	ry := math.ldexp(sry, exp)
	rz := math.ldexp(srz, exp)
	if !math.is_finite(rx) || !math.is_finite(ry) || !math.is_finite(rz) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'rotated vector overflow')
	}
	return rx, ry, rz
}

// to_quaternion converts r into a unit Quaternion via Shepperd's method.
pub fn (r Rotation) to_quaternion() !Quaternion {
	return quaternion_from_rotation(r)
}

// approx_equal reports whether max_{i,j} |r_{ij} - other_{ij}| <= tol (tol > 0).
pub fn (r Rotation) approx_equal(other Rotation, tol f64) !bool {
	if !r.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rotation')
	}
	if !math.is_finite(tol) || tol <= 0.0 {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'tolerance must be positive and finite')
	}
	for i := 0; i < 9; i++ {
		if math.abs(r.m[i] - other.m[i]) > tol {
			return false
		}
	}
	return true
}
