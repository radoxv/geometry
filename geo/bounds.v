module geo

import base.errors
import kernels.units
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

const wgs84_min_meridional_radius_m = (wgs84_b * wgs84_b) / wgs84_a

// geodesic_radius_bounds computes a provably conservative, 0-heap, antimeridian- and pole-aware
// GeoBounds enclosing every geographic point within geodesic distance <= radius_m of center under model.
// Uses M(0) = b^2/a (~6,335,439.33 m < b) as the global lower bound on WGS 84 principal curvature radii
// so zero false negatives occur at the equator, poles (+-90 deg), or antimeridian (+-180 deg).
// Fails closed on invalid center, non-geographic CRS, unset model, or negative/non-finite radius_m.
pub fn geodesic_radius_bounds(center GeoPoint, radius_m f64, model GeodesicModel) !GeoBounds {
	if !center.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized center geo point')
	}
	if center.crs_val.k != .crs84 && center.crs_val.k != .epsg4326 {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'geodesic radius bounds requires geographic WGS 84 crs')
	}
	if model == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'geodesic model must not be unset')
	}
	if !is_finite(radius_m) || radius_m < 0.0 {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'geodesic radius_m must be finite and >= 0')
	}
	lon_deg := if center.crs_val.axis == .lon_lat { center.v0 } else { center.v1 }
	lat_deg := if center.crs_val.axis == .lon_lat { center.v1 } else { center.v0 }
	if radius_m == 0.0 {
		if lat_deg == 90.0 || lat_deg == -90.0 {
			return GeoBounds{
				crs_val: center.crs_val
				south_v: lat_deg
				north_v: lat_deg
				west_v:  -180.0
				east_v:  180.0
				valid:   true
			}
		}
		return GeoBounds{
			crs_val: center.crs_val
			south_v: lat_deg
			north_v: lat_deg
			west_v:  lon_deg
			east_v:  lon_deg
			valid:   true
		}
	}
	r_lo := if model == .mean_sphere_haversine {
		mean_earth_radius_m
	} else {
		wgs84_min_meridional_radius_m
	}
	// On WGS 84, M(phi) >= b^2/a = r_lo and N(phi) >= a > r_lo everywhere, so the ellipsoid
	// Riemannian metric dominates the sphere metric of radius r_lo pointwise: d_ell >= d_sph(r_lo).
	psi := (radius_m / r_lo) * (1.0 + 1e-12) + 1e-12
	if !is_finite(psi) || psi >= math.pi {
		return GeoBounds{
			crs_val: center.crs_val
			south_v: -90.0
			north_v: 90.0
			west_v:  -180.0
			east_v:  180.0
			valid:   true
		}
	}
	lat_rad := lat_deg * deg_to_rad
	min_lat_rad := lat_rad - psi
	max_lat_rad := lat_rad + psi
	south := math.max(-90.0, min_lat_rad * rad_to_deg)
	north := math.min(90.0, max_lat_rad * rad_to_deg)
	if min_lat_rad <= -math.pi * 0.5 || max_lat_rad >= math.pi * 0.5 {
		return GeoBounds{
			crs_val: center.crs_val
			south_v: south
			north_v: north
			west_v:  -180.0
			east_v:  180.0
			valid:   true
		}
	}
	cos_lat := math.cos(lat_rad)
	if cos_lat <= 0.0 {
		return GeoBounds{
			crs_val: center.crs_val
			south_v: south
			north_v: north
			west_v:  -180.0
			east_v:  180.0
			valid:   true
		}
	}
	// Inflate sin(psi)/cos(lat) outward BEFORE asin so the singular derivative d(asin)/dx -> +Inf
	// near x = 1 can never under-estimate delta_lon.
	sin_ratio_hi := (math.sin(psi) * (1.0 + 1e-12) + 1e-12) / (cos_lat * (1.0 - 1e-12))
	if !is_finite(sin_ratio_hi) || sin_ratio_hi >= 1.0 {
		return GeoBounds{
			crs_val: center.crs_val
			south_v: south
			north_v: north
			west_v:  -180.0
			east_v:  180.0
			valid:   true
		}
	}
	dlon_rad := math.asin(sin_ratio_hi) + 1e-9
	dlon_deg := dlon_rad * rad_to_deg
	if dlon_deg >= 180.0 {
		return GeoBounds{
			crs_val: center.crs_val
			south_v: south
			north_v: north
			west_v:  -180.0
			east_v:  180.0
			valid:   true
		}
	}
	mut west := lon_deg - dlon_deg
	mut east := lon_deg + dlon_deg
	if west < -180.0 {
		west += 360.0
		if west > 180.0 {
			west = 180.0
		}
		if west <= east {
			west = -180.0
			east = 180.0
		}
	} else if east > 180.0 {
		east -= 360.0
		if east < -180.0 {
			east = -180.0
		}
		if west <= east {
			west = -180.0
			east = 180.0
		}
	}
	return GeoBounds{
		crs_val: center.crs_val
		south_v: south
		north_v: north
		west_v:  west
		east_v:  east
		valid:   true
	}
}

