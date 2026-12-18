module geometry

import base.errors
import kernels.units
import math

fn expect_err_code(err IError, expected int) {
	assert errors.code_of(err) == expected
	errors.destroy_error(err)
}

fn test_geometry_version_parity() {
	assert version == '0.3.1'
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

fn assert_convex_bool(p &Polygon2, expected bool) ! {
	got := p.is_convex()!
	assert got == expected
}

fn test_rotating_calipers_core_and_units() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()

	// 1. Axis-aligned 4x3 rectangle: parallel opposite edges, canonical ties.
	rect_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4.0, 0.0, m)!,
		new_point2(4.0, 3.0, m)!,
		new_point2(0.0, 3.0, m)!,
	]
	defer {
		unsafe { rect_v.free() }
	}
	mut rect := new_polygon2(rect_v)!
	defer {
		rect.destroy()
	}
	assert_convex_bool(&rect, true)!

	diam := rect.diameter()!
	assert diam.is_valid() && diam.unit().scale() == m.scale()
	assert math.abs(diam.distance()!.value() - 5.0) < 1e-12
	assert diam.point_a().x() == 0.0 && diam.point_a().y() == 0.0
	assert diam.point_b().x() == 4.0 && diam.point_b().y() == 3.0
	assert diam.index_a() == 0 && diam.index_b() == 2

	w := rect.width()!
	assert w.is_valid() && w.unit().scale() == m.scale()
	assert math.abs(w.distance()!.value() - 3.0) < 1e-12
	assert w.edge_start().x() == 0.0 && w.edge_start().y() == 0.0
	assert w.edge_end().x() == 4.0 && w.edge_end().y() == 0.0
	assert w.antipodal_point().x() == 0.0 && w.antipodal_point().y() == 3.0
	assert w.edge_start_index() == 0 && w.edge_end_index() == 1 && w.antipodal_index() == 3
	assert math.abs(w.normal_x()) < 1e-12 && math.abs(w.normal_y() - 1.0) < 1e-12

	obb_a := rect.min_area_bounding_box()!
	obb_p := rect.min_perimeter_bounding_box()!
	assert obb_a.is_valid() && obb_p.is_valid()
	assert math.abs(obb_a.width()!.value() - 4.0) < 1e-12
	assert math.abs(obb_a.height()!.value() - 3.0) < 1e-12
	assert math.abs(obb_a.area()!.value() - 12.0) < 1e-12
	assert obb_a.area()!.unit().dimension().length == 2
	assert math.abs(obb_a.perimeter()!.value() - 14.0) < 1e-12
	assert obb_a.angle_rad() == 0.0
	assert obb_a.axis_u_x() == 1.0 && obb_a.axis_u_y() == 0.0
	assert obb_a.axis_v_x() == 0.0 && obb_a.axis_v_y() == 1.0
	assert math.abs(obb_a.center().x() - 2.0) < 1e-12 && math.abs(obb_a.center().y() - 1.5) < 1e-12
	cs := obb_a.corners()!
	c0 := obb_a.corner(0)!
	c2 := obb_a.corner(2)!
	assert cs[0].x() == c0.x() && cs[2].x() == c2.x()
	assert math.abs(c0.x()) < 1e-12 && math.abs(c0.y()) < 1e-12
	assert math.abs(c2.x() - 4.0) < 1e-12 && math.abs(c2.y() - 3.0) < 1e-12
	bb := obb_a.bounds()!
	assert math.abs(bb.min_x()) < 1e-12 && math.abs(bb.max_x() - 4.0) < 1e-12
	if _ := obb_a.corner(-1) {
		assert false
	} else {
		expect_err_code(err, err_invalid_config)
	}
	if _ := obb_a.corner(4) {
		assert false
	} else {
		expect_err_code(err, err_invalid_config)
	}

	// 2. CW reversal + cyclic shift + collinear perimeter vertices yield identical canonical results.
	rect_cw_col_v := [
		new_point2(4.0, 3.0, m)!,
		new_point2(4.0, 1.5, m)!,
		new_point2(4.0, 0.0, m)!,
		new_point2(2.0, 0.0, m)!,
		new_point2(1.0, 0.0, m)!,
		new_point2(0.0, 0.0, m)!,
		new_point2(0.0, 3.0, m)!,
		new_point2(2.5, 3.0, m)!,
	]
	defer {
		unsafe { rect_cw_col_v.free() }
	}
	mut rect_cw := new_polygon2(rect_cw_col_v)!
	defer {
		rect_cw.destroy()
	}
	assert_convex_bool(&rect_cw, true)!
	assert rect_cw.winding()! == .clockwise
	diam_cw := rect_cw.diameter()!
	assert diam_cw.distance()!.value() == diam.distance()!.value()
	assert diam_cw.point_a().x() == 0.0 && diam_cw.point_a().y() == 0.0
	assert diam_cw.point_b().x() == 4.0 && diam_cw.point_b().y() == 3.0
	w_cw := rect_cw.width()!
	assert w_cw.distance()!.value() == w.distance()!.value()
	assert w_cw.edge_start().x() == 0.0 && w_cw.edge_end().x() == 4.0
	obb_cw := rect_cw.min_area_bounding_box()!
	assert obb_cw.area()!.value() == obb_a.area()!.value()
	assert obb_cw.angle_rad() == obb_a.angle_rad()

	// 3. 45-degree rotated rectangle in km: OBB area (12 km^2) << AABB area (25 km^2) and unit preserved.
	rot45_v := [
		new_point2(0.0, 0.0, km)!,
		new_point2(3.0, 3.0, km)!,
		new_point2(1.0, 5.0, km)!,
		new_point2(-2.0, 2.0, km)!,
	]
	defer {
		unsafe { rot45_v.free() }
	}
	mut rot45 := new_polygon2(rot45_v)!
	defer {
		rot45.destroy()
	}
	r45_d := rot45.diameter()!
	r45_w := rot45.width()!
	r45_a := rot45.min_area_bounding_box()!
	r45_p := rot45.min_perimeter_bounding_box()!
	assert r45_d.unit().scale() == km.scale()
	assert r45_w.unit().scale() == km.scale()
	assert r45_a.unit().scale() == km.scale()
	assert math.abs(r45_d.distance()!.value() - math.sqrt(26.0)) < 1e-12
	assert math.abs(r45_w.distance()!.value() - 2.0 * math.sqrt(2.0)) < 1e-12
	assert math.abs(r45_a.area()!.value() - 12.0) < 1e-12
	assert math.abs(r45_a.area()!.unit().scale() - 1e6) < 1e-6
	assert math.abs(r45_p.perimeter()!.value() - 10.0 * math.sqrt(2.0)) < 1e-12
	assert math.abs(r45_a.angle_rad() - math.pi * 0.25) < 1e-12

	// 4. Convex quad where min-area OBB (area 50.0, perim 30.0) != min-perimeter OBB (perim ~29.981, area 50.4).
	quad_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(10.0, 0.0, m)!,
		new_point2(8.0, 4.0, m)!,
		new_point2(1.0, 5.0, m)!,
	]
	defer {
		unsafe { quad_v.free() }
	}
	mut quad := new_polygon2(quad_v)!
	defer {
		quad.destroy()
	}
	qa := quad.min_area_bounding_box()!
	qp := quad.min_perimeter_bounding_box()!
	assert math.abs(qa.area()!.value() - 50.0) < 1e-12
	assert math.abs(qa.perimeter()!.value() - 30.0) < 1e-12
	assert math.abs(qp.area()!.value() - 50.4) < 1e-11
	assert qp.perimeter()!.value() < 30.0 - 1e-2
	assert qa.area()!.value() < qp.area()!.value()

	// 5. Exact Exp512 near-tie diameter discrimination: hypot(1e8, 1) rounds to 1e8,
	//    but exact squared distance selects true diagonal (0,0)-(1e8,1) over side (0,0)-(1e8,0).
	thin_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(1e8, 0.0, m)!,
		new_point2(1e8, 1.0, m)!,
		new_point2(0.0, 1.0, m)!,
	]
	defer {
		unsafe { thin_v.free() }
	}
	mut thin := new_polygon2(thin_v)!
	defer {
		thin.destroy()
	}
	td := thin.diameter()!
	assert td.point_a().x() == 0.0 && td.point_a().y() == 0.0
	assert td.point_b().x() == 1e8 && td.point_b().y() == 1.0

	// 6. Extreme scales (1e-150, 1e+150) and large translation (2^52, 2^52).
	big_s := 1e150
	big_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4.0 * big_s, 0.0, m)!,
		new_point2(4.0 * big_s, 3.0 * big_s, m)!,
		new_point2(0.0, 3.0 * big_s, m)!,
	]
	defer {
		unsafe { big_v.free() }
	}
	mut p_big := new_polygon2(big_v)!
	defer {
		p_big.destroy()
	}
	assert math.abs(p_big.diameter()!.distance()!.value() - 5.0 * big_s) / (5.0 * big_s) < 1e-14
	assert math.abs(p_big.width()!.distance()!.value() - 3.0 * big_s) / (3.0 * big_s) < 1e-14
	big_obb := p_big.min_area_bounding_box()!
	assert math.abs(big_obb.area()!.value() - 12e300) / 12e300 < 1e-14

	tiny_s := 1e-150
	tiny_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4.0 * tiny_s, 0.0, m)!,
		new_point2(4.0 * tiny_s, 3.0 * tiny_s, m)!,
		new_point2(0.0, 3.0 * tiny_s, m)!,
	]
	defer {
		unsafe { tiny_v.free() }
	}
	mut p_tiny := new_polygon2(tiny_v)!
	defer {
		p_tiny.destroy()
	}
	assert math.abs(p_tiny.diameter()!.distance()!.value() - 5.0 * tiny_s) / (5.0 * tiny_s) < 1e-14
	assert math.abs(p_tiny.width()!.distance()!.value() - 3.0 * tiny_s) / (3.0 * tiny_s) < 1e-14
	tiny_obb := p_tiny.min_area_bounding_box()!
	assert math.abs(tiny_obb.area()!.value() - 12e-300) / 12e-300 < 1e-14

	off := f64(i64(1) << 52)
	tr_v := [
		new_point2(off, off, m)!,
		new_point2(off + 4.0, off, m)!,
		new_point2(off, off + 3.0, m)!,
	]
	defer {
		unsafe { tr_v.free() }
	}
	mut p_tr := new_polygon2(tr_v)!
	defer {
		p_tr.destroy()
	}
	assert math.abs(p_tr.diameter()!.distance()!.value() - 5.0) < 1e-12
	assert math.abs(p_tr.width()!.distance()!.value() - 2.4) < 1e-12
	assert math.abs(p_tr.min_area_bounding_box()!.area()!.value() - 12.0) < 1e-12
}

