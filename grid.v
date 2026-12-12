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

// new_grid constructs a validated Grid[T] with explicit cell size, length unit, and resource caps.
pub fn new_grid[T](cfg GridConfig) !Grid[T] {
	cfg.validate()!
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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
	_ = g
	_ = bounds
	_ = item
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// count_query returns the exact count of unique items intersecting query without writing to an output slice.
pub fn (g &Grid[T]) count_query(query Bounds2) !int {
	_ = g
	_ = query
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// query_into writes all unique items intersecting query into dst[0..n], returning n.
// Fails atomically (leaving dst unchanged) on unit mismatch, max_query_cells exceeded, or dst too small.
pub fn (g &Grid[T]) query_into(query Bounds2, mut dst []GridHit[T]) !int {
	_ = g
	_ = query
	_ = dst
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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
