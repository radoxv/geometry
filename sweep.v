module geometry

import base.errors
import math
import memory

// SegmentPairIntersection is a 0-heap intersection record returned by find_segment_intersections_into.
// Always satisfies index_a() < index_b() and carries the exact SegmentIntersection classification.
// Zero value SegmentPairIntersection{} is invalid (is_valid() == false) and fails closed.
pub struct SegmentPairIntersection {
	idx_a int
	idx_b int
	inter SegmentIntersection
	valid bool
}

// is_valid reports whether r was produced by find_segment_intersections_into.
pub fn (r SegmentPairIntersection) is_valid() bool {
	return r.valid && r.idx_a >= 0 && r.idx_b > r.idx_a && r.inter.is_valid()
}

// index_a returns the smaller 0-based input segment index of the intersecting pair.
pub fn (r SegmentPairIntersection) index_a() int {
	return r.idx_a
}

// index_b returns the larger 0-based input segment index of the intersecting pair.
pub fn (r SegmentPairIntersection) index_b() int {
	return r.idx_b
}

// intersection returns the exact SegmentIntersection classification for (segments[index_a], segments[index_b]).
pub fn (r SegmentPairIntersection) intersection() SegmentIntersection {
	return r.inter
}

// ============================================================================
// Exact Shewchuk compression and rational crossing predicates
// ============================================================================

fn exp_mul_compressed(a &Exp512, b &Exp512, mut out Exp512) ! {
	mut raw := Exp512{}
	exp_mul(a, b, mut raw)!
	exp_compress(&raw, mut out)
}

fn exp_sum_compressed(a &Exp512, b &Exp512, mut out Exp512) ! {
	mut raw := Exp512{}
	exp_sum(a, b, mut raw)!
	exp_compress(&raw, mut out)
}

fn exp_sub_compressed(a &Exp512, b &Exp512, mut out Exp512) ! {
	mut raw := Exp512{}
	exp_sub(a, b, mut raw)!
	exp_compress(&raw, mut out)
}

fn exp_vec_cross(ax f64, ay f64, bx f64, by f64, cx f64, cy f64, dx f64, dy f64, mut out Exp512) ! {
	mut rx := Exp512{}
	mut ry := Exp512{}
	mut sx := Exp512{}
	mut sy := Exp512{}
	exp_from_diff(bx, ax, mut rx)!
	exp_from_diff(by, ay, mut ry)!
	exp_from_diff(dx, cx, mut sx)!
	exp_from_diff(dy, cy, mut sy)!
	mut p1 := Exp512{}
	mut p2 := Exp512{}
	exp_mul_compressed(&rx, &sy, mut p1)!
	exp_mul_compressed(&ry, &sx, mut p2)!
	exp_sub_compressed(&p1, &p2, mut out)!
}

struct SweepSeg {
	ax      f64
	ay      f64
	bx      f64
	by      f64
	is_vert bool
	orig_id int
}

@[inline]
fn make_sweep_seg(seg Segment2, orig_id int) SweepSeg {
	mut ax := seg.a.xv
	mut ay := seg.a.yv
	mut bx := seg.b.xv
	mut by := seg.b.yv
	if bx < ax || (bx == ax && by < ay) {
		ax, bx = bx, ax
		ay, by = by, ay
	}
	return SweepSeg{
		ax:      ax
		ay:      ay
		bx:      bx
		by:      by
		is_vert: ax == bx
		orig_id: orig_id
	}
}

// Exact slope comparison between two normalized sweep segments (left < right).
// Vertical segments have slope +infinity (strictly greater than every non-vertical slope).
// Returns -1 if slope(s1) < slope(s2), 0 if parallel, +1 if slope(s1) > slope(s2).
fn sweep_cmp_slope(s1 SweepSeg, s2 SweepSeg) !int {
	if s1.is_vert && s2.is_vert {
		return 0
	}
	if s1.is_vert {
		return 1
	}
	if s2.is_vert {
		return -1
	}
	// slope(s1) - slope(s2) has the same sign as (by1 - ay1)*(bx2 - ax2) - (by2 - ay2)*(bx1 - ax1)
	// because bx1 - ax1 > 0 and bx2 - ax2 > 0.
	rx := s1.bx - s1.ax
	ry := s1.by - s1.ay
	sx := s2.bx - s2.ax
	sy := s2.by - s2.ay
	if math.is_finite(rx) && math.is_finite(ry) && math.is_finite(sx) && math.is_finite(sy) {
		p1 := ry * sx
		p2 := sy * rx
		if math.is_finite(p1) && math.is_finite(p2) && (p1 == 0.0 || math.abs(p1) > 1e-290)
			&& (p2 == 0.0 || math.abs(p2) > 1e-290) {
			sum := math.abs(p1) + math.abs(p2)
			if math.is_finite(sum) && sum > 0.0 {
				diff := p1 - p2
				bound := 3.3306690738754716e-16 * sum
				if diff > bound {
					return 1
				}
				if diff < -bound {
					return -1
				}
			}
		}
	}
	m1 := math.max(math.max(math.abs(s1.ax), math.abs(s1.ay)), math.max(math.abs(s1.bx),
		math.abs(s1.by)))
	m2 := math.max(math.max(math.abs(s2.ax), math.abs(s2.ay)), math.max(math.abs(s2.bx),
		math.abs(s2.by)))
	mut ax1 := s1.ax
	mut ay1 := s1.ay
	mut bx1 := s1.bx
	mut by1 := s1.by
	if m1 > 1e140 || (m1 > 0.0 && m1 < 1e-140) {
		_, e1 := math.frexp(m1)
		sh1 := -e1
		ax1 = scale_coord(ax1, sh1)!
		ay1 = scale_coord(ay1, sh1)!
		bx1 = scale_coord(bx1, sh1)!
		by1 = scale_coord(by1, sh1)!
	}
	mut ax2 := s2.ax
	mut ay2 := s2.ay
	mut bx2 := s2.bx
	mut by2 := s2.by
	if m2 > 1e140 || (m2 > 0.0 && m2 < 1e-140) {
		_, e2 := math.frexp(m2)
		sh2 := -e2
		ax2 = scale_coord(ax2, sh2)!
		ay2 = scale_coord(ay2, sh2)!
		bx2 = scale_coord(bx2, sh2)!
		by2 = scale_coord(by2, sh2)!
	}
	u_hi, u_lo := two_diff(bx1, ax1)
	v_hi, v_lo := two_diff(by1, ay1)
	w_hi, w_lo := two_diff(bx2, ax2)
	z_hi, z_lo := two_diff(by2, ay2)
	um := math.max(math.abs(u_hi), math.abs(v_hi))
	wm := math.max(math.abs(w_hi), math.abs(z_hi))
	_, eu := math.frexp(um)
	_, ew := math.frexp(wm)
	su := -eu
	sw := -ew
	mut rx_e := Exp16{}
	mut ry_e := Exp16{}
	mut sx_e := Exp16{}
	mut sy_e := Exp16{}
	exp16_push(mut rx_e, scale_coord(u_lo, su)!)!
	exp16_push(mut rx_e, scale_coord(u_hi, su)!)!
	exp16_push(mut ry_e, scale_coord(v_lo, su)!)!
	exp16_push(mut ry_e, scale_coord(v_hi, su)!)!
	exp16_push(mut sx_e, scale_coord(w_lo, sw)!)!
	exp16_push(mut sx_e, scale_coord(w_hi, sw)!)!
	exp16_push(mut sy_e, scale_coord(z_lo, sw)!)!
	exp16_push(mut sy_e, scale_coord(z_hi, sw)!)!
	mut l := Exp16{}
	mut r := Exp16{}
	mut det := Exp16{}
	exp16_mul(&ry_e, &sx_e, mut l)!
	exp16_mul(&sy_e, &rx_e, mut r)!
	exp16_sub(&l, &r, mut det)!
	return exp16_sign(&det)
}

// ============================================================================
// Exact orient2d raw helper (same units already validated)
// ============================================================================

fn sweep_orient_raw(ax f64, ay f64, bx f64, by f64, cx f64, cy f64) !int {
	// Stage-A adaptive floating-point filter
	acx_f := ax - cx
	bcx_f := bx - cx
	acy_f := ay - cy
	bcy_f := by - cy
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
				errbound := 3.3306690738754716e-16 * detsum
				if det_f > errbound {
					return 1
				}
				if det_f < -errbound {
					return -1
				}
			}
		}
	}
	m := math.max(math.max(math.abs(ax), math.abs(ay)), math.max(math.max(math.abs(bx),
		math.abs(by)), math.max(math.abs(cx), math.abs(cy))))
	if m == 0.0 {
		return 0
	}
	mut sax := ax
	mut say := ay
	mut sbx := bx
	mut sby := by
	mut scx := cx
	mut scy := cy
	if m > 1e140 || m < 1e-140 {
		_, exp := math.frexp(m)
		shift := -exp
		sax = scale_coord(ax, shift)!
		say = scale_coord(ay, shift)!
		sbx = scale_coord(bx, shift)!
		sby = scale_coord(by, shift)!
		scx = scale_coord(cx, shift)!
		scy = scale_coord(cy, shift)!
	}
	ux_hi, ux_lo := two_diff(sax, scx)
	uy_hi, uy_lo := two_diff(say, scy)
	vx_hi, vx_lo := two_diff(sbx, scx)
	vy_hi, vy_lo := two_diff(sby, scy)
	um := math.max(math.abs(ux_hi), math.abs(uy_hi))
	vm := math.max(math.abs(vx_hi), math.abs(vy_hi))
	if um == 0.0 || vm == 0.0 {
		return 0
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
	return exp16_sign(&det)
}

@[inline]
fn segs_bbox_overlap(a SweepSeg, b SweepSeg) bool {
	if a.bx < b.ax || b.bx < a.ax {
		return false
	}
	ay0 := if a.ay < a.by { a.ay } else { a.by }
	ay1 := if a.ay > a.by { a.ay } else { a.by }
	by0 := if b.ay < b.by { b.ay } else { b.by }
	by1 := if b.ay > b.by { b.ay } else { b.by }
	return ay0 <= by1 && by0 <= ay1
}

