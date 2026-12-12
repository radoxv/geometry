module geometry

import base.errors
import kernels.units
import math

fn expect_err_code(err IError, expected int) {
	assert errors.code_of(err) == expected
	errors.destroy_error(err)
}

fn test_geometry_version_parity() {
	assert version == '0.1.0'
}

fn test_point2_and_point3_ops() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()
	sec := units.unit_second()
	cel := units.unit_celsius()

	if _ := new_point2(math.nan(), 0.0, m) {
		assert false
	} else {
		expect_err_code(err, err_invalid_coords)
	}
	if _ := new_point2(0.0, math.inf(1), m) {
		assert false
	} else {
		expect_err_code(err, err_invalid_coords)
	}
	if _ := new_point2(0.0, 0.0, units.Unit{}) {
		assert false
	} else {
		expect_err_code(err, err_invalid_unit)
	}
	if _ := new_point2(0.0, 0.0, sec) {
		assert false
	} else {
		expect_err_code(err, err_invalid_unit)
	}
	if _ := new_point2(0.0, 0.0, cel) {
		assert false
	} else {
		expect_err_code(err, err_invalid_unit)
	}

	a := new_point2(0.0, 0.0, m)!
	b := new_point2(3.0, 4.0, m)!
	assert a.is_valid() && b.is_valid()
	assert b.x() == 3.0 && b.y() == 4.0 && b.unit().scale() == m.scale()
	assert a.distance(b)!.value() == 5.0

	b_same := b.convert(m)!
	assert b_same.x() == 3.0 && b_same.y() == 4.0
	b_km := b.convert(km)!
	assert math.abs(b_km.x() - 0.003) < 1e-12 && math.abs(b_km.y() - 0.004) < 1e-12

	big_a := new_point2(0.0, 0.0, m)!
	big_b := new_point2(3e150, 4e150, m)!
	assert math.abs(big_a.distance(big_b)!.value() - 5e150) / 5e150 < 1e-15

	tiny_b := new_point2(3e-150, 4e-150, m)!
	assert math.abs(big_a.distance(tiny_b)!.value() - 5e-150) / 5e-150 < 1e-15

	if _ := a.distance(b_km) {
		assert false
	} else {
		expect_err_code(err, err_unit_mismatch)
	}
	if _ := (Point2{}).distance(a) {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}

	p3a := new_point3(0.0, 0.0, 0.0, m)!
	p3b := new_point3(2e150, 3e150, 6e150, m)!
	assert math.abs(p3a.distance(p3b)!.value() - 7e150) / 7e150 < 1e-15
	p3_km := p3b.convert(km)!
	assert math.abs(p3_km.z() - 6e147) / 6e147 < 1e-15
	if _ := (Point3{}).convert(km) {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}

	seg := new_segment2(a, b)!
	assert seg.is_valid() && seg.length()!.value() == 5.0
	sb := seg.bounds()!
	assert sb.min_x() == 0.0 && sb.max_x() == 3.0 && sb.min_y() == 0.0 && sb.max_y() == 4.0
	if _ := new_segment2(a, a) {
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}
	if _ := (Segment2{}).length() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
}

