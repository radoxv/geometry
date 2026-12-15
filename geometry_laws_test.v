module geometry

import base.errors
import kernels.units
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

fn (mut rng SplitMix64) next_f64_range(lo f64, hi f64) f64 {
	u := f64(rng.next_u64() >> 11) / f64(u64(1) << 53)
	return lo + u * (hi - lo)
}

fn (mut rng SplitMix64) next_i64_range(lo i64, hi i64) i64 {
	span := u64(hi - lo + 1)
	return lo + i64(rng.next_u64() % span)
}

// Exact 128-bit signed integer (hi * 2^64 + lo) for independent orient2d/incircle oracle.
struct I128 {
	hi i64
	lo u64
}

fn i128_from_i64(v i64) I128 {
	return I128{
		hi: if v < 0 { i64(-1) } else { i64(0) }
		lo: u64(v)
	}
}

fn i128_add(a I128, b I128) I128 {
	lo := a.lo + b.lo
	carry := if lo < a.lo { i64(1) } else { i64(0) }
	return I128{
		hi: a.hi + b.hi + carry
		lo: lo
	}
}

fn i128_neg(a I128) I128 {
	lo := ~a.lo + u64(1)
	carry := if lo == 0 { i64(1) } else { i64(0) }
	return I128{
		hi: ~a.hi + carry
		lo: lo
	}
}

fn i128_sub(a I128, b I128) I128 {
	return i128_add(a, i128_neg(b))
}

fn u64_mul_u128(a u64, b u64) I128 {
	a_lo := a & u64(0xffffffff)
	a_hi := a >> 32
	b_lo := b & u64(0xffffffff)
	b_hi := b >> 32
	p00 := a_lo * b_lo
	p01 := a_lo * b_hi
	p10 := a_hi * b_lo
	p11 := a_hi * b_hi
	mid := (p00 >> 32) + (p01 & u64(0xffffffff)) + (p10 & u64(0xffffffff))
	lo := (p00 & u64(0xffffffff)) | (mid << 32)
	hi := p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32)
	return I128{
		hi: i64(hi)
		lo: lo
	}
}

fn i64_mul_i128(a i64, b i64) I128 {
	neg := (a < 0) != (b < 0)
	ua := if a < 0 { u64(-a) } else { u64(a) }
	ub := if b < 0 { u64(-b) } else { u64(b) }
	prod := u64_mul_u128(ua, ub)
	return if neg { i128_neg(prod) } else { prod }
}

fn i128_sign(a I128) int {
	if a.hi > 0 {
		return 1
	}
	if a.hi < 0 {
		return -1
	}
	if a.lo > 0 {
		return 1
	}
	return 0
}

fn oracle_orient2d_i128(ax i64, ay i64, bx i64, by i64, cx i64, cy i64) Orientation {
	p1 := i64_mul_i128(ax - cx, by - cy)
	p2 := i64_mul_i128(ay - cy, bx - cx)
	s := i128_sign(i128_sub(p1, p2))
	if s > 0 {
		return .counter_clockwise
	}
	if s < 0 {
		return .clockwise
	}
	return .collinear
}

fn oracle_incircle_i64(ax i64, ay i64, bx i64, by i64, cx i64, cy i64, dx i64, dy i64) CircleRelation {
	adx := ax - dx
	ady := ay - dy
	bdx := bx - dx
	bdy := by - dy
	cdx := cx - dx
	cdy := cy - dy

	ab := adx * bdy - bdx * ady
	bc := bdx * cdy - cdx * bdy
	ca := cdx * ady - adx * cdy
	alift := adx * adx + ady * ady
	blift := bdx * bdx + bdy * bdy
	clift := cdx * cdx + cdy * cdy

	t1 := i64_mul_i128(alift, bc)
	t2 := i64_mul_i128(blift, ca)
	t3 := i64_mul_i128(clift, ab)
	det := i128_add(i128_add(t1, t2), t3)
	mut s := i128_sign(det)
	if oracle_orient2d_i128(ax, ay, bx, by, cx, cy) == .clockwise {
		s = -s
	}
	if s > 0 {
		return .inside
	}
	if s < 0 {
		return .outside
	}
	return .on_boundary
}

fn sort_ints_law(mut a []int) {
	for i := 1; i < a.len; i++ {
		k := a[i]
		mut j := i - 1
		for j >= 0 && a[j] > k {
			a[j + 1] = a[j]
			j--
		}
		a[j + 1] = k
	}
}

