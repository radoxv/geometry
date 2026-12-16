module main

import base.errors
import codec.json as cjson
import drift_v
import geometry.geo
import math
import x.json2

fn decode_geo_samples(any_val json2.Any) ![]f64 {
	arr := any_val as []json2.Any
	mut out := []f64{cap: arr.len}
	for item in arr {
		match item {
			f64 { out << item }
			i64 { out << f64(item) }
			int { out << f64(item) }
			else { return error('sample item is not numeric') }
		}
	}
	return out
}

fn default_geojson_limits(max_features int) geo.GeoJsonLimits {
	return geo.GeoJsonLimits{
		json_limits:             cjson.JsonLimits{
			max_bytes:        8192
			max_depth:        16
			max_tokens:       512
			max_string_bytes: 512
			max_members:      64
		}
		max_features:            max_features
		max_coords_per_geometry: 64
		max_rings_per_polygon:   8
		max_properties:          16
	}
}

fn geom_kind_label(k geo.GeometryKind) string {
	return match k {
		.unset { 'unset' }
		.point { 'point' }
		.multi_point { 'multi_point' }
		.line_string { 'line_string' }
		.polygon { 'polygon' }
	}
}

fn sort_geo_ints(mut a []int) {
	for i := 1; i < a.len; i++ {
		key := a[i]
		mut j := i - 1
		for j >= 0 && a[j] > key {
			a[j + 1] = a[j]
			j--
		}
		a[j + 1] = key
	}
}

fn decode_geo_f64_any(any_val json2.Any) !f64 {
	match any_val {
		f64 { return any_val }
		i64 { return f64(any_val) }
		int { return f64(any_val) }
		else { return error('value is not numeric') }
	}
}