// Bisect an exact stationary local minimum where ds/d(lat2) crosses from <= 0 to >= 0 on [lo, hi].
fn bisect_meridian_stationary_min(lon0_deg f64, lat0_deg f64, lon_edge_deg f64, lo_in f64, hi_in f64) !f64 {
	mut lo := lo_in
	mut hi := hi_in
	mut best := geodesic_distance_raw(lon0_deg, lat0_deg, lon_edge_deg, lo, .wgs84_ellipsoid)!
	d_hi := geodesic_distance_raw(lon0_deg, lat0_deg, lon_edge_deg, hi, .wgs84_ellipsoid)!
	if d_hi < best {
		best = d_hi
	}
	for _ in 0 .. 52 {
		if hi - lo <= 1e-12 {
			break
		}
		mid := 0.5 * (lo + hi)
		d_mid, g_mid, _ := vincenty_dist_and_grad(lon0_deg, lat0_deg, lon_edge_deg, mid)!
		if d_mid < best {
			best = d_mid
		}
		if g_mid < 0.0 {
			lo = mid
		} else if g_mid > 0.0 {
			hi = mid
		} else {
			break
		}
	}
	mid_f := 0.5 * (lo + hi)
	d_f := geodesic_distance_raw(lon0_deg, lat0_deg, lon_edge_deg, mid_f, .wgs84_ellipsoid)!
	if d_f < best {
		best = d_f
	}
	return best
}

// Optimize normalized derivative q(lat) = cos(alpha_2)/cos(U2) on [lo_in, hi_in] to isolate any
// hidden stationary-point pair (min + max) inside a same-sign bracket in the quadrature regime.
fn golden_opt_meridian_q(lon0_deg f64, lat0_deg f64, lon_edge_deg f64, lo_in f64, hi_in f64, maximize bool) !(f64, f64, f64) {
	mut lo := lo_in
	mut hi := hi_in
	inv_phi := 0.6180339887498949
	inv_phi2 := 0.3819660112501051
	mut c := lo + inv_phi2 * (hi - lo)
	mut d := lo + inv_phi * (hi - lo)
	mut sc, _, mut qc := vincenty_dist_and_grad(lon0_deg, lat0_deg, lon_edge_deg, c)!
	mut sd, _, mut qd := vincenty_dist_and_grad(lon0_deg, lat0_deg, lon_edge_deg, d)!
	mut best_x := c
	mut best_q := qc
	mut best_s := if sc < sd { sc } else { sd }
	if (maximize && qd > qc) || (!maximize && qd < qc) {
		best_x = d
		best_q = qd
	}
	for _ in 0 .. 55 {
		if hi - lo <= 1e-12 {
			break
		}
		choose_left := if maximize { qc > qd } else { qc < qd }
		if choose_left {
			hi = d
			d = c
			sd = sc
			qd = qc
			c = lo + inv_phi2 * (hi - lo)
			sc, _, qc = vincenty_dist_and_grad(lon0_deg, lat0_deg, lon_edge_deg, c)!
			if sc < best_s {
				best_s = sc
			}
			if (maximize && qc > best_q) || (!maximize && qc < best_q) {
				best_x = c
				best_q = qc
			}
		} else {
			lo = c
			c = d
			sc = sd
			qc = qd
			d = lo + inv_phi * (hi - lo)
			sd, _, qd = vincenty_dist_and_grad(lon0_deg, lat0_deg, lon_edge_deg, d)!
			if sd < best_s {
				best_s = sd
			}
			if (maximize && qd > best_q) || (!maximize && qd < best_q) {
				best_x = d
				best_q = qd
			}
		}
	}
	return best_x, best_q, best_s
}

fn push_meridian_node(mut arr [64]f64, count int, val f64, south f64, north f64) int {
	if val <= south || val >= north || count >= 63 {
		return count
	}
	arr[count] = val
	return count + 1
}

