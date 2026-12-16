module geometry

import base.errors
import collections.spatial
import kernels.units
import math
import memory

// BulkLoadPolicy selects the bottom-up packing strategy used by bulk_load_rtree_with_policy[T].
// Zero value .unset fails closed.
pub enum BulkLoadPolicy {
	unset
	morton
	str
}

// RTreeConfig configures a bounded 2D RTree[T].
// Requires a valid linear length unit, max_entries >= 4, and max_items >= 1.
pub struct RTreeConfig {
pub:
	unit        units.Unit
	max_entries int
	max_items   int
}

// validate checks valid length unit, max_entries in [4, 128], and max_items > 0.
pub fn (c RTreeConfig) validate() ! {
	validate_length_unit(c.unit)!
	if c.max_entries < 4 || c.max_entries > 128 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'rtree max_entries must be in 4..128')
	}
	if c.max_items <= 0 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'rtree max_items must be > 0')
	}
}

// RTreeItem is an input item for bulk_load_rtree[T].
pub struct RTreeItem[T] {
pub:
	bounds Bounds2
	item   T
}

// RTreeHit is a matching entry returned by RTree.query_into.
pub struct RTreeHit[T] {
pub:
	bounds Bounds2
	item   T
}

// NearestHit is a k-nearest-neighbor result returned by RTree.nearest_into in ascending distance order.
pub struct NearestHit[T] {
pub:
	distance f64
	bounds   Bounds2
	item     T
}

struct RTreeNode {
mut:
	bounds     Bounds2
	is_leaf    bool
	count      int
	slot_start int
}

struct RTreeSlot {
mut:
	bounds Bounds2
	child  int
}

// RTree is a single-owner 2D R-tree maintaining the strict invariant that every parent node MBR
// encloses all child MBRs and all leaves lie at uniform depth.
// Call destroy() idempotently under -gc none; zero value RTree[T]{} fails closed.
pub struct RTree[T] {
mut:
	cfg         RTreeConfig
	root        int = -1
	tree_height int
	item_len    int
	node_len    int
	node_cap    int
	items       memory.Buffer[RTreeHit[T]]
	nodes       memory.Buffer[RTreeNode]
	slots       memory.Buffer[RTreeSlot]
	initialized bool
}

fn bounds_area_raw(b Bounds2) f64 {
	w := b.max_xv - b.min_xv
	h := b.max_yv - b.min_yv
	if !math.is_finite(w) || !math.is_finite(h) {
		return math.inf(1)
	}
	a := w * h
	if !math.is_finite(a) {
		return math.inf(1)
	}
	return a
}

fn bounds_union_raw(a Bounds2, b Bounds2) Bounds2 {
	return Bounds2{
		min_xv: math.min(a.min_xv, b.min_xv)
		min_yv: math.min(a.min_yv, b.min_yv)
		max_xv: math.max(a.max_xv, b.max_xv)
		max_yv: math.max(a.max_yv, b.max_yv)
		u:      a.u
		valid:  true
	}
}

fn bounds_equal_raw(a Bounds2, b Bounds2) bool {
	return a.min_xv == b.min_xv && a.min_yv == b.min_yv && a.max_xv == b.max_xv
		&& a.max_yv == b.max_yv
}

fn (mut r RTree[T]) ensure_node_cap(needed int) ! {
	if needed <= r.node_cap {
		return
	}
	mut new_cap := if r.node_cap <= 0 { 16 } else { r.node_cap }
	for new_cap < needed {
		if new_cap > 1073741823 {
			new_cap = needed
			break
		}
		new_cap *= 2
	}
	slot_cap_u64 := memory.checked_mul_u64(u64(new_cap), u64(r.cfg.max_entries))!
	if slot_cap_u64 > 2147483647 {
		return errors.new_literal(err_overflow, .invalid_input, 'rtree slot capacity overflow')
	}
	slot_cap := int(slot_cap_u64)
	mut ok := false
	mut next_nodes := memory.buffer[RTreeNode](new_cap)!
	defer {
		if !ok {
			next_nodes.destroy()
		}
	}
	mut next_slots := memory.buffer[RTreeSlot](slot_cap)!
	defer {
		if !ok {
			next_slots.destroy()
		}
	}
	if r.node_len > 0 {
		n_src := r.nodes.view(0, r.node_len)!
		mut n_dst := next_nodes.mut_view(0, r.node_len)!
		n_src.copy_into(mut n_dst, .forbid_overlap)!
		used_slots := r.node_len * r.cfg.max_entries
		s_src := r.slots.view(0, used_slots)!
		mut s_dst := next_slots.mut_view(0, used_slots)!
		s_src.copy_into(mut s_dst, .forbid_overlap)!
	}
	ok = true
	r.nodes.destroy()
	r.slots.destroy()
	r.nodes = next_nodes
	r.slots = next_slots
	r.node_cap = new_cap
}

fn new_rtree_with_node_cap[T](cfg RTreeConfig, init_nodes int) !RTree[T] {
	cfg.validate()!
	node_cap := if init_nodes < 16 { 16 } else { init_nodes }
	slot_cap_u64 := memory.checked_mul_u64(u64(node_cap), u64(cfg.max_entries))!
	if slot_cap_u64 > 2147483647 {
		return errors.new_literal(err_overflow, .invalid_input, 'rtree slot capacity overflow')
	}
	mut ok := false
	mut items := memory.buffer[RTreeHit[T]](cfg.max_items)!
	defer {
		if !ok {
			items.destroy()
		}
	}
	mut nodes := memory.buffer[RTreeNode](node_cap)!
	defer {
		if !ok {
			nodes.destroy()
		}
	}
	mut slots := memory.buffer[RTreeSlot](int(slot_cap_u64))!
	defer {
		if !ok {
			slots.destroy()
		}
	}
	ok = true
	return RTree[T]{
		cfg:         cfg
		root:        -1
		tree_height: 0
		item_len:    0
		node_len:    0
		node_cap:    node_cap
		items:       items
		nodes:       nodes
		slots:       slots
		initialized: true
	}
}

