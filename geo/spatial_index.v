module geo

import base.errors
import collections.spatial as cspatial
import math
import memory

// IndexOrder selects the space-filling curve ordering used during SpatialIndex bulk loading.
// Zero value .unset fails closed.
pub enum IndexOrder {
	unset
	hilbert
	morton
}

// SpatialIndexConfig configures a CRS-checked, antimeridian-aware geographic SpatialIndex[T].
// Requires a valid geographic WGS 84 Crs, max_entries in 4..128, max_items > 0, and non-unset order.
pub struct SpatialIndexConfig {
pub:
	crs         Crs
	max_entries int
	max_items   int
	order       IndexOrder
}

// validate verifies geographic WGS 84 crs, fanout, capacity, and non-unset IndexOrder.
pub fn (c SpatialIndexConfig) validate() ! {
	if !c.crs.is_valid() || (c.crs.kind() != .crs84 && c.crs.kind() != .epsg4326) {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'spatial index requires geographic WGS 84 crs')
	}
	if c.max_entries < 4 || c.max_entries > 128 || c.max_items <= 0 || c.order == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'invalid geographic spatial index config')
	}
}

// SpatialIndexItem is an input entry for bulk_load_spatial_index[T].
pub struct SpatialIndexItem[T] {
pub:
	bounds GeoBounds
	item   T
}

// SpatialIndexHit is a deduplicated entry returned by SpatialIndex.query_into.
pub struct SpatialIndexHit[T] {
pub:
	bounds GeoBounds
	item   T
}

// GeoRadiusHit is a verified geodesic radius match returned by SpatialIndex.query_radius_into
// in ascending geodesic distance order (ties broken deterministically by ascending insertion ID).
pub struct GeoRadiusHit[T] {
pub:
	distance_m f64
	bounds     GeoBounds
	item       T
}

// hilbert2 maps 2D integer grid coordinates (x, y) in [0, 2^order) to a Hilbert curve index (order in 1..16).
pub fn hilbert2(x u32, y u32, order u8) !u64 {
	if order < 1 || order > 16 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'hilbert2 order must be in 1..16')
	}
	side := u32(1) << order
	if x >= side || y >= side {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'hilbert2 coordinates out of bounds')
	}
	mut px := x
	mut py := y
	mut d := u64(0)
	mut s := side >> 1
	for s > 0 {
		rx := if (px & s) != 0 { u32(1) } else { u32(0) }
		ry := if (py & s) != 0 { u32(1) } else { u32(0) }
		d += u64(s) * u64(s) * u64((3 * rx) ^ ry)
		if ry == 0 {
			if rx == 1 {
				px = side - 1 - px
				py = side - 1 - py
			}
			tmp := px
			px = py
			py = tmp
		}
		s >>= 1
	}
	return d
}

// unhilbert2 decodes a Hilbert curve index back into (x, y) in [0, 2^order) (order in 1..16).
pub fn unhilbert2(code u64, order u8) !(u32, u32) {
	if order < 1 || order > 16 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'unhilbert2 order must be in 1..16')
	}
	max_code := u64(1) << (2 * order)
	if code >= max_code {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'unhilbert2 code out of bounds')
	}
	side := u32(1) << order
	mut t := code
	mut x := u32(0)
	mut y := u32(0)
	mut s := u32(1)
	for s < side {
		rx := u32(1) & u32(t >> 1)
		ry := u32(1) & (u32(t) ^ rx)
		if ry == 0 {
			if rx == 1 {
				x = s - 1 - x
				y = s - 1 - y
			}
			tmp := x
			x = y
			y = tmp
		}
		x += s * rx
		y += s * ry
		t >>= 2
		s <<= 1
	}
	return x, y
}

struct GeoDegBox {
	min_lon f64
	min_lat f64
	max_lon f64
	max_lat f64
}

struct GeoRTreeNode {
mut:
	box        GeoDegBox
	is_leaf    bool
	count      int
	slot_start int
}

struct GeoRTreeSlot {
mut:
	box   GeoDegBox
	child int
}

// SpatialIndex is a single-owner geographic degree-domain R-tree index with strict CRS enforcement,
// Hilbert/Morton bulk-load ordering, pre-sized 2 * max_items physical capacity for transparent
// antimeridian splitting, and insertion-ID deduplication on immutable query_into.
// Call destroy() idempotently under -gc none.
pub struct SpatialIndex[T] {
mut:
	cfg           SpatialIndexConfig
	root          int = -1
	tree_height   int
	item_len      int
	wrapped_count int
	phys_cap      int
	node_len      int
	node_cap      int
	items         memory.Buffer[SpatialIndexHit[T]]
	nodes         memory.Buffer[GeoRTreeNode]
	slots         memory.Buffer[GeoRTreeSlot]
	initialized   bool
}

@[inline]
fn deg_box_from_bounds(b GeoBounds) GeoDegBox {
	return GeoDegBox{
		min_lon: b.west_v
		min_lat: b.south_v
		max_lon: b.east_v
		max_lat: b.north_v
	}
}

@[inline]
fn deg_box_union(a GeoDegBox, b GeoDegBox) GeoDegBox {
	return GeoDegBox{
		min_lon: if a.min_lon < b.min_lon { a.min_lon } else { b.min_lon }
		min_lat: if a.min_lat < b.min_lat { a.min_lat } else { b.min_lat }
		max_lon: if a.max_lon > b.max_lon { a.max_lon } else { b.max_lon }
		max_lat: if a.max_lat > b.max_lat { a.max_lat } else { b.max_lat }
	}
}