fn run_geometry_geo_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	crs84 := geo.crs_wgs84_lon_lat()
	epsg4326 := geo.crs_epsg4326()
	epsg3857 := geo.crs_epsg3857()
	ecef := geo.crs_wgs84_ecef()

	mut ok := true
	mut err_code := ''
	mut category := ''
	mut int_out := i64(0)
	mut bool_out := false
	mut text_out := ''
	mut observed_writes := []string{cap: 2}
	mut index_before := 'none'
	mut index_after := 'none'
	mut dst_before := 'none'
	mut dst_after := 'none'
	defer {
		unsafe {
			if ctx.in_mutation && observed_writes.cap > 0 {
				observed_writes.free()
			}
			if index_before != 'none' {
				index_before.free()
			}
			if index_after != 'none' {
				index_after.free()
			}
			if dst_before != 'none' {
				dst_before.free()
			}
			if dst_after != 'none' {
				dst_after.free()
			}
		}
	}

	match op {
		'crs_axis_swap' {
			s := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			p := geo.new_geo_point(crs84, s[0], s[1])!
			sw := crs84.transform(p, epsg4326)!
			back := epsg4326.transform(sw, crs84)!
			int_out = i64(epsg4326.epsg_code())
			text_out = '${sw.c0():.4f},${sw.c1():.4f}|${back.c0():.4f},${back.c1():.4f}|crs84_epsg=${crs84.epsg_code()}'
		}
		'crs_web_mercator_golden' {
			s := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			p := geo.new_geo_point(crs84, s[0], s[1])!
			wm := crs84.transform(p, epsg3857)!
			back := epsg3857.transform(wm, crs84)!
			bool_out = math.abs(back.c0() - s[0]) < 1e-9 && math.abs(back.c1() - s[1]) < 1e-9
			text_out = '${wm.c0():.3f},${wm.c1():.3f}'
		}
		'crs_web_mercator_pole' {
			s := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			p := geo.new_geo_point(crs84, s[0], s[1])!
			if _ := crs84.transform(p, epsg3857) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'crs_utm_ecef_golden' {
			sa := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			sb := decode_geo_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe {
					sa.free()
					sb.free()
				}
			}
			utm33n := geo.crs_utm(33, .north)!
			utm56s := geo.crs_utm(56, .south)!
			rome := geo.new_geo_point_3d(crs84, sa[0], sa[1], sa[2])!
			sydney := geo.new_geo_point(crs84, sb[0], sb[1])!
			r_utm := crs84.transform(rome, utm33n)!
			s_utm := crs84.transform(sydney, utm56s)!
			r_ecef := crs84.transform(rome, ecef)!
			r_back := utm33n.transform(r_utm, crs84)!
			enu := geo.crs_local_enu(rome)!
			r_enu := crs84.transform(rome, enu)!
			bool_out = math.abs(r_back.c0() - sa[0]) < 1e-6 && math.abs(r_back.c1() - sa[1]) < 1e-6
				&& math.abs(r_enu.c0()) < 1e-6 && math.abs(r_enu.c1()) < 1e-6
				&& math.abs(r_enu.c2()) < 1e-6
			text_out = '${r_utm.c0():.3f},${r_utm.c1():.3f}|${s_utm.c0():.3f},${s_utm.c1():.3f}|${r_ecef.c0():.3f},${r_ecef.c1():.3f},${r_ecef.c2():.3f}'
		}
		'geodesic_golden' {
			s := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			eq := geo.new_geo_point(crs84, 0.0, 0.0)!
			np := geo.new_geo_point(crs84, 0.0, 90.0)!
			rome := geo.new_geo_point(crs84, s[0], s[1])!
			paris := geo.new_geo_point(crs84, s[2], s[3])!
			d_merid := geo.geodesic_distance(eq, np, .wgs84_ellipsoid)!
			d_ell := geo.geodesic_distance(rome, paris, .wgs84_ellipsoid)!
			d_sph := geo.geodesic_distance(rome, paris, .mean_sphere_haversine)!
			text_out = '${d_merid.value():.3f}|${d_ell.value():.3f}|${d_sph.value():.3f}'
		}
		'geodesic_unset_model' {
			s := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			a := geo.new_geo_point(crs84, s[0], s[1])!
			b := geo.new_geo_point(crs84, s[2], s[3])!
			if _ := geo.geodesic_distance(a, b, .unset) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'geobounds_antimeridian' {
			sa := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			sb := decode_geo_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe {
					sa.free()
					sb.free()
				}
			}
			b := geo.new_geo_bounds(crs84, sa[0], sa[1], sa[2], sa[3])!
			p_pos := geo.new_geo_point(crs84, sb[0], sb[1])!
			p_neg := geo.new_geo_point(crs84, sb[2], sb[3])!
			p_zero := geo.new_geo_point(crs84, sb[4], sb[5])!
			in_pos := b.contains(p_pos)!
			in_neg := b.contains(p_neg)!
			out_zero := b.contains(p_zero)!
			h1, h2, split_ok := b.split_antimeridian()!
			other := geo.new_geo_bounds(crs84, -5.0, 5.0, -176.0, -165.0)!
			ov := b.intersects(other)!
			bool_out = b.crosses_antimeridian() && split_ok && ov
			wrap_i := if b.crosses_antimeridian() { 1 } else { 0 }
			ip_i := if in_pos { 1 } else { 0 }
			in_i := if in_neg { 1 } else { 0 }
			oz_i := if out_zero { 1 } else { 0 }
			ov_i := if ov { 1 } else { 0 }
			text_out = 'wrap=${wrap_i}|in_pos=${ip_i}|in_neg=${in_i}|out_zero=${oz_i}|split=${h1.west():.1f}..${h1.east():.1f},${h2.west():.1f}..${h2.east():.1f}|overlap=${ov_i}'
		}
		'geojson_roundtrip' {
			raw_str := ctx.when_str(case_id, 'text_arg')!
			raw := raw_str.bytes()
			mut dst := []u8{len: 2048}
			defer {
				unsafe {
					raw.free()
					dst.free()
				}
			}
			lim := default_geojson_limits(16)
			mut fc := geo.parse_geojson(raw, lim, .reject)!
			defer {
				fc.destroy()
			}
			dst_before = 'b0=${dst[0]}'
			n := geo.encode_geojson_into(&fc, mut dst, lim, .minimal)!
			mut fc2 := geo.parse_geojson(dst[..n], lim, .reject)!
			defer {
				fc2.destroy()
			}
			f0 := fc2.feature_at(0)!
			f1 := fc2.feature_at(1)!
			f2 := fc2.feature_at(2)!
			int_out = i64(fc2.len())
			bool_out = n > 0 && f0.has_id() && f0.id() == 'f1'
			text_out = '${geom_kind_label(f0.geometry().kind())}|${geom_kind_label(f1.geometry().kind())}|${geom_kind_label(f2.geometry().kind())}|rings=${f2.geometry().ring_count()}'
			dst_after = 'b0=${dst[0]}'
		}
		'geojson_parse_error' {
			raw_str := ctx.when_str(case_id, 'text_arg')!
			raw := raw_str.bytes()
			defer {
				unsafe { raw.free() }
			}
			lim := default_geojson_limits(16)
			if mut fc := geo.parse_geojson(raw, lim, .reject) {
				fc.destroy()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'geojson_limit_rejected' {
			max_f := int(ctx.when_int(case_id, 'int_limit')!)
			raw_str := ctx.when_str(case_id, 'text_arg')!
			raw := raw_str.bytes()
			defer {
				unsafe { raw.free() }
			}
			lim := default_geojson_limits(max_f)
			if mut fc := geo.parse_geojson(raw, lim, .reject) {
				fc.destroy()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'geojson_encode_small_dst' {
			cap_b := int(ctx.when_int(case_id, 'int_limit')!)
			raw := '{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[0,0]},"properties":{}}]}'.bytes()
			mut dst := []u8{len: cap_b, init: u8(0x5a)}
			defer {
				unsafe {
					raw.free()
					dst.free()
				}
			}
			lim := default_geojson_limits(8)
			mut fc := geo.parse_geojson(raw, lim, .reject)!
			defer {
				fc.destroy()
			}
			dst_before = 'sentinel=${dst[0]},${dst[cap_b - 1]}'
			if _ := geo.encode_geojson_into(&fc, mut dst, lim, .minimal) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
			mut all_same := true
			for b in dst {
				if b != 0x5a {
					all_same = false
					break
				}
			}
			bool_out = all_same
			dst_after = 'sentinel=${dst[0]},${dst[cap_b - 1]}'
		}
		'geo_spatial_index_antimeridian' {
			sa := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			sb := decode_geo_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe {
					sa.free()
					sb.free()
				}
			}
			hc := geo.hilbert2(5, 11, 4)!
			hx, hy := geo.unhilbert2(hc, 4)!
			hilbert_rt := hx == 5 && hy == 11
			cfg := geo.SpatialIndexConfig{
				crs:         crs84
				max_entries: 4
				max_items:   16
				order:       .hilbert
			}
			b1 := geo.new_geo_bounds(crs84, sa[0], sa[1], sa[2], sa[3])!
			b2 := geo.new_geo_bounds(crs84, -4.0, 4.0, -179.0, -172.0)!
			b3 := geo.new_geo_bounds(crs84, -5.0, 5.0, -10.0, 10.0)!
			items := [
				geo.SpatialIndexItem[int]{
					bounds: b1
					item:   101
				},
				geo.SpatialIndexItem[int]{
					bounds: b2
					item:   102
				},
				geo.SpatialIndexItem[int]{
					bounds: b3
					item:   103
				},
			]
			defer {
				unsafe { items.free() }
			}
			index_before = 'empty'
			mut idx := geo.bulk_load_spatial_index[int](cfg, items)!
			defer {
				idx.destroy()
			}
			mut dst := []geo.SpatialIndexHit[int]{len: 8}
			defer {
				unsafe { dst.free() }
			}
			dst_before = 'id0=${dst[0].item}'
			q := geo.new_geo_bounds(crs84, sb[0], sb[1], sb[2], sb[3])!
			n := idx.query_into(q, mut dst)!
			mut ids := []int{cap: n}
			defer {
				unsafe { ids.free() }
			}
			for i := 0; i < n; i++ {
				ids << dst[i].item
			}
			sort_geo_ints(mut ids)
			int_out = i64(n)
			bool_out = hilbert_rt
			rt_i := if hilbert_rt { 1 } else { 0 }
			text_out = 'hilbert_rt=${rt_i}|hits=${ids[0]},${ids[1]}'
			index_after = 'len=${idx.len()}'
			dst_after = 'id0=${dst[0].item}'
		}
		'geo_radius_search_globe' {
			s := decode_geo_samples(ctx.when_any(case_id, 'samples')!)!
			rad_eq := decode_geo_f64_any(ctx.when_any(case_id, 'float_input')!)!
			defer {
				unsafe { s.free() }
			}
			cfg := geo.SpatialIndexConfig{
				crs:         crs84
				max_entries: 4
				max_items:   16
				order:       .hilbert
			}
			items := [
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, s[1], s[1], s[0], s[0])!
					item:   10
				},
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, s[3], s[3], s[2], s[2])!
					item:   20
				},
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, s[5], s[5], s[4], s[4])!
					item:   30
				},
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, -1.0, 1.0, 179.8, -179.8)!
					item:   40
				},
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, 90.0, 90.0, 137.5, 137.5)!
					item:   50
				},
			]
			defer {
				unsafe { items.free() }
			}
			index_before = 'empty'
			mut idx := geo.bulk_load_spatial_index[int](cfg, items)!
			defer {
				idx.destroy()
			}
			mut dst := []geo.GeoRadiusHit[int]{len: 8}
			defer {
				unsafe { dst.free() }
			}
			dst_before = 'id0=${dst[0].item}'
			eq := geo.new_geo_point(crs84, 0.0, 0.0)!
			n_eq := idx.query_radius_into(eq, rad_eq, .wgs84_ellipsoid, mut dst)!
			eq_id := dst[0].item
			am := geo.new_geo_point(crs84, s[2], s[3])!
			c_am := idx.count_radius(am, 50000.0, .wgs84_ellipsoid)!
			n_am := idx.query_radius_into(am, 50000.0, .wgs84_ellipsoid, mut dst)!
			am0 := dst[0].item
			am1 := dst[1].item
			am2 := dst[2].item
			np := geo.new_geo_point(crs84, 0.0, 90.0)!
			n_np := idx.query_radius_into(np, 0.0, .wgs84_ellipsoid, mut dst)!
			np_id := dst[0].item
			int_out = i64(n_am)
			bool_out = n_eq == 1 && n_am == c_am && n_np == 1 && dst[0].distance_m == 0.0
			text_out = 'eq=${eq_id}|am=${am0},${am1},${am2}|np=${np_id}'
			index_after = 'len=${idx.len()}'
			dst_after = 'id0=${dst[0].item}'
		}
		'geo_radius_antipode_atomic' {
			rad := decode_geo_f64_any(ctx.when_any(case_id, 'float_input')!)!
			cfg := geo.SpatialIndexConfig{
				crs:         crs84
				max_entries: 4
				max_items:   8
				order:       .hilbert
			}
			items := [
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, 0.0, 0.0, 0.01, 0.01)!
					item:   1
				},
				geo.SpatialIndexItem[int]{
					bounds: geo.new_geo_bounds(crs84, 0.0, 0.0, 180.0, 180.0)!
					item:   2
				},
			]
			defer {
				unsafe { items.free() }
			}
			mut idx := geo.bulk_load_spatial_index[int](cfg, items)!
			defer {
				idx.destroy()
			}
			sentinel := geo.GeoRadiusHit[int]{
				distance_m: -999.0
				item:       -42
			}
			mut dst := [sentinel, sentinel]
			defer {
				unsafe { dst.free() }
			}
			dst_before = 'id0=${dst[0].item}'
			eq := geo.new_geo_point(crs84, 0.0, 0.0)!
			if _ := idx.query_radius_into(eq, rad, .wgs84_ellipsoid, mut dst) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
			bool_out = dst[0].item == -42 && dst[1].item == -42 && dst[0].distance_m == -999.0
			dst_after = 'id0=${dst[0].item}'
		}
		'geo_radius_bounds_unset' {
			rad := decode_geo_f64_any(ctx.when_any(case_id, 'float_input')!)!
			eq := geo.new_geo_point(crs84, 0.0, 0.0)!
			if _ := geo.geodesic_radius_bounds(eq, rad, .unset) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		else {
			return error('unsupported operation: ${op}')
		}
	}

	if index_before != index_after {
		observed_writes << 'index'
	}
	if dst_before != dst_after {
		observed_writes << 'dst'
	}

	mut idx_frame := map[string]json2.Any{}
	idx_frame['before'] = json2.Any(index_before)
	idx_frame['after'] = json2.Any(index_after)
	mut dst_frame := map[string]json2.Any{}
	dst_frame['before'] = json2.Any(dst_before)
	dst_frame['after'] = json2.Any(dst_after)
	mut frame_map := map[string]json2.Any{}
	frame_map['index'] = json2.Any(idx_frame)
	frame_map['dst'] = json2.Any(dst_frame)
	frame_json := json2.Any(frame_map).json_str()
	defer {
		unsafe { frame_json.free() }
	}
	ctx.check_frame(case_id, frame_json)!

	mut obs_map := map[string]json2.Any{}
	obs_map['ok'] = json2.Any(ok)
	obs_map['error_code'] = json2.Any(err_code)
	obs_map['category'] = json2.Any(category)
	obs_map['int_output'] = json2.Any(int_out)
	obs_map['bool_output'] = json2.Any(bool_out)
	obs_map['text_output'] = json2.Any(text_out)
	obs := json2.Any(obs_map).json_str()
	defer {
		unsafe {
			obs.free()
			if err_code != '' {
				err_code.free()
			}
			if text_out != '' {
				text_out.free()
			}
		}
	}
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, observed_writes)
	}
}

fn test_geometry_geo_contract() ! {
	cases := [
		'crs-axis-order-swap-crs84-vs-epsg4326',
		'crs-web-mercator-rome-golden-forward-and-roundtrip',
		'crs-web-mercator-pole-rejected',
		'crs-utm-kruger-and-ecef-golden-vectors',
		'geodesic-wgs84-ellipsoid-vs-sphere-golden',
		'geodesic-unset-model-rejected',
		'geobounds-antimeridian-contains-intersects-and-split',
		'geojson-parse-and-roundtrip-encode',
		'geojson-unclosed-polygon-ring-rejected',
		'geojson-max-features-limit-rejected',
		'geojson-encode-undersized-dst-atomic-rejected',
		'spatial-index-hilbert-antimeridian-exact-recall',
		'geo-radius-search-equator-poles-antimeridian',
		'geo-radius-search-antipode-convergence-atomic-rejected',
		'geo-radius-bounds-unset-model-rejected',
	]
	outcome := drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'geometry-geo'
		test:     'tools.drift.tests.geometry_geo_drift_test#test_geometry_geo_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for cid in ctx.cases {
			run_geometry_geo_case(mut ctx, cid)!
		}
	})!
	assert outcome == 'passed'
}