// new_rtree constructs an empty validated RTree[T].
pub fn new_rtree[T](cfg RTreeConfig) !RTree[T] {
	init_nodes := math.max(16, math.min(cfg.max_items, 64))
	return new_rtree_with_node_cap[T](cfg, init_nodes)
}

struct MortonEntry {
	code     u64
	orig_idx int
}

fn morton_entry_less(a MortonEntry, b MortonEntry) bool {
	return a.code < b.code || (a.code == b.code && a.orig_idx < b.orig_idx)
}

fn sort_morton_entries(mut arr memory.Buffer[MortonEntry], n int) ! {
	mut gap := n / 2
	for gap > 0 {
		for i := gap; i < n; i++ {
			tmp := arr.at(i)!
			mut j := i
			for j >= gap {
				prev := arr.at(j - gap)!
				if !morton_entry_less(tmp, prev) {
					break
				}
				arr.set(j, prev)!
				j -= gap
			}
			arr.set(j, tmp)!
		}
		gap /= 2
	}
}

// bulk_load_rtree constructs a Morton-ordered bottom-up packed RTree[T] over items.
// Rejects invalid config, items.len > cfg.max_items, or unit/bounds errors without leaking.
pub fn bulk_load_rtree[T](cfg RTreeConfig, items []RTreeItem[T]) !RTree[T] {
	cfg.validate()!
	if items.len > cfg.max_items {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'bulk_load items exceed max_items')
	}
	if items.len == 0 {
		return new_rtree[T](cfg)
	}
	for it in items {
		if !it.bounds.is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized item bounds2')
		}
		validate_same_length_unit(cfg.unit, it.bounds.u)!
	}
	mut gx0 := items[0].bounds.min_xv
	mut gy0 := items[0].bounds.min_yv
	mut gx1 := items[0].bounds.max_xv
	mut gy1 := items[0].bounds.max_yv
	for i := 1; i < items.len; i++ {
		b := items[i].bounds
		if b.min_xv < gx0 {
			gx0 = b.min_xv
		}
		if b.min_yv < gy0 {
			gy0 = b.min_yv
		}
		if b.max_xv > gx1 {
			gx1 = b.max_xv
		}
		if b.max_yv > gy1 {
			gy1 = b.max_yv
		}
	}
	dx := gx1 - gx0
	dy := gy1 - gy0

	mut entries := memory.buffer[MortonEntry](items.len)!
	defer {
		entries.destroy()
	}
	for i := 0; i < items.len; i++ {
		b := items[i].bounds
		cx := 0.5 * (b.min_xv + b.max_xv)
		cy := 0.5 * (b.min_yv + b.max_yv)
		qx := if dx > 0.0 && math.is_finite(dx) {
			u32(math.max(0.0, math.min(65535.0, ((cx - gx0) / dx) * 65535.0)))
		} else {
			u32(0)
		}
		qy := if dy > 0.0 && math.is_finite(dy) {
			u32(math.max(0.0, math.min(65535.0, ((cy - gy0) / dy) * 65535.0)))
		} else {
			u32(0)
		}
		entries.set(i, MortonEntry{
			code:     spatial.morton2(qx, qy)
			orig_idx: i
		})!
	}
	sort_morton_entries(mut entries, items.len)!

	m := cfg.max_entries
	mut total_nodes := 0
	mut lvl_count := (items.len + m - 1) / m
	for {
		total_nodes += lvl_count
		if lvl_count == 1 {
			break
		}
		lvl_count = (lvl_count + m - 1) / m
	}

	mut rt := new_rtree_with_node_cap[T](cfg, total_nodes)!
	mut ok := false
	defer {
		if !ok {
			rt.destroy()
		}
	}
	for i := 0; i < items.len; i++ {
		rt.items.set(i, RTreeHit[T]{
			bounds: items[i].bounds
			item:   items[i].item
		})!
	}
	rt.item_len = items.len

	mut level_start := 0
	mut cur_count := items.len
	mut cur_node_idx := 0
	leaf_nodes := (items.len + m - 1) / m
	for ni := 0; ni < leaf_nodes; ni++ {
		start := ni * m
		end := math.min(start + m, cur_count)
		slot_start := cur_node_idx * m
		mut mbr := items[entries.at(start)!.orig_idx].bounds
		for k := start; k < end; k++ {
			idx := entries.at(k)!.orig_idx
			b := items[idx].bounds
			mbr = bounds_union_raw(mbr, b)
			rt.slots.set(slot_start + (k - start), RTreeSlot{
				bounds: b
				child:  idx
			})!
		}
		rt.nodes.set(cur_node_idx, RTreeNode{
			bounds:     mbr
			is_leaf:    true
			count:      end - start
			slot_start: slot_start
		})!
		cur_node_idx++
	}
	mut prev_start := level_start
	mut prev_count := leaf_nodes
	mut height := 1
	for prev_count > 1 {
		next_count := (prev_count + m - 1) / m
		next_start := cur_node_idx
		for ni := 0; ni < next_count; ni++ {
			start := prev_start + ni * m
			end := math.min(start + m, prev_start + prev_count)
			slot_start := cur_node_idx * m
			mut mbr := rt.nodes.at(start)!.bounds
			for k := start; k < end; k++ {
				cb := rt.nodes.at(k)!.bounds
				mbr = bounds_union_raw(mbr, cb)
				rt.slots.set(slot_start + (k - start), RTreeSlot{
					bounds: cb
					child:  k
				})!
			}
			rt.nodes.set(cur_node_idx, RTreeNode{
				bounds:     mbr
				is_leaf:    false
				count:      end - start
				slot_start: slot_start
			})!
			cur_node_idx++
		}
		prev_start = next_start
		prev_count = next_count
		height++
	}
	rt.root = prev_start
	rt.tree_height = height
	rt.node_len = cur_node_idx
	ok = true
	return rt
}