@[inline]
fn deg_box_area(a GeoDegBox) f64 {
	w := a.max_lon - a.min_lon
	h := a.max_lat - a.min_lat
	if w <= 0.0 || h <= 0.0 {
		return 0.0
	}
	return w * h
}

@[inline]
fn deg_boxes_overlap(a GeoDegBox, b GeoDegBox) bool {
	if a.max_lat < b.min_lat || b.max_lat < a.min_lat {
		return false
	}
	if a.min_lon <= b.max_lon && b.min_lon <= a.max_lon {
		return true
	}
	if (a.max_lon == 180.0 && b.min_lon == -180.0)
		|| (a.min_lon == -180.0 && b.max_lon == 180.0) {
		return true
	}
	return false
}

// new_spatial_index constructs an empty validated SpatialIndex[T] with bounded initial node capacity
// and grow-on-demand headroom up to 2 * cfg.max_items physical split halves.
pub fn new_spatial_index[T](cfg SpatialIndexConfig) !SpatialIndex[T] {
	cfg.validate()!
	phys_u64 := memory.checked_mul_u64(2, u64(cfg.max_items))!
	if phys_u64 > u64(max_int) {
		return errors.new_literal(err_overflow, .invalid_input, 'spatial index capacity overflow')
	}
	phys_cap := int(phys_u64)

	half_m := u64(cfg.max_entries / 2)
	est_nodes := (phys_u64 / half_m) + 32
	mut init_nodes_u64 := if est_nodes < 16 { u64(16) } else { est_nodes }
	if init_nodes_u64 > 4096 {
		init_nodes_u64 = 4096
	}
	upper_u64 := u64(cfg.max_items) * 4 + 16
	if upper_u64 < init_nodes_u64 {
		init_nodes_u64 = upper_u64
	}
	node_cap := int(init_nodes_u64)
	slot_u64 := memory.checked_mul_u64(init_nodes_u64, u64(cfg.max_entries))!
	if slot_u64 > u64(max_int) {
		return errors.new_literal(err_overflow, .invalid_input, 'spatial index slot capacity overflow')
	}
	slot_cap := int(slot_u64)

	mut items := memory.buffer[SpatialIndexHit[T]](cfg.max_items)!
	mut ok := false
	defer {
		if !ok {
			items.destroy()
		}
	}
	mut nodes := memory.buffer[GeoRTreeNode](node_cap)!
	defer {
		if !ok {
			nodes.destroy()
		}
	}
	mut slots := memory.buffer[GeoRTreeSlot](slot_cap)!
	defer {
		if !ok {
			slots.destroy()
		}
	}
	ok = true
	return SpatialIndex[T]{
		cfg:         cfg
		root:        -1
		tree_height: 0
		item_len:    0
		phys_cap:    phys_cap
		node_len:    0
		node_cap:    node_cap
		items:       items
		nodes:       nodes
		slots:       slots
		initialized: true
	}
}

struct GeoBulkEntry {
	box        GeoDegBox
	logical_id int
	curve_key  u64
}

fn quantize_deg_centroid(box GeoDegBox) (u32, u32) {
	clon := (box.min_lon + box.max_lon) * 0.5
	clat := (box.min_lat + box.max_lat) * 0.5
	rx := ((clon + 180.0) / 360.0) * 65535.0 + 0.5
	ry := ((clat + 90.0) / 180.0) * 65535.0 + 0.5
	qx := if math.is_finite(rx) {
		u32(math.max(0.0, math.min(65535.0, rx)))
	} else {
		u32(0)
	}
	qy := if math.is_finite(ry) {
		u32(math.max(0.0, math.min(65535.0, ry)))
	} else {
		u32(0)
	}
	return qx, qy
}

fn sort_bulk_entries(mut arr []GeoBulkEntry) {
	mut gap := arr.len / 2
	for gap > 0 {
		for i := gap; i < arr.len; i++ {
			tmp := arr[i]
			mut j := i
			for j >= gap
				&& (arr[j - gap].curve_key > tmp.curve_key || (arr[j - gap].curve_key == tmp.curve_key && arr[j - gap].logical_id > tmp.logical_id)) {
				arr[j] = arr[j - gap]
				j -= gap
			}
			arr[j] = tmp
		}
		gap /= 2
	}
}

