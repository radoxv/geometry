module geometry

import base.errors
import math

// Orientation classifies the exact 2D turn direction of ordered triplet (a, b, c).
// Zero value .unset is invalid and never returned by orient2d.
pub enum Orientation {
	unset
	clockwise
	collinear
	counter_clockwise
}

// CircleRelation classifies the exact position of point d relative to circumcircle(a, b, c).
// Zero value .unset is invalid and never returned by incircle.
pub enum CircleRelation {
	unset
	inside
	on_boundary
	outside
}

// SegmentIntersectionKind classifies the exact intersection relationship between two 2D segments.
// Zero value .unset is invalid and never returned by segment_intersection.
pub enum SegmentIntersectionKind {
	unset
	disjoint
	proper
	touching
	collinear_overlap
}

// SegmentIntersection is the 0-heap result of segment_intersection(s1, s2).
// For .proper, point() holds the approximate floating-point crossing coordinates;
// for .touching, point() holds the exact shared endpoint.
pub struct SegmentIntersection {
	k      SegmentIntersectionKind
	pt     Point2
	has_pt bool
	valid  bool
}

// is_valid reports whether r was produced by segment_intersection.
pub fn (r SegmentIntersection) is_valid() bool {
	return r.valid && r.k != .unset
}

// kind returns the exact SegmentIntersectionKind of r.
pub fn (r SegmentIntersection) kind() SegmentIntersectionKind {
	return r.k
}

// has_point reports whether r carries a concrete intersection Point2 (.proper or .touching).
pub fn (r SegmentIntersection) has_point() bool {
	return r.valid && r.has_pt
}

// point returns the intersection Point2 when has_point() is true, or none otherwise.
pub fn (r SegmentIntersection) point() ?Point2 {
	if !r.valid || !r.has_pt {
		return none
	}
	return r.pt
}

const exp_cap = 512
const exp16_cap = 16
const min_normal_prod = 1e-291

struct Exp16 {
mut:
	e   [16]f64
	len int
}

struct Exp512 {
mut:
	e   [512]f64
	len int
}

@[inline]
fn two_sum(a f64, b f64) (f64, f64) {
	x := a + b
	bvirt := x - a
	avirt := x - bvirt
	bround := b - bvirt
	around := a - avirt
	return x, around + bround
}

@[inline]
fn two_diff(a f64, b f64) (f64, f64) {
	x := a - b
	bvirt := a - x
	avirt := x + bvirt
	bround := bvirt - b
	around := a - avirt
	return x, around + bround
}

@[inline]
fn two_product(a f64, b f64) !(f64, f64) {
	if a == 0.0 || b == 0.0 {
		return 0.0, 0.0
	}
	x := a * b
	y := math.fma(a, b, -x)
	if !math.is_finite(x) || !math.is_finite(y) {
		return errors.new_literal(err_overflow, .invalid_input, 'predicate product overflow')
	}
	if x == 0.0 || math.abs(x) < min_normal_prod {
		return errors.new_literal(err_overflow, .invalid_input, 'predicate product subnormal underflow')
	}
	return x, y
}

fn exp16_push(mut h Exp16, val f64) ! {
	if val != 0.0 {
		if h.len >= exp16_cap {
			return errors.new_literal(err_overflow, .invalid_input, 'predicate exp16 capacity overflow')
		}
		h.e[h.len] = val
		h.len++
	}
}

fn exp16_from_diff(a f64, b f64, mut h Exp16) ! {
	h.len = 0
	hi, lo := two_diff(a, b)
	exp16_push(mut h, lo)!
	exp16_push(mut h, hi)!
}

fn exp16_negate(a &Exp16, mut h Exp16) {
	h.len = a.len
	for i := 0; i < a.len; i++ {
		h.e[i] = -a.e[i]
	}
}