fn meridian_min_distance_raw(lon0_deg f64, lat0_deg f64, lon_edge_deg f64, south_deg f64, north_deg f64, model GeodesicModel) !f64 {
	d_south := geodesic_distance_raw(lon0_deg, lat0_deg, lon_edge_deg, south_deg, model)!
	mut best := d_south
	if south_deg == north_deg {
		return best
	}
	d_north := geodesic_distance_raw(lon0_deg, lat0_deg, lon_edge_deg, north_deg, model)!
	if d_north < best {
		best = d_north
	}
	if model == .mean_sphere_haversine {
		dlon_rad := shortest_lon_diff_deg(lon0_deg, lon_edge_deg) * deg_to_rad
		cos_dlon := math.cos(dlon_rad)
		if cos_dlon > 0.0 {
			lat0_rad := lat0_deg * deg_to_rad
			lat_star_deg := math.atan2(math.sin(lat0_rad), math.cos(lat0_rad) * cos_dlon) * rad_to_deg
			clamped := math.max(south_deg, math.min(north_deg, lat_star_deg))
			if clamped > south_deg && clamped < north_deg {
				d_mid := geodesic_distance_raw(lon0_deg, lat0_deg, lon_edge_deg, clamped, model)!
				if d_mid < best {
					best = d_mid
				}
			}
		}
		return best
	}
	// On the WGS 84 oblate spheroid, the first variation along meridian lon_edge_deg has exact sign
	// g(lat) = cos(U1)*sin(U2)*cos(lam) - sin(U1)*cos(U2) (Vincenty Eq. 21), and the normalized
	// derivative q(lat) = g(lat)/cos(U2) has at most one local maximum (lat < 0 when |lat0| small)
	// and one local minimum (lat > 0), occurring only in the quadrature strip |dlon| in (88.5, 91.5).
	// Partitioning at <= 5 deg plus {0, lat0, -lat0, -0.5*lat0} separates the turning points of q(lat),
	// so optimizing q(lat) on any same-sign quadrature sub-interval certifiably isolates even
	// arbitrarily close (min, max) stationary pairs before bisecting g = 0 to 1e-12 deg.
	span := north_deg - south_deg
	mut steps := int(math.ceil(span / 5.0))
	if steps < 4 {
		steps = 4
	}
	if steps > 36 {
		steps = 36
	}
	mut nodes := [64]f64{}
	mut n_nodes := 0
	nodes[0] = south_deg
	n_nodes = 1
	for i := 1; i < steps; i++ {
		nodes[n_nodes] = south_deg + span * f64(i) / f64(steps)
		n_nodes++
	}
	nodes[n_nodes] = north_deg
	n_nodes++
	n_nodes = push_meridian_node(mut nodes, n_nodes, 0.0, south_deg, north_deg)
	n_nodes = push_meridian_node(mut nodes, n_nodes, lat0_deg, south_deg, north_deg)
	n_nodes = push_meridian_node(mut nodes, n_nodes, -lat0_deg, south_deg, north_deg)
	n_nodes = push_meridian_node(mut nodes, n_nodes, -0.5 * lat0_deg, south_deg, north_deg)
	// Insertion sort nodes and deduplicate
	for i := 1; i < n_nodes; i++ {
		key := nodes[i]
		mut j := i - 1
		for j >= 0 && nodes[j] > key {
			nodes[j + 1] = nodes[j]
			j--
		}
		nodes[j + 1] = key
	}
	mut uniq := 1
	for i := 1; i < n_nodes; i++ {
		if nodes[i] > nodes[uniq - 1] {
			nodes[uniq] = nodes[i]
			uniq++
		}
	}
	mut grads := [64]f64{}
	for i := 0; i < uniq; i++ {
		di, gi, _ := vincenty_dist_and_grad(lon0_deg, lat0_deg, lon_edge_deg, nodes[i])!
		grads[i] = gi
		if di < best {
			best = di
		}
	}
	abs_dlon := math.abs(shortest_lon_diff_deg(lon0_deg, lon_edge_deg))
	in_quad := math.abs(abs_dlon - 90.0) < 1.5
	for i := 0; i + 1 < uniq; i++ {
		ga := grads[i]
		gb := grads[i + 1]
		if ga <= 0.0 && gb >= 0.0 {
			d_min := bisect_meridian_stationary_min(lon0_deg, lat0_deg, lon_edge_deg, nodes[i],
				nodes[i + 1])!
			if d_min < best {
				best = d_min
			}
		} else if in_quad && ga < 0.0 && gb < 0.0 {
			xp, qp, sp := golden_opt_meridian_q(lon0_deg, lat0_deg, lon_edge_deg, nodes[i],
				nodes[i + 1], true)!
			if sp < best {
				best = sp
			}
			if qp >= 0.0 {
				d_min := bisect_meridian_stationary_min(lon0_deg, lat0_deg, lon_edge_deg,
					nodes[i], xp)!
				if d_min < best {
					best = d_min
				}
			}
		} else if in_quad && ga > 0.0 && gb > 0.0 {
			xv, qv, sv := golden_opt_meridian_q(lon0_deg, lat0_deg, lon_edge_deg, nodes[i],
				nodes[i + 1], false)!
			if sv < best {
				best = sv
			}
			if qv <= 0.0 {
				d_min := bisect_meridian_stationary_min(lon0_deg, lat0_deg, lon_edge_deg, xv,
					nodes[i + 1])!
				if d_min < best {
					best = d_min
				}
			}
		}
	}
	return best
}