fn test_law_metric_axioms_and_unit_equivariance() ! {
	m := units.unit_meter()
	km := units.unit_kilometer()
	mut rng := SplitMix64{
		state: u64(0x123456789abcdef0)
	}
	scales := [1e-150, 1.0, 1e150]
	defer {
		unsafe { scales.free() }
	}
	for sc in scales {
		for iter := 0; iter < 25; iter++ {
			a := new_point2(rng.next_f64_range(-10.0, 10.0) * sc, rng.next_f64_range(-10.0,
				10.0) * sc, m)!
			b := new_point2(rng.next_f64_range(-10.0, 10.0) * sc, rng.next_f64_range(-10.0,
				10.0) * sc, m)!
			c := new_point2(rng.next_f64_range(-10.0, 10.0) * sc, rng.next_f64_range(-10.0,
				10.0) * sc, m)!
			assert a.distance(a)!.value() == 0.0
			dab := a.distance(b)!.value()
			dba := b.distance(a)!.value()
			assert dab == dba
			dac := a.distance(c)!.value()
			dbc := b.distance(c)!.value()
			assert dac <= dab + dbc + 1e-12 * math.max(dac, dab + dbc)

			p3a := new_point3(a.x(), a.y(), rng.next_f64_range(-10.0, 10.0) * sc, m)!
			p3b := new_point3(b.x(), b.y(), rng.next_f64_range(-10.0, 10.0) * sc, m)!
			p3c := new_point3(c.x(), c.y(), rng.next_f64_range(-10.0, 10.0) * sc, m)!
			assert p3a.distance(p3a)!.value() == 0.0
			assert p3a.distance(p3b)!.value() == p3b.distance(p3a)!.value()
			d3ac := p3a.distance(p3c)!.value()
			d3ab := p3a.distance(p3b)!.value()
			d3bc := p3b.distance(p3c)!.value()
			assert d3ac <= d3ab + d3bc + 1e-12 * math.max(d3ac, d3ab + d3bc)
		}
	}
	pa := new_point2(1000.0, 2000.0, m)!
	pb := new_point2(4000.0, 6000.0, m)!
	d_m := pa.distance(pb)!.convert(km)!.value()
	d_km := pa.convert(km)!.distance(pb.convert(km)!)!.value()
	assert math.abs(d_m - d_km) < 1e-12
}

fn test_law_orient2d_and_incircle_exact_oracle() ! {
	m := units.unit_meter()
	mut rng := SplitMix64{
		state: u64(0xdeadbeefcafebabe)
	}
	// Exact i128 lattice oracle including large near-collinear coordinates (> 2^26 where f64*f64 loses precision).
	for i := 0; i < 200; i++ {
		ax := rng.next_i64_range(-100000000, 100000000)
		ay := rng.next_i64_range(-100000000, 100000000)
		bx := if i % 3 == 0 { ax + 10000000 } else { rng.next_i64_range(-100000000, 100000000) }
		by := if i % 3 == 0 { ay + 10000000 } else { rng.next_i64_range(-100000000, 100000000) }
		cx := if i % 3 == 0 {
			bx + 10000000
		} else {
			rng.next_i64_range(-100000000, 100000000)
		}
		cy := if i % 3 == 0 {
			by + 10000000 + rng.next_i64_range(-2, 2)
		} else {
			rng.next_i64_range(-100000000, 100000000)
		}
		pa := new_point2(f64(ax), f64(ay), m)!
		pb := new_point2(f64(bx), f64(by), m)!
		pc := new_point2(f64(cx), f64(cy), m)!
		expected := oracle_orient2d_i128(ax, ay, bx, by, cx, cy)
		got := orient2d(pa, pb, pc)!
		assert got == expected
		assert orient2d(pb, pc, pa)! == expected
		assert orient2d(pc, pa, pb)! == expected
		if expected == .counter_clockwise {
			assert orient2d(pa, pc, pb)! == .clockwise
		} else if expected == .clockwise {
			assert orient2d(pa, pc, pb)! == .counter_clockwise
		} else {
			assert orient2d(pa, pc, pb)! == .collinear
		}
	}

	// Exact incircle oracle & 6-permutation invariance.
	for iter := 0; iter < 150; iter++ {
		ax := rng.next_i64_range(-500, 500)
		ay := rng.next_i64_range(-500, 500)
		bx := rng.next_i64_range(-500, 500)
		by := rng.next_i64_range(-500, 500)
		cx := rng.next_i64_range(-500, 500)
		cy := rng.next_i64_range(-500, 500)
		if oracle_orient2d_i128(ax, ay, bx, by, cx, cy) == .collinear {
			continue
		}
		dx := rng.next_i64_range(-500, 500)
		dy := rng.next_i64_range(-500, 500)
		pa := new_point2(f64(ax), f64(ay), m)!
		pb := new_point2(f64(bx), f64(by), m)!
		pc := new_point2(f64(cx), f64(cy), m)!
		pd := new_point2(f64(dx), f64(dy), m)!
		expected := oracle_incircle_i64(ax, ay, bx, by, cx, cy, dx, dy)
		assert incircle(pa, pb, pc, pd)! == expected
		assert incircle(pa, pc, pb, pd)! == expected
		assert incircle(pb, pa, pc, pd)! == expected
		assert incircle(pb, pc, pa, pd)! == expected
		assert incircle(pc, pa, pb, pd)! == expected
		assert incircle(pc, pb, pa, pd)! == expected
	}
}

