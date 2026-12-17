module geometry

import base.errors
import kernels.numeric
import kernels.units
import math

// PointLocation classifies a point relative to a simple Polygon2.
// Zero value .unset is invalid and never returned by contains_point.
pub enum PointLocation {
	unset
	outside
	on_boundary
	inside
}

// Winding classifies the ring orientation of a simple Polygon2.
// Zero value .unset is invalid and never returned by winding.
pub enum Winding {
	unset
	clockwise
	counter_clockwise
}

// Polygon2 is a single-owner validated simple 2D polygon (OGC linear ring without self-intersections).
// Call destroy() idempotently under -gc none; zero value Polygon2{} fails closed.
pub struct Polygon2 {
mut:
	vertices []Point2
	bbox     Bounds2
	u        units.Unit
	valid    bool
}

fn extreme_min_index(verts []Point2) int {
	mut idx := 0
	for i := 1; i < verts.len; i++ {
		if verts[i].xv < verts[idx].xv
			|| (verts[i].xv == verts[idx].xv && verts[i].yv < verts[idx].yv) {
			idx = i
		}
	}
	return idx
}

// new_polygon2 constructs a validated simple single-ring Polygon2 from >= 3 ordered vertices
// (at most one closing duplicate equal to vertices[0] is trimmed when vertices.len >= 4).
// Rejects mismatched units, zero-length/backtracking edges, self-touching/self-intersecting rings,
// and collinear zero-area rings with err_degenerate. (Polygons with holes belong to geometry.geo.)
pub fn new_polygon2(vertices []Point2) !Polygon2 {
	if vertices.len < 3 {
		return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 requires at least 3 vertices')
	}
	if !vertices[0].is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon2 vertex')
	}
	u := vertices[0].u
	validate_length_unit(u)!
	for v in vertices {
		if !v.is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon2 vertex')
		}
		validate_same_length_unit(u, v.u)!
	}
	mut n := vertices.len
	if n >= 4 && vertices[n - 1].xv == vertices[0].xv && vertices[n - 1].yv == vertices[0].yv {
		n--
	}
	if n < 3 {
		return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 requires at least 3 distinct vertices')
	}
	mut verts := []Point2{len: n}
	mut ok := false
	defer {
		if !ok {
			unsafe { verts.free() }
		}
	}
	for i := 0; i < n; i++ {
		verts[i] = vertices[i]
	}
	validate_polygon_vertices_unique(verts)!
	for i := 0; i < n; i++ {
		prev := verts[(i + n - 1) % n]
		curr := verts[i]
		next := verts[(i + 1) % n]
		o := orient2d(prev, curr, next)!
		if o == .collinear {
			forward := if curr.xv != prev.xv {
				(curr.xv > prev.xv) == (next.xv > curr.xv)
			} else {
				(curr.yv > prev.yv) == (next.yv > curr.yv)
			}
			if !forward {
				return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has backtracking edge')
			}
		}
	}
	validate_polygon_ring_simple(verts)!
	min_idx := extreme_min_index(verts)
	turn := orient2d(verts[(min_idx + n - 1) % n], verts[min_idx], verts[(min_idx + 1) % n])!
	if turn == .collinear {
		return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 ring is collinear')
	}
	mut min_x := verts[0].xv
	mut min_y := verts[0].yv
	mut max_x := verts[0].xv
	mut max_y := verts[0].yv
	for i := 1; i < n; i++ {
		if verts[i].xv < min_x {
			min_x = verts[i].xv
		}
		if verts[i].yv < min_y {
			min_y = verts[i].yv
		}
		if verts[i].xv > max_x {
			max_x = verts[i].xv
		}
		if verts[i].yv > max_y {
			max_y = verts[i].yv
		}
	}
	bbox := new_bounds2(min_x, min_y, max_x, max_y, u)!
	ok = true
	return Polygon2{
		vertices: verts
		bbox:     bbox
		u:        u
		valid:    true
	}
}

