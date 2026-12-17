module geometry

import base.errors
import kernels.units
import math

// Bounds2 is a 0-heap validated 2D axis-aligned bounding box [min_x, max_x] x [min_y, max_y]
// carrying an explicit linear length Unit and invariant min <= max.
// Zero value Bounds2{} is invalid (is_valid() == false) and fails closed.
pub struct Bounds2 {
	min_xv f64
	min_yv f64
	max_xv f64
	max_yv f64
	u      units.Unit
	valid  bool
}

// new_bounds2 constructs a validated Bounds2, rejecting NaN/Inf, min > max, and invalid/non-length units.
pub fn new_bounds2(min_x f64, min_y f64, max_x f64, max_y f64, unit units.Unit) !Bounds2 {
	validate_length_unit(unit)!
	if !math.is_finite(min_x) || !math.is_finite(min_y) || !math.is_finite(max_x)
		|| !math.is_finite(max_y) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'bounds2 coordinates must be finite')
	}
	if min_x > max_x || min_y > max_y {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'bounds2 min must be <= max')
	}
	return Bounds2{
		min_xv: min_x
		min_yv: min_y
		max_xv: max_x
		max_yv: max_y
		u:      unit
		valid:  true
	}
}

// bounds2_from_points constructs the minimal Bounds2 enclosing a and b (same length unit required).
pub fn bounds2_from_points(a Point2, b Point2) !Bounds2 {
	if !a.is_valid() || !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	validate_same_length_unit(a.u, b.u)!
	return Bounds2{
		min_xv: math.min(a.xv, b.xv)
		min_yv: math.min(a.yv, b.yv)
		max_xv: math.max(a.xv, b.xv)
		max_yv: math.max(a.yv, b.yv)
		u:      a.u
		valid:  true
	}
}

// is_valid reports whether b is a validly constructed Bounds2.
pub fn (b Bounds2) is_valid() bool {
	return b.valid && b.u.is_valid()
}

// min_x returns the lower X bound in b.unit().
pub fn (b Bounds2) min_x() f64 {
	return b.min_xv
}

// min_y returns the lower Y bound in b.unit().
pub fn (b Bounds2) min_y() f64 {
	return b.min_yv
}

// max_x returns the upper X bound in b.unit().
pub fn (b Bounds2) max_x() f64 {
	return b.max_xv
}

// max_y returns the upper Y bound in b.unit().
pub fn (b Bounds2) max_y() f64 {
	return b.max_yv
}

// unit returns the explicit linear length Unit of b.
pub fn (b Bounds2) unit() units.Unit {
	return b.u
}

// width returns max_x - min_x as a finite length Quantity (fails on overflow or invalid b).
pub fn (b Bounds2) width() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	w := b.max_xv - b.min_xv
	if !math.is_finite(w) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 width overflow')
	}
	return units.new_quantity(w, b.u)
}

// height returns max_y - min_y as a finite length Quantity (fails on overflow or invalid b).
pub fn (b Bounds2) height() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	h := b.max_yv - b.min_yv
	if !math.is_finite(h) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 height overflow')
	}
	return units.new_quantity(h, b.u)
}

// area returns width * height as a units.Quantity with Dimension{length: 2}.
pub fn (b Bounds2) area() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	w := b.max_xv - b.min_xv
	h := b.max_yv - b.min_yv
	if !math.is_finite(w) || !math.is_finite(h) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 area overflow')
	}
	a := if w == 0.0 || h == 0.0 {
		0.0
	} else {
		mw, ew := math.frexp(w)
		mh, eh := math.frexp(h)
		math.ldexp(mw * mh, ew + eh)
	}
	if !math.is_finite(a) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 area overflow')
	}
	if w > 0.0 && h > 0.0 && a == 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 area underflow')
	}
	ms, es := math.frexp(b.u.scale())
	area_scale := math.ldexp(ms * ms, es + es)
	if !math.is_finite(area_scale) || area_scale <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 area unit scale overflow')
	}
	area_u := units.new_unit(area_dim, area_scale, 0.0)!
	return units.new_quantity(a, area_u)
}

