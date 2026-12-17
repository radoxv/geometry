// Module geo provides explicit-axis WGS 84 CRS transformations (CRS84, EPSG:4326,
// EPSG:3857 Web Mercator, EPSG:4978 ECEF, WGS 84 UTM 1..60 N/S, local ENU),
// WGS 84 ellipsoidal and spherical geodesics, antimeridian-aware GeoBounds,
// bounded RFC 7946 GeoJSON via codec.json, and Hilbert/Morton SpatialIndex[T].
module geo

import base.errors
import kernels.units
import math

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

// max_web_mercator_lat is the EPSG:3857 Web Mercator latitude limit in degrees (~85.05112877980659).
pub const max_web_mercator_lat = 85.05112877980659

const wgs84_a = 6378137.0
const wgs84_f = 1.0 / 298.257223563
const wgs84_b = wgs84_a * (1.0 - wgs84_f)
const wgs84_e2 = 2.0 * wgs84_f - wgs84_f * wgs84_f
const mean_earth_radius_m = 6371008.8
const max_web_mercator_xy = wgs84_a * math.pi
const deg_to_rad = math.pi / 180.0
const rad_to_deg = 180.0 / math.pi

@[inline]
fn is_finite(x f64) bool {
	return !math.is_nan(x) && !math.is_inf(x, 0)
}

@[inline]
fn wrap_lon_rad(lam f64) f64 {
	mut r := lam
	for r > math.pi {
		r -= 2.0 * math.pi
	}
	for r < -math.pi {
		r += 2.0 * math.pi
	}
	return r
}

@[inline]
fn wrap_lon_deg(lon f64) f64 {
	mut r := lon
	for r > 180.0 {
		r -= 360.0
	}
	for r < -180.0 {
		r += 360.0
	}
	return r
}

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
	if !origin.valid {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized origin point')
	}
	if !origin.crs_val.is_valid()
		|| (origin.crs_val.k != .crs84 && origin.crs_val.k != .epsg4326) {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'local ENU origin requires geographic WGS 84 crs')
	}
	lon := if origin.crs_val.axis == .lon_lat { origin.v0 } else { origin.v1 }
	lat := if origin.crs_val.axis == .lon_lat { origin.v1 } else { origin.v0 }
	h := if origin.z_set { origin.v2 } else { 0.0 }
	return Crs{
		k:          .local_enu
		axis:       .east_north
		epsg:       0
		origin_lon: lon
		origin_lat: lat
		origin_h:   h
		valid:      true
	}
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

fn geodetic_to_ecef(lon_deg f64, lat_deg f64, h f64) (f64, f64, f64) {
	lon := lon_deg * deg_to_rad
	lat := lat_deg * deg_to_rad
	sin_lat := math.sin(lat)
	cos_lat := math.cos(lat)
	n := wgs84_a / math.sqrt(1.0 - wgs84_e2 * sin_lat * sin_lat)
	x := (n + h) * cos_lat * math.cos(lon)
	y := (n + h) * cos_lat * math.sin(lon)
	z := (n * (1.0 - wgs84_e2) + h) * sin_lat
	return x, y, z
}

fn ecef_to_geodetic(x f64, y f64, z f64) !(f64, f64, f64) {
	p := math.hypot(x, y)
	lon := math.atan2(y, x)
	if p < 1e-12 {
		lat := if z >= 0.0 { math.pi * 0.5 } else { -math.pi * 0.5 }
		h := math.abs(z) - wgs84_b
		return lon * rad_to_deg, lat * rad_to_deg, h
	}
	mut lat := math.atan2(z, p * (1.0 - wgs84_e2))
	mut converged := false
	for _ in 0 .. 32 {
		sin_lat := math.sin(lat)
		n := wgs84_a / math.sqrt(1.0 - wgs84_e2 * sin_lat * sin_lat)
		next_lat := math.atan2(z + wgs84_e2 * n * sin_lat, p)
		if math.abs(next_lat - lat) < 1e-14 {
			lat = next_lat
			converged = true
			break
		}
		lat = next_lat
	}
	if !converged {
		return errors.new_literal(err_convergence, .invalid_input, 'ECEF to geodetic conversion failed to converge')
	}
	sin_lat := math.sin(lat)
	cos_lat := math.cos(lat)
	n := wgs84_a / math.sqrt(1.0 - wgs84_e2 * sin_lat * sin_lat)
	h := if math.abs(sin_lat) > math.abs(cos_lat) {
		z / sin_lat - n * (1.0 - wgs84_e2)
	} else {
		p / cos_lat - n
	}
	return wrap_lon_deg(lon * rad_to_deg), lat * rad_to_deg, h
}