fn test_law_convex_hull_and_polygon_properties() ! {
	m := units.unit_meter()
	mut rng := SplitMix64{
		state: u64(0x9988776655443322)
	}
	mut pts := []Point2{len: 20}
	defer {
		unsafe { pts.free() }
	}
	for i := 0; i < 20; i++ {
		pts[i] = new_point2(rng.next_f64_range(-50.0, 50.0), rng.next_f64_range(-50.0, 50.0),
			m)!
	}
	mut hull := convex_hull(pts)!
	defer {
		hull.destroy()
	}
	assert hull.winding()! == .counter_clockwise
	for pt in pts {
		loc := hull.contains_point(pt)!
		assert loc == .inside || loc == .on_boundary
	}
	mut hull2 := convex_hull(hull.vertices_view())!
	defer {
		hull2.destroy()
	}
	assert hull2.len() == hull.len()
	assert math.abs(hull2.area()!.value() - hull.area()!.value()) < 1e-12

	// Winding reversal negates signed_area and preserves area.
	hv := hull.vertices_view()
	mut rev := []Point2{len: hv.len}
	defer {
		unsafe { rev.free() }
	}
	for i := 0; i < hv.len; i++ {
		rev[i] = hv[hv.len - 1 - i]
	}
	mut poly_rev := new_polygon2(rev)!
	defer {
		poly_rev.destroy()
	}
	assert poly_rev.winding()! == .clockwise
	assert math.abs(poly_rev.signed_area()! + hull.signed_area()!) < 1e-12
}

fn run_spatial_oracle_queries(mut grid Grid[int], mut rt RTree[int], mut bulk RTree[int], boxes []Bounds2, m units.Unit, mut rng SplitMix64) ! {
	n_items := boxes.len
	mut g_dst := []GridHit[int]{len: n_items}
	defer {
		unsafe { g_dst.free() }
	}
	mut r_dst := []RTreeHit[int]{len: n_items}
	defer {
		unsafe { r_dst.free() }
	}
	mut b_dst := []RTreeHit[int]{len: n_items}
	defer {
		unsafe { b_dst.free() }
	}
	mut knn_dst := []NearestHit[int]{len: 7}
	defer {
		unsafe { knn_dst.free() }
	}
	mut expected_ids := []int{cap: n_items}
	defer {
		unsafe { expected_ids.free() }
	}
	mut g_ids := []int{cap: n_items}
	defer {
		unsafe { g_ids.free() }
	}
	mut r_ids := []int{cap: n_items}
	defer {
		unsafe { r_ids.free() }
	}
	mut b_ids := []int{cap: n_items}
	defer {
		unsafe { b_ids.free() }
	}
	mut bf_dists := []f64{len: n_items}
	defer {
		unsafe { bf_dists.free() }
	}
	mut bf_ids := []int{len: n_items}
	defer {
		unsafe { bf_ids.free() }
	}

	for q_iter := 0; q_iter < 30; q_iter++ {
		qx0 := rng.next_f64_range(-22.0, 10.0)
		qy0 := rng.next_f64_range(-22.0, 10.0)
		qw := rng.next_f64_range(0.5, 10.0)
		qh := rng.next_f64_range(0.5, 10.0)
		q := new_bounds2(qx0, qy0, qx0 + qw, qy0 + qh, m)!

		expected_ids.clear()
		for i := 0; i < n_items; i++ {
			bi := boxes[i]
			if bi.min_x() <= q.max_x() && bi.max_x() >= q.min_x() && bi.min_y() <= q.max_y()
				&& bi.max_y() >= q.min_y() {
				expected_ids << i
			}
		}

		gn := grid.query_into(q, mut g_dst)!
		rn := rt.query_into(q, mut r_dst)!
		bn := bulk.query_into(q, mut b_dst)!
		assert gn == expected_ids.len && rn == expected_ids.len && bn == expected_ids.len

		g_ids.clear()
		r_ids.clear()
		b_ids.clear()
		for i := 0; i < gn; i++ {
			g_ids << g_dst[i].item
			r_ids << r_dst[i].item
			b_ids << b_dst[i].item
		}
		sort_ints_law(mut g_ids)
		sort_ints_law(mut r_ids)
		sort_ints_law(mut b_ids)
		for i := 0; i < expected_ids.len; i++ {
			assert g_ids[i] == expected_ids[i]
			assert r_ids[i] == expected_ids[i]
			assert b_ids[i] == expected_ids[i]
		}

		// k-NN oracle check.
		qp := new_point2(rng.next_f64_range(-22.0, 22.0), rng.next_f64_range(-22.0, 22.0),
			m)!
		kn := rt.nearest_into(qp, 7, mut knn_dst)!
		assert kn == 7
		for i := 0; i < n_items; i++ {
			bi := boxes[i]
			dx := if qp.x() < bi.min_x() {
				bi.min_x() - qp.x()
			} else if qp.x() > bi.max_x() {
				qp.x() - bi.max_x()
			} else {
				0.0
			}
			dy := if qp.y() < bi.min_y() {
				bi.min_y() - qp.y()
			} else if qp.y() > bi.max_y() {
				qp.y() - bi.max_y()
			} else {
				0.0
			}
			bf_dists[i] = math.hypot(dx, dy)
			bf_ids[i] = i
		}
		for i := 0; i < n_items; i++ {
			for j := i + 1; j < n_items; j++ {
				if bf_dists[j] < bf_dists[i]
					|| (bf_dists[j] == bf_dists[i] && bf_ids[j] < bf_ids[i]) {
					bf_dists[i], bf_dists[j] = bf_dists[j], bf_dists[i]
					bf_ids[i], bf_ids[j] = bf_ids[j], bf_ids[i]
				}
			}
		}
		for i := 0; i < 7; i++ {
			assert knn_dst[i].item == bf_ids[i]
			assert knn_dst[i].distance == bf_dists[i]
		}
	}
}

