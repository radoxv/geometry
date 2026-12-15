module geometry

import base.errors
import kernels.units
import math

// PolygonDiameter is the 0-heap result of rotating-calipers diameter computation on a convex Polygon2.
// Zero value PolygonDiameter{} is invalid (is_valid() == false) and fails closed.
pub struct PolygonDiameter {
	pa    Point2
	pb    Point2
	ia    int
	ib    int
	dist  f64
	u     units.Unit
	valid bool
}

// is_valid reports whether d was produced by Polygon2.diameter.
pub fn (d PolygonDiameter) is_valid() bool {
	return d.valid && d.u.is_valid()
}

// point_a returns the canonically first antipodal endpoint of the diameter pair.
pub fn (d PolygonDiameter) point_a() Point2 {
	return d.pa
}

// point_b returns the canonically second antipodal endpoint of the diameter pair.
pub fn (d PolygonDiameter) point_b() Point2 {
	return d.pb
}

// index_a returns the vertex index of point_a() in the source Polygon2.
pub fn (d PolygonDiameter) index_a() int {
	return d.ia
}

// index_b returns the vertex index of point_b() in the source Polygon2.
pub fn (d PolygonDiameter) index_b() int {
	return d.ib
}

// unit returns the explicit linear length Unit of d.
pub fn (d PolygonDiameter) unit() units.Unit {
	return d.u
}

// distance returns the maximum vertex-pair Euclidean distance as a units.Quantity in d.unit().
pub fn (d PolygonDiameter) distance() !units.Quantity {
	if !d.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon diameter')
	}
	return units.new_quantity(d.dist, d.u)
}

// PolygonWidth is the 0-heap result of rotating-calipers minimum width computation on a convex Polygon2.
// Zero value PolygonWidth{} is invalid (is_valid() == false) and fails closed.
pub struct PolygonWidth {
	es    Point2
	ee    Point2
	ap    Point2
	esi   int
	eei   int
	api   int
	nx    f64
	ny    f64
	dist  f64
	u     units.Unit
	valid bool
}

// is_valid reports whether w was produced by Polygon2.width.
pub fn (w PolygonWidth) is_valid() bool {
	return w.valid && w.u.is_valid()
}

// edge_start returns the start vertex of the supporting edge achieving minimum width.
pub fn (w PolygonWidth) edge_start() Point2 {
	return w.es
}

// edge_end returns the end vertex of the supporting edge achieving minimum width.
pub fn (w PolygonWidth) edge_end() Point2 {
	return w.ee
}

// antipodal_point returns the opposite supporting vertex achieving minimum width.
pub fn (w PolygonWidth) antipodal_point() Point2 {
	return w.ap
}

// edge_start_index returns the vertex index of edge_start() in the source Polygon2.
pub fn (w PolygonWidth) edge_start_index() int {
	return w.esi
}

// edge_end_index returns the vertex index of edge_end() in the source Polygon2.
pub fn (w PolygonWidth) edge_end_index() int {
	return w.eei
}

// antipodal_index returns the vertex index of antipodal_point() in the source Polygon2.
pub fn (w PolygonWidth) antipodal_index() int {
	return w.api
}

// normal_x returns the X component of the unit inward normal perpendicular to the supporting lines.
pub fn (w PolygonWidth) normal_x() f64 {
	return w.nx
}

// normal_y returns the Y component of the unit inward normal perpendicular to the supporting lines.
pub fn (w PolygonWidth) normal_y() f64 {
	return w.ny
}

// unit returns the explicit linear length Unit of w.
pub fn (w PolygonWidth) unit() units.Unit {
	return w.u
}

// distance returns the minimum distance between parallel supporting lines as a units.Quantity in w.unit().
pub fn (w PolygonWidth) distance() !units.Quantity {
	if !w.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon width')
	}
	return units.new_quantity(w.dist, w.u)
}

// OrientedBox2 is a 0-heap canonical 2D oriented bounding box carrying an explicit linear length Unit.
// Its orthonormal frame satisfies width >= height > 0, angle_rad in [0, pi) (and [0, pi/2) when
// width == height in f64), and corners c0..c3 ordered counter-clockwise with c1 - c0 along axis_u.
// When extreme coordinates or translations make distinct CCW f64 corners unrepresentable, width(),
// height(), area(), and perimeter() remain accurate while corner(), corners(), and bounds() fail
// closed with err_overflow. Zero value OrientedBox2{} is invalid (is_valid() == false) and fails closed.
pub struct OrientedBox2 {
	ctr        Point2
	c0         Point2
	c1         Point2
	c2         Point2
	c3         Point2
	ux         f64
	uy         f64
	ang        f64
	wv         f64
	hv         f64
	u          units.Unit
	corners_ok bool
	valid      bool
}

// is_valid reports whether b was produced by a validated oriented bounding box computation.
pub fn (b OrientedBox2) is_valid() bool {
	return b.valid && b.u.is_valid()
}

// center returns the geometric center Point2 of b in b.unit().
pub fn (b OrientedBox2) center() Point2 {
	return b.ctr
}

// axis_u_x returns the X component of the canonical primary unit axis (along width).
pub fn (b OrientedBox2) axis_u_x() f64 {
	return b.ux
}

// axis_u_y returns the Y component of the canonical primary unit axis (along width).
pub fn (b OrientedBox2) axis_u_y() f64 {
	return b.uy
}

// axis_v_x returns the X component of the secondary unit axis (90 deg CCW from axis_u, along height).
pub fn (b OrientedBox2) axis_v_x() f64 {
	return clean_caliper_zero(-b.uy)
}

// axis_v_y returns the Y component of the secondary unit axis (90 deg CCW from axis_u, along height).
pub fn (b OrientedBox2) axis_v_y() f64 {
	return clean_caliper_zero(b.ux)
}

// angle_rad returns the canonical orientation angle atan2(axis_u_y, axis_u_x) in [0, pi).
pub fn (b OrientedBox2) angle_rad() f64 {
	return b.ang
}

// unit returns the explicit linear length Unit of b.
pub fn (b OrientedBox2) unit() units.Unit {
	return b.u
}

// width returns the primary side length (>= height) of b as a units.Quantity in b.unit().
pub fn (b OrientedBox2) width() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	return units.new_quantity(b.wv, b.u)
}

// height returns the secondary side length (<= width) of b as a units.Quantity in b.unit().
pub fn (b OrientedBox2) height() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	return units.new_quantity(b.hv, b.u)
}

// area returns width * height as a units.Quantity with Dimension{length: 2} (fails closed on overflow).
pub fn (b OrientedBox2) area() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	mw, ew := math.frexp(b.wv)
	mh, eh := math.frexp(b.hv)
	a := math.ldexp(mw * mh, ew + eh)
	if !math.is_finite(a) || a <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 area overflow')
	}
	ms, es := math.frexp(b.u.scale())
	area_scale := math.ldexp(ms * ms, es + es)
	if !math.is_finite(area_scale) || area_scale <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 area unit scale overflow')
	}
	area_u := units.new_unit(area_dim, area_scale, 0.0)!
	return units.new_quantity(a, area_u)
}

// perimeter returns 2 * (width + height) as a units.Quantity in b.unit() (fails closed on overflow).
pub fn (b OrientedBox2) perimeter() !units.Quantity {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	p := 2.0 * (b.wv + b.hv)
	if !math.is_finite(p) {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 perimeter overflow')
	}
	return units.new_quantity(p, b.u)
}

// corner returns the index-th CCW corner (0..3) of b; fails closed on invalid b, out-of-range index,
// or when extreme translation/aspect ratio makes distinct CCW f64 corners unrepresentable (err_overflow).
pub fn (b OrientedBox2) corner(index int) !Point2 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	if !b.corners_ok {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 corners are not representable as distinct CCW points')
	}
	return match index {
		0 { b.c0 }
		1 { b.c1 }
		2 { b.c2 }
		3 { b.c3 }
		else {
			errors.new_literal(err_invalid_config, .invalid_input, 'oriented_box2 corner index must be in 0..3')
		}
	}
}

// corners returns all 4 CCW corners [c0, c1, c2, c3] of b; fails closed with err_overflow if the
// corners cannot be represented as 4 distinct strictly CCW f64 points.
pub fn (b OrientedBox2) corners() ![4]Point2 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	if !b.corners_ok {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 corners are not representable as distinct CCW points')
	}
	return [b.c0, b.c1, b.c2, b.c3]!
}

// bounds returns the tight axis-aligned Bounds2 enclosing the 4 corners of b; fails closed with
// err_overflow if the corners cannot be represented as 4 distinct strictly CCW f64 points.
pub fn (b OrientedBox2) bounds() !Bounds2 {
	if !b.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized oriented_box2')
	}
	if !b.corners_ok {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 corners are not representable as distinct CCW points')
	}
	min_x := math.min(math.min(b.c0.xv, b.c1.xv), math.min(b.c2.xv, b.c3.xv))
	min_y := math.min(math.min(b.c0.yv, b.c1.yv), math.min(b.c2.yv, b.c3.yv))
	max_x := math.max(math.max(b.c0.xv, b.c1.xv), math.max(b.c2.xv, b.c3.xv))
	max_y := math.max(math.max(b.c0.yv, b.c1.yv), math.max(b.c2.yv, b.c3.yv))
	return new_bounds2(min_x, min_y, max_x, max_y, b.u)
}

const exp32_cap = 32

struct Exp32 {
mut:
	e   [32]f64
	len int
	exp int
}

struct VecExp16 {
mut:
	x   Exp16
	y   Exp16
	exp int
}

struct ScaledExp512 {
mut:
	e   Exp512
	exp int
}

enum ConvexStatus {
	not_convex
	valid_convex
}

struct ConvexInfo {
	status        ConvexStatus
	is_cw         bool
	has_collinear bool
	first_corner  int
	strict_count  int
}

struct ScaledVal {
	m   f64
	exp int
}

enum BoxObjective {
	min_area
	min_perimeter
}

struct DiameterBest {
mut:
	pa       Point2
	pb       Point2
	ia       int
	ib       int
	dsq      f64
	has_dsq  bool
	scaled_l ScaledVal
	has_best bool
}

struct BoxCandidate {
	es            Point2
	ee            Point2
	pt_l          Point2
	pt_r          Point2
	pt_t          Point2
	len_sv        ScaledVal
	ext_u_sv      ScaledVal
	ext_v_sv      ScaledVal
	area_sv       ScaledVal
	half_perim_sv ScaledVal
	has_best      bool
}