fn test_bounds2_and_bounds3_ops() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()

	if _ := new_bounds2(5.0, 0.0, 2.0, 4.0, m) {
		assert false
	} else {
		expect_err_code(err, err_invalid_coords)
	}
	if _ := new_bounds3(0.0, 0.0, 5.0, 1.0, 1.0, 2.0, m) {
		assert false
	} else {
		expect_err_code(err, err_invalid_coords)
	}

	ba := new_bounds2(0.0, 0.0, 3.0, 2.0, m)!
	bb := new_bounds2(1.0, 1.0, 4.0, 3.0, m)!
	bc := new_bounds2(3.0, 2.0, 5.0, 5.0, m)!
	bd := new_bounds2(10.0, 10.0, 12.0, 12.0, m)!

	assert ba.width()!.value() == 3.0 && ba.height()!.value() == 2.0
	area := ba.area()!
	assert area.value() == 6.0 && area.unit().dimension().length == 2
	assert ba.intersects(bb)!
	assert ba.intersects(bc)!
	assert !ba.intersects(bd)!

	inter, has_inter := ba.intersection(bb)!
	assert has_inter && inter.min_x() == 1.0 && inter.max_x() == 3.0
	_, no_inter := ba.intersection(bd)!
	assert !no_inter

	uni := ba.union(bd)!
	assert uni.min_x() == 0.0 && uni.max_x() == 12.0
	assert uni.contains_bounds(ba)! && uni.contains_bounds(bd)!

	exp := ba.expand(1.0)!
	assert exp.min_x() == -1.0 && exp.max_x() == 4.0
	if _ := ba.expand(-0.5) {
		assert false
	} else {
		expect_err_code(err, err_invalid_coords)
	}

	assert ba.distance_to_point(new_point2(1.5, 1.0, m)!)!.value() == 0.0
	assert ba.distance_to_point(new_point2(6.0, 6.0, m)!)!.value() == 5.0

	ba_km := ba.convert(km)!
	assert math.abs(ba_km.max_x() - 0.003) < 1e-12

	b3 := new_bounds3(0.0, 0.0, 0.0, 2.0, 3.0, 4.0, m)!
	vol := b3.volume()!
	assert vol.value() == 24.0 && vol.unit().dimension().length == 3
	assert b3.contains_point(new_point3(2.0, 3.0, 4.0, m)!)!
	assert b3.distance_to_point(new_point3(5.0, 7.0, 4.0, m)!)!.value() == 5.0
	if _ := (Bounds2{}).area() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
}