fn test_law_spatial_indexes_differential_oracle() ! {
	m := units.unit_meter()
	mut rng := SplitMix64{
		state: u64(0x5555aaaa3333cccc)
	}
	n_items := 60
	mut boxes := []Bounds2{len: n_items}
	defer {
		unsafe { boxes.free() }
	}
	mut r_items := []RTreeItem[int]{len: n_items}
	defer {
		unsafe { r_items.free() }
	}

	mut grid := new_grid[int](GridConfig{
		cell_size:       2.5
		unit:            m
		max_items:       n_items
		bucket_count:    64
		max_item_cells:  64
		max_query_cells: 256
	})!

	rt_cfg := RTreeConfig{
		unit:        m
		max_entries: 4
		max_items:   n_items
	}
	mut rt := new_rtree[int](rt_cfg) or {
		grid.destroy()
		return err
	}

	for i := 0; i < n_items; i++ {
		x0 := rng.next_f64_range(-20.0, 15.0)
		y0 := rng.next_f64_range(-20.0, 15.0)
		w := rng.next_f64_range(0.1, 4.0)
		h := rng.next_f64_range(0.1, 4.0)
		b := new_bounds2(x0, y0, x0 + w, y0 + h, m) or {
			grid.destroy()
			rt.destroy()
			return err
		}
		boxes[i] = b
		r_items[i] = RTreeItem[int]{
			bounds: b
			item:   i
		}
		grid.insert(b, i) or {
			grid.destroy()
			rt.destroy()
			return err
		}
		rt.insert(b, i) or {
			grid.destroy()
			rt.destroy()
			return err
		}
		rt.verify_invariants() or {
			grid.destroy()
			rt.destroy()
			return err
		}
	}

	mut bulk := bulk_load_rtree[int](rt_cfg, r_items) or {
		grid.destroy()
		rt.destroy()
		return err
	}
	bulk.verify_invariants() or {
		grid.destroy()
		rt.destroy()
		bulk.destroy()
		return err
	}

	run_spatial_oracle_queries(mut grid, mut rt, mut bulk, boxes, m, mut rng) or {
		grid.destroy()
		rt.destroy()
		bulk.destroy()
		return err
	}

	grid.destroy()
	rt.destroy()
	bulk.destroy()
}