fn geodetic_to_utm(lon_deg f64, lat_deg f64, zone int, hemi Hemisphere) !(f64, f64) {
	if math.abs(lat_deg) >= 89.9 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'latitude too close to pole for UTM projection')
	}
	phi := lat_deg * deg_to_rad
	lon0 := f64((zone - 1) * 6 - 180 + 3)
	dlon := wrap_lon_deg(lon_deg - lon0)
	if math.abs(dlon) > 45.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'longitude too far from UTM central meridian')
	}
	dlam := dlon * deg_to_rad
	n := wgs84_f / (2.0 - wgs84_f)
	n2 := n * n
	n3 := n2 * n
	n4 := n3 * n
	a_cap := (wgs84_a / (1.0 + n)) * (1.0 + n2 * 0.25 + n4 / 64.0)
	sq := 2.0 * math.sqrt(n) / (1.0 + n)
	sin_phi := math.sin(phi)
	t := math.sinh(math.atanh(sin_phi) - sq * math.atanh(sq * sin_phi))
	xi_p := math.atan2(t, math.cos(dlam))
	eta_p := math.atanh(math.sin(dlam) / math.hypot(1.0, t))
	a1 := 0.5 * n - (2.0 / 3.0) * n2 + (5.0 / 16.0) * n3 + (41.0 / 180.0) * n4
	a2 := (13.0 / 48.0) * n2 - (3.0 / 5.0) * n3 + (557.0 / 1440.0) * n4
	a3 := (61.0 / 240.0) * n3 - (103.0 / 140.0) * n4
	a4 := (49561.0 / 161280.0) * n4
	xi := xi_p + a1 * math.sin(2.0 * xi_p) * math.cosh(2.0 * eta_p) +
		a2 * math.sin(4.0 * xi_p) * math.cosh(4.0 * eta_p) +
		a3 * math.sin(6.0 * xi_p) * math.cosh(6.0 * eta_p) +
		a4 * math.sin(8.0 * xi_p) * math.cosh(8.0 * eta_p)
	eta := eta_p + a1 * math.cos(2.0 * xi_p) * math.sinh(2.0 * eta_p) +
		a2 * math.cos(4.0 * xi_p) * math.sinh(4.0 * eta_p) +
		a3 * math.cos(6.0 * xi_p) * math.sinh(6.0 * eta_p) +
		a4 * math.cos(8.0 * xi_p) * math.sinh(8.0 * eta_p)
	k0 := 0.9996
	easting := 500000.0 + k0 * a_cap * eta
	false_n := if hemi == .south { 10000000.0 } else { 0.0 }
	northing := false_n + k0 * a_cap * xi
	return easting, northing
}

fn utm_to_geodetic(easting f64, northing f64, zone int, hemi Hemisphere) !(f64, f64) {
	k0 := 0.9996
	n := wgs84_f / (2.0 - wgs84_f)
	n2 := n * n
	n3 := n2 * n
	n4 := n3 * n
	a_cap := (wgs84_a / (1.0 + n)) * (1.0 + n2 * 0.25 + n4 / 64.0)
	false_n := if hemi == .south { 10000000.0 } else { 0.0 }
	xi := (northing - false_n) / (k0 * a_cap)
	eta := (easting - 500000.0) / (k0 * a_cap)
	if !is_finite(xi) || !is_finite(eta) || math.abs(xi) >= math.pi * 0.5 || math.abs(eta) > 1.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'UTM coordinate out of geographic domain')
	}
	b1 := 0.5 * n - (2.0 / 3.0) * n2 + (37.0 / 96.0) * n3 - (1.0 / 360.0) * n4
	b2 := (1.0 / 48.0) * n2 + (1.0 / 15.0) * n3 - (437.0 / 1440.0) * n4
	b3 := (17.0 / 480.0) * n3 - (37.0 / 840.0) * n4
	b4 := (4397.0 / 161280.0) * n4
	xi_p := xi - (b1 * math.sin(2.0 * xi) * math.cosh(2.0 * eta) +
		b2 * math.sin(4.0 * xi) * math.cosh(4.0 * eta) +
		b3 * math.sin(6.0 * xi) * math.cosh(6.0 * eta) +
		b4 * math.sin(8.0 * xi) * math.cosh(8.0 * eta))
	eta_p := eta - (b1 * math.cos(2.0 * xi) * math.sinh(2.0 * eta) +
		b2 * math.cos(4.0 * xi) * math.sinh(4.0 * eta) +
		b3 * math.cos(6.0 * xi) * math.sinh(6.0 * eta) +
		b4 * math.cos(8.0 * xi) * math.sinh(8.0 * eta))
	if !is_finite(xi_p) || !is_finite(eta_p) || math.abs(xi_p) >= math.pi * 0.5 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'UTM coordinate out of geographic domain')
	}
	chi := math.asin(math.sin(xi_p) / math.cosh(eta_p))
	d1 := 2.0 * n - (2.0 / 3.0) * n2 - 2.0 * n3 + (116.0 / 45.0) * n4
	d2 := (7.0 / 3.0) * n2 - (8.0 / 5.0) * n3 - (227.0 / 45.0) * n4
	d3 := (56.0 / 15.0) * n3 - (136.0 / 35.0) * n4
	d4 := (4279.0 / 630.0) * n4
	phi := chi + d1 * math.sin(2.0 * chi) + d2 * math.sin(4.0 * chi) + d3 * math.sin(6.0 * chi) +
		d4 * math.sin(8.0 * chi)
	lam0 := f64((zone - 1) * 6 - 180 + 3) * deg_to_rad
	dlam := math.atan2(math.sinh(eta_p), math.cos(xi_p))
	mut dlam_deg := dlam * rad_to_deg
	mut lat_deg := phi * rad_to_deg
	if !is_finite(dlam_deg) || !is_finite(lat_deg) || math.abs(lat_deg) >= 89.9 + 1e-8
		|| math.abs(dlam_deg) > 45.0 + 1e-8 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'UTM coordinate out of geographic domain')
	}
	if lat_deg >= 89.9 {
		lat_deg = math.nextafter(89.9, 0.0)
	} else if lat_deg <= -89.9 {
		lat_deg = math.nextafter(-89.9, 0.0)
	}
	if dlam_deg > 45.0 {
		dlam_deg = 45.0
	} else if dlam_deg < -45.0 {
		dlam_deg = -45.0
	}
	lon_deg := wrap_lon_deg(lam0 * rad_to_deg + dlam_deg)
	if !is_finite(lon_deg) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'UTM coordinate out of geographic domain')
	}
	return lon_deg, lat_deg
}