// bulk_load_spatial_index constructs a Hilbert- or Morton-ordered SpatialIndex[T] over items.
pub fn bulk_load_spatial_index[T](cfg SpatialIndexConfig, items []SpatialIndexItem[T]) !SpatialIndex[T] {
	cfg.validate()!
	if items.len > cfg.max_items {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'bulk load items exceed max_items')
	}
	for i := 0; i < items.len; i++ {
		if !items[i].bounds.is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized item bounds')
		}
		if !cfg.crs.equals(items[i].bounds.crs()) {
			return errors.new_literal(err_crs_mismatch, .invalid_input, 'item bounds crs mismatch')
		}
	}
	mut idx := new_spatial_index[T](cfg)!
	mut ok := false
	defer {
		if !ok {
			idx.destroy()
		}
	}
	if items.len == 0 {
		ok = true
		return idx
	}
	mut entries := []GeoBulkEntry{cap: items.len * 2}
	defer {
		unsafe { entries.free() }
	}
	for i := 0; i < items.len; i++ {
		idx.items.set(i, SpatialIndexHit[T]{
			bounds: items[i].bounds
			item:   items[i].item
		})!
		b1, b2, has_second := items[i].bounds.split_antimeridian()!
		db1 := deg_box_from_bounds(b1)
		qx1, qy1 := quantize_deg_centroid(db1)
		k1 := if cfg.order == .hilbert {
			hilbert2(qx1, qy1, 16)!
		} else {
			cspatial.morton2(qx1, qy1)
		}
		entries << GeoBulkEntry{
			box:        db1
			logical_id: i
			curve_key:  k1
		}
		if has_second {
			idx.wrapped_count++
			db2 := deg_box_from_bounds(b2)
			qx2, qy2 := quantize_deg_centroid(db2)
			k2 := if cfg.order == .hilbert {
				hilbert2(qx2, qy2, 16)!
			} else {
				cspatial.morton2(qx2, qy2)
			}
			entries << GeoBulkEntry{
				box:        db2
				logical_id: i
				curve_key:  k2
			}
		}
	}
	idx.item_len = items.len
	sort_bulk_entries(mut entries)

	// Build leaf level
	m := cfg.max_entries
	mut total_nodes := 0
	mut lvl_cnt := (entries.len + m - 1) / m
	for {
		total_nodes += lvl_cnt
		if lvl_cnt == 1 {
			break
		}
		lvl_cnt = (lvl_cnt + m - 1) / m
	}
	idx.ensure_node_cap(total_nodes)!

	mut level_nodes := []int{cap: (entries.len + m - 1) / m}
	mut next_level := []int{cap: (entries.len + m - 1) / m}
	defer {
		unsafe {
			level_nodes.free()
			next_level.free()
		}
	}
	mut pos := 0
	for pos < entries.len {
		end := if pos + m < entries.len { pos + m } else { entries.len }
		ni := idx.node_len
		slot_start := ni * m
		mut mbr := entries[pos].box
		for k := pos; k < end; k++ {
			mbr = deg_box_union(mbr, entries[k].box)
			idx.slots.set(slot_start + (k - pos), GeoRTreeSlot{
				box:   entries[k].box
				child: entries[k].logical_id
			})!
		}
		idx.nodes.set(ni, GeoRTreeNode{
			box:        mbr
			is_leaf:    true
			count:      end - pos
			slot_start: slot_start
		})!
		idx.node_len++
		level_nodes << ni
		pos = end
	}
	mut height := 1
	for level_nodes.len > 1 {
		next_level.clear()
		mut lpos := 0
		for lpos < level_nodes.len {
			lend := if lpos + m < level_nodes.len { lpos + m } else { level_nodes.len }
			ni := idx.node_len
			slot_start := ni * m
			first_child := idx.nodes.at(level_nodes[lpos])!
			mut mbr := first_child.box
			for k := lpos; k < lend; k++ {
				ch := idx.nodes.at(level_nodes[k])!
				mbr = deg_box_union(mbr, ch.box)
				idx.slots.set(slot_start + (k - lpos), GeoRTreeSlot{
					box:   ch.box
					child: level_nodes[k]
				})!
			}
			idx.nodes.set(ni, GeoRTreeNode{
				box:        mbr
				is_leaf:    false
				count:      lend - lpos
				slot_start: slot_start
			})!
			idx.node_len++
			next_level << ni
			lpos = lend
		}
		level_nodes.clear()
		for k := 0; k < next_level.len; k++ {
			level_nodes << next_level[k]
		}
		height++
	}
	idx.root = level_nodes[0]
	idx.tree_height = height
	ok = true
	return idx
}

// is_valid reports whether s is initialized and not destroyed.
pub fn (s &SpatialIndex[T]) is_valid() bool {
	return s.initialized
}

// len returns the number of inserted logical items (0 if invalid).
pub fn (s &SpatialIndex[T]) len() int {
	if !s.initialized {
		return 0
	}
	return s.item_len
}

// crs returns the explicit geographic Crs of s.
pub fn (s &SpatialIndex[T]) crs() Crs {
	return s.cfg.crs
}

fn (mut s SpatialIndex[T]) ensure_node_cap(needed int) ! {
	if needed <= s.node_cap {
		return
	}
	mut new_cap := if s.node_cap > 0 { s.node_cap } else { 16 }
	for new_cap < needed {
		if new_cap > max_int / 2 {
			new_cap = needed
			break
		}
		new_cap *= 2
	}
	slot_u64 := memory.checked_mul_u64(u64(new_cap), u64(s.cfg.max_entries))!
	if slot_u64 > u64(max_int) {
		return errors.new_literal(err_overflow, .invalid_input, 'spatial index slot capacity overflow')
	}
	mut new_nodes := memory.buffer[GeoRTreeNode](new_cap)!
	mut ok := false
	defer {
		if !ok {
			new_nodes.destroy()
		}
	}
	mut new_slots := memory.buffer[GeoRTreeSlot](int(slot_u64))!
	defer {
		if !ok {
			new_slots.destroy()
		}
	}
	for i := 0; i < s.node_len; i++ {
		new_nodes.set(i, s.nodes.at(i)!)!
	}
	used_slots := s.node_len * s.cfg.max_entries
	for i := 0; i < used_slots; i++ {
		new_slots.set(i, s.slots.at(i)!)!
	}
	ok = true
	s.nodes.destroy()
	s.slots.destroy()
	s.nodes = new_nodes
	s.slots = new_slots
	s.node_cap = new_cap
}