struct StrEntry {
	cx  f64
	cy  f64
	idx int
}

@[inline]
fn str_entry_less(a StrEntry, b StrEntry, by_y bool) bool {
	if by_y {
		return a.cy < b.cy || (a.cy == b.cy && (a.cx < b.cx || (a.cx == b.cx && a.idx < b.idx)))
	}
	return a.cx < b.cx || (a.cx == b.cx && (a.cy < b.cy || (a.cy == b.cy && a.idx < b.idx)))
}

fn str_insertion_sort(mut arr []StrEntry, lo int, hi int, by_y bool) {
	for i := lo + 1; i < hi; i++ {
		key := arr[i]
		mut j := i - 1
		for j >= lo && str_entry_less(key, arr[j], by_y) {
			arr[j + 1] = arr[j]
			j--
		}
		arr[j + 1] = key
	}
}

fn str_sift_down(mut arr []StrEntry, base int, count int, start int, by_y bool) {
	mut root := start
	half := count / 2
	for root < half {
		left := root * 2 + 1
		right := left + 1
		mut largest := left
		if right < count && str_entry_less(arr[base + left], arr[base + right], by_y) {
			largest = right
		}
		if !str_entry_less(arr[base + root], arr[base + largest], by_y) {
			break
		}
		tmp := arr[base + root]
		arr[base + root] = arr[base + largest]
		arr[base + largest] = tmp
		root = largest
	}
}

fn str_heapsort(mut arr []StrEntry, lo int, hi int, by_y bool) {
	count := hi - lo
	if count <= 1 {
		return
	}
	for i := count / 2 - 1; i >= 0; i-- {
		str_sift_down(mut arr, lo, count, i, by_y)
	}
	for end := count - 1; end > 0; end-- {
		tmp := arr[lo]
		arr[lo] = arr[lo + end]
		arr[lo + end] = tmp
		str_sift_down(mut arr, lo, end, 0, by_y)
	}
}

fn str_sort_range(mut arr []StrEntry, start int, end int, by_y bool) {
	n := end - start
	if n <= 16 {
		str_insertion_sort(mut arr, start, end, by_y)
		return
	}
	mut depth_limit := 0
	mut t := n
	for t > 1 {
		t >>= 1
		depth_limit += 2
	}
	mut lo_stack := [128]int{}
	mut hi_stack := [128]int{}
	mut d_stack := [128]int{}
	mut sp := 1
	lo_stack[0] = start
	hi_stack[0] = end
	d_stack[0] = depth_limit
	for sp > 0 {
		sp--
		lo := lo_stack[sp]
		hi := hi_stack[sp]
		d := d_stack[sp]
		len := hi - lo
		if len <= 16 {
			str_insertion_sort(mut arr, lo, hi, by_y)
			continue
		}
		if d <= 0 || sp + 2 >= 128 {
			str_heapsort(mut arr, lo, hi, by_y)
			continue
		}
		mid := lo + (len >> 1)
		last := hi - 1
		if str_entry_less(arr[mid], arr[lo], by_y) {
			arr[lo], arr[mid] = arr[mid], arr[lo]
		}
		if str_entry_less(arr[last], arr[lo], by_y) {
			arr[lo], arr[last] = arr[last], arr[lo]
		}
		if str_entry_less(arr[last], arr[mid], by_y) {
			arr[mid], arr[last] = arr[last], arr[mid]
		}
		pivot := arr[mid]
		mut i := lo
		mut j := last
		for {
			for str_entry_less(arr[i], pivot, by_y) {
				i++
			}
			for str_entry_less(pivot, arr[j], by_y) {
				j--
			}
			if i >= j {
				break
			}
			tmp := arr[i]
			arr[i] = arr[j]
			arr[j] = tmp
			i++
			j--
		}
		split := j + 1
		left_len := split - lo
		right_len := hi - split
		if left_len > right_len {
			if left_len > 1 {
				lo_stack[sp] = lo
				hi_stack[sp] = split
				d_stack[sp] = d - 1
				sp++
			}
			if right_len > 1 {
				lo_stack[sp] = split
				hi_stack[sp] = hi
				d_stack[sp] = d - 1
				sp++
			}
		} else {
			if right_len > 1 {
				lo_stack[sp] = split
				hi_stack[sp] = hi
				d_stack[sp] = d - 1
				sp++
			}
			if left_len > 1 {
				lo_stack[sp] = lo
				hi_stack[sp] = split
				d_stack[sp] = d - 1
				sp++
			}
		}
	}
}

fn str_slice_cap(num_nodes int, m int) int {
	mut s := int(math.ceil(math.sqrt(f64(num_nodes))))
	if s < 1 {
		s = 1
	}
	cap_u64 := u64(s) * u64(m)
	if cap_u64 > u64(2147483647) {
		return 2147483647
	}
	return int(cap_u64)
}