fn geodetic_to_enu(lon_deg f64, lat_deg f64, h f64, o_lon_deg f64, o_lat_deg f64, o_h f64) (f64, f64, f64) {
	px, py, pz := geodetic_to_ecef(lon_deg, lat_deg, h)
	ox, oy, oz := geodetic_to_ecef(o_lon_deg, o_lat_deg, o_h)
	dx := px - ox
	dy := py - oy
	dz := pz - oz
	lam := o_lon_deg * deg_to_rad
	phi := o_lat_deg * deg_to_rad
	sin_lam := math.sin(lam)
	cos_lam := math.cos(lam)
	sin_phi := math.sin(phi)
	cos_phi := math.cos(phi)
	e := -sin_lam * dx + cos_lam * dy
	n := -sin_phi * cos_lam * dx - sin_phi * sin_lam * dy + cos_phi * dz
	u := cos_phi * cos_lam * dx + cos_phi * sin_lam * dy + sin_phi * dz
	return e, n, u
}

fn enu_to_geodetic(e f64, n f64, u f64, o_lon_deg f64, o_lat_deg f64, o_h f64) !(f64, f64, f64) {
	ox, oy, oz := geodetic_to_ecef(o_lon_deg, o_lat_deg, o_h)
	lam := o_lon_deg * deg_to_rad
	phi := o_lat_deg * deg_to_rad
	sin_lam := math.sin(lam)
	cos_lam := math.cos(lam)
	sin_phi := math.sin(phi)
	cos_phi := math.cos(phi)
	dx := -sin_lam * e - sin_phi * cos_lam * n + cos_phi * cos_lam * u
	dy := cos_lam * e - sin_phi * sin_lam * n + cos_phi * sin_lam * u
	dz := cos_phi * n + sin_phi * u
	return ecef_to_geodetic(ox + dx, oy + dy, oz + dz)
}

// transform converts point (which must belong to c) into target Crs with explicit axis order and units.
pub fn (c Crs) transform(point GeoPoint, target Crs) !GeoPoint {
	if !c.is_valid() || !target.is_valid() {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'invalid source or target crs')
	}
	if !point.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geo point')
	}
	if !c.equals(point.crs_val) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'point crs does not match source crs')
	}
	if c.equals(target) {
		return point
	}
	if (c.k == .crs84 && target.k == .epsg4326) || (c.k == .epsg4326 && target.k == .crs84) {
		return GeoPoint{
			crs_val: target
			v0:      point.v1
			v1:      point.v0
			v2:      point.v2
			z_set:   point.z_set
			valid:   true
		}
	}

	mut lon := 0.0
	mut lat := 0.0
	mut h := point.v2
	mut has_z := point.z_set
	match c.k {
		.crs84 {
			lon = point.v0
			lat = point.v1
		}
		.epsg4326 {
			lat = point.v0
			lon = point.v1
		}
		.epsg3857 {
			lon = (point.v0 / wgs84_a) * rad_to_deg
			lat = (2.0 * math.atan(math.exp(point.v1 / wgs84_a)) - math.pi * 0.5) * rad_to_deg
			if lon > 180.0 && lon <= 180.0 + 1e-12 {
				lon = 180.0
			} else if lon < -180.0 && lon >= -180.0 - 1e-12 {
				lon = -180.0
			}
			if lat > max_web_mercator_lat && lat <= max_web_mercator_lat + 1e-12 {
				lat = max_web_mercator_lat
			} else if lat < -max_web_mercator_lat && lat >= -max_web_mercator_lat - 1e-12 {
				lat = -max_web_mercator_lat
			}
		}
		.epsg4978_ecef {
			lon, lat, h = ecef_to_geodetic(point.v0, point.v1, point.v2)!
			has_z = true
		}
		.wgs84_utm {
			lon, lat = utm_to_geodetic(point.v0, point.v1, c.utm_zone, c.utm_hemi)!
		}
		.local_enu {
			lon, lat, h = enu_to_geodetic(point.v0, point.v1, point.v2, c.origin_lon,
				c.origin_lat, c.origin_h)!
			has_z = true
		}
		.unset {
			return errors.new_literal(err_invalid_crs, .invalid_input, 'unset source crs')
		}
	}

	match target.k {
		.crs84 {
			return if has_z {
				new_geo_point_3d(target, lon, lat, h)
			} else {
				new_geo_point(target, lon, lat)
			}
		}
		.epsg4326 {
			return if has_z {
				new_geo_point_3d(target, lat, lon, h)
			} else {
				new_geo_point(target, lat, lon)
			}
		}
		.epsg3857 {
			if math.abs(lat) > max_web_mercator_lat {
				return errors.new_literal(err_invalid_coords, .invalid_input, 'latitude exceeds EPSG:3857 Web Mercator domain')
			}
			x := wgs84_a * (lon * deg_to_rad)
			y := wgs84_a * math.log(math.tan(math.pi * 0.25 + (lat * deg_to_rad) * 0.5))
			return if has_z {
				new_geo_point_3d(target, x, y, h)
			} else {
				new_geo_point(target, x, y)
			}
		}
		.epsg4978_ecef {
			x, y, z := geodetic_to_ecef(lon, lat, h)
			return new_geo_point_3d(target, x, y, z)
		}
		.wgs84_utm {
			e, n := geodetic_to_utm(lon, lat, target.utm_zone, target.utm_hemi)!
			return if has_z {
				new_geo_point_3d(target, e, n, h)
			} else {
				new_geo_point(target, e, n)
			}
		}
		.local_enu {
			e, n, u := geodetic_to_enu(lon, lat, h, target.origin_lon, target.origin_lat,
				target.origin_h)
			return new_geo_point_3d(target, e, n, u)
		}
		.unset {
			return errors.new_literal(err_invalid_crs, .invalid_input, 'unset target crs')
		}
	}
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