fn segs_intersect_raw(a SweepSeg, b SweepSeg) !int {
	if !segs_bbox_overlap(a, b) {
		return 0
	}
	o1 := sweep_orient_raw(a.ax, a.ay, a.bx, a.by, b.ax, b.ay)!
	o2 := sweep_orient_raw(a.ax, a.ay, a.bx, a.by, b.bx, b.by)!
	o3 := sweep_orient_raw(b.ax, b.ay, b.bx, b.by, a.ax, a.ay)!
	o4 := sweep_orient_raw(b.ax, b.ay, b.bx, b.by, a.bx, a.by)!
	if ((o1 > 0 && o2 < 0) || (o1 < 0 && o2 > 0)) && ((o3 > 0 && o4 < 0) || (o3 < 0 && o4 > 0)) {
		return 1
	}
	if o1 == 0 && b.ax >= a.ax && b.ax <= a.bx && b.ay >= math.min(a.ay, a.by)
		&& b.ay <= math.max(a.ay, a.by) {
		return 1
	}
	if o2 == 0 && b.bx >= a.ax && b.bx <= a.bx && b.by >= math.min(a.ay, a.by)
		&& b.by <= math.max(a.ay, a.by) {
		return 1
	}
	if o3 == 0 && a.ax >= b.ax && a.ax <= b.bx && a.ay >= math.min(b.ay, b.by)
		&& a.ay <= math.max(b.ay, b.by) {
		return 1
	}
	if o4 == 0 && a.bx >= b.ax && a.bx <= b.bx && a.by >= math.min(b.ay, b.by)
		&& a.by <= math.max(b.ay, b.by) {
		return 1
	}
	return 0
}

fn segs_proper_crossing_raw(a SweepSeg, b SweepSeg) !int {
	if !segs_bbox_overlap(a, b) {
		return 0
	}
	o1 := sweep_orient_raw(a.ax, a.ay, a.bx, a.by, b.ax, b.ay)!
	o2 := sweep_orient_raw(a.ax, a.ay, a.bx, a.by, b.bx, b.by)!
	if !((o1 > 0 && o2 < 0) || (o1 < 0 && o2 > 0)) {
		return 0
	}
	o3 := sweep_orient_raw(b.ax, b.ay, b.bx, b.by, a.ax, a.ay)!
	o4 := sweep_orient_raw(b.ax, b.ay, b.bx, b.by, a.bx, a.by)!
	if (o3 > 0 && o4 < 0) || (o3 < 0 && o4 > 0) {
		return 1
	}
	return 0
}

// ============================================================================
// Flat-indexed AVL Status Tree (node index == segment index 0..n-1)
// ============================================================================

struct AvlNode {
mut:
	parent int
	left   int
	right  int
	height int
	active bool
}

struct StatusTree {
mut:
	nodes []AvlNode
	root  int
}

fn new_status_tree(n int) StatusTree {
	mut nodes := []AvlNode{len: n}
	for i := 0; i < n; i++ {
		nodes[i] = AvlNode{
			parent: -1
			left:   -1
			right:  -1
			height: 0
			active: false
		}
	}
	return StatusTree{
		nodes: nodes
		root:  -1
	}
}

fn (mut t StatusTree) destroy() {
	if t.nodes.cap > 0 {
		unsafe { t.nodes.free() }
	}
	t.root = -1
}

@[inline]
fn (t &StatusTree) node_height(id int) int {
	if id < 0 {
		return 0
	}
	return t.nodes[id].height
}

@[inline]
fn (mut t StatusTree) update_height(id int) {
	lh := t.node_height(t.nodes[id].left)
	rh := t.node_height(t.nodes[id].right)
	t.nodes[id].height = (if lh > rh { lh } else { rh }) + 1
}

@[inline]
fn (t &StatusTree) balance_factor(id int) int {
	if id < 0 {
		return 0
	}
	return t.node_height(t.nodes[id].left) - t.node_height(t.nodes[id].right)
}

fn (mut t StatusTree) rotate_left(x int) int {
	y := t.nodes[x].right
	b := t.nodes[y].left
	p := t.nodes[x].parent
	t.nodes[y].left = x
	t.nodes[x].parent = y
	t.nodes[x].right = b
	if b >= 0 {
		t.nodes[b].parent = x
	}
	t.nodes[y].parent = p
	if p < 0 {
		t.root = y
	} else if t.nodes[p].left == x {
		t.nodes[p].left = y
	} else {
		t.nodes[p].right = y
	}
	t.update_height(x)
	t.update_height(y)
	return y
}

fn (mut t StatusTree) rotate_right(y int) int {
	x := t.nodes[y].left
	b := t.nodes[x].right
	p := t.nodes[y].parent
	t.nodes[x].right = y
	t.nodes[y].parent = x
	t.nodes[y].left = b
	if b >= 0 {
		t.nodes[b].parent = y
	}
	t.nodes[x].parent = p
	if p < 0 {
		t.root = x
	} else if t.nodes[p].left == y {
		t.nodes[p].left = x
	} else {
		t.nodes[p].right = x
	}
	t.update_height(y)
	t.update_height(x)
	return x
}

fn (mut t StatusTree) rebalance_up(start int) {
	mut cur := start
	for cur >= 0 {
		t.update_height(cur)
		bf := t.balance_factor(cur)
		if bf > 1 {
			if t.balance_factor(t.nodes[cur].left) < 0 {
				t.rotate_left(t.nodes[cur].left)
			}
			cur = t.rotate_right(cur)
		} else if bf < -1 {
			if t.balance_factor(t.nodes[cur].right) > 0 {
				t.rotate_right(t.nodes[cur].right)
			}
			cur = t.rotate_left(cur)
		}
		cur = t.nodes[cur].parent
	}
}

fn (t &StatusTree) prev_node(id int) int {
	if id < 0 {
		return -1
	}
	if t.nodes[id].left >= 0 {
		mut cur := t.nodes[id].left
		for t.nodes[cur].right >= 0 {
			cur = t.nodes[cur].right
		}
		return cur
	}
	mut cur := id
	mut p := t.nodes[cur].parent
	for p >= 0 && t.nodes[p].left == cur {
		cur = p
		p = t.nodes[p].parent
	}
	return p
}

fn (t &StatusTree) next_node(id int) int {
	if id < 0 {
		return -1
	}
	if t.nodes[id].right >= 0 {
		mut cur := t.nodes[id].right
		for t.nodes[cur].left >= 0 {
			cur = t.nodes[cur].left
		}
		return cur
	}
	mut cur := id
	mut p := t.nodes[cur].parent
	for p >= 0 && t.nodes[p].right == cur {
		cur = p
		p = t.nodes[p].parent
	}
	return p
}

fn (mut t StatusTree) remove_node(id int) {
	if id < 0 || !t.nodes[id].active {
		return
	}
	t.nodes[id].active = false
	if t.nodes[id].left >= 0 && t.nodes[id].right >= 0 {
		// Swap structurally with in-order successor (never mutate node IDs!)
		mut succ := t.nodes[id].right
		for t.nodes[succ].left >= 0 {
			succ = t.nodes[succ].left
		}
		id_p := t.nodes[id].parent
		id_l := t.nodes[id].left
		id_r := t.nodes[id].right
		id_h := t.nodes[id].height
		s_p := t.nodes[succ].parent
		s_r := t.nodes[succ].right
		s_h := t.nodes[succ].height

		if id_p < 0 {
			t.root = succ
		} else if t.nodes[id_p].left == id {
			t.nodes[id_p].left = succ
		} else {
			t.nodes[id_p].right = succ
		}
		t.nodes[succ].parent = id_p
		t.nodes[succ].left = id_l
		t.nodes[id_l].parent = succ
		t.nodes[succ].height = id_h
		t.nodes[id].left = -1
		t.nodes[id].right = s_r
		t.nodes[id].height = s_h
		if s_r >= 0 {
			t.nodes[s_r].parent = id
		}
		if s_p == id {
			t.nodes[succ].right = id
			t.nodes[id].parent = succ
		} else {
			t.nodes[succ].right = id_r
			t.nodes[id_r].parent = succ
			t.nodes[s_p].left = id
			t.nodes[id].parent = s_p
		}
	}
	child := if t.nodes[id].left >= 0 { t.nodes[id].left } else { t.nodes[id].right }
	p := t.nodes[id].parent
	if child >= 0 {
		t.nodes[child].parent = p
	}
	if p < 0 {
		t.root = child
	} else if t.nodes[p].left == id {
		t.nodes[p].left = child
	} else {
		t.nodes[p].right = child
	}
	t.nodes[id].parent = -1
	t.nodes[id].left = -1
	t.nodes[id].right = -1
	t.nodes[id].height = 0
	if p >= 0 {
		t.rebalance_up(p)
	}
}

// ============================================================================
// Exact Shamos-Hoey O(N log N) Detection (polygon validation & has_segment_intersections)
// ============================================================================

struct ShEvent {
	x      f64
	y      f64
	seg_id int
	kind   u8 // 0 = left endpoint (non-vert), 1 = right endpoint (non-vert), 2 = vertical segment
}

@[inline]
fn sh_event_less(a ShEvent, b ShEvent) bool {
	if a.x != b.x {
		return a.x < b.x
	}
	if a.y != b.y {
		return a.y < b.y
	}
	if a.kind != b.kind {
		return a.kind < b.kind
	}
	return a.seg_id < b.seg_id
}