fn (mut s SpatialIndex[T]) recompute_node_box(ni int) !GeoDegBox {
	node := s.nodes.at(ni)!
	first := s.slots.at(node.slot_start)!
	mut mbr := first.box
	for i := 1; i < node.count; i++ {
		sl := s.slots.at(node.slot_start + i)!
		mbr = deg_box_union(mbr, sl.box)
	}
	mut upd := node
	upd.box = mbr
	s.nodes.set(ni, upd)!
	return mbr
}

fn (mut s SpatialIndex[T]) split_node_with_extra(ni int, extra GeoRTreeSlot) !(int, GeoDegBox, GeoDegBox) {
	node := s.nodes.at(ni)!
	m := s.cfg.max_entries
	total := node.count + 1
	mut all := []GeoRTreeSlot{cap: total}
	defer {
		unsafe { all.free() }
	}
	for i := 0; i < node.count; i++ {
		all << s.slots.at(node.slot_start + i)!
	}
	all << extra

	// Quadratic seed selection
	mut seed1 := 0
	mut seed2 := 1
	mut worst_waste := -1.0
	for i := 0; i < total; i++ {
		for j := i + 1; j < total; j++ {
			u := deg_box_union(all[i].box, all[j].box)
			waste := deg_box_area(u) - deg_box_area(all[i].box) - deg_box_area(all[j].box)
			if waste > worst_waste {
				worst_waste = waste
				seed1 = i
				seed2 = j
			}
		}
	}

	mut used := []bool{len: total, init: false}
	defer {
		unsafe { used.free() }
	}
	used[seed1] = true
	used[seed2] = true

	new_ni := s.node_len
	s.node_len++
	new_slot_start := new_ni * m

	mut g1_count := 1
	mut g2_count := 1
	mut b1 := all[seed1].box
	mut b2 := all[seed2].box
	s.slots.set(node.slot_start, all[seed1])!
	s.slots.set(new_slot_start, all[seed2])!

	min_fill := m / 2
	for rem := total - 2; rem > 0; rem-- {
		if g1_count + rem == min_fill {
			for i := 0; i < total; i++ {
				if !used[i] {
					s.slots.set(node.slot_start + g1_count, all[i])!
					b1 = deg_box_union(b1, all[i].box)
					g1_count++
					used[i] = true
				}
			}
			break
		}
		if g2_count + rem == min_fill {
			for i := 0; i < total; i++ {
				if !used[i] {
					s.slots.set(new_slot_start + g2_count, all[i])!
					b2 = deg_box_union(b2, all[i].box)
					g2_count++
					used[i] = true
				}
			}
			break
		}
		mut best_idx := -1
		mut best_diff := -1.0
		mut best_to_g1 := true
		for i := 0; i < total; i++ {
			if used[i] {
				continue
			}
			d1 := deg_box_area(deg_box_union(b1, all[i].box)) - deg_box_area(b1)
			d2 := deg_box_area(deg_box_union(b2, all[i].box)) - deg_box_area(b2)
			diff := math.abs(d1 - d2)
			if diff > best_diff {
				best_diff = diff
				best_idx = i
				best_to_g1 = if d1 != d2 {
					d1 < d2
				} else if deg_box_area(b1) != deg_box_area(b2) {
					deg_box_area(b1) < deg_box_area(b2)
				} else {
					g1_count <= g2_count
				}
			}
		}
		used[best_idx] = true
		if best_to_g1 {
			s.slots.set(node.slot_start + g1_count, all[best_idx])!
			b1 = deg_box_union(b1, all[best_idx].box)
			g1_count++
		} else {
			s.slots.set(new_slot_start + g2_count, all[best_idx])!
			b2 = deg_box_union(b2, all[best_idx].box)
			g2_count++
		}
	}

	s.nodes.set(ni, GeoRTreeNode{
		box:        b1
		is_leaf:    node.is_leaf
		count:      g1_count
		slot_start: node.slot_start
	})!
	s.nodes.set(new_ni, GeoRTreeNode{
		box:        b2
		is_leaf:    node.is_leaf
		count:      g2_count
		slot_start: new_slot_start
	})!
	return new_ni, b1, b2
}