fn test_rotating_calipers_fail_closed() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()

	// 1. Non-convex L-shape and subtle concave indentation rejected with err_not_convex.
	l_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4.0, 0.0, m)!,
		new_point2(4.0, 1.0, m)!,
		new_point2(1.0, 1.0, m)!,
		new_point2(1.0, 4.0, m)!,
		new_point2(0.0, 4.0, m)!,
	]
	defer {
		unsafe { l_v.free() }
	}
	mut l_poly := new_polygon2(l_v)!
	defer {
		l_poly.destroy()
	}
	assert_convex_bool(&l_poly, false)!
	if _ := l_poly.diameter() {
		assert false
	} else {
		expect_err_code(err, err_not_convex)
	}
	if _ := l_poly.width() {
		assert false
	} else {
		expect_err_code(err, err_not_convex)
	}
	if _ := l_poly.min_area_bounding_box() {
		assert false
	} else {
		expect_err_code(err, err_not_convex)
	}
	if _ := l_poly.min_perimeter_bounding_box() {
		assert false
	} else {
		expect_err_code(err, err_not_convex)
	}

	// Subtle 1e-12 inward reflex indentation on bottom edge.
	dent_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(2.0, 1e-12, m)!,
		new_point2(4.0, 0.0, m)!,
		new_point2(4.0, 4.0, m)!,
		new_point2(0.0, 4.0, m)!,
	]
	defer {
		unsafe { dent_v.free() }
	}
	mut dent := new_polygon2(dent_v)!
	defer {
		dent.destroy()
	}
	assert_convex_bool(&dent, false)!
	if _ := dent.diameter() {
		assert false
	} else {
		expect_err_code(err, err_not_convex)
	}

	// 2. Zero-value Polygon2{}, post-destroy Polygon2, and zero-value result structs fail closed.
	zero_p := Polygon2{}
	if _ := zero_p.is_convex() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := zero_p.diameter() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := zero_p.width() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := zero_p.min_area_bounding_box() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := zero_p.min_perimeter_bounding_box() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	assert !(PolygonDiameter{}).is_valid()
	assert !(PolygonWidth{}).is_valid()
	assert !(OrientedBox2{}).is_valid()
	if _ := (PolygonDiameter{}).distance() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (PolygonWidth{}).distance() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (OrientedBox2{}).area() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (OrientedBox2{}).perimeter() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (OrientedBox2{}).width() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (OrientedBox2{}).height() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (OrientedBox2{}).corners() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	if _ := (OrientedBox2{}).bounds() {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}

	// 3. Whitebox degenerate / NaN / duplicate / unit-mismatch / multi-winding star fail-closed checks.
	mut bad_two := [new_point2(0.0, 0.0, m)!, new_point2(1.0, 0.0, m)!]
	defer {
		unsafe { bad_two.free() }
	}
	p_two := Polygon2{
		vertices: bad_two
		u:        m
		valid:    true
	}
	if _ := p_two.diameter() {
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}

	mut bad_col := [
		new_point2(0.0, 0.0, m)!,
		new_point2(1.0, 1.0, m)!,
		new_point2(2.0, 2.0, m)!,
	]
	defer {
		unsafe { bad_col.free() }
	}
	p_col := Polygon2{
		vertices: bad_col
		u:        m
		valid:    true
	}
	if _ := p_col.min_area_bounding_box() {
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}

	mut bad_dup := [
		new_point2(0.0, 0.0, m)!,
		new_point2(1.0, 0.0, m)!,
		new_point2(1.0, 0.0, m)!,
		new_point2(0.0, 1.0, m)!,
	]
	defer {
		unsafe { bad_dup.free() }
	}
	p_dup := Polygon2{
		vertices: bad_dup
		u:        m
		valid:    true
	}
	if _ := p_dup.width() {
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}

	mut bad_nan := [
		Point2{
			xv:    math.nan()
			yv:    0.0
			u:     m
			valid: true
		},
		new_point2(1.0, 0.0, m)!,
		new_point2(0.0, 1.0, m)!,
	]
	defer {
		unsafe { bad_nan.free() }
	}
	p_nan := Polygon2{
		vertices: bad_nan
		u:        m
		valid:    true
	}
	if _ := p_nan.diameter() {
		assert false
	} else {
		expect_err_code(err, err_invalid_coords)
	}

	mut bad_unit := [
		new_point2(0.0, 0.0, m)!,
		new_point2(1.0, 0.0, km)!,
		new_point2(0.0, 1.0, m)!,
	]
	defer {
		unsafe { bad_unit.free() }
	}
	p_unit := Polygon2{
		vertices: bad_unit
		u:        m
		valid:    true
	}
	if _ := p_unit.diameter() {
		assert false
	} else {
		expect_err_code(err, err_unit_mismatch)
	}

	// Self-intersecting pentagram (all turns CCW, turning number == 2 -> transitions == 4) rejected.
	mut star_v := []Point2{len: 5}
	defer {
		unsafe { star_v.free() }
	}
	for k := 0; k < 5; k++ {
		ang := 2.0 * math.pi * f64((k * 2) % 5) / 5.0
		star_v[k] = new_point2(math.cos(ang), math.sin(ang), m)!
	}
	p_star := Polygon2{
		vertices: star_v
		u:        m
		valid:    true
	}
	assert_convex_bool(&p_star, false)!
	if _ := p_star.min_area_bounding_box() {
		assert false
	} else {
		expect_err_code(err, err_not_convex)
	}

	// 4. Area overflow at 1e160: min_perimeter_bounding_box succeeds while area() fails closed.
	ov_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(4e160, 0.0, m)!,
		new_point2(4e160, 3e160, m)!,
		new_point2(0.0, 3e160, m)!,
	]
	defer {
		unsafe { ov_v.free() }
	}
	mut p_ov := new_polygon2(ov_v)!
	defer {
		p_ov.destroy()
	}
	ov_box := p_ov.min_perimeter_bounding_box()!
	assert math.abs(ov_box.perimeter()!.value() - 14e160) / 14e160 < 1e-14
	if _ := ov_box.area() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
}