@[inline]
fn clean_caliper_zero(v f64) f64 {
	return if v == 0.0 { 0.0 } else { v }
}

@[inline]
fn step_ccw(idx int, n int, is_cw bool) int {
	if is_cw {
		return if idx == 0 { n - 1 } else { idx - 1 }
	}
	return if idx + 1 == n { 0 } else { idx + 1 }
}

@[inline]
fn step_cw(idx int, n int, is_cw bool) int {
	if is_cw {
		return if idx + 1 == n { 0 } else { idx + 1 }
	}
	return if idx == 0 { n - 1 } else { idx - 1 }
}

@[inline]
fn scaled_zero() ScaledVal {
	return ScaledVal{
		m:   0.0
		exp: -1_000_000
	}
}

@[inline]
fn scaled_from_pos(v f64) ScaledVal {
	if v <= 0.0 {
		return scaled_zero()
	}
	mv, ev := math.frexp(v)
	return ScaledVal{
		m:   mv
		exp: ev
	}
}

@[inline]
fn scaled_mul(a ScaledVal, b ScaledVal) ScaledVal {
	if a.m == 0.0 || b.m == 0.0 {
		return scaled_zero()
	}
	mp, ep := math.frexp(a.m * b.m)
	return ScaledVal{
		m:   mp
		exp: a.exp + b.exp + ep
	}
}

@[inline]
fn scaled_div(a ScaledVal, b ScaledVal) ScaledVal {
	if a.m == 0.0 {
		return scaled_zero()
	}
	mq, eq := math.frexp(a.m / b.m)
	return ScaledVal{
		m:   mq
		exp: a.exp - b.exp + eq
	}
}

fn scaled_add(a ScaledVal, b ScaledVal) ScaledVal {
	if a.m == 0.0 {
		return b
	}
	if b.m == 0.0 {
		return a
	}
	hi := if a.exp >= b.exp { a } else { b }
	lo := if a.exp >= b.exp { b } else { a }
	diff := hi.exp - lo.exp
	if diff >= 60 {
		return hi
	}
	s := hi.m + math.ldexp(lo.m, -diff)
	ms, es := math.frexp(s)
	return ScaledVal{
		m:   ms
		exp: hi.exp + es
	}
}

fn scaled_to_f64(v ScaledVal) !f64 {
	if v.m <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'calipers positive value underflow')
	}
	res := math.ldexp(v.m, v.exp)
	if !math.is_finite(res) || res <= 0.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'calipers value overflow')
	}
	return res
}

// scaled_cmp_near returns -2 when provably a < b, +2 when provably a > b, and 0 when within 1e-11 relative.
@[inline]
fn scaled_cmp_near(a ScaledVal, b ScaledVal) int {
	if a.m == 0.0 && b.m == 0.0 {
		return 0
	}
	if a.m == 0.0 {
		return -2
	}
	if b.m == 0.0 {
		return 2
	}
	if a.exp <= b.exp - 2 {
		return -2
	}
	if a.exp >= b.exp + 2 {
		return 2
	}
	va := if a.exp > b.exp { a.m * 2.0 } else { a.m }
	vb := if b.exp > a.exp { b.m * 2.0 } else { b.m }
	diff := va - vb
	tol := 1e-11 * math.max(va, vb)
	if diff < -tol {
		return -2
	}
	if diff > tol {
		return 2
	}
	return 0
}

fn exp32_push(mut h Exp32, val f64) ! {
	if val != 0.0 {
		if h.len >= exp32_cap {
			return errors.new_literal(err_overflow, .invalid_input, 'calipers exp32 capacity overflow')
		}
		h.e[h.len] = val
		h.len++
	}
}

fn exp32_negate(a &Exp32, mut h Exp32) {
	h.len = a.len
	for i := 0; i < a.len; i++ {
		h.e[i] = -a.e[i]
	}
}

fn exp32_sum(a &Exp32, b &Exp32, mut h Exp32) ! {
	h.len = 0
	if a.len == 0 {
		for i := 0; i < b.len; i++ {
			h.e[i] = b.e[i]
		}
		h.len = b.len
		return
	}
	if b.len == 0 {
		for i := 0; i < a.len; i++ {
			h.e[i] = a.e[i]
		}
		h.len = a.len
		return
	}
	mut ai := 0
	mut bi := 0
	mut enow := a.e[0]
	mut fnow := b.e[0]
	mut q := 0.0
	if (fnow > enow) == (fnow > -enow) {
		q = enow
		ai++
		if ai < a.len {
			enow = a.e[ai]
		}
	} else {
		q = fnow
		bi++
		if bi < b.len {
			fnow = b.e[bi]
		}
	}
	mut qnew := 0.0
	mut hh := 0.0
	if ai < a.len && bi < b.len {
		if (fnow > enow) == (fnow > -enow) {
			qnew, hh = two_sum(enow, q)
			ai++
			if ai < a.len {
				enow = a.e[ai]
			}
		} else {
			qnew, hh = two_sum(fnow, q)
			bi++
			if bi < b.len {
				fnow = b.e[bi]
			}
		}
		q = qnew
		exp32_push(mut h, hh)!
		for ai < a.len && bi < b.len {
			if (fnow > enow) == (fnow > -enow) {
				qnew, hh = two_sum(q, enow)
				ai++
				if ai < a.len {
					enow = a.e[ai]
				}
			} else {
				qnew, hh = two_sum(q, fnow)
				bi++
				if bi < b.len {
					fnow = b.e[bi]
				}
			}
			q = qnew
			exp32_push(mut h, hh)!
		}
	}
	for ai < a.len {
		qnew, hh = two_sum(q, enow)
		ai++
		if ai < a.len {
			enow = a.e[ai]
		}
		q = qnew
		exp32_push(mut h, hh)!
	}
	for bi < b.len {
		qnew, hh = two_sum(q, fnow)
		bi++
		if bi < b.len {
			fnow = b.e[bi]
		}
		q = qnew
		exp32_push(mut h, hh)!
	}
	exp32_push(mut h, q)!
}

fn exp32_sub(a &Exp32, b &Exp32, mut h Exp32) ! {
	mut nb := Exp32{}
	exp32_negate(b, mut nb)
	exp32_sum(a, &nb, mut h)!
}

fn exp32_scale(e &Exp32, b f64, mut h Exp32) ! {
	h.len = 0
	if e.len == 0 || b == 0.0 {
		return
	}
	mut q, hh0 := two_product(e.e[0], b)!
	exp32_push(mut h, hh0)!
	for i := 1; i < e.len; i++ {
		p1, p0 := two_product(e.e[i], b)!
		s1, hh1 := two_sum(q, p0)
		exp32_push(mut h, hh1)!
		s2, hh2 := two_sum(p1, s1)
		q = s2
		exp32_push(mut h, hh2)!
	}
	exp32_push(mut h, q)!
}

fn exp32_mul(a &Exp32, b &Exp32, mut h Exp32) ! {
	h.len = 0
	if a.len == 0 || b.len == 0 {
		return
	}
	mut acc := Exp32{}
	mut term := Exp32{}
	mut tmp := Exp32{}
	for i := 0; i < b.len; i++ {
		exp32_scale(a, b.e[i], mut term)!
		exp32_sum(&acc, &term, mut tmp)!
		acc = tmp
	}
	h = acc
}

fn exp32_compress(e &Exp32, mut h Exp32) {
	if e.len <= 1 {
		h.len = e.len
		if e.len == 1 {
			h.e[0] = e.e[0]
		}
		return
	}
	mut q := e.e[e.len - 1]
	mut bottom := e.len - 1
	for i := e.len - 2; i >= 0; i-- {
		qnew, hh := two_sum(q, e.e[i])
		if hh != 0.0 {
			h.e[bottom] = qnew
			bottom--
			q = hh
		} else {
			q = qnew
		}
	}
	h.e[bottom] = q
	mut top := 0
	for i := bottom + 1; i < e.len; i++ {
		qnew, hh := two_sum(h.e[i], q)
		if hh != 0.0 {
			h.e[top] = hh
			top++
		}
		q = qnew
	}
	if q != 0.0 {
		h.e[top] = q
		top++
	}
	h.len = top
}

fn exp32_sign(e &Exp32) int {
	for i := e.len - 1; i >= 0; i-- {
		if e.e[i] > 0.0 {
			return 1
		}
		if e.e[i] < 0.0 {
			return -1
		}
	}
	return 0
}

fn exp32_normalize_pos(mut e Exp32) ! {
	mut c := Exp32{}
	exp32_compress(&e, mut c)
	if c.len == 0 {
		e.len = 0
		e.exp = 0
		return
	}
	if exp32_sign(&c) < 0 {
		mut neg := Exp32{}
		exp32_negate(&c, mut neg)
		c = neg
	}
	_, te := math.frexp(c.e[c.len - 1])
	shift := -te
	e.len = c.len
	for i := 0; i < c.len; i++ {
		e.e[i] = scale_coord(c.e[i], shift)!
	}
	e.exp += te
}

fn exp32_shift_pow2(e &Exp32, shift int, mut h Exp32) ! {
	h.len = e.len
	h.exp = e.exp
	for i := 0; i < e.len; i++ {
		h.e[i] = scale_coord(e.e[i], shift)!
	}
}

fn exp32_pos_diff(u &Exp32, v &Exp32, mut out Exp32) ! {
	out.len = 0
	out.exp = 0
	if u.len == 0 && v.len == 0 {
		return
	}
	if u.len == 0 {
		out.e[0] = -1.0
		out.len = 1
		return
	}
	if v.len == 0 {
		out.e[0] = 1.0
		out.len = 1
		return
	}
	if u.exp >= v.exp + 2 {
		out.e[0] = 1.0
		out.len = 1
		return
	}
	if v.exp >= u.exp + 2 {
		out.e[0] = -1.0
		out.len = 1
		return
	}
	mut ua := Exp32{
		len: u.len
		exp: u.exp
	}
	mut va := Exp32{
		len: v.len
		exp: v.exp
	}
	u_shift := if v.exp == u.exp + 1 { -1 } else { 0 }
	v_shift := if u.exp == v.exp + 1 { -1 } else { 0 }
	for i := 0; i < u.len; i++ {
		ua.e[i] = if u_shift != 0 { scale_coord(u.e[i], u_shift)! } else { u.e[i] }
	}
	for i := 0; i < v.len; i++ {
		va.e[i] = if v_shift != 0 { scale_coord(v.e[i], v_shift)! } else { v.e[i] }
	}
	exp32_sub(&ua, &va, mut out)!
}