// intersects reports closed inclusive overlap between b and other (requires matching length units).
pub fn (b Bounds2) intersects(other Bounds2) !bool {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(b.u, other.u)!
	return b.min_xv <= other.max_xv && b.max_xv >= other.min_xv && b.min_yv <= other.max_yv
		&& b.max_yv >= other.min_yv
}

// contains_point reports whether p lies within the closed box b (requires matching length units).
pub fn (b Bounds2) contains_point(p Point2) !bool {
	if !b.is_valid() || !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2 or point2')
	}
	validate_same_length_unit(b.u, p.u)!
	return p.xv >= b.min_xv && p.xv <= b.max_xv && p.yv >= b.min_yv && p.yv <= b.max_yv
}

// contains_bounds reports whether other lies entirely within the closed box b.
pub fn (b Bounds2) contains_bounds(other Bounds2) !bool {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(b.u, other.u)!
	return other.min_xv >= b.min_xv && other.max_xv <= b.max_xv && other.min_yv >= b.min_yv
		&& other.max_yv <= b.max_yv
}

// union returns the minimal Bounds2 enclosing both b and other (requires matching length units).
pub fn (b Bounds2) union(other Bounds2) !Bounds2 {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(b.u, other.u)!
	return Bounds2{
		min_xv: math.min(b.min_xv, other.min_xv)
		min_yv: math.min(b.min_yv, other.min_yv)
		max_xv: math.max(b.max_xv, other.max_xv)
		max_yv: math.max(b.max_yv, other.max_yv)
		u:      b.u
		valid:  true
	}
}

// intersection returns (overlap, true) when b and other intersect, or (Bounds2{}, false) when disjoint.
pub fn (b Bounds2) intersection(other Bounds2) !(Bounds2, bool) {
	if !b.intersects(other)! {
		return Bounds2{}, false
	}
	return Bounds2{
		min_xv: math.max(b.min_xv, other.min_xv)
		min_yv: math.max(b.min_yv, other.min_yv)
		max_xv: math.min(b.max_xv, other.max_xv)
		max_yv: math.min(b.max_yv, other.max_yv)
		u:      b.u
		valid:  true
	}, true
}

// expand returns b expanded outward by finite non-negative margin in b.unit().
pub fn (b Bounds2) expand(margin f64) !Bounds2 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	if !math.is_finite(margin) || margin < 0.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'bounds2 expand margin must be finite and >= 0')
	}
	nx0 := b.min_xv - margin
	ny0 := b.min_yv - margin
	nx1 := b.max_xv + margin
	ny1 := b.max_yv + margin
	if !math.is_finite(nx0) || !math.is_finite(ny0) || !math.is_finite(nx1)
		|| !math.is_finite(ny1) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 expand overflow')
	}
	return Bounds2{
		min_xv: nx0
		min_yv: ny0
		max_xv: nx1
		max_yv: ny1
		u:      b.u
		valid:  true
	}
}

// distance_to_point returns the Euclidean distance from closed box b to p (0.0 when inside).
pub fn (b Bounds2) distance_to_point(p Point2) !units.Quantity {
	if !b.is_valid() || !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2 or point2')
	}
	validate_same_length_unit(b.u, p.u)!
	mut dx := if p.xv < b.min_xv {
		b.min_xv - p.xv
	} else if p.xv > b.max_xv {
		p.xv - b.max_xv
	} else {
		0.0
	}
	mut dy := if p.yv < b.min_yv {
		b.min_yv - p.yv
	} else if p.yv > b.max_yv {
		p.yv - b.max_yv
	} else {
		0.0
	}
	if !math.is_finite(dx) || !math.is_finite(dy) {
		dx = if p.xv < b.min_xv {
			0.5 * b.min_xv - 0.5 * p.xv
		} else if p.xv > b.max_xv {
			0.5 * p.xv - 0.5 * b.max_xv
		} else {
			0.0
		}
		dy = if p.yv < b.min_yv {
			0.5 * b.min_yv - 0.5 * p.yv
		} else if p.yv > b.max_yv {
			0.5 * p.yv - 0.5 * b.max_yv
		} else {
			0.0
		}
		d := math.hypot(dx, dy) * 2.0
		if !math.is_finite(d) {
			return errors.new_literal(err_overflow, .invalid_input, 'bounds2 distance_to_point overflow')
		}
		return units.new_quantity(d, b.u)
	}
	d := math.hypot(dx, dy)
	if !math.is_finite(d) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds2 distance_to_point overflow')
	}
	return units.new_quantity(d, b.u)
}

