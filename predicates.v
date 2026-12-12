module geometry

import base.errors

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

// orient2d computes the exact Shewchuk adaptive orientation of (a, b, c) with 0 heap allocations.
// Coordinates are power-of-2 scaled into the exact expansion envelope; fails with err_uninitialized,
// err_unit_mismatch, or err_overflow when exact expansion arithmetic cannot represent the exponent span
// without overflow or subnormal underflow.
pub fn orient2d(a Point2, b Point2, c Point2) !Orientation {
	_ = a
	_ = b
	_ = c
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// incircle computes the exact Shewchuk adaptive position of d relative to circumcircle(a, b, c)
// with 0 heap allocations. Permutation-invariant in (a, b, c); rejects collinear (a, b, c) with
// err_degenerate and unrepresentable exponent spans with err_overflow.
pub fn incircle(a Point2, b Point2, c Point2, d Point2) !CircleRelation {
	_ = a
	_ = b
	_ = c
	_ = d
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// point_on_segment reports whether p lies on the closed segment seg using exact orient2d.
pub fn point_on_segment(p Point2, seg Segment2) !bool {
	_ = p
	_ = seg
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// segment_intersection classifies the exact relationship between s1 and s2 using Shewchuk orient2d.
// Classification is exact (distinguishing proper crossing, endpoint/T-junction/collinear-endpoint touching,
// positive-length collinear overlap, and disjoint); for .proper crossings, point() holds finite f64 coordinates.
pub fn segment_intersection(s1 Segment2, s2 Segment2) !SegmentIntersection {
	_ = s1
	_ = s2
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}