fn validate_geo_coords(crs Crs, c0 f64, c1 f64) ! {
	if !is_finite(c0) || !is_finite(c1) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'coordinates must be finite')
	}
	match crs.k {
		.crs84 {
			if c0 < -180.0 || c0 > 180.0 || c1 < -90.0 || c1 > 90.0 {
				return errors.new_literal(err_invalid_coords, .invalid_input, 'CRS84 lon must be in [-180,180] and lat in [-90,90]')
			}
		}
		.epsg4326 {
			if c0 < -90.0 || c0 > 90.0 || c1 < -180.0 || c1 > 180.0 {
				return errors.new_literal(err_invalid_coords, .invalid_input, 'EPSG:4326 lat must be in [-90,90] and lon in [-180,180]')
			}
		}
		.epsg3857 {
			if math.abs(c0) > max_web_mercator_xy || math.abs(c1) > max_web_mercator_xy {
				return errors.new_literal(err_invalid_coords, .invalid_input, 'EPSG:3857 coordinates out of domain')
			}
		}
		.wgs84_utm, .local_enu, .epsg4978_ecef {}
		.unset {
			return errors.new_literal(err_invalid_crs, .invalid_input, 'unset crs')
		}
	}
}

// new_geo_point constructs a 2D GeoPoint in crs (c0, c1 follow crs.axis_order()).
// Rejects non-finite values, invalid crs, 3D-only ECEF crs, and out-of-domain geographic/Web Mercator coordinates.
pub fn new_geo_point(crs Crs, c0 f64, c1 f64) !GeoPoint {
	if !crs.is_valid() {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'invalid crs')
	}
	if crs.k == .epsg4978_ecef {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'EPSG:4978 ECEF requires 3D coordinates')
	}
	validate_geo_coords(crs, c0, c1)!
	return GeoPoint{
		crs_val: crs
		v0:      c0
		v1:      c1
		v2:      0.0
		z_set:   false
		valid:   true
	}
}

// new_geo_point_3d constructs a 3D GeoPoint in crs (c0, c1, c2 follow crs.axis_order() + height/Z in meters).
pub fn new_geo_point_3d(crs Crs, c0 f64, c1 f64, c2 f64) !GeoPoint {
	if !crs.is_valid() {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'invalid crs')
	}
	if !is_finite(c2) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'third coordinate must be finite')
	}
	validate_geo_coords(crs, c0, c1)!
	if crs.k == .epsg4978_ecef && c0 == 0.0 && c1 == 0.0 && c2 == 0.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'ECEF (0,0,0) center of Earth is outside surface domain')
	}
	return GeoPoint{
		crs_val: crs
		v0:      c0
		v1:      c1
		v2:      c2
		z_set:   true
		valid:   true
	}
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

fn validate_geodesic_inputs(a GeoPoint, b GeoPoint, model GeodesicModel) ! {
	if !a.is_valid() || !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geo point')
	}
	if (a.crs_val.k != .crs84 && a.crs_val.k != .epsg4326)
		|| (b.crs_val.k != .crs84 && b.crs_val.k != .epsg4326) {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'geodesic requires geographic WGS 84 crs')
	}
	if !a.crs_val.equals(b.crs_val) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'geodesic points must share identical crs')
	}
	if model == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'geodesic model must not be unset')
	}
}

fn shortest_lon_diff_deg(lon1_deg f64, lon2_deg f64) f64 {
	// Both inputs are in [-180, 180]. When spanning across the +-180 seam, compute distances to
	// +-180 before summing so 179.99999999999997 - (-180.0) never rounds to 360.0 -> 0.0.
	if lon1_deg < 0.0 && lon2_deg > 0.0 && (lon2_deg - lon1_deg) > 180.0 {
		return -((180.0 + lon1_deg) + (180.0 - lon2_deg))
	}
	if lon2_deg < 0.0 && lon1_deg > 0.0 && (lon1_deg - lon2_deg) > 180.0 {
		return (180.0 - lon1_deg) + (180.0 + lon2_deg)
	}
	return lon2_deg - lon1_deg
}