// is_valid reports whether p is a validly constructed, non-destroyed Polygon2.
pub fn (p &Polygon2) is_valid() bool {
	return p.valid && p.vertices.len >= 3
}

// len returns the number of ring vertices in p (0 if invalid).
pub fn (p &Polygon2) len() int {
	if !p.is_valid() {
		return 0
	}
	return p.vertices.len
}

// unit returns the explicit linear length Unit of p.
pub fn (p &Polygon2) unit() units.Unit {
	return p.u
}

// vertices_view returns a non-owning read-only borrowed slice of the polygon vertices (valid until destroy();
// callers must neither mutate nor free it).
pub fn (p &Polygon2) vertices_view() []Point2 {
	if !p.is_valid() {
		return []Point2{}
	}
	return p.vertices
}

// bounds returns the tight axis-aligned Bounds2 of p.
pub fn (p &Polygon2) bounds() !Bounds2 {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon')
	}
	return p.bbox
}

fn exp512_grow_compressed(mut acc Exp512, val f64) {
	if val == 0.0 {
		return
	}
	if acc.len >= 48 {
		mut c := Exp512{}
		exp_compress(&acc, mut c)
		acc = c
	}
	mut q := val
	mut out := 0
	for i := 0; i < acc.len; i++ {
		s, err := two_sum(q, acc.e[i])
		if err != 0.0 {
			acc.e[out] = err
			out++
		}
		q = s
	}
	if q != 0.0 {
		acc.e[out] = q
		out++
	}
	acc.len = out
}

fn scaled_two_prod(a f64, b f64, prod_sh int) (f64, f64, bool) {
	if a == 0.0 || b == 0.0 {
		return 0.0, 0.0, false
	}
	if prod_sh == 0 {
		hi := a * b
		if math.is_finite(hi) && math.abs(hi) >= 1e-290 {
			lo := math.fma(a, b, -hi)
			if math.is_finite(lo) {
				return hi, lo, false
			}
		}
	}
	_, ea := math.frexp(a)
	_, eb := math.frexp(b)
	sa := math.ldexp(a, -ea)
	sb := math.ldexp(b, -eb)
	hi_u := sa * sb
	lo_u := math.fma(sa, sb, -hi_u)
	e := ea + eb + prod_sh
	hi := math.ldexp(hi_u, e)
	lo := math.ldexp(lo_u, e)
	lost := math.ldexp(hi, -e) != hi_u || (lo_u != 0.0 && math.ldexp(lo, -e) != lo_u)
	return hi, lo, lost
}

fn update_max_prod_exp(a f64, b f64, has_cur bool, cur_exp int) (bool, int) {
	if a == 0.0 || b == 0.0 {
		return has_cur, cur_exp
	}
	_, ea := math.frexp(a)
	_, eb := math.frexp(b)
	e := ea + eb
	if !has_cur || e > cur_exp {
		return true, e
	}
	return has_cur, cur_exp
}