fn test_rotating_calipers_review_regressions() ! {
	m := units.unit_meter()

	// 1. Determinant-one extreme needle triangles (unnormalized exact determinant):
	//    A=(0,0), B=(N, N-1), C=(N+1, N) -> exact det = 1, area = 0.5, min OBB area = 1.0.
	n1 := f64(134_217_733)
	needle1_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(n1, n1 - 1.0, m)!,
		new_point2(n1 + 1.0, n1, m)!,
	]
	defer {
		unsafe { needle1_v.free() }
	}
	mut needle1 := new_polygon2(needle1_v)!
	defer {
		needle1.destroy()
	}
	expected_w1 := 1.0 / math.hypot(n1 + 1.0, n1)
	w1 := needle1.width()!.distance()!.value()
	assert math.abs(w1 - expected_w1) / expected_w1 < 1e-13
	obb1 := needle1.min_area_bounding_box()!
	assert math.abs(obb1.area()!.value() - 1.0) < 1e-12
	// Distant corner at (N+1, N) has ULP > box height, so corners() must fail closed with err_overflow.
	if _ := obb1.corners() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}

	n2 := f64(268_435_456)
	needle2_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(n2, n2 - 1.0, m)!,
		new_point2(n2 + 1.0, n2, m)!,
	]
	defer {
		unsafe { needle2_v.free() }
	}
	mut needle2 := new_polygon2(needle2_v)!
	defer {
		needle2.destroy()
	}
	expected_w2 := 1.0 / math.hypot(n2 + 1.0, n2)
	w2 := needle2.width()!.distance()!.value()
	assert math.abs(w2 - expected_w2) / expected_w2 < 1e-13
	obb2 := needle2.min_area_bounding_box()!
	assert math.abs(obb2.area()!.value() - 1.0) < 1e-12

	// 2^50-scale needle triangle: exact width despite 50-bit cancellation in normalized projection.
	n50_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(968_943_390_787_624.0, 1_048_760_739_551_012.0, m)!,
		new_point2(336_856_419_976_284.0, 364_605_189_008_681.0, m)!,
	]
	defer {
		unsafe { n50_v.free() }
	}
	mut n50 := new_polygon2(n50_v)!
	defer {
		n50.destroy()
	}
	// Exact det = |968943390787624 * 364605189008681 - 1048760739551012 * 336856419976284| = 4958515164536.
	expected_w50 := 4_958_515_164_536.0 / math.hypot(968_943_390_787_624.0, 1_048_760_739_551_012.0)
	w50 := n50.width()!.distance()!.value()
	assert math.abs(w50 - expected_w50) / expected_w50 < 1e-13

	// 2. Translated corner collapse at T = 2^52 + 10: area/width/height exact, corners/bounds fail closed.
	t52 := math.ldexp(1.0, 52) + 10.0
	t52_v := [
		new_point2(t52, t52, m)!,
		new_point2(t52 + 2.0, t52 + 1.0, m)!,
		new_point2(t52 + 3.0, t52 + 2.0, m)!,
	]
	defer {
		unsafe { t52_v.free() }
	}
	mut p_t52 := new_polygon2(t52_v)!
	defer {
		p_t52.destroy()
	}
	box_t52 := p_t52.min_area_bounding_box()!
	assert math.abs(box_t52.area()!.value() - 1.0) < 1e-12
	assert math.abs(box_t52.width()!.value() - math.sqrt(13.0)) < 1e-12
	assert math.abs(box_t52.height()!.value() - 1.0 / math.sqrt(13.0)) < 1e-12
	if _ := box_t52.corners() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	if _ := box_t52.corner(0) {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	if _ := box_t52.bounds() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}

	// 3. Subnormal diameter (u = 2^-1074): exact Exp32 comparison selects strictly longer OA over OB.
	u := math.ldexp(1.0, -1074)
	sub_d_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(15_861_310_656_087.0 * u, 36_720_822_761_359.0 * u, m)!,
		new_point2(7_145_801_265_732.0 * u, 39_356_543_601_677.0 * u, m)!,
	]
	defer {
		unsafe { sub_d_v.free() }
	}
	mut p_sub_d := new_polygon2(sub_d_v)!
	defer {
		p_sub_d.destroy()
	}
	sub_diam := p_sub_d.diameter()!
	assert sub_diam.index_a() == 0 && sub_diam.index_b() == 1

	// 4. Subnormal perimeter triangle (0,0), (7u,0), (0,6u): axis-aligned (26u) beats hypotenuse (28u).
	sub_p_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(7.0 * u, 0.0, m)!,
		new_point2(0.0, 6.0 * u, m)!,
	]
	defer {
		unsafe { sub_p_v.free() }
	}
	mut p_sub_p := new_polygon2(sub_p_v)!
	defer {
		p_sub_p.destroy()
	}
	sub_p_box := p_sub_p.min_perimeter_bounding_box()!
	assert sub_p_box.angle_rad() == 0.0
	assert sub_p_box.width()!.value() == 7.0 * u && sub_p_box.height()!.value() == 6.0 * u

	// 5. Clipped square at a = 8e307, d = 2e307: nonwinning overflowing bevel does not abort optimal query.
	a_big := 8e307
	d_big := 2e307
	clip_v := [
		new_point2(-a_big, -a_big, m)!,
		new_point2(a_big, -a_big, m)!,
		new_point2(a_big, a_big - d_big, m)!,
		new_point2(a_big - d_big, a_big, m)!,
		new_point2(-a_big, a_big, m)!,
	]
	defer {
		unsafe { clip_v.free() }
	}
	mut p_clip := new_polygon2(clip_v)!
	defer {
		p_clip.destroy()
	}
	clip_w := p_clip.width()!.distance()!.value()
	assert math.abs(clip_w - 1.6e308) / 1.6e308 < 1e-14
	clip_obb_a := p_clip.min_area_bounding_box()!
	clip_obb_p := p_clip.min_perimeter_bounding_box()!
	assert math.abs(clip_obb_a.width()!.value() - 1.6e308) / 1.6e308 < 1e-14
	assert math.abs(clip_obb_a.height()!.value() - 1.6e308) / 1.6e308 < 1e-14
	assert clip_obb_a.angle_rad() == 0.0 && clip_obb_p.angle_rad() == 0.0
	clip_cs := clip_obb_a.corners()!
	assert clip_cs[0].x() == -a_big && clip_cs[2].x() == a_big

	// 6. Exact rational tie-breaking for OBB area ((0,0),(6,0),(0,5)) and width ((0,0),(14,0),(7,24)).
	tie_a_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(6.0, 0.0, m)!,
		new_point2(0.0, 5.0, m)!,
	]
	defer {
		unsafe { tie_a_v.free() }
	}
	mut p_tie_a := new_polygon2(tie_a_v)!
	defer {
		p_tie_a.destroy()
	}
	tie_box := p_tie_a.min_area_bounding_box()!
	assert tie_box.angle_rad() == 0.0
	assert math.abs(tie_box.area()!.value() - 30.0) < 1e-12
	assert math.abs(tie_box.perimeter()!.value() - 22.0) < 1e-12

	tie_w_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(14.0, 0.0, m)!,
		new_point2(7.0, 24.0, m)!,
	]
	defer {
		unsafe { tie_w_v.free() }
	}
	mut p_tie_w := new_polygon2(tie_w_v)!
	defer {
		p_tie_w.destroy()
	}
	tie_w := p_tie_w.width()!
	assert math.abs(tie_w.distance()!.value() - 13.44) < 1e-12
	// Smaller supporting-line angle (~1.2870 rad) must beat ~1.8546 rad.
	assert tie_w.edge_start_index() == 2 && tie_w.edge_end_index() == 0

	// 7. Mixed-aspect dyadic rectangle 2^500 x 1: diameter selects true diagonal without underflow.
	big500 := math.ldexp(1.0, 500)
	mix_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(big500, 0.0, m)!,
		new_point2(big500, 1.0, m)!,
		new_point2(0.0, 1.0, m)!,
	]
	defer {
		unsafe { mix_v.free() }
	}
	mut p_mix := new_polygon2(mix_v)!
	defer {
		p_mix.destroy()
	}
	mix_d := p_mix.diameter()!
	assert mix_d.index_a() == 0 && mix_d.index_b() == 2

	// 8. Canonical axis/angle hemisphere consistency near pi (edge along (-1, +2^-56)).
	eps56 := math.ldexp(1.0, -56)
	near_pi_v := [
		new_point2(0.0, 0.0, m)!,
		new_point2(1.0, -eps56, m)!,
		new_point2(1.0, 0.5, m)!,
		new_point2(0.0, 0.5, m)!,
	]
	defer {
		unsafe { near_pi_v.free() }
	}
	mut p_npi := new_polygon2(near_pi_v)!
	defer {
		p_npi.destroy()
	}
	npi_box := p_npi.min_area_bounding_box()!
	assert npi_box.angle_rad() >= 0.0 && npi_box.angle_rad() < math.pi
	assert npi_box.axis_u_y() >= 0.0
}

fn check_has_intersections_int(segs []Segment2) !int {
	res := has_segment_intersections(segs)!
	return if res { 1 } else { 0 }
}

