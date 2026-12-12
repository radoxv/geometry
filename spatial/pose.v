module spatial

import base.errors
import geometry
import kernels.units

// Pose is a 0-heap rigid 3D pose (position + unit orientation) expressed in an explicit FrameId
// with an explicit linear length Unit carried by position. Zero value Pose{} fails closed.
pub struct Pose {
	frame_id FrameId
	pos      geometry.Point3
	ori      Quaternion
	valid    bool
}

// new_pose constructs a validated Pose in frame with explicit-unit position and unit orientation.
pub fn new_pose(frame FrameId, position geometry.Point3, orientation Quaternion) !Pose {
	if !frame.is_valid() || !position.is_valid() || !orientation.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'pose inputs must be valid and initialized')
	}
	return Pose{
		frame_id: frame
		pos:      position
		ori:      orientation
		valid:    true
	}
}

// pose_identity constructs an origin Pose (0, 0, 0) with identity orientation in frame and length unit.
pub fn pose_identity(frame FrameId, unit units.Unit) !Pose {
	if !frame.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized frame id')
	}
	pos := geometry.new_point3(0.0, 0.0, 0.0, unit) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_unit, .invalid_input, 'pose unit must be a valid linear length unit')
	}
	return Pose{
		frame_id: frame
		pos:      pos
		ori:      quaternion_identity()
		valid:    true
	}
}

// is_valid reports whether p is a validly constructed Pose.
pub fn (p Pose) is_valid() bool {
	return p.valid && p.frame_id.is_valid() && p.pos.is_valid() && p.ori.is_valid()
}

// frame returns the explicit FrameId in which p is expressed.
pub fn (p Pose) frame() FrameId {
	return p.frame_id
}

// position returns the explicit-unit 3D position of p.
pub fn (p Pose) position() geometry.Point3 {
	return p.pos
}

// orientation returns the unit Quaternion orientation of p.
pub fn (p Pose) orientation() Quaternion {
	return p.ori
}

// unit returns the explicit linear length Unit of p's position.
pub fn (p Pose) unit() units.Unit {
	return p.pos.unit()
}

// convert_unit converts p's position to target linear length Unit, preserving frame and orientation.
pub fn (p Pose) convert_unit(target units.Unit) !Pose {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized pose')
	}
	np := p.pos.convert(target) or {
		code := errors.code_of(err)
		errors.destroy_error(err)
		if code == geometry.err_invalid_unit {
			return errors.new_literal(err_invalid_unit, .invalid_input, 'target unit must be a valid linear length unit')
		}
		return errors.new_literal(err_invalid_coords, .invalid_input, 'pose unit conversion overflow')
	}
	return Pose{
		frame_id: p.frame_id
		pos:      np
		ori:      p.ori
		valid:    true
	}
}

// approx_equal reports whether p and other share frame and unit and agree within explicit Tolerance.
pub fn (p Pose) approx_equal(other Pose, tol Tolerance) !bool {
	if !p.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized pose')
	}
	tol.validate()!
	if !p.frame_id.equals(other.frame_id) {
		return errors.new_literal(err_frame_mismatch, .invalid_input, 'pose frame mismatch')
	}
	if p.unit().scale() != other.unit().scale() {
		return errors.new_literal(err_unit_mismatch, .invalid_input, 'pose unit mismatch')
	}
	dist := p.pos.distance(other.pos) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_coords, .invalid_input, 'pose distance overflow')
	}
	ang := p.ori.angular_distance(other.ori)!
	return dist.value() <= tol.position_tol && ang <= tol.angle_tol_rad
}

// Transform is a 0-heap SE(3) rigid transform from child_frame into parent_frame:
// p_parent = R * p_child + t, with explicit linear length Unit on translation.
// Zero value Transform{} fails closed.
pub struct Transform {
	parent FrameId
	child  FrameId
	trans  geometry.Point3
	rot    Quaternion
	valid  bool
}

// new_transform constructs a validated SE(3) Transform from child_frame into parent_frame.
pub fn new_transform(parent_frame FrameId, child_frame FrameId, translation geometry.Point3, rotation Quaternion) !Transform {
	if !parent_frame.is_valid() || !child_frame.is_valid() || !translation.is_valid()
		|| !rotation.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'transform inputs must be valid and initialized')
	}
	return Transform{
		parent: parent_frame
		child:  child_frame
		trans:  translation
		rot:    rotation
		valid:  true
	}
}

// transform_identity constructs the identity SE(3) Transform on frame in length unit.
pub fn transform_identity(frame FrameId, unit units.Unit) !Transform {
	if !frame.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized frame id')
	}
	trans := geometry.new_point3(0.0, 0.0, 0.0, unit) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_unit, .invalid_input, 'transform unit must be a valid linear length unit')
	}
	return Transform{
		parent: frame
		child:  frame
		trans:  trans
		rot:    quaternion_identity()
		valid:  true
	}
}

// is_valid reports whether t is a validly constructed Transform.
pub fn (t Transform) is_valid() bool {
	return t.valid && t.parent.is_valid() && t.child.is_valid() && t.trans.is_valid()
		&& t.rot.is_valid()
}

// parent_frame returns the destination FrameId of t.
pub fn (t Transform) parent_frame() FrameId {
	return t.parent
}

// child_frame returns the source FrameId of t.
pub fn (t Transform) child_frame() FrameId {
	return t.child
}

// translation returns the explicit-unit translation vector of t expressed in parent_frame.
pub fn (t Transform) translation() geometry.Point3 {
	return t.trans
}

// rotation returns the unit Quaternion rotation of t from child_frame into parent_frame.
pub fn (t Transform) rotation() Quaternion {
	return t.rot
}

// unit returns the explicit linear length Unit of t's translation.
pub fn (t Transform) unit() units.Unit {
	return t.trans.unit()
}