fn exp_compress(e &Exp512, mut h Exp512) {
	if e.len <= 1 {
		h.len = e.len
		if e.len == 1 {
			h.e[0] = e.e[0]
		}
		return
	}
	mut q := e.e[e.len - 1]
	mut bottom := e.len - 1
	for i := e.len - 2; i >= 0; i-- {
		qnew, hh := two_sum(q, e.e[i])
		if hh != 0.0 {
			h.e[bottom] = qnew
			bottom--
			q = hh
		} else {
			q = qnew
		}
	}
	h.e[bottom] = q
	mut top := 0
	for i := bottom + 1; i < e.len; i++ {
		qnew, hh := two_sum(h.e[i], q)
		if hh != 0.0 {
			h.e[top] = hh
			top++
		}
		q = qnew
	}
	if q != 0.0 {
		h.e[top] = q
		top++
	}
	h.len = top
}

fn sexp512_normalize_pos(mut s ScaledExp512) ! {
	mut c := Exp512{}
	exp_compress(&s.e, mut c)
	if c.len == 0 {
		s.e.len = 0
		s.exp = 0
		return
	}
	if exp_sign(&c) < 0 {
		mut neg := Exp512{}
		exp_negate(&c, mut neg)
		c = neg
	}
	_, te := math.frexp(c.e[c.len - 1])
	shift := -te
	s.e.len = c.len
	for i := 0; i < c.len; i++ {
		s.e.e[i] = scale_coord(c.e[i], shift)!
	}
	s.exp += te
}

fn sexp512_pos_diff(u &ScaledExp512, v &ScaledExp512, mut out Exp512) ! {
	out.len = 0
	if u.e.len == 0 && v.e.len == 0 {
		return
	}
	if u.e.len == 0 {
		out.e[0] = -1.0
		out.len = 1
		return
	}
	if v.e.len == 0 {
		out.e[0] = 1.0
		out.len = 1
		return
	}
	if u.exp >= v.exp + 2 {
		out.e[0] = 1.0
		out.len = 1
		return
	}
	if v.exp >= u.exp + 2 {
		out.e[0] = -1.0
		out.len = 1
		return
	}
	mut ua := Exp512{
		len: u.e.len
	}
	mut va := Exp512{
		len: v.e.len
	}
	u_shift := if v.exp == u.exp + 1 { -1 } else { 0 }
	v_shift := if u.exp == v.exp + 1 { -1 } else { 0 }
	for i := 0; i < u.e.len; i++ {
		ua.e[i] = if u_shift != 0 { scale_coord(u.e.e[i], u_shift)! } else { u.e.e[i] }
	}
	for i := 0; i < v.e.len; i++ {
		va.e[i] = if v_shift != 0 { scale_coord(v.e.e[i], v_shift)! } else { v.e.e[i] }
	}
	exp_sub(&ua, &va, mut out)!
}

fn diff_vec_exp16(a Point2, b Point2, mut out VecExp16) ! {
	out.x.len = 0
	out.y.len = 0
	out.exp = 0
	m := math.max(math.max(math.abs(a.xv), math.abs(a.yv)), math.max(math.abs(b.xv), math.abs(b.yv)))
	if m == 0.0 {
		return
	}
	mut ax := a.xv
	mut ay := a.yv
	mut bx := b.xv
	mut by := b.yv
	mut pre_shift := 0
	if m > 1e140 || m < 1e-140 {
		_, exp := math.frexp(m)
		pre_shift = -exp
		ax = scale_coord(a.xv, pre_shift)!
		ay = scale_coord(a.yv, pre_shift)!
		bx = scale_coord(b.xv, pre_shift)!
		by = scale_coord(b.yv, pre_shift)!
	}
	dx_hi, dx_lo := two_diff(bx, ax)
	dy_hi, dy_lo := two_diff(by, ay)
	um := math.max(math.abs(dx_hi), math.abs(dy_hi))
	if um == 0.0 {
		return
	}
	_, eu_local := math.frexp(um)
	su := -eu_local
	exp16_push(mut out.x, scale_coord(dx_lo, su)!)!
	exp16_push(mut out.x, scale_coord(dx_hi, su)!)!
	exp16_push(mut out.y, scale_coord(dy_lo, su)!)!
	exp16_push(mut out.y, scale_coord(dy_hi, su)!)!
	out.exp = eu_local - pre_shift
}

fn normalize_edge_exp16(a Point2, b Point2, mut ux Exp16, mut uy Exp16) ! {
	mut v := VecExp16{}
	diff_vec_exp16(a, b, mut v)!
	ux = v.x
	uy = v.y
}

// exact_cross_sign returns the exact sign (-1, 0, +1) of cross(b - a, d - c).
fn exact_cross_sign(a Point2, b Point2, c Point2, d Point2) !int {
	ux_f := b.xv - a.xv
	uy_f := b.yv - a.yv
	vx_f := d.xv - c.xv
	vy_f := d.yv - c.yv
	if math.is_finite(ux_f) && math.is_finite(uy_f) && math.is_finite(vx_f) && math.is_finite(vy_f) {
		if (ux_f == 0.0 || vy_f == 0.0) && (uy_f == 0.0 || vx_f == 0.0) {
			return 0
		}
		p1 := ux_f * vy_f
		p2 := uy_f * vx_f
		if math.is_finite(p1) && math.is_finite(p2) && (p1 == 0.0 || math.abs(p1) > 1e-290)
			&& (p2 == 0.0 || math.abs(p2) > 1e-290) {
			sum_abs := math.abs(p1) + math.abs(p2)
			if math.is_finite(sum_abs) && sum_abs > 0.0 {
				det := p1 - p2
				errbound := 8.881784197001252e-16 * sum_abs
				if det > errbound {
					return 1
				}
				if det < -errbound {
					return -1
				}
			}
		}
	}
	mut ux := Exp16{}
	mut uy := Exp16{}
	mut vx := Exp16{}
	mut vy := Exp16{}
	normalize_edge_exp16(a, b, mut ux, mut uy)!
	if ux.len == 0 && uy.len == 0 {
		return 0
	}
	normalize_edge_exp16(c, d, mut vx, mut vy)!
	if vx.len == 0 && vy.len == 0 {
		return 0
	}
	mut left := Exp16{}
	mut right := Exp16{}
	mut det := Exp16{}
	exp16_mul(&ux, &vy, mut left)!
	exp16_mul(&uy, &vx, mut right)!
	exp16_sub(&left, &right, mut det)!
	return exp16_sign(&det)
}

// exact_dot_sign returns the exact sign (-1, 0, +1) of dot(b - a, d - c).
fn exact_dot_sign(a Point2, b Point2, c Point2, d Point2) !int {
	ux_f := b.xv - a.xv
	uy_f := b.yv - a.yv
	vx_f := d.xv - c.xv
	vy_f := d.yv - c.yv
	if math.is_finite(ux_f) && math.is_finite(uy_f) && math.is_finite(vx_f) && math.is_finite(vy_f) {
		if (ux_f == 0.0 || vx_f == 0.0) && (uy_f == 0.0 || vy_f == 0.0) {
			return 0
		}
		p1 := ux_f * vx_f
		p2 := uy_f * vy_f
		if math.is_finite(p1) && math.is_finite(p2) && (p1 == 0.0 || math.abs(p1) > 1e-290)
			&& (p2 == 0.0 || math.abs(p2) > 1e-290) {
			sum_abs := math.abs(p1) + math.abs(p2)
			if math.is_finite(sum_abs) && sum_abs > 0.0 {
				dot := p1 + p2
				errbound := 8.881784197001252e-16 * sum_abs
				if dot > errbound {
					return 1
				}
				if dot < -errbound {
					return -1
				}
			}
		}
	}
	mut ux := Exp16{}
	mut uy := Exp16{}
	mut vx := Exp16{}
	mut vy := Exp16{}
	normalize_edge_exp16(a, b, mut ux, mut uy)!
	if ux.len == 0 && uy.len == 0 {
		return 0
	}
	normalize_edge_exp16(c, d, mut vx, mut vy)!
	if vx.len == 0 && vy.len == 0 {
		return 0
	}
	mut p1 := Exp16{}
	mut p2 := Exp16{}
	mut dot := Exp16{}
	exp16_mul(&ux, &vx, mut p1)!
	exp16_mul(&uy, &vy, mut p2)!
	exp16_sum(&p1, &p2, mut dot)!
	return exp16_sign(&dot)
}

// exact_cross_scaled computes |cross(b - a, d - c)| as an exponent-separated ScaledVal,
// falling back to exact Exp16 expansion arithmetic whenever cancellation, subnormals, or overflow occur.
fn exact_cross_scaled(a Point2, b Point2, c Point2, d Point2) !ScaledVal {
	ux_f := b.xv - a.xv
	uy_f := b.yv - a.yv
	vx_f := d.xv - c.xv
	vy_f := d.yv - c.yv
	if math.is_finite(ux_f) && math.is_finite(uy_f) && math.is_finite(vx_f) && math.is_finite(vy_f) {
		p1 := ux_f * vy_f
		p2 := uy_f * vx_f
		if math.is_finite(p1) && math.is_finite(p2) && (p1 == 0.0 || math.abs(p1) > 1e-290)
			&& (p2 == 0.0 || math.abs(p2) > 1e-290) {
			det := p1 - p2
			sum_abs := math.abs(p1) + math.abs(p2)
			if det != 0.0 && math.is_finite(det) && math.abs(det) > 1e-290
				&& math.abs(det) >= 0.5 * sum_abs {
				return scaled_from_pos(math.abs(det))
			}
		}
	}
	mut vu := VecExp16{}
	mut vv := VecExp16{}
	diff_vec_exp16(a, b, mut vu)!
	if vu.x.len == 0 && vu.y.len == 0 {
		return scaled_zero()
	}
	diff_vec_exp16(c, d, mut vv)!
	if vv.x.len == 0 && vv.y.len == 0 {
		return scaled_zero()
	}
	mut left := Exp16{}
	mut right := Exp16{}
	mut det := Exp16{}
	exp16_mul(&vu.x, &vv.y, mut left)!
	exp16_mul(&vu.y, &vv.x, mut right)!
	exp16_sub(&left, &right, mut det)!
	approx := math.abs(exp16_approx(&det))
	if approx == 0.0 {
		return scaled_zero()
	}
	md, ed := math.frexp(approx)
	return ScaledVal{
		m:   md
		exp: vu.exp + vv.exp + ed
	}
}