fn sh_sort_events(mut evs []ShEvent) {
	n := evs.len
	if n <= 1 {
		return
	}
	// Heapsort: O(n log n) worst-case, 0 allocations, 0 recursion
	half_n := n / 2
	for i := half_n - 1; i >= 0; i-- {
		mut root := i
		for root < half_n {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < n && sh_event_less(evs[left], evs[right]) {
				largest = right
			}
			if !sh_event_less(evs[root], evs[largest]) {
				break
			}
			evs[root], evs[largest] = evs[largest], evs[root]
			root = largest
		}
	}
	for end := n - 1; end > 0; end-- {
		evs[0], evs[end] = evs[end], evs[0]
		mut root := 0
		half_e := end / 2
		for root < half_e {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < end && sh_event_less(evs[left], evs[right]) {
				largest = right
			}
			if !sh_event_less(evs[root], evs[largest]) {
				break
			}
			evs[root], evs[largest] = evs[largest], evs[root]
			root = largest
		}
	}
}

@[inline]
fn polygon_edges_adjacent(i int, j int, n int) bool {
	if i == j {
		return true
	}
	diff := if i > j { i - j } else { j - i }
	return diff == 1 || diff == n - 1
}

// Compare non-vertical active segment s against query point (qx, qy) at sweep x = qx.
// Returns -1 if s is below q, 0 if q lies on s, +1 if s is above q.
fn sh_cmp_seg_point(s SweepSeg, qx f64, qy f64) !int {
	if s.ay == s.by {
		return if s.ay < qy {
			-1
		} else if s.ay > qy {
			1
		} else {
			0
		}
	}
	// s.ax < s.bx: orient(a, b, q) > 0 means q is above s (so s is below q -> -1).
	o := sweep_orient_raw(s.ax, s.ay, s.bx, s.by, qx, qy)!
	if o > 0 {
		return -1
	}
	if o < 0 {
		return 1
	}
	return 0
}

// Find the lowest active non-vertical segment with y(qx) >= qy (or -1 if none).
fn sh_lower_bound(t &StatusTree, segs []SweepSeg, qx f64, qy f64) !int {
	mut cur := t.root
	mut best := -1
	for cur >= 0 {
		c := sh_cmp_seg_point(segs[cur], qx, qy)!
		if c >= 0 {
			best = cur
			cur = t.nodes[cur].left
		} else {
			cur = t.nodes[cur].right
		}
	}
	return best
}

// Insert non-vertical segment id at its left endpoint (segs[id].ax, segs[id].ay).
// Returns 1 immediately if a disallowed intersection is detected during search, 0 otherwise.
fn sh_insert_seg(mut t StatusTree, segs []SweepSeg, id int, ignore_polygon_adj bool, poly_n int) !int {
	s := segs[id]
	t.nodes[id] = AvlNode{
		parent: -1
		left:   -1
		right:  -1
		height: 1
		active: true
	}
	if t.root < 0 {
		t.root = id
		return 0
	}
	mut cur := t.root
	mut parent := -1
	mut go_left := false
	for cur >= 0 {
		parent = cur
		c := sh_cmp_seg_point(segs[cur], s.ax, s.ay)!
		if c == 0 {
			if !ignore_polygon_adj || !polygon_edges_adjacent(id, cur, poly_n) {
				// Point s.a lies on non-adjacent active segment cur -> intersection!
				return 1
			}
			// Adjacent polygon edges sharing left cusp s.a: order by slope at x+
			sc := sweep_cmp_slope(s, segs[cur])!
			if sc == 0 {
				return 1
			}
			go_left = sc < 0
		} else {
			// c < 0 means cur is below s -> s goes right; c > 0 means cur is above s -> s goes left
			go_left = c > 0
		}
		cur = if go_left { t.nodes[cur].left } else { t.nodes[cur].right }
	}
	t.nodes[id].parent = parent
	if go_left {
		t.nodes[parent].left = id
	} else {
		t.nodes[parent].right = id
	}
	t.rebalance_up(parent)
	return 0
}

fn sh_check_pair(segs []SweepSeg, a int, b int, ignore_polygon_adj bool, poly_n int) !int {
	if a < 0 || b < 0 || a == b {
		return 0
	}
	if ignore_polygon_adj && polygon_edges_adjacent(a, b, poly_n) {
		return 0
	}
	return segs_intersect_raw(segs[a], segs[b])
}

fn sh_check_verticals_against_tree(t &StatusTree, segs []SweepSeg, verts &IntBuf, ignore_polygon_adj bool, poly_n int) !int {
	for vi := 0; vi < verts.len; vi++ {
		vid := verts.data[vi]
		v := segs[vid]
		mut cur := sh_lower_bound(t, segs, v.ax, v.ay)!
		for cur >= 0 {
			c_hi := sh_cmp_seg_point(segs[cur], v.ax, v.by)!
			if c_hi > 0 {
				break
			}
			if !ignore_polygon_adj || !polygon_edges_adjacent(vid, cur, poly_n) {
				return 1
			}
			cur = t.next_node(cur)
		}
	}
	return 0
}

fn shamos_hoey_detect(segs []SweepSeg, ignore_polygon_adj bool) !int {
	n := segs.len
	if n < 2 {
		return 0
	}
	mut ev_count_u64 := u64(0)
	for i := 0; i < n; i++ {
		inc := if segs[i].is_vert { u64(1) } else { u64(2) }
		ev_count_u64 = memory.checked_add_u64(ev_count_u64, inc)!
		if ev_count_u64 > u64(2147483647) {
			return errors.new_literal(err_overflow, .invalid_input, 'sweep event count overflow')
		}
	}
	ev_count := int(ev_count_u64)
	mut evs := []ShEvent{len: ev_count}
	defer {
		unsafe { evs.free() }
	}
	mut pos := 0
	for i := 0; i < n; i++ {
		if segs[i].is_vert {
			evs[pos] = ShEvent{
				x:      segs[i].ax
				y:      segs[i].ay
				seg_id: i
				kind:   2
			}
			pos++
		} else {
			evs[pos] = ShEvent{
				x:      segs[i].ax
				y:      segs[i].ay
				seg_id: i
				kind:   0
			}
			pos++
			evs[pos] = ShEvent{
				x:      segs[i].bx
				y:      segs[i].by
				seg_id: i
				kind:   1
			}
			pos++
		}
	}
	sh_sort_events(mut evs)

	mut tree := new_status_tree(n)
	defer {
		tree.destroy()
	}
	mut batch_starts := new_int_buf(16)
	mut batch_ends := new_int_buf(16)
	mut batch_verts := new_int_buf(16)
	defer {
		batch_starts.destroy()
		batch_ends.destroy()
		batch_verts.destroy()
	}

	mut ei := 0
	for ei < evs.len {
		cur_x := evs[ei].x
		batch_starts.len = 0
		batch_ends.len = 0
		batch_verts.len = 0
		for ei < evs.len && evs[ei].x == cur_x {
			e := evs[ei]
			if e.kind == 0 {
				batch_starts.push(e.seg_id)!
			} else if e.kind == 1 {
				batch_ends.push(e.seg_id)!
			} else {
				batch_verts.push(e.seg_id)!
			}
			ei++
		}

		// 1. Check vertical-vertical overlap at cur_x (already sorted by y_lo)
		if batch_verts.len > 1 {
			mut max_y := segs[batch_verts.data[0]].by
			mut max_id := batch_verts.data[0]
			for k := 1; k < batch_verts.len; k++ {
				vid := batch_verts.data[k]
				v := segs[vid]
				if v.ay <= max_y {
					if !ignore_polygon_adj || !polygon_edges_adjacent(vid, max_id, n) {
						return 1
					}
					// Adjacent vertical segments sharing a vertex: check if backtracking / overlapping
					if v.ay < max_y {
						return 1
					}
				}
				if v.by > max_y {
					max_y = v.by
					max_id = vid
				}
			}
		}

		// 2. Check vertical segments against active non-verticals (spanning + ending at cur_x)
		if batch_verts.len > 0 {
			if sh_check_verticals_against_tree(&tree, segs, &batch_verts, ignore_polygon_adj,
				n)! != 0 {
				return 1
			}
		}

		// 3. Check ending non-verticals against starting non-verticals at the exact same (cur_x, y)
		//    (handles non-adjacent touching at cur_x, or general mode where any shared endpoint intersects).
		//    Both batch_ends and batch_starts are already sorted by ascending y!
		if batch_ends.len > 0 && batch_starts.len > 0 {
			mut pi := 0
			mut qi := 0
			for pi < batch_ends.len && qi < batch_starts.len {
				ey := segs[batch_ends.data[pi]].by
				sy := segs[batch_starts.data[qi]].ay
				if ey < sy {
					pi++
				} else if sy < ey {
					qi++
				} else {
					mut pe := pi
					for pe < batch_ends.len && segs[batch_ends.data[pe]].by == ey {
						pe++
					}
					mut qe := qi
					for qe < batch_starts.len && segs[batch_starts.data[qe]].ay == sy {
						qe++
					}
					for a := pi; a < pe; a++ {
						for b := qi; b < qe; b++ {
							if sh_check_pair(segs, batch_ends.data[a], batch_starts.data[b],
								ignore_polygon_adj, n)! != 0 {
								return 1
							}
						}
					}
					pi = pe
					qi = qe
				}
			}
		}

		// 4. Remove ending non-verticals, checking neighbors before and after removal
		for bi := 0; bi < batch_ends.len; bi++ {
			eid := batch_ends.data[bi]
			p := tree.prev_node(eid)
			s := tree.next_node(eid)
			if sh_check_pair(segs, eid, p, ignore_polygon_adj, n)! != 0
				|| sh_check_pair(segs, eid, s, ignore_polygon_adj, n)! != 0 {
				return 1
			}
			tree.remove_node(eid)
			if sh_check_pair(segs, p, s, ignore_polygon_adj, n)! != 0 {
				return 1
			}
		}

		// 5. Insert starting non-verticals, checking against neighbors
		for bi := 0; bi < batch_starts.len; bi++ {
			sid := batch_starts.data[bi]
			if sh_insert_seg(mut tree, segs, sid, ignore_polygon_adj, n)! != 0 {
				return 1
			}
			p := tree.prev_node(sid)
			s := tree.next_node(sid)
			if sh_check_pair(segs, sid, p, ignore_polygon_adj, n)! != 0
				|| sh_check_pair(segs, sid, s, ignore_polygon_adj, n)! != 0 {
				return 1
			}
		}

		// 6. Check vertical segments against newly active non-verticals (including starting at cur_x)
		if batch_verts.len > 0 && batch_starts.len > 0 {
			if sh_check_verticals_against_tree(&tree, segs, &batch_verts, ignore_polygon_adj,
				n)! != 0 {
				return 1
			}
		}
	}
	return 0
}

