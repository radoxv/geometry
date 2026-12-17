// Module geometry provides explicit-unit 2D/3D Euclidean primitives, Shewchuk
// exact adaptive geometric predicates, exact Shamos-Hoey and Bentley-Ottmann
// sweep-line segment intersection, validated OGC 2D polygons and convex hulls,
// O(H) rotating calipers, unbounded negative-coordinate spatial hashing (Grid[T]),
// and a 2D R-tree with Morton/STR bulk loading and exact branch-and-bound k-NN (RTree[T]).
module geometry

import base.errors
import kernels.units
import math

// version is the current library release version matching v.mod.
pub const version = '0.3.1'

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
pub const err_not_convex = 180011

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

fn scale_ratio_f64(val f64, num f64, den f64) !f64 {
	if val == 0.0 {
		return 0.0
	}
	if num == den {
		return val
	}
	mv, ev := math.frexp(val)
	mn, en := math.frexp(num)
	md, ed := math.frexp(den)
	res := math.ldexp((mv * mn) / md, ev + en - ed)
	if !math.is_finite(res) {
		return errors.new_literal(err_overflow, .invalid_input, 'unit conversion overflow')
	}
	return res
}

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
	validate_length_unit(unit)!
	if !math.is_finite(x) || !math.is_finite(y) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'point2 coordinates must be finite')
	}
	return Point2{
		xv:    x
		yv:    y
		u:     unit
		valid: true
	}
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
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	validate_length_unit(target)!
	if p.u.scale() == target.scale() {
		return Point2{
			xv:    p.xv
			yv:    p.yv
			u:     target
			valid: true
		}
	}
	nx := scale_ratio_f64(p.xv, p.u.scale(), target.scale())!
	ny := scale_ratio_f64(p.yv, p.u.scale(), target.scale())!
	return Point2{
		xv:    nx
		yv:    ny
		u:     target
		valid: true
	}
}

// distance returns the overflow/underflow-safe Euclidean distance between p and other as a units.Quantity.
// Requires exact matching length units on both points.
pub fn (p Point2) distance(other Point2) !units.Quantity {
	if !p.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	validate_same_length_unit(p.u, other.u)!
	mut dx := math.abs(p.xv - other.xv)
	mut dy := math.abs(p.yv - other.yv)
	if !math.is_finite(dx) || !math.is_finite(dy) {
		dx = math.abs(0.5 * p.xv - 0.5 * other.xv)
		dy = math.abs(0.5 * p.yv - 0.5 * other.yv)
		d := math.hypot(dx, dy) * 2.0
		if !math.is_finite(d) {
			return errors.new_literal(err_overflow, .invalid_input, 'point2 distance overflow')
		}
		return units.new_quantity(d, p.u)
	}
	d := math.hypot(dx, dy)
	if !math.is_finite(d) {
		return errors.new_literal(err_overflow, .invalid_input, 'point2 distance overflow')
	}
	return units.new_quantity(d, p.u)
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
	validate_length_unit(unit)!
	if !math.is_finite(x) || !math.is_finite(y) || !math.is_finite(z) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'point3 coordinates must be finite')
	}
	return Point3{
		xv:    x
		yv:    y
		zv:    z
		u:     unit
		valid: true
	}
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
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point3')
	}
	validate_length_unit(target)!
	if p.u.scale() == target.scale() {
		return Point3{
			xv:    p.xv
			yv:    p.yv
			zv:    p.zv
			u:     target
			valid: true
		}
	}
	nx := scale_ratio_f64(p.xv, p.u.scale(), target.scale())!
	ny := scale_ratio_f64(p.yv, p.u.scale(), target.scale())!
	nz := scale_ratio_f64(p.zv, p.u.scale(), target.scale())!
	return Point3{
		xv:    nx
		yv:    ny
		zv:    nz
		u:     target
		valid: true
	}
}

// distance returns the overflow/underflow-safe Euclidean distance between p and other as a units.Quantity.
// Requires exact matching length units on both points.
pub fn (p Point3) distance(other Point3) !units.Quantity {
	if !p.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point3')
	}
	validate_same_length_unit(p.u, other.u)!
	mut dx := math.abs(p.xv - other.xv)
	mut dy := math.abs(p.yv - other.yv)
	mut dz := math.abs(p.zv - other.zv)
	mut scale_back := 1.0
	if !math.is_finite(dx) || !math.is_finite(dy) || !math.is_finite(dz) {
		dx = math.abs(0.5 * p.xv - 0.5 * other.xv)
		dy = math.abs(0.5 * p.yv - 0.5 * other.yv)
		dz = math.abs(0.5 * p.zv - 0.5 * other.zv)
		scale_back = 2.0
	}
	m := math.max(dx, math.max(dy, dz))
	if m == 0.0 {
		return units.new_quantity(0.0, p.u)
	}
	sx := dx / m
	sy := dy / m
	sz := dz / m
	d := (m * math.sqrt(sx * sx + sy * sy + sz * sz)) * scale_back
	if !math.is_finite(d) {
		return errors.new_literal(err_overflow, .invalid_input, 'point3 distance overflow')
	}
	return units.new_quantity(d, p.u)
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
	if !start.is_valid() || !end.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized segment2 endpoint')
	}
	validate_same_length_unit(start.u, end.u)!
	if start.xv == end.xv && start.yv == end.yv {
		return errors.new_literal(err_degenerate, .invalid_input, 'segment2 endpoints must be distinct')
	}
	return Segment2{
		a:     start
		b:     end
		valid: true
	}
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
	if !s.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized segment2')
	}
	return s.a.distance(s.b)
}

// bounds returns the tight axis-aligned Bounds2 enclosing s.
pub fn (s Segment2) bounds() !Bounds2 {
	if !s.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized segment2')
	}
	return bounds2_from_points(s.a, s.b)
}
