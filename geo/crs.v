// Module geo provides explicit-axis WGS 84 CRS transformations (CRS84, EPSG:4326,
// EPSG:3857 Web Mercator, EPSG:4978 ECEF, WGS 84 UTM 1..60 N/S, local ENU),
// WGS 84 ellipsoidal and spherical geodesics, antimeridian-aware GeoBounds,
// bounded RFC 7946 GeoJSON via codec.json, and Hilbert/Morton SpatialIndex[T].
module geo

import base.errors
import kernels.units

// Local stable error codes for module geometry.geo (181000..181999).
pub const err_invalid_crs = 181001
pub const err_crs_mismatch = 181002
pub const err_invalid_coords = 181003
pub const err_uninitialized = 181004
pub const err_invalid_config = 181005
pub const err_invalid_geojson = 181006
pub const err_limit_exceeded = 181007
pub const err_buffer_too_small = 181008
pub const err_io = 181009
pub const err_convergence = 181010
pub const err_overflow = 181011
pub const err_out_of_bounds = 181012

const err_stub_unimplemented = errors.Code.internal.int()

// max_web_mercator_lat is the EPSG:3857 Web Mercator latitude limit in degrees (~85.05112877980659).
pub const max_web_mercator_lat = 85.05112877980659

// AxisOrder identifies the explicit coordinate axis ordering of a Crs.
// Zero value .unset fails closed.
pub enum AxisOrder {
	unset
	lon_lat
	lat_lon
	east_north
	geocentric_xyz
}

// Hemisphere selects Northern or Southern UTM hemisphere.
// Zero value .unset fails closed.
pub enum Hemisphere {
	unset
	north
	south
}

// CrsKind identifies the built-in WGS 84 Coordinate Reference System family member.
// Zero value .unset fails closed.
pub enum CrsKind {
	unset
	crs84
	epsg4326
	epsg3857
	epsg4978_ecef
	wgs84_utm
	local_enu
}

// GeodesicModel selects the Earth surface model for geodesic distance and bearing.
// Zero value .unset fails closed.
pub enum GeodesicModel {
	unset
	wgs84_ellipsoid
	mean_sphere_haversine
}

// Crs is a 0-heap explicit Coordinate Reference System descriptor with axis order and parameters.
// Zero value Crs{} is invalid (is_valid() == false) and fails closed.
pub struct Crs {
	k          CrsKind
	axis       AxisOrder
	epsg       int
	utm_zone   int
	utm_hemi   Hemisphere
	origin_lon f64
	origin_lat f64
	origin_h   f64
	valid      bool
}

// crs_wgs84_lon_lat returns OGC:CRS84 (WGS 84 geographic degrees in RFC 7946 longitude, latitude order).
// Note: OGC:CRS84 has no numeric EPSG code, so epsg_code() returns 0.
pub fn crs_wgs84_lon_lat() Crs {
	return Crs{
		k:     .crs84
		axis:  .lon_lat
		epsg:  0
		valid: true
	}
}

// crs_epsg4326 returns EPSG:4326 (WGS 84 geographic degrees in official latitude, longitude order).
pub fn crs_epsg4326() Crs {
	return Crs{
		k:     .epsg4326
		axis:  .lat_lon
		epsg:  4326
		valid: true
	}
}

// crs_epsg3857 returns EPSG:3857 (WGS 84 / Pseudo-Mercator meters in Easting, Northing order).
pub fn crs_epsg3857() Crs {
	return Crs{
		k:     .epsg3857
		axis:  .east_north
		epsg:  3857
		valid: true
	}
}

// crs_wgs84_ecef returns EPSG:4978 (WGS 84 3D geocentric Cartesian ECEF meters X, Y, Z).
pub fn crs_wgs84_ecef() Crs {
	return Crs{
		k:     .epsg4978_ecef
		axis:  .geocentric_xyz
		epsg:  4978
		valid: true
	}
}

// crs_utm returns a WGS 84 UTM projected Crs for zone in 1..60 and explicit Hemisphere.
pub fn crs_utm(zone int, hemisphere Hemisphere) !Crs {
	if zone < 1 || zone > 60 || hemisphere == .unset {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'utm zone must be in 1..60 with explicit hemisphere')
	}
	epsg_code := if hemisphere == .north { 32600 + zone } else { 32700 + zone }
	return Crs{
		k:        .wgs84_utm
		axis:     .east_north
		epsg:     epsg_code
		utm_zone: zone
		utm_hemi: hemisphere
		valid:    true
	}
}

