module main

import base.errors
import codec.json as cjson
import geometry
import geometry.geo
import geometry.spatial
import kernels.units
import math

fn run_core_geometry() ! {
	m := units.unit_meter()

	// 1. Point2/Point3 overflow-safe hypot distance + Shewchuk exact predicates.
	a := geometry.new_point2(0.0, 0.0, m)!
	b := geometry.new_point2(3.0, 4.0, m)!
	c := geometry.new_point2(0.0, 4.0, m)!
	d := a.distance(b)!
	assert math.abs(d.value() - 5.0) < 1e-12
	assert geometry.orient2d(a, b, c)! == .counter_clockwise
	p_in := geometry.new_point2(1.0, 1.0, m)!
	assert geometry.incircle(a, b, c, p_in)! == .inside

	// 2. Polygon2 + convex_hull (idempotent destroy() under -gc none).
	pts := [
		geometry.new_point2(0.0, 0.0, m)!,
		geometry.new_point2(4.0, 0.0, m)!,
		geometry.new_point2(1.5, 1.5, m)!,
		geometry.new_point2(4.0, 4.0, m)!,
		geometry.new_point2(0.0, 4.0, m)!,
	]
	defer {
		unsafe { pts.free() }
	}
	mut hull := geometry.convex_hull(pts)!
	defer {
		hull.destroy()
	}
	assert hull.len() == 4
	area_q := hull.area()!
	assert math.abs(area_q.value() - 16.0) < 1e-12
	hull_diam := hull.diameter()!
	hull_width := hull.width()!
	hull_obb_a := hull.min_area_bounding_box()!
	hull_obb_p := hull.min_perimeter_bounding_box()!
	assert math.abs(hull_diam.distance()!.value() - math.sqrt(32.0)) < 1e-12
	assert math.abs(hull_width.distance()!.value() - 4.0) < 1e-12
	assert math.abs(hull_obb_a.area()!.value() - 16.0) < 1e-12
	assert math.abs(hull_obb_p.perimeter()!.value() - 16.0) < 1e-12

	// 3. Negative-coordinate Grid[int] and Morton-ordered bulk_load_rtree[int] + k-NN.
	g_cfg := geometry.GridConfig{
		cell_size:       2.0
		unit:            m
		max_items:       16
		bucket_count:    32
		max_item_cells:  16
		max_query_cells: 64
	}
	mut grid := geometry.new_grid[int](g_cfg)!
	defer {
		grid.destroy()
	}
	neg_box := geometry.new_bounds2(-3.0, -3.0, -1.0, -1.0, m)!
	grid.insert(neg_box, 101)!
	mut g_hits := []geometry.GridHit[int]{len: 4}
	defer {
		unsafe { g_hits.free() }
	}
	gn := grid.query_into(neg_box, mut g_hits)!
	assert gn == 1 && g_hits[0].item == 101

	rt_cfg := geometry.RTreeConfig{
		unit:        m
		max_entries: 4
		max_items:   16
	}
	rt_items := [
		geometry.RTreeItem[int]{
			bounds: neg_box
			item:   101
		},
		geometry.RTreeItem[int]{
			bounds: geometry.new_bounds2(5.0, 5.0, 6.0, 6.0, m)!
			item:   202
		},
	]
	defer {
		unsafe { rt_items.free() }
	}
	mut rtree := geometry.bulk_load_rtree[int](rt_cfg, rt_items)!
	defer {
		rtree.destroy()
	}
	rtree.verify_invariants()!
	mut nn := []geometry.NearestHit[int]{len: 2}
	defer {
		unsafe { nn.free() }
	}
	kn := rtree.nearest_into(geometry.new_point2(-2.0, -2.0, m)!, 2, mut nn)!
	assert kn == 2 && nn[0].item == 101
}

fn run_geo_crs_and_bounds() ! {
	crs84 := geo.crs_wgs84_lon_lat()
	epsg4326 := geo.crs_epsg4326()
	epsg3857 := geo.crs_epsg3857()
	ecef := geo.crs_wgs84_ecef()

	rome := geo.new_geo_point(crs84, 12.4964, 41.9028)!
	rome_4326 := crs84.transform(rome, epsg4326)!
	assert math.abs(rome_4326.c0() - 41.9028) < 1e-12
	rome_3857 := crs84.transform(rome, epsg3857)!
	rome_rt := epsg3857.transform(rome_3857, crs84)!
	assert math.abs(rome_rt.c0() - 12.4964) < 1e-11

	utm := geo.crs_utm(33, .north)!
	rome_utm := crs84.transform(rome, utm)!
	rome_utm_rt := utm.transform(rome_utm, crs84)!
	assert math.abs(rome_utm_rt.c1() - 41.9028) < 1e-8

	enu := geo.crs_local_enu(rome)!
	rome_ecef := crs84.transform(rome, ecef)!
	rome_enu := ecef.transform(rome_ecef, enu)!
	assert math.abs(rome_enu.c0()) < 1e-7 && math.abs(rome_enu.c1()) < 1e-7

	paris := geo.new_geo_point(crs84, 2.3522, 48.8566)!
	dist := geo.geodesic_distance(rome, paris, .wgs84_ellipsoid)!
	assert dist.value() > 1_100_000.0 && dist.value() < 1_120_000.0

	// Antimeridian-wrapping GeoBounds.
	wrap_box := geo.new_geo_bounds(crs84, -10.0, 10.0, 170.0, -170.0)!
	assert wrap_box.crosses_antimeridian()
	fiji := geo.new_geo_point(crs84, 178.0, -5.0)!
	assert wrap_box.contains(fiji)!
}