fn test_law_dyadic_mixed_magnitude_predicates() ! {
	m := units.unit_meter()
	// Dyadic mixed-magnitude non-integer inputs scaled by 2^-20 that exercise multi-component expansions.
	scale := math.ldexp(1.0, -20)
	mut rng := SplitMix64{
		state: u64(0x7777111122229999)
	}
	for i := 0; i < 60; i++ {
		ax := rng.next_i64_range(-10000000, 10000000)
		ay := rng.next_i64_range(-10000000, 10000000)
		bx := ax + 10000000
		by := ay + 10000000
		cx := bx + 10000000
		cy := by + 10000000 + rng.next_i64_range(-1, 1)
		pa := new_point2(f64(ax) * scale, f64(ay) * scale, m)!
		pb := new_point2(f64(bx) * scale, f64(by) * scale, m)!
		pc := new_point2(f64(cx) * scale, f64(cy) * scale, m)!
		expected := oracle_orient2d_i128(ax, ay, bx, by, cx, cy)
		assert orient2d(pa, pb, pc)! == expected
		assert orient2d(pb, pc, pa)! == expected
		assert orient2d(pc, pa, pb)! == expected
	}

	// Dyadic mixed-magnitude incircle where Stage-A is inconclusive (near-cocircular + scaled).
	for i := 0; i < 40; i++ {
		r := i64(100) + rng.next_i64_range(0, 200)
		ax := -r
		ay := i64(0)
		bx := i64(0)
		by := -r
		cx := r
		cy := i64(0)
		dx := i64(0)
		dy := r + rng.next_i64_range(-1, 1)
		pa := new_point2(f64(ax) * scale, f64(ay) * scale, m)!
		pb := new_point2(f64(bx) * scale, f64(by) * scale, m)!
		pc := new_point2(f64(cx) * scale, f64(cy) * scale, m)!
		pd := new_point2(f64(dx) * scale, f64(dy) * scale, m)!
		expected := oracle_incircle_i64(ax, ay, bx, by, cx, cy, dx, dy)
		assert incircle(pa, pb, pc, pd)! == expected
		assert incircle(pc, pb, pa, pd)! == expected
	}
}

// Independent O(H^2) brute-force oracle for rotating calipers:
// - diameter: all H*(H-1)/2 vertex pairs
// - width / min-area OBB / min-perimeter OBB: all H edge directions projecting all H vertices.
struct CalipersOracle {
	diameter  f64
	width     f64
	min_area  f64
	min_perim f64
}

fn oracle_calipers_h2(verts []Point2) !CalipersOracle {
	n := verts.len
	mut max_d := 0.0
	for i := 0; i < n; i++ {
		for j := i + 1; j < n; j++ {
			d := verts[i].distance(verts[j])!.value()
			if d > max_d {
				max_d = d
			}
		}
	}
	mut min_w := math.inf(1)
	mut min_a := math.inf(1)
	mut min_p := math.inf(1)
	for i := 0; i < n; i++ {
		a := verts[i]
		b := verts[(i + 1) % n]
		dx := b.x() - a.x()
		dy := b.y() - a.y()
		el := math.hypot(dx, dy)
		if el == 0.0 {
			continue
		}
		ux := dx / el
		uy := dy / el
		vx := -uy
		vy := ux
		mut min_u := math.inf(1)
		mut max_u := math.inf(-1)
		mut min_v := math.inf(1)
		mut max_v := math.inf(-1)
		for k := 0; k < n; k++ {
			px := verts[k].x() - a.x()
			py := verts[k].y() - a.y()
			pu := px * ux + py * uy
			pv := px * vx + py * vy
			if pu < min_u {
				min_u = pu
			}
			if pu > max_u {
				max_u = pu
			}
			if pv < min_v {
				min_v = pv
			}
			if pv > max_v {
				max_v = pv
			}
		}
		eu := max_u - min_u
		ev := max_v - min_v
		if ev < min_w {
			min_w = ev
		}
		area := eu * ev
		perim := 2.0 * (eu + ev)
		if area < min_a {
			min_a = area
		}
		if perim < min_p {
			min_p = perim
		}
	}
	return CalipersOracle{
		diameter:  max_d
		width:     min_w
		min_area:  min_a
		min_perim: min_p
	}
}

fn verify_obb_encloses_and_supports(box OrientedBox2, verts []Point2, scale_tol f64) ! {
	c0 := box.corner(0)!
	w := box.width()!.value()
	h := box.height()!.value()
	assert w >= h && h > 0.0
	assert box.angle_rad() >= 0.0 && box.angle_rad() < math.pi
	if w == h {
		assert box.angle_rad() < math.pi * 0.5 + 1e-15
	}
	ux := box.axis_u_x()
	uy := box.axis_u_y()
	vx := box.axis_v_x()
	vy := box.axis_v_y()
	assert math.abs(math.hypot(ux, uy) - 1.0) < 1e-13
	assert math.abs(ux * vx + uy * vy) < 1e-13
	assert math.abs(ux * vy - uy * vx - 1.0) < 1e-13

	mut hit_u0 := false
	mut hit_uw := false
	mut hit_v0 := false
	mut hit_vh := false
	tol := scale_tol * math.max(w, h)
	for pt in verts {
		px := pt.x() - c0.x()
		py := pt.y() - c0.y()
		pu := px * ux + py * uy
		pv := px * vx + py * vy
		assert pu >= -tol && pu <= w + tol
		assert pv >= -tol && pv <= h + tol
		if math.abs(pu) <= tol {
			hit_u0 = true
		}
		if math.abs(pu - w) <= tol {
			hit_uw = true
		}
		if math.abs(pv) <= tol {
			hit_v0 = true
		}
		if math.abs(pv - h) <= tol {
			hit_vh = true
		}
	}
	assert hit_u0 && hit_uw && hit_v0 && hit_vh

	cs := box.corners()!
	assert orient2d(cs[0], cs[1], cs[2])! == .counter_clockwise
	assert orient2d(cs[1], cs[2], cs[3])! == .counter_clockwise
	assert math.abs(cs[0].distance(cs[1])!.value() - w) <= tol
	assert math.abs(cs[1].distance(cs[2])!.value() - h) <= tol
	assert math.abs(cs[2].distance(cs[3])!.value() - w) <= tol
	assert math.abs(cs[3].distance(cs[0])!.value() - h) <= tol
}