// bulk_load_rtree_with_policy constructs a bottom-up packed RTree[T] over items using the explicit BulkLoadPolicy
// (.morton for 16-bit Z-order packing identical to bulk_load_rtree, or .str for Sort-Tile-Recursive X-slice/Y-tile
// packing at every level). Preserves original insertion IDs for deterministic nearest_into tie-breaking.
// Fails closed on .unset policy, invalid config, items.len > cfg.max_items, or unit/bounds errors without leaking.
pub fn bulk_load_rtree_with_policy[T](cfg RTreeConfig, items []RTreeItem[T], policy BulkLoadPolicy) !RTree[T] {
	if policy == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'rtree bulk_load policy must not be unset')
	}
	if policy == .morton {
		return bulk_load_rtree[T](cfg, items)
	}
	cfg.validate()!
	if items.len > cfg.max_items {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'bulk_load items exceed max_items')
	}
	if items.len == 0 {
		return new_rtree[T](cfg)
	}
	for it in items {
		if !it.bounds.is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized item bounds2')
		}
		validate_same_length_unit(cfg.unit, it.bounds.u)!
	}

	m := cfg.max_entries
	leaf_nodes := 1 + (items.len - 1) / m
	mut total_nodes_u64 := u64(0)
	mut lvl_count := leaf_nodes
	for {
		total_nodes_u64 = memory.checked_add_u64(total_nodes_u64, u64(lvl_count))!
		if total_nodes_u64 > u64(2147483647) {
			return errors.new_literal(err_overflow, .invalid_input, 'rtree node capacity overflow')
		}
		if lvl_count == 1 {
			break
		}
		lvl_count = 1 + (lvl_count - 1) / m
	}
	total_nodes := int(total_nodes_u64)
	slot_check := memory.checked_mul_u64(total_nodes_u64, u64(m))!
	if slot_check > u64(2147483647) {
		return errors.new_literal(err_overflow, .invalid_input, 'rtree slot capacity overflow')
	}

	mut cur_entries := []StrEntry{len: items.len}
	defer {
		unsafe { cur_entries.free() }
	}
	mut next_entries := []StrEntry{len: leaf_nodes}
	defer {
		unsafe { next_entries.free() }
	}
	for i := 0; i < items.len; i++ {
		b := items[i].bounds
		cur_entries[i] = StrEntry{
			cx:  0.5 * b.min_xv + 0.5 * b.max_xv
			cy:  0.5 * b.min_yv + 0.5 * b.max_yv
			idx: i
		}
	}

	mut rt := new_rtree_with_node_cap[T](cfg, total_nodes)!
	mut ok := false
	defer {
		if !ok {
			rt.destroy()
		}
	}
	for i := 0; i < items.len; i++ {
		rt.items.set(i, RTreeHit[T]{
			bounds: items[i].bounds
			item:   items[i].item
		})!
	}
	rt.item_len = items.len

	mut cur_node_idx := 0
	if leaf_nodes > 1 {
		str_sort_range(mut cur_entries, 0, items.len, false)
		slice_cap := str_slice_cap(leaf_nodes, m)
		mut s_start := 0
		for s_start < items.len {
			rem := items.len - s_start
			s_end := if slice_cap < rem { s_start + slice_cap } else { items.len }
			str_sort_range(mut cur_entries, s_start, s_end, true)
			s_start = s_end
		}
	}
	mut produced := 0
	for ni := 0; ni < leaf_nodes; ni++ {
		start := ni * m
		rem_i := items.len - start
		end := if m < rem_i { start + m } else { items.len }
		slot_start := cur_node_idx * m
		first_idx := cur_entries[start].idx
		mut mbr := items[first_idx].bounds
		for k := start; k < end; k++ {
			idx := cur_entries[k].idx
			b := items[idx].bounds
			mbr = bounds_union_raw(mbr, b)
			rt.slots.set(slot_start + (k - start), RTreeSlot{
				bounds: b
				child:  idx
			})!
		}
		rt.nodes.set(cur_node_idx, RTreeNode{
			bounds:     mbr
			is_leaf:    true
			count:      end - start
			slot_start: slot_start
		})!
		next_entries[produced] = StrEntry{
			cx:  0.5 * mbr.min_xv + 0.5 * mbr.max_xv
			cy:  0.5 * mbr.min_yv + 0.5 * mbr.max_yv
			idx: cur_node_idx
		}
		produced++
		cur_node_idx++
	}

	mut prev_count := produced
	mut height := 1
	for prev_count > 1 {
		next_count := 1 + (prev_count - 1) / m
		if next_count > 1 {
			str_sort_range(mut next_entries, 0, prev_count, false)
			slice_cap := str_slice_cap(next_count, m)
			mut s_start := 0
			for s_start < prev_count {
				rem := prev_count - s_start
				s_end := if slice_cap < rem { s_start + slice_cap } else { prev_count }
				str_sort_range(mut next_entries, s_start, s_end, true)
				s_start = s_end
			}
		}
		for i := 0; i < prev_count; i++ {
			cur_entries[i] = next_entries[i]
		}
		produced = 0
		for ni := 0; ni < next_count; ni++ {
			start := ni * m
			rem_p := prev_count - start
			end := if m < rem_p { start + m } else { prev_count }
			slot_start := cur_node_idx * m
			first_child := cur_entries[start].idx
			mut mbr := rt.nodes.at(first_child)!.bounds
			for k := start; k < end; k++ {
				child_idx := cur_entries[k].idx
				cb := rt.nodes.at(child_idx)!.bounds
				mbr = bounds_union_raw(mbr, cb)
				rt.slots.set(slot_start + (k - start), RTreeSlot{
					bounds: cb
					child:  child_idx
				})!
			}
			rt.nodes.set(cur_node_idx, RTreeNode{
				bounds:     mbr
				is_leaf:    false
				count:      end - start
				slot_start: slot_start
			})!
			next_entries[produced] = StrEntry{
				cx:  0.5 * mbr.min_xv + 0.5 * mbr.max_xv
				cy:  0.5 * mbr.min_yv + 0.5 * mbr.max_yv
				idx: cur_node_idx
			}
			produced++
			cur_node_idx++
		}
		prev_count = produced
		height++
	}

	rt.root = next_entries[0].idx
	rt.tree_height = height
	rt.node_len = cur_node_idx
	ok = true
	return rt
}