fn test_rtree_str_bulk_load_and_fail_closed() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()

	cfg := RTreeConfig{
		unit:        m
		max_entries: 4
		max_items:   32
	}

	// 1. Fail-closed on .unset BulkLoadPolicy, unit mismatch, invalid bounds, and max_items overflow.
	empty_items := []RTreeItem[int]{}
	if mut rt_bad := bulk_load_rtree_with_policy[int](cfg, empty_items, .unset) {
		rt_bad.destroy()
		assert false
	} else {
		expect_err_code(err, err_invalid_config)
	}

	mut rt_empty := bulk_load_rtree_with_policy[int](cfg, empty_items, .str)!
	defer {
		rt_empty.destroy()
	}
	assert rt_empty.is_valid() && rt_empty.len() == 0 && rt_empty.height() == 0
	rt_empty.verify_invariants()!

	bad_unit_items := [
		RTreeItem[int]{
			bounds: new_bounds2(0.0, 0.0, 1.0, 1.0, km)!
			item:   1
		},
	]
	defer {
		unsafe { bad_unit_items.free() }
	}
	if mut rt_u := bulk_load_rtree_with_policy[int](cfg, bad_unit_items, .str) {
		rt_u.destroy()
		assert false
	} else {
		expect_err_code(err, err_unit_mismatch)
	}

	bad_zero_items := [
		RTreeItem[int]{
			bounds: Bounds2{}
			item:   1
		},
	]
	defer {
		unsafe { bad_zero_items.free() }
	}
	if mut rt_z := bulk_load_rtree_with_policy[int](cfg, bad_zero_items, .str) {
		rt_z.destroy()
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}

	// 2. Single-item and multi-level STR packing preserving original insertion IDs for k-NN ties.
	// Place 24 items in reverse spatial order with equidistant rings around origin (0,0) so
	// insertion-ID tie-breaking is strictly exercised despite physical leaf reordering!
	mut items := []RTreeItem[int]{len: 24}
	defer {
		unsafe { items.free() }
	}
	for i := 0; i < 24; i++ {
		ring := i % 4
		dist := f64(ring + 1) * 5.0
		sx := if (i & 4) == 0 { dist } else { -dist }
		sy := if (i & 8) == 0 { dist } else { -dist }
		items[i] = RTreeItem[int]{
			bounds: new_bounds2(sx - 0.5, sy - 0.5, sx + 0.5, sy + 0.5, m)!
			item:   100 + i
		}
	}
	mut rt_morton := bulk_load_rtree_with_policy[int](cfg, items, .morton)!
	defer {
		rt_morton.destroy()
	}
	mut rt_str := bulk_load_rtree_with_policy[int](cfg, items, .str)!
	defer {
		rt_str.destroy()
	}
	rt_morton.verify_invariants()!
	rt_str.verify_invariants()!
	assert rt_str.len() == 24 && rt_str.height() >= 2

	q := new_bounds2(-12.0, -12.0, 12.0, 12.0, m)!
	assert rt_morton.count_query(q)! == rt_str.count_query(q)!
	mut knn_m := []NearestHit[int]{len: 12}
	mut knn_s := []NearestHit[int]{len: 12}
	defer {
		unsafe {
			knn_m.free()
			knn_s.free()
		}
	}
	origin := new_point2(0.0, 0.0, m)!
	km_n := rt_morton.nearest_into(origin, 12, mut knn_m)!
	ks_n := rt_str.nearest_into(origin, 12, mut knn_s)!
	assert km_n == 12 && ks_n == 12
	for i := 0; i < 12; i++ {
		assert knn_m[i].item == knn_s[i].item && knn_m[i].distance == knn_s[i].distance
	}

	// 3. Overflow-safe centroid at 1e308 (0.5*min + 0.5*max stays finite) and idempotent destroy().
	big_items := [
		RTreeItem[int]{
			bounds: new_bounds2(1e308, 1e308, 1.5e308, 1.5e308, m)!
			item:   1
		},
		RTreeItem[int]{
			bounds: new_bounds2(-1.5e308, -1.5e308, -1e308, -1e308, m)!
			item:   2
		},
	]
	defer {
		unsafe { big_items.free() }
	}
	mut rt_big := bulk_load_rtree_with_policy[int](cfg, big_items, .str)!
	rt_big.verify_invariants()!
	rt_big.destroy()
	rt_big.destroy()
	assert !rt_big.is_valid()
}

fn test_sweep_segment_intersections_and_fail_closed() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()

	assert !(SegmentPairIntersection{}).is_valid()

	// 1. Empty & single-segment slices return false / 0.
	empty_segs := []Segment2{}
	assert check_has_intersections_int(empty_segs)! == 0
	assert count_segment_intersections(empty_segs)! == 0
	one_seg := [new_segment2(new_point2(0.0, 0.0, m)!, new_point2(1.0, 1.0, m)!)!]
	defer {
		unsafe { one_seg.free() }
	}
	assert check_has_intersections_int(one_seg)! == 0
	assert count_segment_intersections(one_seg)! == 0

	// 2. Fail-closed on zero segment and unit mismatch.
	bad_zero := [one_seg[0], Segment2{}]
	defer {
		unsafe { bad_zero.free() }
	}
	if _ := has_segment_intersections(bad_zero) {
		assert false
	} else {
		expect_err_code(err, err_uninitialized)
	}
	bad_unit := [
		one_seg[0],
		new_segment2(new_point2(0.0, 1.0, km)!, new_point2(1.0, 0.0, km)!)!,
	]
	defer {
		unsafe { bad_unit.free() }
	}
	if _ := count_segment_intersections(bad_unit) {
		assert false
	} else {
		expect_err_code(err, err_unit_mismatch)
	}

	// 3. Mixed degenerate set > 32 segments (forces sweep path): vertical, horizontal, collinear
	//    overlap, duplicate segment, T-junction, star vertex, and disjoint parallels.
	mut segs := []Segment2{cap: 48}
	defer {
		unsafe { segs.free() }
	}
	// Pair (0,1): collinear overlap on y=0; Pair (0,2) & (1,2): exact duplicate of seg 0
	segs << new_segment2(new_point2(0.0, 0.0, m)!, new_point2(10.0, 0.0, m)!)!
	segs << new_segment2(new_point2(4.0, 0.0, m)!, new_point2(14.0, 0.0, m)!)!
	segs << new_segment2(new_point2(0.0, 0.0, m)!, new_point2(10.0, 0.0, m)!)!
	// Seg 3: vertical crossing segs 0, 1, 2 at (5, 0)
	segs << new_segment2(new_point2(5.0, -5.0, m)!, new_point2(5.0, 5.0, m)!)!
	// Seg 4: T-junction touching vertical seg 3 at (5, 3)
	segs << new_segment2(new_point2(1.0, 3.0, m)!, new_point2(5.0, 3.0, m)!)!
	// Segs 5..39: 35 strictly disjoint parallel diagonals
	for i := 0; i < 35; i++ {
		off := 20.0 + f64(i) * 2.0
		segs << new_segment2(new_point2(off, 0.0, m)!, new_point2(off + 1.0, 10.0, m)!)!
	}
	assert check_has_intersections_int(segs)! == 1
	// Expected pairs: (0,1),(0,2),(0,3),(1,2),(1,3),(2,3),(3,4) => 7 pairs
	assert count_segment_intersections(segs)! == 7

	// Undersized dst fails atomically leaving sentinel untouched
	sentinel := SegmentPairIntersection{
		idx_a: 99
		idx_b: 100
		valid: false
	}
	mut small_dst := [sentinel, sentinel]
	defer {
		unsafe { small_dst.free() }
	}
	if _ := find_segment_intersections_into(segs, mut small_dst) {
		assert false
	} else {
		expect_err_code(err, err_buffer_too_small)
	}
	assert small_dst[0].index_a() == 99 && small_dst[1].index_a() == 99

	mut dst := []SegmentPairIntersection{len: 8}
	defer {
		unsafe { dst.free() }
	}
	found := find_segment_intersections_into(segs, mut dst)!
	assert found == 7
	// Verify canonical ascending (index_a, index_b) order and exact classifications
	assert dst[0].is_valid() && dst[0].index_a() == 0 && dst[0].index_b() == 1
		&& dst[0].intersection().kind() == .collinear_overlap
	assert dst[1].index_a() == 0 && dst[1].index_b() == 2
		&& dst[1].intersection().kind() == .collinear_overlap
	assert dst[2].index_a() == 0 && dst[2].index_b() == 3
		&& dst[2].intersection().kind() == .proper
	assert dst[6].index_a() == 3 && dst[6].index_b() == 4
		&& dst[6].intersection().kind() == .touching

	// 4. Large polygon (> 32 vertices) exercises Shamos-Hoey validation path in new_polygon2:
	//    simple 64-gon accepted; bow-tie self-intersection and duplicate vertex rejected.
	mut poly_v := []Point2{len: 64}
	defer {
		unsafe { poly_v.free() }
	}
	for i := 0; i < 64; i++ {
		ang := 2.0 * math.pi * f64(i) / 64.0
		poly_v[i] = new_point2(100.0 * math.cos(ang), 100.0 * math.sin(ang), m)!
	}
	mut ok_poly := new_polygon2(poly_v)!
	defer {
		ok_poly.destroy()
	}
	assert ok_poly.len() == 64

	// Swap two adjacent vertices to induce a self-intersection in the 64-gon
	mut bad_poly_v := []Point2{len: 64}
	defer {
		unsafe { bad_poly_v.free() }
	}
	for i := 0; i < 64; i++ {
		bad_poly_v[i] = poly_v[i]
	}
	bad_poly_v[10], bad_poly_v[11] = bad_poly_v[11], bad_poly_v[10]
	if mut p_bad := new_polygon2(bad_poly_v) {
		p_bad.destroy()
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}

	// Duplicate vertex in 64-gon rejected via O(N log N) path
	bad_poly_v[10] = poly_v[10]
	bad_poly_v[11] = poly_v[11]
	bad_poly_v[40] = poly_v[5]
	if mut p_dup := new_polygon2(bad_poly_v) {
		p_dup.destroy()
		assert false
	} else {
		expect_err_code(err, err_degenerate)
	}
}