fn test_predicates_shewchuk_exact() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()

	a := new_point2(0.0, 0.0, m)!
	b := new_point2(1e12, 1e12, m)!
	c_col := new_point2(1e12 + 1.0, 1e12 + 1.0, m)!
	c_ccw := new_point2(1e12 + 1.0, 1e12 + 1.0 + 1e-3, m)!
	c_cw := new_point2(1e12 + 1.0, 1e12 + 1.0 - 1e-3, m)!

	assert orient2d(a, b, c_col)! == .collinear
	assert orient2d(a, b, c_ccw)! == .counter_clockwise
	assert orient2d(a, b, c_cw)! == .clockwise

	// Extreme scales: huge and tiny work via power-of-2 normalization; extreme span on same edge fails closed.
	assert orient2d(new_point2(0.0, 0.0, m)!, new_point2(1e150, 0.0, m)!, new_point2(0.0,
		1e150, m)!)! == .counter_clockwise
	assert orient2d(new_point2(0.0, 0.0, m)!, new_point2(1e-150, 0.0, m)!, new_point2(0.0,
		1e-150, m)!)! == .counter_clockwise
	if _ := orient2d(new_point2(1e200, 1e200, m)!, new_point2(2e200, 2e200, m)!, new_point2(1e-200,
		1e-200, m)!)
	{
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	if _ := orient2d(new_point2(1.0, 1.0, m)!, new_point2(2.0, 2.0, m)!, new_point2(1e-300,
		1e-300, m)!)
	{
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	if _ := orient2d(a, b, new_point2(0.0, 0.0, km)!) {
		assert false
	} else {
		expect_err_code(err, err_unit_mismatch)
	}

	// Incircle exactness & 6-permutation invariance.
	p0 := new_point2(0.0, 0.0, m)!
	p1 := new_point2(1.0, 0.0, m)!
	p2 := new_point2(1.0, 1.0, m)!
	p3 := new_point2(0.0, 1.0, m)!
	assert incircle(p0, p1, p2, p3)! == .on_boundary
	assert incircle(p0, p2, p1, p3)! == .on_boundary
	assert incircle(p2, p1, p0, p3)! == .on_boundary
	assert incircle(p0, p1, p2, new_point2(0.5, 0.5, m)!)! == .inside
	assert incircle(p0, p1, p2, new_point2(2.0, 2.0, m)!)! == .outside
	if _ := incircle(p0, new_point2(1.0, 1.0, m)!, new_point2(2.0, 2.0, m)!, p3) {
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}

	// Segment intersections.
	s_diag1 := new_segment2(p0, p2)!
	s_diag2 := new_segment2(p1, p3)!
	si_prop := segment_intersection(s_diag1, s_diag2)!
	assert si_prop.is_valid() && si_prop.kind() == .proper && si_prop.has_point()
	ip := si_prop.point() or { return error('missing proper point') }
	assert math.abs(ip.x() - 0.5) < 1e-12 && math.abs(ip.y() - 0.5) < 1e-12

	s_touch := new_segment2(p2, new_point2(2.0, 2.0, m)!)!
	si_touch := segment_intersection(s_diag1, s_touch)!
	assert si_touch.kind() == .touching && si_touch.has_point()
	tp := si_touch.point() or { return error('missing touch point') }
	assert tp.x() == 1.0 && tp.y() == 1.0

	s_over1 := new_segment2(new_point2(0.0, 0.0, m)!, new_point2(3.0, 0.0, m)!)!
	s_over2 := new_segment2(new_point2(1.0, 0.0, m)!, new_point2(4.0, 0.0, m)!)!
	si_over := segment_intersection(s_over1, s_over2)!
	assert si_over.kind() == .collinear_overlap && !si_over.has_point()

	s_disj := new_segment2(new_point2(4.0, 0.0, m)!, new_point2(5.0, 0.0, m)!)!
	si_disj := segment_intersection(s_over1, s_disj)!
	assert si_disj.kind() == .disjoint && !si_disj.has_point()
}

fn test_polygon2_and_convex_hull() ! {
	m := units.unit_meter()

	// Closing duplicate trimmed.
	v_closed := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4.0, 0.0, m)!,
		new_point2(4.0, 3.0, m)!,
		new_point2(0.0, 3.0, m)!,
		new_point2(0.0, 0.0, m)!,
	]
	defer {
		unsafe { v_closed.free() }
	}
	mut poly := new_polygon2(v_closed)!
	defer {
		poly.destroy()
	}
	assert poly.is_valid() && poly.len() == 4
	assert poly.winding()! == .counter_clockwise
	assert math.abs(poly.signed_area()! - 12.0) < 1e-12
	assert math.abs(poly.area()!.value() - 12.0) < 1e-12
	assert math.abs(poly.perimeter()!.value() - 14.0) < 1e-12
	assert poly.contains_point(new_point2(2.0, 1.5, m)!)! == .inside
	assert poly.contains_point(new_point2(2.0, 0.0, m)!)! == .on_boundary
	assert poly.contains_point(new_point2(0.0, 0.0, m)!)! == .on_boundary
	assert poly.contains_point(new_point2(5.0, 1.5, m)!)! == .outside

	// Translated triangle at (2^52, 2^52) — exact winding() despite float cancellation!
	big := f64(i64(1) << 52)
	v_big := [
		new_point2(big, big, m)!,
		new_point2(big + 1.0, big, m)!,
		new_point2(big, big + 1.0, m)!,
	]
	defer {
		unsafe { v_big.free() }
	}
	mut p_big := new_polygon2(v_big)!
	defer {
		p_big.destroy()
	}
	assert p_big.winding()! == .counter_clockwise
	assert math.abs(p_big.signed_area()! - 0.5) < 1e-12

	// Bowtie self-intersection rejected.
	v_bow := [
		new_point2(0.0, 0.0, m)!,
		new_point2(2.0, 2.0, m)!,
		new_point2(2.0, 0.0, m)!,
		new_point2(0.0, 2.0, m)!,
	]
	defer {
		unsafe { v_bow.free() }
	}
	if mut bad := new_polygon2(v_bow) {
		bad.destroy()
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}

	// Convex hull.
	pts := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4.0, 0.0, m)!,
		new_point2(2.0, 1.0, m)!,
		new_point2(4.0, 3.0, m)!,
		new_point2(0.0, 3.0, m)!,
	]
	defer {
		unsafe { pts.free() }
	}
	mut hull := convex_hull(pts)!
	defer {
		hull.destroy()
	}
	assert hull.len() == 4 && hull.winding()! == .counter_clockwise

	// Idempotent destroy & zero-value fail-closed.
	poly.destroy()
	poly.destroy()
	assert !poly.is_valid()
	if _ := (Polygon2{}).winding() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
}