// exact_dot_scaled computes |dot(b - a, d - c)| as an exponent-separated ScaledVal,
// falling back to exact Exp16 expansion arithmetic whenever cancellation, subnormals, or overflow occur.
fn exact_dot_scaled(a Point2, b Point2, c Point2, d Point2) !ScaledVal {
	ux_f := b.xv - a.xv
	uy_f := b.yv - a.yv
	vx_f := d.xv - c.xv
	vy_f := d.yv - c.yv
	if math.is_finite(ux_f) && math.is_finite(uy_f) && math.is_finite(vx_f) && math.is_finite(vy_f) {
		p1 := ux_f * vx_f
		p2 := uy_f * vy_f
		if math.is_finite(p1) && math.is_finite(p2) && (p1 == 0.0 || math.abs(p1) > 1e-290)
			&& (p2 == 0.0 || math.abs(p2) > 1e-290) {
			dot := p1 + p2
			sum_abs := math.abs(p1) + math.abs(p2)
			if dot != 0.0 && math.is_finite(dot) && math.abs(dot) > 1e-290
				&& math.abs(dot) >= 0.5 * sum_abs {
				return scaled_from_pos(math.abs(dot))
			}
		}
	}
	mut vu := VecExp16{}
	mut vv := VecExp16{}
	diff_vec_exp16(a, b, mut vu)!
	if vu.x.len == 0 && vu.y.len == 0 {
		return scaled_zero()
	}
	diff_vec_exp16(c, d, mut vv)!
	if vv.x.len == 0 && vv.y.len == 0 {
		return scaled_zero()
	}
	mut p1 := Exp16{}
	mut p2 := Exp16{}
	mut dot := Exp16{}
	exp16_mul(&vu.x, &vv.x, mut p1)!
	exp16_mul(&vu.y, &vv.y, mut p2)!
	exp16_sum(&p1, &p2, mut dot)!
	approx := math.abs(exp16_approx(&dot))
	if approx == 0.0 {
		return scaled_zero()
	}
	md, ed := math.frexp(approx)
	return ScaledVal{
		m:   md
		exp: vu.exp + vv.exp + ed
	}
}

// exact_signed_dot_div_len computes signed dot(b - a, d - c) / ||b - a|| accurately without overflow.
fn exact_signed_dot_div_len(a Point2, b Point2, c Point2, d Point2, len_sv ScaledVal) !f64 {
	s := exact_dot_sign(a, b, c, d)!
	if s == 0 {
		return 0.0
	}
	mag_sv := scaled_div(exact_dot_scaled(a, b, c, d)!, len_sv)
	mag := scaled_to_f64(mag_sv)!
	return if s < 0 { -mag } else { mag }
}

// exact_len_scaled computes ||b - a|| as an exponent-separated ScaledVal across all finite f64 scales.
fn exact_len_scaled(a Point2, b Point2) !ScaledVal {
	mut dx := b.xv - a.xv
	mut dy := b.yv - a.yv
	if math.is_finite(dx) && math.is_finite(dy) {
		max_d := math.max(math.abs(dx), math.abs(dy))
		if max_d == 0.0 {
			return scaled_zero()
		}
		if max_d > 1e-140 && max_d < 1e140 {
			return scaled_from_pos(math.sqrt(dx * dx + dy * dy))
		}
		_, e := math.frexp(max_d)
		sdx := math.ldexp(dx, -e)
		sdy := math.ldexp(dy, -e)
		ls := math.sqrt(sdx * sdx + sdy * sdy)
		ml, el := math.frexp(ls)
		return ScaledVal{
			m:   ml
			exp: e + el
		}
	}
	// Coordinate subtraction overflowed (|b - a| > f64_max): scale both endpoints by 0.5.
	dx = 0.5 * b.xv - 0.5 * a.xv
	dy = 0.5 * b.yv - 0.5 * a.yv
	max_d := math.max(math.abs(dx), math.abs(dy))
	if max_d == 0.0 {
		return scaled_zero()
	}
	_, e := math.frexp(max_d)
	sdx := math.ldexp(dx, -e)
	sdy := math.ldexp(dy, -e)
	ls := math.sqrt(sdx * sdx + sdy * sdy)
	ml, el := math.frexp(ls)
	return ScaledVal{
		m:   ml
		exp: e + el + 1
	}
}

// safe_edge_dir returns the unit direction (ux, uy) of (b - a) without overflowing even when ||b - a|| > f64_max.
fn safe_edge_dir(a Point2, b Point2) !(f64, f64) {
	mut dx := b.xv - a.xv
	mut dy := b.yv - a.yv
	if !math.is_finite(dx) || !math.is_finite(dy) {
		dx = 0.5 * b.xv - 0.5 * a.xv
		dy = 0.5 * b.yv - 0.5 * a.yv
	}
	max_d := math.max(math.abs(dx), math.abs(dy))
	if max_d == 0.0 {
		return errors.new_literal(err_degenerate, .invalid_input, 'zero-length polygon edge')
	}
	if max_d > 1e-140 && max_d < 1e140 {
		inv := 1.0 / math.sqrt(dx * dx + dy * dy)
		return clean_caliper_zero(dx * inv), clean_caliper_zero(dy * inv)
	}
	_, e := math.frexp(max_d)
	sdx := math.ldexp(dx, -e)
	sdy := math.ldexp(dy, -e)
	inv := 1.0 / math.sqrt(sdx * sdx + sdy * sdy)
	return clean_caliper_zero(sdx * inv), clean_caliper_zero(sdy * inv)
}

fn diff1d_exp32_abs(a f64, b f64, mut out Exp32) ! {
	out.len = 0
	out.exp = 0
	m := math.max(math.abs(a), math.abs(b))
	if m == 0.0 {
		return
	}
	mut aa := a
	mut bb := b
	mut pre_shift := 0
	if m > 1e140 || m < 1e-140 {
		_, exp := math.frexp(m)
		pre_shift = -exp
		aa = scale_coord(a, pre_shift)!
		bb = scale_coord(b, pre_shift)!
	}
	mut hi, mut lo := two_diff(bb, aa)
	if hi == 0.0 {
		return
	}
	if hi < 0.0 {
		hi = -hi
		lo = -lo
	}
	_, el := math.frexp(hi)
	su := -el
	exp32_push(mut out, scale_coord(lo, su)!)!
	exp32_push(mut out, scale_coord(hi, su)!)!
	out.exp = el - pre_shift
}

// exact_dist_sq_cmp returns the exact sign (-1, 0, +1) of ||b1 - a1||^2 - ||b2 - a2||^2
// using component-sorted Exp32 expansions (stack-only, 0 heap allocations) without mixed-aspect underflow.
fn exact_dist_sq_cmp(a1 Point2, b1 Point2, a2 Point2, b2 Point2) !int {
	mut dx1 := Exp32{}
	mut dy1 := Exp32{}
	mut dx2 := Exp32{}
	mut dy2 := Exp32{}
	diff1d_exp32_abs(a1.xv, b1.xv, mut dx1)!
	diff1d_exp32_abs(a1.yv, b1.yv, mut dy1)!
	diff1d_exp32_abs(a2.xv, b2.xv, mut dx2)!
	diff1d_exp32_abs(a2.yv, b2.yv, mut dy2)!

	mut cmp_buf := Exp32{}

	mut big1 := dx1
	mut small1 := dy1
	exp32_pos_diff(&dy1, &dx1, mut cmp_buf)!
	if exp32_sign(&cmp_buf) > 0 {
		big1 = dy1
		small1 = dx1
	}

	mut big2 := dx2
	mut small2 := dy2
	exp32_pos_diff(&dy2, &dx2, mut cmp_buf)!
	if exp32_sign(&cmp_buf) > 0 {
		big2 = dy2
		small2 = dx2
	}

	exp32_pos_diff(&big1, &big2, mut cmp_buf)!
	c_big := exp32_sign(&cmp_buf)
	exp32_pos_diff(&small1, &small2, mut cmp_buf)!
	c_small := exp32_sign(&cmp_buf)
	if c_big == 0 {
		return c_small
	}
	if c_small == 0 {
		return c_big
	}
	if c_big > 0 && c_small > 0 {
		return 1
	}
	if c_big < 0 && c_small < 0 {
		return -1
	}

	// Opposite signs: normalize so big_hi > big_lo and small_lo < small_hi.
	mut flip := false
	mut big_hi := big1
	mut big_lo := big2
	mut sm_hi := small2
	mut sm_lo := small1
	if c_big < 0 {
		flip = true
		big_hi = big2
		big_lo = big1
		sm_hi = small1
		sm_lo = small2
	}

	// If big_hi.exp >= big_lo.exp + 2 then big_hi^2 - big_lo^2 >= 0.1875 * 2^(2*eb_hi) > sm_hi^2.
	if big_lo.len == 0 || big_hi.exp >= big_lo.exp + 2 {
		return if flip { -1 } else { 1 }
	}
	mut big_lo_s := big_lo
	if big_hi.exp == big_lo.exp + 1 {
		exp32_shift_pow2(&big_lo, -1, mut big_lo_s)!
	}
	mut p_hi := Exp32{}
	mut p_lo := Exp32{}
	mut big_diff := Exp32{}
	exp32_mul(&big_hi, &big_hi, mut p_hi)!
	exp32_mul(&big_lo_s, &big_lo_s, mut p_lo)!
	exp32_sub(&p_hi, &p_lo, mut big_diff)!
	big_diff.exp = 2 * big_hi.exp
	exp32_normalize_pos(mut big_diff)!

	// Compare positive big_diff against sm_hi^2 - sm_lo^2 at independent exponent sm_hi.exp.
	if sm_lo.len == 0 || sm_hi.exp - sm_lo.exp >= 100 {
		mut sm_hi_sq := Exp32{}
		exp32_mul(&sm_hi, &sm_hi, mut sm_hi_sq)!
		sm_hi_sq.exp = 2 * sm_hi.exp
		exp32_normalize_pos(mut sm_hi_sq)!
		exp32_pos_diff(&big_diff, &sm_hi_sq, mut cmp_buf)!
		cmp_sh := exp32_sign(&cmp_buf)
		if cmp_sh > 0 {
			return if flip { -1 } else { 1 }
		}
		if cmp_sh == 0 {
			if sm_lo.len == 0 {
				return 0
			}
			return if flip { -1 } else { 1 }
		}
		if sm_lo.len == 0 {
			return if flip { 1 } else { -1 }
		}
		// big_diff < sm_hi^2: compare rem = sm_hi^2 - big_diff (> 0) against sm_lo^2.
		if sm_hi_sq.exp - big_diff.exp >= 200 {
			return if flip { 1 } else { -1 }
		}
		mut bd_al := big_diff
		if sm_hi_sq.exp > big_diff.exp {
			exp32_shift_pow2(&big_diff, big_diff.exp - sm_hi_sq.exp, mut bd_al)!
		}
		mut rem := Exp32{}
		exp32_sub(&sm_hi_sq, &bd_al, mut rem)!
		rem.exp = sm_hi_sq.exp
		exp32_normalize_pos(mut rem)!
		mut sm_lo_sq := Exp32{}
		exp32_mul(&sm_lo, &sm_lo, mut sm_lo_sq)!
		sm_lo_sq.exp = 2 * sm_lo.exp
		exp32_normalize_pos(mut sm_lo_sq)!
		exp32_pos_diff(&sm_lo_sq, &rem, mut cmp_buf)!
		cmp_rem := exp32_sign(&cmp_buf)
		return if flip { -cmp_rem } else { cmp_rem }
	}

	mut sm_lo_s := sm_lo
	if sm_hi.exp > sm_lo.exp {
		exp32_shift_pow2(&sm_lo, sm_lo.exp - sm_hi.exp, mut sm_lo_s)!
	}
	mut sm_diff := Exp32{}
	exp32_mul(&sm_hi, &sm_hi, mut p_hi)!
	exp32_mul(&sm_lo_s, &sm_lo_s, mut p_lo)!
	exp32_sub(&p_hi, &p_lo, mut sm_diff)!
	sm_diff.exp = 2 * sm_hi.exp
	exp32_normalize_pos(mut sm_diff)!

	exp32_pos_diff(&big_diff, &sm_diff, mut cmp_buf)!
	raw_cmp := exp32_sign(&cmp_buf)
	return if flip { -raw_cmp } else { raw_cmp }
}