fn validate_polygon_vertices_unique(verts []Point2) ! {
	n := verts.len
	if n < 24 {
		for i := 0; i < n; i++ {
			for j := i + 1; j < n; j++ {
				if verts[i].xv == verts[j].xv && verts[i].yv == verts[j].yv {
					return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has duplicate vertices')
				}
			}
		}
		return
	}
	mut order := []int{len: n}
	defer {
		unsafe { order.free() }
	}
	for i := 0; i < n; i++ {
		order[i] = i
	}
	// Heapsort indices by (x, y) in O(N log N)
	half_n := n / 2
	for i := half_n - 1; i >= 0; i-- {
		mut root := i
		for root < half_n {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < n && point_less(verts[order[left]], verts[order[right]]) {
				largest = right
			}
			if !point_less(verts[order[root]], verts[order[largest]]) {
				break
			}
			order[root], order[largest] = order[largest], order[root]
			root = largest
		}
	}
	for end := n - 1; end > 0; end-- {
		order[0], order[end] = order[end], order[0]
		mut root := 0
		half_e := end / 2
		for root < half_e {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < end && point_less(verts[order[left]], verts[order[right]]) {
				largest = right
			}
			if !point_less(verts[order[root]], verts[order[largest]]) {
				break
			}
			order[root], order[largest] = order[largest], order[root]
			root = largest
		}
	}
	for i := 1; i < n; i++ {
		a := verts[order[i - 1]]
		b := verts[order[i]]
		if a.xv == b.xv && a.yv == b.yv {
			return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 has duplicate vertices')
		}
	}
}

// validate_polygon_ring_simple checks that no two non-adjacent edges of a deduplicated, non-backtracking
// polygon ring intersect, using exact O(N^2) below n=32 and exact O(N log N) Shamos-Hoey for n >= 32.
fn validate_polygon_ring_simple(verts []Point2) ! {
	n := verts.len
	if n < 4 {
		return
	}
	if n < 32 {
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
		return
	}
	mut segs := []SweepSeg{len: n}
	defer {
		unsafe { segs.free() }
	}
	for i := 0; i < n; i++ {
		j := if i + 1 == n { 0 } else { i + 1 }
		mut ax := verts[i].xv
		mut ay := verts[i].yv
		mut bx := verts[j].xv
		mut by := verts[j].yv
		if bx < ax || (bx == ax && by < ay) {
			ax, bx = bx, ax
			ay, by = by, ay
		}
		segs[i] = SweepSeg{
			ax:      ax
			ay:      ay
			bx:      bx
			by:      by
			is_vert: ax == bx
			orig_id: i
		}
	}
	if shamos_hoey_detect(segs, true)! != 0 {
		return errors.new_literal(err_degenerate, .invalid_input, 'polygon2 ring is self-intersecting')
	}
}

// ============================================================================
// Exact Bentley-Ottmann O((N + K) log N) All-Pairs Intersection Reporter
// ============================================================================

// BoEvent represents either an exact input endpoint (is_crossing == false) or the exact rational
// proper crossing of two oriented segments s1, s2 where (s1.b - s1.a) x (s2.b - s2.a) > 0
// (or s1 is vertical and s2 is non-vertical).
struct BoEvent {
	is_crossing bool
	// For endpoint events: exact coordinates (px, py) and input segment id + is_start flag.
	// For crossing events: approximate f64 coordinates (px, py) and conservative interval half-widths (err_x, err_y),
	// plus oriented crossing segment indices (s1, s2).
	px    f64
	py    f64
	err_x f64
	err_y f64
	s1    int
	s2    int // for endpoint: 1 = start, 0 = end; for crossing: second segment index
}

fn make_crossing_event(segs []SweepSeg, i int, j int) !BoEvent {
	mut a_idx := i
	mut b_idx := j
	mut sa := segs[a_idx]
	mut sb := segs[b_idx]
	if sb.is_vert && !sa.is_vert {
		a_idx, b_idx = b_idx, a_idx
		sa, sb = sb, sa
	}
	if sa.is_vert {
		// Exact X = sa.ax; sb is non-vertical (sb.bx > sb.ax).
		// Scale X and Y axes independently by power-of-2 shifts so dx cannot overflow and err_y
		// remains tight even when |X| >> |Y| or |Y| >> |X|.
		px := sa.ax
		max_x := math.max(math.abs(sa.ax), math.max(math.abs(sb.ax), math.abs(sb.bx)))
		max_y := math.max(math.abs(sb.ay), math.abs(sb.by))
		mut py := 0.0
		mut err_y := math.inf(1)
		if max_x > 0.0 && math.is_finite(max_x) && math.is_finite(max_y) {
			_, ex := math.frexp(max_x)
			sh_x := -ex
			spx := math.ldexp(px, sh_x)
			sax := math.ldexp(sb.ax, sh_x)
			sbx := math.ldexp(sb.bx, sh_x)
			dx := sbx - sax
			if max_y == 0.0 {
				py = 0.0
				err_y = 0.0
			} else {
				_, ey := math.frexp(max_y)
				sh_y := -ey
				say := math.ldexp(sb.ay, sh_y)
				sby := math.ldexp(sb.by, sh_y)
				dy := sby - say
				eps := 2.220446049250313e-16
				if dx > 1e-11 && math.is_finite(dx) && math.is_finite(dy) {
					t := math.max(0.0, math.min(1.0, (spx - sax) / dx))
					spy := say + t * dy
					err_t := 64.0 * eps / dx
					s_err_y := err_t * math.abs(dy) + 32.0 * eps
					cand_py := math.ldexp(spy, -sh_y)
					cand_err := math.ldexp(s_err_y, -sh_y)
					if math.is_finite(cand_py) && math.is_finite(cand_err) && cand_err > 1e-280 {
						py = cand_py
						err_y = cand_err
					}
				}
			}
		}
		return BoEvent{
			is_crossing: true
			px:          px
			py:          py
			err_x:       0.0
			err_y:       err_y
			s1:          a_idx
			s2:          b_idx
		}
	}
	// Orient (a_idx, b_idx) so D = (b - a) x (d - c) > 0 strictly.
	// Note: sweep_cmp_slope(sa, sb) returns sign(ry*sx - sy*rx) = -sign(rx*sy - ry*sx) = -sign(D).
	sc := sweep_cmp_slope(sa, sb)!
	if sc > 0 {
		// D < 0 -> swap so D > 0
		a_idx, b_idx = b_idx, a_idx
		sa, sb = sb, sa
	}
	// Compute f64 approximation and certified conservative error bounds in [-1, 1] normalized space.
	// Since every scaled coordinate lies in [-1, 1], |delta(num)| <= 24*eps and |delta(den)| <= 24*eps
	// unconditionally regardless of length ratio or numerator cancellation; thus for den > 1e-11 and
	// t in [0, 1], |delta(t)| <= 128*eps / den strictly!
	max_c := math.max(math.max(math.max(math.abs(sa.ax), math.abs(sa.ay)),
		math.max(math.abs(sa.bx), math.abs(sa.by))), math.max(math.max(math.abs(sb.ax),
		math.abs(sb.ay)), math.max(math.abs(sb.bx), math.abs(sb.by))))
	mut px := 0.0
	mut py := 0.0
	mut err_x := math.inf(1)
	mut err_y := math.inf(1)
	if max_c > 0.0 && math.is_finite(max_c) {
		_, exp := math.frexp(max_c)
		shift := -exp
		sax := math.ldexp(sa.ax, shift)
		say := math.ldexp(sa.ay, shift)
		sbx := math.ldexp(sa.bx, shift)
		sby := math.ldexp(sa.by, shift)
		scx := math.ldexp(sb.ax, shift)
		scy := math.ldexp(sb.ay, shift)
		sdx := math.ldexp(sb.bx, shift)
		sdy := math.ldexp(sb.by, shift)
		rx := sbx - sax
		ry := sby - say
		sx := sdx - scx
		sy := sdy - scy
		den := rx * sy - ry * sx
		num := (scx - sax) * sy - (scy - say) * sx
		eps := 2.220446049250313e-16
		if den > 1e-11 && math.is_finite(den) && math.is_finite(num) {
			t_raw := num / den
			if math.is_finite(t_raw) {
				t := math.max(0.0, math.min(1.0, t_raw))
				spx := sax + t * rx
				spy := say + t * ry
				err_t := 128.0 * eps / den
				s_err_x := err_t * math.abs(rx) + 32.0 * eps
				s_err_y := err_t * math.abs(ry) + 32.0 * eps
				cand_px := math.ldexp(spx, -shift)
				cand_py := math.ldexp(spy, -shift)
				cand_ex := math.ldexp(s_err_x, -shift)
				cand_ey := math.ldexp(s_err_y, -shift)
				if math.is_finite(cand_px) && math.is_finite(cand_py) && math.is_finite(cand_ex)
					&& math.is_finite(cand_ey) && cand_ex > 1e-280 && cand_ey > 1e-280 {
					px = cand_px
					py = cand_py
					err_x = cand_ex
					err_y = cand_ey
				}
			}
		}
	}
	return BoEvent{
		is_crossing: true
		px:          px
		py:          py
		err_x:       err_x
		err_y:       err_y
		s1:          a_idx
		s2:          b_idx
	}
}

fn sweep_scale_exact(v f64, shift int) !f64 {
	if v == 0.0 || shift == 0 {
		return v
	}
	s := math.ldexp(v, shift)
	if !math.is_finite(s) {
		return errors.new_literal(err_overflow, .invalid_input, 'predicate coordinate scaling overflow')
	}
	// Upward scaling (shift > 0) is always bit-exact when finite; downward scaling must stay normal.
	if shift < 0 && math.abs(s) < 2.2250738585072014e-308 {
		return errors.new_literal(err_overflow, .invalid_input, 'predicate coordinate scaling underflow')
	}
	return s
}