fn assert_convex_law(p &Polygon2) ! {
	is_c := p.is_convex()!
	assert is_c
}

fn verify_polygon_calipers_laws(verts []Point2, rel_tol f64) ! {
	mut poly := new_polygon2(verts)!
	defer {
		poly.destroy()
	}
	assert_convex_law(&poly)!

	oracle := oracle_calipers_h2(verts)!
	diam := poly.diameter()!
	wd := poly.width()!
	obb_a := poly.min_area_bounding_box()!
	obb_p := poly.min_perimeter_bounding_box()!

	d_val := diam.distance()!.value()
	w_val := wd.distance()!.value()
	a_val := obb_a.area()!.value()
	ap_val := obb_p.area()!.value()
	pa_val := obb_a.perimeter()!.value()
	p_val := obb_p.perimeter()!.value()
	poly_area := poly.area()!.value()
	poly_perim := poly.perimeter()!.value()
	aabb := poly.bounds()!
	aabb_area := aabb.area()!.value()

	assert math.abs(d_val - oracle.diameter) <= rel_tol * oracle.diameter
	assert math.abs(w_val - oracle.width) <= rel_tol * oracle.width
	assert math.abs(a_val - oracle.min_area) <= rel_tol * oracle.min_area
	assert math.abs(p_val - oracle.min_perim) <= rel_tol * oracle.min_perim

	// Geometric inequalities.
	assert w_val <= obb_a.height()!.value() * (1.0 + rel_tol)
	assert obb_a.width()!.value() <= d_val * (1.0 + rel_tol)
	assert w_val <= obb_p.height()!.value() * (1.0 + rel_tol)
	assert obb_p.width()!.value() <= d_val * (1.0 + rel_tol)
	assert poly_area <= a_val * (1.0 + rel_tol)
	assert a_val <= 2.0 * poly_area * (1.0 + rel_tol)
	assert a_val <= aabb_area * (1.0 + rel_tol)
	assert a_val <= ap_val * (1.0 + rel_tol)
	assert p_val <= pa_val * (1.0 + rel_tol)
	assert poly_perim <= p_val * (1.0 + rel_tol)

	verify_obb_encloses_and_supports(obb_a, verts, rel_tol)!
	verify_obb_encloses_and_supports(obb_p, verts, rel_tol)!

	// Verify CW reversal + cyclic shift invariance.
	n := verts.len
	shift := n / 3 + 1
	mut rev_shifted := []Point2{len: n}
	defer {
		unsafe { rev_shifted.free() }
	}
	for i := 0; i < n; i++ {
		rev_shifted[i] = verts[(n - 1 - ((i + shift) % n)) % n]
	}
	mut poly_cw := new_polygon2(rev_shifted)!
	defer {
		poly_cw.destroy()
	}
	d_cw := poly_cw.diameter()!
	w_cw := poly_cw.width()!
	oa_cw := poly_cw.min_area_bounding_box()!
	op_cw := poly_cw.min_perimeter_bounding_box()!
	assert d_cw.distance()!.value() == d_val
	assert d_cw.point_a().x() == diam.point_a().x() && d_cw.point_a().y() == diam.point_a().y()
	assert d_cw.point_b().x() == diam.point_b().x() && d_cw.point_b().y() == diam.point_b().y()
	assert math.abs(w_cw.distance()!.value() - w_val) <= rel_tol * w_val
	assert math.abs(oa_cw.area()!.value() - a_val) <= rel_tol * a_val
	assert math.abs(op_cw.perimeter()!.value() - p_val) <= rel_tol * p_val
}

fn check_regular_polygon_oracle(h int, radius f64, rot_rad f64, m units.Unit) ! {
	mut verts := []Point2{len: h}
	defer {
		unsafe { verts.free() }
	}
	for i := 0; i < h; i++ {
		ang := rot_rad + 2.0 * math.pi * f64(i) / f64(h)
		verts[i] = new_point2(radius * math.cos(ang), radius * math.sin(ang), m)!
	}
	verify_polygon_calipers_laws(verts, 1e-10)!
}