// is_valid reports whether r is initialized and not destroyed.
pub fn (r &RTree[T]) is_valid() bool {
	return r.initialized
}

// len returns the number of stored items (0 if invalid).
pub fn (r &RTree[T]) len() int {
	if !r.initialized {
		return 0
	}
	return r.item_len
}

// height returns the current tree height (0 when empty or invalid).
pub fn (r &RTree[T]) height() int {
	if !r.initialized {
		return 0
	}
	return r.tree_height
}

// unit returns the configured linear length Unit of r.
pub fn (r &RTree[T]) unit() units.Unit {
	return r.cfg.unit
}

fn (r &RTree[T]) choose_subtree_slot(node_idx int, b Bounds2) !int {
	node := r.nodes.at(node_idx)!
	mut best_slot := 0
	mut best_enlarge := math.inf(1)
	mut best_area := math.inf(1)
	for i := 0; i < node.count; i++ {
		sl := r.slots.at(node.slot_start + i)!
		cur_area := bounds_area_raw(sl.bounds)
		u_area := bounds_area_raw(bounds_union_raw(sl.bounds, b))
		enlarge := u_area - cur_area
		if enlarge < best_enlarge || (enlarge == best_enlarge && cur_area < best_area) {
			best_enlarge = enlarge
			best_area = cur_area
			best_slot = i
		}
	}
	return best_slot
}

fn (mut r RTree[T]) recompute_node_bounds(node_idx int) !Bounds2 {
	mut node := r.nodes.at(node_idx)!
	mut mbr := r.slots.at(node.slot_start)!.bounds
	for i := 1; i < node.count; i++ {
		mbr = bounds_union_raw(mbr, r.slots.at(node.slot_start + i)!.bounds)
	}
	node.bounds = mbr
	r.nodes.set(node_idx, node)!
	return mbr
}

fn (mut r RTree[T]) split_node(node_idx int, extra RTreeSlot) !int {
	node := r.nodes.at(node_idx)!
	m := r.cfg.max_entries
	total := m + 1
	mut buf := [129]RTreeSlot{}
	mut assigned := [129]bool{}
	for i := 0; i < m; i++ {
		buf[i] = r.slots.at(node.slot_start + i)!
	}
	buf[m] = extra

	mut seed1 := 0
	mut seed2 := 1
	mut worst_waste := -math.inf(1)
	for i := 0; i < total; i++ {
		ai := bounds_area_raw(buf[i].bounds)
		for j := i + 1; j < total; j++ {
			aj := bounds_area_raw(buf[j].bounds)
			au := bounds_area_raw(bounds_union_raw(buf[i].bounds, buf[j].bounds))
			waste := au - ai - aj
			if waste > worst_waste {
				worst_waste = waste
				seed1 = i
				seed2 = j
			}
		}
	}

	min_entries := math.max(2, m / 2)
	mut g1 := [129]RTreeSlot{}
	mut g2 := [129]RTreeSlot{}
	mut g1_len := 1
	mut g2_len := 1
	g1[0] = buf[seed1]
	g2[0] = buf[seed2]
	assigned[seed1] = true
	assigned[seed2] = true
	mut mbr1 := buf[seed1].bounds
	mut mbr2 := buf[seed2].bounds
	mut rem := total - 2

	for rem > 0 {
		if g1_len + rem == min_entries {
			for i := 0; i < total; i++ {
				if !assigned[i] {
					g1[g1_len] = buf[i]
					g1_len++
					mbr1 = bounds_union_raw(mbr1, buf[i].bounds)
					assigned[i] = true
					rem--
				}
			}
			break
		}
		if g2_len + rem == min_entries {
			for i := 0; i < total; i++ {
				if !assigned[i] {
					g2[g2_len] = buf[i]
					g2_len++
					mbr2 = bounds_union_raw(mbr2, buf[i].bounds)
					assigned[i] = true
					rem--
				}
			}
			break
		}
		a1 := bounds_area_raw(mbr1)
		a2 := bounds_area_raw(mbr2)
		mut pick := -1
		mut best_diff := -1.0
		mut pick_to_1 := true
		for i := 0; i < total; i++ {
			if assigned[i] {
				continue
			}
			d1 := bounds_area_raw(bounds_union_raw(mbr1, buf[i].bounds)) - a1
			d2 := bounds_area_raw(bounds_union_raw(mbr2, buf[i].bounds)) - a2
			diff := math.abs(d1 - d2)
			if diff > best_diff || pick == -1 {
				best_diff = diff
				pick = i
				if d1 < d2 {
					pick_to_1 = true
				} else if d2 < d1 {
					pick_to_1 = false
				} else if a1 < a2 {
					pick_to_1 = true
				} else if a2 < a1 {
					pick_to_1 = false
				} else {
					pick_to_1 = g1_len <= g2_len
				}
			}
		}
		assigned[pick] = true
		rem--
		if pick_to_1 {
			g1[g1_len] = buf[pick]
			g1_len++
			mbr1 = bounds_union_raw(mbr1, buf[pick].bounds)
		} else {
			g2[g2_len] = buf[pick]
			g2_len++
			mbr2 = bounds_union_raw(mbr2, buf[pick].bounds)
		}
	}

	for i := 0; i < g1_len; i++ {
		r.slots.set(node.slot_start + i, g1[i])!
	}
	r.nodes.set(node_idx, RTreeNode{
		bounds:     mbr1
		is_leaf:    node.is_leaf
		count:      g1_len
		slot_start: node.slot_start
	})!

	new_idx := r.node_len
	r.node_len++
	new_slot_start := new_idx * m
	for i := 0; i < g2_len; i++ {
		r.slots.set(new_slot_start + i, g2[i])!
	}
	r.nodes.set(new_idx, RTreeNode{
		bounds:     mbr2
		is_leaf:    node.is_leaf
		count:      g2_len
		slot_start: new_slot_start
	})!
	return new_idx
}