fn diff_sexp512_pair(a Point2, b Point2, mut ux ScaledExp512, mut uy ScaledExp512) ! {
	ux.e.len = 0
	uy.e.len = 0
	ux.exp = 0
	uy.exp = 0
	m := math.max(math.max(math.abs(a.xv), math.abs(a.yv)), math.max(math.abs(b.xv), math.abs(b.yv)))
	if m == 0.0 {
		return
	}
	mut ax := a.xv
	mut ay := a.yv
	mut bx := b.xv
	mut by := b.yv
	mut pre_shift := 0
	if m > 1e140 || m < 1e-140 {
		_, exp := math.frexp(m)
		pre_shift = -exp
		ax = scale_coord(a.xv, pre_shift)!
		ay = scale_coord(a.yv, pre_shift)!
		bx = scale_coord(b.xv, pre_shift)!
		by = scale_coord(b.yv, pre_shift)!
	}
	dx_hi, dx_lo := two_diff(bx, ax)
	dy_hi, dy_lo := two_diff(by, ay)
	um := math.max(math.abs(dx_hi), math.abs(dy_hi))
	if um == 0.0 {
		return
	}
	_, eu_local := math.frexp(um)
	su := -eu_local
	exp_push(mut ux.e, scale_coord(dx_lo, su)!)!
	exp_push(mut ux.e, scale_coord(dx_hi, su)!)!
	exp_push(mut uy.e, scale_coord(dy_lo, su)!)!
	exp_push(mut uy.e, scale_coord(dy_hi, su)!)!
	ux.exp = eu_local - pre_shift
	uy.exp = ux.exp
}

fn edge_proj_sexp512(a Point2, b Point2, c Point2, d Point2, cross_mode int, mut out ScaledExp512) ! {
	mut ux := ScaledExp512{}
	mut uy := ScaledExp512{}
	mut vx := ScaledExp512{}
	mut vy := ScaledExp512{}
	diff_sexp512_pair(a, b, mut ux, mut uy)!
	diff_sexp512_pair(c, d, mut vx, mut vy)!
	mut p1 := Exp512{}
	mut p2 := Exp512{}
	if cross_mode != 0 {
		exp_mul(&ux.e, &vy.e, mut p1)!
		exp_mul(&uy.e, &vx.e, mut p2)!
		exp_sub(&p1, &p2, mut out.e)!
	} else {
		exp_mul(&ux.e, &vx.e, mut p1)!
		exp_mul(&uy.e, &vy.e, mut p2)!
		exp_sum(&p1, &p2, mut out.e)!
	}
	out.exp = ux.exp + vx.exp
	sexp512_normalize_pos(mut out)!
}

fn edge_len_sq_sexp512(a Point2, b Point2, mut out ScaledExp512) ! {
	mut ux := ScaledExp512{}
	mut uy := ScaledExp512{}
	diff_sexp512_pair(a, b, mut ux, mut uy)!
	mut p1 := Exp512{}
	mut p2 := Exp512{}
	exp_mul(&ux.e, &ux.e, mut p1)!
	exp_mul(&uy.e, &uy.e, mut p2)!
	exp_sum(&p1, &p2, mut out.e)!
	out.exp = 2 * ux.exp
	sexp512_normalize_pos(mut out)!
}

fn sexp512_mul_norm(a &ScaledExp512, b &ScaledExp512, mut out ScaledExp512) ! {
	exp_mul(&a.e, &b.e, mut out.e)!
	out.exp = a.exp + b.exp
	sexp512_normalize_pos(mut out)!
}

fn sexp512_add_aligned_norm(a &ScaledExp512, b &ScaledExp512, mut out ScaledExp512) ! {
	out.e.len = 0
	out.exp = 0
	if a.e.len == 0 && b.e.len == 0 {
		return
	}
	if a.e.len == 0 {
		out.e.len = b.e.len
		out.exp = b.exp
		for i := 0; i < b.e.len; i++ {
			out.e.e[i] = b.e.e[i]
		}
		return
	}
	if b.e.len == 0 {
		out.e.len = a.e.len
		out.exp = a.exp
		for i := 0; i < a.e.len; i++ {
			out.e.e[i] = a.e.e[i]
		}
		return
	}
	diff := if a.exp >= b.exp { a.exp - b.exp } else { b.exp - a.exp }
	if diff > 450 {
		return errors.new_literal(err_overflow, .invalid_input, 'calipers rational perimeter exponent span overflow')
	}
	mut ua := Exp512{
		len: a.e.len
	}
	mut va := Exp512{
		len: b.e.len
	}
	a_shift := if b.exp > a.exp { -diff } else { 0 }
	b_shift := if a.exp > b.exp { -diff } else { 0 }
	for i := 0; i < a.e.len; i++ {
		ua.e[i] = if a_shift != 0 { scale_coord(a.e.e[i], a_shift)! } else { a.e.e[i] }
	}
	for i := 0; i < b.e.len; i++ {
		va.e[i] = if b_shift != 0 { scale_coord(b.e.e[i], b_shift)! } else { b.e.e[i] }
	}
	exp_sum(&ua, &va, mut out.e)!
	out.exp = if a.exp >= b.exp { a.exp } else { b.exp }
	sexp512_normalize_pos(mut out)!
}

// exact_width_cmp compares H1/L1 vs H2/L2 exactly via H1^2 * L2^2 vs H2^2 * L1^2.
fn exact_width_cmp(es1 Point2, ee1 Point2, ap1 Point2, es2 Point2, ee2 Point2, ap2 Point2) !int {
	mut h1 := ScaledExp512{}
	mut l1 := ScaledExp512{}
	mut h2 := ScaledExp512{}
	mut l2 := ScaledExp512{}
	edge_proj_sexp512(es1, ee1, es1, ap1, 1, mut h1)!
	edge_len_sq_sexp512(es1, ee1, mut l1)!
	edge_proj_sexp512(es2, ee2, es2, ap2, 1, mut h2)!
	edge_len_sq_sexp512(es2, ee2, mut l2)!
	mut h1_sq := ScaledExp512{}
	mut h2_sq := ScaledExp512{}
	mut lhs := ScaledExp512{}
	mut rhs := ScaledExp512{}
	sexp512_mul_norm(&h1, &h1, mut h1_sq)!
	sexp512_mul_norm(&h2, &h2, mut h2_sq)!
	sexp512_mul_norm(&h1_sq, &l2, mut lhs)!
	sexp512_mul_norm(&h2_sq, &l1, mut rhs)!
	mut diff := Exp512{}
	sexp512_pos_diff(&lhs, &rhs, mut diff)!
	return exp_sign(&diff)
}

// exact_box_area_cmp compares (D1*H1)/L1^2 vs (D2*H2)/L2^2 exactly via D1*H1*L2^2 vs D2*H2*L1^2.
fn exact_box_area_cmp(c1 BoxCandidate, c2 BoxCandidate) !int {
	mut d1 := ScaledExp512{}
	mut h1 := ScaledExp512{}
	mut l1 := ScaledExp512{}
	mut d2 := ScaledExp512{}
	mut h2 := ScaledExp512{}
	mut l2 := ScaledExp512{}
	edge_proj_sexp512(c1.es, c1.ee, c1.pt_l, c1.pt_r, 0, mut d1)!
	edge_proj_sexp512(c1.es, c1.ee, c1.es, c1.pt_t, 1, mut h1)!
	edge_len_sq_sexp512(c1.es, c1.ee, mut l1)!
	edge_proj_sexp512(c2.es, c2.ee, c2.pt_l, c2.pt_r, 0, mut d2)!
	edge_proj_sexp512(c2.es, c2.ee, c2.es, c2.pt_t, 1, mut h2)!
	edge_len_sq_sexp512(c2.es, c2.ee, mut l2)!
	mut dh1 := ScaledExp512{}
	mut dh2 := ScaledExp512{}
	mut lhs := ScaledExp512{}
	mut rhs := ScaledExp512{}
	sexp512_mul_norm(&d1, &h1, mut dh1)!
	sexp512_mul_norm(&d2, &h2, mut dh2)!
	sexp512_mul_norm(&dh1, &l2, mut lhs)!
	sexp512_mul_norm(&dh2, &l1, mut rhs)!
	mut diff := Exp512{}
	sexp512_pos_diff(&lhs, &rhs, mut diff)!
	return exp_sign(&diff)
}