// Exact sign of (X_ev - qx) and (Y_ev - qy) for a crossing event ev vs exact f64 coordinate q.
// Uses common power-of-2 coordinate normalization and compressed Shewchuk expansions.
fn bo_exact_cmp_crossing_coord(segs []SweepSeg, ev BoEvent, q f64, is_y bool) !int {
	sa := segs[ev.s1]
	sb := segs[ev.s2]
	if sa.is_vert {
		if !is_y {
			return if sa.ax < q {
				-1
			} else if sa.ax > q {
				1
			} else {
				0
			}
		}
		if sb.ay == sb.by {
			return if sb.ay < q {
				-1
			} else if sb.ay > q {
				1
			} else {
				0
			}
		}
		// Y - q = ((sb.ay - q)*(sb.bx - sb.ax) + (sa.ax - sb.ax)*(sb.by - sb.ay)) / (sb.bx - sb.ax)
		// Denominator sb.bx - sb.ax > 0. Scale X and Y axes independently (homogeneous in X and Y).
		mx := math.max(math.abs(sa.ax), math.max(math.abs(sb.ax), math.abs(sb.bx)))
		my := math.max(math.abs(q), math.max(math.abs(sb.ay), math.abs(sb.by)))
		if my == 0.0 {
			return 0
		}
		mut sh_x := 0
		if mx > 1e140 || (mx > 0.0 && mx < 1.0) {
			_, ex := math.frexp(mx)
			sh_x = -ex
		}
		mut sh_y := 0
		if my > 1e140 || (my > 0.0 && my < 1.0) {
			_, ey := math.frexp(my)
			sh_y = -ey
		}
		sax := sweep_scale_exact(sa.ax, sh_x)!
		scx := sweep_scale_exact(sb.ax, sh_x)!
		sdx := sweep_scale_exact(sb.bx, sh_x)!
		sq := sweep_scale_exact(q, sh_y)!
		scy := sweep_scale_exact(sb.ay, sh_y)!
		sdy := sweep_scale_exact(sb.by, sh_y)!
		mut cy_q := Exp512{}
		mut dx := Exp512{}
		mut ax_cx := Exp512{}
		mut dy := Exp512{}
		exp_from_diff(scy, sq, mut cy_q)!
		exp_from_diff(sdx, scx, mut dx)!
		exp_from_diff(sax, scx, mut ax_cx)!
		exp_from_diff(sdy, scy, mut dy)!
		mut t1 := Exp512{}
		mut t2 := Exp512{}
		mut sum := Exp512{}
		exp_mul_compressed(&cy_q, &dx, mut t1)!
		exp_mul_compressed(&ax_cx, &dy, mut t2)!
		exp_sum_compressed(&t1, &t2, mut sum)!
		return exp_sign(&sum)
	}
	// Non-vertical crossing with D = (b - a) x (d - c) > 0:
	// X - q = ((a.x - q) * D + (b.x - a.x) * N) / D
	// Y - q = ((a.y - q) * D + (b.y - a.y) * N) / D
	m := math.max(math.abs(q), math.max(math.max(math.max(math.abs(sa.ax), math.abs(sa.ay)),
		math.max(math.abs(sa.bx), math.abs(sa.by))), math.max(math.max(math.abs(sb.ax),
		math.abs(sb.ay)), math.max(math.abs(sb.bx), math.abs(sb.by)))))
	mut sh := 0
	if m > 1e80 || (m > 0.0 && m < 1.0) {
		_, e := math.frexp(m)
		sh = -e
	}
	sax := sweep_scale_exact(sa.ax, sh)!
	say := sweep_scale_exact(sa.ay, sh)!
	sbx := sweep_scale_exact(sa.bx, sh)!
	sby := sweep_scale_exact(sa.by, sh)!
	scx := sweep_scale_exact(sb.ax, sh)!
	scy := sweep_scale_exact(sb.ay, sh)!
	sdx := sweep_scale_exact(sb.bx, sh)!
	sdy := sweep_scale_exact(sb.by, sh)!
	sq := sweep_scale_exact(q, sh)!

	mut d_exp := Exp512{}
	mut n_exp := Exp512{}
	exp_vec_cross(sax, say, sbx, sby, scx, scy, sdx, sdy, mut d_exp)!
	exp_vec_cross(sax, say, scx, scy, scx, scy, sdx, sdy, mut n_exp)!
	mut a_q := Exp512{}
	mut r_c := Exp512{}
	if is_y {
		exp_from_diff(say, sq, mut a_q)!
		exp_from_diff(sby, say, mut r_c)!
	} else {
		exp_from_diff(sax, sq, mut a_q)!
		exp_from_diff(sbx, sax, mut r_c)!
	}
	mut t1 := Exp512{}
	mut t2 := Exp512{}
	mut sum := Exp512{}
	exp_mul_compressed(&a_q, &d_exp, mut t1)!
	exp_mul_compressed(&r_c, &n_exp, mut t2)!
	exp_sum_compressed(&t1, &t2, mut sum)!
	return exp_sign(&sum)
}

// Compute compressed exact numerator and positive denominator of X (or Y) for crossing event ev,
// shifted by origin_ref and scaled by 2^sh: (coord - origin_ref) = num / den with den > 0.
fn bo_crossing_rational_shifted(segs []SweepSeg, ev BoEvent, origin_ref f64, sh int, is_y bool, mut num Exp512, mut den Exp512) ! {
	sa := segs[ev.s1]
	sb := segs[ev.s2]
	if sa.is_vert {
		if !is_y {
			sax := sweep_scale_exact(sa.ax, sh)!
			sr := sweep_scale_exact(origin_ref, sh)!
			exp_from_diff(sax, sr, mut num)!
			den.len = 0
			exp_push(mut den, 1.0)!
			return
		}
		if sb.ay == sb.by {
			scy := sweep_scale_exact(sb.ay, sh)!
			sr := sweep_scale_exact(origin_ref, sh)!
			exp_from_diff(scy, sr, mut num)!
			den.len = 0
			exp_push(mut den, 1.0)!
			return
		}
		sax := sweep_scale_exact(sa.ax, sh)!
		scx := sweep_scale_exact(sb.ax, sh)!
		scy := sweep_scale_exact(sb.ay, sh)!
		sdx := sweep_scale_exact(sb.bx, sh)!
		sdy := sweep_scale_exact(sb.by, sh)!
		sr := sweep_scale_exact(origin_ref, sh)!
		exp_from_diff(sdx, scx, mut den)!
		mut cy_r := Exp512{}
		mut ax_cx := Exp512{}
		mut dy := Exp512{}
		exp_from_diff(scy, sr, mut cy_r)!
		exp_from_diff(sax, scx, mut ax_cx)!
		exp_from_diff(sdy, scy, mut dy)!
		mut t1 := Exp512{}
		mut t2 := Exp512{}
		exp_mul_compressed(&cy_r, &den, mut t1)!
		exp_mul_compressed(&ax_cx, &dy, mut t2)!
		exp_sum_compressed(&t1, &t2, mut num)!
		return
	}
	sax := sweep_scale_exact(sa.ax, sh)!
	say := sweep_scale_exact(sa.ay, sh)!
	sbx := sweep_scale_exact(sa.bx, sh)!
	sby := sweep_scale_exact(sa.by, sh)!
	scx := sweep_scale_exact(sb.ax, sh)!
	scy := sweep_scale_exact(sb.ay, sh)!
	sdx := sweep_scale_exact(sb.bx, sh)!
	sdy := sweep_scale_exact(sb.by, sh)!
	sr := sweep_scale_exact(origin_ref, sh)!
	mut n_exp := Exp512{}
	exp_vec_cross(sax, say, sbx, sby, scx, scy, sdx, sdy, mut den)!
	exp_vec_cross(sax, say, scx, scy, scx, scy, sdx, sdy, mut n_exp)!
	mut a_r := Exp512{}
	mut r_c := Exp512{}
	if is_y {
		exp_from_diff(say, sr, mut a_r)!
		exp_from_diff(sby, say, mut r_c)!
	} else {
		exp_from_diff(sax, sr, mut a_r)!
		exp_from_diff(sbx, sax, mut r_c)!
	}
	mut t1 := Exp512{}
	mut t2 := Exp512{}
	exp_mul_compressed(&a_r, &den, mut t1)!
	exp_mul_compressed(&r_c, &n_exp, mut t2)!
	exp_sum_compressed(&t1, &t2, mut num)!
}

fn bo_exact_cmp_crossings_axis(segs []SweepSeg, e1 BoEvent, e2 BoEvent, is_y bool) !int {
	if e1.s1 == e2.s1 && e1.s2 == e2.s2 {
		return 0
	}
	sa1 := segs[e1.s1]
	sb1 := segs[e1.s2]
	sa2 := segs[e2.s1]
	sb2 := segs[e2.s2]
	if !is_y && sa1.is_vert && sa2.is_vert {
		return if sa1.ax < sa2.ax {
			-1
		} else if sa1.ax > sa2.ax {
			1
		} else {
			0
		}
	}
	m1 := math.max(math.max(math.max(math.abs(sa1.ax), math.abs(sa1.ay)),
		math.max(math.abs(sa1.bx), math.abs(sa1.by))), math.max(math.max(math.abs(sb1.ax),
		math.abs(sb1.ay)), math.max(math.abs(sb1.bx), math.abs(sb1.by))))
	m2 := math.max(math.max(math.max(math.abs(sa2.ax), math.abs(sa2.ay)),
		math.max(math.abs(sa2.bx), math.abs(sa2.by))), math.max(math.max(math.abs(sb2.ax),
		math.abs(sb2.ay)), math.max(math.abs(sb2.bx), math.abs(sb2.by))))
	m := math.max(m1, m2)
	mut sh := 0
	if m > 1e50 || (m > 0.0 && m < 1.0) {
		_, e := math.frexp(m)
		sh = -e
	}
	origin_ref := if is_y { sa1.ay } else { sa1.ax }
	mut num1 := Exp512{}
	mut den1 := Exp512{}
	mut num2 := Exp512{}
	mut den2 := Exp512{}
	bo_crossing_rational_shifted(segs, e1, origin_ref, sh, is_y, mut num1, mut den1)!
	bo_crossing_rational_shifted(segs, e2, origin_ref, sh, is_y, mut num2, mut den2)!
	mut lhs := Exp512{}
	mut rhs := Exp512{}
	mut diff := Exp512{}
	exp_mul_compressed(&num1, &den2, mut lhs)!
	exp_mul_compressed(&num2, &den1, mut rhs)!
	exp_sub_compressed(&lhs, &rhs, mut diff)!
	return exp_sign(&diff)
}