fn exp16_sum(a &Exp16, b &Exp16, mut h Exp16) ! {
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
		exp16_push(mut h, hh)!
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
			exp16_push(mut h, hh)!
		}
	}
	for ai < a.len {
		qnew, hh = two_sum(q, enow)
		ai++
		if ai < a.len {
			enow = a.e[ai]
		}
		q = qnew
		exp16_push(mut h, hh)!
	}
	for bi < b.len {
		qnew, hh = two_sum(q, fnow)
		bi++
		if bi < b.len {
			fnow = b.e[bi]
		}
		q = qnew
		exp16_push(mut h, hh)!
	}
	exp16_push(mut h, q)!
}

fn exp16_sub(a &Exp16, b &Exp16, mut h Exp16) ! {
	mut nb := Exp16{}
	exp16_negate(b, mut nb)
	exp16_sum(a, &nb, mut h)!
}

fn exp16_scale(e &Exp16, b f64, mut h Exp16) ! {
	h.len = 0
	if e.len == 0 || b == 0.0 {
		return
	}
	mut q, hh0 := two_product(e.e[0], b)!
	exp16_push(mut h, hh0)!
	for i := 1; i < e.len; i++ {
		p1, p0 := two_product(e.e[i], b)!
		s1, hh1 := two_sum(q, p0)
		exp16_push(mut h, hh1)!
		s2, hh2 := two_sum(p1, s1)
		q = s2
		exp16_push(mut h, hh2)!
	}
	exp16_push(mut h, q)!
}

fn exp16_mul(a &Exp16, b &Exp16, mut h Exp16) ! {
	h.len = 0
	if a.len == 0 || b.len == 0 {
		return
	}
	mut acc := Exp16{}
	mut term := Exp16{}
	mut tmp := Exp16{}
	for i := 0; i < b.len; i++ {
		exp16_scale(a, b.e[i], mut term)!
		exp16_sum(&acc, &term, mut tmp)!
		acc = tmp
	}
	h = acc
}

fn exp16_sign(e &Exp16) int {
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

fn exp16_approx(e &Exp16) f64 {
	mut s := 0.0
	for i := 0; i < e.len; i++ {
		s += e.e[i]
	}
	return s
}

fn exp_push(mut h Exp512, val f64) ! {
	if val != 0.0 {
		if h.len >= exp_cap {
			return errors.new_literal(err_overflow, .invalid_input, 'predicate expansion capacity overflow')
		}
		h.e[h.len] = val
		h.len++
	}
}

fn exp_from_diff(a f64, b f64, mut h Exp512) ! {
	h.len = 0
	hi, lo := two_diff(a, b)
	exp_push(mut h, lo)!
	exp_push(mut h, hi)!
}

fn exp_negate(a &Exp512, mut h Exp512) {
	h.len = a.len
	for i := 0; i < a.len; i++ {
		h.e[i] = -a.e[i]
	}
}

fn exp_sum(a &Exp512, b &Exp512, mut h Exp512) ! {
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
		exp_push(mut h, hh)!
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
			exp_push(mut h, hh)!
		}
	}
	for ai < a.len {
		qnew, hh = two_sum(q, enow)
		ai++
		if ai < a.len {
			enow = a.e[ai]
		}
		q = qnew
		exp_push(mut h, hh)!
	}
	for bi < b.len {
		qnew, hh = two_sum(q, fnow)
		bi++
		if bi < b.len {
			fnow = b.e[bi]
		}
		q = qnew
		exp_push(mut h, hh)!
	}
	exp_push(mut h, q)!
}

fn exp_sub(a &Exp512, b &Exp512, mut h Exp512) ! {
	mut nb := Exp512{}
	exp_negate(b, mut nb)
	exp_sum(a, &nb, mut h)!
}

fn exp_scale(e &Exp512, b f64, mut h Exp512) ! {
	h.len = 0
	if e.len == 0 || b == 0.0 {
		return
	}
	mut q, hh0 := two_product(e.e[0], b)!
	exp_push(mut h, hh0)!
	for i := 1; i < e.len; i++ {
		p1, p0 := two_product(e.e[i], b)!
		s1, hh1 := two_sum(q, p0)
		exp_push(mut h, hh1)!
		s2, hh2 := two_sum(p1, s1)
		q = s2
		exp_push(mut h, hh2)!
	}
	exp_push(mut h, q)!
}