// exact_box_perim_cmp compares (D1+H1)/L1 vs (D2+H2)/L2 exactly via (D1+H1)^2*L2^2 vs (D2+H2)^2*L1^2.
fn exact_box_perim_cmp(c1 BoxCandidate, c2 BoxCandidate) !int {
	mut d1 := ScaledExp512{}
	mut h1 := ScaledExp512{}
	mut l1 := ScaledExp512{}
	mut d2 := ScaledExp512{}
	mut h2 := ScaledExp512{}
	mut l2 := ScaledExp512{}
	edge_proj_sexp512(c1.es, c1.ee, c1.pt_l, c1.pt_r, 0, mut d1)!
	edge_proj_sexp512(c1.es, c1.ee, c1.es, c1.pt_t, 1, mut h1)!
	edge_len_sq_sexp512(c1.es, c1.ee, mut l1)!
	edge_proj_sexp512(c2.es, c2.ee, c2.pt_l, c2.pt_r, 0, mut d2)!
	edge_proj_sexp512(c2.es, c2.ee, c2.es, c2.pt_t, 1, mut h2)!
	edge_len_sq_sexp512(c2.es, c2.ee, mut l2)!
	mut s1 := ScaledExp512{}
	mut s2 := ScaledExp512{}
	sexp512_add_aligned_norm(&d1, &h1, mut s1)!
	sexp512_add_aligned_norm(&d2, &h2, mut s2)!
	mut s1_sq := ScaledExp512{}
	mut s2_sq := ScaledExp512{}
	mut lhs := ScaledExp512{}
	mut rhs := ScaledExp512{}
	sexp512_mul_norm(&s1, &s1, mut s1_sq)!
	sexp512_mul_norm(&s2, &s2, mut s2_sq)!
	sexp512_mul_norm(&s1_sq, &l2, mut lhs)!
	sexp512_mul_norm(&s2_sq, &l1, mut rhs)!
	mut diff := Exp512{}
	sexp512_pos_diff(&lhs, &rhs, mut diff)!
	return exp_sign(&diff)
}

@[inline]
fn fast_orient2d_validated(a Point2, b Point2, c Point2) !Orientation {
	acx := a.xv - c.xv
	bcx := b.xv - c.xv
	acy := a.yv - c.yv
	bcy := b.yv - c.yv
	if math.is_finite(acx) && math.is_finite(bcx) && math.is_finite(acy) && math.is_finite(bcy) {
		detleft := acx * bcy
		detright := acy * bcx
		if math.is_finite(detleft) && math.is_finite(detright)
			&& (detleft == 0.0 || math.abs(detleft) > 1e-290)
			&& (detright == 0.0 || math.abs(detright) > 1e-290) {
			detsum := math.abs(detleft) + math.abs(detright)
			if math.is_finite(detsum) && detsum > 0.0 {
				det := detleft - detright
				errbound := 3.3306690738754716e-16 * detsum
				if det > errbound {
					return .counter_clockwise
				}
				if det < -errbound {
					return .clockwise
				}
			}
		}
	}
	return orient2d(a, b, c)
}

fn classify_convex_polygon(p &Polygon2) !ConvexInfo {
	if !p.valid || !p.u.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon')
	}
	validate_length_unit(p.u)!
	n := p.vertices.len
	if n < 3 {
		return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 requires at least 3 vertices')
	}
	for i := 0; i < n; i++ {
		v := p.vertices[i]
		if !v.is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized polygon2 vertex')
		}
		if !math.is_finite(v.xv) || !math.is_finite(v.yv) {
			return errors.new_literal(err_invalid_coords, .invalid_input, 'polygon2 vertex coordinates must be finite')
		}
		validate_same_length_unit(p.u, v.u)!
		nxt := if i + 1 == n { 0 } else { i + 1 }
		vn := p.vertices[nxt]
		if v.xv == vn.xv && v.yv == vn.yv {
			return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has duplicate consecutive vertices')
		}
	}
	mut expected := Orientation.unset
	mut has_collinear := false
	mut first_corner := -1
	mut strict_count := 0
	mut transitions := 0
	mut reflex := false
	for i := 0; i < n; i++ {
		prev := if i == 0 { n - 1 } else { i - 1 }
		nxt := if i + 1 == n { 0 } else { i + 1 }
		vp := p.vertices[prev]
		vc := p.vertices[i]
		vn := p.vertices[nxt]
		o := fast_orient2d_validated(vp, vc, vn)!
		if o == .collinear {
			has_collinear = true
			forward := if vc.xv != vp.xv {
				(vc.xv > vp.xv) == (vn.xv > vc.xv)
			} else {
				(vc.yv > vp.yv) == (vn.yv > vc.yv)
			}
			if !forward {
				return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has backtracking edge')
			}
		} else {
			if expected == .unset {
				expected = o
				first_corner = i
			} else if o != expected {
				reflex = true
			}
			strict_count++
		}
		if point_less(vp, vc) != point_less(vc, vn) {
			transitions++
		}
	}
	if strict_count < 3 || expected == .unset || first_corner < 0 {
		return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 ring is collinear')
	}
	if reflex || transitions != 2 {
		return ConvexInfo{
			status: .not_convex
		}
	}
	return ConvexInfo{
		status:        .valid_convex
		is_cw:         expected == .clockwise
		has_collinear: has_collinear
		first_corner:  first_corner
		strict_count:  strict_count
	}
}

fn validate_convex_polygon(p &Polygon2) !ConvexInfo {
	info := classify_convex_polygon(p)!
	if info.status != .valid_convex {
		return errors.new_literal(err_not_convex, .invalid_input, 'polygon2 is not convex')
	}
	return info
}

fn next_strict_corner(verts []Point2, from int, info ConvexInfo) !int {
	n := verts.len
	if !info.has_collinear {
		return step_ccw(from, n, info.is_cw)
	}
	mut curr := step_ccw(from, n, info.is_cw)
	for steps := 0; steps < n; steps++ {
		prev := step_cw(curr, n, info.is_cw)
		nxt := step_ccw(curr, n, info.is_cw)
		o := orient2d(verts[prev], verts[curr], verts[nxt])!
		if o != .collinear {
			return curr
		}
		curr = nxt
	}
	return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has no strict corners')
}

fn prev_strict_corner(verts []Point2, from int, info ConvexInfo) !int {
	n := verts.len
	if !info.has_collinear {
		return step_cw(from, n, info.is_cw)
	}
	mut curr := step_cw(from, n, info.is_cw)
	for steps := 0; steps < n; steps++ {
		prev := step_cw(curr, n, info.is_cw)
		nxt := step_ccw(curr, n, info.is_cw)
		o := orient2d(verts[prev], verts[curr], verts[nxt])!
		if o != .collinear {
			return curr
		}
		curr = prev
	}
	return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has no strict corners')
}

// is_convex reports whether p is a valid (weakly or strictly) convex Polygon2 in O(H) time and
// strictly 0 heap allocations on both true and false outcomes. Accepts both CCW and CW rings and
// collinear perimeter vertices; fails closed on uninitialized, degenerate, non-finite, or mismatched-unit polygons.
pub fn (p &Polygon2) is_convex() !bool {
	info := classify_convex_polygon(p)!
	return info.status == .valid_convex
}

fn consider_diameter_pair(verts []Point2, idx1 int, idx2 int, mut best DiameterBest) ! {
	if idx1 == idx2 {
		return
	}
	v1 := verts[idx1]
	v2 := verts[idx2]
	pa := if point_less(v1, v2) { v1 } else { v2 }
	pb := if point_less(v1, v2) { v2 } else { v1 }
	ia := if point_less(v1, v2) { idx1 } else { idx2 }
	ib := if point_less(v1, v2) { idx2 } else { idx1 }
	if best.has_best && ia == best.ia && ib == best.ib {
		return
	}
	dx := pb.xv - pa.xv
	dy := pb.yv - pa.yv
	max_d := math.max(math.abs(dx), math.abs(dy))
	use_dsq := math.is_finite(dx) && math.is_finite(dy) && max_d > 1e-140 && max_d < 1e140
	if use_dsq {
		dsq := dx * dx + dy * dy
		if !best.has_best {
			best = DiameterBest{
				pa:       pa
				pb:       pb
				ia:       ia
				ib:       ib
				dsq:      dsq
				has_dsq:  true
				scaled_l: scaled_zero()
				has_best: true
			}
			return
		}
		if best.has_dsq {
			diff := dsq - best.dsq
			tol := 1e-13 * math.max(dsq, best.dsq)
			if diff > tol {
				best = DiameterBest{
					pa:       pa
					pb:       pb
					ia:       ia
					ib:       ib
					dsq:      dsq
					has_dsq:  true
					scaled_l: scaled_zero()
					has_best: true
				}
				return
			}
			if diff < -tol {
				return
			}
			cmp := exact_dist_sq_cmp(pa, pb, best.pa, best.pb)!
			if cmp > 0 || (cmp == 0 && (point_less(pa, best.pa)
				|| (pa.xv == best.pa.xv && pa.yv == best.pa.yv && point_less(pb, best.pb)))) {
				best = DiameterBest{
					pa:       pa
					pb:       pb
					ia:       ia
					ib:       ib
					dsq:      dsq
					has_dsq:  true
					scaled_l: scaled_zero()
					has_best: true
				}
			}
			return
		}
	}
	// Extreme-scale (huge >= 1e140 or tiny/subnormal <= 1e-140): compare exponent-separated ScaledVal
	// with exact Exp32 near-tie resolution so subnormals and near-overflow pairs never misorder.
	sv := exact_len_scaled(pa, pb)!
	if !best.has_best {
		best = DiameterBest{
			pa:       pa
			pb:       pb
			ia:       ia
			ib:       ib
			dsq:      0.0
			has_dsq:  false
			scaled_l: sv
			has_best: true
		}
		return
	}
	if best.has_dsq {
		best.scaled_l = exact_len_scaled(best.pa, best.pb)!
		best.has_dsq = false
	}
	near := scaled_cmp_near(sv, best.scaled_l)
	mut better := false
	if near > 0 {
		better = true
	} else if near == 0 {
		cmp := exact_dist_sq_cmp(pa, pb, best.pa, best.pb)!
		if cmp > 0 {
			better = true
		} else if cmp == 0 {
			if point_less(pa, best.pa)
				|| (pa.xv == best.pa.xv && pa.yv == best.pa.yv && point_less(pb, best.pb)) {
				better = true
			}
		}
	}
	if better {
		best = DiameterBest{
			pa:       pa
			pb:       pb
			ia:       ia
			ib:       ib
			dsq:      0.0
			has_dsq:  false
			scaled_l: sv
			has_best: true
		}
	}
}

