module geometry

import base.errors
import kernels.units
import math
import memory

// GridConfig configures an unbounded negative-coordinate spatial-hashing Grid[T].
// All fields must be explicitly configured; zero value fails validate().
pub struct GridConfig {
pub:
	cell_size       f64
	unit            units.Unit
	max_items       int
	bucket_count    int
	max_item_cells  int
	max_query_cells int
}

// validate checks positive finite cell_size, valid linear length unit, and strictly positive bounds.
pub fn (c GridConfig) validate() ! {
	validate_length_unit(c.unit)!
	if !math.is_finite(c.cell_size) || c.cell_size <= 0.0 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'grid cell_size must be positive and finite')
	}
	if c.max_items <= 0 || c.bucket_count <= 0 || c.max_item_cells <= 0 || c.max_query_cells <= 0 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'grid capacity and cell limits must be > 0')
	}
}

// GridHit is a 2D entry returned by Grid.query_into.
pub struct GridHit[T] {
pub:
	bounds Bounds2
	item   T
}

struct HashGridNode {
	cell_x   i64
	cell_y   i64
	item_idx int
	next     int
}

// Grid is a single-owner unbounded 2D spatial-hashing index supporting arbitrary negative and
// positive coordinates via exact math.floor cell mapping and insertion-ID deduplication.
// Call destroy() idempotently under -gc none; zero value Grid[T]{} fails closed.
pub struct Grid[T] {
mut:
	cfg         GridConfig
	item_len    int
	node_len    int
	node_cap    int
	items       memory.Buffer[GridHit[T]]
	buckets     memory.Buffer[int]
	nodes       memory.Buffer[HashGridNode]
	initialized bool
}

fn coord_to_cell(v f64, cell_size f64) !i64 {
	q := v / cell_size
	if !math.is_finite(q) || q < -4611686018427387904.0 || q > 4611686018427387904.0 {
		return errors.new_literal(err_overflow, .invalid_input, 'grid cell coordinate overflow')
	}
	if v < 0.0 && q == 0.0 {
		return i64(-1)
	}
	return i64(math.floor(q))
}

fn cell_span_count(cx0 i64, cy0 i64, cx1 i64, cy1 i64, limit int) !int {
	if cx1 < cx0 || cy1 < cy0 {
		return errors.new_literal(err_overflow, .invalid_input, 'grid cell span overflow')
	}
	dx := u64(cx1) - u64(cx0)
	dy := u64(cy1) - u64(cy0)
	sx := memory.checked_add_u64(dx, 1)!
	sy := memory.checked_add_u64(dy, 1)!
	lim := u64(limit)
	if sx > lim || sy > lim {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'grid cell span exceeds limit')
	}
	span := memory.checked_mul_u64(sx, sy)!
	if span > lim {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'grid cell span exceeds limit')
	}
	return int(span)
}

fn grid_bucket(cx i64, cy i64, bucket_count int) int {
	mut h := (u64(cx) * u64(0x9E3779B97F4A7C15)) ^ (u64(cy) * u64(0xBF58476D1CE4E5B9))
	h ^= h >> 30
	h *= u64(0xBF58476D1CE4E5B9)
	h ^= h >> 27
	return int(h % u64(bucket_count))
}

fn (mut g Grid[T]) ensure_node_cap(needed int) ! {
	if needed <= g.node_cap {
		return
	}
	mut new_cap := if g.node_cap <= 0 { 16 } else { g.node_cap }
	for new_cap < needed {
		if new_cap > 1073741823 {
			new_cap = needed
			break
		}
		new_cap *= 2
	}
	mut next_nodes := memory.buffer[HashGridNode](new_cap)!
	mut ok := false
	defer {
		if !ok {
			next_nodes.destroy()
		}
	}
	if g.node_len > 0 {
		src_view := g.nodes.view(0, g.node_len)!
		mut dst_view := next_nodes.mut_view(0, g.node_len)!
		src_view.copy_into(mut dst_view, .forbid_overlap)!
	}
	ok = true
	g.nodes.destroy()
	g.nodes = next_nodes
	g.node_cap = new_cap
}

