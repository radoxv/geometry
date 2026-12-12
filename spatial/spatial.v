// Module spatial provides 0-heap SO(3)/SE(3) rigid 3D geometry: validated FrameId,
// Hamilton right-handed unit Quaternion, orthogonal Rotation (det = +1), frame-tagged
// Pose, and frame- and unit-checked Transform composition aligned with ROS2 REP-103/105.
module spatial

import base.errors
import math

// Local stable error codes for module geometry.spatial (182000..182999).
pub const err_invalid_frame = 182001
pub const err_frame_mismatch = 182002
pub const err_unit_mismatch = 182003
pub const err_invalid_unit = 182004
pub const err_invalid_coords = 182005
pub const err_uninitialized = 182006
pub const err_invalid_policy = 182007
pub const err_not_unit = 182008
pub const err_not_orthogonal = 182009
pub const err_invalid_determinant = 182010
pub const err_out_of_bounds = 182011
pub const err_buffer_too_small = 182012

// max_frame_id_len is the maximum ASCII byte length of a 0-heap FrameId.
pub const max_frame_id_len = 63

// EulerOrder selects the intrinsic rotation axis order for Euler angle conversions (radians).
// In all orders: roll rotates about X (R_x), pitch about Y (R_y), yaw about Z (R_z).
// - .zyx_intrinsic (ROS2 REP-103): R = R_z(yaw) * R_y(pitch) * R_x(roll) (fixed-axis XYZ extrinsic).
//   to_euler returns roll in [-pi, pi], pitch in [-pi/2, pi/2], yaw in [-pi, pi]; at gimbal lock
//   (|sin(pitch)| >= 1 - 1e-12), roll is fixed to 0.0 and yaw absorbs the remaining rotation.
// - .xyz_intrinsic: R = R_x(roll) * R_y(pitch) * R_z(yaw).
//   to_euler returns roll in [-pi, pi], pitch in [-pi/2, pi/2], yaw in [-pi, pi]; at gimbal lock
//   (|sin(pitch)| >= 1 - 1e-12), yaw is fixed to 0.0 and roll absorbs the remaining rotation.
// Zero value .unset fails closed.
pub enum EulerOrder {
	unset
	xyz_intrinsic
	zyx_intrinsic
}

// Tolerance specifies explicit positive finite position and angular comparison tolerances.
// Zero value fails validate().
pub struct Tolerance {
pub:
	position_tol  f64
	angle_tol_rad f64
}

// validate verifies strictly positive finite position_tol and angle_tol_rad.
pub fn (t Tolerance) validate() ! {
	if !math.is_finite(t.position_tol) || t.position_tol <= 0.0
		|| !math.is_finite(t.angle_tol_rad) || t.angle_tol_rad <= 0.0 {
		return errors.new_literal(err_invalid_policy, .invalid_input, 'tolerance values must be positive and finite')
	}
}

// FrameId is a 0-heap inline validated coordinate-frame identifier (1..63 ASCII bytes in [A-Za-z0-9_./:-]).
// Zero value FrameId{} is invalid (is_valid() == false) and fails closed.
pub struct FrameId {
	buf   [64]u8
	n     u8
	valid bool
}

// new_frame_id constructs a validated 0-heap FrameId from name (1..63 ASCII bytes in [A-Za-z0-9_./:-]).
pub fn new_frame_id(name string) !FrameId {
	if name == '' || name.len > max_frame_id_len {
		return errors.new_literal(err_invalid_frame, .invalid_input, 'frame id length must be in 1..63')
	}
	mut buf := [64]u8{}
	for i := 0; i < name.len; i++ {
		b := name[i]
		is_alpha := (b >= `A` && b <= `Z`) || (b >= `a` && b <= `z`)
		is_digit := b >= `0` && b <= `9`
		is_sym := b == `_` || b == `.` || b == `/` || b == `:` || b == `-`
		if !is_alpha && !is_digit && !is_sym {
			return errors.new_literal(err_invalid_frame, .invalid_input, 'frame id contains invalid byte')
		}
		buf[i] = b
	}
	return FrameId{
		buf:   buf
		n:     u8(name.len)
		valid: true
	}
}

// is_valid reports whether f was validly constructed via new_frame_id.
pub fn (f FrameId) is_valid() bool {
	return f.valid && f.n > 0 && int(f.n) <= max_frame_id_len
}

// len returns the byte length of f (0 if invalid).
pub fn (f FrameId) len() int {
	if !f.is_valid() {
		return 0
	}
	return int(f.n)
}

// equals reports exact inline byte equality between two valid FrameId values (0 heap allocations).
pub fn (f FrameId) equals(other FrameId) bool {
	if !f.is_valid() || !other.is_valid() || f.n != other.n {
		return false
	}
	for i := 0; i < int(f.n); i++ {
		if f.buf[i] != other.buf[i] {
			return false
		}
	}
	return true
}

// name_into writes f's ASCII identifier bytes into dst[0..n] with 0 heap allocations.
// Fails atomically with err_buffer_too_small if dst.len < f.len().
pub fn (f FrameId) name_into(mut dst []u8) !int {
	if !f.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized frame id')
	}
	n := int(f.n)
	if dst.len < n {
		return errors.new_literal(err_buffer_too_small, .invalid_input, 'destination buffer too small for frame id')
	}
	for i := 0; i < n; i++ {
		dst[i] = f.buf[i]
	}
	return n
}

// name returns a newly allocated, caller-owned UTF-8 string copy of f's identifier (empty if invalid).
pub fn (f FrameId) name() string {
	if !f.is_valid() {
		return ''
	}
	n := int(f.n)
	mut raw := unsafe { malloc_noscan(n + 1) }
	for i := 0; i < n; i++ {
		unsafe {
			raw[i] = f.buf[i]
		}
	}
	unsafe {
		raw[n] = 0
		return tos(raw, n)
	}
}
