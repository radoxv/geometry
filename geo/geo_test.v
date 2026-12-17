module geo

import base.errors
import codec.json as cjson
import math
import os

fn make_test_limits(max_bytes u64, max_features int) GeoJsonLimits {
	return GeoJsonLimits{
		json_limits:             cjson.JsonLimits{
			max_bytes:        max_bytes
			max_depth:        16
			max_tokens:       1024
			max_string_bytes: 512
			max_members:      64
		}
		max_features:            max_features
		max_coords_per_geometry: 64
		max_rings_per_polygon:   8
		max_properties:          16
	}
}

fn test_geo_crs_presets_and_validation() {
	c84 := crs_wgs84_lon_lat()
	c4326 := crs_epsg4326()
	c3857 := crs_epsg3857()
	ecef := crs_wgs84_ecef()

	assert c84.is_valid()
	assert c84.axis_order() == .lon_lat
	assert c84.epsg_code() == 0
	assert c4326.axis_order() == .lat_lon
	assert c4326.epsg_code() == 4326
	assert c3857.axis_order() == .east_north
	assert c3857.epsg_code() == 3857
	assert ecef.axis_order() == .geocentric_xyz
	assert ecef.epsg_code() == 4978

	u1n := crs_utm(1, .north) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert u1n.epsg_code() == 32601
	u60s := crs_utm(60, .south) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert u60s.epsg_code() == 32760

	if _ := crs_utm(0, .north) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_crs
		errors.destroy_error(err)
	}
	if _ := crs_utm(61, .south) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_crs
		errors.destroy_error(err)
	}
	if _ := crs_utm(33, .unset) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_crs
		errors.destroy_error(err)
	}

	// Zero-value Crs fails closed
	zero_crs := Crs{}
	assert !zero_crs.is_valid()
	assert !zero_crs.equals(c84)
	if _ := new_geo_point(zero_crs, 0.0, 0.0) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_crs
		errors.destroy_error(err)
	}

	// 2D ECEF rejected; (0,0,0) ECEF rejected
	if _ := new_geo_point(ecef, 1.0, 2.0) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
	if _ := new_geo_point_3d(ecef, 0.0, 0.0, 0.0) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}

	// Local ENU from non-geographic CRS rejected
	utm_pt := new_geo_point(u1n, 500000.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := crs_local_enu(utm_pt) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_crs
		errors.destroy_error(err)
	}
}

fn test_geo_crs_golden_transforms_and_boundaries() {
	c84 := crs_wgs84_lon_lat()
	c4326 := crs_epsg4326()
	c3857 := crs_epsg3857()
	ecef := crs_wgs84_ecef()
	utm33n := crs_utm(33, .north) or {
		errors.destroy_error(err)
		assert false
		return
	}
	utm56s := crs_utm(56, .south) or {
		errors.destroy_error(err)
		assert false
		return
	}

	rome := new_geo_point_3d(c84, 12.4964, 41.9028, 100.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	// Bit-exact CRS84 <-> EPSG:4326
	rome_4326 := c84.transform(rome, c4326) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert rome_4326.c0() == 41.9028 && rome_4326.c1() == 12.4964 && rome_4326.c2() == 100.0
	rome_back := c4326.transform(rome_4326, c84) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert rome_back.c0() == 12.4964 && rome_back.c1() == 41.9028

	// Web Mercator golden + boundary
	rome_wm := c84.transform(rome, c3857) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(rome_wm.c0() - 1391092.885) < 0.002
	assert math.abs(rome_wm.c1() - 5146430.457) < 0.002

	pole_ok := new_geo_point(c84, 0.0, max_web_mercator_lat) or {
		errors.destroy_error(err)
		assert false
		return
	}
	_ = c84.transform(pole_ok, c3857) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pole_bad := new_geo_point(c84, 0.0, 85.0512) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := c84.transform(pole_bad, c3857) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}

	// UTM Kruger golden (Rome 33N, Sydney 56S)
	rome_utm := c84.transform(rome, utm33n) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(rome_utm.c0() - 292335.313) < 0.002
	assert math.abs(rome_utm.c1() - 4642015.500) < 0.002

	sydney := new_geo_point(c84, 151.2093, -33.8688) or {
		errors.destroy_error(err)
		assert false
		return
	}
	syd_utm := c84.transform(sydney, utm56s) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(syd_utm.c0() - 334368.634) < 0.002
	assert math.abs(syd_utm.c1() - 6250948.345) < 0.002

	// ECEF golden + Local ENU origin
	rome_ecef := c84.transform(rome, ecef) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(rome_ecef.c0() - 4641659.650) < 0.002
	assert math.abs(rome_ecef.c1() - 1028725.196) < 0.002
	assert math.abs(rome_ecef.c2() - 4237641.336) < 0.002

	enu := crs_local_enu(rome) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert enu.epsg_code() == 0
	rome_enu := c84.transform(rome, enu) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(rome_enu.c0()) < 1e-8 && math.abs(rome_enu.c1()) < 1e-8
		&& math.abs(rome_enu.c2()) < 1e-8

	// CRS mismatch
	if _ := c4326.transform(rome, c84) {
		assert false
	} else {
		assert errors.code_of(err) == err_crs_mismatch
		errors.destroy_error(err)
	}
}