@[inline]
fn normalize_bearing_rad(az f64) f64 {
	mut brg := az
	if brg < 0.0 {
		brg += 2.0 * math.pi
	}
	if brg >= 2.0 * math.pi || brg == 0.0 {
		return 0.0
	}
	return brg
}

@[inline]
fn sin_cos_lat_deg(lat_deg f64) (f64, f64) {
	if math.abs(lat_deg) > 45.0 {
		colat_rad := (90.0 - math.abs(lat_deg)) * deg_to_rad
		s := math.cos(colat_rad)
		return if lat_deg >= 0.0 { s } else { -s }, math.sin(colat_rad)
	}
	lat_rad := lat_deg * deg_to_rad
	return math.sin(lat_rad), math.cos(lat_rad)
}

@[inline]
fn sin_cos_reduced_lat_deg(lat_deg f64) (f64, f64) {
	one_minus_f := 1.0 - wgs84_f
	if math.abs(lat_deg) > 45.0 {
		colat_rad := (90.0 - math.abs(lat_deg)) * deg_to_rad
		u_colat := math.atan(math.tan(colat_rad) / one_minus_f)
		s := math.cos(u_colat)
		return if lat_deg >= 0.0 { s } else { -s }, math.sin(u_colat)
	}
	u := math.atan(one_minus_f * math.tan(lat_deg * deg_to_rad))
	return math.sin(u), math.cos(u)
}

@[inline]
fn sin_cos_dlon_deg(dlon_deg f64) (f64, f64) {
	abs_d := math.abs(dlon_deg)
	if abs_d > 45.0 && abs_d < 135.0 {
		delta := (90.0 - abs_d) * deg_to_rad
		s := math.cos(delta)
		return if dlon_deg < 0.0 { -s } else { s }, math.sin(delta)
	}
	if abs_d >= 135.0 {
		sup := (180.0 - abs_d) * deg_to_rad
		s := math.sin(sup)
		return if dlon_deg < 0.0 { -s } else { s }, -math.cos(sup)
	}
	r := dlon_deg * deg_to_rad
	return math.sin(r), math.cos(r)
}

fn wgs84_meridian_half_circumference() f64 {
	u2_sq := (wgs84_a * wgs84_a - wgs84_b * wgs84_b) / (wgs84_b * wgs84_b)
	cap_a := 1.0 +
		(u2_sq / 16384.0) * (4096.0 + u2_sq * (-768.0 + u2_sq * (320.0 - 175.0 * u2_sq)))
	return wgs84_b * cap_a * math.pi
}

