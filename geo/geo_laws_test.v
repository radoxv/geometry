module geo

import base.errors
import codec.json as cjson
import math

struct SplitMix64 {
mut:
	state u64
}

fn (mut rng SplitMix64) next_u64() u64 {
	rng.state += u64(0x9e3779b97f4a7c15)
	mut z := rng.state
	z = (z ^ (z >> 30)) * u64(0xbf58476d1ce4e5b9)
	z = (z ^ (z >> 27)) * u64(0x94d049bb133111eb)
	return z ^ (z >> 31)
}

fn (mut rng SplitMix64) next_f64() f64 {
	// Uniform in [0, 1)
	return f64(rng.next_u64() >> 11) / f64(u64(1) << 53)
}

fn (mut rng SplitMix64) range_f64(lo f64, hi f64) f64 {
	return lo + (hi - lo) * rng.next_f64()
}

fn oracle_lon_in_box(lon f64, west f64, east f64) bool {
	if west <= east {
		return (lon >= west && lon <= east) || (lon == -180.0 && 180.0 >= west && 180.0 <= east)
			|| (lon == 180.0 && -180.0 >= west && -180.0 <= east)
	}
	return oracle_lon_in_box(lon, west, 180.0) || oracle_lon_in_box(lon, -180.0, east)
}

fn oracle_boxes_intersect(a GeoBounds, b GeoBounds) bool {
	if a.north() < b.south() || b.north() < a.south() {
		return false
	}
	// Sample critical longitudes (endpoints and +-180) from both boxes.
	pts := [a.west(), a.east(), b.west(), b.east(), -180.0, 180.0]!
	for i := 0; i < 6; i++ {
		p := pts[i]
		if oracle_lon_in_box(p, a.west(), a.east()) && oracle_lon_in_box(p, b.west(), b.east()) {
			return true
		}
	}
	return false
}