fn (mut s SpatialIndex[T]) insert_deg_box(box GeoDegBox, logical_id int) ! {
	m := s.cfg.max_entries
	if s.root == -1 {
		s.slots.set(0, GeoRTreeSlot{
			box:   box
			child: logical_id
		})!
		s.nodes.set(0, GeoRTreeNode{
			box:        box
			is_leaf:    true
			count:      1
			slot_start: 0
		})!
		s.root = 0
		s.tree_height = 1
		s.node_len = 1
		return
	}
	mut path_nodes := [64]int{}
	mut path_slots := [64]int{}
	mut depth := 0
	mut curr := s.root
	for {
		node := s.nodes.at(curr)!
		path_nodes[depth] = curr
		if node.is_leaf {
			break
		}
		mut best_slot := 0
		mut best_enl := math.inf(1)
		mut best_area := math.inf(1)
		for i := 0; i < node.count; i++ {
			sl := s.slots.at(node.slot_start + i)!
			a := deg_box_area(sl.box)
			enl := deg_box_area(deg_box_union(sl.box, box)) - a
			if enl < best_enl || (enl == best_enl && a < best_area) {
				best_enl = enl
				best_area = a
				best_slot = i
			}
		}
		path_slots[depth] = best_slot
		chosen := s.slots.at(node.slot_start + best_slot)!
		curr = chosen.child
		depth++
	}

	mut pending_slot := GeoRTreeSlot{
		box:   box
		child: logical_id
	}
	mut has_pending := true
	mut level := depth
	for level >= 0 {
		ni := path_nodes[level]
		node := s.nodes.at(ni)!
		if has_pending {
			if node.count < m {
				s.slots.set(node.slot_start + node.count, pending_slot)!
				mut upd := node
				upd.count++
				s.nodes.set(ni, upd)!
				s.recompute_node_box(ni)!
				has_pending = false
			} else {
				new_ni, b1, b2 := s.split_node_with_extra(ni, pending_slot)!
				if level == 0 {
					new_root := s.node_len
					s.node_len++
					rs := new_root * m
					s.slots.set(rs, GeoRTreeSlot{
						box:   b1
						child: ni
					})!
					s.slots.set(rs + 1, GeoRTreeSlot{
						box:   b2
						child: new_ni
					})!
					s.nodes.set(new_root, GeoRTreeNode{
						box:        deg_box_union(b1, b2)
						is_leaf:    false
						count:      2
						slot_start: rs
					})!
					s.root = new_root
					s.tree_height++
					has_pending = false
					break
				}
				parent_ni := path_nodes[level - 1]
				pnode := s.nodes.at(parent_ni)!
				pslot_idx := path_slots[level - 1]
				s.slots.set(pnode.slot_start + pslot_idx, GeoRTreeSlot{
					box:   b1
					child: ni
				})!
				pending_slot = GeoRTreeSlot{
					box:   b2
					child: new_ni
				}
				has_pending = true
			}
		} else {
			if level < depth {
				child_ni := path_nodes[level + 1]
				cnode := s.nodes.at(child_ni)!
				s.slots.set(node.slot_start + path_slots[level], GeoRTreeSlot{
					box:   cnode.box
					child: child_ni
				})!
			}
			s.recompute_node_box(ni)!
		}
		level--
	}
}

// insert adds item with bounds into s atomically, pre-checking physical capacity before splitting
// antimeridian-crossing boxes into two degree-domain R-tree entries tagged with the same logical ID.
pub fn (mut s SpatialIndex[T]) insert(bounds GeoBounds, item T) ! {
	if !s.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized spatial index')
	}
	if !bounds.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds')
	}
	if !s.cfg.crs.equals(bounds.crs()) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'bounds crs does not match index crs')
	}
	if s.item_len >= s.cfg.max_items {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'spatial index item count exceeds max_items')
	}
	b1, b2, has_second := bounds.split_antimeridian()!
	if s.tree_height >= 62 {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'spatial index tree height limit exceeded')
	}
	needed_nodes := 2 * (s.tree_height + 2)
	if s.node_len > max_int - needed_nodes {
		return errors.new_literal(err_overflow, .invalid_input, 'spatial index node capacity overflow')
	}
	s.ensure_node_cap(s.node_len + needed_nodes)!
	logical_id := s.item_len
	s.items.set(logical_id, SpatialIndexHit[T]{
		bounds: bounds
		item:   item
	})!
	s.insert_deg_box(deg_box_from_bounds(b1), logical_id)!
	if has_second {
		s.insert_deg_box(deg_box_from_bounds(b2), logical_id)!
		s.wrapped_count++
	}
	s.item_len++
}

fn (s &SpatialIndex[T]) query_box(q GeoDegBox, mut seen memory.Buffer[u64], mut stack memory.Buffer[int], write_hits bool, mut dst []SpatialIndexHit[T], start_count int) !int {
	if s.root == -1 {
		return start_count
	}
	mut count := start_count
	mut sp := 0
	stack.set(sp, s.root)!
	sp++
	for sp > 0 {
		sp--
		ni := stack.at(sp)!
		node := s.nodes.at(ni)!
		if !deg_boxes_overlap(node.box, q) {
			continue
		}
		if node.is_leaf {
			for i := 0; i < node.count; i++ {
				sl := s.slots.at(node.slot_start + i)!
				if deg_boxes_overlap(sl.box, q) {
					lid := sl.child
					word_idx := lid >> 6
					bit := u64(1) << u64(lid & 63)
					w := seen.at(word_idx)!
					if (w & bit) == 0 {
						seen.set(word_idx, w | bit)!
						if write_hits {
							dst[count] = s.items.at(lid)!
						}
						count++
					}
				}
			}
		} else {
			for i := 0; i < node.count; i++ {
				sl := s.slots.at(node.slot_start + i)!
				if deg_boxes_overlap(sl.box, q) {
					stack.set(sp, sl.child)!
					sp++
				}
			}
		}
	}
	return count
}

// count_query returns the exact count of unique logical items intersecting query (handling antimeridian wrap).
pub fn (s &SpatialIndex[T]) count_query(query GeoBounds) !int {
	if !s.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized spatial index')
	}
	if !query.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized query bounds')
	}
	if !s.cfg.crs.equals(query.crs()) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'query crs does not match index crs')
	}
	if s.item_len == 0 || s.root == -1 {
		return 0
	}
	q1, q2, has_second := query.split_antimeridian()!
	words := (s.item_len + 63) / 64
	mut seen := memory.buffer[u64](words)!
	defer {
		seen.destroy()
	}
	stack_cap := (s.tree_height + 2) * s.cfg.max_entries + 4
	mut stack := memory.buffer[int](stack_cap)!
	defer {
		stack.destroy()
	}
	mut empty_dst := []SpatialIndexHit[T]{}
	mut count := s.query_box(deg_box_from_bounds(q1), mut seen, mut stack, false, mut empty_dst,
		0)!
	if has_second {
		count = s.query_box(deg_box_from_bounds(q2), mut seen, mut stack, false, mut empty_dst,
			count)!
	}
	return count
}