fn test_grid_negative_coords_and_atomicity() ! {
	m := units.unit_meter()
	mut g := new_grid[int](GridConfig{
		cell_size:       1.0
		unit:            m
		max_items:       4
		bucket_count:    8
		max_item_cells:  16
		max_query_cells: 16
	})!
	defer {
		g.destroy()
	}

	// Negative coordinates including subnormal -1e-320 -> cell -1.
	g.insert(new_bounds2(-1e-320, -1e-320, -1e-320, -1e-320, m)!, 1)!
	g.insert(new_bounds2(-2.5, -1.5, 0.5, 0.5, m)!, 2)!
	g.insert(new_bounds2(5.0, 5.0, 6.0, 6.0, m)!, 3)!
	assert g.len() == 3

	q := new_bounds2(-0.5, -0.5, 0.2, 0.2, m)!
	assert g.count_query(q)! == 2
	mut small_dst := []GridHit[int]{len: 1}
	defer {
		unsafe { small_dst.free() }
	}
	small_dst[0] = GridHit[int]{
		item: 999
	}
	if _ := g.query_into(q, mut small_dst) {
		assert false
	} else {
		expect_err_code(err, err_buffer_too_small)
	}
	assert small_dst[0].item == 999

	mut dst := []GridHit[int]{len: 4}
	defer {
		unsafe { dst.free() }
	}
	n := g.query_into(q, mut dst)!
	assert n == 2

	// max_item_cells exceeded leaves grid unchanged.
	if _ := g.insert(new_bounds2(0.0, 0.0, 10.0, 10.0, m)!, 4) {
		assert false
	} else {
		expect_err_code(err, err_limit_exceeded)
	}
	assert g.len() == 3

	g.clear()
	assert g.len() == 0 && g.count_query(q)! == 0
	g.destroy()
	g.destroy()
	assert !g.is_valid()
}

fn test_rtree_dynamic_bulk_and_knn() ! {
	m := units.unit_meter()
	cfg := RTreeConfig{
		unit:        m
		max_entries: 4
		max_items:   64
	}
	mut rt := new_rtree[int](cfg)!
	defer {
		rt.destroy()
	}

	mut items := []RTreeItem[int]{cap: 30}
	defer {
		unsafe { items.free() }
	}
	for i := 0; i < 30; i++ {
		x0 := f64(i % 6) * 2.0
		y0 := f64(i / 6) * 2.0
		b := new_bounds2(x0, y0, x0 + 1.0, y0 + 1.0, m)!
		rt.insert(b, i + 1)!
		items << RTreeItem[int]{
			bounds: b
			item:   i + 1
		}
	}
	assert rt.len() == 30 && rt.height() >= 3
	rt.verify_invariants()!

	mut bulk := bulk_load_rtree[int](cfg, items)!
	defer {
		bulk.destroy()
	}
	assert bulk.len() == 30 && bulk.height() >= 3
	bulk.verify_invariants()!

	q := new_bounds2(0.5, 0.5, 4.5, 4.5, m)!
	assert rt.count_query(q)! == bulk.count_query(q)!

	mut knn_dst := []NearestHit[int]{len: 3}
	defer {
		unsafe { knn_dst.free() }
	}
	kn := rt.nearest_into(new_point2(0.5, 0.5, m)!, 3, mut knn_dst)!
	assert kn == 3 && knn_dst[0].item == 1 && knn_dst[0].distance == 0.0

	// Undersized dst leaves dst untouched.
	mut tiny_dst := []NearestHit[int]{len: 1}
	defer {
		unsafe { tiny_dst.free() }
	}
	tiny_dst[0] = NearestHit[int]{
		item: 777
	}
	if _ := rt.nearest_into(new_point2(0.5, 0.5, m)!, 2, mut tiny_dst) {
		assert false
	} else {
		expect_err_code(err, err_buffer_too_small)
	}
	assert tiny_dst[0].item == 777

	rt.clear()
	assert rt.len() == 0 && rt.height() == 0
	rt.verify_invariants()!
	rt.destroy()
	rt.destroy()
	assert !rt.is_valid()
}

