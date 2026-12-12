// Module geometry provides explicit-unit 2D/3D Euclidean primitives, Shewchuk
// exact adaptive geometric predicates, validated OGC 2D polygons and convex hulls,
// unbounded negative-coordinate spatial hashing (Grid[T]), and a 2D R-tree with
// Morton-ordered bulk loading and exact branch-and-bound k-NN search (RTree[T]).
module geometry

import base.errors
import kernels.units

// version is the current library release version matching v.mod.
pub const version = '0.1.0'

// Local stable error codes for root module geometry (180000..180999).
pub const err_invalid_unit = 180001
pub const err_unit_mismatch = 180002
pub const err_invalid_coords = 180003
pub const err_uninitialized = 180004
pub const err_invalid_config = 180005
pub const err_degenerate = 180006
pub const err_limit_exceeded = 180007
pub const err_buffer_too_small = 180008
pub const err_overflow = 180009
pub const err_invariant_violation = 180010

const length_dim = units.Dimension{
	length: 1
}

const area_dim = units.Dimension{
	length: 2
}

const volume_dim = units.Dimension{
	length: 3
}

fn validate_length_unit(u units.Unit) ! {
	if !u.is_valid() || u.is_affine() || !u.dimension().equals(length_dim) {
		return errors.new_literal(err_invalid_unit, .invalid_input, 'unit must be a valid non-affine length unit')
	}
}

fn validate_same_length_unit(a units.Unit, b units.Unit) ! {
	validate_length_unit(a)!
	validate_length_unit(b)!
	if a.scale() != b.scale() {
		return errors.new_literal(err_unit_mismatch, .invalid_input, 'coordinate length unit mismatch')
	}
}

const err_stub_unimplemented = errors.Code.internal.int()

// Point2 is a 0-heap validated 2D Euclidean coordinate carrying an explicit linear length Unit.
// Zero value Point2{} is invalid (is_valid() == false) and fails closed.
pub struct Point2 {
	xv    f64
	yv    f64
	u     units.Unit
	valid bool
}

// new_point2 constructs a validated Point2, rejecting non-finite coordinates and invalid/non-length units.
pub fn new_point2(x f64, y f64, unit units.Unit) !Point2 {
	_ = x
	_ = y
	validate_length_unit(unit)!
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// is_valid reports whether p was constructed via new_point2 or a validated geometry operation.
pub fn (p Point2) is_valid() bool {
	return p.valid && p.u.is_valid()
}

// x returns the X coordinate of p in p.unit().
pub fn (p Point2) x() f64 {
	return p.xv
}

// y returns the Y coordinate of p in p.unit().
pub fn (p Point2) y() f64 {
	return p.yv
}

// unit returns the explicit linear length Unit of p.
pub fn (p Point2) unit() units.Unit {
	return p.u
}

// convert explicitly converts p into target linear length Unit, rejecting overflow or invalid target unit.
pub fn (p Point2) convert(target units.Unit) !Point2 {
	_ = p
	validate_length_unit(target)!
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// distance returns the overflow/underflow-safe Euclidean distance between p and other as a units.Quantity.
// Requires exact matching length units on both points.
pub fn (p Point2) distance(other Point2) !units.Quantity {
	_ = p
	_ = other
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// Point3 is a 0-heap validated 3D Euclidean coordinate carrying an explicit linear length Unit.
// Zero value Point3{} is invalid (is_valid() == false) and fails closed.
pub struct Point3 {
	xv    f64
	yv    f64
	zv    f64
	u     units.Unit
	valid bool
}

// new_point3 constructs a validated Point3, rejecting non-finite coordinates and invalid/non-length units.
pub fn new_point3(x f64, y f64, z f64, unit units.Unit) !Point3 {
	_ = x
	_ = y
	_ = z
	validate_length_unit(unit)!
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// is_valid reports whether p was constructed via new_point3 or a validated geometry operation.
pub fn (p Point3) is_valid() bool {
	return p.valid && p.u.is_valid()
}

// x returns the X coordinate of p in p.unit().
pub fn (p Point3) x() f64 {
	return p.xv
}

// y returns the Y coordinate of p in p.unit().
pub fn (p Point3) y() f64 {
	return p.yv
}

// z returns the Z coordinate of p in p.unit().
pub fn (p Point3) z() f64 {
	return p.zv
}

// unit returns the explicit linear length Unit of p.
pub fn (p Point3) unit() units.Unit {
	return p.u
}

// convert explicitly converts p into target linear length Unit, rejecting overflow or invalid target unit.
pub fn (p Point3) convert(target units.Unit) !Point3 {
	_ = p
	validate_length_unit(target)!
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// distance returns the overflow/underflow-safe Euclidean distance between p and other as a units.Quantity.
// Requires exact matching length units on both points.
pub fn (p Point3) distance(other Point3) !units.Quantity {
	_ = p
	_ = other
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// Segment2 is a 0-heap non-degenerate directed 2D line segment with explicit length Unit.
// Zero value Segment2{} is invalid (is_valid() == false) and fails closed.
pub struct Segment2 {
	a     Point2
	b     Point2
	valid bool
}

// new_segment2 constructs a validated non-degenerate Segment2 between start and end.
// Fails with err_unit_mismatch on different units or err_degenerate when start == end.
pub fn new_segment2(start Point2, end Point2) !Segment2 {
	_ = start
	_ = end
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// is_valid reports whether s is a validly constructed Segment2.
pub fn (s Segment2) is_valid() bool {
	return s.valid && s.a.is_valid() && s.b.is_valid()
}

// start returns the starting endpoint of s.
pub fn (s Segment2) start() Point2 {
	return s.a
}

// end returns the ending endpoint of s.
pub fn (s Segment2) end() Point2 {
	return s.b
}

// unit returns the explicit linear length Unit of s.
pub fn (s Segment2) unit() units.Unit {
	return s.a.u
}

// length returns the Euclidean length of s as a units.Quantity.
pub fn (s Segment2) length() !units.Quantity {
	_ = s
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// bounds returns the tight axis-aligned Bounds2 enclosing s.
pub fn (s Segment2) bounds() !Bounds2 {
	_ = s
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}