fn test_sweep_review_regressions() ! {
	m := units.unit_meter()

	// 1. Numerator cancellation (X = 2^54) with partially overlapping collinear segment C:
	//    A=(0,0)->(1,0), B=(-X,-X)->(1,0.5) cross at x=X/(2X+1)~=0.5; C=(-1,0)->(0.25,0) touches A only.
	//    Expected pairs: (0,1) and (0,2) ONLY (never disjoint (1,2)).
	x54 := math.ldexp(1.0, 54)
	mut cancel_segs := []Segment2{cap: 28}
	defer {
		unsafe { cancel_segs.free() }
	}
	cancel_segs << new_segment2(new_point2(0.0, 0.0, m)!, new_point2(1.0, 0.0, m)!)!
	cancel_segs << new_segment2(new_point2(-x54, -x54, m)!, new_point2(1.0, 0.5, m)!)!
	cancel_segs << new_segment2(new_point2(-1.0, 0.0, m)!, new_point2(0.25, 0.0, m)!)!
	for i := 0; i < 24; i++ {
		off := 10.0 + f64(i) * 2.0
		cancel_segs << new_segment2(new_point2(off, 0.0, m)!, new_point2(off + 1.0, 0.0, m)!)!
	}
	assert count_segment_intersections(cancel_segs)! == 2
	mut cancel_dst := []SegmentPairIntersection{len: 4}
	defer {
		unsafe { cancel_dst.free() }
	}
	cn := find_segment_intersections_into(cancel_segs, mut cancel_dst)!
	assert cn == 2
	assert cancel_dst[0].index_a() == 0 && cancel_dst[0].index_b() == 1
		&& cancel_dst[0].intersection().kind() == .proper
	assert cancel_dst[1].index_a() == 0 && cancel_dst[1].index_b() == 2
		&& cancel_dst[1].intersection().kind() == .collinear_overlap

	// 2. Extreme length ratio (1e9) crossing with 24 segments clustered within +-1e-9 of crossing X.
	mut ratio_segs := []Segment2{cap: 28}
	defer {
		unsafe { ratio_segs.free() }
	}
	ratio_segs << new_segment2(new_point2(0.0, 0.0, m)!, new_point2(1.0, 1.0, m)!)!
	ratio_segs << new_segment2(new_point2(-1e9, 1e9 + 1.0, m)!, new_point2(1e9, -1e9 + 1.0, m)!)!
	for i := 0; i < 24; i++ {
		dx := f64(i - 12) * 1e-10
		ratio_segs << new_segment2(new_point2(0.5 + dx, -1.0, m)!, new_point2(0.5 + dx, 2.0, m)!)!
	}
	mut brute_ratio := 0
	for i := 0; i < ratio_segs.len; i++ {
		for j := i + 1; j < ratio_segs.len; j++ {
			if segment_intersection(ratio_segs[i], ratio_segs[j])!.kind() != .disjoint {
				brute_ratio++
			}
		}
	}
	assert count_segment_intersections(ratio_segs)! == brute_ratio

	// 3. Vertical crossing with finite endpoints whose coordinate span overflows f64 (X = 2^1023, Y = 2^100).
	x_big := math.ldexp(1.0, 1023)
	y_big := math.ldexp(1.0, 100)
	mut vert_segs := []Segment2{cap: 28}
	defer {
		unsafe { vert_segs.free() }
	}
	vert_segs << new_segment2(new_point2(-x_big, -y_big, m)!, new_point2(x_big, y_big, m)!)!
	vert_segs << new_segment2(new_point2(0.0, -0.5 * y_big, m)!, new_point2(0.0, 0.5 * y_big, m)!)!
	pad_step := math.ldexp(1.0, 1015)
	for i := 0; i < 24; i++ {
		off := math.ldexp(1.0, 1021) + f64(i) * pad_step
		vert_segs << new_segment2(new_point2(off, 4.0 * y_big, m)!, new_point2(off +
			0.5 * pad_step, 4.0 * y_big, m)!)!
	}
	assert count_segment_intersections(vert_segs)! == 1

	// 4. Subnormal-product 3-way star at u = 2^-538 meeting at exact (u/3, 0): must find all 3 pairs.
	u538 := math.ldexp(1.0, -538)
	mut sub_segs := []Segment2{cap: 28}
	defer {
		unsafe { sub_segs.free() }
	}
	sub_segs << new_segment2(new_point2(-4.0 * u538, 234.0 * u538, m)!, new_point2(1.0 * u538,
		-36.0 * u538, m)!)!
	sub_segs << new_segment2(new_point2(-2.0 * u538, 119.0 * u538, m)!, new_point2(4.0 * u538,
		-187.0 * u538, m)!)!
	sub_segs << new_segment2(new_point2(-4.0 * u538, 195.0 * u538, m)!, new_point2(2.0 * u538,
		-75.0 * u538, m)!)!
	for i := 0; i < 24; i++ {
		off := f64(10 + i * 2) * u538
		sub_segs << new_segment2(new_point2(off, 0.0, m)!, new_point2(off + u538, 0.0, m)!)!
	}
	assert count_segment_intersections(sub_segs)! == 3

	// 5. Nested collinear intervals S_i = (i, 0) -> (2n-i, 0): must report exact n*(n-1)/2 pairs
	//    with O(K) temporary pair storage (no cubic blowup).
	nn := 80
	mut nested := []Segment2{len: nn}
	defer {
		unsafe { nested.free() }
	}
	mut nested_sw := []SweepSeg{len: nn}
	defer {
		unsafe { nested_sw.free() }
	}
	for i := 0; i < nn; i++ {
		nested[i] = new_segment2(new_point2(f64(i), 0.0, m)!, new_point2(f64(2 * nn - i), 0.0, m)!)!
		nested_sw[i] = make_sweep_seg(nested[i], i)
	}
	expected_k := nn * (nn - 1) / 2
	assert count_segment_intersections(nested)! == expected_k
	mut pb := new_pair_buf(nn)
	defer {
		pb.destroy()
	}
	bentley_ottmann_pairs(nested_sw, mut pb)!
	assert pb.len == expected_k
	// Buffer capacity after doubling stays strictly bounded by 2 * K (vs O(N^3) = ~170,000)
	assert pb.data.len <= expected_k * 2
}