fn geodesic_distance_to_bounds_raw(lon0_deg f64, lat0_deg f64, b GeoBounds, model GeodesicModel) !f64 {
	// Point-in-box check (including pole longitude equivalence and antimeridian wrap)
	in_lon := if b.crosses_antimeridian() {
		lon_in_interval(lon0_deg, b.west_v, 180.0) || lon_in_interval(lon0_deg, -180.0, b.east_v)
	} else {
		lon_in_interval(lon0_deg, b.west_v, b.east_v)
	}
	if lat0_deg >= b.south_v && lat0_deg <= b.north_v {
		if lat0_deg == 90.0 || lat0_deg == -90.0 || in_lon {
			return 0.0
		}
	}
	// Fast path for degenerate point GeoBounds (single geodesic_distance call)
	if b.south_v == b.north_v && b.west_v == b.east_v {
		return geodesic_distance_raw(lon0_deg, lat0_deg, b.west_v, b.south_v, model)
	}
	// When lon0 lies inside the box's longitude span, axial symmetry guarantees the exact global
	// minimum lies on the closer parallel at lon = lon0 (no meridian edges needed).
	if in_lon {
		lat_c := if lat0_deg < b.south_v { b.south_v } else { b.north_v }
		return geodesic_distance_raw(lon0_deg, lat0_deg, lon0_deg, lat_c, model)
	}
	// When lon0 lies outside the box's longitude span, distance is strictly increasing in |dlon|
	// at fixed latitude, so only the nearer meridian (or both if equidistant) can attain the minimum.
	dw := math.abs(shortest_lon_diff_deg(lon0_deg, b.west_v))
	de := math.abs(shortest_lon_diff_deg(lon0_deg, b.east_v))
	if dw < de {
		return meridian_min_distance_raw(lon0_deg, lat0_deg, b.west_v, b.south_v, b.north_v,
			model)
	}
	if de < dw {
		return meridian_min_distance_raw(lon0_deg, lat0_deg, b.east_v, b.south_v, b.north_v,
			model)
	}
	mut best := meridian_min_distance_raw(lon0_deg, lat0_deg, b.west_v, b.south_v, b.north_v,
		model)!
	if b.east_v != b.west_v {
		d_e := meridian_min_distance_raw(lon0_deg, lat0_deg, b.east_v, b.south_v, b.north_v,
			model)!
		if d_e < best {
			best = d_e
		}
	}
	return best
}

// geodesic_distance_to_bounds computes the minimum geodesic surface distance in meters from
// geographic point to closed GeoBounds b under model (0.0 when point lies inside b; single
// geodesic_distance call when b is a degenerate point box; exact 4-edge minimum for general boxes).
// Fails closed on uninitialized inputs, CRS mismatch, unset model, or Vincenty non-convergence.
pub fn geodesic_distance_to_bounds(point GeoPoint, bounds GeoBounds, model GeodesicModel) !units.Quantity {
	if !point.is_valid() || !bounds.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geo point or bounds')
	}
	if !point.crs_val.equals(bounds.crs_val) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'point and bounds crs mismatch')
	}
	if model == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'geodesic model must not be unset')
	}
	lon0_deg := if point.crs_val.axis == .lon_lat { point.v0 } else { point.v1 }
	lat0_deg := if point.crs_val.axis == .lon_lat { point.v1 } else { point.v0 }
	d := geodesic_distance_to_bounds_raw(lon0_deg, lat0_deg, bounds, model)!
	return units.new_quantity(d, units.unit_meter())
}