fn check_random_hull_oracle(mut rng SplitMix64, n_pts int, scale f64, m units.Unit) ! {
	mut pts := []Point2{len: n_pts}
	defer {
		unsafe { pts.free() }
	}
	for i := 0; i < n_pts; i++ {
		pts[i] = new_point2(rng.next_f64_range(-100.0, 100.0) * scale, rng.next_f64_range(-100.0,
			100.0) * scale, m)!
	}
	mut hull := convex_hull(pts)!
	defer {
		hull.destroy()
	}
	verify_polygon_calipers_laws(hull.vertices_view(), 1e-10)!
}

fn check_collinear_weakly_convex_oracle(base_h int, subdiv int, m units.Unit) ! {
	mut verts := []Point2{cap: base_h * subdiv}
	defer {
		unsafe { verts.free() }
	}
	sub_f := f64(subdiv)
	for i := 0; i < base_h; i++ {
		a0 := 2.0 * math.pi * f64(i) / f64(base_h)
		a1 := 2.0 * math.pi * f64((i + 1) % base_h) / f64(base_h)
		gx0 := math.round(250.0 * math.cos(a0))
		gy0 := math.round(250.0 * math.sin(a0))
		gx1 := math.round(250.0 * math.cos(a1))
		gy1 := math.round(250.0 * math.sin(a1))
		dx := gx1 - gx0
		dy := gy1 - gy0
		for s := 0; s < subdiv; s++ {
			sf := f64(s)
			verts << new_point2(gx0 * sub_f + sf * dx, gy0 * sub_f + sf * dy, m)!
		}
	}
	verify_polygon_calipers_laws(verts, 1e-10)!
}

fn test_law_rotating_calipers_differential_oracle() ! {
	m := units.unit_meter()

	// 1. Acute, obtuse, right, and needle triangles.
	t_acute := [new_point2(0.0, 0.0, m)!, new_point2(5.0, 0.0, m)!, new_point2(2.0, 4.0, m)!]
	defer {
		unsafe { t_acute.free() }
	}
	verify_polygon_calipers_laws(t_acute, 1e-11)!

	t_obtuse := [new_point2(0.0, 0.0, m)!, new_point2(10.0, 0.0, m)!, new_point2(5.0, 0.05, m)!]
	defer {
		unsafe { t_obtuse.free() }
	}
	verify_polygon_calipers_laws(t_obtuse, 1e-10)!

	t_needle := [new_point2(-1000.0, 0.0, m)!, new_point2(1000.0, 0.0, m)!,
		new_point2(999.0, 0.01, m)!]
	defer {
		unsafe { t_needle.free() }
	}
	verify_polygon_calipers_laws(t_needle, 1e-9)!

	// 2. Regular even and odd polygons H = 3..256 (including parallel opposite edges & rotated frames).
	reg_counts := [3, 4, 5, 6, 7, 8, 9, 12, 16, 17, 32, 64, 65, 128, 255, 256]
	defer {
		unsafe { reg_counts.free() }
	}
	for h in reg_counts {
		check_regular_polygon_oracle(h, 10.0, 0.0, m)!
		check_regular_polygon_oracle(h, 10.0, 0.37, m)!
	}

	// 3. Weakly convex polygons with collinear perimeter vertices (subdivided 4-gon, 6-gon, 8-gon).
	check_collinear_weakly_convex_oracle(4, 4, m)!
	check_collinear_weakly_convex_oracle(6, 3, m)!
	check_collinear_weakly_convex_oracle(8, 2, m)!

	// 4. Seeded random convex hulls across normal, huge (1e+150), and tiny (1e-150) scales.
	mut rng := SplitMix64{
		state: u64(0xc011ca11ab1e2026)
	}
	for iter := 0; iter < 30; iter++ {
		n_pts := 8 + (iter % 6) * 25
		check_random_hull_oracle(mut rng, n_pts, 1.0, m)!
	}
	check_random_hull_oracle(mut rng, 40, 1e150, m)!
	check_random_hull_oracle(mut rng, 40, 1e-150, m)!

	// 5. Exact integer-lattice [-4, 4]^2 tie-breaking, index mapping, and CW/shift invariance law
	//    (dense parallel/perpendicular edges, collinear perimeter midpoints, and exact ties).
	for iter := 0; iter < 40; iter++ {
		check_integer_lattice_tie_law(mut rng, m)!
	}
}