fn run_geo_index_and_geojson() ! {
	crs84 := geo.crs_wgs84_lon_lat()
	wrap_box := geo.new_geo_bounds(crs84, -10.0, 10.0, 170.0, -170.0)!
	s_cfg := geo.SpatialIndexConfig{
		crs:         crs84
		max_entries: 4
		max_items:   16
		order:       .hilbert
	}
	mut idx := geo.new_spatial_index[int](s_cfg)!
	defer {
		idx.destroy()
	}
	idx.insert(wrap_box, 77)!
	mut hits := []geo.SpatialIndexHit[int]{len: 4}
	defer {
		unsafe { hits.free() }
	}
	nh := idx.query_into(geo.new_geo_bounds(crs84, -6.0, -4.0, 175.0, 179.0)!, mut hits)!
	assert nh == 1 && hits[0].item == 77

	// RFC 7946 GeoJSON parse & encode round-trip.
	lim := geo.GeoJsonLimits{
		json_limits:             cjson.JsonLimits{
			max_bytes:        4096
			max_depth:        16
			max_tokens:       256
			max_string_bytes: 256
			max_members:      64
		}
		max_features:            16
		max_coords_per_geometry: 64
		max_rings_per_polygon:   8
		max_properties:          16
	}
	raw := '{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[12.4964,41.9028]},"properties":{"city":"Rome"}}]}'.bytes()
	defer {
		unsafe { raw.free() }
	}
	mut fc := geo.parse_geojson(raw, lim, .reject)!
	defer {
		fc.destroy()
	}
	assert fc.len() == 1
	mut enc_buf := []u8{len: 512}
	defer {
		unsafe { enc_buf.free() }
	}
	enc_len := geo.encode_geojson_into(&fc, mut enc_buf, lim, .minimal)!
	assert enc_len > 0
}

fn run_spatial_module() ! {
	m := units.unit_meter()
	tol := spatial.Tolerance{
		position_tol:  1e-9
		angle_tol_rad: 1e-9
	}
	world := spatial.new_frame_id('world')!
	base := spatial.new_frame_id('base_link')!
	cam := spatial.new_frame_id('camera_link')!

	rz90 := spatial.quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi * 0.5)!
	rx90 := spatial.quaternion_from_axis_angle(1.0, 0.0, 0.0, math.pi * 0.5)!
	r_mat := rz90.to_rotation()!
	assert math.abs(r_mat.determinant()! - 1.0) < 1e-12

	t_wb := spatial.new_transform(world, base, geometry.new_point3(1.0, 2.0, 3.0, m)!, rz90)!
	t_bc := spatial.new_transform(base, cam, geometry.new_point3(4.0, 0.0, 0.0, m)!, rx90)!
	chain := [t_wb, t_bc]
	defer {
		unsafe { chain.free() }
	}
	t_wc := spatial.compose_chain(chain)!
	obs := spatial.new_pose(cam, geometry.new_point3(0.0, 1.0, 2.0, m)!,
		spatial.quaternion_identity())!
	world_pose := spatial.transform(t_wc, obs)!
	assert world_pose.frame().equals(world)
	assert math.abs(world_pose.position().x() - 3.0) < 1e-12
	assert math.abs(world_pose.position().y() - 6.0) < 1e-12
	assert math.abs(world_pose.position().z() - 4.0) < 1e-12
	assert t_wc.compose(t_wc.inverse()!)!.approx_equal(spatial.transform_identity(world, m)!, tol)!
}

fn run() ! {
	assert geometry.version == '0.3.1'
	run_core_geometry()!
	run_geo_crs_and_bounds()!
	run_geo_index_and_geojson()!
	run_spatial_module()!
	println('radoxv/geometry example passed (core + geo + spatial)')
}

fn main() {
	run() or {
		errors.destroy_error(err)
		eprintln('geometry example failed')
		exit(1)
	}
}