fn accumulate_signed_area(p &Polygon2, x0 f64, y0 f64, pre_sh_x int, pre_sh_y int, prod_sh int) (f64, f64, bool) {
	n := p.vertices.len
	mut acc := Exp512{}
	mut had_tiny := false
	for i := 0; i < n; i++ {
		j := if i + 1 == n { 0 } else { i + 1 }
		vxi := if pre_sh_x != 0 { math.ldexp(p.vertices[i].xv, pre_sh_x) } else { p.vertices[i].xv }
		vyi := if pre_sh_y != 0 { math.ldexp(p.vertices[i].yv, pre_sh_y) } else { p.vertices[i].yv }
		vxj := if pre_sh_x != 0 { math.ldexp(p.vertices[j].xv, pre_sh_x) } else { p.vertices[j].xv }
		vyj := if pre_sh_y != 0 { math.ldexp(p.vertices[j].yv, pre_sh_y) } else { p.vertices[j].yv }
		xi_hi, xi_lo := two_diff(vxi, x0)
		yi_hi, yi_lo := two_diff(vyi, y0)
		xj_hi, xj_lo := two_diff(vxj, x0)
		yj_hi, yj_lo := two_diff(vyj, y0)
		p1_hi, p1_lo, u1 := scaled_two_prod(xi_hi, yj_hi, prod_sh)
		p2_hi, p2_lo, u2 := scaled_two_prod(xj_hi, yi_hi, prod_sh)
		if u1 || u2 {
			had_tiny = true
		}
		exp512_grow_compressed(mut acc, p1_hi)
		exp512_grow_compressed(mut acc, p1_lo)
		exp512_grow_compressed(mut acc, -p2_hi)
		exp512_grow_compressed(mut acc, -p2_lo)
		if xi_lo != 0.0 || yi_lo != 0.0 || xj_lo != 0.0 || yj_lo != 0.0 {
			c1_hi, c1_lo, uc1 := scaled_two_prod(xi_hi, yj_lo, prod_sh)
			c2_hi, c2_lo, uc2 := scaled_two_prod(xi_lo, yj_hi, prod_sh)
			c3_hi, c3_lo, uc3 := scaled_two_prod(xj_hi, yi_lo, prod_sh)
			c4_hi, c4_lo, uc4 := scaled_two_prod(xj_lo, yi_hi, prod_sh)
			q1_hi, q1_lo, uq1 := scaled_two_prod(xi_lo, yj_lo, prod_sh)
			q2_hi, q2_lo, uq2 := scaled_two_prod(xj_lo, yi_lo, prod_sh)
			if uc1 || uc2 || uc3 || uc4 || uq1 || uq2 {
				had_tiny = true
			}
			exp512_grow_compressed(mut acc, c1_hi)
			exp512_grow_compressed(mut acc, c1_lo)
			exp512_grow_compressed(mut acc, c2_hi)
			exp512_grow_compressed(mut acc, c2_lo)
			exp512_grow_compressed(mut acc, -c3_hi)
			exp512_grow_compressed(mut acc, -c3_lo)
			exp512_grow_compressed(mut acc, -c4_hi)
			exp512_grow_compressed(mut acc, -c4_lo)
			exp512_grow_compressed(mut acc, q1_hi)
			exp512_grow_compressed(mut acc, q1_lo)
			exp512_grow_compressed(mut acc, -q2_hi)
			exp512_grow_compressed(mut acc, -q2_lo)
		}
	}
	mut final_exp := Exp512{}
	exp_compress(&acc, mut final_exp)
	mut raw_hi := 0.0
	mut raw_lo := 0.0
	if final_exp.len == 1 {
		raw_hi = final_exp.e[0]
	} else if final_exp.len >= 2 {
		raw_hi, raw_lo = two_sum(final_exp.e[final_exp.len - 1], final_exp.e[final_exp.len - 2])
		if raw_lo == 0.0 && final_exp.len >= 3 {
			raw_lo = final_exp.e[final_exp.len - 3]
		}
	}
	return raw_hi, raw_lo, had_tiny
}