// insert inserts item with bounds into r atomically, splitting full nodes while preserving parent MBR containment.
pub fn (mut r RTree[T]) insert(bounds Bounds2, item T) ! {
	if !r.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rtree')
	}
	if !bounds.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(r.cfg.unit, bounds.u)!
	if r.item_len >= r.cfg.max_items {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'rtree max_items exceeded')
	}
	if r.tree_height >= 64 {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'rtree max depth exceeded')
	}
	r.ensure_node_cap(r.node_len + r.tree_height + 2)!

	item_idx := r.item_len
	r.items.set(item_idx, RTreeHit[T]{
		bounds: bounds
		item:   item
	})!
	r.item_len++

	if r.root == -1 {
		r.nodes.set(0, RTreeNode{
			bounds:     bounds
			is_leaf:    true
			count:      1
			slot_start: 0
		})!
		r.slots.set(0, RTreeSlot{
			bounds: bounds
			child:  item_idx
		})!
		r.root = 0
		r.tree_height = 1
		r.node_len = 1
		return
	}

	mut path_node := [64]int{}
	mut path_slot := [64]int{}
	mut depth := 0
	mut cur := r.root
	for {
		n := r.nodes.at(cur)!
		path_node[depth] = cur
		if n.is_leaf {
			break
		}
		si := r.choose_subtree_slot(cur, bounds)!
		path_slot[depth] = si
		cur = r.slots.at(n.slot_start + si)!.child
		depth++
	}

	mut split_child := -1
	mut add_slot := RTreeSlot{
		bounds: bounds
		child:  item_idx
	}
	mut has_add := true

	for level := depth; level >= 0; level-- {
		ni := path_node[level]
		mut n := r.nodes.at(ni)!
		if level < depth {
			si := path_slot[level]
			cb := r.nodes.at(r.slots.at(n.slot_start + si)!.child)!.bounds
			r.slots.set(n.slot_start + si, RTreeSlot{
				bounds: cb
				child:  r.slots.at(n.slot_start + si)!.child
			})!
		}
		if has_add {
			if n.count < r.cfg.max_entries {
				r.slots.set(n.slot_start + n.count, add_slot)!
				n.count++
				r.nodes.set(ni, n)!
				r.recompute_node_bounds(ni)!
				has_add = false
			} else {
				new_idx := r.split_node(ni, add_slot)!
				if level == 0 {
					split_child = new_idx
				} else {
					new_b := r.nodes.at(new_idx)!.bounds
					add_slot = RTreeSlot{
						bounds: new_b
						child:  new_idx
					}
				}
			}
		} else {
			r.recompute_node_bounds(ni)!
		}
	}

	if has_add && split_child >= 0 {
		old_root := r.root
		new_root := r.node_len
		r.node_len++
		slot_start := new_root * r.cfg.max_entries
		b0 := r.nodes.at(old_root)!.bounds
		b1 := r.nodes.at(split_child)!.bounds
		r.slots.set(slot_start, RTreeSlot{
			bounds: b0
			child:  old_root
		})!
		r.slots.set(slot_start + 1, RTreeSlot{
			bounds: b1
			child:  split_child
		})!
		r.nodes.set(new_root, RTreeNode{
			bounds:     bounds_union_raw(b0, b1)
			is_leaf:    false
			count:      2
			slot_start: slot_start
		})!
		r.root = new_root
		r.tree_height++
	}
}

fn (r &RTree[T]) count_query_with_stack(query Bounds2, mut stack memory.Buffer[int]) !int {
	mut sp := 0
	stack.set(sp, r.root)!
	sp++
	mut count := 0
	for sp > 0 {
		sp--
		ni := stack.at(sp)!
		node := r.nodes.at(ni)!
		if !node.bounds.intersects(query)! {
			continue
		}
		for i := 0; i < node.count; i++ {
			sl := r.slots.at(node.slot_start + i)!
			if !sl.bounds.intersects(query)! {
				continue
			}
			if node.is_leaf {
				count++
			} else {
				stack.set(sp, sl.child)!
				sp++
			}
		}
	}
	return count
}

fn (r &RTree[T]) write_query_with_stack(query Bounds2, mut stack memory.Buffer[int], mut dst []RTreeHit[T]) !int {
	mut sp := 0
	stack.set(sp, r.root)!
	sp++
	mut written := 0
	for sp > 0 {
		sp--
		ni := stack.at(sp)!
		node := r.nodes.at(ni)!
		if !node.bounds.intersects(query)! {
			continue
		}
		for i := 0; i < node.count; i++ {
			sl := r.slots.at(node.slot_start + i)!
			if !sl.bounds.intersects(query)! {
				continue
			}
			if node.is_leaf {
				dst[written] = r.items.at(sl.child)!
				written++
			} else {
				stack.set(sp, sl.child)!
				sp++
			}
		}
	}
	return written
}