fn vincenty_inverse_core(dlon_deg f64, lat1_deg f64, lat2_deg f64) !(f64, f64, f64) {
	one_minus_f := 1.0 - wgs84_f
	sin_lat1, cos_lat1 := sin_cos_lat_deg(lat1_deg)
	sin_lat2, cos_lat2 := sin_cos_lat_deg(lat2_deg)
	sin_u1, cos_u1 := sin_cos_reduced_lat_deg(lat1_deg)
	sin_u2, cos_u2 := sin_cos_reduced_lat_deg(lat2_deg)
	dlat_rad := (lat2_deg - lat1_deg) * deg_to_rad
	// Exact cancellation-free reduced-latitude difference using colatitude-accurate sin/cos.
	du := math.atan2(one_minus_f * math.sin(dlat_rad), cos_lat1 * cos_lat2 +
		one_minus_f * one_minus_f * sin_lat1 * sin_lat2)
	sin_du := math.sin(du)
	sin_l, cos_l := sin_cos_dlon_deg(dlon_deg)
	l := wrap_lon_rad(dlon_deg * deg_to_rad)
	use_small_lam := math.abs(dlon_deg) <= 45.0 && math.abs(lat2_deg - lat1_deg) <= 45.0
	mut delta_lam := 0.0
	mut lam := l
	mut sin_sigma := 0.0
	mut cos_sigma := 0.0
	mut sigma := 0.0
	mut cos2_alpha := 0.0
	mut cos_2sigma_m := 0.0
	mut converged := false
	for _ in 0 .. 200 {
		sin_d := math.sin(delta_lam)
		cos_d := math.cos(delta_lam)
		sin_lam := sin_l * cos_d + cos_l * sin_d
		cos_lam := cos_l * cos_d - sin_l * sin_d
		term_y := if use_small_lam {
			shl := math.sin(lam * 0.5)
			sin_du + 2.0 * sin_u1 * cos_u2 * shl * shl
		} else {
			cos_u1 * sin_u2 - sin_u1 * cos_u2 * cos_lam
		}
		sin_sigma = math.hypot(cos_u2 * sin_lam, term_y)
		if sin_sigma == 0.0 {
			return errors.new_literal(err_convergence, .invalid_input, 'vincenty inverse indeterminate for antipodal or degenerate pair')
		}
		cos_sigma = sin_u1 * sin_u2 + cos_u1 * cos_u2 * cos_lam
		sigma = math.atan2(sin_sigma, cos_sigma)
		sin_alpha := cos_u1 * cos_u2 * sin_lam / sin_sigma
		cos2_alpha = 1.0 - sin_alpha * sin_alpha
		cos_2sigma_m = if cos2_alpha == 0.0 {
			0.0
		} else {
			cos_sigma - 2.0 * sin_u1 * sin_u2 / cos2_alpha
		}
		c_coef := (wgs84_f / 16.0) * cos2_alpha * (4.0 + wgs84_f * (4.0 - 3.0 * cos2_alpha))
		delta_prev := delta_lam
		delta_lam = (1.0 - c_coef) * wgs84_f * sin_alpha * (sigma + c_coef * sin_sigma * (cos_2sigma_m + c_coef * cos_sigma * (-1.0 + 2.0 * cos_2sigma_m * cos_2sigma_m)))
		lam = l + delta_lam
		tol := math.min(1e-13, 1e-12 * math.abs(lam))
		if math.abs(delta_lam - delta_prev) <= tol {
			converged = true
			break
		}
	}
	if !converged {
		return errors.new_literal(err_convergence, .invalid_input, 'vincenty geodesic failed to converge')
	}
	// Recompute distance intermediates at the final converged lam (eliminates stale-iterate error on short baselines).
	sin_df := math.sin(delta_lam)
	cos_df := math.cos(delta_lam)
	sin_lam_f := sin_l * cos_df + cos_l * sin_df
	cos_lam_f := cos_l * cos_df - sin_l * sin_df
	term_y_f := if use_small_lam {
		shl := math.sin(lam * 0.5)
		sin_du + 2.0 * sin_u1 * cos_u2 * shl * shl
	} else {
		cos_u1 * sin_u2 - sin_u1 * cos_u2 * cos_lam_f
	}
	sin_sigma = math.hypot(cos_u2 * sin_lam_f, term_y_f)
	if sin_sigma == 0.0 {
		return errors.new_literal(err_convergence, .invalid_input, 'vincenty inverse indeterminate for antipodal or degenerate pair')
	}
	cos_sigma = sin_u1 * sin_u2 + cos_u1 * cos_u2 * cos_lam_f
	sigma = math.atan2(sin_sigma, cos_sigma)
	sin_alpha_f := cos_u1 * cos_u2 * sin_lam_f / sin_sigma
	cos2_alpha = 1.0 - sin_alpha_f * sin_alpha_f
	cos_2sigma_m = if cos2_alpha == 0.0 {
		0.0
	} else {
		cos_sigma - 2.0 * sin_u1 * sin_u2 / cos2_alpha
	}
	u2_sq := cos2_alpha * (wgs84_a * wgs84_a - wgs84_b * wgs84_b) / (wgs84_b * wgs84_b)
	cap_a := 1.0 +
		(u2_sq / 16384.0) * (4096.0 + u2_sq * (-768.0 + u2_sq * (320.0 - 175.0 * u2_sq)))
	cap_b := (u2_sq / 1024.0) * (256.0 + u2_sq * (-128.0 + u2_sq * (74.0 - 47.0 * u2_sq)))
	delta_sigma := cap_b * sin_sigma * (cos_2sigma_m +
		(cap_b * 0.25) * (cos_sigma * (-1.0 + 2.0 * cos_2sigma_m * cos_2sigma_m) - (cap_b / 6.0) * cos_2sigma_m * (-3.0 + 4.0 * sin_sigma * sin_sigma) * (-3.0 + 4.0 * cos_2sigma_m * cos_2sigma_m)))
	s := wgs84_b * cap_a * (sigma - delta_sigma)
	az := math.atan2(cos_u2 * sin_lam_f, term_y_f)
	brg := normalize_bearing_rad(az)
	// First-variation sign of ds/d(lat2) along meridian lon2: proportional to cos(alpha_2)
	// = (-sin(U1)*cos(U2) + cos(U1)*sin(U2)*cos(lam)) / sin(sigma) (Vincenty 1975 Eq. 21).
	cos_a2_num := cos_u1 * sin_u2 * cos_lam_f - sin_u1 * cos_u2
	return s, brg, cos_a2_num
}

fn vincenty_inverse_dlon(dlon_deg f64, lat1_deg f64, lat2_deg f64) !(f64, f64) {
	s, brg, _ := vincenty_inverse_core(dlon_deg, lat1_deg, lat2_deg)!
	return s, brg
}