// new_grid constructs a validated Grid[T] with explicit cell size, length unit, and resource caps.
pub fn new_grid[T](cfg GridConfig) !Grid[T] {
	cfg.validate()!
	init_nodes := if cfg.max_items <= 1024 { cfg.max_items * 4 } else { cfg.max_items }
	mut ok := false
	mut items := memory.buffer[GridHit[T]](cfg.max_items)!
	defer {
		if !ok {
			items.destroy()
		}
	}
	mut buckets := memory.buffer[int](cfg.bucket_count)!
	defer {
		if !ok {
			buckets.destroy()
		}
	}
	mut nodes := memory.buffer[HashGridNode](init_nodes)!
	defer {
		if !ok {
			nodes.destroy()
		}
	}
	buckets.fill(-1)!
	ok = true
	return Grid[T]{
		cfg:         cfg
		item_len:    0
		node_len:    0
		node_cap:    init_nodes
		items:       items
		buckets:     buckets
		nodes:       nodes
		initialized: true
	}
}

// is_valid reports whether g is initialized and not destroyed.
pub fn (g &Grid[T]) is_valid() bool {
	return g.initialized
}

// len returns the number of inserted items (0 if invalid).
pub fn (g &Grid[T]) len() int {
	if !g.initialized {
		return 0
	}
	return g.item_len
}

// unit returns the configured linear length Unit of g.
pub fn (g &Grid[T]) unit() units.Unit {
	return g.cfg.unit
}

// cell_size returns the configured cell size of g in g.unit().
pub fn (g &Grid[T]) cell_size() f64 {
	return g.cfg.cell_size
}

// insert adds item with bounds into g atomically (validating unit, max_items, cell-index bounds, and max_item_cells).
pub fn (mut g Grid[T]) insert(bounds Bounds2, item T) ! {
	if !g.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized grid')
	}
	if !bounds.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(g.cfg.unit, bounds.u)!
	if g.item_len >= g.cfg.max_items {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'grid max_items exceeded')
	}
	cx0 := coord_to_cell(bounds.min_xv, g.cfg.cell_size)!
	cy0 := coord_to_cell(bounds.min_yv, g.cfg.cell_size)!
	cx1 := coord_to_cell(bounds.max_xv, g.cfg.cell_size)!
	cy1 := coord_to_cell(bounds.max_yv, g.cfg.cell_size)!
	span := cell_span_count(cx0, cy0, cx1, cy1, g.cfg.max_item_cells)!
	if g.node_len > 2147483647 - span {
		return errors.new_literal(err_overflow, .invalid_input, 'grid node count overflow')
	}
	g.ensure_node_cap(g.node_len + span)!

	item_idx := g.item_len
	g.items.set(item_idx, GridHit[T]{
		bounds: bounds
		item:   item
	})!
	g.item_len++
	for cy := cy0; cy <= cy1; cy++ {
		for cx := cx0; cx <= cx1; cx++ {
			b := grid_bucket(cx, cy, g.cfg.bucket_count)
			head := g.buckets.at(b)!
			node_idx := g.node_len
			g.nodes.set(node_idx, HashGridNode{
				cell_x:   cx
				cell_y:   cy
				item_idx: item_idx
				next:     head
			})!
			g.buckets.set(b, node_idx)!
			g.node_len++
		}
	}
}

fn (g &Grid[T]) count_query_with_seen(cx0 i64, cy0 i64, cx1 i64, cy1 i64, query Bounds2, mut seen memory.Buffer[u64]) !int {
	seen.fill(0)!
	mut count := 0
	for cy := cy0; cy <= cy1; cy++ {
		for cx := cx0; cx <= cx1; cx++ {
			b := grid_bucket(cx, cy, g.cfg.bucket_count)
			mut ni := g.buckets.at(b)!
			for ni >= 0 {
				node := g.nodes.at(ni)!
				if node.cell_x == cx && node.cell_y == cy {
					idx := node.item_idx
					w := idx >> 6
					bit := u64(1) << u64(idx & 63)
					cur := seen.at(w)!
					if (cur & bit) == 0 {
						hit := g.items.at(idx)!
						if hit.bounds.intersects(query)! {
							seen.set(w, cur | bit)!
							count++
						}
					}
				}
				ni = node.next
			}
		}
	}
	return count
}