// count_query returns the exact count of items intersecting query without writing to an output slice.
pub fn (r &RTree[T]) count_query(query Bounds2) !int {
	if !r.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rtree')
	}
	if !query.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(r.cfg.unit, query.u)!
	if r.root == -1 || r.item_len == 0 {
		return 0
	}
	stack_cap := r.tree_height * r.cfg.max_entries + 16
	mut stack := memory.buffer[int](stack_cap)!
	count := r.count_query_with_stack(query, mut stack) or {
		stack.destroy()
		return err
	}
	stack.destroy()
	return count
}

// query_into writes all items intersecting query into dst[0..n], returning n.
// Fails atomically (leaving dst unchanged) on invalid query, unit mismatch, or dst too small.
pub fn (r &RTree[T]) query_into(query Bounds2, mut dst []RTreeHit[T]) !int {
	count := r.count_query(query)!
	if dst.len < count {
		return errors.new_literal(err_buffer_too_small, .invalid_input, 'rtree query_into dst buffer too small')
	}
	if count == 0 {
		return 0
	}
	stack_cap := r.tree_height * r.cfg.max_entries + 16
	mut stack := memory.buffer[int](stack_cap)!
	written := r.write_query_with_stack(query, mut stack, mut dst) or {
		stack.destroy()
		return err
	}
	stack.destroy()
	return written
}

struct KnnHeapEntry {
	dist    f64
	is_item bool
	id      int
}

fn knn_less(a KnnHeapEntry, b KnnHeapEntry) bool {
	if a.dist != b.dist {
		return a.dist < b.dist
	}
	if a.is_item != b.is_item {
		return !a.is_item
	}
	return a.id < b.id
}

fn knn_heap_push(mut heap memory.Buffer[KnnHeapEntry], hlen_in int, entry KnnHeapEntry) !int {
	mut idx := hlen_in
	heap.set(idx, entry)!
	hlen := hlen_in + 1
	for idx > 0 {
		parent := (idx - 1) / 2
		p := heap.at(parent)!
		c := heap.at(idx)!
		if !knn_less(c, p) {
			break
		}
		heap.set(parent, c)!
		heap.set(idx, p)!
		idx = parent
	}
	return hlen
}

fn knn_heap_pop(mut heap memory.Buffer[KnnHeapEntry], hlen_in int) !(KnnHeapEntry, int) {
	top := heap.at(0)!
	hlen := hlen_in - 1
	if hlen > 0 {
		last := heap.at(hlen)!
		heap.set(0, last)!
		mut idx := 0
		for {
			left := idx * 2 + 1
			if left >= hlen {
				break
			}
			right := left + 1
			mut best := left
			if right < hlen && knn_less(heap.at(right)!, heap.at(left)!) {
				best = right
			}
			cur := heap.at(idx)!
			b_ent := heap.at(best)!
			if !knn_less(b_ent, cur) {
				break
			}
			heap.set(idx, b_ent)!
			heap.set(best, cur)!
			idx = best
		}
	}
	return top, hlen
}

fn knn_box_dist(b Bounds2, p Point2) f64 {
	q := b.distance_to_point(p) or {
		errors.destroy_error(err)
		return math.inf(1)
	}
	return q.value()
}

fn knn_node_lb(d f64) f64 {
	if d == 0.0 || !math.is_finite(d) {
		return d
	}
	return d * (1.0 - 1e-15)
}

// nearest_into writes up to min(k, r.len()) nearest items to point into dst[0..n], ordered by ascending
// f64 AABB distance (ties broken deterministically by ascending insertion ID).
// Fails atomically (leaving dst unchanged) on k <= 0, unit mismatch, overflow, or dst.len < min(k, r.len()).
pub fn (r &RTree[T]) nearest_into(point Point2, k int, mut dst []NearestHit[T]) !int {
	if !r.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rtree')
	}
	if !point.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized point2')
	}
	validate_same_length_unit(r.cfg.unit, point.u)!
	if k <= 0 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'rtree nearest_into k must be > 0')
	}
	need := if k < r.item_len { k } else { r.item_len }
	if dst.len < need {
		return errors.new_literal(err_buffer_too_small, .invalid_input, 'rtree nearest_into dst buffer too small')
	}
	if need == 0 || r.root == -1 {
		return 0
	}
	heap_cap := r.node_len + r.item_len + 16
	mut heap := memory.buffer[KnnHeapEntry](heap_cap)!
	defer {
		heap.destroy()
	}
	mut staged := memory.buffer[KnnHeapEntry](need)!
	defer {
		staged.destroy()
	}
	mut hlen := 0
	root_d := knn_box_dist(r.nodes.at(r.root)!.bounds, point)
	hlen = knn_heap_push(mut heap, hlen, KnnHeapEntry{
		dist:    knn_node_lb(root_d)
		is_item: false
		id:      r.root
	})!

	mut found := 0
	for hlen > 0 && found < need {
		cur, next_hlen := knn_heap_pop(mut heap, hlen)!
		hlen = next_hlen
		if cur.is_item {
			staged.set(found, cur)!
			found++
		} else {
			node := r.nodes.at(cur.id)!
			for i := 0; i < node.count; i++ {
				sl := r.slots.at(node.slot_start + i)!
				d := knn_box_dist(sl.bounds, point)
				entry_dist := if node.is_leaf { d } else { knn_node_lb(d) }
				hlen = knn_heap_push(mut heap, hlen, KnnHeapEntry{
					dist:    entry_dist
					is_item: node.is_leaf
					id:      sl.child
				})!
			}
		}
	}
	for i := 0; i < found; i++ {
		if !math.is_finite(staged.at(i)!.dist) {
			return errors.new_literal(err_overflow, .invalid_input, 'rtree nearest_into distance overflow')
		}
	}
	mut gap := found / 2
	for gap > 0 {
		for i := gap; i < found; i++ {
			tmp := staged.at(i)!
			mut j := i
			for j >= gap {
				prev := staged.at(j - gap)!
				if !(tmp.dist < prev.dist || (tmp.dist == prev.dist && tmp.id < prev.id)) {
					break
				}
				staged.set(j, prev)!
				j -= gap
			}
			staged.set(j, tmp)!
		}
		gap /= 2
	}
	for i := 0; i < found; i++ {
		ent := staged.at(i)!
		hit := r.items.at(ent.id)!
		dst[i] = NearestHit[T]{
			distance: ent.dist
			bounds:   hit.bounds
			item:     hit.item
		}
	}
	return found
}