fn test_geo_laws_crs_roundtrips() {
	c84 := crs_wgs84_lon_lat()
	c4326 := crs_epsg4326()
	c3857 := crs_epsg3857()
	ecef := crs_wgs84_ecef()
	mut rng := SplitMix64{
		state: 0x123456789abcdef0
	}

	origin := new_geo_point_3d(c84, 10.0, 45.0, 250.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	enu := crs_local_enu(origin) or {
		errors.destroy_error(err)
		assert false
		return
	}

	for _ in 0 .. 120 {
		lon := rng.range_f64(-179.9, 179.9)
		lat := rng.range_f64(-80.0, 84.0)
		h := rng.range_f64(-500.0, 50000.0)
		p := new_geo_point_3d(c84, lon, lat, h) or {
			errors.destroy_error(err)
			assert false
			return
		}

		// CRS84 <-> EPSG:4326 bit-exact
		p4326 := c84.transform(p, c4326) or {
			errors.destroy_error(err)
			assert false
			return
		}
		p_back_4326 := c4326.transform(p4326, c84) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert p_back_4326.c0() == lon && p_back_4326.c1() == lat && p_back_4326.c2() == h

		// CRS84 <-> EPSG:3857 (< 1e-11 deg)
		p3857 := c84.transform(p, c3857) or {
			errors.destroy_error(err)
			assert false
			return
		}
		p_back_3857 := c3857.transform(p3857, c84) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(p_back_3857.c0() - lon) <= 1e-11
		assert math.abs(p_back_3857.c1() - lat) <= 1e-11

		// CRS84 <-> EPSG:4978 ECEF (< 1e-11 deg, < 1e-7 m)
		pecef := c84.transform(p, ecef) or {
			errors.destroy_error(err)
			assert false
			return
		}
		p_back_ecef := ecef.transform(pecef, c84) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(p_back_ecef.c0() - lon) <= 1e-11
		assert math.abs(p_back_ecef.c1() - lat) <= 1e-11
		assert math.abs(p_back_ecef.c2() - h) <= 1e-7

		// CRS84 <-> Local ENU (< 1e-7 m)
		penu := c84.transform(p, enu) or {
			errors.destroy_error(err)
			assert false
			return
		}
		p_back_enu := enu.transform(penu, c84) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.abs(p_back_enu.c0() - lon) <= 1e-11
		assert math.abs(p_back_enu.c1() - lat) <= 1e-11
		assert math.abs(p_back_enu.c2() - h) <= 1e-7

		// CRS84 <-> UTM Kruger within +-3 deg of central meridian (< 1e-3 m)
		mut zone := int(math.floor((lon + 180.0) / 6.0)) + 1
		if zone < 1 {
			zone = 1
		}
		if zone > 60 {
			zone = 60
		}
		hemi := if lat >= 0.0 { Hemisphere.north } else { Hemisphere.south }
		utm_crs := crs_utm(zone, hemi) or {
			errors.destroy_error(err)
			assert false
			return
		}
		putm := c84.transform(p, utm_crs) or {
			errors.destroy_error(err)
			assert false
			return
		}
		p_back_utm := utm_crs.transform(putm, c84) or {
			errors.destroy_error(err)
			assert false
			return
		}
		p_reutm := c84.transform(p_back_utm, utm_crs) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert math.hypot(p_reutm.c0() - putm.c0(), p_reutm.c1() - putm.c1()) <= 1e-3
	}
}

fn test_geo_laws_geodesic_metric_axioms() {
	c84 := crs_wgs84_lon_lat()
	mut rng := SplitMix64{
		state: 0x0fedcba987654321
	}
	models := [GeodesicModel.wgs84_ellipsoid, GeodesicModel.mean_sphere_haversine]!
	for mi := 0; mi < 2; mi++ {
		m := models[mi]
		for _ in 0 .. 80 {
			a := new_geo_point(c84, rng.range_f64(-60.0, 60.0), rng.range_f64(-60.0, 60.0)) or {
				errors.destroy_error(err)
				assert false
				return
			}
			b := new_geo_point(c84, rng.range_f64(-60.0, 60.0), rng.range_f64(-60.0, 60.0)) or {
				errors.destroy_error(err)
				assert false
				return
			}
			c := new_geo_point(c84, rng.range_f64(-60.0, 60.0), rng.range_f64(-60.0, 60.0)) or {
				errors.destroy_error(err)
				assert false
				return
			}
			daa := geodesic_distance(a, a, m) or {
				errors.destroy_error(err)
				assert false
				return
			}
			dab := geodesic_distance(a, b, m) or {
				errors.destroy_error(err)
				assert false
				return
			}
			dba := geodesic_distance(b, a, m) or {
				errors.destroy_error(err)
				assert false
				return
			}
			dac := geodesic_distance(a, c, m) or {
				errors.destroy_error(err)
				assert false
				return
			}
			dbc := geodesic_distance(b, c, m) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert daa.value() == 0.0
			assert math.abs(dab.value() - dba.value()) <= 1e-9
			assert dac.value() <= dab.value() + dbc.value() + 1e-6
		}
	}
}

fn test_geo_laws_hilbert2_bijection_and_adjacency() {
	for order := u8(1); order <= u8(6); order++ {
		side := u32(1) << order
		total := u64(side) * u64(side)
		mut prev_x := u32(0)
		mut prev_y := u32(0)
		for d := u64(0); d < total; d++ {
			x, y := unhilbert2(d, order) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert x < side && y < side
			back := hilbert2(x, y, order) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert back == d
			if d > 0 {
				dx := if x >= prev_x { x - prev_x } else { prev_x - x }
				dy := if y >= prev_y { y - prev_y } else { prev_y - y }
				assert dx + dy == 1
			}
			prev_x = x
			prev_y = y
		}
	}
}

fn run_geo_spatial_oracle_queries(mut bulk_idx SpatialIndex[int], mut dyn_idx SpatialIndex[int], items []SpatialIndexItem[int], c84 Crs, mut rng SplitMix64) {
	n_items := items.len
	mut dst_bulk := []SpatialIndexHit[int]{len: n_items}
	mut dst_dyn := []SpatialIndexHit[int]{len: n_items}
	mut seen_bulk := []bool{len: n_items}
	mut seen_dyn := []bool{len: n_items}
	defer {
		unsafe {
			dst_bulk.free()
			dst_dyn.free()
			seen_bulk.free()
			seen_dyn.free()
		}
	}

	for q_idx := 0; q_idx < 40; q_idx++ {
		qs := rng.range_f64(-85.0, 75.0)
		qn := qs + rng.range_f64(0.0, 15.0)
		qw := if (q_idx % 2) == 0 {
			rng.range_f64(150.0, 180.0)
		} else {
			rng.range_f64(-180.0, 150.0)
		}
		qe := if (q_idx % 2) == 0 {
			rng.range_f64(-180.0, -150.0)
		} else {
			rng.range_f64(-180.0, 180.0)
		}
		q := new_geo_bounds(c84, qs, qn, qw, qe) or {
			errors.destroy_error(err)
			assert false
			return
		}

		// Brute-force oracle + check GeoBounds.intersects vs modular oracle
		mut expected_cnt := 0
		for i := 0; i < n_items; i++ {
			seen_bulk[i] = false
			seen_dyn[i] = false
			inter := items[i].bounds.intersects(q) or {
				errors.destroy_error(err)
				assert false
				return
			}
			orac := oracle_boxes_intersect(items[i].bounds, q)
			assert inter == orac
			if inter {
				expected_cnt++
			}
		}

		nb := bulk_idx.query_into(q, mut dst_bulk) or {
			errors.destroy_error(err)
			assert false
			return
		}
		nd := dyn_idx.query_into(q, mut dst_dyn) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert nb == expected_cnt
		assert nd == expected_cnt

		for i := 0; i < nb; i++ {
			id_b := dst_bulk[i].item
			id_d := dst_dyn[i].item
			assert !seen_bulk[id_b]
			assert !seen_dyn[id_d]
			seen_bulk[id_b] = true
			seen_dyn[id_d] = true
			assert oracle_boxes_intersect(items[id_b].bounds, q)
			assert oracle_boxes_intersect(items[id_d].bounds, q)
		}
	}
}

fn test_geo_laws_bounds_and_spatial_index_oracle() {
	c84 := crs_wgs84_lon_lat()
	mut rng := SplitMix64{
		state: 0xdeadbeefcafebabe
	}
	n_items := 60
	mut items := []SpatialIndexItem[int]{cap: n_items}
	defer {
		unsafe { items.free() }
	}
	for i := 0; i < n_items; i++ {
		s := rng.range_f64(-80.0, 70.0)
		n := s + rng.range_f64(0.0, 15.0)
		// Mix normal and antimeridian-crossing boxes
		w := if (i % 3) == 0 {
			rng.range_f64(160.0, 180.0)
		} else {
			rng.range_f64(-180.0, 160.0)
		}
		e := if (i % 3) == 0 {
			rng.range_f64(-180.0, -160.0)
		} else {
			rng.range_f64(-180.0, 180.0)
		}
		b := new_geo_bounds(c84, s, n, w, e) or {
			errors.destroy_error(err)
			assert false
			return
		}
		items << SpatialIndexItem[int]{
			bounds: b
			item:   i
		}
	}

	cfg_h := SpatialIndexConfig{
		crs:         c84
		max_entries: 4
		max_items:   n_items
		order:       .hilbert
	}
	mut bulk_idx := bulk_load_spatial_index[int](cfg_h, items) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut dyn_idx := new_spatial_index[int](cfg_h) or {
		bulk_idx.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	for i := 0; i < items.len; i++ {
		dyn_idx.insert(items[i].bounds, items[i].item) or {
			bulk_idx.destroy()
			dyn_idx.destroy()
			errors.destroy_error(err)
			assert false
			return
		}
	}
	bulk_idx.verify_invariants() or {
		bulk_idx.destroy()
		dyn_idx.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	dyn_idx.verify_invariants() or {
		bulk_idx.destroy()
		dyn_idx.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	run_geo_spatial_oracle_queries(mut bulk_idx, mut dyn_idx, items, c84, mut rng)
	bulk_idx.destroy()
	dyn_idx.destroy()
}

fn run_1500_queries(mut idx SpatialIndex[int], items []SpatialIndexItem[int], c84 Crs, mut rng SplitMix64) {
	n_items := items.len
	mut dst := []SpatialIndexHit[int]{len: n_items}
	defer {
		unsafe { dst.free() }
	}
	for q_idx := 0; q_idx < 25; q_idx++ {
		qs := rng.range_f64(-85.0, 70.0)
		qn := qs + rng.range_f64(0.5, 15.0)
		qw := rng.range_f64(-180.0, 150.0)
		qe := qw + rng.range_f64(0.5, 30.0)
		q := new_geo_bounds(c84, qs, qn, qw, qe) or {
			errors.destroy_error(err)
			assert false
			return
		}
		mut expected_cnt := 0
		for i := 0; i < n_items; i++ {
			if items[i].bounds.intersects(q) or { false } {
				expected_cnt++
			}
		}
		got := idx.query_into(q, mut dst) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert got == expected_cnt
	}
}

fn run_1500_fanout_case(m int, c84 Crs, mut rng SplitMix64) {
	n_items := 1500
	cfg := SpatialIndexConfig{
		crs:         c84
		max_entries: m
		max_items:   n_items
		order:       .hilbert
	}
	mut idx := new_spatial_index[int](cfg) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut items := []SpatialIndexItem[int]{cap: n_items}
	defer {
		unsafe { items.free() }
	}
	for i := 0; i < n_items; i++ {
		lon := rng.range_f64(-179.0, 179.0)
		lat := rng.range_f64(-85.0, 85.0)
		dlon := if (i % 4) == 0 { 0.0 } else { rng.range_f64(0.0, 0.5) }
		dlat := if (i % 4) == 0 { 0.0 } else { rng.range_f64(0.0, 0.5) }
		b := new_geo_bounds(c84, lat, lat + dlat, lon, lon + dlon) or {
			idx.destroy()
			errors.destroy_error(err)
			assert false
			return
		}
		idx.insert(b, i) or {
			idx.destroy()
			errors.destroy_error(err)
			assert false
			return
		}
		items << SpatialIndexItem[int]{
			bounds: b
			item:   i
		}
	}
	idx.verify_invariants() or {
		idx.destroy()
		errors.destroy_error(err)
		assert false
		return
	}
	run_1500_queries(mut idx, items, c84, mut rng)
	idx.destroy()
}

fn test_geo_laws_spatial_index_1500_random_fanouts() {
	c84 := crs_wgs84_lon_lat()
	mut rng := SplitMix64{
		state: 0x0123456789abcdef
	}
	fanouts := [4, 5, 8]!
	for fi := 0; fi < fanouts.len; fi++ {
		run_1500_fanout_case(fanouts[fi], c84, mut rng)
	}
}

fn assert_fc_roundtrip_equal(fc1 &FeatureCollection, fc2 &FeatureCollection) {
	assert fc1.len() == fc2.len()
	for i := 0; i < fc1.len(); i++ {
		f1 := fc1.feature_at(i) or {
			errors.destroy_error(err)
			assert false
			return
		}
		f2 := fc2.feature_at(i) or {
			errors.destroy_error(err)
			assert false
			return
		}
		assert f1.has_id() == f2.has_id()
		assert f1.id() == f2.id()
		g1 := f1.geometry()
		g2 := f2.geometry()
		assert g1.kind() == g2.kind()
		assert g1.coord_count() == g2.coord_count()
		assert g1.ring_count() == g2.ring_count()
		v1 := g1.coords_view()
		v2 := g2.coords_view()
		for k := 0; k < v1.len; k++ {
			assert v1[k].c0() == v2[k].c0()
			assert v1[k].c1() == v2[k].c1()
			assert v1[k].has_z() == v2[k].has_z()
			if v1[k].has_z() {
				assert v1[k].c2() == v2[k].c2()
			}
		}
		assert f1.property_count() == f2.property_count()
		for p_idx := 0; p_idx < f1.property_count(); p_idx++ {
			p1 := f1.property_at(p_idx) or {
				errors.destroy_error(err)
				assert false
				return
			}
			p2 := f2.property_at(p_idx) or {
				errors.destroy_error(err)
				assert false
				return
			}
			assert p1.key() == p2.key()
			assert p1.kind() == p2.kind()
			match p1.kind() {
				.bool_val {
					assert (p1.as_bool() or { false }) == (p2.as_bool() or { true })
				}
				.i64_val {
					assert (p1.as_i64() or { -1 }) == (p2.as_i64() or { -2 })
				}
				.f64_val {
					assert (p1.as_f64() or { 0.0 }) == (p2.as_f64() or { 1.0 })
				}
				.string_val {
					s1 := p1.as_string() or { '' }
					s2 := p2.as_string() or { '' }
					assert s1 == s2
				}
				else {}
			}
		}
	}
}

fn test_geo_laws_geojson_roundtrip() {
	lim := GeoJsonLimits{
		json_limits:             cjson.JsonLimits{
			max_bytes:        16384
			max_depth:        16
			max_tokens:       1024
			max_string_bytes: 512
			max_members:      64
		}
		max_features:            16
		max_coords_per_geometry: 64
		max_rings_per_polygon:   8
		max_properties:          16
	}
	raw := '{"type":"FeatureCollection","features":[{"type":"Feature","id":"p1","geometry":{"type":"Point","coordinates":[12.4964,41.9028,42.5]},"properties":{"name":"Rome","pop":2800000,"active":true,"note":null}},{"type":"Feature","geometry":{"type":"MultiPoint","coordinates":[[0,0],[1,1]]},"properties":{}},{"type":"Feature","geometry":{"type":"LineString","coordinates":[[-10,-10],[10,10]]},"properties":{}},{"type":"Feature","geometry":{"type":"Polygon","coordinates":[[[0,0],[10,0],[10,10],[0,10],[0,0]],[[2,2],[4,2],[4,4],[2,4],[2,2]]]},"properties":{}}]}'.bytes()
	mut dst := []u8{len: 8192}
	defer {
		unsafe {
			raw.free()
			dst.free()
		}
	}
	mut fc1 := parse_geojson(raw, lim, .reject) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		fc1.destroy()
	}
	n := encode_geojson_into(&fc1, mut dst, lim, .minimal) or {
		errors.destroy_error(err)
		assert false
		return
	}
	mut fc2 := parse_geojson(dst[..n], lim, .reject) or {
		errors.destroy_error(err)
		assert false
		return
	}
	defer {
		fc2.destroy()
	}
	assert_fc_roundtrip_equal(&fc1, &fc2)
}