// query_into writes all unique logical items intersecting query into dst[0..n], handling antimeridian wrap
// and +-180 seam equivalence on both stored items and query, deduplicated by insertion ID.
// Fails atomically (leaving dst unchanged) on CRS mismatch or dst too small.
pub fn (s &SpatialIndex[T]) query_into(query GeoBounds, mut dst []SpatialIndexHit[T]) !int {
	if !s.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized spatial index')
	}
	if !query.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized query bounds')
	}
	if !s.cfg.crs.equals(query.crs()) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'query crs does not match index crs')
	}
	if s.item_len == 0 || s.root == -1 {
		return 0
	}
	q1, q2, has_second := query.split_antimeridian()!
	words := (s.item_len + 63) / 64
	mut seen := memory.buffer[u64](words)!
	defer {
		seen.destroy()
	}
	stack_cap := (s.tree_height + 2) * s.cfg.max_entries + 4
	mut stack := memory.buffer[int](stack_cap)!
	defer {
		stack.destroy()
	}
	mut count := s.query_box(deg_box_from_bounds(q1), mut seen, mut stack, false, mut dst, 0)!
	if has_second {
		count = s.query_box(deg_box_from_bounds(q2), mut seen, mut stack, false, mut dst,
			count)!
	}
	if dst.len < count {
		return errors.new_literal(err_buffer_too_small, .limit_exceeded, 'destination buffer too small for query hits')
	}
	seen.zeroize()!
	mut written := s.query_box(deg_box_from_bounds(q1), mut seen, mut stack, true, mut dst, 0)!
	if has_second {
		written = s.query_box(deg_box_from_bounds(q2), mut seen, mut stack, true, mut dst,
			written)!
	}
	return written
}

struct GeoRadiusMatch {
	dist_m     f64
	logical_id int
}

struct GeoRadiusMatchBuf {
mut:
	data []GeoRadiusMatch
	len  int
}

fn new_geo_radius_match_buf(init_cap int) GeoRadiusMatchBuf {
	cap := if init_cap < 16 { 16 } else { init_cap }
	return GeoRadiusMatchBuf{
		data: []GeoRadiusMatch{len: cap}
		len:  0
	}
}

fn (mut b GeoRadiusMatchBuf) push(m GeoRadiusMatch) {
	if b.len >= b.data.len {
		new_cap := b.data.len * 2
		mut nd := []GeoRadiusMatch{len: new_cap}
		for i := 0; i < b.len; i++ {
			nd[i] = b.data[i]
		}
		unsafe {
			b.data.free()
			b.data = nd
		}
	}
	b.data[b.len] = m
	b.len++
}

fn (mut b GeoRadiusMatchBuf) destroy() {
	if b.data.cap > 0 {
		unsafe { b.data.free() }
	}
	b.len = 0
}

@[inline]
fn geo_radius_match_less(a GeoRadiusMatch, b GeoRadiusMatch) bool {
	return a.dist_m < b.dist_m || (a.dist_m == b.dist_m && a.logical_id < b.logical_id)
}

fn sort_geo_radius_matches(mut arr []GeoRadiusMatch, n int) {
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
			if right < n && geo_radius_match_less(arr[left], arr[right]) {
				largest = right
			}
			if !geo_radius_match_less(arr[root], arr[largest]) {
				break
			}
			arr[root], arr[largest] = arr[largest], arr[root]
			root = largest
		}
	}
	for end := n - 1; end > 0; end-- {
		arr[0], arr[end] = arr[end], arr[0]
		mut root := 0
		half_e := end / 2
		for root < half_e {
			left := root * 2 + 1
			right := left + 1
			mut largest := left
			if right < end && geo_radius_match_less(arr[left], arr[right]) {
				largest = right
			}
			if !geo_radius_match_less(arr[root], arr[largest]) {
				break
			}
			arr[root], arr[largest] = arr[largest], arr[root]
			root = largest
		}
	}
}

fn (s &SpatialIndex[T]) radius_collect_box_dedup(q GeoDegBox, lon0 f64, lat0 f64, radius_m f64, model GeodesicModel, mut seen memory.Buffer[u64], mut stack memory.Buffer[int], mut matches GeoRadiusMatchBuf, count_only bool, start_count int) !int {
	if s.root == -1 {
		return start_count
	}
	mut count := start_count
	mut sp := 0
	stack.set(sp, s.root)!
	sp++
	for sp > 0 {
		sp--
		ni := stack.at(sp)!
		node := s.nodes.at(ni)!
		if !deg_boxes_overlap(node.box, q) {
			continue
		}
		if node.is_leaf {
			for i := 0; i < node.count; i++ {
				sl := s.slots.at(node.slot_start + i)!
				if deg_boxes_overlap(sl.box, q) {
					lid := sl.child
					word_idx := lid >> 6
					bit := u64(1) << u64(lid & 63)
					w := seen.at(word_idx)!
					if (w & bit) == 0 {
						seen.set(word_idx, w | bit)!
						hit := s.items.at(lid)!
						d := geodesic_distance_to_bounds_raw(lon0, lat0, hit.bounds, model)!
						if d <= radius_m {
							if !count_only {
								matches.push(GeoRadiusMatch{
									dist_m:     d
									logical_id: lid
								})
							}
							count++
						}
					}
				}
			}
		} else {
			for i := 0; i < node.count; i++ {
				sl := s.slots.at(node.slot_start + i)!
				if deg_boxes_overlap(sl.box, q) {
					stack.set(sp, sl.child)!
					sp++
				}
			}
		}
	}
	return count
}