// convert explicitly converts b into target linear length Unit, preserving min <= max.
pub fn (b Bounds2) convert(target units.Unit) !Bounds2 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_length_unit(target)!
	if b.u.scale() == target.scale() {
		return Bounds2{
			min_xv: b.min_xv
			min_yv: b.min_yv
			max_xv: b.max_xv
			max_yv: b.max_yv
			u:      target
			valid:  true
		}
	}
	nx0 := scale_ratio_f64(b.min_xv, b.u.scale(), target.scale())!
	ny0 := scale_ratio_f64(b.min_yv, b.u.scale(), target.scale())!
	nx1 := scale_ratio_f64(b.max_xv, b.u.scale(), target.scale())!
	ny1 := scale_ratio_f64(b.max_yv, b.u.scale(), target.scale())!
	return new_bounds2(math.min(nx0, nx1), math.min(ny0, ny1), math.max(nx0, nx1), math.max(ny0,
		ny1), target)
}

// Bounds3 is a 0-heap validated 3D axis-aligned bounding box carrying an explicit linear length Unit.
// Zero value Bounds3{} is invalid (is_valid() == false) and fails closed.
pub struct Bounds3 {
	min_xv f64
	min_yv f64
	min_zv f64
	max_xv f64
	max_yv f64
	max_zv f64
	u      units.Unit
	valid  bool
}

// new_bounds3 constructs a validated Bounds3, rejecting NaN/Inf, min > max, and invalid/non-length units.
pub fn new_bounds3(min_x f64, min_y f64, min_z f64, max_x f64, max_y f64, max_z f64, unit units.Unit) !Bounds3 {
	validate_length_unit(unit)!
	if !math.is_finite(min_x) || !math.is_finite(min_y) || !math.is_finite(min_z)
		|| !math.is_finite(max_x) || !math.is_finite(max_y) || !math.is_finite(max_z) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'bounds3 coordinates must be finite')
	}
	if min_x > max_x || min_y > max_y || min_z > max_z {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'bounds3 min must be <= max')
	}
	return Bounds3{
		min_xv: min_x
		min_yv: min_y
		min_zv: min_z
		max_xv: max_x
		max_yv: max_y
		max_zv: max_z
		u:      unit
		valid:  true
	}
}

// bounds3_from_points constructs the minimal Bounds3 enclosing a and b (same length unit required).
pub fn bounds3_from_points(a Point3, b Point3) !Bounds3 {
	if !a.is_valid() || !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point3')
	}
	validate_same_length_unit(a.u, b.u)!
	return Bounds3{
		min_xv: math.min(a.xv, b.xv)
		min_yv: math.min(a.yv, b.yv)
		min_zv: math.min(a.zv, b.zv)
		max_xv: math.max(a.xv, b.xv)
		max_yv: math.max(a.yv, b.yv)
		max_zv: math.max(a.zv, b.zv)
		u:      a.u
		valid:  true
	}
}

// is_valid reports whether b is a validly constructed Bounds3.
pub fn (b Bounds3) is_valid() bool {
	return b.valid && b.u.is_valid()
}

// min_x returns the lower X bound in b.unit().
pub fn (b Bounds3) min_x() f64 {
	return b.min_xv
}

// min_y returns the lower Y bound in b.unit().
pub fn (b Bounds3) min_y() f64 {
	return b.min_yv
}

// min_z returns the lower Z bound in b.unit().
pub fn (b Bounds3) min_z() f64 {
	return b.min_zv
}

// max_x returns the upper X bound in b.unit().
pub fn (b Bounds3) max_x() f64 {
	return b.max_xv
}

// max_y returns the upper Y bound in b.unit().
pub fn (b Bounds3) max_y() f64 {
	return b.max_yv
}

// max_z returns the upper Z bound in b.unit().
pub fn (b Bounds3) max_z() f64 {
	return b.max_zv
}

// unit returns the explicit linear length Unit of b.
pub fn (b Bounds3) unit() units.Unit {
	return b.u
}