// compose computes T_AC = T_AB * T_BC, requiring t.child_frame().equals(other.parent_frame()) and matching units.
pub fn (t Transform) compose(other Transform) !Transform {
	if !t.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform')
	}
	if !t.child.equals(other.parent) {
		return errors.new_literal(err_frame_mismatch, .invalid_input, 'transform frame mismatch in compose')
	}
	if t.unit().scale() != other.unit().scale() {
		return errors.new_literal(err_unit_mismatch, .invalid_input, 'transform unit mismatch in compose')
	}
	rx, ry, rz := t.rot.rotate_vec3(other.trans.x(), other.trans.y(), other.trans.z())!
	nt := geometry.new_point3(t.trans.x() + rx, t.trans.y() + ry, t.trans.z() + rz, t.unit()) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_coords, .invalid_input, 'composed translation is not finite')
	}
	nq := t.rot.mul(other.rot)!
	return Transform{
		parent: t.parent
		child:  other.child
		trans:  nt
		rot:    nq
		valid:  true
	}
}

// inverse computes T_BA = T_AB^-1, swapping parent and child frames.
pub fn (t Transform) inverse() !Transform {
	if !t.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform')
	}
	q_inv := t.rot.inverse()!
	rx, ry, rz := q_inv.rotate_vec3(t.trans.x(), t.trans.y(), t.trans.z())!
	nt := geometry.new_point3(-rx, -ry, -rz, t.unit()) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_coords, .invalid_input, 'inverse translation is not finite')
	}
	return Transform{
		parent: t.child
		child:  t.parent
		trans:  nt
		rot:    q_inv
		valid:  true
	}
}

// apply_point transforms point p expressed in point_frame into t.parent_frame().
// Requires point_frame.equals(t.child_frame()) and matching length units.
pub fn (t Transform) apply_point(p geometry.Point3, point_frame FrameId) !geometry.Point3 {
	if !t.is_valid() || !p.is_valid() || !point_frame.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform or point')
	}
	if !point_frame.equals(t.child) {
		return errors.new_literal(err_frame_mismatch, .invalid_input, 'point frame does not match transform child frame')
	}
	if t.unit().scale() != p.unit().scale() {
		return errors.new_literal(err_unit_mismatch, .invalid_input, 'point unit does not match transform unit')
	}
	rx, ry, rz := t.rot.rotate_vec3(p.x(), p.y(), p.z())!
	return geometry.new_point3(t.trans.x() + rx, t.trans.y() + ry, t.trans.z() + rz, t.unit()) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_coords, .invalid_input, 'transformed point is not finite')
	}
}

// apply_pose transforms pose (expressed in t.child_frame()) into t.parent_frame().
// Requires pose.frame().equals(t.child_frame()) and matching length units.
pub fn (t Transform) apply_pose(pose Pose) !Pose {
	if !t.is_valid() || !pose.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform or pose')
	}
	if !pose.frame_id.equals(t.child) {
		return errors.new_literal(err_frame_mismatch, .invalid_input, 'pose frame does not match transform child frame')
	}
	if t.unit().scale() != pose.unit().scale() {
		return errors.new_literal(err_unit_mismatch, .invalid_input, 'pose unit does not match transform unit')
	}
	np := t.apply_point(pose.pos, pose.frame_id)!
	nq := t.rot.mul(pose.ori)!
	return Pose{
		frame_id: t.parent
		pos:      np
		ori:      nq
		valid:    true
	}
}

// convert_unit converts t's translation into target linear length Unit, preserving frames and rotation.
pub fn (t Transform) convert_unit(target units.Unit) !Transform {
	if !t.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform')
	}
	nt := t.trans.convert(target) or {
		code := errors.code_of(err)
		errors.destroy_error(err)
		if code == geometry.err_invalid_unit {
			return errors.new_literal(err_invalid_unit, .invalid_input, 'target unit must be a valid linear length unit')
		}
		return errors.new_literal(err_invalid_coords, .invalid_input, 'transform unit conversion overflow')
	}
	return Transform{
		parent: t.parent
		child:  t.child
		trans:  nt
		rot:    t.rot
		valid:  true
	}
}

// approx_equal reports whether t and other share parent/child frames and unit and agree within Tolerance.
pub fn (t Transform) approx_equal(other Transform, tol Tolerance) !bool {
	if !t.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform')
	}
	tol.validate()!
	if !t.parent.equals(other.parent) || !t.child.equals(other.child) {
		return errors.new_literal(err_frame_mismatch, .invalid_input, 'transform frame mismatch')
	}
	if t.unit().scale() != other.unit().scale() {
		return errors.new_literal(err_unit_mismatch, .invalid_input, 'transform unit mismatch')
	}
	dist := t.trans.distance(other.trans) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_coords, .invalid_input, 'transform distance overflow')
	}
	ang := t.rot.angular_distance(other.rot)!
	return dist.value() <= tol.position_tol && ang <= tol.angle_tol_rad
}

// transform applies rigid transform tr to observation Pose (delegates to tr.apply_pose(observation)).
pub fn transform(tr Transform, observation Pose) !Pose {
	return tr.apply_pose(observation)
}

// compose_chain composes a non-empty ordered sequence [T_01, T_12, ..., T_{n-1,n}] into T_0n with 0 heap allocations.
// Rejects empty chains (err_out_of_bounds), incompatible frames (err_frame_mismatch), or mismatched units.
pub fn compose_chain(chain []Transform) !Transform {
	if chain.len == 0 {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'transform chain must be non-empty')
	}
	if !chain[0].is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized transform in chain')
	}
	mut acc := chain[0]
	for i := 1; i < chain.len; i++ {
		acc = acc.compose(chain[i])!
	}
	return acc
}