fn test_geo_geodesics_and_bearings() {
	c84 := crs_wgs84_lon_lat()
	eq := new_geo_point(c84, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	np := new_geo_point(c84, 0.0, 90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	rome := new_geo_point(c84, 12.4964, 41.9028) or {
		errors.destroy_error(err)
		assert false
		return
	}
	paris := new_geo_point(c84, 2.3522, 48.8566) or {
		errors.destroy_error(err)
		assert false
		return
	}

	d_merid := geodesic_distance(eq, np, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(d_merid.value() - 10001965.729) < 0.01

	d_ell := geodesic_distance(rome, paris, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(d_ell.value() - 1106600.877) < 0.01

	d_sph := geodesic_distance(rome, paris, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(d_sph.value() - 1105281.675) < 0.01

	// Bearings: North, East, South
	p_n := new_geo_point(c84, 0.0, 10.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p_e := new_geo_point(c84, 10.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p_s := new_geo_point(c84, 0.0, -10.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_n := initial_bearing_rad(eq, p_n, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_e := initial_bearing_rad(eq, p_e, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_s := initial_bearing_rad(eq, p_s, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(b_n) < 1e-12
	assert math.abs(b_e - math.pi * 0.5) < 1e-12
	assert math.abs(b_s - math.pi) < 1e-12

	// Coincident bearing rejected
	if _ := initial_bearing_rad(eq, eq, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}

	// Near-antipodal Vincenty non-convergence fails closed with err_convergence
	anti := new_geo_point(c84, 179.99999, 0.00001) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := geodesic_distance(eq, anti, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_convergence
		errors.destroy_error(err)
	}
}

fn test_geo_bounds_antimeridian_and_seam() {
	c84 := crs_wgs84_lon_lat()
	c4326 := crs_epsg4326()

	wrap := new_geo_bounds(c84, -20.0, 20.0, 170.0, -170.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert wrap.crosses_antimeridian()
	p_neg180 := new_geo_point(c84, -180.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p_pos180 := new_geo_point(c84, 180.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert wrap.contains(p_neg180) or {
		errors.destroy_error(err)
		false
	}
	assert wrap.contains(p_pos180) or {
		errors.destroy_error(err)
		false
	}

	// +-180 seam equivalence between non-wrapping [170, 180] and [-180, -170]
	b_east := new_geo_bounds(c84, -10.0, 10.0, 170.0, 180.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_west := new_geo_bounds(c84, -10.0, 10.0, -180.0, -170.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert b_east.contains(p_neg180) or {
		errors.destroy_error(err)
		false
	}
	assert b_west.contains(p_pos180) or {
		errors.destroy_error(err)
		false
	}
	assert b_east.intersects(b_west) or {
		errors.destroy_error(err)
		false
	}

	// Zero-width meridian slice & EPSG:4326 asymmetric axis order
	slice_4326 := new_geo_bounds(c4326, 40.0, 45.0, 12.0, 12.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pt_4326 := new_geo_point(c4326, 42.0, 12.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert slice_4326.contains(pt_4326) or {
		errors.destroy_error(err)
		false
	}
	if _ := slice_4326.contains(p_neg180) {
		assert false
	} else {
		assert errors.code_of(err) == err_crs_mismatch
		errors.destroy_error(err)
	}
}

fn test_geo_geojson_builders_parse_read_and_encode() {
	c84 := crs_wgs84_lon_lat()
	lim := make_test_limits(4096, 16)

	// Builders & idempotent destroy()
	pt := new_geo_point_3d(c84, 12.4964, 41.9028, 50.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut g_pt := new_geo_point_geometry(pt) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut prop_s := new_property_string('city', 'Rome') or {
		g_pt.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	mut prop_i := new_property_i64('pop', 2800000) or {
		g_pt.destroy()
		prop_s.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	mut prop_f := new_property_f64('area', 1285.3) or {
		g_pt.destroy()
		prop_s.destroy()
		prop_i.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	mut prop_b := new_property_bool('capital', true) or {
		g_pt.destroy()
		prop_s.destroy()
		prop_i.destroy()
		prop_f.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	props_arr := [prop_s, prop_i, prop_f, prop_b]
	mut feat := new_feature('rome-1', true, &g_pt, props_arr) or {
		unsafe { props_arr.free() }
		g_pt.destroy()
		prop_s.destroy()
		prop_i.destroy()
		prop_f.destroy()
		prop_b.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	unsafe { props_arr.free() }
	g_pt.destroy()
	prop_s.destroy()
	prop_i.destroy()
	prop_f.destroy()
	prop_b.destroy()

	feats_arr := [feat]
	mut fc := new_feature_collection(feats_arr) or {
		unsafe { feats_arr.free() }
		feat.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	unsafe { feats_arr.free() }
	feat.destroy()
	assert fc.len() == 1
	fc.destroy()
	fc.destroy() // idempotent

	// Single Feature normalized to 1-feature FeatureCollection + MultiPoint
	single_raw := '{"type":"Feature","id":"mp1","geometry":{"type":"MultiPoint","coordinates":[[0,0],[1,1]]},"properties":{"ok":true,"n":null,"r":1.5}}'.bytes()
	defer {
		unsafe { single_raw.free() }
	}
	mut fc_single := parse_geojson(single_raw, lim, .reject) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		fc_single.destroy()
	}
	assert fc_single.len() == 1
	f0 := fc_single.feature_at(0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert f0.has_id() && f0.id() == 'mp1'
	assert f0.geometry().kind() == .multi_point
	assert f0.property_count() == 3

	// Unsupported forms fail closed with err_invalid_geojson
	bad_cases := [
		'{"type":"Feature","geometry":null,"properties":{}}',
		'{"type":"Feature","id":123,"geometry":{"type":"Point","coordinates":[0,0]},"properties":{}}',
		'{"type":"Feature","geometry":{"type":"MultiPolygon","coordinates":[]},"properties":{}}',
		'{"type":"Feature","geometry":{"type":"Point","coordinates":[0,0]},"properties":{"nested":{"a":1}}}',
		'{"type":"Feature","crs":{"type":"name"},"geometry":{"type":"Point","coordinates":[0,0]},"properties":{}}',
	]
	defer {
		unsafe { (&array(&bad_cases)).free() }
	}
	for i := 0; i < bad_cases.len; i++ {
		b_raw := bad_cases[i].bytes()
		if mut bad_fc := parse_geojson(b_raw, lim, .reject) {
			bad_fc.destroy()
			unsafe { b_raw.free() }
			assert false
		} else {
			assert errors.code_of(err) == err_invalid_geojson
			errors.destroy_error(err)
			unsafe { b_raw.free() }
		}
	}

	// read_geojson exact limit vs max_bytes + 1
	tmp_dir := os.temp_dir()
	tmp_path := '${tmp_dir}/geometry_geo_test_${os.getpid()}.geojson'
	defer {
		unsafe {
			tmp_dir.free()
			tmp_path.free()
		}
	}
	payload := '{"type":"Feature","geometry":{"type":"Point","coordinates":[12.4964,41.9028]},"properties":{}}'
	os.write_file(tmp_path, payload) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		os.rm(tmp_path) or { errors.destroy_error(err) }
	}
	exact_lim := make_test_limits(u64(payload.len), 4)
	mut fc_exact := read_geojson(tmp_path, exact_lim, .reject) or {
		errors.destroy_error(err)
		assert false
		return
	}
	fc_exact.destroy()

	short_lim := make_test_limits(u64(payload.len - 1), 4)
	if mut fc_over := read_geojson(tmp_path, short_lim, .reject) {
		fc_over.destroy()
		assert false
	} else {
		assert errors.code_of(err) == err_limit_exceeded
		errors.destroy_error(err)
	}
}

fn test_geo_spatial_index_dynamic_bulk_and_errors() {
	c84 := crs_wgs84_lon_lat()
	c4326 := crs_epsg4326()

	// Hilbert bounds checks
	if _ := hilbert2(0, 0, 0) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_config
		errors.destroy_error(err)
	}
	if _ := hilbert2(16, 0, 4) {
		assert false
	} else {
		assert errors.code_of(err) == err_out_of_bounds
		errors.destroy_error(err)
	}

	cfg := SpatialIndexConfig{
		crs:         c84
		max_entries: 4
		max_items:   8
		order:       .morton
	}
	mut idx := new_spatial_index[int](cfg) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx.destroy()
	}

	b_wrap := new_geo_bounds(c84, -10.0, 10.0, 170.0, -170.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	idx.insert(b_wrap, 7) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert idx.len() == 1

	// Query wrapping across antimeridian hits wrapped item once (deduplicated)
	q_wrap := new_geo_bounds(c84, -5.0, 5.0, 175.0, -175.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	cnt := idx.count_query(q_wrap) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert cnt == 1

	mut dst := []SpatialIndexHit[int]{len: 4}
	defer {
		unsafe { dst.free() }
	}
	n := idx.query_into(q_wrap, mut dst) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert n == 1 && dst[0].item == 7

	// Undersized sentinel-filled dst leaves dst untouched
	b_extra := new_geo_bounds(c84, -2.0, 2.0, 176.0, 179.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	idx.insert(b_extra, 8) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut small_dst := []SpatialIndexHit[int]{len: 1, init: SpatialIndexHit[int]{
		item: 999
	}}
	defer {
		unsafe { small_dst.free() }
	}
	if _ := idx.query_into(q_wrap, mut small_dst) {
		assert false
	} else {
		assert errors.code_of(err) == err_buffer_too_small
		errors.destroy_error(err)
	}
	assert small_dst[0].item == 999

	// CRS mismatch
	q_4326 := new_geo_bounds(c4326, -5.0, 5.0, 175.0, -175.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := idx.query_into(q_4326, mut dst) {
		assert false
	} else {
		assert errors.code_of(err) == err_crs_mismatch
		errors.destroy_error(err)
	}

	idx.clear()
	assert idx.len() == 0
}

fn test_geo_phase4_regressions() {
	c84 := crs_wgs84_lon_lat()
	c3857 := crs_epsg3857()
	ecef := crs_wgs84_ecef()

	// 1. 7-point sequential SpatialIndex insert (max_entries=4, lat=0, lon=0..6) finds item #7 + verify_invariants()
	cfg7 := SpatialIndexConfig{
		crs:         c84
		max_entries: 4
		max_items:   8
		order:       .hilbert
	}
	mut idx7 := new_spatial_index[int](cfg7) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx7.destroy()
	}
	for i := 0; i < 7; i++ {
		b := new_geo_bounds(c84, 0.0, 0.0, f64(i), f64(i)) or {
			errors.destroy_error(err)
			assert false
			return
		}
		idx7.insert(b, i) or {
			errors.destroy_error(err)
			assert false
			return
		}
		idx7.verify_invariants() or {
			errors.destroy_error(err)
			assert false
			return
		}
	}
	q6 := new_geo_bounds(c84, -0.5, 0.5, 5.5, 6.5) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut dst7 := []SpatialIndexHit[int]{len: 8}
	defer {
		unsafe { dst7.free() }
	}
	n7 := idx7.query_into(q6, mut dst7) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert n7 == 1 && dst7[0].item == 6

	// Large max_items does not over-reserve upfront
	mut big_idx := new_spatial_index[int](SpatialIndexConfig{
		crs:         c84
		max_entries: 16
		max_items:   1_000_000
		order:       .hilbert
	}) or {
		errors.destroy_error(err)
		assert false
		return
	}
	big_idx.destroy()

	// 2. Web Mercator exact +-180 and +-max_web_mercator_lat round-trip
	wm_lons := [-180.0, 180.0]!
	wm_lats := [-max_web_mercator_lat, max_web_mercator_lat]!
	for li := 0; li < 2; li++ {
		for lj := 0; lj < 2; lj++ {
			p := new_geo_point(c84, wm_lons[li], wm_lats[lj]) or {
				errors.destroy_error(err)
				assert false
				return
			}
			wm := c84.transform(p, c3857) or {
				errors.destroy_error(err)
				assert false
				return
			}
			back := c3857.transform(wm, c84) or {
				errors.destroy_error(err)
				assert false
				return
			}
			wm2 := c84.transform(back, c3857) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert math.abs(back.c0() - wm_lons[li]) < 1e-11
			assert math.abs(back.c1() - wm_lats[lj]) < 1e-11
			assert math.abs(wm2.c0() - wm.c0()) < 1e-6
		}
	}

	// 3. Polar ECEF (0.001, 0.0, wgs84_b) inverse height |h| < 1e-6 m
	polar_ecef := new_geo_point_3d(ecef, 0.001, 0.0, wgs84_b) or {
		errors.destroy_error(err)
		assert false
		return
	}
	polar_geo := ecef.transform(polar_ecef, c84) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(polar_geo.c2()) < 1e-6

	// 4. Pole equivalence and exact antipode bearing rejection (both models)
	np1 := new_geo_point(c84, 0.0, 90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	np2 := new_geo_point(c84, 45.0, 90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := initial_bearing_rad(np1, np2, .mean_sphere_haversine) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
	ap1 := new_geo_point(c84, 0.0, 10.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	ap2 := new_geo_point(c84, 180.0, -10.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	models := [GeodesicModel.wgs84_ellipsoid, GeodesicModel.mean_sphere_haversine]!
	for m in models {
		if _ := initial_bearing_rad(ap1, ap2, m) {
			assert false
		} else {
			assert errors.code_of(err) == err_convergence
			errors.destroy_error(err)
		}
	}

	// 5. UTM |dlon| > 45 deg rejected
	utm33n := crs_utm(33, .north) or {
		errors.destroy_error(err)
		assert false
		return
	}
	far_pt := new_geo_point(c84, 65.0, 45.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := c84.transform(far_pt, utm33n) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}

	// 6. read_geojson on nonexistent path under LSan (0 leaks)
	lim := make_test_limits(4096, 8)
	if mut fc_missing := read_geojson('/nonexistent_path_geometry_geo_test_12345.geojson', lim,
		.reject)
	{
		fc_missing.destroy()
		assert false
	} else {
		assert errors.code_of(err) == err_io
		errors.destroy_error(err)
	}

	// 7. new_geo_multi_point_geometry, duplicate property keys, 6-element bbox, max_members=1, reversed polygon offsets
	p0 := new_geo_point(c84, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p1 := new_geo_point(c84, 1.0, 1.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mp_pts := [p0, p1]
	mut g_mp := new_geo_multi_point_geometry(mp_pts) or {
		unsafe { mp_pts.free() }
		errors.destroy_error(err)
		assert false
		return
	}
	unsafe { mp_pts.free() }
	assert g_mp.kind() == .multi_point && g_mp.coord_count() == 2

	mut d1 := new_property_i64('dup', 1) or {
		g_mp.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	mut d2 := new_property_i64('dup', 2) or {
		d1.destroy()
		g_mp.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	dup_props := [d1, d2]
	if mut f_dup := new_feature('', false, &g_mp, dup_props) {
		f_dup.destroy()
		unsafe { dup_props.free() }
		d1.destroy()
		d2.destroy()
		g_mp.destroy()
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_geojson
		errors.destroy_error(err)
	}
	unsafe { dup_props.free() }
	d1.destroy()
	d2.destroy()

	// Encode with max_members = 1 fails closed and leaves sentinel dst untouched
	empty_props := []FeatureProperty{}
	mut f_ok := new_feature('id1', true, &g_mp, empty_props) or {
		g_mp.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	g_mp.destroy()
	feats_ok := [f_ok]
	mut fc_ok := new_feature_collection(feats_ok) or {
		unsafe { feats_ok.free() }
		f_ok.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	unsafe { feats_ok.free() }
	f_ok.destroy()
	defer {
		fc_ok.destroy()
	}
	lim_m1 := GeoJsonLimits{
		json_limits:             cjson.JsonLimits{
			max_bytes:        4096
			max_depth:        16
			max_tokens:       1024
			max_string_bytes: 512
			max_members:      1
		}
		max_features:            16
		max_coords_per_geometry: 64
		max_rings_per_polygon:   8
		max_properties:          16
	}
	mut sentinel_dst := []u8{len: 64, init: u8(0xAA)}
	defer {
		unsafe { sentinel_dst.free() }
	}
	if _ := encode_geojson_into(&fc_ok, mut sentinel_dst, lim_m1, .minimal) {
		assert false
	} else {
		assert errors.code_of(err) == err_limit_exceeded
		errors.destroy_error(err)
	}
	for b in sentinel_dst {
		assert b == u8(0xAA)
	}

	// 6-element bbox rejected
	bbox6_raw := '{"type":"Feature","bbox":[0,0,0,1,1,1],"geometry":{"type":"Point","coordinates":[0,0]},"properties":{}}'.bytes()
	defer {
		unsafe { bbox6_raw.free() }
	}
	if mut fc_b6 := parse_geojson(bbox6_raw, lim, .reject) {
		fc_b6.destroy()
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_geojson
		errors.destroy_error(err)
	}

	// Reversed polygon ring_offsets rejected safely without OOB
	poly_pts := [p0, p1, p0, p0]
	rev_offsets := [0, 3, 1, 4]
	if mut g_rev := new_geo_polygon_geometry(poly_pts, rev_offsets) {
		g_rev.destroy()
		unsafe {
			poly_pts.free()
			rev_offsets.free()
		}
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_geojson
		errors.destroy_error(err)
	}
	unsafe {
		poly_pts.free()
		rev_offsets.free()
	}
}

fn assert_geo_bounds_contains(b GeoBounds, p GeoPoint) {
	in_pf := b.contains(p) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert in_pf
}

fn test_geodesic_radius_bounds_and_spatial_index_query() {
	c84 := crs_wgs84_lon_lat()
	c4326 := crs_epsg4326()
	c3857 := crs_epsg3857()

	// 1. Fail-closed checks for geodesic_radius_bounds
	if _ := geodesic_radius_bounds(GeoPoint{}, 1000.0, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_uninitialized
		errors.destroy_error(err)
	}
	wm_pt := new_geo_point(c3857, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := geodesic_radius_bounds(wm_pt, 1000.0, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_crs
		errors.destroy_error(err)
	}
	eq := new_geo_point(c84, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := geodesic_radius_bounds(eq, 1000.0, .unset) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_config
		errors.destroy_error(err)
	}
	if _ := geodesic_radius_bounds(eq, -1.0, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
	if _ := geodesic_radius_bounds(eq, math.nan(), .mean_sphere_haversine) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}

	// 2. Equator N-S boundary M(0) = b^2/a < b:
	//    100,000 m due north on WGS 84 reaches lat ~= 0.904368722 deg (> 100000/b ~= 0.901337 deg).
	eq_north := new_geo_point(c84, 0.0, 0.904368722) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_eq_n := geodesic_distance(eq, eq_north, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_eq_n.value() <= 100000.0
	pf_eq := geodesic_radius_bounds(eq, 100000.0, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert_geo_bounds_contains(pf_eq, eq_north)

	// 3. Zero-radius at North Pole covers all longitudes [-180, 180] and matches coincident poles
	np_a := new_geo_point(c84, 0.0, 90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	np_b := new_geo_point(c84, 137.5, 90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_poles := geodesic_distance(np_a, np_b, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_poles.value() == 0.0
	pf_np0 := geodesic_radius_bounds(np_a, 0.0, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert pf_np0.west() == -180.0 && pf_np0.east() == 180.0 && pf_np0.south() == 90.0

	// 4. Antimeridian wrap + poles + EPSG:4326 axis order + non-point GeoBounds meridian minimum
	b_eq_n := new_geo_bounds(c84, 0.904368722, 0.904368722, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_am_w := new_geo_bounds(c84, 0.0, 0.0, 179.9, 179.9) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_am_e := new_geo_bounds(c84, 0.0, 0.0, -179.9, -179.9) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_wrap_box := new_geo_bounds(c84, -1.0, 1.0, 179.8, -179.8) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_np := new_geo_bounds(c84, 90.0, 90.0, 137.5, 137.5) or {
		errors.destroy_error(err)
		assert false
		return
	}
	items := [
		SpatialIndexItem[int]{
			bounds: b_eq_n
			item:   10
		},
		SpatialIndexItem[int]{
			bounds: b_am_w
			item:   20
		},
		SpatialIndexItem[int]{
			bounds: b_am_e
			item:   30
		},
		SpatialIndexItem[int]{
			bounds: b_wrap_box
			item:   40
		},
		SpatialIndexItem[int]{
			bounds: b_np
			item:   50
		},
	]
	defer {
		unsafe { items.free() }
	}
	cfg := SpatialIndexConfig{
		crs:         c84
		max_entries: 4
		max_items:   16
		order:       .hilbert
	}
	mut idx := bulk_load_spatial_index[int](cfg, items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx.destroy()
	}

	mut dst := []GeoRadiusHit[int]{len: 8}
	defer {
		unsafe { dst.free() }
	}
	// Equator 100 km radius finds item 10
	n_eq := idx.query_radius_into(eq, 100000.0, .wgs84_ellipsoid, mut dst) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert n_eq == 1 && dst[0].item == 10 && dst[0].distance_m <= 100000.0

	// Antimeridian 50 km radius around (179.9, 0.0) finds wrap box (dist 0), self (dist 0), and -179.9 (~22.26 km)
	am_center := new_geo_point(c84, 179.9, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	n_am := idx.query_radius_into(am_center, 50000.0, .wgs84_ellipsoid, mut dst) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert n_am == 3
	assert dst[0].distance_m == 0.0 && dst[1].distance_m == 0.0
	assert dst[0].item == 20 && dst[1].item == 40 && dst[2].item == 30
	assert dst[2].distance_m > 22000.0 && dst[2].distance_m < 22500.0

	// Zero-radius at North Pole (0, 90) finds item 50 at (137.5, 90)
	n_np := idx.query_radius_into(np_a, 0.0, .wgs84_ellipsoid, mut dst) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert n_np == 1 && dst[0].item == 50 && dst[0].distance_m == 0.0

	// CRS mismatch rejected
	p4326 := new_geo_point(c4326, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := idx.count_radius(p4326, 1000.0, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_crs_mismatch
		errors.destroy_error(err)
	}

	// Undersized dst fails atomically leaving sentinel untouched
	sentinel := GeoRadiusHit[int]{
		distance_m: -777.0
		item:       -77
	}
	mut small_dst := [sentinel]
	defer {
		unsafe { small_dst.free() }
	}
	if _ := idx.query_radius_into(am_center, 50000.0, .wgs84_ellipsoid, mut small_dst) {
		assert false
	} else {
		assert errors.code_of(err) == err_buffer_too_small
		errors.destroy_error(err)
	}
	assert small_dst[0].item == -77 && small_dst[0].distance_m == -777.0

	// 5. Vincenty antipodal err_convergence fails closed and leaves dst untouched
	b_near := new_geo_bounds(c84, 0.0, 0.0, 0.01, 0.01) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_anti := new_geo_bounds(c84, 0.0, 0.0, 180.0, 180.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	anti_items := [
		SpatialIndexItem[int]{
			bounds: b_near
			item:   1
		},
		SpatialIndexItem[int]{
			bounds: b_anti
			item:   2
		},
	]
	defer {
		unsafe { anti_items.free() }
	}
	mut anti_idx := bulk_load_spatial_index[int](cfg, anti_items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		anti_idx.destroy()
	}
	mut anti_dst := [sentinel, sentinel]
	defer {
		unsafe { anti_dst.free() }
	}
	if _ := anti_idx.query_radius_into(eq, 25000000.0, .wgs84_ellipsoid, mut anti_dst) {
		assert false
	} else {
		assert errors.code_of(err) == err_convergence
		errors.destroy_error(err)
	}
	assert anti_dst[0].item == -77 && anti_dst[1].item == -77

	// 6. Non-point GeoBounds meridian interior minimum (closer than south corner)
	mid_box := new_geo_bounds(c84, 46.0, 55.0, 30.0, 40.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	c_mid := new_geo_point(c84, 0.0, 45.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	corner := new_geo_point(c84, 30.0, 46.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	models := [GeodesicModel.mean_sphere_haversine, GeodesicModel.wgs84_ellipsoid]!
	for mod in models {
		d_box := geodesic_distance_to_bounds(c_mid, mid_box, mod) or {
			errors.destroy_error(err)
			assert false
			return
		}
		d_cor := geodesic_distance(c_mid, corner, mod) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert d_box.value() < d_cor.value() - 1000.0
	}
}

fn test_geodesic_radius_review_regressions() {
	c84 := crs_wgs84_lon_lat()
	cfg := SpatialIndexConfig{
		crs:         c84
		max_entries: 4
		max_items:   8
		order:       .hilbert
	}

	// 1. Near-quarter-circumference spherical prefilter (sin_ratio -> 1): zero false negatives.
	eq := new_geo_point(c84, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pt_q := new_geo_point(c84, 89.99999925, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	rad_q := 10007557.150936864
	d_q := geodesic_distance(eq, pt_q, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_q.value() <= rad_q
	pf_q := geodesic_radius_bounds(eq, rad_q, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert_geo_bounds_contains(pf_q, pt_q)

	// 2. Bimodal WGS 84 meridian minimum (center=(0,0), lon=89.9, lat in [-90,90]):
	//    minimum is at lat ~= +-70.7 deg (~10,000,119.7 m < 10,001,000 m), NOT equator/poles.
	merid_box := new_geo_bounds(c84, -90.0, 90.0, 89.9, 89.9) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_merid := geodesic_distance_to_bounds(eq, merid_box, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	witness60 := new_geo_point(c84, 89.9, 60.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_w60 := geodesic_distance(eq, witness60, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_merid.value() < d_w60.value() && d_merid.value() < 10000200.0
	m_items := [
		SpatialIndexItem[int]{
			bounds: merid_box
			item:   1
		},
	]
	defer {
		unsafe { m_items.free() }
	}
	mut idx_m := bulk_load_spatial_index[int](cfg, m_items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx_m.destroy()
	}
	cnt_m := idx_m.count_radius(eq, 10001000.0, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert cnt_m == 1

	// 3. Large item box with irrelevant far antipodal meridian must NOT fail with err_convergence.
	wide_box := new_geo_bounds(c84, 0.0, 10.0, -10.0, 169.5) or {
		errors.destroy_error(err)
		assert false
		return
	}
	w_items := [
		SpatialIndexItem[int]{
			bounds: wide_box
			item:   42
		},
	]
	defer {
		unsafe { w_items.free() }
	}
	mut idx_w := bulk_load_spatial_index[int](cfg, w_items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx_w.destroy()
	}
	c_near_west := new_geo_point(c84, -10.5, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	cnt_w := idx_w.count_radius(c_near_west, 100000.0, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert cnt_w == 1

	// 4. Zero-radius radian aliasing (29.0 vs 29.0 + 1 ULP): distinct degrees have distance > 0
	//    and prefilter agrees with linear scan.
	p29a := new_geo_point(c84, 29.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p29b := new_geo_point(c84, 29.000000000000004, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d29_sph := geodesic_distance(p29a, p29b, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d29_ell := geodesic_distance(p29a, p29b, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d29_sph.value() > 0.0 && d29_ell.value() > 0.0

	// 5. Near-antipodal spherical distance preserves millimeter resolution below pi*R.
	near_anti := new_geo_point(c84, 179.9999995, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_na := geodesic_distance(eq, near_anti, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	half_circ := math.pi * mean_earth_radius_m
	assert d_na.value() < half_circ - 0.05 && d_na.value() > half_circ - 0.06

	// 6. Antimeridian ULP aliasing (-180 vs 179.99999999999997) and latitude ULP aliasing (29 vs 29+1 ULP):
	//    both must return strictly positive distance under both models (no zero collapse or false err_convergence).
	am_m180 := new_geo_point(c84, -180.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	am_near := new_geo_point(c84, 179.99999999999997, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_am_sph := geodesic_distance(am_m180, am_near, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_am_ell := geodesic_distance(am_m180, am_near, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_am_sph.value() > 0.0 && d_am_ell.value() > 0.0
	lat29a := new_geo_point(c84, 0.0, 29.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	lat29b := new_geo_point(c84, 0.0, 29.000000000000004) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_lat_sph := geodesic_distance(lat29a, lat29b, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_lat_ell := geodesic_distance(lat29a, lat29b, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_lat_sph.value() > 0.0 && d_lat_ell.value() > 0.0

	// 7. Near-quadrature asymmetric and bimodal WGS 84 meridians (exact derivative bisection
	//    isolates all stationary minima, including both basins around the equator).
	b_q1 := new_geo_bounds(c84, -24.0, 10.0, 89.705, 89.705) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_q1 := geodesic_distance_to_bounds(eq, b_q1, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	w_q1 := new_geo_point(c84, 89.705, -12.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	dw_q1 := geodesic_distance(eq, w_q1, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_q1.value() <= dw_q1.value() + 1e-6 && d_q1.value() < 9985907.0

	c_q2 := new_geo_point(c84, 0.0, -0.00002) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_q2 := new_geo_bounds(c84, -29.0, 21.0, 89.6998, 89.6998) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_q2 := geodesic_distance_to_bounds(c_q2, b_q2, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	w_q2 := new_geo_point(c84, 89.6998, -6.2) or {
		errors.destroy_error(err)
		assert false
		return
	}
	dw_q2 := geodesic_distance(c_q2, w_q2, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_q2.value() <= dw_q2.value() + 1e-6 && d_q2.value() < 9985335.6

	q_items := [
		SpatialIndexItem[int]{
			bounds: b_q1
			item:   101
		},
		SpatialIndexItem[int]{
			bounds: b_q2
			item:   102
		},
	]
	defer {
		unsafe { q_items.free() }
	}
	mut idx_q := bulk_load_spatial_index[int](cfg, q_items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx_q.destroy()
	}
	c_idx_q1 := idx_q.count_radius(eq, 9985907.0, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	c_idx_q2 := idx_q.count_radius(c_q2, 9985335.6, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert c_idx_q1 == 2 && c_idx_q2 == 1

	// 8. Two stationary points inside one 5-degree grid interval (center=(0, 0.0167711),
	//    bounds=[-45, -20] x [89.7619753, 89.7619753], radius=9992524.05 m):
	//    q(lat) golden-section isolates the hidden minimum at -24.5 deg (9992524.027655 m).
	c_q3 := new_geo_point(c84, 0.0, 0.0167711) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_q3 := new_geo_bounds(c84, -45.0, -20.0, 89.7619753, 89.7619753) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_q3 := geodesic_distance_to_bounds(c_q3, b_q3, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	w_q3 := new_geo_point(c84, 89.7619753, -24.5) or {
		errors.destroy_error(err)
		assert false
		return
	}
	dw_q3 := geodesic_distance(c_q3, w_q3, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_q3.value() <= dw_q3.value() + 1e-6 && d_q3.value() < 9992524.05
	q3_items := [
		SpatialIndexItem[int]{
			bounds: b_q3
			item:   103
		},
	]
	defer {
		unsafe { q3_items.free() }
	}
	mut idx_q3 := bulk_load_spatial_index[int](cfg, q3_items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		idx_q3.destroy()
	}
	c_idx_q3 := idx_q3.count_radius(c_q3, 9992524.05, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert c_idx_q3 == 1
}

fn test_hardening_utm_domain_and_bearing_sub_ulp() {
	c84 := crs_wgs84_lon_lat()
	utm33n := crs_utm(33, .north) or {
		errors.destroy_error(err)
		assert false
		return
	}
	utm33s := crs_utm(33, .south) or {
		errors.destroy_error(err)
		assert false
		return
	}

	// 1. Out-of-domain UTM coordinates must fail closed with err_invalid_coords rather than
	//    diverging in the 4th-order Kruger series or wrapping past the poles.
	bad_e := new_geo_point(utm33n, 1e8, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := utm33n.transform(bad_e, c84) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
	bad_n := new_geo_point(utm33n, 500000.0, 20000000.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := utm33n.transform(bad_n, c84) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
	bad_s := new_geo_point(utm33s, 500000.0, -5000000.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := utm33s.transform(bad_s, c84) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
	// Just outside forward domain (|lat| >= 89.9 or |dlon| > 45) must also fail closed.
	near_bad_utm := [
		new_geo_point(utm33n, 500000.0, 9990000.0) or {
			errors.destroy_error(err)
			assert false
			return
		},
		new_geo_point(utm33n, 500000.0, 9986900.0) or {
			errors.destroy_error(err)
			assert false
			return
		},
		new_geo_point(utm33n, 6150000.0, 0.0) or {
			errors.destroy_error(err)
			assert false
			return
		},
	]!
	for nb in near_bad_utm {
		if _ := utm33n.transform(nb, c84) {
			assert false
		} else {
			assert errors.code_of(err) == err_invalid_coords
			errors.destroy_error(err)
		}
	}
	// Extreme valid forward boundary (|lat| < 89.9, |dlon| <= 45) must round-trip within 1e-8 deg
	// and every accepted inverse point must reproject back cleanly into the same UTM CRS.
	valid_lats := [math.nextafter(-89.9, 0.0), -89.899, 0.0, 89.899, math.nextafter(89.9, 0.0)]!
	valid_dlons := [-45.0, 0.0, 45.0]!
	for lat in valid_lats {
		for dlon in valid_dlons {
			pt := new_geo_point(c84, 15.0 + dlon, lat) or {
				errors.destroy_error(err)
				assert false
				return
			}
			utm_crs := if lat >= 0.0 { utm33n } else { utm33s }
			fwd := c84.transform(pt, utm_crs) or {
				errors.destroy_error(err)
				assert false
				return
			}
			inv := utm_crs.transform(fwd, c84) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert math.abs(inv.c1() - lat) < 1e-8
			assert math.abs(inv.c0() - (15.0 + dlon)) < 1e-8
			reproj := c84.transform(inv, utm_crs) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert math.abs(reproj.c0() - fwd.c0()) < 1e-4
			assert math.abs(reproj.c1() - fwd.c1()) < 1e-4
		}
	}

	// 2. Vincenty short-baseline accuracy: (0, 0) -> (1e-9 deg, 0) must not stop on stale iterate.
	eq0 := new_geo_point(c84, 0.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	eq_tiny := new_geo_point(c84, 1e-9, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_tiny := geodesic_distance(eq0, eq_tiny, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	expected_tiny := wgs84_a * (1e-9 * deg_to_rad)
	assert math.abs(d_tiny.value() - expected_tiny) < 1e-12

	// 3. initial_bearing_rad must not collapse 1-ULP degree separations, +-180 seam separations,
	//    minimum subnormal degree steps, or exact polar azimuths, and must never return -0.0.
	p_a := new_geo_point(c84, 0.0, 29.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p_b := new_geo_point(c84, 0.0, math.nextafter(29.0, 30.0)) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_ab := geodesic_distance(p_a, p_b, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_ab.value() > 0.0
	brg_ell := initial_bearing_rad(p_a, p_b, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	brg_sph := initial_bearing_rad(p_a, p_b, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert brg_ell == 0.0 && brg_sph == 0.0
	brg_south := initial_bearing_rad(p_b, p_a, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(brg_south - math.pi) < 1e-12

	// Seam-adjacent pair across +-180 degrees: (-180, 0) -> (nextafter(180, 0), 0) goes due West (3*pi/2).
	s_w := new_geo_point(c84, -180.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	s_e := new_geo_point(c84, math.nextafter(180.0, 0.0), 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	brg_seam_w := initial_bearing_rad(s_w, s_e, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(brg_seam_w - 1.5 * math.pi) < 1e-12
	brg_seam_e := initial_bearing_rad(s_e, s_w, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(brg_seam_e - 0.5 * math.pi) < 1e-12
	// Seam due-North pair (-180, 10) -> (180, 20) must return +0.0 (not -0.0).
	sm_n1 := new_geo_point(c84, -180.0, 10.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	sm_n2 := new_geo_point(c84, 180.0, 20.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	brg_sm_ell := initial_bearing_rad(sm_n1, sm_n2, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	brg_sm_sph := initial_bearing_rad(sm_n1, sm_n2, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert brg_sm_ell == 0.0 && !math.signbit(brg_sm_ell)
	assert brg_sm_sph == 0.0 && !math.signbit(brg_sm_sph)

	// Minimum positive subnormal degree separation (2^-1074 deg): non-zero distance & exact East bearing at all latitudes.
	min_deg := math.ldexp(1.0, -1074)
	sub_e := new_geo_point(c84, min_deg, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_sub_ell := geodesic_distance(eq0, sub_e, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	d_sub_sph := geodesic_distance(eq0, sub_e, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert d_sub_ell.value() > 0.0 && d_sub_sph.value() > 0.0
	lat75_a := new_geo_point(c84, 0.0, 75.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	lat75_b := new_geo_point(c84, min_deg, 75.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	brg_sub_ell := initial_bearing_rad(lat75_a, lat75_b, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	brg_sub_sph := initial_bearing_rad(lat75_a, lat75_b, .mean_sphere_haversine) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(brg_sub_ell - 0.5 * math.pi) < 1e-15
	assert math.abs(brg_sub_sph - 0.5 * math.pi) < 1e-15
	// Bearing continuity across 1e-11 deg and 1e-8 deg cutovers at (10, 45) using exact dyadic steps.
	mid_a := new_geo_point(c84, 10.0, 45.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	step_lo := math.ldexp(1.0, -37)
	step_hi := math.ldexp(1.0, -36)
	mid_lo := new_geo_point(c84, 10.0 + step_lo, 45.0 + step_lo) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mid_hi := new_geo_point(c84, 10.0 + step_hi, 45.0 + step_hi) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_lo := initial_bearing_rad(mid_a, mid_lo, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_hi := initial_bearing_rad(mid_a, mid_hi, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(b_hi - b_lo) < 1e-11
	cut_lo := math.ldexp(1.0, -27)
	cut_hi := math.ldexp(1.0, -26)
	mid_c_lo := new_geo_point(c84, 10.0 + cut_lo, 45.0 + cut_lo) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mid_c_hi := new_geo_point(c84, 10.0 + cut_hi, 45.0 + cut_hi) or {
		errors.destroy_error(err)
		assert false
		return
	}
	bc_lo := initial_bearing_rad(mid_a, mid_c_lo, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	bc_hi := initial_bearing_rad(mid_a, mid_c_hi, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(bc_hi - bc_lo) < 1e-6
	// Near-pole ellipsoidal bearing continuity at 89.9 deg across 1e-11 deg cutover (cancellation-free du).
	np89 := new_geo_point(c84, 0.0, 89.9) or {
		errors.destroy_error(err)
		assert false
		return
	}
	lat_np89_b := math.nextafter(89.9, 0.0)
	np89_b0 := new_geo_point(c84, math.nextafter(1e-11, 0.0), lat_np89_b) or {
		errors.destroy_error(err)
		assert false
		return
	}
	np89_b1 := new_geo_point(c84, 1e-11, lat_np89_b) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_np0 := initial_bearing_rad(np89, np89_b0, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	b_np1 := initial_bearing_rad(np89, np89_b1, .wgs84_ellipsoid) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert math.abs(b_np1 - b_np0) < 1e-9
	// Near-pole 90-deg longitude boundary using colatitude-accurate sin/cos (u = 2^-46 deg):
	// A=(0, 90-2u) -> B=(90, 90-u) and B'=(90+u, 90-u) must both match atan2(1, 2) without a 1.2-deg jump.
	u46 := math.ldexp(1.0, -46)
	pa_90 := new_geo_point(c84, 0.0, 90.0 - 2.0 * u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pb_90 := new_geo_point(c84, 90.0, 90.0 - u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pb_90p := new_geo_point(c84, 90.0 + u46, 90.0 - u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	ref_polar := math.atan2(1.0, 2.0)
	polar_models := [GeodesicModel.wgs84_ellipsoid, GeodesicModel.mean_sphere_haversine]!
	for mdl in polar_models {
		b_at90 := initial_bearing_rad(pa_90, pb_90, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		b_past90 := initial_bearing_rad(pa_90, pb_90p, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(b_at90 - ref_polar) < 1e-12
		assert math.abs(b_past90 - ref_polar) < 1e-12
		assert math.abs(b_past90 - b_at90) < 1e-12
	}
	// Opposite-hemisphere near-pole pair across 45-deg longitude cutover: A=(0, 90-u) -> B=(45, -90+u) vs B'.
	pa_opp := new_geo_point(c84, 0.0, 90.0 - u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pb_opp45 := new_geo_point(c84, 45.0, -90.0 + u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	pb_opp45p := new_geo_point(c84, math.nextafter(45.0, 90.0), -90.0 + u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	ref_opp := 157.5 * deg_to_rad
	for mdl in polar_models {
		b_o1 := initial_bearing_rad(pa_opp, pb_opp45, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		b_o2 := initial_bearing_rad(pa_opp, pb_opp45p, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(b_o1 - ref_opp) < 1e-9
		assert math.abs(b_o2 - ref_opp) < 1e-9
		assert math.abs(b_o2 - b_o1) < 1e-12
	}
	// Near-pole tiny-distance continuity across 1e-11 deg at lat = 90 - 2^-46 deg.
	p_np_d0 := new_geo_point(c84, math.nextafter(1e-11, 0.0), 90.0 - u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	p_np_d1 := new_geo_point(c84, 1e-11, 90.0 - u46) or {
		errors.destroy_error(err)
		assert false
		return
	}
	for mdl in polar_models {
		d_lo := geodesic_distance(pa_opp, p_np_d0, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		d_hi := geodesic_distance(pa_opp, p_np_d1, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert d_hi.value() >= d_lo.value() && (d_hi.value() - d_lo.value()) / d_hi.value() < 1e-9
	}

	// Exact polar azimuths (eliminating cos(pi/2) residual corruption and tangent-plane midpoint bias).
	np := new_geo_point(c84, 0.0, 90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	near_np_90 := new_geo_point(c84, 90.0, math.nextafter(90.0, 0.0)) or {
		errors.destroy_error(err)
		assert false
		return
	}
	near_np_tiny := new_geo_point(c84, 1e-12, 90.0 - 1e-12) or {
		errors.destroy_error(err)
		assert false
		return
	}
	sp := new_geo_point(c84, 0.0, -90.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	near_sp_90 := new_geo_point(c84, 90.0, math.nextafter(-90.0, 0.0)) or {
		errors.destroy_error(err)
		assert false
		return
	}
	models := [GeodesicModel.wgs84_ellipsoid, GeodesicModel.mean_sphere_haversine]!
	for mdl in models {
		b_np_90 := initial_bearing_rad(np, near_np_90, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(b_np_90 - 0.5 * math.pi) < 1e-15
		b_to_np := initial_bearing_rad(near_np_90, np, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert b_to_np == 0.0 && !math.signbit(b_to_np)
		b_np_tiny := initial_bearing_rad(np, near_np_tiny, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(b_np_tiny - (math.pi - 1e-12 * deg_to_rad)) < 1e-15
		b_sp_90 := initial_bearing_rad(sp, near_sp_90, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(b_sp_90 - 0.5 * math.pi) < 1e-15
		b_to_sp := initial_bearing_rad(near_sp_90, sp, mdl) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(b_to_sp - math.pi) < 1e-15
	}

	// Exact coincident seam (-180, 0) and (+180, 0) must still fail closed.
	s_pos := new_geo_point(c84, 180.0, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	if _ := initial_bearing_rad(s_w, s_pos, .wgs84_ellipsoid) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_coords
		errors.destroy_error(err)
	}
}