// volume returns dx * dy * dz as a units.Quantity with Dimension{length: 3}.
pub fn (b Bounds3) volume() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3')
	}
	dx := b.max_xv - b.min_xv
	dy := b.max_yv - b.min_yv
	dz := b.max_zv - b.min_zv
	if !math.is_finite(dx) || !math.is_finite(dy) || !math.is_finite(dz) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds3 volume overflow')
	}
	v := if dx == 0.0 || dy == 0.0 || dz == 0.0 {
		0.0
	} else {
		mx, ex := math.frexp(dx)
		my, ey := math.frexp(dy)
		mz, ez := math.frexp(dz)
		math.ldexp(mx * my * mz, ex + ey + ez)
	}
	if !math.is_finite(v) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds3 volume overflow')
	}
	if dx > 0.0 && dy > 0.0 && dz > 0.0 && v == 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds3 volume underflow')
	}
	ms, es := math.frexp(b.u.scale())
	vol_scale := math.ldexp(ms * ms * ms, es * 3)
	if !math.is_finite(vol_scale) || vol_scale <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds3 volume unit scale overflow')
	}
	vol_u := units.new_unit(volume_dim, vol_scale, 0.0)!
	return units.new_quantity(v, vol_u)
}

// intersects reports closed inclusive overlap between b and other (requires matching length units).
pub fn (b Bounds3) intersects(other Bounds3) !bool {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3')
	}
	validate_same_length_unit(b.u, other.u)!
	return b.min_xv <= other.max_xv && b.max_xv >= other.min_xv && b.min_yv <= other.max_yv
		&& b.max_yv >= other.min_yv && b.min_zv <= other.max_zv && b.max_zv >= other.min_zv
}

// contains_point reports whether p lies within the closed 3D box b.
pub fn (b Bounds3) contains_point(p Point3) !bool {
	if !b.is_valid() || !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3 or point3')
	}
	validate_same_length_unit(b.u, p.u)!
	return p.xv >= b.min_xv && p.xv <= b.max_xv && p.yv >= b.min_yv && p.yv <= b.max_yv
		&& p.zv >= b.min_zv && p.zv <= b.max_zv
}

// contains_bounds reports whether other lies entirely within the closed 3D box b.
pub fn (b Bounds3) contains_bounds(other Bounds3) !bool {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3')
	}
	validate_same_length_unit(b.u, other.u)!
	return other.min_xv >= b.min_xv && other.max_xv <= b.max_xv && other.min_yv >= b.min_yv
		&& other.max_yv <= b.max_yv && other.min_zv >= b.min_zv && other.max_zv <= b.max_zv
}

// union returns the minimal Bounds3 enclosing both b and other.
pub fn (b Bounds3) union(other Bounds3) !Bounds3 {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3')
	}
	validate_same_length_unit(b.u, other.u)!
	return Bounds3{
		min_xv: math.min(b.min_xv, other.min_xv)
		min_yv: math.min(b.min_yv, other.min_yv)
		min_zv: math.min(b.min_zv, other.min_zv)
		max_xv: math.max(b.max_xv, other.max_xv)
		max_yv: math.max(b.max_yv, other.max_yv)
		max_zv: math.max(b.max_zv, other.max_zv)
		u:      b.u
		valid:  true
	}
}

// intersection returns (overlap, true) when b and other intersect, or (Bounds3{}, false) when disjoint.
pub fn (b Bounds3) intersection(other Bounds3) !(Bounds3, bool) {
	if !b.intersects(other)! {
		return Bounds3{}, false
	}
	return Bounds3{
		min_xv: math.max(b.min_xv, other.min_xv)
		min_yv: math.max(b.min_yv, other.min_yv)
		min_zv: math.max(b.min_zv, other.min_zv)
		max_xv: math.min(b.max_xv, other.max_xv)
		max_yv: math.min(b.max_yv, other.max_yv)
		max_zv: math.min(b.max_zv, other.max_zv)
		u:      b.u
		valid:  true
	}, true
}