// diameter computes the exact maximum Euclidean distance between any pair of vertices of a convex
// Polygon2 via O(H) rotating calipers with 0 heap allocations, preserving p.unit().
// Accepts CCW or CW rings and collinear perimeter vertices; breaks exact distance ties canonically
// by lexicographically smallest (point_a, point_b). Fails closed with err_not_convex on non-convex
// polygons, err_uninitialized on zero/destroyed polygons, and err_degenerate/err_overflow on invalid geometry.
pub fn (p &Polygon2) diameter() !PolygonDiameter {
	info := validate_convex_polygon(p)!
	verts := p.vertices
	m := info.strict_count
	first := info.first_corner
	last := prev_strict_corner(verts, first, info)!

	// Position antipodal pointer j on the last strict edge (last -> first) before sweeping i = 0..m-1
	// so every intermediate antipodal vertex swept during edge transitions (including at i = first) is visited.
	mut j_curr := first
	mut j_next := next_strict_corner(verts, j_curr, info)!
	mut init_steps := 0
	for exact_cross_sign(verts[last], verts[first], verts[j_curr], verts[j_next])! > 0 {
		init_steps++
		if init_steps > m {
			return errors.new_literal(err_invariant_violation, .internal, 'diameter caliper initialization bound exceeded')
		}
		j_curr = j_next
		j_next = next_strict_corner(verts, j_curr, info)!
	}

	mut best := DiameterBest{}
	mut i_curr := first
	mut i_next := next_strict_corner(verts, i_curr, info)!
	mut j_steps := 0
	for _ in 0 .. m {
		consider_diameter_pair(verts, i_curr, j_curr, mut best)!
		mut s := exact_cross_sign(verts[i_curr], verts[i_next], verts[j_curr], verts[j_next])!
		for s > 0 {
			j_steps++
			if j_steps > 2 * m {
				return errors.new_literal(err_invariant_violation, .internal, 'diameter caliper step bound exceeded')
			}
			j_curr = j_next
			j_next = next_strict_corner(verts, j_curr, info)!
			consider_diameter_pair(verts, i_curr, j_curr, mut best)!
			s = exact_cross_sign(verts[i_curr], verts[i_next], verts[j_curr], verts[j_next])!
		}
		consider_diameter_pair(verts, i_next, j_curr, mut best)!
		if s == 0 {
			consider_diameter_pair(verts, i_curr, j_next, mut best)!
			consider_diameter_pair(verts, i_next, j_next, mut best)!
		}
		i_curr = i_next
		i_next = next_strict_corner(verts, i_curr, info)!
	}
	if !best.has_best {
		return errors.new_literal(err_invariant_violation, .internal, 'diameter caliper produced no candidate')
	}
	final_dist := best.pa.distance(best.pb)!.value()
	return PolygonDiameter{
		pa:    best.pa
		pb:    best.pb
		ia:    best.ia
		ib:    best.ib
		dist:  final_dist
		u:     p.u
		valid: true
	}
}

fn canonical_line_angle(ux f64, uy f64) f64 {
	mut cx := clean_caliper_zero(ux)
	mut cy := clean_caliper_zero(uy)
	if cy < 0.0 || (cy == 0.0 && cx < 0.0) {
		cx = clean_caliper_zero(-cx)
		cy = clean_caliper_zero(-cy)
	}
	mut ang := math.atan2(cy, cx)
	if ang < 0.0 {
		ang = 0.0
	} else if ang >= math.pi {
		ang = math.nextafter(math.pi, 0.0)
	}
	return clean_caliper_zero(ang)
}

// width computes the minimum width (minimum distance between parallel supporting lines) of a
// convex Polygon2 via O(H) rotating calipers with 0 heap allocations, preserving p.unit().
// Uses unnormalized exact-determinant scaling and exact Exp512 rational comparison on near-ties,
// breaking exact ties canonically by smallest supporting-line angle in [0, pi), then lexicographically
// smallest (edge_start, edge_end, antipodal_point). Fails closed on non-convex or invalid polygons.
pub fn (p &Polygon2) width() !PolygonWidth {
	info := validate_convex_polygon(p)!
	verts := p.vertices
	m := info.strict_count
	first := info.first_corner

	mut i_curr := first
	mut i_next := next_strict_corner(verts, i_curr, info)!
	mut j_curr := i_next
	mut j_next := next_strict_corner(verts, j_curr, info)!

	mut best_w_sv := scaled_zero()
	mut best_ang := -1.0
	mut best_es := Point2{}
	mut best_ee := Point2{}
	mut best_ap := Point2{}
	mut best_esi := 0
	mut best_eei := 0
	mut best_api := 0
	mut has_best := false
	mut j_steps := 0

	for _ in 0 .. m {
		mut s := exact_cross_sign(verts[i_curr], verts[i_next], verts[j_curr], verts[j_next])!
		for s > 0 {
			j_steps++
			if j_steps > 2 * m {
				return errors.new_literal(err_invariant_violation, .internal, 'width caliper step bound exceeded')
			}
			j_curr = j_next
			j_next = next_strict_corner(verts, j_curr, info)!
			s = exact_cross_sign(verts[i_curr], verts[i_next], verts[j_curr], verts[j_next])!
		}
		es := verts[i_curr]
		ee := verts[i_next]
		mut api := j_curr
		if s == 0 && point_less(verts[j_next], verts[j_curr]) {
			api = j_next
		}
		ap := verts[api]
		h_sv := exact_cross_scaled(es, ee, es, ap)!
		len_sv := exact_len_scaled(es, ee)!
		if h_sv.m <= 0.0 || len_sv.m <= 0.0 {
			return errors.new_literal(err_overflow, .invalid_input, 'calipers width underflow')
		}
		w_sv := scaled_div(h_sv, len_sv)
		if !has_best {
			best_w_sv = w_sv
			best_ang = -1.0
			best_es = es
			best_ee = ee
			best_ap = ap
			best_esi = i_curr
			best_eei = i_next
			best_api = api
			has_best = true
		} else {
			near := scaled_cmp_near(w_sv, best_w_sv)
			if near < 0 {
				best_w_sv = w_sv
				best_ang = -1.0
				best_es = es
				best_ee = ee
				best_ap = ap
				best_esi = i_curr
				best_eei = i_next
				best_api = api
			} else if near == 0 {
				cmp := exact_width_cmp(es, ee, ap, best_es, best_ee, best_ap)!
				if cmp < 0 {
					best_w_sv = w_sv
					best_ang = -1.0
					best_es = es
					best_ee = ee
					best_ap = ap
					best_esi = i_curr
					best_eei = i_next
					best_api = api
				} else if cmp == 0 {
					if best_ang < 0.0 {
						bux, buy := safe_edge_dir(best_es, best_ee)!
						best_ang = canonical_line_angle(bux, buy)
					}
					ux, uy := safe_edge_dir(es, ee)!
					ang := canonical_line_angle(ux, uy)
					mut better := false
					if ang < best_ang {
						better = true
					} else if ang == best_ang {
						if point_less(es, best_es) {
							better = true
						} else if es.xv == best_es.xv && es.yv == best_es.yv {
							if point_less(ee, best_ee) {
								better = true
							} else if ee.xv == best_ee.xv && ee.yv == best_ee.yv
								&& point_less(ap, best_ap) {
								better = true
							}
						}
					}
					if better {
						best_w_sv = w_sv
						best_ang = ang
						best_es = es
						best_ee = ee
						best_ap = ap
						best_esi = i_curr
						best_eei = i_next
						best_api = api
					}
				}
			}
		}
		i_curr = i_next
		i_next = next_strict_corner(verts, i_curr, info)!
	}
	if !has_best {
		return errors.new_literal(err_invariant_violation, .internal, 'width caliper produced no candidate')
	}
	final_w := scaled_to_f64(best_w_sv)!
	ux, uy := safe_edge_dir(best_es, best_ee)!
	nx := clean_caliper_zero(-uy)
	ny := clean_caliper_zero(ux)
	return PolygonWidth{
		es:    best_es
		ee:    best_ee
		ap:    best_ap
		esi:   best_esi
		eei:   best_eei
		api:   best_api
		nx:    nx
		ny:    ny
		dist:  final_w
		u:     p.u
		valid: true
	}
}

fn canonicalize_box_frame(ux f64, uy f64, ext_u f64, ext_v f64) (f64, f64, f64, f64, f64, int) {
	mut cux := clean_caliper_zero(ux)
	mut cuy := clean_caliper_zero(uy)
	mut w := ext_u
	mut h := ext_v
	mut rot := 0
	if w < h {
		old_ux := cux
		cux = clean_caliper_zero(-cuy)
		cuy = clean_caliper_zero(old_ux)
		w = ext_v
		h = ext_u
		rot = (rot + 1) & 3
	}
	if cuy < 0.0 || (cuy == 0.0 && cux < 0.0) {
		cux = clean_caliper_zero(-cux)
		cuy = clean_caliper_zero(-cuy)
		rot = (rot + 2) & 3
	}
	if w == h && (cux < 0.0 || (cux == 0.0 && cuy > 0.0)) {
		old_ux := cux
		cux = clean_caliper_zero(cuy)
		cuy = clean_caliper_zero(-old_ux)
		rot = (rot + 3) & 3
	}
	mut ang := math.atan2(cuy, cux)
	if ang < 0.0 {
		ang = 0.0
	} else if ang >= math.pi {
		ang = math.nextafter(math.pi, 0.0)
	}
	if w == h && ang >= math.pi * 0.5 {
		ang = math.nextafter(math.pi * 0.5, 0.0)
	}
	return cux, cuy, w, h, clean_caliper_zero(ang), rot
}