// Exact lexicographical (x, y) comparison between two BoEvent points.
// Returns -1 if e1 < e2, 0 if e1 == e2 (identical geometric point), +1 if e1 > e2.
fn bo_cmp_event_point(segs []SweepSeg, e1 BoEvent, e2 BoEvent) !int {
	if !e1.is_crossing && !e2.is_crossing {
		if e1.px != e2.px {
			return if e1.px < e2.px { -1 } else { 1 }
		}
		if e1.py != e2.py {
			return if e1.py < e2.py { -1 } else { 1 }
		}
		return 0
	}
	// Stage-A X filter (require strictly safe non-subnormal tolerance when crossing is approximate)
	tol_x := e1.err_x + e2.err_x
	if math.is_finite(tol_x) && (tol_x > 1e-280 || (e1.err_x == 0.0 && e2.err_x == 0.0)) {
		dx := e1.px - e2.px
		if math.is_finite(dx) {
			if dx < -tol_x {
				return -1
			}
			if dx > tol_x {
				return 1
			}
		}
	}
	// Exact X comparison
	mut cx := 0
	if e1.is_crossing && !e2.is_crossing {
		cx = bo_exact_cmp_crossing_coord(segs, e1, e2.px, false)!
	} else if !e1.is_crossing && e2.is_crossing {
		cx = -bo_exact_cmp_crossing_coord(segs, e2, e1.px, false)!
	} else {
		cx = bo_exact_cmp_crossings_axis(segs, e1, e2, false)!
	}
	if cx != 0 {
		return cx
	}
	// Stage-A Y filter
	tol_y := e1.err_y + e2.err_y
	if math.is_finite(tol_y) && (tol_y > 1e-280 || (e1.err_y == 0.0 && e2.err_y == 0.0)) {
		dy := e1.py - e2.py
		if math.is_finite(dy) {
			if dy < -tol_y {
				return -1
			}
			if dy > tol_y {
				return 1
			}
		}
	}
	// Exact Y comparison
	if e1.is_crossing && !e2.is_crossing {
		return bo_exact_cmp_crossing_coord(segs, e1, e2.py, true)
	}
	if !e1.is_crossing && e2.is_crossing {
		c := bo_exact_cmp_crossing_coord(segs, e2, e1.py, true)!
		return -c
	}
	return bo_exact_cmp_crossings_axis(segs, e1, e2, true)
}

// Compare active segment seg_id against event point ev.
// Returns -1 if segment is strictly below ev, 0 if segment contains ev, +1 if segment is strictly above ev.
fn bo_cmp_seg_at_event(segs []SweepSeg, seg_id int, ev BoEvent) !int {
	s := segs[seg_id]
	if s.is_vert {
		// An active vertical segment is guaranteed to lie at x == ev.x and cover ev.y.
		// Still double-check exact coordinates for total safety.
		if !ev.is_crossing {
			if s.ax < ev.px {
				return -1
			}
			if s.ax > ev.px {
				return 1
			}
			if ev.py < s.ay {
				return 1
			}
			if ev.py > s.by {
				return -1
			}
			return 0
		}
		return 0
	}
	if !ev.is_crossing {
		return sh_cmp_seg_point(s, ev.px, ev.py)
	}
	if seg_id == ev.s1 || seg_id == ev.s2 {
		return 0
	}
	// Stage-A filter using certified f64 error bounds of ev; guard against subnormal underflow
	// (coordinates below 1e-130 or above 1e130 fall through directly to normalized exact Exp512).
	if math.is_finite(ev.err_x) && math.is_finite(ev.err_y)
		&& (ev.err_x > 1e-280 || ev.err_x == 0.0) && (ev.err_y > 1e-280 || ev.err_y == 0.0) {
		mag_s := math.max(math.max(math.abs(s.ax), math.abs(s.ay)), math.max(math.abs(s.bx),
			math.abs(s.by)))
		mag_e := math.max(math.abs(ev.px), math.abs(ev.py))
		mag := math.max(mag_s, mag_e)
		if mag > 1e-130 && mag < 1e130 {
			ex := s.bx - s.ax
			ey := s.by - s.ay
			dy_e := ev.py - s.ay
			dx_e := ev.px - s.ax
			if math.is_finite(ex) && math.is_finite(ey) && math.is_finite(dy_e)
				&& math.is_finite(dx_e) {
				p1 := ex * dy_e
				p2 := ey * dx_e
				val := p1 - p2
				err_ev := math.abs(ex) * ev.err_y + math.abs(ey) * ev.err_x
				err_fp := 32.0 * 2.220446049250313e-16 * (math.abs(p1) + math.abs(p2) +
					math.abs(ex * ev.py) + math.abs(ex * s.ay) + math.abs(ey * ev.px) +
					math.abs(ey * s.ax))
				bound := err_ev + err_fp
				if math.is_finite(val) && math.is_finite(bound) && bound > 1e-280 {
					if val > bound {
						// ev is above s -> s is below ev
						return -1
					}
					if val < -bound {
						// ev is below s -> s is above ev
						return 1
					}
				}
			}
		}
	}
	// Exact fallback:
	// Sign of (f - e) x (E - e) = C1 * D + C2 * N_t (positive => E above s => return -1)
	sa := segs[ev.s1]
	sb := segs[ev.s2]
	if sa.is_vert && sb.ay == sb.by {
		return sh_cmp_seg_point(s, sa.ax, sb.ay)
	}
	m1 := math.max(math.max(math.abs(s.ax), math.abs(s.ay)), math.max(math.abs(s.bx),
		math.abs(s.by)))
	m2 := math.max(math.max(math.max(math.abs(sa.ax), math.abs(sa.ay)),
		math.max(math.abs(sa.bx), math.abs(sa.by))), math.max(math.max(math.abs(sb.ax),
		math.abs(sb.ay)), math.max(math.abs(sb.bx), math.abs(sb.by))))
	m := math.max(m1, m2)
	mut sh := 0
	if m > 1e65 || (m > 0.0 && m < 1.0) {
		_, e := math.frexp(m)
		sh = -e
	}
	ex := sweep_scale_exact(s.ax, sh)!
	ey := sweep_scale_exact(s.ay, sh)!
	fx := sweep_scale_exact(s.bx, sh)!
	fy := sweep_scale_exact(s.by, sh)!
	sax := sweep_scale_exact(sa.ax, sh)!
	say := sweep_scale_exact(sa.ay, sh)!
	sbx := sweep_scale_exact(sa.bx, sh)!
	sby := sweep_scale_exact(sa.by, sh)!
	scx := sweep_scale_exact(sb.ax, sh)!
	scy := sweep_scale_exact(sb.ay, sh)!
	sdx := sweep_scale_exact(sb.bx, sh)!
	sdy := sweep_scale_exact(sb.by, sh)!

	if sa.is_vert {
		// D' * ((f - e) x (E - e)) = (fx - ex)*((scy - ey)*(sdx - scx) + (sax - scx)*(sdy - scy)) - (fy - ey)*(sax - ex)*(sdx - scx)
		mut fex := Exp512{}
		mut fey := Exp512{}
		mut dx := Exp512{}
		mut dy := Exp512{}
		mut cy_ey := Exp512{}
		mut ax_cx := Exp512{}
		mut ax_ex := Exp512{}
		exp_from_diff(fx, ex, mut fex)!
		exp_from_diff(fy, ey, mut fey)!
		exp_from_diff(sdx, scx, mut dx)!
		exp_from_diff(sdy, scy, mut dy)!
		exp_from_diff(scy, ey, mut cy_ey)!
		exp_from_diff(sax, scx, mut ax_cx)!
		exp_from_diff(sax, ex, mut ax_ex)!
		mut p1 := Exp512{}
		mut p2 := Exp512{}
		mut y_num := Exp512{}
		exp_mul_compressed(&cy_ey, &dx, mut p1)!
		exp_mul_compressed(&ax_cx, &dy, mut p2)!
		exp_sum_compressed(&p1, &p2, mut y_num)!
		mut lhs := Exp512{}
		mut rhs1 := Exp512{}
		mut rhs := Exp512{}
		mut total := Exp512{}
		exp_mul_compressed(&fex, &y_num, mut lhs)!
		exp_mul_compressed(&fey, &ax_ex, mut rhs1)!
		exp_mul_compressed(&rhs1, &dx, mut rhs)!
		exp_sub_compressed(&lhs, &rhs, mut total)!
		sgn := exp_sign(&total)
		return -sgn
	}

	mut c1 := Exp512{}
	mut d_exp := Exp512{}
	mut c2 := Exp512{}
	mut n_exp := Exp512{}
	exp_vec_cross(ex, ey, fx, fy, ex, ey, sax, say, mut c1)!
	exp_vec_cross(sax, say, sbx, sby, scx, scy, sdx, sdy, mut d_exp)!
	exp_vec_cross(ex, ey, fx, fy, sax, say, sbx, sby, mut c2)!
	exp_vec_cross(sax, say, scx, scy, scx, scy, sdx, sdy, mut n_exp)!
	mut t1 := Exp512{}
	mut t2 := Exp512{}
	mut sum := Exp512{}
	exp_mul_compressed(&c1, &d_exp, mut t1)!
	exp_mul_compressed(&c2, &n_exp, mut t2)!
	exp_sum_compressed(&t1, &t2, mut sum)!
	sgn := exp_sign(&sum)
	return -sgn
}