// expand returns b expanded outward by finite non-negative margin in b.unit().
pub fn (b Bounds3) expand(margin f64) !Bounds3 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3')
	}
	if !math.is_finite(margin) || margin < 0.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'bounds3 expand margin must be finite and >= 0')
	}
	nx0 := b.min_xv - margin
	ny0 := b.min_yv - margin
	nz0 := b.min_zv - margin
	nx1 := b.max_xv + margin
	ny1 := b.max_yv + margin
	nz1 := b.max_zv + margin
	if !math.is_finite(nx0) || !math.is_finite(ny0) || !math.is_finite(nz0)
		|| !math.is_finite(nx1) || !math.is_finite(ny1) || !math.is_finite(nz1) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds3 expand overflow')
	}
	return Bounds3{
		min_xv: nx0
		min_yv: ny0
		min_zv: nz0
		max_xv: nx1
		max_yv: ny1
		max_zv: nz1
		u:      b.u
		valid:  true
	}
}

// distance_to_point returns the Euclidean distance from closed 3D box b to p (0.0 when inside).
pub fn (b Bounds3) distance_to_point(p Point3) !units.Quantity {
	if !b.is_valid() || !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3 or point3')
	}
	validate_same_length_unit(b.u, p.u)!
	mut dx := if p.xv < b.min_xv {
		b.min_xv - p.xv
	} else if p.xv > b.max_xv {
		p.xv - b.max_xv
	} else {
		0.0
	}
	mut dy := if p.yv < b.min_yv {
		b.min_yv - p.yv
	} else if p.yv > b.max_yv {
		p.yv - b.max_yv
	} else {
		0.0
	}
	mut dz := if p.zv < b.min_zv {
		b.min_zv - p.zv
	} else if p.zv > b.max_zv {
		p.zv - b.max_zv
	} else {
		0.0
	}
	mut scale_back := 1.0
	if !math.is_finite(dx) || !math.is_finite(dy) || !math.is_finite(dz) {
		dx = if p.xv < b.min_xv {
			0.5 * b.min_xv - 0.5 * p.xv
		} else if p.xv > b.max_xv {
			0.5 * p.xv - 0.5 * b.max_xv
		} else {
			0.0
		}
		dy = if p.yv < b.min_yv {
			0.5 * b.min_yv - 0.5 * p.yv
		} else if p.yv > b.max_yv {
			0.5 * p.yv - 0.5 * b.max_yv
		} else {
			0.0
		}
		dz = if p.zv < b.min_zv {
			0.5 * b.min_zv - 0.5 * p.zv
		} else if p.zv > b.max_zv {
			0.5 * p.zv - 0.5 * b.max_zv
		} else {
			0.0
		}
		scale_back = 2.0
	}
	m := math.max(dx, math.max(dy, dz))
	if m == 0.0 {
		return units.new_quantity(0.0, b.u)
	}
	sx := dx / m
	sy := dy / m
	sz := dz / m
	d := (m * math.sqrt(sx * sx + sy * sy + sz * sz)) * scale_back
	if !math.is_finite(d) {
		return errors.new_literal(err_overflow, .invalid_input, 'bounds3 distance_to_point overflow')
	}
	return units.new_quantity(d, b.u)
}

// convert explicitly converts b into target linear length Unit, preserving min <= max.
pub fn (b Bounds3) convert(target units.Unit) !Bounds3 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds3')
	}
	validate_length_unit(target)!
	if b.u.scale() == target.scale() {
		return Bounds3{
			min_xv: b.min_xv
			min_yv: b.min_yv
			min_zv: b.min_zv
			max_xv: b.max_xv
			max_yv: b.max_yv
			max_zv: b.max_zv
			u:      target
			valid:  true
		}
	}
	nx0 := scale_ratio_f64(b.min_xv, b.u.scale(), target.scale())!
	ny0 := scale_ratio_f64(b.min_yv, b.u.scale(), target.scale())!
	nz0 := scale_ratio_f64(b.min_zv, b.u.scale(), target.scale())!
	nx1 := scale_ratio_f64(b.max_xv, b.u.scale(), target.scale())!
	ny1 := scale_ratio_f64(b.max_yv, b.u.scale(), target.scale())!
	nz1 := scale_ratio_f64(b.max_zv, b.u.scale(), target.scale())!
	return new_bounds3(math.min(nx0, nx1), math.min(ny0, ny1), math.min(nz0, nz1), math.max(nx0,
		nx1), math.max(ny0, ny1), math.max(nz0, nz1), target)
}
