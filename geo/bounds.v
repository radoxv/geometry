module geo

import base.errors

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
	_ = crs
	_ = south
	_ = north
	_ = west
	_ = east
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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

// contains reports whether geographic point p lies inside b (requiring matching CRS, extracting semantic
// lon/lat per crs.axis_order(), and handling antimeridian wrap and +-180 seam equivalence).
pub fn (b GeoBounds) contains(p GeoPoint) !bool {
	_ = b
	_ = p
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// intersects reports whether b and other overlap (requiring matching CRS and handling antimeridian wrap
// and +-180 seam equivalence on either box).
pub fn (b GeoBounds) intersects(other GeoBounds) !bool {
	_ = b
	_ = other
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// split_antimeridian returns (b, GeoBounds{}, false) when b does not cross the antimeridian,
// or ([west, 180], [-180, east], true) when b wraps across +-180 degrees.
pub fn (b GeoBounds) split_antimeridian() !(GeoBounds, GeoBounds, bool) {
	_ = b
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}