// ============================================================================
// Growable Binary Min-Heap for Bentley-Ottmann Events (0-leak under -gc none)
// ============================================================================

struct BoHeap {
mut:
	data []BoEvent
	len  int
}

fn new_bo_heap(init_cap int) BoHeap {
	cap := if init_cap < 16 { 16 } else { init_cap }
	return BoHeap{
		data: []BoEvent{len: cap}
		len:  0
	}
}

fn (mut h BoHeap) destroy() {
	if h.data.cap > 0 {
		unsafe { h.data.free() }
	}
	h.len = 0
}

fn (mut h BoHeap) push(segs []SweepSeg, ev BoEvent) ! {
	if h.len >= h.data.len {
		next_u64 := memory.checked_mul_u64(u64(h.data.len), 2)!
		if next_u64 > u64(2147483647) {
			return errors.new_literal(err_overflow, .invalid_input, 'sweep event heap capacity overflow')
		}
		new_cap := int(next_u64)
		mut nd := []BoEvent{len: new_cap}
		for i := 0; i < h.len; i++ {
			nd[i] = h.data[i]
		}
		unsafe {
			h.data.free()
			h.data = nd
		}
	}
	mut idx := h.len
	h.data[idx] = ev
	h.len++
	for idx > 0 {
		parent := (idx - 1) / 2
		if bo_cmp_event_point(segs, h.data[idx], h.data[parent])! >= 0 {
			break
		}
		h.data[parent], h.data[idx] = h.data[idx], h.data[parent]
		idx = parent
	}
}

fn (mut h BoHeap) pop(segs []SweepSeg) !BoEvent {
	top := h.data[0]
	h.len--
	if h.len > 0 {
		h.data[0] = h.data[h.len]
		mut idx := 0
		half := h.len / 2
		for idx < half {
			left := idx * 2 + 1
			right := left + 1
			mut best := left
			if right < h.len && bo_cmp_event_point(segs, h.data[right], h.data[left])! < 0 {
				best = right
			}
			if bo_cmp_event_point(segs, h.data[best], h.data[idx])! >= 0 {
				break
			}
			h.data[idx], h.data[best] = h.data[best], h.data[idx]
			idx = best
		}
	}
	return top
}

// ============================================================================
// Growable Int List & Pair Buffer (0-leak under -gc none)
// ============================================================================

struct IntBuf {
mut:
	data []int
	len  int
}

fn new_int_buf(init_cap int) IntBuf {
	cap := if init_cap < 16 { 16 } else { init_cap }
	return IntBuf{
		data: []int{len: cap}
		len:  0
	}
}

fn (mut b IntBuf) push(v int) ! {
	if b.len >= b.data.len {
		next_u64 := memory.checked_mul_u64(u64(b.data.len), 2)!
		if next_u64 > u64(2147483647) {
			return errors.new_literal(err_overflow, .invalid_input, 'sweep int buffer capacity overflow')
		}
		new_cap := int(next_u64)
		mut nd := []int{len: new_cap}
		for i := 0; i < b.len; i++ {
			nd[i] = b.data[i]
		}
		unsafe {
			b.data.free()
			b.data = nd
		}
	}
	b.data[b.len] = v
	b.len++
}

fn (mut b IntBuf) destroy() {
	if b.data.cap > 0 {
		unsafe { b.data.free() }
	}
	b.len = 0
}

struct PairKey {
	a int
	b int
}

struct PairBuf {
mut:
	data []PairKey
	len  int
}

fn new_pair_buf(init_cap int) PairBuf {
	cap := if init_cap < 16 { 16 } else { init_cap }
	return PairBuf{
		data: []PairKey{len: cap}
		len:  0
	}
}

fn (mut b PairBuf) push(i int, j int) ! {
	a := if i < j { i } else { j }
	c := if i < j { j } else { i }
	if b.len >= b.data.len {
		next_u64 := memory.checked_mul_u64(u64(b.data.len), 2)!
		if next_u64 > u64(2147483647) {
			return errors.new_literal(err_overflow, .invalid_input, 'sweep pair buffer capacity overflow')
		}
		new_cap := int(next_u64)
		mut nd := []PairKey{len: new_cap}
		for k := 0; k < b.len; k++ {
			nd[k] = b.data[k]
		}
		unsafe {
			b.data.free()
			b.data = nd
		}
	}
	b.data[b.len] = PairKey{
		a: a
		b: c
	}
	b.len++
}

fn (mut b PairBuf) destroy() {
	if b.data.cap > 0 {
		unsafe { b.data.free() }
	}
	b.len = 0
}

@[inline]
fn pair_less(x PairKey, y PairKey) bool {
	return x.a < y.a || (x.a == y.a && x.b < y.b)
}

fn sort_and_dedup_pairs(mut pb PairBuf) {
	n := pb.len
	if n <= 1 {
		return
	}
	half_n := n / 2
	for i := half_n - 1; i >= 0; i-- {
		mut root := i
		for root < half_n {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < n && pair_less(pb.data[left], pb.data[right]) {
				largest = right
			}
			if !pair_less(pb.data[root], pb.data[largest]) {
				break
			}
			pb.data[root], pb.data[largest] = pb.data[largest], pb.data[root]
			root = largest
		}
	}
	for end := n - 1; end > 0; end-- {
		pb.data[0], pb.data[end] = pb.data[end], pb.data[0]
		mut root := 0
		half_e := end / 2
		for root < half_e {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < end && pair_less(pb.data[left], pb.data[right]) {
				largest = right
			}
			if !pair_less(pb.data[root], pb.data[largest]) {
				break
			}
			pb.data[root], pb.data[largest] = pb.data[largest], pb.data[root]
			root = largest
		}
	}
	mut w := 1
	for i := 1; i < n; i++ {
		if pb.data[i].a != pb.data[w - 1].a || pb.data[i].b != pb.data[w - 1].b {
			pb.data[w] = pb.data[i]
			w++
		}
	}
	pb.len = w
}

// Sort segment IDs passing through ev by ascending slope (then seg_id) for right-of-ev ordering.
fn bo_sort_by_slope(segs []SweepSeg, mut ids IntBuf) ! {
	n := ids.len
	if n <= 1 {
		return
	}
	for i := 1; i < n; i++ {
		key := ids.data[i]
		mut j := i - 1
		for j >= 0 {
			sc := sweep_cmp_slope(segs[key], segs[ids.data[j]])!
			if sc > 0 || (sc == 0 && key > ids.data[j]) {
				break
			}
			ids.data[j + 1] = ids.data[j]
			j--
		}
		ids.data[j + 1] = key
	}
}

// Insert segment id into status tree at event ev (just to the right of ev, so tie-broken by slope then id).
fn bo_insert_seg(mut t StatusTree, segs []SweepSeg, id int, ev BoEvent) ! {
	t.nodes[id] = AvlNode{
		parent: -1
		left:   -1
		right:  -1
		height: 1
		active: true
	}
	if t.root < 0 {
		t.root = id
		return
	}
	mut cur := t.root
	mut parent := -1
	mut go_left := false
	for cur >= 0 {
		parent = cur
		c := bo_cmp_seg_at_event(segs, cur, ev)!
		if c == 0 {
			sc := sweep_cmp_slope(segs[id], segs[cur])!
			go_left = sc < 0 || (sc == 0 && id < cur)
		} else {
			// c > 0 means cur is above ev -> id goes left; c < 0 means cur is below ev -> id goes right
			go_left = c > 0
		}
		cur = if go_left { t.nodes[cur].left } else { t.nodes[cur].right }
	}
	t.nodes[id].parent = parent
	if go_left {
		t.nodes[parent].left = id
	} else {
		t.nodes[parent].right = id
	}
	t.rebalance_up(parent)
}

fn bo_find_new_event(segs []SweepSeg, a int, b int, cur_ev BoEvent, mut heap BoHeap) ! {
	if a < 0 || b < 0 || a == b {
		return
	}
	if segs_proper_crossing_raw(segs[a], segs[b])! == 0 {
		return
	}
	ev := make_crossing_event(segs, a, b)!
	if bo_cmp_event_point(segs, ev, cur_ev)! > 0 {
		heap.push(segs, ev)!
	}
}