fn vincenty_dist_and_grad(lon1_deg f64, lat1_deg f64, lon2_deg f64, lat2_deg f64) !(f64, f64, f64) {
	if (lat1_deg == 90.0 && lat2_deg == 90.0) || (lat1_deg == -90.0 && lat2_deg == -90.0) {
		return 0.0, 0.0, 0.0
	}
	if lat1_deg == 90.0 && lat2_deg == -90.0 {
		return wgs84_meridian_half_circumference(), -1.0, -1e30
	}
	if lat1_deg == -90.0 && lat2_deg == 90.0 {
		return wgs84_meridian_half_circumference(), 1.0, 1e30
	}
	dlon_deg := shortest_lon_diff_deg(lon1_deg, lon2_deg)
	dlat_deg := lat2_deg - lat1_deg
	if dlon_deg == 0.0 && dlat_deg == 0.0 {
		return 0.0, 0.0, 0.0
	}
	if math.abs(dlat_deg) < 1e-11 && math.abs(dlon_deg) < 1e-11 {
		mid_lat_deg := 0.5 * (lat1_deg + lat2_deg)
		sin_phi, cos_phi := sin_cos_lat_deg(mid_lat_deg)
		w := 1.0 - wgs84_e2 * sin_phi * sin_phi
		m_deg := (wgs84_a * (1.0 - wgs84_e2) / (w * math.sqrt(w))) * deg_to_rad
		n_deg := (wgs84_a / math.sqrt(w)) * cos_phi * deg_to_rad
		d := math.hypot(m_deg * dlat_deg, n_deg * dlon_deg)
		return d, dlat_deg, dlat_deg
	}
	_, cu2 := sin_cos_reduced_lat_deg(lat2_deg)
	s, _, cos_a2_num := vincenty_inverse_core(dlon_deg, lat1_deg, lat2_deg)!
	q := if cu2 > 1e-15 {
		cos_a2_num / cu2
	} else if cos_a2_num > 0.0 {
		1e30
	} else if cos_a2_num < 0.0 {
		-1e30
	} else {
		0.0
	}
	return s, cos_a2_num, q
}

fn geodesic_distance_raw(lon1_deg f64, lat1_deg f64, lon2_deg f64, lat2_deg f64, model GeodesicModel) !f64 {
	if (lat1_deg == 90.0 && lat2_deg == 90.0) || (lat1_deg == -90.0 && lat2_deg == -90.0) {
		return 0.0
	}
	if (lat1_deg == 90.0 && lat2_deg == -90.0) || (lat1_deg == -90.0 && lat2_deg == 90.0) {
		return if model == .mean_sphere_haversine {
			mean_earth_radius_m * math.pi
		} else {
			wgs84_meridian_half_circumference()
		}
	}
	mut a_lon := lon1_deg
	mut a_lat := lat1_deg
	mut b_lon := lon2_deg
	mut b_lat := lat2_deg
	if a_lat > b_lat || (a_lat == b_lat && a_lon > b_lon) {
		a_lon, b_lon = b_lon, a_lon
		a_lat, b_lat = b_lat, a_lat
	}
	// Seam-safe difference in degrees BEFORE radian scaling so distinct binary64 coordinates
	// (including 29.0 vs 29.0+1 ULP and -180.0 vs 179.99999999999997) never collapse to 0.0.
	dlon_deg := shortest_lon_diff_deg(a_lon, b_lon)
	dlat_deg := b_lat - a_lat
	if dlon_deg == 0.0 && dlat_deg == 0.0 {
		return 0.0
	}
	if math.abs(dlat_deg) < 1e-11 && math.abs(dlon_deg) < 1e-11 {
		mid_lat_deg := 0.5 * (a_lat + b_lat)
		sin_phi, cos_phi := sin_cos_lat_deg(mid_lat_deg)
		if model == .mean_sphere_haversine {
			r_deg := mean_earth_radius_m * deg_to_rad
			return math.hypot(r_deg * dlat_deg, (r_deg * cos_phi) * dlon_deg)
		}
		w := 1.0 - wgs84_e2 * sin_phi * sin_phi
		m_deg := (wgs84_a * (1.0 - wgs84_e2) / (w * math.sqrt(w))) * deg_to_rad
		n_deg := (wgs84_a / math.sqrt(w)) * cos_phi * deg_to_rad
		return math.hypot(m_deg * dlat_deg, n_deg * dlon_deg)
	}
	if model == .mean_sphere_haversine {
		// Numerically stable spherical central angle using colatitude-accurate sin/cos.
		dlat := dlat_deg * deg_to_rad
		dlon := dlon_deg * deg_to_rad
		sin_lat1, cos_lat1 := sin_cos_lat_deg(a_lat)
		sin_lat2, cos_lat2 := sin_cos_lat_deg(b_lat)
		abs_dlon_deg := math.abs(dlon_deg)
		sin_dlon, cos_dlon := sin_cos_dlon_deg(dlon_deg)
		term_x := cos_lat2 * sin_dlon
		term_y := if abs_dlon_deg <= 45.0 && math.abs(dlat_deg) <= 45.0 {
			sin_half_dlon := math.sin(dlon * 0.5)
			math.sin(dlat) + 2.0 * sin_lat1 * cos_lat2 * sin_half_dlon * sin_half_dlon
		} else {
			cos_lat1 * sin_lat2 - sin_lat1 * cos_lat2 * cos_dlon
		}
		y := math.hypot(term_x, term_y)
		x := sin_lat1 * sin_lat2 + cos_lat1 * cos_lat2 * cos_dlon
		c := math.atan2(y, x)
		return mean_earth_radius_m * c
	}
	s, _ := vincenty_inverse_dlon(dlon_deg, a_lat, b_lat)!
	return s
}

