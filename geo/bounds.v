module geo

import base.errors
import math

// GeoBounds is a 0-heap antimeridian-aware geographic bounding box for WGS 84 geographic CRS
// (OGC:CRS84 or EPSG:4326). When west > east, the box wraps across +-180 degrees as
// [west, 180] U [-180, east] per RFC 7946 Section 5.2.
// Zero value GeoBounds{} is invalid (is_valid() == false) and fails closed.
pub struct GeoBounds {
	crs_val Crs
	south_v f64
	north_v f64
	west_v  f64
	east_v  f64
	valid   bool
}

// new_geo_bounds constructs a validated GeoBounds for a geographic WGS 84 Crs.
// Parameters are always semantic (south, north, west, east) in degrees regardless of crs.axis_order().
// Requires -90 <= south <= north <= 90 and west, east in [-180, 180]; west > east denotes antimeridian wrap
// [west, 180] U [-180, east] (with west = -180, east = +180 representing full longitude, west == east a
// zero-width meridian slice, and west = 180, east = -180 the +-180 seam).
pub fn new_geo_bounds(crs Crs, south f64, north f64, west f64, east f64) !GeoBounds {
	if !crs.is_valid() || (crs.kind() != .crs84 && crs.kind() != .epsg4326) {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'geo bounds requires geographic WGS 84 crs')
	}
	if math.is_nan(south) || math.is_inf(south, 0) || math.is_nan(north) || math.is_inf(north, 0)
		|| math.is_nan(west) || math.is_inf(west, 0) || math.is_nan(east) || math.is_inf(east, 0) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'geo bounds must be finite')
	}
	if south < -90.0 || north > 90.0 || south > north {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'geo bounds latitude must satisfy -90 <= south <= north <= 90')
	}
	if west < -180.0 || west > 180.0 || east < -180.0 || east > 180.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'geo bounds longitude must be in [-180, 180]')
	}
	return GeoBounds{
		crs_val: crs
		south_v: south
		north_v: north
		west_v:  west
		east_v:  east
		valid:   true
	}
}

// is_valid reports whether b is a validly constructed GeoBounds.
pub fn (b GeoBounds) is_valid() bool {
	return b.valid && b.crs_val.is_valid()
}

// crs returns the explicit geographic Crs of b.
pub fn (b GeoBounds) crs() Crs {
	return b.crs_val
}

// south returns the southern latitude limit in degrees.
pub fn (b GeoBounds) south() f64 {
	return b.south_v
}

// north returns the northern latitude limit in degrees.
pub fn (b GeoBounds) north() f64 {
	return b.north_v
}

// west returns the western longitude limit in degrees.
pub fn (b GeoBounds) west() f64 {
	return b.west_v
}

// east returns the eastern longitude limit in degrees.
pub fn (b GeoBounds) east() f64 {
	return b.east_v
}

// crosses_antimeridian reports whether b wraps across the +-180 degree meridian (west > east).
pub fn (b GeoBounds) crosses_antimeridian() bool {
	return b.valid && b.west_v > b.east_v
}

@[inline]
fn lon_in_interval(lon f64, w f64, e f64) bool {
	if lon >= w && lon <= e {
		return true
	}
	// +-180 seam equivalence: -180 and +180 denote the same meridian.
	if lon == -180.0 && 180.0 >= w && 180.0 <= e {
		return true
	}
	if lon == 180.0 && -180.0 >= w && -180.0 <= e {
		return true
	}
	return false
}

@[inline]
fn lon_intervals_overlap(w1 f64, e1 f64, w2 f64, e2 f64) bool {
	if w1 <= e2 && w2 <= e1 {
		return true
	}
	// +-180 seam equivalence: [a, 180] intersects [-180, b] at the antimeridian.
	if (e1 == 180.0 && w2 == -180.0) || (w1 == -180.0 && e2 == 180.0) {
		return true
	}
	return false
}

// contains reports whether geographic point p lies inside b (requiring matching CRS, extracting semantic
// lon/lat per crs.axis_order(), and handling antimeridian wrap and +-180 seam equivalence).
pub fn (b GeoBounds) contains(p GeoPoint) !bool {
	if !b.is_valid() || !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds or point')
	}
	if !b.crs_val.equals(p.crs_val) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'bounds and point crs mismatch')
	}
	lon := if p.crs_val.axis_order() == .lon_lat { p.c0() } else { p.c1() }
	lat := if p.crs_val.axis_order() == .lon_lat { p.c1() } else { p.c0() }
	if lat < b.south_v || lat > b.north_v {
		return false
	}
	if b.crosses_antimeridian() {
		return lon_in_interval(lon, b.west_v, 180.0) || lon_in_interval(lon, -180.0, b.east_v)
	}
	return lon_in_interval(lon, b.west_v, b.east_v)
}

// intersects reports whether b and other overlap (requiring matching CRS and handling antimeridian wrap
// and +-180 seam equivalence on either box).
pub fn (b GeoBounds) intersects(other GeoBounds) !bool {
	if !b.is_valid() || !other.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geo bounds')
	}
	if !b.crs_val.equals(other.crs_val) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'geo bounds crs mismatch')
	}
	if b.north_v < other.south_v || other.north_v < b.south_v {
		return false
	}
	b_wrap := b.crosses_antimeridian()
	o_wrap := other.crosses_antimeridian()
	bw1 := b.west_v
	be1 := if b_wrap { 180.0 } else { b.east_v }
	ow1 := other.west_v
	oe1 := if o_wrap { 180.0 } else { other.east_v }
	if lon_intervals_overlap(bw1, be1, ow1, oe1) {
		return true
	}
	if o_wrap && lon_intervals_overlap(bw1, be1, -180.0, other.east_v) {
		return true
	}
	if b_wrap && lon_intervals_overlap(-180.0, b.east_v, ow1, oe1) {
		return true
	}
	if b_wrap && o_wrap && lon_intervals_overlap(-180.0, b.east_v, -180.0, other.east_v) {
		return true
	}
	return false
}

// split_antimeridian returns (b, GeoBounds{}, false) when b does not cross the antimeridian,
// or ([west, 180], [-180, east], true) when b wraps across +-180 degrees.
pub fn (b GeoBounds) split_antimeridian() !(GeoBounds, GeoBounds, bool) {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geo bounds')
	}
	if !b.crosses_antimeridian() {
		return b, GeoBounds{}, false
	}
	west_half := GeoBounds{
		crs_val: b.crs_val
		south_v: b.south_v
		north_v: b.north_v
		west_v:  b.west_v
		east_v:  180.0
		valid:   true
	}
	east_half := GeoBounds{
		crs_val: b.crs_val
		south_v: b.south_v
		north_v: b.north_v
		west_v:  -180.0
		east_v:  b.east_v
		valid:   true
	}
	return west_half, east_half, true
}