// crs_local_enu constructs a local tangent plane East-North-Up (meters) Crs anchored at geographic WGS 84 origin.
pub fn crs_local_enu(origin GeoPoint) !Crs {
	_ = origin
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// is_valid reports whether c is a validly constructed Crs.
pub fn (c Crs) is_valid() bool {
	return c.valid && c.k != .unset && c.axis != .unset
}

// kind returns the CrsKind of c.
pub fn (c Crs) kind() CrsKind {
	return c.k
}

// axis_order returns the explicit AxisOrder of c.
pub fn (c Crs) axis_order() AxisOrder {
	return c.axis
}

// epsg_code returns the EPSG numeric identifier (4326, 3857, 4978, 32601..32660, 32701..32760;
// 0 for OGC:CRS84, local ENU, or invalid Crs).
pub fn (c Crs) epsg_code() int {
	return c.epsg
}

// equals reports exact CRS and parameter equality between c and other.
pub fn (c Crs) equals(other Crs) bool {
	if !c.is_valid() || !other.is_valid() {
		return false
	}
	return c.k == other.k && c.axis == other.axis && c.utm_zone == other.utm_zone
		&& c.utm_hemi == other.utm_hemi && c.origin_lon == other.origin_lon
		&& c.origin_lat == other.origin_lat && c.origin_h == other.origin_h
}

// transform converts point (which must belong to c) into target Crs with explicit axis order and units.
pub fn (c Crs) transform(point GeoPoint, target Crs) !GeoPoint {
	_ = c
	_ = point
	_ = target
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// GeoPoint is a 0-heap validated coordinate tagged with an explicit Crs.
// Zero value GeoPoint{} is invalid (is_valid() == false) and fails closed.
pub struct GeoPoint {
	crs_val Crs
	v0      f64
	v1      f64
	v2      f64
	z_set   bool
	valid   bool
}

// new_geo_point constructs a 2D GeoPoint in crs (c0, c1 follow crs.axis_order()).
// Rejects non-finite values, invalid crs, 3D-only ECEF crs, and out-of-domain geographic/Web Mercator coordinates.
pub fn new_geo_point(crs Crs, c0 f64, c1 f64) !GeoPoint {
	_ = crs
	_ = c0
	_ = c1
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// new_geo_point_3d constructs a 3D GeoPoint in crs (c0, c1, c2 follow crs.axis_order() + height/Z in meters).
pub fn new_geo_point_3d(crs Crs, c0 f64, c1 f64, c2 f64) !GeoPoint {
	_ = crs
	_ = c0
	_ = c1
	_ = c2
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// is_valid reports whether p is a validly constructed GeoPoint.
pub fn (p GeoPoint) is_valid() bool {
	return p.valid && p.crs_val.is_valid()
}

// crs returns the explicit Crs of p.
pub fn (p GeoPoint) crs() Crs {
	return p.crs_val
}

// c0 returns the first coordinate axis value according to p.crs().axis_order().
pub fn (p GeoPoint) c0() f64 {
	return p.v0
}

// c1 returns the second coordinate axis value according to p.crs().axis_order().
pub fn (p GeoPoint) c1() f64 {
	return p.v1
}

// c2 returns the third coordinate value (ellipsoidal height / Up / ECEF Z in meters; 0.0 if !has_z()).
pub fn (p GeoPoint) c2() f64 {
	return p.v2
}

// has_z reports whether p carries an explicit third coordinate.
pub fn (p GeoPoint) has_z() bool {
	return p.valid && p.z_set
}

// geodesic_distance computes surface distance in meters between geographic WGS 84 points a and b
// under explicit GeodesicModel (Vincenty ellipsoid failing closed with err_convergence if non-convergent
// near antipodal singularities — never silently falling back to sphere — or Haversine mean sphere).
pub fn geodesic_distance(a GeoPoint, b GeoPoint, model GeodesicModel) !units.Quantity {
	_ = a
	_ = b
	_ = model
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// initial_bearing_rad computes the initial forward azimuth from a to b in [0, 2*pi) radians clockwise from north.
// Rejects coincident or antipodal pairs with err_convergence / err_invalid_coords rather than returning arbitrary azimuth.
pub fn initial_bearing_rad(a GeoPoint, b GeoPoint, model GeodesicModel) !f64 {
	_ = a
	_ = b
	_ = model
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}