fn test_phase4_review_regressions() ! {
	m := units.unit_meter()

	// 1. Exact frexp/ldexp scaling in convert() and Bounds3.volume()
	u_tiny := units.new_unit(units.Dimension{ length: 1 }, 1e-200, 0.0)!
	u_huge := units.new_unit(units.Dimension{ length: 1 }, 1e200, 0.0)!
	p_conv := new_point2(1e200, 1e200, u_tiny)!.convert(u_huge)!
	assert math.abs(p_conv.x() - 1e-200) <= 1e-215 && math.abs(p_conv.y() - 1e-200) <= 1e-215

	b3_vol := new_bounds3(0.0, 0.0, 0.0, 1e-200, 1e-200, 1e200, m)!.volume()!
	assert math.abs(b3_vol.value() - 1e-200) <= 1e-215

	// 2. Cyclic orient2d invariance with extreme mixed-magnitude edge lengths
	pa := new_point2(0.0, 0.0, m)!
	pb := new_point2(math.ldexp(1.0, -500), math.ldexp(1.0, -500), m)!
	pc := new_point2(1.0, 2.0, m)!
	o_abc := orient2d(pa, pb, pc)!
	assert o_abc == .counter_clockwise
	assert orient2d(pb, pc, pa)! == o_abc
	assert orient2d(pc, pa, pb)! == o_abc
	assert orient2d(pa, pc, pb)! == .clockwise

	// 3. Scaled segment_intersection at extreme coordinates (no midpoint fallback)
	s := math.ldexp(1.0, 600)
	seg1 := new_segment2(new_point2(0.0, 0.0, m)!, new_point2(4.0 * s, 0.0, m)!)!
	seg2 := new_segment2(new_point2(s, -s, m)!, new_point2(s, s, m)!)!
	si := segment_intersection(seg1, seg2)!
	assert si.kind() == .proper && si.has_point()
	ipt := si.point() or { return error('missing intersection point') }
	assert ipt.x() == s && ipt.y() == 0.0

	// 4. Error-free product expansion in Polygon2.signed_area()
	c27 := math.ldexp(1.0, 27)
	v_c27 := [
		new_point2(0.0, 0.0, m)!,
		new_point2(c27, c27 - 1.0, m)!,
		new_point2(c27 + 1.0, c27, m)!,
	]
	defer {
		unsafe { v_c27.free() }
	}
	mut p_c27 := new_polygon2(v_c27)!
	defer {
		p_c27.destroy()
	}
	assert p_c27.signed_area()! == 0.5

	// 5. Grid unsigned cell-span arithmetic on [-2^62, +2^62] (no signed overflow UB)
	mut g := new_grid[int](GridConfig{
		cell_size:       1.0
		unit:            m
		max_items:       4
		bucket_count:    8
		max_item_cells:  16
		max_query_cells: 16
	})!
	defer {
		g.destroy()
	}
	big_span := math.ldexp(1.0, 62)
	if _ := g.count_query(new_bounds2(-big_span, 0.0, big_span, 0.0, m)!) {
		assert false
	} else {
		assert errors.code_of(err) == err_limit_exceeded || errors.code_of(err) == err_overflow
		errors.destroy_error(err)
	}

	// 6. RTree.nearest_into ULP-tie deterministic ID ordering & atomic late-overflow dst preservation
	rt_cfg := RTreeConfig{
		unit:        m
		max_entries: 4
		max_items:   16
	}
	mut rt := new_rtree[int](rt_cfg)!
	defer {
		rt.destroy()
	}
	u := math.nextafter(1.5, 2.0)
	for i := 0; i < 6; i++ {
		x0 := if i == 5 { 1.5 } else { f64(i) * 10.0 + u }
		rt.insert(new_bounds2(x0, 0.0, x0 + 1.0, 1.0, m)!, i)!
	}
	mut knn := []NearestHit[int]{len: 2}
	defer {
		unsafe { knn.free() }
	}
	kn := rt.nearest_into(new_point2(0.0, 0.0, m)!, 2, mut knn)!
	assert kn == 2 && knn[0].item == 5 && knn[0].distance == 1.5 && knn[1].item == 0
		&& knn[1].distance == u

	// Late-overflow: item 0 is at distance 0, item 1 is at distance 2e308 (overflows)
	mut rt_ovf := new_rtree[int](rt_cfg)!
	defer {
		rt_ovf.destroy()
	}
	rt_ovf.insert(new_bounds2(0.0, 0.0, 1.0, 1.0, m)!, 10)!
	rt_ovf.insert(new_bounds2(1e308, 0.0, 1e308, 1.0, m)!, 20)!
	mut ovf_dst := []NearestHit[int]{len: 2}
	defer {
		unsafe { ovf_dst.free() }
	}
	ovf_dst[0] = NearestHit[int]{
		item: 888
	}
	ovf_dst[1] = NearestHit[int]{
		item: 999
	}
	if _ := rt_ovf.nearest_into(new_point2(-1e308, 0.0, m)!, 2, mut ovf_dst) {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	assert ovf_dst[0].item == 888 && ovf_dst[1].item == 999
}