// geodesic_distance computes surface distance in meters between geographic WGS 84 points a and b
// under explicit GeodesicModel (Vincenty ellipsoid failing closed with err_convergence if non-convergent
// near antipodal singularities — never silently falling back to sphere — or Haversine mean sphere).
pub fn geodesic_distance(a GeoPoint, b GeoPoint, model GeodesicModel) !units.Quantity {
	validate_geodesic_inputs(a, b, model)!
	lon1_deg := if a.crs_val.axis == .lon_lat { a.v0 } else { a.v1 }
	lat1_deg := if a.crs_val.axis == .lon_lat { a.v1 } else { a.v0 }
	lon2_deg := if b.crs_val.axis == .lon_lat { b.v0 } else { b.v1 }
	lat2_deg := if b.crs_val.axis == .lon_lat { b.v1 } else { b.v0 }
	d := geodesic_distance_raw(lon1_deg, lat1_deg, lon2_deg, lat2_deg, model)!
	return units.new_quantity(d, units.unit_meter())
}

// initial_bearing_rad computes the initial forward azimuth from a to b in [0, 2*pi) radians clockwise from north.
// Rejects coincident or antipodal pairs with err_convergence / err_invalid_coords rather than returning arbitrary azimuth.
pub fn initial_bearing_rad(a GeoPoint, b GeoPoint, model GeodesicModel) !f64 {
	validate_geodesic_inputs(a, b, model)!
	lon1_deg := if a.crs_val.axis == .lon_lat { a.v0 } else { a.v1 }
	lat1_deg := if a.crs_val.axis == .lon_lat { a.v1 } else { a.v0 }
	lon2_deg := if b.crs_val.axis == .lon_lat { b.v0 } else { b.v1 }
	lat2_deg := if b.crs_val.axis == .lon_lat { b.v1 } else { b.v0 }
	if (lat1_deg == 90.0 && lat2_deg == 90.0) || (lat1_deg == -90.0 && lat2_deg == -90.0) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'initial bearing is undefined for coincident pole points')
	}
	dlon_deg := shortest_lon_diff_deg(lon1_deg, lon2_deg)
	dlat_deg := lat2_deg - lat1_deg
	abs_dlon_deg := math.abs(dlon_deg)
	if (lat1_deg == 90.0 && lat2_deg == -90.0) || (lat1_deg == -90.0 && lat2_deg == 90.0)
		|| (math.abs(lat1_deg + lat2_deg) <= 1e-12 && math.abs(abs_dlon_deg - 180.0) <= 1e-12) {
		return errors.new_literal(err_convergence, .invalid_input, 'initial bearing is indeterminate for antipodal points')
	}
	if dlon_deg == 0.0 && dlat_deg == 0.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'initial bearing is undefined for coincident points')
	}
	dlon := dlon_deg * deg_to_rad
	// Exact polar azimuths (avoiding cos(pi/2) ~ 6.12e-17 residual corruption near poles).
	if lat1_deg == 90.0 {
		return normalize_bearing_rad(math.pi - dlon)
	}
	if lat1_deg == -90.0 {
		return normalize_bearing_rad(dlon)
	}
	if lat2_deg == 90.0 {
		return 0.0
	}
	if lat2_deg == -90.0 {
		return math.pi
	}
	tangent_thresh := if math.abs(lat1_deg) < 89.0 && math.abs(lat2_deg) < 89.0 {
		1e-8
	} else {
		1e-11
	}
	if math.abs(dlat_deg) < tangent_thresh && abs_dlon_deg < tangent_thresh {
		// Normalize degree differences before multiplying by cos(phi) so subnormal steps
		// (down to 2^-1074 deg) never underflow to atan2(0, 0).
		max_d := math.max(abs_dlon_deg, math.abs(dlat_deg))
		sdx := dlon_deg / max_d
		sdy := dlat_deg / max_d
		mid_lat_deg := 0.5 * (lat1_deg + lat2_deg)
		sin_phi, cos_phi := sin_cos_lat_deg(mid_lat_deg)
		mut east := cos_phi * sdx
		mut north := sdy
		if model == .wgs84_ellipsoid {
			w := 1.0 - wgs84_e2 * sin_phi * sin_phi
			m_rad := wgs84_a * (1.0 - wgs84_e2) / (w * math.sqrt(w))
			n_rad := wgs84_a / math.sqrt(w)
			east = n_rad * cos_phi * sdx
			north = m_rad * sdy
		}
		return normalize_bearing_rad(math.atan2(east, north))
	}
	if model == .mean_sphere_haversine {
		sin_lat1, cos_lat1 := sin_cos_lat_deg(lat1_deg)
		sin_lat2, cos_lat2 := sin_cos_lat_deg(lat2_deg)
		sin_dlon, cos_dlon := sin_cos_dlon_deg(dlon_deg)
		y := sin_dlon * cos_lat2
		x := if abs_dlon_deg <= 45.0 && math.abs(dlat_deg) <= 45.0 {
			sin_half_dlon := math.sin(dlon * 0.5)
			math.sin(dlat_deg * deg_to_rad) +
				2.0 * sin_lat1 * cos_lat2 * sin_half_dlon * sin_half_dlon
		} else {
			cos_lat1 * sin_lat2 - sin_lat1 * cos_lat2 * cos_dlon
		}
		return normalize_bearing_rad(math.atan2(y, x))
	}
	_, brg := vincenty_inverse_dlon(dlon_deg, lat1_deg, lat2_deg)!
	return brg
}