// Collect all unique intersecting segment pairs (idx_a < idx_b) via exact Bentley-Ottmann sweep.
fn bentley_ottmann_pairs(segs []SweepSeg, mut out PairBuf) ! {
	n := segs.len
	if n < 2 {
		return
	}
	heap_cap_u64 := memory.checked_mul_u64(u64(n), 4)!
	if heap_cap_u64 > u64(2147483647) {
		return errors.new_literal(err_overflow, .invalid_input, 'sweep event heap capacity overflow')
	}
	mut heap := new_bo_heap(int(heap_cap_u64))
	defer {
		heap.destroy()
	}
	for i := 0; i < n; i++ {
		heap.push(segs, BoEvent{
			is_crossing: false
			px:          segs[i].ax
			py:          segs[i].ay
			s1:          i
			s2:          1
		})!
		heap.push(segs, BoEvent{
			is_crossing: false
			px:          segs[i].bx
			py:          segs[i].by
			s1:          i
			s2:          0
		})!
	}

	mut tree := new_status_tree(n)
	defer {
		tree.destroy()
	}
	mut u_list := new_int_buf(16)
	mut l_list := new_int_buf(16)
	mut c_list := new_int_buf(16)
	mut lc_list := new_int_buf(16)
	mut reinsert := new_int_buf(16)
	defer {
		u_list.destroy()
		l_list.destroy()
		c_list.destroy()
		lc_list.destroy()
		reinsert.destroy()
	}

	// Track which segments start or end at the current event point (u64 stamp never overflows)
	mut start_mark := memory.buffer[u64](n)!
	defer {
		start_mark.destroy()
	}
	mut end_mark := memory.buffer[u64](n)!
	defer {
		end_mark.destroy()
	}
	mut stamp := u64(0)

	for heap.len > 0 {
		mut ev := heap.pop(segs)!
		stamp++
		u_list.len = 0
		l_list.len = 0
		c_list.len = 0
		lc_list.len = 0
		reinsert.len = 0

		// Drain all coincident events at exact point ev; promote to exact endpoint if any coincides
		if !ev.is_crossing {
			if ev.s2 == 1 {
				u_list.push(ev.s1)!
				start_mark.set(ev.s1, stamp)!
			} else {
				end_mark.set(ev.s1, stamp)!
			}
		}
		for heap.len > 0 && bo_cmp_event_point(segs, heap.data[0], ev)! == 0 {
			ev2 := heap.pop(segs)!
			if !ev2.is_crossing {
				if ev.is_crossing {
					ev = ev2
				}
				if ev2.s2 == 1 {
					if start_mark.at(ev2.s1)! != stamp {
						u_list.push(ev2.s1)!
						start_mark.set(ev2.s1, stamp)!
					}
				} else {
					end_mark.set(ev2.s1, stamp)!
				}
			}
		}

		// Find lowest active segment >= ev in status tree
		mut cur := tree.root
		mut first_ge := -1
		mut last_lt := -1
		for cur >= 0 {
			c := bo_cmp_seg_at_event(segs, cur, ev)!
			if c >= 0 {
				first_ge = cur
				cur = tree.nodes[cur].left
			} else {
				last_lt = cur
				cur = tree.nodes[cur].right
			}
		}

		// Scan contiguous range of active segments containing ev (cmp == 0)
		mut left_neighbor := last_lt
		mut right_neighbor := first_ge
		mut scan := first_ge
		for scan >= 0 {
			c := bo_cmp_seg_at_event(segs, scan, ev)!
			if c != 0 {
				right_neighbor = scan
				break
			}
			nxt := tree.next_node(scan)
			if end_mark.at(scan)! == stamp {
				l_list.push(scan)!
			} else {
				c_list.push(scan)!
			}
			lc_list.push(scan)!
			scan = nxt
			right_neighbor = scan
		}

		// Report pairs without quadratic re-emission on nested collinear overlaps:
		// 1. Every pair involving at least one starting segment U(p) x (U(p) U L(p) U C(p))
		//    (guarantees every collinear touch and overlap is reported at max(left_a, left_b)).
		for i := 0; i < u_list.len; i++ {
			a_id := u_list.data[i]
			for j := i + 1; j < u_list.len; j++ {
				out.push(a_id, u_list.data[j])!
			}
			for j := 0; j < lc_list.len; j++ {
				out.push(a_id, lc_list.data[j])!
			}
		}
		// 2. Within L(p) U C(p), only non-collinear pairs (distinct slopes) have a unique
		//    meeting point at ev; same-slope collinear pairs in L(p) U C(p) already overlapped
		//    before ev and were reported at their leftmost overlap endpoint.
		if lc_list.len >= 2 {
			bo_sort_by_slope(segs, mut lc_list)!
			mut g_start := 0
			for g_start < lc_list.len {
				mut g_end := g_start + 1
				for g_end < lc_list.len
					&& sweep_cmp_slope(segs[lc_list.data[g_start]], segs[lc_list.data[g_end]])! == 0 {
					g_end++
				}
				if g_end < lc_list.len {
					for i := g_start; i < g_end; i++ {
						a_id := lc_list.data[i]
						for j := g_end; j < lc_list.len; j++ {
							out.push(a_id, lc_list.data[j])!
						}
					}
				}
				g_start = g_end
			}
		}

		// Remove L(p) U C(p) from status tree
		for i := 0; i < l_list.len; i++ {
			tree.remove_node(l_list.data[i])
		}
		for i := 0; i < c_list.len; i++ {
			tree.remove_node(c_list.data[i])
		}

		// Re-insert U(p) U C(p) sorted by slope at ev+
		for i := 0; i < u_list.len; i++ {
			reinsert.push(u_list.data[i])!
		}
		for i := 0; i < c_list.len; i++ {
			reinsert.push(c_list.data[i])!
		}

		if reinsert.len == 0 {
			bo_find_new_event(segs, left_neighbor, right_neighbor, ev, mut heap)!
		} else {
			bo_sort_by_slope(segs, mut reinsert)!
			for i := 0; i < reinsert.len; i++ {
				bo_insert_seg(mut tree, segs, reinsert.data[i], ev)!
			}
			s_min := reinsert.data[0]
			s_max := reinsert.data[reinsert.len - 1]
			bo_find_new_event(segs, left_neighbor, s_min, ev, mut heap)!
			bo_find_new_event(segs, s_max, right_neighbor, ev, mut heap)!
		}
	}
	sort_and_dedup_pairs(mut out)
}

// ============================================================================
// Public Sweep-Line Segment Intersection APIs
// ============================================================================

fn validate_segments_slice(segments []Segment2) ! {
	if segments.len == 0 {
		return
	}
	if !segments[0].is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized segment2')
	}
	u := segments[0].a.u
	validate_length_unit(u)!
	for i := 1; i < segments.len; i++ {
		if !segments[i].is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized segment2')
		}
		validate_same_length_unit(u, segments[i].a.u)!
	}
}

// has_segment_intersections reports whether any pair in segments intersects (proper crossing,
// endpoint/T-junction touching, or collinear overlap) using exact Shewchuk orient2d and an O(N log N)
// Shamos-Hoey sweep line. Fails closed on uninitialized segments, mismatched units, or predicate overflow.
pub fn has_segment_intersections(segments []Segment2) !bool {
	validate_segments_slice(segments)!
	n := segments.len
	if n < 2 {
		return false
	}
	if n <= 32 {
		for i := 0; i < n; i++ {
			sa := make_sweep_seg(segments[i], i)
			for j := i + 1; j < n; j++ {
				sb := make_sweep_seg(segments[j], j)
				if segs_intersect_raw(sa, sb)! != 0 {
					return true
				}
			}
		}
		return false
	}
	mut segs := []SweepSeg{len: n}
	defer {
		unsafe { segs.free() }
	}
	for i := 0; i < n; i++ {
		segs[i] = make_sweep_seg(segments[i], i)
	}
	hit := shamos_hoey_detect(segs, false)!
	return hit != 0
}

// count_segment_intersections returns the exact number of intersecting segment pairs (0 <= i < j < segments.len)
// using an exact Bentley-Ottmann sweep line backed by Shewchuk adaptive expansion predicates.
// Fails closed on uninitialized segments, mismatched units, or predicate overflow.
pub fn count_segment_intersections(segments []Segment2) !int {
	validate_segments_slice(segments)!
	n := segments.len
	if n < 2 {
		return 0
	}
	if n <= 24 {
		mut count := 0
		for i := 0; i < n; i++ {
			sa := make_sweep_seg(segments[i], i)
			for j := i + 1; j < n; j++ {
				sb := make_sweep_seg(segments[j], j)
				if segs_intersect_raw(sa, sb)! != 0 {
					count++
				}
			}
		}
		return count
	}
	mut segs := []SweepSeg{len: n}
	defer {
		unsafe { segs.free() }
	}
	for i := 0; i < n; i++ {
		segs[i] = make_sweep_seg(segments[i], i)
	}
	mut pairs := new_pair_buf(n)
	defer {
		pairs.destroy()
	}
	bentley_ottmann_pairs(segs, mut pairs)!
	return pairs.len
}

// find_segment_intersections_into writes all intersecting pairs (index_a < index_b) into dst[0..n]
// in canonical ascending (index_a, index_b) order, returning n.
// Uses an exact Bentley-Ottmann sweep line backed by Shewchuk adaptive predicates and computes exact
// SegmentIntersection classification for each reported pair.
// Fails atomically (leaving dst completely unchanged) on uninitialized segments, unit mismatch,
// predicate overflow, or dst.len < n (err_buffer_too_small).
pub fn find_segment_intersections_into(segments []Segment2, mut dst []SegmentPairIntersection) !int {
	validate_segments_slice(segments)!
	n := segments.len
	if n < 2 {
		return 0
	}
	mut pairs := new_pair_buf(n)
	defer {
		pairs.destroy()
	}
	if n <= 24 {
		for i := 0; i < n; i++ {
			sa := make_sweep_seg(segments[i], i)
			for j := i + 1; j < n; j++ {
				sb := make_sweep_seg(segments[j], j)
				if segs_intersect_raw(sa, sb)! != 0 {
					pairs.push(i, j)!
				}
			}
		}
	} else {
		// vlint:allow(mem-into-direct-alloc): The fallible sweep needs one normalized record per input; dst holds results, not sweep entries, and must stay untouched on failure.
		mut segs := []SweepSeg{len: n}
		defer {
			unsafe { segs.free() }
		}
		for i := 0; i < n; i++ {
			segs[i] = make_sweep_seg(segments[i], i)
		}
		bentley_ottmann_pairs(segs, mut pairs)!
	}
	if dst.len < pairs.len {
		return errors.new_literal(err_buffer_too_small, .invalid_input, 'find_segment_intersections_into dst buffer too small')
	}
	if pairs.len == 0 {
		return 0
	}
	mut staged := memory.buffer[SegmentPairIntersection](pairs.len)!
	defer {
		staged.destroy()
	}
	for k := 0; k < pairs.len; k++ {
		pk := pairs.data[k]
		inter := segment_intersection(segments[pk.a], segments[pk.b])!
		if inter.kind() == .disjoint {
			return errors.new_literal(err_invariant_violation, .internal, 'sweep reported disjoint segment pair')
		}
		staged.set(k, SegmentPairIntersection{
			idx_a: pk.a
			idx_b: pk.b
			inter: inter
			valid: true
		})!
	}
	for k := 0; k < pairs.len; k++ {
		dst[k] = staged.at(k)!
	}
	return pairs.len
}