fn (g &Grid[T]) write_query_with_seen(cx0 i64, cy0 i64, cx1 i64, cy1 i64, query Bounds2, mut seen memory.Buffer[u64], mut dst []GridHit[T]) !int {
	seen.fill(0)!
	mut written := 0
	for cy := cy0; cy <= cy1; cy++ {
		for cx := cx0; cx <= cx1; cx++ {
			b := grid_bucket(cx, cy, g.cfg.bucket_count)
			mut ni := g.buckets.at(b)!
			for ni >= 0 {
				node := g.nodes.at(ni)!
				if node.cell_x == cx && node.cell_y == cy {
					idx := node.item_idx
					w := idx >> 6
					bit := u64(1) << u64(idx & 63)
					cur := seen.at(w)!
					if (cur & bit) == 0 {
						hit := g.items.at(idx)!
						if hit.bounds.intersects(query)! {
							seen.set(w, cur | bit)!
							dst[written] = hit
							written++
						}
					}
				}
				ni = node.next
			}
		}
	}
	return written
}

// count_query returns the exact count of unique items intersecting query without writing to an output slice.
pub fn (g &Grid[T]) count_query(query Bounds2) !int {
	if !g.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized grid')
	}
	if !query.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(g.cfg.unit, query.u)!
	cx0 := coord_to_cell(query.min_xv, g.cfg.cell_size)!
	cy0 := coord_to_cell(query.min_yv, g.cfg.cell_size)!
	cx1 := coord_to_cell(query.max_xv, g.cfg.cell_size)!
	cy1 := coord_to_cell(query.max_yv, g.cfg.cell_size)!
	_ := cell_span_count(cx0, cy0, cx1, cy1, g.cfg.max_query_cells)!
	if g.item_len == 0 {
		return 0
	}
	words := (g.item_len + 63) / 64
	mut seen := memory.buffer[u64](words)!
	count := g.count_query_with_seen(cx0, cy0, cx1, cy1, query, mut seen) or {
		seen.destroy()
		return err
	}
	seen.destroy()
	return count
}

// query_into writes all unique items intersecting query into dst[0..n], returning n.
// Fails atomically (leaving dst unchanged) on unit mismatch, max_query_cells exceeded, or dst too small.
pub fn (g &Grid[T]) query_into(query Bounds2, mut dst []GridHit[T]) !int {
	if !g.initialized {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized grid')
	}
	if !query.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized bounds2')
	}
	validate_same_length_unit(g.cfg.unit, query.u)!
	cx0 := coord_to_cell(query.min_xv, g.cfg.cell_size)!
	cy0 := coord_to_cell(query.min_yv, g.cfg.cell_size)!
	cx1 := coord_to_cell(query.max_xv, g.cfg.cell_size)!
	cy1 := coord_to_cell(query.max_yv, g.cfg.cell_size)!
	_ := cell_span_count(cx0, cy0, cx1, cy1, g.cfg.max_query_cells)!
	if g.item_len == 0 {
		return 0
	}
	words := (g.item_len + 63) / 64
	mut seen := memory.buffer[u64](words)!
	count := g.count_query_with_seen(cx0, cy0, cx1, cy1, query, mut seen) or {
		seen.destroy()
		return err
	}
	if dst.len < count {
		seen.destroy()
		return errors.new_literal(err_buffer_too_small, .invalid_input, 'grid query_into dst buffer too small')
	}
	if count == 0 {
		seen.destroy()
		return 0
	}
	written := g.write_query_with_seen(cx0, cy0, cx1, cy1, query, mut seen, mut dst) or {
		seen.destroy()
		return err
	}
	seen.destroy()
	return written
}

// clear removes all items while retaining allocated buffers.
pub fn (mut g Grid[T]) clear() {
	if !g.initialized {
		return
	}
	g.item_len = 0
	g.node_len = 0
	if _ := g.buckets.fill(-1) {
	} else {
		errors.destroy_error(err)
	}
}

// destroy releases all owned backing buffers idempotently under -gc none.
pub fn (mut g Grid[T]) destroy() {
	if !g.initialized {
		return
	}
	g.items.destroy()
	g.buckets.destroy()
	g.nodes.destroy()
	g.item_len = 0
	g.node_len = 0
	g.node_cap = 0
	g.initialized = false
}