fn materialize_oriented_box(cand BoxCandidate, u units.Unit) !OrientedBox2 {
	ext_u := scaled_to_f64(cand.ext_u_sv)!
	ext_v := scaled_to_f64(cand.ext_v_sv)!
	ux, uy := safe_edge_dir(cand.es, cand.ee)!
	cux, cuy, w, h, ang, rot := canonicalize_box_frame(ux, uy, ext_u, ext_v)

	mut min_u := exact_signed_dot_div_len(cand.es, cand.ee, cand.es, cand.pt_l, cand.len_sv)!
	if min_u > 0.0 {
		min_u = 0.0
	}
	mut max_u := min_u + ext_u
	if !math.is_finite(max_u) {
		max_u = exact_signed_dot_div_len(cand.es, cand.ee, cand.es, cand.pt_r, cand.len_sv)!
	}

	ox := cand.es.xv
	oy := cand.es.yv
	vx := clean_caliper_zero(-uy)
	vy := clean_caliper_zero(ux)

	mid_u := 0.5 * min_u + 0.5 * max_u
	mid_v := 0.5 * ext_v
	cx := ox + mid_u * ux + mid_v * vx
	cy := oy + mid_u * uy + mid_v * vy
	if !math.is_finite(cx) || !math.is_finite(cy) {
		return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 center coordinate overflow')
	}
	ctr := new_point2(clean_caliper_zero(cx), clean_caliper_zero(cy), u)!

	p0x := ox + min_u * ux
	p0y := oy + min_u * uy
	p1x := ox + max_u * ux
	p1y := oy + max_u * uy
	p2x := p1x + ext_v * vx
	p2y := p1y + ext_v * vy
	p3x := p0x + ext_v * vx
	p3y := p0y + ext_v * vy

	mut c0 := Point2{}
	mut c1 := Point2{}
	mut c2 := Point2{}
	mut c3 := Point2{}
	mut corners_ok := false
	if math.is_finite(p0x) && math.is_finite(p0y) && math.is_finite(p1x) && math.is_finite(p1y)
		&& math.is_finite(p2x) && math.is_finite(p2y) && math.is_finite(p3x) && math.is_finite(p3y) {
		p0 := new_point2(clean_caliper_zero(p0x), clean_caliper_zero(p0y), u)!
		p1 := new_point2(clean_caliper_zero(p1x), clean_caliper_zero(p1y), u)!
		p2 := new_point2(clean_caliper_zero(p2x), clean_caliper_zero(p2y), u)!
		p3 := new_point2(clean_caliper_zero(p3x), clean_caliper_zero(p3y), u)!
		c0 = p0
		c1 = p1
		c2 = p2
		c3 = p3
		match rot {
			1 {
				c0 = p1
				c1 = p2
				c2 = p3
				c3 = p0
			}
			2 {
				c0 = p2
				c1 = p3
				c2 = p0
				c3 = p1
			}
			3 {
				c0 = p3
				c1 = p0
				c2 = p1
				c3 = p2
			}
			else {}
		}
		if !(c0.xv == c1.xv && c0.yv == c1.yv) && !(c1.xv == c2.xv && c1.yv == c2.yv)
			&& !(c2.xv == c3.xv && c2.yv == c3.yv) && !(c3.xv == c0.xv && c3.yv == c0.yv) {
			o0 := orient2d(c0, c1, c2) or {
				errors.destroy_error(err)
				Orientation.unset
			}
			o1 := orient2d(c1, c2, c3) or {
				errors.destroy_error(err)
				Orientation.unset
			}
			o2 := orient2d(c2, c3, c0) or {
				errors.destroy_error(err)
				Orientation.unset
			}
			o3 := orient2d(c3, c0, c1) or {
				errors.destroy_error(err)
				Orientation.unset
			}
			if o0 == .counter_clockwise && o1 == .counter_clockwise && o2 == .counter_clockwise
				&& o3 == .counter_clockwise {
				corners_ok = true
			}
		}
	}

	return OrientedBox2{
		ctr:        ctr
		c0:         c0
		c1:         c1
		c2:         c2
		c3:         c3
		ux:         cux
		uy:         cuy
		ang:        ang
		wv:         w
		hv:         h
		u:          u
		corners_ok: corners_ok
		valid:      true
	}
}

fn box_area_cmp_exact(cand BoxCandidate, best BoxCandidate) !int {
	near := scaled_cmp_near(cand.area_sv, best.area_sv)
	if near != 0 {
		return if near < 0 { -1 } else { 1 }
	}
	return exact_box_area_cmp(cand, best)
}

fn box_perim_cmp_exact(cand BoxCandidate, best BoxCandidate) !int {
	near := scaled_cmp_near(cand.half_perim_sv, best.half_perim_sv)
	if near != 0 {
		return if near < 0 { -1 } else { 1 }
	}
	return exact_box_perim_cmp(cand, best)
}

fn box_candidate_better(cand BoxCandidate, best BoxCandidate, obj BoxObjective) !bool {
	if !best.has_best {
		return true
	}
	primary := if obj == .min_area {
		box_area_cmp_exact(cand, best)!
	} else {
		box_perim_cmp_exact(cand, best)!
	}
	if primary != 0 {
		return primary < 0
	}
	secondary := if obj == .min_area {
		box_perim_cmp_exact(cand, best)!
	} else {
		box_area_cmp_exact(cand, best)!
	}
	if secondary != 0 {
		return secondary < 0
	}
	ux_c, uy_c := safe_edge_dir(cand.es, cand.ee)!
	ux_b, uy_b := safe_edge_dir(best.es, best.ee)!
	// Compare canonical angles using scaled extents (never fails even if winning extents overflow).
	c_ext_u := cand.ext_u_sv.m
	c_ext_v := math.ldexp(cand.ext_v_sv.m, cand.ext_v_sv.exp - cand.ext_u_sv.exp)
	b_ext_u := best.ext_u_sv.m
	b_ext_v := math.ldexp(best.ext_v_sv.m, best.ext_v_sv.exp - best.ext_u_sv.exp)
	_, _, _, _, ang_c, _ := canonicalize_box_frame(ux_c, uy_c, c_ext_u, c_ext_v)
	_, _, _, _, ang_b, _ := canonicalize_box_frame(ux_b, uy_b, b_ext_u, b_ext_v)
	if ang_c != ang_b {
		return ang_c < ang_b
	}
	if point_less(cand.es, best.es) {
		return true
	}
	if cand.es.xv == best.es.xv && cand.es.yv == best.es.yv {
		return point_less(cand.ee, best.ee)
	}
	return false
}

fn (p &Polygon2) compute_min_bounding_box(obj BoxObjective) !OrientedBox2 {
	info := validate_convex_polygon(p)!
	verts := p.vertices
	m := info.strict_count
	first := info.first_corner

	mut i_curr := first
	mut i_next := next_strict_corner(verts, i_curr, info)!
	mut r_curr := i_next
	mut r_next := next_strict_corner(verts, r_curr, info)!
	mut t_curr := r_curr
	mut t_next := r_next
	mut l_curr := t_curr
	mut l_next := t_next

	mut r_steps := 0
	mut t_steps := 0
	mut l_steps := 0
	mut best := BoxCandidate{}

	for step := 0; step < m; step++ {
		for exact_dot_sign(verts[i_curr], verts[i_next], verts[r_curr], verts[r_next])! > 0 {
			r_steps++
			if r_steps > 2 * m {
				return errors.new_literal(err_invariant_violation, .internal, 'obb right caliper step bound exceeded')
			}
			r_curr = r_next
			r_next = next_strict_corner(verts, r_curr, info)!
		}
		if step == 0 {
			t_curr = r_curr
			t_next = r_next
		}
		for exact_cross_sign(verts[i_curr], verts[i_next], verts[t_curr], verts[t_next])! > 0 {
			t_steps++
			if t_steps > 2 * m {
				return errors.new_literal(err_invariant_violation, .internal, 'obb top caliper step bound exceeded')
			}
			t_curr = t_next
			t_next = next_strict_corner(verts, t_curr, info)!
		}
		if step == 0 {
			l_curr = t_curr
			l_next = t_next
		}
		for exact_dot_sign(verts[i_curr], verts[i_next], verts[l_curr], verts[l_next])! < 0 {
			l_steps++
			if l_steps > 2 * m {
				return errors.new_literal(err_invariant_violation, .internal, 'obb left caliper step bound exceeded')
			}
			l_curr = l_next
			l_next = next_strict_corner(verts, l_curr, info)!
		}

		es := verts[i_curr]
		ee := verts[i_next]
		pt_l := verts[l_curr]
		pt_r := verts[r_curr]
		pt_t := verts[t_curr]

		len_sv := exact_len_scaled(es, ee)!
		d_sv := exact_dot_scaled(es, ee, pt_l, pt_r)!
		h_sv := exact_cross_scaled(es, ee, es, pt_t)!
		if len_sv.m <= 0.0 || d_sv.m <= 0.0 || h_sv.m <= 0.0 {
			return errors.new_literal(err_overflow, .invalid_input, 'oriented_box2 extent underflow')
		}
		ext_u_sv := scaled_div(d_sv, len_sv)
		ext_v_sv := scaled_div(h_sv, len_sv)
		area_sv := scaled_mul(ext_u_sv, ext_v_sv)
		half_perim_sv := scaled_add(ext_u_sv, ext_v_sv)
		cand := BoxCandidate{
			es:            es
			ee:            ee
			pt_l:          pt_l
			pt_r:          pt_r
			pt_t:          pt_t
			len_sv:        len_sv
			ext_u_sv:      ext_u_sv
			ext_v_sv:      ext_v_sv
			area_sv:       area_sv
			half_perim_sv: half_perim_sv
			has_best:      true
		}
		if box_candidate_better(cand, best, obj)! {
			best = cand
		}

		i_curr = i_next
		i_next = next_strict_corner(verts, i_curr, info)!
	}
	if !best.has_best {
		return errors.new_literal(err_invariant_violation, .internal, 'obb caliper produced no candidate')
	}
	return materialize_oriented_box(best, p.u)
}

// min_area_bounding_box computes the minimum-area oriented bounding box enclosing a convex Polygon2
// via O(H) 4-caliper sweep with 0 heap allocations, preserving p.unit().
// Uses unnormalized exact-determinant scaling and exact Exp512 rational comparison on near-ties,
// breaking ties canonically by smaller perimeter, then smaller canonical angle in [0, pi), then edge.
// Fails closed with err_not_convex on non-convex polygons and err_uninitialized/err_degenerate/err_overflow
// on invalid geometry.
pub fn (p &Polygon2) min_area_bounding_box() !OrientedBox2 {
	return p.compute_min_bounding_box(.min_area)
}

// min_perimeter_bounding_box computes the minimum-perimeter oriented bounding box enclosing a convex
// Polygon2 via O(H) 4-caliper sweep with 0 heap allocations, preserving p.unit().
// Uses unnormalized exact-determinant scaling and exact Exp512 rational comparison on near-ties,
// breaking ties canonically by smaller area, then smaller canonical angle in [0, pi), then edge.
// Fails closed with err_not_convex on non-convex polygons and err_uninitialized/err_degenerate/err_overflow
// on invalid geometry.
pub fn (p &Polygon2) min_perimeter_bounding_box() !OrientedBox2 {
	return p.compute_min_bounding_box(.min_perimeter)
}