// signed_area returns the origin-shifted exact Shewchuk-expansion Shoelace signed area (> 0 for CCW, < 0 for CW) in unit^2.
pub fn (p &Polygon2) signed_area() !f64 {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon')
	}
	n := p.vertices.len
	// Choose canonical permutation- and winding-invariant anchor with minimal max(|x|, |y|)
	// so extreme vertices do not induce artificial cancellation on cyclic permutations.
	mut anchor_idx := 0
	mut best_mag := math.max(math.abs(p.vertices[0].xv), math.abs(p.vertices[0].yv))
	for i := 1; i < n; i++ {
		mag := math.max(math.abs(p.vertices[i].xv), math.abs(p.vertices[i].yv))
		if mag < best_mag || (mag == best_mag && point_less(p.vertices[i], p.vertices[anchor_idx])) {
			best_mag = mag
			anchor_idx = i
		}
	}
	// Pre-scale an axis by 2^-2 only when raw coordinate subtraction v[i] - anchor actually overflows f64.
	mut pre_sh_x := 0
	mut pre_sh_y := 0
	raw_x0 := p.vertices[anchor_idx].xv
	raw_y0 := p.vertices[anchor_idx].yv
	for i := 0; i < n; i++ {
		if pre_sh_x == 0 && !math.is_finite(p.vertices[i].xv - raw_x0) {
			pre_sh_x = -2
		}
		if pre_sh_y == 0 && !math.is_finite(p.vertices[i].yv - raw_y0) {
			pre_sh_y = -2
		}
	}
	x0 := if pre_sh_x != 0 { math.ldexp(raw_x0, pre_sh_x) } else { raw_x0 }
	y0 := if pre_sh_y != 0 { math.ldexp(raw_y0, pre_sh_y) } else { raw_y0 }

	// Pass 1: find the maximum exact product exponent across all edges without shifting factors into subnormals.
	mut has_prod := false
	mut max_prod_exp := 0
	mut pre_tiny := false
	min_norm := 2.2250738585072014e-308
	if pre_sh_x != 0 {
		for i := 0; i < n; i++ {
			v := p.vertices[i].xv
			if v != 0.0 && math.abs(math.ldexp(v, pre_sh_x)) < min_norm {
				pre_tiny = true
			}
		}
	}
	if pre_sh_y != 0 {
		for i := 0; i < n; i++ {
			v := p.vertices[i].yv
			if v != 0.0 && math.abs(math.ldexp(v, pre_sh_y)) < min_norm {
				pre_tiny = true
			}
		}
	}
	for i := 0; i < n; i++ {
		j := if i + 1 == n { 0 } else { i + 1 }
		vxi := if pre_sh_x != 0 { math.ldexp(p.vertices[i].xv, pre_sh_x) } else { p.vertices[i].xv }
		vyi := if pre_sh_y != 0 { math.ldexp(p.vertices[i].yv, pre_sh_y) } else { p.vertices[i].yv }
		vxj := if pre_sh_x != 0 { math.ldexp(p.vertices[j].xv, pre_sh_x) } else { p.vertices[j].xv }
		vyj := if pre_sh_y != 0 { math.ldexp(p.vertices[j].yv, pre_sh_y) } else { p.vertices[j].yv }
		xi_hi, xi_lo := two_diff(vxi, x0)
		yi_hi, yi_lo := two_diff(vyi, y0)
		xj_hi, xj_lo := two_diff(vxj, x0)
		yj_hi, yj_lo := two_diff(vyj, y0)
		has_prod, max_prod_exp = update_max_prod_exp(xi_hi, yj_hi, has_prod, max_prod_exp)
		has_prod, max_prod_exp = update_max_prod_exp(xj_hi, yi_hi, has_prod, max_prod_exp)
		if xi_lo != 0.0 || yi_lo != 0.0 || xj_lo != 0.0 || yj_lo != 0.0 {
			has_prod, max_prod_exp = update_max_prod_exp(xi_hi, yj_lo, has_prod, max_prod_exp)
			has_prod, max_prod_exp = update_max_prod_exp(xi_lo, yj_hi, has_prod, max_prod_exp)
			has_prod, max_prod_exp = update_max_prod_exp(xj_hi, yi_lo, has_prod, max_prod_exp)
			has_prod, max_prod_exp = update_max_prod_exp(xj_lo, yi_hi, has_prod, max_prod_exp)
			has_prod, max_prod_exp = update_max_prod_exp(xi_lo, yj_lo, has_prod, max_prod_exp)
			has_prod, max_prod_exp = update_max_prod_exp(xj_lo, yi_lo, has_prod, max_prod_exp)
		}
	}
	if !has_prod {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area underflow')
	}
	// Keep scaled products in [-900, +900] exponent range; if the fast unscaled path detects
	// genuine product precision loss while upward headroom remains, retry with full +900 headroom.
	mut prod_sh := if max_prod_exp > 900 || max_prod_exp < -900 {
		900 - max_prod_exp
	} else {
		0
	}
	mut raw_hi, mut raw_lo, mut prod_tiny := accumulate_signed_area(p, x0, y0, pre_sh_x, pre_sh_y,
		prod_sh)
	if prod_tiny && prod_sh == 0 && max_prod_exp < 900 {
		prod_sh = 900 - max_prod_exp
		raw_hi, raw_lo, prod_tiny = accumulate_signed_area(p, x0, y0, pre_sh_x, pre_sh_y, prod_sh)
	}
	had_tiny := pre_tiny || prod_tiny
	if !math.is_finite(raw_hi) {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area overflow')
	}
	if had_tiny && math.abs(raw_hi) < 1e-290 {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area precision overflow')
	}
	final_sh := -prod_sh - pre_sh_x - pre_sh_y - 1
	// Break exact halfway ties in the subnormal range (including the min_norm boundary)
	// strictly by the sign of raw_lo, without nudging non-midpoint values.
	mut s := math.ldexp(raw_hi, final_sh)
	if math.is_finite(s) && math.abs(s) <= min_norm && raw_lo != 0.0 {
		s_back := math.ldexp(s, -final_sh)
		half_ulp_back := math.ldexp(1.0, -1075 - final_sh)
		if math.abs(raw_hi - s_back) == half_ulp_back {
			nudged := if raw_lo > 0.0 {
				math.nextafter(raw_hi, math.inf(1))
			} else {
				math.nextafter(raw_hi, math.inf(-1))
			}
			s = math.ldexp(nudged, final_sh)
		}
	}
	if !math.is_finite(s) {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area overflow')
	}
	if s == 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area underflow')
	}
	return s
}