struct VerifyFrame {
	node_idx int
	depth    int
}

fn (r &RTree[T]) verify_invariants_with_scratch(mut visited memory.Buffer[u64], mut seen_items memory.Buffer[u64], mut stack memory.Buffer[VerifyFrame]) ! {
	visited.fill(0)!
	seen_items.fill(0)!
	mut sp := 0
	stack.set(sp, VerifyFrame{
		node_idx: r.root
		depth:    0
	})!
	sp++
	mut seen_count := 0
	for sp > 0 {
		sp--
		fr := stack.at(sp)!
		if fr.node_idx < 0 || fr.node_idx >= r.node_len {
			return errors.new_literal(err_invariant_violation, .internal, 'rtree node index out of bounds')
		}
		w := fr.node_idx >> 6
		bit := u64(1) << u64(fr.node_idx & 63)
		cur := visited.at(w)!
		if (cur & bit) != 0 {
			return errors.new_literal(err_invariant_violation, .internal, 'rtree cycle detected')
		}
		visited.set(w, cur | bit)!
		node := r.nodes.at(fr.node_idx)!
		if node.count <= 0 || node.count > r.cfg.max_entries {
			return errors.new_literal(err_invariant_violation, .internal, 'rtree node count out of range')
		}
		if node.is_leaf && fr.depth != r.tree_height - 1 {
			return errors.new_literal(err_invariant_violation, .internal, 'rtree leaf depth mismatch')
		}
		if !node.is_leaf && fr.depth >= r.tree_height - 1 {
			return errors.new_literal(err_invariant_violation, .internal, 'rtree internal node depth mismatch')
		}
		for i := 0; i < node.count; i++ {
			sl := r.slots.at(node.slot_start + i)!
			if !node.bounds.contains_bounds(sl.bounds)! {
				return errors.new_literal(err_invariant_violation, .internal, 'rtree parent MBR does not contain child')
			}
			if node.is_leaf {
				if sl.child < 0 || sl.child >= r.item_len {
					return errors.new_literal(err_invariant_violation, .internal, 'rtree leaf item index out of range')
				}
				iw := sl.child >> 6
				ibit := u64(1) << u64(sl.child & 63)
				icur := seen_items.at(iw)!
				if (icur & ibit) != 0 {
					return errors.new_literal(err_invariant_violation, .internal, 'rtree duplicate item reference')
				}
				seen_items.set(iw, icur | ibit)!
				if !bounds_equal_raw(sl.bounds, r.items.at(sl.child)!.bounds) {
					return errors.new_literal(err_invariant_violation, .internal, 'rtree leaf slot bounds mismatch')
				}
				seen_count++
			} else {
				if sl.child < 0 || sl.child >= r.node_len {
					return errors.new_literal(err_invariant_violation, .internal, 'rtree child node index out of range')
				}
				if !bounds_equal_raw(sl.bounds, r.nodes.at(sl.child)!.bounds) {
					return errors.new_literal(err_invariant_violation, .internal, 'rtree child slot bounds mismatch')
				}
				stack.set(sp, VerifyFrame{
					node_idx: sl.child
					depth:    fr.depth + 1
				})!
				sp++
			}
		}
	}
	if seen_count != r.item_len {
		return errors.new_literal(err_invariant_violation, .internal, 'rtree item count mismatch')
	}
}

// verify_invariants audits the entire tree, verifying parent MBR containment, exact item count, item uniqueness, and uniform leaf depth.
pub fn (r &RTree[T]) verify_invariants() ! {
	if !r.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized rtree')
	}
	if r.item_len == 0 {
		if r.root != -1 || r.tree_height != 0 {
			return errors.new_literal(err_invariant_violation, .internal, 'empty rtree must have root=-1 and height=0')
		}
		return
	}
	if r.root < 0 || r.root >= r.node_len || r.tree_height <= 0 {
		return errors.new_literal(err_invariant_violation, .internal, 'invalid rtree root or height')
	}
	node_words := (r.node_len + 63) / 64
	item_words := (r.item_len + 63) / 64
	mut visited := memory.buffer[u64](node_words)!
	defer {
		visited.destroy()
	}
	mut seen_items := memory.buffer[u64](item_words)!
	defer {
		seen_items.destroy()
	}
	mut stack := memory.buffer[VerifyFrame](r.node_len + 16)!
	defer {
		stack.destroy()
	}
	r.verify_invariants_with_scratch(mut visited, mut seen_items, mut stack)!
}

// clear removes all items while retaining allocated backing buffers.
pub fn (mut r RTree[T]) clear() {
	if !r.initialized {
		return
	}
	r.root = -1
	r.tree_height = 0
	r.item_len = 0
	r.node_len = 0
}

// destroy releases all owned backing buffers idempotently under -gc none.
pub fn (mut r RTree[T]) destroy() {
	if !r.initialized {
		return
	}
	r.items.destroy()
	r.nodes.destroy()
	r.slots.destroy()
	r.root = -1
	r.tree_height = 0
	r.item_len = 0
	r.node_len = 0
	r.node_cap = 0
	r.initialized = false
}