fn check_integer_lattice_tie_law(mut rng SplitMix64, m units.Unit) ! {
	mut pts := []Point2{len: 12}
	defer {
		unsafe { pts.free() }
	}
	for i := 0; i < 12; i++ {
		pts[i] = new_point2(f64(rng.next_i64_range(-4, 4)), f64(rng.next_i64_range(-4, 4)),
			m)!
	}
	mut hull := convex_hull(pts) or {
		errors.destroy_error(err)
		return
	}
	defer {
		hull.destroy()
	}
	hv := hull.vertices_view()
	// Subdivide each integer edge by 2x (on 2x-scaled coordinates) so every edge carries an exact
	// collinear midpoint while preserving exact integer coordinates and parallel/orthogonal ties.
	mut verts := []Point2{cap: hv.len * 2}
	defer {
		unsafe { verts.free() }
	}
	for i := 0; i < hv.len; i++ {
		a := hv[i]
		b := hv[(i + 1) % hv.len]
		x0 := 2.0 * a.x()
		y0 := 2.0 * a.y()
		x1 := 2.0 * b.x()
		y1 := 2.0 * b.y()
		verts << new_point2(x0, y0, m)!
		verts << new_point2(0.5 * (x0 + x1), 0.5 * (y0 + y1), m)!
	}
	mut poly := new_polygon2(verts)!
	defer {
		poly.destroy()
	}

	// Exact integer all-pairs squared-distance oracle with canonical lexicographical (point_a, point_b).
	mut best_dsq := i64(-1)
	mut exp_a := Point2{}
	mut exp_b := Point2{}
	for i := 0; i < verts.len; i++ {
		for j := i + 1; j < verts.len; j++ {
			pa := if point_less(verts[i], verts[j]) { verts[i] } else { verts[j] }
			pb := if point_less(verts[i], verts[j]) { verts[j] } else { verts[i] }
			dx := i64(pb.x()) - i64(pa.x())
			dy := i64(pb.y()) - i64(pa.y())
			dsq := dx * dx + dy * dy
			if dsq > best_dsq || (dsq == best_dsq && (point_less(pa, exp_a)
				|| (pa.x() == exp_a.x() && pa.y() == exp_a.y() && point_less(pb, exp_b)))) {
				best_dsq = dsq
				exp_a = pa
				exp_b = pb
			}
		}
	}

	diam := poly.diameter()!
	assert diam.point_a().x() == exp_a.x() && diam.point_a().y() == exp_a.y()
	assert diam.point_b().x() == exp_b.x() && diam.point_b().y() == exp_b.y()
	assert verts[diam.index_a()].x() == exp_a.x() && verts[diam.index_a()].y() == exp_a.y()
	assert verts[diam.index_b()].x() == exp_b.x() && verts[diam.index_b()].y() == exp_b.y()

	wd := poly.width()!
	assert verts[wd.edge_start_index()].x() == wd.edge_start().x()
		&& verts[wd.edge_start_index()].y() == wd.edge_start().y()
	assert verts[wd.edge_end_index()].x() == wd.edge_end().x()
		&& verts[wd.edge_end_index()].y() == wd.edge_end().y()
	assert verts[wd.antipodal_index()].x() == wd.antipodal_point().x()
		&& verts[wd.antipodal_index()].y() == wd.antipodal_point().y()

	oa := poly.min_area_bounding_box()!
	op := poly.min_perimeter_bounding_box()!

	// Exact CW reversal + cyclic shift invariance of diameter endpoints, width supporting edge/antipodal, and OBB angles.
	n := verts.len
	shift := n / 2 + 1
	mut rev_v := []Point2{len: n}
	defer {
		unsafe { rev_v.free() }
	}
	for i := 0; i < n; i++ {
		rev_v[i] = verts[(n - 1 - ((i + shift) % n)) % n]
	}
	mut poly_cw := new_polygon2(rev_v)!
	defer {
		poly_cw.destroy()
	}
	d_cw := poly_cw.diameter()!
	assert d_cw.point_a().x() == exp_a.x() && d_cw.point_a().y() == exp_a.y()
	assert d_cw.point_b().x() == exp_b.x() && d_cw.point_b().y() == exp_b.y()
	assert rev_v[d_cw.index_a()].x() == exp_a.x() && rev_v[d_cw.index_a()].y() == exp_a.y()
	assert rev_v[d_cw.index_b()].x() == exp_b.x() && rev_v[d_cw.index_b()].y() == exp_b.y()

	w_cw := poly_cw.width()!
	assert w_cw.edge_start().x() == wd.edge_start().x()
		&& w_cw.edge_start().y() == wd.edge_start().y()
	assert w_cw.edge_end().x() == wd.edge_end().x() && w_cw.edge_end().y() == wd.edge_end().y()
	assert w_cw.antipodal_point().x() == wd.antipodal_point().x()
		&& w_cw.antipodal_point().y() == wd.antipodal_point().y()

	oa_cw := poly_cw.min_area_bounding_box()!
	op_cw := poly_cw.min_perimeter_bounding_box()!
	assert oa_cw.angle_rad() == oa.angle_rad()
	assert op_cw.angle_rad() == op.angle_rad()
}