// area returns the non-negative area of p as a units.Quantity with Dimension{length: 2}.
pub fn (p &Polygon2) area() !units.Quantity {
	sa := p.signed_area()!
	ms, es := math.frexp(p.u.scale())
	area_scale := math.ldexp(ms * ms, es + es)
	if !math.is_finite(area_scale) || area_scale <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 area unit scale overflow')
	}
	area_u := units.new_unit(area_dim, area_scale, 0.0)!
	return units.new_quantity(math.abs(sa), area_u)
}

// perimeter returns the sum of edge lengths of p as a units.Quantity in p.unit().
pub fn (p &Polygon2) perimeter() !units.Quantity {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon')
	}
	mut acc := numeric.new_accumulator(.reject)!
	n := p.vertices.len
	for i := 0; i < n; i++ {
		j := if i + 1 == n { 0 } else { i + 1 }
		d := p.vertices[i].distance(p.vertices[j])!
		acc.add(d.value())!
	}
	total := acc.sum()!
	if !math.is_finite(total) {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 perimeter overflow')
	}
	return units.new_quantity(total, p.u)
}

// winding returns the exact ring orientation (.counter_clockwise or .clockwise) determined via exact
// Shewchuk orient2d at the lexicographically minimum extreme vertex (immune to translation cancellation).
pub fn (p &Polygon2) winding() !Winding {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon')
	}
	n := p.vertices.len
	idx := extreme_min_index(p.vertices)
	o := orient2d(p.vertices[(idx + n - 1) % n], p.vertices[idx], p.vertices[(idx + 1) % n])!
	if o == .counter_clockwise {
		return .counter_clockwise
	}
	if o == .clockwise {
		return .clockwise
	}
	return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 ring is collinear')
}