fn exp_mul(a &Exp512, b &Exp512, mut h Exp512) ! {
	h.len = 0
	if a.len == 0 || b.len == 0 {
		return
	}
	mut acc := Exp512{}
	mut term := Exp512{}
	mut tmp := Exp512{}
	for i := 0; i < b.len; i++ {
		exp_scale(a, b.e[i], mut term)!
		exp_sum(&acc, &term, mut tmp)!
		acc = tmp
	}
	h = acc
}

fn exp_sign(e &Exp512) int {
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

fn scale_coord(v f64, shift int) !f64 {
	if v == 0.0 {
		return 0.0
	}
	s := math.ldexp(v, shift)
	if !math.is_finite(s) {
		return errors.new_literal(err_overflow, .invalid_input, 'predicate coordinate scaling overflow')
	}
	if s == 0.0 || math.abs(s) < min_normal_prod {
		return errors.new_literal(err_overflow, .invalid_input, 'predicate coordinate scaling underflow')
	}
	return s
}

// orient2d computes the exact Shewchuk adaptive orientation of (a, b, c) with 0 heap allocations.
// Uses a fast Stage-A floating-point filter before falling back to exact Exp16 expansion arithmetic
// with independent power-of-2 edge vector normalization. Fails with err_uninitialized,
// err_unit_mismatch, or err_overflow when exact expansion arithmetic cannot represent the exponent span
// without overflow or subnormal underflow.
pub fn orient2d(a Point2, b Point2, c Point2) !Orientation {
	if !a.is_valid() || !b.is_valid() || !c.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	validate_same_length_unit(a.u, b.u)!
	validate_same_length_unit(a.u, c.u)!

	// Stage-A adaptive floating-point filter
	acx_f := a.xv - c.xv
	bcx_f := b.xv - c.xv
	acy_f := a.yv - c.yv
	bcy_f := b.yv - c.yv
	if math.is_finite(acx_f) && math.is_finite(bcx_f) && math.is_finite(acy_f)
		&& math.is_finite(bcy_f) {
		detleft := acx_f * bcy_f
		detright := acy_f * bcx_f
		if math.is_finite(detleft) && math.is_finite(detright)
			&& (detleft == 0.0 || math.abs(detleft) > 1e-290)
			&& (detright == 0.0 || math.abs(detright) > 1e-290) {
			detsum := math.abs(detleft) + math.abs(detright)
			if math.is_finite(detsum) && detsum > 0.0 {
				det_f := detleft - detright
				// Shewchuk ccwerrboundA = (3 + 16*eps)*eps where eps = 2^-53
				errbound := 3.3306690738754716e-16 * detsum
				if det_f > errbound {
					return .counter_clockwise
				}
				if det_f < -errbound {
					return .clockwise
				}
			}
		}
	}

	m := math.max(math.max(math.abs(a.xv), math.abs(a.yv)), math.max(math.max(math.abs(b.xv),
		math.abs(b.yv)), math.max(math.abs(c.xv), math.abs(c.yv))))
	if m == 0.0 {
		return .collinear
	}
	mut ax := a.xv
	mut ay := a.yv
	mut bx := b.xv
	mut by := b.yv
	mut cx := c.xv
	mut cy := c.yv
	if m > 1e140 || m < 1e-140 {
		_, exp := math.frexp(m)
		shift := -exp
		ax = scale_coord(a.xv, shift)!
		ay = scale_coord(a.yv, shift)!
		bx = scale_coord(b.xv, shift)!
		by = scale_coord(b.yv, shift)!
		cx = scale_coord(c.xv, shift)!
		cy = scale_coord(c.yv, shift)!
	}

	ux_hi, ux_lo := two_diff(ax, cx)
	uy_hi, uy_lo := two_diff(ay, cy)
	vx_hi, vx_lo := two_diff(bx, cx)
	vy_hi, vy_lo := two_diff(by, cy)
	um := math.max(math.abs(ux_hi), math.abs(uy_hi))
	vm := math.max(math.abs(vx_hi), math.abs(vy_hi))
	if um == 0.0 || vm == 0.0 {
		return .collinear
	}
	_, eu := math.frexp(um)
	_, ev := math.frexp(vm)
	su := -eu
	sv := -ev

	mut acx := Exp16{}
	mut acy := Exp16{}
	mut bcx := Exp16{}
	mut bcy := Exp16{}
	exp16_push(mut acx, scale_coord(ux_lo, su)!)!
	exp16_push(mut acx, scale_coord(ux_hi, su)!)!
	exp16_push(mut acy, scale_coord(uy_lo, su)!)!
	exp16_push(mut acy, scale_coord(uy_hi, su)!)!
	exp16_push(mut bcx, scale_coord(vx_lo, sv)!)!
	exp16_push(mut bcx, scale_coord(vx_hi, sv)!)!
	exp16_push(mut bcy, scale_coord(vy_lo, sv)!)!
	exp16_push(mut bcy, scale_coord(vy_hi, sv)!)!

	mut left := Exp16{}
	mut right := Exp16{}
	mut det := Exp16{}
	exp16_mul(&acx, &bcy, mut left)!
	exp16_mul(&acy, &bcx, mut right)!
	exp16_sub(&left, &right, mut det)!
	s := exp16_sign(&det)
	if s > 0 {
		return .counter_clockwise
	}
	if s < 0 {
		return .clockwise
	}
	return .collinear
}

fn incircle_stage_a(ax f64, ay f64, bx f64, by f64, cx f64, cy f64, dx f64, dy f64, tri Orientation) CircleRelation {
	adx_f := ax - dx
	ady_f := ay - dy
	bdx_f := bx - dx
	bdy_f := by - dy
	cdx_f := cx - dx
	cdy_f := cy - dy
	if math.is_finite(adx_f) && math.is_finite(ady_f) && math.is_finite(bdx_f)
		&& math.is_finite(bdy_f) && math.is_finite(cdx_f) && math.is_finite(cdy_f) {
		bdxcdy := bdx_f * cdy_f
		cdxbdy := cdx_f * bdy_f
		cdxady := cdx_f * ady_f
		adxcdy := adx_f * cdy_f
		adxbdy := adx_f * bdy_f
		bdxady := bdx_f * ady_f
		alift_f := adx_f * adx_f + ady_f * ady_f
		blift_f := bdx_f * bdx_f + bdy_f * bdy_f
		cdlift_f := cdx_f * cdx_f + cdy_f * cdy_f
		t1_f := alift_f * (bdxcdy - cdxbdy)
		t2_f := blift_f * (cdxady - adxcdy)
		t3_f := cdlift_f * (adxbdy - bdxady)
		det_f := t1_f + t2_f + t3_f
		permanent := (math.abs(bdxcdy) + math.abs(cdxbdy)) * alift_f +
			(math.abs(cdxady) + math.abs(adxcdy)) * blift_f +
			(math.abs(adxbdy) + math.abs(bdxady)) * cdlift_f
		min_p := 1e-290
		if math.is_finite(det_f) && math.is_finite(permanent) && permanent > 0.0 {
			if (bdxcdy == 0.0 || math.abs(bdxcdy) > min_p)
				&& (cdxbdy == 0.0 || math.abs(cdxbdy) > min_p)
				&& (cdxady == 0.0 || math.abs(cdxady) > min_p)
				&& (adxcdy == 0.0 || math.abs(adxcdy) > min_p)
				&& (adxbdy == 0.0 || math.abs(adxbdy) > min_p)
				&& (bdxady == 0.0 || math.abs(bdxady) > min_p)
				&& (alift_f == 0.0 || alift_f > min_p)
				&& (blift_f == 0.0 || blift_f > min_p)
				&& (cdlift_f == 0.0 || cdlift_f > min_p) {
				// Shewchuk iccerrboundA widened to (10 + 128*eps)*eps plus:
				// - exact per-term allowances ONLY for nonzero operands whose product/lift underflowed to 0,
				// - constant subnormal floor 2^-1068 (>= 32 * 3 * 2^-1075) bounding final t1_f..t3_f subnormal rounding.
				mut uf_bound := math.ldexp(1.0, -1068)
				if (bdxcdy == 0.0 && bdx_f != 0.0 && cdy_f != 0.0)
					|| (cdxbdy == 0.0 && cdx_f != 0.0 && bdy_f != 0.0) {
					uf_bound += math.ldexp(alift_f, -1072)
				}
				if (cdxady == 0.0 && cdx_f != 0.0 && ady_f != 0.0)
					|| (adxcdy == 0.0 && adx_f != 0.0 && cdy_f != 0.0) {
					uf_bound += math.ldexp(blift_f, -1072)
				}
				if (adxbdy == 0.0 && adx_f != 0.0 && bdy_f != 0.0)
					|| (bdxady == 0.0 && bdx_f != 0.0 && ady_f != 0.0) {
					uf_bound += math.ldexp(cdlift_f, -1072)
				}
				if alift_f == 0.0 && (adx_f != 0.0 || ady_f != 0.0) {
					uf_bound += math.ldexp(math.abs(bdxcdy), -1072) +
						math.ldexp(math.abs(cdxbdy), -1072)
				}
				if blift_f == 0.0 && (bdx_f != 0.0 || bdy_f != 0.0) {
					uf_bound += math.ldexp(math.abs(cdxady), -1072) +
						math.ldexp(math.abs(adxcdy), -1072)
				}
				if cdlift_f == 0.0 && (cdx_f != 0.0 || cdy_f != 0.0) {
					uf_bound += math.ldexp(math.abs(adxbdy), -1072) +
						math.ldexp(math.abs(bdxady), -1072)
				}
				errbound := 1.1102230246251581e-15 * permanent + uf_bound
				if math.is_finite(errbound) && (det_f > errbound || det_f < -errbound) {
					mut s_f := if det_f > 0.0 { 1 } else { -1 }
					if tri == .clockwise {
						s_f = -s_f
					}
					return if s_f > 0 { CircleRelation.inside } else { CircleRelation.outside }
				}
			}
		}
	}
	return .unset
}

// incircle computes the exact Shewchuk adaptive position of d relative to circumcircle(a, b, c)
// with 0 heap allocations. Permutation-invariant in (a, b, c); rejects collinear (a, b, c) with
// err_degenerate and unrepresentable exponent spans with err_overflow.
pub fn incircle(a Point2, b Point2, c Point2, d Point2) !CircleRelation {
	if !a.is_valid() || !b.is_valid() || !c.is_valid() || !d.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	validate_same_length_unit(a.u, b.u)!
	validate_same_length_unit(a.u, c.u)!
	validate_same_length_unit(a.u, d.u)!
	tri := orient2d(a, b, c)!
	if tri == .collinear {
		return errors.new_literal(err_degenerate, .invalid_input, 'incircle reference triangle is collinear')
	}

	// Stage-A adaptive floating-point filter
	r0 := incircle_stage_a(a.xv, a.yv, b.xv, b.yv, c.xv, c.yv, d.xv, d.yv, tri)
	if r0 != .unset {
		return r0
	}

	m1 := math.max(math.max(math.abs(a.xv), math.abs(a.yv)), math.max(math.abs(b.xv), math.abs(b.yv)))
	m2 := math.max(math.max(math.abs(c.xv), math.abs(c.yv)), math.max(math.abs(d.xv), math.abs(d.yv)))
	m := math.max(m1, m2)
	_, exp := math.frexp(m)
	// Safe bit-exact upward power-of-2 Stage-A retry bounded by lift-exponent headroom (exp + up_sh <= 510),
	// with a smaller fallback shift if degree-4 products overflow, before falling back to normalized Exp512.
	if exp < 510 {
		headroom := 510 - exp
		up_primary := if exp < 240 { 240 - exp } else { headroom }
		up_secondary := if headroom > 16 { headroom / 2 } else { 0 }
		retry_shifts := [up_primary, up_secondary]!
		for up_sh in retry_shifts {
			if up_sh <= 0 {
				continue
			}
			ua_x := math.ldexp(a.xv, up_sh)
			ua_y := math.ldexp(a.yv, up_sh)
			ub_x := math.ldexp(b.xv, up_sh)
			ub_y := math.ldexp(b.yv, up_sh)
			uc_x := math.ldexp(c.xv, up_sh)
			uc_y := math.ldexp(c.yv, up_sh)
			ud_x := math.ldexp(d.xv, up_sh)
			ud_y := math.ldexp(d.yv, up_sh)
			if math.is_finite(ua_x) && math.is_finite(ua_y) && math.is_finite(ub_x)
				&& math.is_finite(ub_y) && math.is_finite(uc_x) && math.is_finite(uc_y)
				&& math.is_finite(ud_x) && math.is_finite(ud_y) {
				r1 := incircle_stage_a(ua_x, ua_y, ub_x, ub_y, uc_x, uc_y, ud_x, ud_y, tri)
				if r1 != .unset {
					return r1
				}
			}
		}
	}
	shift := -exp
	ax := scale_coord(a.xv, shift)!
	ay := scale_coord(a.yv, shift)!
	bx := scale_coord(b.xv, shift)!
	by := scale_coord(b.yv, shift)!
	cx := scale_coord(c.xv, shift)!
	cy := scale_coord(c.yv, shift)!
	dx := scale_coord(d.xv, shift)!
	dy := scale_coord(d.yv, shift)!

	mut adx := Exp512{}
	mut ady := Exp512{}
	mut bdx := Exp512{}
	mut bdy := Exp512{}
	mut cdx := Exp512{}
	mut cdy := Exp512{}
	exp_from_diff(ax, dx, mut adx)!
	exp_from_diff(ay, dy, mut ady)!
	exp_from_diff(bx, dx, mut bdx)!
	exp_from_diff(by, dy, mut bdy)!
	exp_from_diff(cx, dx, mut cdx)!
	exp_from_diff(cy, dy, mut cdy)!

	mut p1 := Exp512{}
	mut p2 := Exp512{}
	mut ab := Exp512{}
	mut bc := Exp512{}
	mut ca := Exp512{}
	exp_mul(&adx, &bdy, mut p1)!
	exp_mul(&bdx, &ady, mut p2)!
	exp_sub(&p1, &p2, mut ab)!

	exp_mul(&bdx, &cdy, mut p1)!
	exp_mul(&cdx, &bdy, mut p2)!
	exp_sub(&p1, &p2, mut bc)!

	exp_mul(&cdx, &ady, mut p1)!
	exp_mul(&adx, &cdy, mut p2)!
	exp_sub(&p1, &p2, mut ca)!

	mut alift := Exp512{}
	mut blift := Exp512{}
	mut clift := Exp512{}
	exp_mul(&adx, &adx, mut p1)!
	exp_mul(&ady, &ady, mut p2)!
	exp_sum(&p1, &p2, mut alift)!

	exp_mul(&bdx, &bdx, mut p1)!
	exp_mul(&bdy, &bdy, mut p2)!
	exp_sum(&p1, &p2, mut blift)!

	exp_mul(&cdx, &cdx, mut p1)!
	exp_mul(&cdy, &cdy, mut p2)!
	exp_sum(&p1, &p2, mut clift)!

	mut t1 := Exp512{}
	mut t2 := Exp512{}
	mut t3 := Exp512{}
	mut sum12 := Exp512{}
	mut det := Exp512{}
	exp_mul(&alift, &bc, mut t1)!
	exp_mul(&blift, &ca, mut t2)!
	exp_mul(&clift, &ab, mut t3)!
	exp_sum(&t1, &t2, mut sum12)!
	exp_sum(&sum12, &t3, mut det)!

	mut s := exp_sign(&det)
	if tri == .clockwise {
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

// point_on_segment reports whether p lies on the closed segment seg using exact orient2d.
pub fn point_on_segment(p Point2, seg Segment2) !bool {
	if !p.is_valid() || !seg.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2 or segment2')
	}
	validate_same_length_unit(p.u, seg.a.u)!
	o := orient2d(seg.a, seg.b, p)!
	if o != .collinear {
		return false
	}
	min_x := math.min(seg.a.xv, seg.b.xv)
	max_x := math.max(seg.a.xv, seg.b.xv)
	min_y := math.min(seg.a.yv, seg.b.yv)
	max_y := math.max(seg.a.yv, seg.b.yv)
	return p.xv >= min_x && p.xv <= max_x && p.yv >= min_y && p.yv <= max_y
}

fn orient_opposite(a Orientation, b Orientation) bool {
	return (a == .counter_clockwise && b == .clockwise)
		|| (a == .clockwise && b == .counter_clockwise)
}

// segment_intersection classifies the exact relationship between s1 and s2 using Shewchuk orient2d.
// Classification is exact (distinguishing proper crossing, endpoint/T-junction/collinear-endpoint touching,
// positive-length collinear overlap, and disjoint); for .proper crossings, point() holds finite f64 coordinates.
pub fn segment_intersection(s1 Segment2, s2 Segment2) !SegmentIntersection {
	if !s1.is_valid() || !s2.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized segment2')
	}
	validate_same_length_unit(s1.a.u, s2.a.u)!
	a := s1.a
	b := s1.b
	c := s2.a
	d := s2.b
	o1 := orient2d(a, b, c)!
	o2 := orient2d(a, b, d)!
	o3 := orient2d(c, d, a)!
	o4 := orient2d(c, d, b)!

	if orient_opposite(o1, o2) && orient_opposite(o3, o4) {
		max_c := math.max(math.max(math.max(math.abs(a.xv), math.abs(a.yv)),
			math.max(math.abs(b.xv), math.abs(b.yv))), math.max(math.max(math.abs(c.xv),
			math.abs(c.yv)), math.max(math.abs(d.xv), math.abs(d.yv))))
		_, exp := math.frexp(max_c)
		shift := -exp
		sax := math.ldexp(a.xv, shift)
		say := math.ldexp(a.yv, shift)
		sbx := math.ldexp(b.xv, shift)
		sby := math.ldexp(b.yv, shift)
		scx := math.ldexp(c.xv, shift)
		scy := math.ldexp(c.yv, shift)
		sdx := math.ldexp(d.xv, shift)
		sdy := math.ldexp(d.yv, shift)

		rx := sbx - sax
		ry := sby - say
		sx := sdx - scx
		sy := sdy - scy
		p1 := rx * sy
		p2 := ry * sx
		denom := p1 - p2
		q1 := (scx - sax) * sy
		q2 := (scy - say) * sx
		num := q1 - q2

		mut t_raw := 0.0
		if denom != 0.0 && math.abs(denom) > 1e-14 * (math.abs(p1) + math.abs(p2)) {
			t_raw = num / denom
		} else {
			mut rx_e := Exp16{}
			mut ry_e := Exp16{}
			mut sx_e := Exp16{}
			mut sy_e := Exp16{}
			mut acx_e := Exp16{}
			mut acy_e := Exp16{}
			exp16_from_diff(sbx, sax, mut rx_e)!
			exp16_from_diff(sby, say, mut ry_e)!
			exp16_from_diff(sdx, scx, mut sx_e)!
			exp16_from_diff(sdy, scy, mut sy_e)!
			exp16_from_diff(scx, sax, mut acx_e)!
			exp16_from_diff(scy, say, mut acy_e)!

			mut l_e := Exp16{}
			mut r_e := Exp16{}
			mut den_e := Exp16{}
			exp16_mul(&rx_e, &sy_e, mut l_e)!
			exp16_mul(&ry_e, &sx_e, mut r_e)!
			exp16_sub(&l_e, &r_e, mut den_e)!

			mut num_e := Exp16{}
			exp16_mul(&acx_e, &sy_e, mut l_e)!
			exp16_mul(&acy_e, &sx_e, mut r_e)!
			exp16_sub(&l_e, &r_e, mut num_e)!

			den_val := exp16_approx(&den_e)
			num_val := exp16_approx(&num_e)
			if den_val == 0.0 || !math.is_finite(den_val) || !math.is_finite(num_val) {
				return errors.new_literal(err_overflow, .invalid_input, 'segment intersection parameter overflow')
			}
			t_raw = num_val / den_val
		}
		if !math.is_finite(t_raw) {
			return errors.new_literal(err_overflow, .invalid_input, 'segment intersection parameter overflow')
		}
		t := math.max(0.0, math.min(1.0, t_raw))
		abx := b.xv - a.xv
		aby := b.yv - a.yv
		px := if math.is_finite(abx) {
			a.xv + t * abx
		} else {
			a.xv * (1.0 - t) + b.xv * t
		}
		py := if math.is_finite(aby) {
			a.yv + t * aby
		} else {
			a.yv * (1.0 - t) + b.yv * t
		}
		if !math.is_finite(px) || !math.is_finite(py) {
			return errors.new_literal(err_overflow, .invalid_input, 'segment intersection coordinate overflow')
		}
		pt := new_point2(px, py, s1.a.u)!
		return SegmentIntersection{
			k:      .proper
			pt:     pt
			has_pt: true
			valid:  true
		}
	}

	if o1 == .collinear && o2 == .collinear && o3 == .collinear && o4 == .collinear {
		use_x := math.abs(b.xv - a.xv) >= math.abs(b.yv - a.yv)
		mut a0 := if use_x { a.xv } else { a.yv }
		mut a1 := if use_x { b.xv } else { b.yv }
		mut a_lo_pt := a
		mut a_hi_pt := b
		if a0 > a1 {
			a0, a1 = a1, a0
			a_lo_pt, a_hi_pt = b, a
		}
		mut c0 := if use_x { c.xv } else { c.yv }
		mut c1 := if use_x { d.xv } else { d.yv }
		mut c_hi_pt := d
		if c0 > c1 {
			c0, c1 = c1, c0
			c_hi_pt = c
		}
		lo := math.max(a0, c0)
		hi := math.min(a1, c1)
		if lo > hi {
			return SegmentIntersection{
				k:      .disjoint
				has_pt: false
				valid:  true
			}
		}
		if lo == hi {
			touch_pt := if a1 == c0 {
				a_hi_pt
			} else if c1 == a0 {
				c_hi_pt
			} else if a0 == c0 {
				a_lo_pt
			} else {
				a_hi_pt
			}
			return SegmentIntersection{
				k:      .touching
				pt:     touch_pt
				has_pt: true
				valid:  true
			}
		}
		return SegmentIntersection{
			k:      .collinear_overlap
			has_pt: false
			valid:  true
		}
	}

	if o1 == .collinear && point_on_segment(c, s1)! {
		return SegmentIntersection{
			k:      .touching
			pt:     c
			has_pt: true
			valid:  true
		}
	}
	if o2 == .collinear && point_on_segment(d, s1)! {
		return SegmentIntersection{
			k:      .touching
			pt:     d
			has_pt: true
			valid:  true
		}
	}
	if o3 == .collinear && point_on_segment(a, s2)! {
		return SegmentIntersection{
			k:      .touching
			pt:     a
			has_pt: true
			valid:  true
		}
	}
	if o4 == .collinear && point_on_segment(b, s2)! {
		return SegmentIntersection{
			k:      .touching
			pt:     b
			has_pt: true
			valid:  true
		}
	}
	return SegmentIntersection{
		k:      .disjoint
		has_pt: false
		valid:  true
	}
}