fn (s &SpatialIndex[T]) radius_collect_box_fast(q GeoDegBox, lon0 f64, lat0 f64, radius_m f64, model GeodesicModel, mut stack memory.Buffer[int], mut matches GeoRadiusMatchBuf, count_only bool) !int {
	if s.root == -1 {
		return 0
	}
	mut count := 0
	mut sp := 0
	stack.set(sp, s.root)!
	sp++
	for sp > 0 {
		sp--
		ni := stack.at(sp)!
		node := s.nodes.at(ni)!
		if !deg_boxes_overlap(node.box, q) {
			continue
		}
		if node.is_leaf {
			for i := 0; i < node.count; i++ {
				sl := s.slots.at(node.slot_start + i)!
				if deg_boxes_overlap(sl.box, q) {
					lid := sl.child
					hit := s.items.at(lid)!
					d := geodesic_distance_to_bounds_raw(lon0, lat0, hit.bounds, model)!
					if d <= radius_m {
						if !count_only {
							matches.push(GeoRadiusMatch{
								dist_m:     d
								logical_id: lid
							})
						}
						count++
					}
				}
			}
		} else {
			for i := 0; i < node.count; i++ {
				sl := s.slots.at(node.slot_start + i)!
				if deg_boxes_overlap(sl.box, q) {
					stack.set(sp, sl.child)!
					sp++
				}
			}
		}
	}
	return count
}

// count_radius returns the exact count of unique logical items within geodesic surface distance <= radius_m
// of center under model, using a provably conservative antimeridian- and pole-aware GeoBounds prefilter
// followed by exact geodesic verification (zero false negatives anywhere on Earth).
// Fails closed on invalid inputs, CRS mismatch, unset model, or Vincenty antipodal non-convergence.
pub fn (s &SpatialIndex[T]) count_radius(center GeoPoint, radius_m f64, model GeodesicModel) !int {
	if !s.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized spatial index')
	}
	if !center.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized center geo point')
	}
	if !s.cfg.crs.equals(center.crs()) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'center crs does not match index crs')
	}
	prefilter := geodesic_radius_bounds(center, radius_m, model)!
	if s.item_len == 0 || s.root == -1 {
		return 0
	}
	lon0 := if center.crs_val.axis == .lon_lat { center.v0 } else { center.v1 }
	lat0 := if center.crs_val.axis == .lon_lat { center.v1 } else { center.v0 }
	q1, q2, has_second := prefilter.split_antimeridian()!
	stack_cap := (s.tree_height + 2) * s.cfg.max_entries + 4
	mut stack := memory.buffer[int](stack_cap)!
	defer {
		stack.destroy()
	}
	mut dummy := GeoRadiusMatchBuf{}
	if s.wrapped_count == 0 && !has_second {
		return s.radius_collect_box_fast(deg_box_from_bounds(q1), lon0, lat0, radius_m, model, mut
			stack, mut dummy, true)
	}
	words := (s.item_len + 63) / 64
	mut seen := memory.buffer[u64](words)!
	defer {
		seen.destroy()
	}
	mut count := s.radius_collect_box_dedup(deg_box_from_bounds(q1), lon0, lat0, radius_m, model, mut
		seen, mut stack, mut dummy, true, 0)!
	if has_second {
		count = s.radius_collect_box_dedup(deg_box_from_bounds(q2), lon0, lat0, radius_m, model, mut
			seen, mut stack, mut dummy, true, count)!
	}
	return count
}

// query_radius_into writes all unique logical items within geodesic surface distance <= radius_m of center
// under model into dst[0..n], ordered by ascending geodesic distance (ties broken by ascending insertion ID).
// Uses a provably conservative antimeridian- and pole-aware GeoBounds prefilter with exact geodesic verification
// (zero false negatives on equator, poles, antimeridian, and antipodes).
// Strictly error-atomic: leaves dst completely untouched on CRS mismatch, unset model, invalid radius,
// Vincenty antipodal non-convergence (err_convergence), or dst.len < n (err_buffer_too_small).
pub fn (s &SpatialIndex[T]) query_radius_into(center GeoPoint, radius_m f64, model GeodesicModel, mut dst []GeoRadiusHit[T]) !int {
	if !s.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized spatial index')
	}
	if !center.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized center geo point')
	}
	if !s.cfg.crs.equals(center.crs()) {
		return errors.new_literal(err_crs_mismatch, .invalid_input, 'center crs does not match index crs')
	}
	prefilter := geodesic_radius_bounds(center, radius_m, model)!
	if s.item_len == 0 || s.root == -1 {
		return 0
	}
	lon0 := if center.crs_val.axis == .lon_lat { center.v0 } else { center.v1 }
	lat0 := if center.crs_val.axis == .lon_lat { center.v1 } else { center.v0 }
	q1, q2, has_second := prefilter.split_antimeridian()!
	stack_cap := (s.tree_height + 2) * s.cfg.max_entries + 4
	mut stack := memory.buffer[int](stack_cap)!
	defer {
		stack.destroy()
	}
	mut matches := new_geo_radius_match_buf(32)
	defer {
		matches.destroy()
	}
	mut found := 0
	if s.wrapped_count == 0 && !has_second {
		found = s.radius_collect_box_fast(deg_box_from_bounds(q1), lon0, lat0, radius_m, model, mut
			stack, mut matches, false)!
	} else {
		words := (s.item_len + 63) / 64
		mut seen := memory.buffer[u64](words)!
		defer {
			seen.destroy()
		}
		found = s.radius_collect_box_dedup(deg_box_from_bounds(q1), lon0, lat0, radius_m, model, mut
			seen, mut stack, mut matches, false, 0)!
		if has_second {
			found = s.radius_collect_box_dedup(deg_box_from_bounds(q2), lon0, lat0, radius_m,
				model, mut seen, mut stack, mut matches, false, found)!
		}
	}
	if dst.len < found {
		return errors.new_literal(err_buffer_too_small, .limit_exceeded, 'destination buffer too small for radius query hits')
	}
	if found == 0 {
		return 0
	}
	sort_geo_radius_matches(mut matches.data, found)
	for i := 0; i < found; i++ {
		m := matches.data[i]
		hit := s.items.at(m.logical_id)!
		dst[i] = GeoRadiusHit[T]{
			distance_m: m.dist_m
			bounds:     hit.bounds
			item:       hit.item
		}
	}
	return found
}