// contains_point classifies pt against p using exact orient2d winding numbers.
pub fn (p &Polygon2) contains_point(pt Point2) !PointLocation {
	if !p.is_valid() || !pt.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon or point2')
	}
	validate_same_length_unit(p.u, pt.u)!
	if !p.bbox.contains_point(pt)! {
		return .outside
	}
	mut wn := 0
	n := p.vertices.len
	for i := 0; i < n; i++ {
		j := if i + 1 == n { 0 } else { i + 1 }
		vi := p.vertices[i]
		vj := p.vertices[j]
		if pt.xv >= math.min(vi.xv, vj.xv) && pt.xv <= math.max(vi.xv, vj.xv)
			&& pt.yv >= math.min(vi.yv, vj.yv) && pt.yv <= math.max(vi.yv, vj.yv) {
			seg := new_segment2(vi, vj)!
			if point_on_segment(pt, seg)! {
				return .on_boundary
			}
		}
		if vi.yv <= pt.yv {
			if vj.yv > pt.yv && orient2d(vi, vj, pt)! == .counter_clockwise {
				wn++
			}
		} else {
			if vj.yv <= pt.yv && orient2d(vi, vj, pt)! == .clockwise {
				wn--
			}
		}
	}
	if wn != 0 {
		return .inside
	}
	return .outside
}

// destroy releases owned vertex storage idempotently under -gc none.
pub fn (mut p Polygon2) destroy() {
	if p.vertices.cap > 0 {
		unsafe { p.vertices.free() }
	}
	p = Polygon2{}
}

fn point_less(a Point2, b Point2) bool {
	return a.xv < b.xv || (a.xv == b.xv && a.yv < b.yv)
}

fn sort_points_xy(mut pts []Point2) {
	mut gap := pts.len / 2
	for gap > 0 {
		for i := gap; i < pts.len; i++ {
			tmp := pts[i]
			mut j := i
			for j >= gap && point_less(tmp, pts[j - gap]) {
				pts[j] = pts[j - gap]
				j -= gap
			}
			pts[j] = tmp
		}
		gap /= 2
	}
}

// convex_hull computes the CCW convex hull of points using Andrew's monotone chain and exact orient2d.
// Rejects empty/mismatched-unit inputs and degenerate (< 3 non-collinear) point sets with err_degenerate.
pub fn convex_hull(points []Point2) !Polygon2 {
	if points.len < 3 {
		return errors.new_literal(err_degenerate, .invalid_input, 'convex_hull requires at least 3 points')
	}
	if !points[0].is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	u := points[0].u
	validate_length_unit(u)!
	for pt in points {
		if !pt.is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
		}
		validate_same_length_unit(u, pt.u)!
	}
	mut sorted := []Point2{len: points.len}
	defer {
		unsafe { sorted.free() }
	}
	for i := 0; i < points.len; i++ {
		sorted[i] = points[i]
	}
	sort_points_xy(mut sorted)
	mut unique_len := 0
	for i := 0; i < sorted.len; i++ {
		if unique_len == 0 || sorted[i].xv != sorted[unique_len - 1].xv
			|| sorted[i].yv != sorted[unique_len - 1].yv {
			sorted[unique_len] = sorted[i]
			unique_len++
		}
	}
	if unique_len < 3 {
		return errors.new_literal(err_degenerate, .invalid_input, 'convex_hull requires at least 3 distinct points')
	}
	mut hull := []Point2{len: unique_len * 2}
	defer {
		unsafe { hull.free() }
	}
	mut k := 0
	for i := 0; i < unique_len; i++ {
		for k >= 2 && orient2d(hull[k - 2], hull[k - 1], sorted[i])! != .counter_clockwise {
			k--
		}
		hull[k] = sorted[i]
		k++
	}
	t := k + 1
	for i := unique_len - 2; i >= 0; i-- {
		for k >= t && orient2d(hull[k - 2], hull[k - 1], sorted[i])! != .counter_clockwise {
			k--
		}
		hull[k] = sorted[i]
		k++
	}
	hull_len := k - 1
	if hull_len < 3 {
		return errors.new_literal(err_degenerate, .invalid_input, 'convex_hull points are collinear')
	}
	return new_polygon2(hull[..hull_len])
}
