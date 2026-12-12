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
	for i := 0; i < n; i++ {
		for j := i + 1; j < n; j++ {
			if verts[i].xv == verts[j].xv && verts[i].yv == verts[j].yv {
				return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has duplicate vertices')
			}
		}
	}
	for i := 0; i < n; i++ {
		prev := verts[(i + n - 1) % n]
		curr := verts[i]
		next := verts[(i + 1) % n]
		o := orient2d(prev, curr, next)!
		if o == .collinear {
			dx1 := curr.xv - prev.xv
			dy1 := curr.yv - prev.yv
			dx2 := next.xv - curr.xv
			dy2 := next.yv - curr.yv
			if dx1 * dx2 + dy1 * dy2 < 0.0 {
				return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has backtracking edge')
			}
		}
	}
	for i := 0; i < n; i++ {
		s1 := new_segment2(verts[i], verts[(i + 1) % n])!
		for j := i + 2; j < n; j++ {
			if i == 0 && j == n - 1 {
				continue
			}
			s2 := new_segment2(verts[j], verts[(j + 1) % n])!
			inter := segment_intersection(s1, s2)!
			if inter.kind() != .disjoint {
				return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 ring is self-intersecting')
			}
		}
	}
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

// signed_area returns the origin-shifted error-free product-expanded Shoelace signed area (> 0 for CCW, < 0 for CW) in unit^2.
pub fn (p &Polygon2) signed_area() !f64 {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon')
	}
	x0 := p.vertices[0].xv
	y0 := p.vertices[0].yv
	mut acc := numeric.new_accumulator(.reject)!
	n := p.vertices.len
	for i := 0; i < n; i++ {
		j := if i + 1 == n { 0 } else { i + 1 }
		xi := p.vertices[i].xv - x0
		yi := p.vertices[i].yv - y0
		xj := p.vertices[j].xv - x0
		yj := p.vertices[j].yv - y0
		if !math.is_finite(xi) || !math.is_finite(yi) || !math.is_finite(xj)
			|| !math.is_finite(yj) {
			return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area overflow')
		}
		p1_hi := xi * yj
		p1_lo := math.fma(xi, yj, -p1_hi)
		p2_hi := xj * yi
		p2_lo := math.fma(xj, yi, -p2_hi)
		if !math.is_finite(p1_hi) || !math.is_finite(p1_lo) || !math.is_finite(p2_hi)
			|| !math.is_finite(p2_lo) {
			return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area overflow')
		}
		d_hi, d_lo := two_diff(p1_hi, p2_hi)
		acc.add(d_hi)!
		acc.add(d_lo)!
		acc.add(p1_lo)!
		acc.add(-p2_lo)!
	}
	s := 0.5 * acc.sum()!
	if !math.is_finite(s) {
		return errors.new_literal(err_overflow, .invalid_input, 'polygon2 signed_area overflow')
	}
	return s
}

// area returns the non-negative area of p as a units.Quantity with Dimension{length: 2}.
pub fn (p &Polygon2) area() !units.Quantity {
	sa := p.signed_area()!
	area_u := units.new_unit(area_dim, p.u.scale() * p.u.scale(), 0.0)!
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