// verify_invariants checks structural integrity of s: parent MBRs contain all child slot MBRs,
// uniform leaf depth, no cycles, and every logical item 0..len-1 appears once (twice if antimeridian-split).
pub fn (s &SpatialIndex[T]) verify_invariants() ! {
	if !s.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized spatial index')
	}
	if s.item_len == 0 {
		if s.root != -1 || s.tree_height != 0 || s.node_len != 0 {
			return errors.new_literal(err_invalid_config, .invalid_input, 'empty spatial index has non-empty tree state')
		}
		return
	}
	if s.root < 0 || s.root >= s.node_len || s.tree_height < 1 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'invalid spatial index root or height')
	}
	mut visited := []bool{len: s.node_len, init: false}
	mut item_counts := []int{len: s.item_len, init: 0}
	mut stack_node := []int{cap: s.node_len}
	mut stack_depth := []int{cap: s.node_len}
	defer {
		unsafe {
			visited.free()
			item_counts.free()
			stack_node.free()
			stack_depth.free()
		}
	}
	stack_node << s.root
	stack_depth << 0
	for stack_node.len > 0 {
		ni := stack_node.pop()
		depth := stack_depth.pop()
		if ni < 0 || ni >= s.node_len {
			return errors.new_literal(err_out_of_bounds, .invalid_input, 'spatial index node index out of bounds')
		}
		if visited[ni] {
			return errors.new_literal(err_invalid_config, .invalid_input, 'cycle or shared node in spatial index')
		}
		visited[ni] = true
		node := s.nodes.at(ni)!
		if node.count < 1 || node.count > s.cfg.max_entries {
			return errors.new_literal(err_invalid_config, .invalid_input, 'spatial index node count out of bounds')
		}
		for i := 0; i < node.count; i++ {
			sl := s.slots.at(node.slot_start + i)!
			if sl.box.min_lon < node.box.min_lon || sl.box.max_lon > node.box.max_lon
				|| sl.box.min_lat < node.box.min_lat || sl.box.max_lat > node.box.max_lat {
				return errors.new_literal(err_invalid_config, .invalid_input, 'parent MBR does not contain child slot MBR')
			}
			if node.is_leaf {
				if depth + 1 != s.tree_height {
					return errors.new_literal(err_invalid_config, .invalid_input, 'non-uniform leaf depth in spatial index')
				}
				if sl.child < 0 || sl.child >= s.item_len {
					return errors.new_literal(err_out_of_bounds, .invalid_input, 'leaf slot item index out of bounds')
				}
				item_counts[sl.child]++
			} else {
				if depth + 1 >= s.tree_height {
					return errors.new_literal(err_invalid_config, .invalid_input, 'internal node depth exceeds tree height')
				}
				if sl.child < 0 || sl.child >= s.node_len {
					return errors.new_literal(err_out_of_bounds, .invalid_input, 'internal slot child index out of bounds')
				}
				cnode := s.nodes.at(sl.child)!
				if sl.box.min_lon != cnode.box.min_lon || sl.box.max_lon != cnode.box.max_lon
					|| sl.box.min_lat != cnode.box.min_lat || sl.box.max_lat != cnode.box.max_lat {
					return errors.new_literal(err_invalid_config, .invalid_input, 'internal slot box does not match child node box')
				}
				stack_node << sl.child
				stack_depth << depth + 1
			}
		}
	}
	for i := 0; i < s.item_len; i++ {
		hit := s.items.at(i)!
		expected := if hit.bounds.crosses_antimeridian() { 2 } else { 1 }
		if item_counts[i] != expected {
			return errors.new_literal(err_invalid_config, .invalid_input, 'spatial index item occurrence count mismatch')
		}
	}
}

// clear removes all items while retaining allocated backing storage.
pub fn (mut s SpatialIndex[T]) clear() {
	if !s.initialized {
		return
	}
	s.root = -1
	s.tree_height = 0
	s.item_len = 0
	s.wrapped_count = 0
	s.node_len = 0
}

// destroy releases all owned storage idempotently under -gc none.
pub fn (mut s SpatialIndex[T]) destroy() {
	if !s.initialized {
		return
	}
	s.items.destroy()
	s.nodes.destroy()
	s.slots.destroy()
	s.root = -1
	s.tree_height = 0
	s.item_len = 0
	s.wrapped_count = 0
	s.phys_cap = 0
	s.node_len = 0
	s.node_cap = 0
	s.initialized = false
}