fn test_hardening_incircle_stage_a_subnormal_and_sweep_scale() ! {
	m := units.unit_meter()

	// 1. incircle Stage-A must not misclassify exact cocircular points at ~1e-78..1e-80 where
	//    degree-2 terms remain > 1e-290 while degree-4 permanent is subnormal (errbound underflows to 0).
	inc_scales := [1e-78, 1e-79, 1e-80]!
	for sc in inc_scales {
		a := new_point2(0.0, 0.0, m)!
		b := new_point2(3.0 * sc, 0.0, m)!
		c := new_point2(3.0 * sc, 4.0 * sc, m)!
		d := new_point2(0.0, 4.0 * sc, m)!
		assert incircle(a, b, c, d)! == .on_boundary

		p0 := new_point2(5.0 * sc, 0.0, m)!
		p1 := new_point2(3.0 * sc, 4.0 * sc, m)!
		p2 := new_point2(-3.0 * sc, 4.0 * sc, m)!
		p3 := new_point2(-4.0 * sc, 3.0 * sc, m)!
		s0 := new_point2(math.ldexp(p0.x(), 260), math.ldexp(p0.y(), 260), m)!
		s1 := new_point2(math.ldexp(p1.x(), 260), math.ldexp(p1.y(), 260), m)!
		s2 := new_point2(math.ldexp(p2.x(), 260), math.ldexp(p2.y(), 260), m)!
		s3 := new_point2(math.ldexp(p3.x(), 260), math.ldexp(p3.y(), 260), m)!
		assert incircle(p0, p1, p2, p3)! == incircle(s0, s1, s2, s3)!
		// Strict interior and exterior points at the same scale must keep exact sign.
		p_in := new_point2(0.0, 0.0, m)!
		p_out := new_point2(6.0 * sc, 0.0, m)!
		assert incircle(p0, p1, p2, p_in)! == .inside
		assert incircle(p0, p1, p2, p_out)! == .outside
	}
	// Exact dyadic Pythagorean circle at 2^-260..2^-266 (~5.4e-79..8.4e-81): exact cocircularity.
	dyadic_exps := [-260, -262, -264, -266]!
	for de in dyadic_exps {
		sc := math.ldexp(1.0, de)
		p0 := new_point2(5.0 * sc, 0.0, m)!
		p1 := new_point2(3.0 * sc, 4.0 * sc, m)!
		p2 := new_point2(-3.0 * sc, 4.0 * sc, m)!
		p3 := new_point2(-4.0 * sc, 3.0 * sc, m)!
		assert incircle(p0, p1, p2, p3)! == .on_boundary
	}
	// Scale-invariance check across 2^260 power-of-2 scaling at non-dyadic 1e-79 multiples.
	for k := 1; k < 20; k++ {
		sc := 1e-79 * f64(k) * 0.37
		p0 := new_point2(5.0 * sc, 0.0, m)!
		p1 := new_point2(3.0 * sc, 4.0 * sc, m)!
		p2 := new_point2(-4.0 * sc, 3.0 * sc, m)!
		p3 := new_point2(-3.0 * sc, -4.0 * sc, m)!
		s0 := new_point2(math.ldexp(p0.x(), 260), math.ldexp(p0.y(), 260), m)!
		s1 := new_point2(math.ldexp(p1.x(), 260), math.ldexp(p1.y(), 260), m)!
		s2 := new_point2(math.ldexp(p2.x(), 260), math.ldexp(p2.y(), 260), m)!
		s3 := new_point2(math.ldexp(p3.x(), 260), math.ldexp(p3.y(), 260), m)!
		assert incircle(p0, p1, p2, p3)! == incircle(s0, s1, s2, s3)!
	}

	// 2. Sweep-line exact crossing comparison must normalize coordinates unconditionally so
	//    1e-45..1e-60 non-vertical crossings and 1e-130 vertical crossings never spuriously underflow.
	sw_scales := [1e-45, 1e-48, 1e-60]!
	mut sw_segs := []Segment2{len: 30}
	defer {
		unsafe { sw_segs.free() }
	}
	for sc in sw_scales {
		sw_segs[0] = new_segment2(new_point2(0.1 * sc, 0.1 * sc, m)!, new_point2(0.9 * sc,
			0.9 * sc, m)!)!
		sw_segs[1] = new_segment2(new_point2(0.1 * sc, 0.9 * sc, m)!, new_point2(0.9 * sc,
			0.1 * sc, m)!)!
		sw_segs[2] = new_segment2(new_point2(0.1 * sc, 0.3 * sc, m)!, new_point2(0.9 * sc,
			0.7 * sc, m)!)!
		sw_segs[3] = new_segment2(new_point2(0.2 * sc, 0.1 * sc, m)!, new_point2(0.8 * sc,
			0.9 * sc, m)!)!
		sw_segs[4] = new_segment2(new_point2(0.1 * sc, 0.5 * sc, m)!, new_point2(0.9 * sc,
			0.5 * sc, m)!)!
		sw_segs[5] = new_segment2(new_point2(0.5 * sc, 0.1 * sc, m)!, new_point2(0.5 * sc,
			0.9 * sc, m)!)!
		for i := 0; i < 24; i++ {
			off := f64(i + 2) * sc
			sw_segs[6 + i] = new_segment2(new_point2(off, 0.1 * sc, m)!, new_point2(off + 0.3 * sc,
				0.2 * sc, m)!)!
		}
		assert count_segment_intersections(sw_segs)! == 15
	}
	// Vertical crossing exact fallback at 1e-130 (previously skipped normalization because >= 1e-140).
	sc_v := 1e-130
	mut v_segs := []Segment2{len: 29}
	defer {
		unsafe { v_segs.free() }
	}
	v_segs[0] = new_segment2(new_point2(0.5 * sc_v, 0.1 * sc_v, m)!, new_point2(0.5 * sc_v,
		0.9 * sc_v, m)!)!
	v_segs[1] = new_segment2(new_point2(0.1 * sc_v, 0.2 * sc_v, m)!, new_point2(0.9 * sc_v,
		0.8 * sc_v, m)!)!
	v_segs[2] = new_segment2(new_point2(0.1 * sc_v, 0.5 * sc_v, m)!, new_point2(0.9 * sc_v,
		0.5 * sc_v, m)!)!
	v_segs[3] = new_segment2(new_point2(0.1 * sc_v, 0.8 * sc_v, m)!, new_point2(0.9 * sc_v,
		0.2 * sc_v, m)!)!
	v_segs[4] = new_segment2(new_point2(0.5 * sc_v, 0.5 * sc_v, m)!, new_point2(0.9 * sc_v,
		0.6 * sc_v, m)!)!
	for i := 0; i < 24; i++ {
		off := f64(i + 2) * sc_v
		v_segs[5 + i] = new_segment2(new_point2(off, 0.1 * sc_v, m)!, new_point2(off + 0.3 * sc_v,
			0.2 * sc_v, m)!)!
	}
	assert count_segment_intersections(v_segs)! == 10

	// 3. Polygon2.area() must return geometry.err_overflow (180009) when unit^2 scale overflows/underflows,
	//    matching Bounds2.area() and OrientedBox2.area().
	big_u := units.new_unit(units.Dimension{ length: 1 }, 1e200, 0.0)!
	sq_big := [
		new_point2(0.0, 0.0, big_u)!,
		new_point2(1.0, 0.0, big_u)!,
		new_point2(1.0, 1.0, big_u)!,
		new_point2(0.0, 1.0, big_u)!,
	]
	defer {
		unsafe { sq_big.free() }
	}
	mut poly_big := new_polygon2(sq_big)!
	defer {
		poly_big.destroy()
	}
	if _ := poly_big.area() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	tiny_u := units.new_unit(units.Dimension{ length: 1 }, 1e-200, 0.0)!
	sq_tiny := [
		new_point2(0.0, 0.0, tiny_u)!,
		new_point2(1.0, 0.0, tiny_u)!,
		new_point2(1.0, 1.0, tiny_u)!,
		new_point2(0.0, 1.0, tiny_u)!,
	]
	defer {
		unsafe { sq_tiny.free() }
	}
	mut poly_tiny := new_polygon2(sq_tiny)!
	defer {
		poly_tiny.destroy()
	}
	if _ := poly_tiny.area() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}

	// 4. Backtracking edge at 1e-200 scale must be rejected directly by the backtracking guard
	//    without dot-product underflow to -0.0.
	sc_bt := 1e-200
	bt_pts := [
		new_point2(0.0, 0.0, m)!,
		new_point2(3.0 * sc_bt, 0.0, m)!,
		new_point2(1.0 * sc_bt, 0.0, m)!,
		new_point2(0.0, 2.0 * sc_bt, m)!,
	]
	defer {
		unsafe { bt_pts.free() }
	}
	if mut p_bt := new_polygon2(bt_pts) {
		p_bt.destroy()
		assert false
	} else {
		assert err.msg() == 'polygon2 has backtracking edge'
		expect_err_code(err, err_degenerate)
	}

	// 5. Mixed-scale orient2d & incircle must not regress into err_overflow when one term underflows.
	assert orient2d(new_point2(1e-200, 1.0, m)!, new_point2(1.0, 1e-200, m)!, new_point2(0.0,
		0.0, m)!)! == .clockwise
	assert orient2d(new_point2(1.0, 1e-200, m)!, new_point2(1e-200, 1.0, m)!, new_point2(0.0,
		0.0, m)!)! == .counter_clockwise
	mix_tri := [
		new_point2(0.0, 0.0, m)!,
		new_point2(1.0, 1e-200, m)!,
		new_point2(1e-200, 1.0, m)!,
	]
	defer {
		unsafe { mix_tri.free() }
	}
	mut p_mix := new_polygon2(mix_tri)!
	p_mix.destroy()

	assert incircle(new_point2(1.0, 1e-150, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0,
		m)!, new_point2(0.0, 0.0, m)!)! == .inside
	assert incircle(new_point2(1.0, 0.0, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0, m)!,
		new_point2(1e-150, 0.0, m)!)! == .inside
	assert incircle(new_point2(1.0, 0.0, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0, m)!,
		new_point2(0.0, 1e-200, m)!)! == .inside
	assert incircle(new_point2(1.0, 0.0, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0, m)!,
		new_point2(math.ldexp(1.0, -1074), 0.0, m)!)! == .inside
	assert incircle(new_point2(1.0, 0.0, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0, m)!,
		new_point2(2.0, 1e-160, m)!)! == .outside
	assert incircle(new_point2(1e-200, 1.0, m)!, new_point2(-1.0, 0.0, m)!, new_point2(0.0, -1.0,
		m)!, new_point2(0.0, 0.0, m)!)! == .inside
	// Zero-rounded lift and huge-lift Stage-A cases must remain decidable without err_overflow.
	assert incircle(new_point2(0.0, 0.0, m)!, new_point2(1.0, 0.0, m)!, new_point2(0.0, 1.0, m)!,
		new_point2(1e-200, 0.0, m)!)! == .inside
	assert incircle(new_point2(1e-170, 0.0, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0,
		m)!, new_point2(0.0, 0.0, m)!)! == .inside
	assert incircle(new_point2(0.0, 1e-170, m)!, new_point2(0.0, 1.0, m)!, new_point2(-1.0, 0.0,
		m)!, new_point2(0.0, 0.0, m)!)! == .outside
	assert incircle(new_point2(1e-200, 0.0, m)!, new_point2(0.0, 1e100, m)!, new_point2(-1e100,
		0.0, m)!, new_point2(0.0, 0.0, m)!)! == .inside
	assert incircle(new_point2(1e154, 0.0, m)!, new_point2(-1e154, 0.0, m)!, new_point2(0.5,
		1e-155, m)!, new_point2(0.0, 0.0, m)!)! == .inside
	// Exact-zero cross product with large lift (Adv HIGH #3) and tiny-permanent normal Stage-A (Rev MEDIUM-1).
	x300 := math.ldexp(1.0, 300)
	t_m300 := math.ldexp(1.0, -300)
	assert incircle(new_point2(x300, 0.0, m)!, new_point2(0.0, t_m300, m)!, new_point2(0.0,
		2.0 * t_m300, m)!, new_point2(0.0, 0.0, m)!)! == .outside
	assert incircle(new_point2(2e-150, -3.5e-73, m)!, new_point2(2e-150, 1e-150, m)!, new_point2(3e-150,
		1.5e-73, m)!, new_point2(1.5e-73, 5e-74, m)!)! == .inside
	assert incircle(new_point2(3e-120, 2.5e-40, m)!, new_point2(0.0, 3e-120, m)!, new_point2(0.0,
		1e-120, m)!, new_point2(3e-120, 2e-120, m)!)! == .inside
	// Upward-scaled Stage-A retry recovers tiny mixed-scale determinants without overflowing lifts.
	t_m457 := math.ldexp(1.0, -457)
	assert incircle(new_point2(x300, 0.0, m)!, new_point2(0.0, t_m457, m)!, new_point2(0.0,
		2.0 * t_m457, m)!, new_point2(0.0, 0.0, m)!)! == .outside
	x384 := math.ldexp(1.0, 384)
	t_m480 := math.ldexp(1.0, -480)
	u_m480 := t_m480 * (1.0 + math.ldexp(1.0, -14))
	assert incircle(new_point2(x384, 0.0, m)!, new_point2(0.0, t_m480, m)!, new_point2(0.0, u_m480,
		m)!, new_point2(0.0, 0.0, m)!)! == .outside

	// 6. Mixed-scale vertical sweep crossings (t = 1e-290 vs x = 8, and t = 1e-300 horizontal) must not underflow.
	t290 := 1e-290
	mut mix_sw := []Segment2{len: 25}
	defer {
		unsafe { mix_sw.free() }
	}
	mix_sw[0] = new_segment2(new_point2(t290, -2.0, m)!, new_point2(t290, 2.0, m)!)!
	mix_sw[1] = new_segment2(new_point2(-8.0, 0.0, m)!, new_point2(8.0, 0.0, m)!)!
	mix_sw[2] = new_segment2(new_point2(-8.0, 1.0, m)!, new_point2(8.0, 1.0, m)!)!
	for i := 0; i < 22; i++ {
		ox := 12.0 + f64(i) * 2.0
		mix_sw[3 + i] = new_segment2(new_point2(ox, 0.0, m)!, new_point2(ox + 1.0, 1.0, m)!)!
	}
	assert count_segment_intersections(mix_sw)! == 2
	mut mix_dst := []SegmentPairIntersection{len: 2}
	defer {
		unsafe { mix_dst.free() }
	}
	assert find_segment_intersections_into(mix_sw, mut mix_dst)! == 2
	assert mix_dst[0].index_a() == 0 && mix_dst[0].index_b() == 1
	assert mix_dst[1].index_a() == 0 && mix_dst[1].index_b() == 2

	t300 := 1e-300
	y_h := 0.125
	mut mix_vh := []Segment2{len: 25}
	defer {
		unsafe { mix_vh.free() }
	}
	mix_vh[0] = new_segment2(new_point2(t300, math.nextafter(y_h, 0.0), m)!, new_point2(t300,
		0.25, m)!)!
	mix_vh[1] = new_segment2(new_point2(-0.25, y_h, m)!, new_point2(0.25, y_h, m)!)!
	for i := 0; i < 23; i++ {
		ox := 12.0 + f64(i) * 2.0
		mix_vh[2 + i] = new_segment2(new_point2(ox, 0.0, m)!, new_point2(ox + 1.0, 1.0, m)!)!
	}
	assert count_segment_intersections(mix_vh)! == 1
	mut vh_dst := []SegmentPairIntersection{len: 1}
	defer {
		unsafe { vh_dst.free() }
	}
	assert find_segment_intersections_into(mix_vh, mut vh_dst)! == 1
	assert vh_dst[0].index_a() == 0 && vh_dst[0].index_b() == 1

	// Duplicate horizontal segments crossing vertical at t = 1e-300 must report all 3 pairs.
	mut dup_vh := []Segment2{len: 25}
	defer {
		unsafe { dup_vh.free() }
	}
	dup_vh[0] = new_segment2(new_point2(t300, 0.0, m)!, new_point2(t300, 0.25, m)!)!
	dup_vh[1] = new_segment2(new_point2(-0.25, y_h, m)!, new_point2(0.25, y_h, m)!)!
	dup_vh[2] = new_segment2(new_point2(-0.25, y_h, m)!, new_point2(0.25, y_h, m)!)!
	for i := 0; i < 22; i++ {
		ox := 12.0 + f64(i) * 2.0
		dup_vh[3 + i] = new_segment2(new_point2(ox, 0.0, m)!, new_point2(ox + 1.0, 1.0, m)!)!
	}
	assert count_segment_intersections(dup_vh)! == 3
	mut dup_dst := []SegmentPairIntersection{len: 3}
	defer {
		unsafe { dup_dst.free() }
	}
	assert find_segment_intersections_into(dup_vh, mut dup_dst)! == 3
	assert dup_dst[0].index_a() == 0 && dup_dst[0].index_b() == 1
	assert dup_dst[1].index_a() == 0 && dup_dst[1].index_b() == 2
	assert dup_dst[2].index_a() == 1 && dup_dst[2].index_b() == 2

	// 7. Polygon2.signed_area() 106-bit two_diff accuracy, per-product scaling, 1e154 non-overflow, and underflow.
	// Concave polygon with extreme intra-axis mixed scales (X = 2^510, t = 2^-563): exact area = 3 * 2^-54.
	x510 := math.ldexp(1.0, 510)
	t563 := math.ldexp(1.0, -563)
	conc_ccw := [
		new_point2(0.0, 0.0, m)!,
		new_point2(x510, 0.0, m)!,
		new_point2(t563, 2.0 * t563, m)!,
		new_point2(0.0, x510, m)!,
	]
	defer {
		unsafe { conc_ccw.free() }
	}
	mut p_conc := new_polygon2(conc_ccw)!
	defer {
		p_conc.destroy()
	}
	expected_conc := 3.0 * math.ldexp(1.0, -54)
	assert p_conc.winding()! == .counter_clockwise
	assert p_conc.signed_area()! == expected_conc
	conc_rot := [conc_ccw[1], conc_ccw[2], conc_ccw[3], conc_ccw[0]]
	defer {
		unsafe { conc_rot.free() }
	}
	mut p_conc_rot := new_polygon2(conc_rot)!
	defer {
		p_conc_rot.destroy()
	}
	assert p_conc_rot.signed_area()! == expected_conc
	conc_cw := [conc_ccw[0], conc_ccw[3], conc_ccw[2], conc_ccw[1]]
	defer {
		unsafe { conc_cw.free() }
	}
	mut p_conc_cw := new_polygon2(conc_cw)!
	defer {
		p_conc_cw.destroy()
	}
	assert p_conc_cw.winding()! == .clockwise && p_conc_cw.signed_area()! == -expected_conc
	// Heavy >106-bit cancellation polygon (H = 2^54): exact Exp512 superaccumulator preserves -0.875
	// bit-identically across all 4 cyclic permutations and negates exactly under winding reversal.
	h54 := math.ldexp(1.0, 54)
	inv_h54 := math.ldexp(1.0, -54)
	canc_pts := [
		new_point2(0.0, h54, m)!,
		new_point2(h54 + 4.0, 2.0 * h54, m)!,
		new_point2(inv_h54, h54, m)!,
		new_point2(0.0, 0.25 * h54, m)!,
	]
	defer {
		unsafe { canc_pts.free() }
	}
	mut canc_rot := []Point2{len: 4}
	defer {
		unsafe { canc_rot.free() }
	}
	for shift := 0; shift < 4; shift++ {
		for k := 0; k < 4; k++ {
			canc_rot[k] = canc_pts[(shift + k) & 3]
		}
		mut p_cr := new_polygon2(canc_rot)!
		sa_cr := p_cr.signed_area()!
		p_cr.destroy()
		assert sa_cr == -0.875
	}
	canc_rev := [canc_pts[0], canc_pts[3], canc_pts[2], canc_pts[1]]
	defer {
		unsafe { canc_rev.free() }
	}
	mut p_crev := new_polygon2(canc_rev)!
	defer {
		p_crev.destroy()
	}
	assert p_crev.signed_area()! == 0.875
	// Extreme exact-normal 961-bit cancellation (H = 2^481): exact area -0.875 with zero precision loss.
	h481 := math.ldexp(1.0, 481)
	inv_h481 := math.ldexp(1.0, -481)
	canc481 := [
		new_point2(0.0, h481, m)!,
		new_point2(h481, 2.0 * h481, m)!,
		new_point2(inv_h481, h481, m)!,
		new_point2(0.0, 0.25 * h481, m)!,
	]
	defer {
		unsafe { canc481.free() }
	}
	mut p_c481 := new_polygon2(canc481)!
	defer {
		p_c481.destroy()
	}
	assert p_c481.signed_area()! == -0.875
	// Extreme 1100-bit cancellation (H = 2^500, T = 2^-600): reserving +900 headroom preserves exact -0.875 * 2^-100.
	h500 := math.ldexp(1.0, 500)
	t_m600 := math.ldexp(1.0, -600)
	canc500 := [
		new_point2(0.0, h500, m)!,
		new_point2(h500, 2.0 * h500, m)!,
		new_point2(t_m600, h500, m)!,
		new_point2(0.0, 0.25 * h500, m)!,
	]
	defer {
		unsafe { canc500.free() }
	}
	mut p_c500 := new_polygon2(canc500)!
	defer {
		p_c500.destroy()
	}
	assert p_c500.signed_area()! == -0.875 * math.ldexp(1.0, -100)
	// Near-subnormal residual retry (max_prod_exp = -899): unscaled path detects residual loss and retries with +900 headroom.
	h_m450 := (1.0 + math.ldexp(1.0, -52)) * math.ldexp(1.0, -450)
	t_m530 := (1.0 + math.ldexp(1.0, -52)) * math.ldexp(1.0, -530)
	canc_m450 := [
		new_point2(0.0, h_m450, m)!,
		new_point2(h_m450, 2.0 * h_m450, m)!,
		new_point2(t_m530, h_m450, m)!,
		new_point2(0.0, 0.25 * h_m450, m)!,
	]
	defer {
		unsafe { canc_m450.free() }
	}
	mut p_cm450 := new_polygon2(canc_m450)!
	defer {
		p_cm450.destroy()
	}
	expected_m450 := -0.875 * ((1.0 + math.ldexp(1.0, -51)) * math.ldexp(1.0, -980))
	assert p_cm450.signed_area()! == expected_m450
	// Subnormal area right triangles: exact midpoint breaks upward to 2^-1074, and non-midpoint stays 2^-1074.
	leg_a := (1.0 + math.ldexp(1.0, -52)) * math.ldexp(1.0, -537)
	leg_b := (1.0 - math.ldexp(1.0, -53)) * math.ldexp(1.0, -537)
	sub_tri := [
		new_point2(0.0, 0.0, m)!,
		new_point2(leg_a, 0.0, m)!,
		new_point2(0.0, leg_b, m)!,
	]
	defer {
		unsafe { sub_tri.free() }
	}
	mut p_sub := new_polygon2(sub_tri)!
	defer {
		p_sub.destroy()
	}
	assert p_sub.signed_area()! == math.ldexp(1.0, -1074)
	leg_a2 := (1.0 + math.ldexp(1.0, -51)) * math.ldexp(1.0, -537)
	leg_b2 := (1.0 - math.ldexp(1.0, -52)) * math.ldexp(1.0, -537)
	sub_tri2 := [
		new_point2(0.0, 0.0, m)!,
		new_point2(leg_a2, 0.0, m)!,
		new_point2(0.0, leg_b2, m)!,
	]
	defer {
		unsafe { sub_tri2.free() }
	}
	mut p_sub2 := new_polygon2(sub_tri2)!
	defer {
		p_sub2.destroy()
	}
	assert p_sub2.signed_area()! == math.ldexp(1.0, -1074)
	// Non-midpoint subnormal triangle must round to exact nearest subnormal (0 ULP error).
	rev_sub := [
		new_point2(5.8467516534794826e-155, 8.413292088762238e-155, m)!,
		new_point2(3.77046475400387e-155, -6.146872977243114e-155, m)!,
		new_point2(-9.517078428121973e-156, 2.308096158395334e-155, m)!,
	]
	defer {
		unsafe { rev_sub.free() }
	}
	mut p_rsub := new_polygon2(rev_sub)!
	defer {
		p_rsub.destroy()
	}
	assert p_rsub.signed_area()! == -4.31552770658029e-309
	x600 := math.ldexp(1.0, 600)
	y473 := math.ldexp(1.0, -473)
	aniso_ccw := [
		new_point2(0.0, 0.0, m)!,
		new_point2(x600, y473, m)!,
		new_point2(1.25 * x600, 1.375 * y473, m)!,
	]
	defer {
		unsafe { aniso_ccw.free() }
	}
	mut p_aniso := new_polygon2(aniso_ccw)!
	defer {
		p_aniso.destroy()
	}
	expected_aniso := math.ldexp(1.0, 123)
	assert p_aniso.winding()! == .counter_clockwise
	assert p_aniso.signed_area()! == expected_aniso
	aniso_rot := [aniso_ccw[1], aniso_ccw[2], aniso_ccw[0]]
	defer {
		unsafe { aniso_rot.free() }
	}
	mut p_aniso_rot := new_polygon2(aniso_rot)!
	defer {
		p_aniso_rot.destroy()
	}
	assert p_aniso_rot.signed_area()! == expected_aniso
	aniso_cw := [aniso_ccw[0], aniso_ccw[2], aniso_ccw[1]]
	defer {
		unsafe { aniso_cw.free() }
	}
	mut p_aniso_cw := new_polygon2(aniso_cw)!
	defer {
		p_aniso_cw.destroy()
	}
	assert p_aniso_cw.winding()! == .clockwise && p_aniso_cw.signed_area()! == -expected_aniso
	u55 := math.ldexp(1.0, -55)
	thin_ccw := [
		new_point2(1.0, 1.0, m)!,
		new_point2(u55, 3.0 * u55, m)!,
		new_point2(5.0 * u55, 6.0 * u55, m)!,
	]
	defer {
		unsafe { thin_ccw.free() }
	}
	mut p_thin := new_polygon2(thin_ccw)!
	defer {
		p_thin.destroy()
	}
	assert p_thin.winding()! == .counter_clockwise
	sa_thin := p_thin.signed_area()!
	expected_thin := 0.5 * (u55 - 9.0 * u55 * u55)
	assert sa_thin > 0.0 && math.abs(sa_thin - expected_thin) <= 1e-32
	thin_rot := [thin_ccw[1], thin_ccw[2], thin_ccw[0]]
	defer {
		unsafe { thin_rot.free() }
	}
	mut p_thin_rot := new_polygon2(thin_rot)!
	defer {
		p_thin_rot.destroy()
	}
	assert math.abs(p_thin_rot.signed_area()! - sa_thin) <= 1e-32
	thin_cw := [thin_ccw[0], thin_ccw[2], thin_ccw[1]]
	defer {
		unsafe { thin_cw.free() }
	}
	mut p_thin_cw := new_polygon2(thin_cw)!
	defer {
		p_thin_cw.destroy()
	}
	assert p_thin_cw.winding()! == .clockwise && math.abs(p_thin_cw.signed_area()! + sa_thin) <= 1e-32

	// Square of side 1e154 has representable area 1e308 (must not overflow intermediate 2*area).
	s154 := 1e154
	sq154 := [
		new_point2(0.0, 0.0, m)!,
		new_point2(s154, 0.0, m)!,
		new_point2(s154, s154, m)!,
		new_point2(0.0, s154, m)!,
	]
	defer {
		unsafe { sq154.free() }
	}
	mut p154 := new_polygon2(sq154)!
	defer {
		p154.destroy()
	}
	sa154 := p154.signed_area()!
	assert math.is_finite(sa154) && math.abs(sa154 - 1e308) <= 1e294

	// Square of side 1e-200 has unrepresentable positive area 1e-400 -> fail closed with err_overflow.
	s200 := 1e-200
	sq200 := [
		new_point2(0.0, 0.0, m)!,
		new_point2(s200, 0.0, m)!,
		new_point2(s200, s200, m)!,
		new_point2(0.0, s200, m)!,
	]
	defer {
		unsafe { sq200.free() }
	}
	mut p200 := new_polygon2(sq200)!
	defer {
		p200.destroy()
	}
	if _ := p200.signed_area() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	b2_u := new_bounds2(0.0, 0.0, s200, s200, m)!
	if _ := b2_u.area() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	b3_u := new_bounds3(0.0, 0.0, 0.0, s200, s200, s200, m)!
	if _ := b3_u.volume() {
		assert false
	} else {
		expect_err_code(err, err_overflow)
	}
	// Degenerate zero-thickness boxes still have exact 0.0 area/volume.
	assert new_bounds2(0.0, 0.0, 0.0, s200, m)!.area()!.value() == 0.0
	assert new_bounds3(0.0, 0.0, 0.0, 0.0, s200, s200, m)!.volume()!.value() == 0.0
}

