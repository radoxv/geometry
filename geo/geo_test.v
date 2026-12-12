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