struct GeometryTsanArg {
	worker_id int
mut:
	ok bool
}

fn geometry_tsan_worker(raw voidptr) bool {
	mut arg := unsafe { &GeometryTsanArg(raw) }
	m := units.unit_meter()
	shift := f64(arg.worker_id + 1)
	for i := 0; i < 32; i++ {
		k := f64(i + 1)
		a := new_point2(shift, 0.0, m) or {
			errors.destroy_error(err)
			return false
		}
		b := new_point2(shift + 3.0 * k, 0.0, m) or {
			errors.destroy_error(err)
			return false
		}
		c := new_point2(shift + 3.0 * k, 4.0 * k, m) or {
			errors.destroy_error(err)
			return false
		}
		d := new_point2(shift, 4.0 * k, m) or {
			errors.destroy_error(err)
			return false
		}
		ori := orient2d(a, b, c) or {
			errors.destroy_error(err)
			return false
		}
		if ori != .counter_clockwise {
			return false
		}
		mut verts := []Point2{len: 4, cap: 4}
		verts[0] = a
		verts[1] = b
		verts[2] = c
		verts[3] = d
		mut poly := new_polygon2(verts) or {
			unsafe { verts.free() }
			errors.destroy_error(err)
			return false
		}
		unsafe { verts.free() }
		area := poly.signed_area() or {
			poly.destroy()
			errors.destroy_error(err)
			return false
		}
		poly.destroy()
		if math.abs(area - 12.0 * k * k) > 1e-9 {
			return false
		}
	}
	arg.ok = true
	return true
}

fn test_concurrent_predicates_and_polygons_tsan() {
	worker_count := 4
	mut args := []GeometryTsanArg{len: worker_count, cap: worker_count, init: GeometryTsanArg{
		worker_id: index
	}}
	defer {
		unsafe { args.free() }
	}
	mut threads := []thread bool{cap: worker_count}
	for i := 0; i < worker_count; i++ {
		threads << spawn geometry_tsan_worker(voidptr(unsafe { &args[i] }))
	}
	mut results := threads.wait()
	defer {
		unsafe {
			threads.free()
			results.free()
		}
	}
	assert results.len == worker_count
	for i := 0; i < worker_count; i++ {
		assert results[i] && args[i].ok
	}
}
