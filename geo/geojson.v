module geo

import base.errors
import codec.json as cjson
import io
import math
import os

@[inline]
fn clone_str_safe(s string) string {
	if s == '' {
		return ''
	}
	return s.clone()
}

@[inline]
fn free_str_safe(s string) {
	if s != '' {
		unsafe { s.free() }
	}
}

// GeoJsonLimits specifies explicit positive resource bounds for RFC 7946 GeoJSON parsing,
// file reading, and encoding. Zero value fails validate().
pub struct GeoJsonLimits {
pub:
	json_limits             cjson.JsonLimits
	max_features            int
	max_coords_per_geometry int
	max_rings_per_polygon   int
	max_properties          int
}

// validate verifies nested json_limits and strictly positive GeoJSON structural limits.
pub fn (l GeoJsonLimits) validate() ! {
	l.json_limits.validate() or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_config, .invalid_input, 'invalid nested json_limits')
	}
	if l.max_features <= 0 || l.max_coords_per_geometry <= 0 || l.max_rings_per_polygon <= 0
		|| l.max_properties <= 0 {
		return errors.new_literal(err_invalid_config, .invalid_input, 'geojson structural limits must be > 0')
	}
}

// GeometryKind identifies an RFC 7946 GeoJSON geometry variant.
// Zero value .unset fails closed.
pub enum GeometryKind {
	unset
	point
	multi_point
	line_string
	polygon
}

// PropertyKind identifies the typed scalar value of a FeatureProperty.
// Zero value .unset fails closed.
pub enum PropertyKind {
	unset
	null_val
	bool_val
	i64_val
	f64_val
	string_val
}

// GeoGeometry is a single-owner RFC 7946 geometry with explicit CRS84 coordinates in flat storage.
// Call destroy() idempotently under -gc none.
pub struct GeoGeometry {
mut:
	k            GeometryKind
	crs_val      Crs
	coords       []GeoPoint
	ring_offsets []int
	valid        bool
}

// is_valid reports whether g is a validly constructed, non-destroyed GeoGeometry.
pub fn (g &GeoGeometry) is_valid() bool {
	return g.valid && g.k != .unset && g.crs_val.is_valid()
}

// kind returns the GeometryKind of g.
pub fn (g &GeoGeometry) kind() GeometryKind {
	return g.k
}

// crs returns the explicit Crs of g (OGC:CRS84 for RFC 7946 GeoJSON).
pub fn (g &GeoGeometry) crs() Crs {
	return g.crs_val
}

// coord_count returns the total number of coordinate positions stored in g.
pub fn (g &GeoGeometry) coord_count() int {
	if !g.is_valid() {
		return 0
	}
	return g.coords.len
}

// coords_view returns a non-owning borrowed slice of all flat coordinates in g.
pub fn (g &GeoGeometry) coords_view() []GeoPoint {
	if !g.is_valid() {
		return []GeoPoint{}
	}
	return g.coords
}

// ring_count returns the number of linear rings for .polygon geometries (0 otherwise).
pub fn (g &GeoGeometry) ring_count() int {
	if !g.is_valid() || g.k != .polygon || g.ring_offsets.len < 2 {
		return 0
	}
	return g.ring_offsets.len - 1
}

// ring_view returns a non-owning read-only borrowed slice of ring index (0 = exterior ring, > 0 = holes).
// Callers must neither mutate nor free the returned slice.
pub fn (g &GeoGeometry) ring_view(index int) ![]GeoPoint {
	if !g.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geometry')
	}
	if g.k != .polygon {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geometry is not a polygon')
	}
	if index < 0 || index >= g.ring_count() {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'polygon ring index out of bounds')
	}
	return g.coords[g.ring_offsets[index]..g.ring_offsets[index + 1]]
}

// new_geo_point_geometry constructs a single-owner CRS84 Point GeoGeometry (call destroy() under -gc none).
pub fn new_geo_point_geometry(pt GeoPoint) !GeoGeometry {
	if !pt.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geo point')
	}
	if pt.crs_val.kind() != .crs84 {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'RFC 7946 GeoJSON requires OGC:CRS84')
	}
	coords := []GeoPoint{len: 1, init: pt}
	return GeoGeometry{
		k:       .point
		crs_val: crs_wgs84_lon_lat()
		coords:  coords
		valid:   true
	}
}

// new_geo_multi_point_geometry constructs a single-owner CRS84 MultiPoint GeoGeometry (>= 1 position).
pub fn new_geo_multi_point_geometry(coords []GeoPoint) !GeoGeometry {
	if coords.len < 1 {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'MultiPoint requires at least 1 position')
	}
	for i := 0; i < coords.len; i++ {
		if !coords[i].is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized coordinate in MultiPoint')
		}
		if coords[i].crs_val.kind() != .crs84 {
			return errors.new_literal(err_invalid_crs, .invalid_input, 'RFC 7946 GeoJSON requires OGC:CRS84')
		}
	}
	mut out := []GeoPoint{len: coords.len}
	for i := 0; i < coords.len; i++ {
		out[i] = coords[i]
	}
	return GeoGeometry{
		k:       .multi_point
		crs_val: crs_wgs84_lon_lat()
		coords:  out
		valid:   true
	}
}

// new_geo_line_string_geometry constructs a single-owner CRS84 LineString GeoGeometry (>= 2 positions).
pub fn new_geo_line_string_geometry(coords []GeoPoint) !GeoGeometry {
	if coords.len < 2 {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'LineString requires at least 2 positions')
	}
	for i := 0; i < coords.len; i++ {
		if !coords[i].is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized coordinate in LineString')
		}
		if coords[i].crs_val.kind() != .crs84 {
			return errors.new_literal(err_invalid_crs, .invalid_input, 'RFC 7946 GeoJSON requires OGC:CRS84')
		}
	}
	mut out := []GeoPoint{len: coords.len}
	for i := 0; i < coords.len; i++ {
		out[i] = coords[i]
	}
	return GeoGeometry{
		k:       .line_string
		crs_val: crs_wgs84_lon_lat()
		coords:  out
		valid:   true
	}
}

fn points_pos_equal(a GeoPoint, b GeoPoint) bool {
	if a.v0 != b.v0 || a.v1 != b.v1 || a.z_set != b.z_set {
		return false
	}
	if a.z_set && a.v2 != b.v2 {
		return false
	}
	return true
}

// new_geo_polygon_geometry constructs a single-owner CRS84 Polygon GeoGeometry from flat coords and ring_offsets
// (each ring must have >= 4 closed positions).
pub fn new_geo_polygon_geometry(coords []GeoPoint, ring_offsets []int) !GeoGeometry {
	if ring_offsets.len < 2 || ring_offsets[0] != 0
		|| ring_offsets[ring_offsets.len - 1] != coords.len {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid polygon ring_offsets')
	}
	for r := 0; r < ring_offsets.len - 1; r++ {
		s := ring_offsets[r]
		e := ring_offsets[r + 1]
		if s < 0 || e < s || e > coords.len || e - s < 4 {
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'polygon ring must have at least 4 positions')
		}
		for i := s; i < e; i++ {
			if !coords[i].is_valid() {
				return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized coordinate in Polygon')
			}
			if coords[i].crs_val.kind() != .crs84 {
				return errors.new_literal(err_invalid_crs, .invalid_input, 'RFC 7946 GeoJSON requires OGC:CRS84')
			}
		}
		if !points_pos_equal(coords[s], coords[e - 1]) {
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'polygon ring must be closed (first == last)')
		}
	}
	mut out_coords := []GeoPoint{len: coords.len}
	for i := 0; i < coords.len; i++ {
		out_coords[i] = coords[i]
	}
	mut out_offsets := []int{len: ring_offsets.len}
	for i := 0; i < ring_offsets.len; i++ {
		out_offsets[i] = ring_offsets[i]
	}
	return GeoGeometry{
		k:            .polygon
		crs_val:      crs_wgs84_lon_lat()
		coords:       out_coords
		ring_offsets: out_offsets
		valid:        true
	}
}

// destroy releases owned flat coordinate and ring-offset arrays idempotently under -gc none.
pub fn (mut g GeoGeometry) destroy() {
	if g.coords.cap > 0 {
		unsafe { g.coords.free() }
	}
	if g.ring_offsets.cap > 0 {
		unsafe { g.ring_offsets.free() }
	}
	g = GeoGeometry{}
}

// FeatureProperty is a single-owner typed key/value member of a GeoJSON Feature.properties object.
// Key and string accessors return borrowed views valid until destroy().
pub struct FeatureProperty {
mut:
	key_s string
	k     PropertyKind
	b_val bool
	i_val i64
	f_val f64
	s_val string
	valid bool
}

// is_valid reports whether p is validly initialized.
pub fn (p &FeatureProperty) is_valid() bool {
	return p.valid && p.k != .unset
}

// key returns a borrowed view of the property key name.
pub fn (p &FeatureProperty) key() string {
	return p.key_s
}

// kind returns the PropertyKind of p.
pub fn (p &FeatureProperty) kind() PropertyKind {
	return p.k
}

// as_bool returns the boolean value when kind() == .bool_val.
pub fn (p &FeatureProperty) as_bool() !bool {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized property')
	}
	if p.k != .bool_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'property is not bool')
	}
	return p.b_val
}

// as_i64 returns the signed 64-bit integer value when kind() == .i64_val.
pub fn (p &FeatureProperty) as_i64() !i64 {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized property')
	}
	if p.k != .i64_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'property is not i64')
	}
	return p.i_val
}

// as_f64 returns the finite f64 value when kind() == .f64_val or .i64_val.
pub fn (p &FeatureProperty) as_f64() !f64 {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized property')
	}
	if p.k == .f64_val {
		return p.f_val
	}
	if p.k == .i64_val {
		return f64(p.i_val)
	}
	return errors.new_literal(err_invalid_geojson, .invalid_input, 'property is not numeric')
}

// as_string returns a borrowed view of the string value when kind() == .string_val.
pub fn (p &FeatureProperty) as_string() !string {
	if !p.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized property')
	}
	if p.k != .string_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'property is not string')
	}
	return p.s_val
}

// new_property_string constructs an owned string FeatureProperty by cloning key and value.
pub fn new_property_string(key string, value string) !FeatureProperty {
	return FeatureProperty{
		key_s: clone_str_safe(key)
		k:     .string_val
		s_val: clone_str_safe(value)
		valid: true
	}
}

// new_property_i64 constructs an owned i64 FeatureProperty by cloning key.
pub fn new_property_i64(key string, value i64) !FeatureProperty {
	return FeatureProperty{
		key_s: clone_str_safe(key)
		k:     .i64_val
		i_val: value
		valid: true
	}
}

// new_property_f64 constructs an owned finite f64 FeatureProperty by cloning key.
pub fn new_property_f64(key string, value f64) !FeatureProperty {
	if math.is_nan(value) || math.is_inf(value, 0) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'property f64 value must be finite')
	}
	return FeatureProperty{
		key_s: clone_str_safe(key)
		k:     .f64_val
		f_val: value
		valid: true
	}
}

// new_property_bool constructs an owned bool FeatureProperty by cloning key.
pub fn new_property_bool(key string, value bool) !FeatureProperty {
	return FeatureProperty{
		key_s: clone_str_safe(key)
		k:     .bool_val
		b_val: value
		valid: true
	}
}

// destroy releases owned key and string value storage idempotently under -gc none.
pub fn (mut p FeatureProperty) destroy() {
	if p.key_s.len > 0 {
		unsafe { p.key_s.free() }
	}
	if p.k == .string_val && p.s_val.len > 0 {
		unsafe { p.s_val.free() }
	}
	p = FeatureProperty{}
}

// Feature is a single-owner RFC 7946 GeoJSON Feature carrying explicit CRS84 geometry, optional ID,
// optional GeoBounds, and typed scalar properties. Call destroy() idempotently under -gc none.
pub struct Feature {
mut:
	id_s     string
	has_id_v bool
	crs_val  Crs
	geom     GeoGeometry
	bbox_v   GeoBounds
	has_bbox bool
	props    []FeatureProperty
	valid    bool
}

// is_valid reports whether f is validly initialized.
pub fn (f &Feature) is_valid() bool {
	return f.valid && f.crs_val.is_valid() && f.geom.is_valid()
}

// crs returns the explicit Crs of f.
pub fn (f &Feature) crs() Crs {
	return f.crs_val
}

// has_id reports whether f carries an explicit GeoJSON feature id.
pub fn (f &Feature) has_id() bool {
	return f.valid && f.has_id_v
}

// id returns a borrowed view of f's id string (empty when !has_id()).
pub fn (f &Feature) id() string {
	return f.id_s
}

// geometry returns a read-only reference to f's GeoGeometry (valid while f lives).
pub fn (f &Feature) geometry() &GeoGeometry {
	return &f.geom
}

// has_bbox reports whether f carries an explicit validated GeoBounds.
pub fn (f &Feature) has_bbox() bool {
	return f.valid && f.has_bbox
}

// bbox returns the feature GeoBounds when has_bbox() is true.
pub fn (f &Feature) bbox() ?GeoBounds {
	if !f.valid || !f.has_bbox {
		return none
	}
	return f.bbox_v
}

// property_count returns the number of properties attached to f.
pub fn (f &Feature) property_count() int {
	if !f.valid {
		return 0
	}
	return f.props.len
}

// property_at returns a borrowed reference to property index (valid while f lives).
pub fn (f &Feature) property_at(index int) !&FeatureProperty {
	if !f.valid {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized feature')
	}
	if index < 0 || index >= f.props.len {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'property index out of bounds')
	}
	return &f.props[index]
}

fn clone_geometry(g &GeoGeometry) GeoGeometry {
	mut out_coords := []GeoPoint{len: g.coords.len}
	for i := 0; i < g.coords.len; i++ {
		out_coords[i] = g.coords[i]
	}
	mut out_offsets := []int{len: g.ring_offsets.len}
	for i := 0; i < g.ring_offsets.len; i++ {
		out_offsets[i] = g.ring_offsets[i]
	}
	return GeoGeometry{
		k:            g.k
		crs_val:      g.crs_val
		coords:       out_coords
		ring_offsets: out_offsets
		valid:        true
	}
}

fn clone_property(p &FeatureProperty) FeatureProperty {
	return FeatureProperty{
		key_s: clone_str_safe(p.key_s)
		k:     p.k
		b_val: p.b_val
		i_val: p.i_val
		f_val: p.f_val
		s_val: if p.k == .string_val { clone_str_safe(p.s_val) } else { '' }
		valid: true
	}
}

fn clone_feature(f &Feature) Feature {
	mut out_props := []FeatureProperty{cap: f.props.len}
	for i := 0; i < f.props.len; i++ {
		out_props << clone_property(&f.props[i])
	}
	return Feature{
		id_s:     if f.has_id_v { clone_str_safe(f.id_s) } else { '' }
		has_id_v: f.has_id_v
		crs_val:  f.crs_val
		geom:     clone_geometry(&f.geom)
		bbox_v:   f.bbox_v
		has_bbox: f.has_bbox
		props:    out_props
		valid:    true
	}
}

// new_feature constructs a single-owner CRS84 Feature by deep-cloning geom and props.
pub fn new_feature(id string, has_id bool, geom &GeoGeometry, props []FeatureProperty) !Feature {
	if !geom.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized geometry')
	}
	if geom.crs_val.kind() != .crs84 {
		return errors.new_literal(err_invalid_crs, .invalid_input, 'RFC 7946 Feature requires OGC:CRS84')
	}
	for i := 0; i < props.len; i++ {
		if !props[i].is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized feature property')
		}
		for j := i + 1; j < props.len; j++ {
			if props[i].key_s == props[j].key_s {
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'duplicate feature property key')
			}
		}
	}
	mut out_props := []FeatureProperty{cap: props.len}
	for i := 0; i < props.len; i++ {
		out_props << clone_property(&props[i])
	}
	return Feature{
		id_s:     if has_id { clone_str_safe(id) } else { '' }
		has_id_v: has_id
		crs_val:  crs_wgs84_lon_lat()
		geom:     clone_geometry(geom)
		props:    out_props
		valid:    true
	}
}

// destroy releases owned geometry, id, and properties idempotently under -gc none.
pub fn (mut f Feature) destroy() {
	if f.has_id_v && f.id_s.len > 0 {
		unsafe { f.id_s.free() }
	}
	f.geom.destroy()
	for i := 0; i < f.props.len; i++ {
		f.props[i].destroy()
	}
	if f.props.cap > 0 {
		unsafe { f.props.free() }
	}
	f = Feature{}
}

// FeatureCollection is a single-owner RFC 7946 GeoJSON FeatureCollection with explicit CRS84.
// Call destroy() idempotently under -gc none; zero value fails closed.
pub struct FeatureCollection {
mut:
	crs_val  Crs
	features []Feature
	bbox_v   GeoBounds
	has_bbox bool
	valid    bool
}

// is_valid reports whether fc is validly initialized and not destroyed.
pub fn (fc &FeatureCollection) is_valid() bool {
	return fc.valid && fc.crs_val.is_valid()
}

// crs returns the explicit Crs of fc (OGC:CRS84).
pub fn (fc &FeatureCollection) crs() Crs {
	return fc.crs_val
}

// len returns the number of features in fc (0 if invalid).
pub fn (fc &FeatureCollection) len() int {
	if !fc.valid {
		return 0
	}
	return fc.features.len
}

// feature_at returns a borrowed reference to the feature at index (valid while fc lives).
pub fn (fc &FeatureCollection) feature_at(index int) !&Feature {
	if !fc.valid {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized feature collection')
	}
	if index < 0 || index >= fc.features.len {
		return errors.new_literal(err_out_of_bounds, .invalid_input, 'feature index out of bounds')
	}
	return &fc.features[index]
}

// new_feature_collection constructs a single-owner CRS84 FeatureCollection by deep-cloning features.
pub fn new_feature_collection(features []Feature) !FeatureCollection {
	for i := 0; i < features.len; i++ {
		if !features[i].is_valid() {
			return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized feature')
		}
		if features[i].crs_val.kind() != .crs84 {
			return errors.new_literal(err_invalid_crs, .invalid_input, 'RFC 7946 FeatureCollection requires OGC:CRS84')
		}
	}
	mut out := []Feature{cap: features.len}
	for i := 0; i < features.len; i++ {
		out << clone_feature(&features[i])
	}
	return FeatureCollection{
		crs_val:  crs_wgs84_lon_lat()
		features: out
		valid:    true
	}
}

// destroy releases all owned features and nested storage idempotently under -gc none.
pub fn (mut fc FeatureCollection) destroy() {
	for i := 0; i < fc.features.len; i++ {
		fc.features[i].destroy()
	}
	if fc.features.cap > 0 {
		unsafe { fc.features.free() }
	}
	fc = FeatureCollection{}
}

fn view_num(v cjson.JsonView) !f64 {
	if v.kind() != .number_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'expected numeric geojson coordinate')
	}
	val := v.as_f64() or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid numeric geojson value')
	}
	if math.is_nan(val) || math.is_inf(val, 0) {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'geojson number must be finite')
	}
	return val
}

fn view_str(v cjson.JsonView) !string {
	if v.kind() != .string_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'expected string value in geojson')
	}
	s := v.as_string() or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid string in geojson')
	}
	return s
}

fn hex_nibble(b u8) u32 {
	if b >= `0` && b <= `9` {
		return u32(b - `0`)
	}
	if b >= `a` && b <= `f` {
		return u32(b - `a`) + 10
	}
	return u32(b - `A`) + 10
}

fn append_utf8_cp(mut out []u8, cp u32) {
	if cp <= 0x7f {
		out << u8(cp)
	} else if cp <= 0x7ff {
		out << u8(0xc0 | (cp >> 6))
		out << u8(0x80 | (cp & 0x3f))
	} else if cp <= 0xffff {
		out << u8(0xe0 | (cp >> 12))
		out << u8(0x80 | ((cp >> 6) & 0x3f))
		out << u8(0x80 | (cp & 0x3f))
	} else {
		out << u8(0xf0 | (cp >> 18))
		out << u8(0x80 | ((cp >> 12) & 0x3f))
		out << u8(0x80 | ((cp >> 6) & 0x3f))
		out << u8(0x80 | (cp & 0x3f))
	}
}

fn decode_json_key(raw []u8) !string {
	if raw.len < 2 || raw[0] != `"` || raw[raw.len - 1] != `"` {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid geojson property key')
	}
	if raw.len == 2 {
		return ''
	}
	body := raw[1..raw.len - 1]
	mut out := []u8{cap: body.len}
	mut i := 0
	for i < body.len {
		b := body[i]
		if b != `\\` {
			out << b
			i++
			continue
		}
		i++
		if i >= body.len {
			unsafe { out.free() }
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid escape in geojson key')
		}
		esc := body[i]
		i++
		match esc {
			`"`, `\\`, `/` {
				out << esc
			}
			`b` {
				out << u8(0x08)
			}
			`f` {
				out << u8(0x0c)
			}
			`n` {
				out << u8(0x0a)
			}
			`r` {
				out << u8(0x0d)
			}
			`t` {
				out << u8(0x09)
			}
			`u` {
				if body.len - i < 4 {
					unsafe { out.free() }
					return errors.new_literal(err_invalid_geojson, .invalid_input, 'truncated unicode escape in key')
				}
				hi := (hex_nibble(body[i]) << 12) | (hex_nibble(body[i + 1]) << 8) | (hex_nibble(body[i + 2]) << 4) | hex_nibble(body[i + 3])
				i += 4
				mut cp := hi
				if hi >= 0xd800 && hi <= 0xdbff && body.len - i >= 6 && body[i] == `\\`
					&& body[i + 1] == `u` {
					lo := (hex_nibble(body[i + 2]) << 12) | (hex_nibble(body[i + 3]) << 8) | (hex_nibble(body[i + 4]) << 4) | hex_nibble(body[i + 5])
					i += 6
					cp = u32(0x10000) + ((hi - u32(0xd800)) << 10) + (lo - u32(0xdc00))
				}
				append_utf8_cp(mut out, cp)
			}
			else {
				unsafe { out.free() }
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid escape in geojson key')
			}
		}
	}
	if out.len == 0 {
		unsafe { out.free() }
		return ''
	}
	res := out.bytestr()
	unsafe { out.free() }
	return res
}

fn parse_geojson_position(v cjson.JsonView) !GeoPoint {
	if v.kind() != .array_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geojson position must be an array')
	}
	n := v.len()
	if n != 2 && n != 3 {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geojson position must have 2 or 3 numbers')
	}
	v0 := v.at(0) or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'missing lon')
	}
	v1 := v.at(1) or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'missing lat')
	}
	lon := view_num(v0)!
	lat := view_num(v1)!
	if n == 2 {
		return new_geo_point(crs_wgs84_lon_lat(), lon, lat)
	}
	v2 := v.at(2) or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'missing elevation')
	}
	elev := view_num(v2)!
	return new_geo_point_3d(crs_wgs84_lon_lat(), lon, lat, elev)
}

fn parse_geojson_bbox(v cjson.JsonView) !GeoBounds {
	if v.kind() != .array_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geojson bbox must be an array')
	}
	if v.len() != 4 {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geojson bbox must have 4 numbers')
	}
	vw := v.at(0) or { return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid bbox') }
	vs := v.at(1) or { return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid bbox') }
	ve := v.at(2) or { return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid bbox') }
	vn := v.at(3) or { return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid bbox') }
	return new_geo_bounds(crs_wgs84_lon_lat(), view_num(vs)!, view_num(vn)!, view_num(vw)!,
		view_num(ve)!)
}

fn parse_geojson_geometry(gv cjson.JsonView, limits GeoJsonLimits) !GeoGeometry {
	if gv.kind() != .object_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geometry must be a json object')
	}
	if _ := gv.get('crs') {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'legacy geojson crs member is unsupported')
	}
	tv := gv.get('type') or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geometry missing type')
	}
	gtype := view_str(tv)!
	defer {
		free_str_safe(gtype)
	}
	cv := gv.get('coordinates') or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geometry missing coordinates')
	}
	if cv.kind() != .array_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geometry coordinates must be an array')
	}
	if gtype == 'Point' {
		pt := parse_geojson_position(cv)!
		return new_geo_point_geometry(pt)
	}
	if gtype == 'MultiPoint' {
		n := cv.len()
		if n < 1 {
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'MultiPoint must have at least 1 position')
		}
		if n > limits.max_coords_per_geometry {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'MultiPoint exceeds max_coords_per_geometry')
		}
		mut coords := []GeoPoint{cap: n}
		defer {
			unsafe { coords.free() }
		}
		for i := 0; i < n; i++ {
			pv := cv.at(i) or {
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid MultiPoint position')
			}
			coords << parse_geojson_position(pv)!
		}
		return new_geo_multi_point_geometry(coords)
	}
	if gtype == 'LineString' {
		n := cv.len()
		if n < 2 {
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'LineString must have at least 2 positions')
		}
		if n > limits.max_coords_per_geometry {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'LineString exceeds max_coords_per_geometry')
		}
		mut coords := []GeoPoint{cap: n}
		defer {
			unsafe { coords.free() }
		}
		for i := 0; i < n; i++ {
			pv := cv.at(i) or {
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid LineString position')
			}
			coords << parse_geojson_position(pv)!
		}
		return new_geo_line_string_geometry(coords)
	}
	if gtype == 'Polygon' {
		num_rings := cv.len()
		if num_rings < 1 {
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'Polygon must have at least 1 ring')
		}
		if num_rings > limits.max_rings_per_polygon {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon exceeds max_rings_per_polygon')
		}
		mut total_coords := 0
		for r := 0; r < num_rings; r++ {
			rv := cv.at(r) or {
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid Polygon ring')
			}
			if rv.kind() != .array_val || rv.len() < 4 {
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'Polygon ring must have at least 4 positions')
			}
			total_coords += rv.len()
			if total_coords > limits.max_coords_per_geometry {
				return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon exceeds max_coords_per_geometry')
			}
		}
		mut coords := []GeoPoint{cap: total_coords}
		mut offsets := []int{cap: num_rings + 1}
		defer {
			unsafe {
				coords.free()
				offsets.free()
			}
		}
		offsets << 0
		for r := 0; r < num_rings; r++ {
			rv := cv.at(r) or {
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid Polygon ring')
			}
			rlen := rv.len()
			for i := 0; i < rlen; i++ {
				pv := rv.at(i) or {
					return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid Polygon position')
				}
				coords << parse_geojson_position(pv)!
			}
			offsets << coords.len
		}
		return new_geo_polygon_geometry(coords, offsets)
	}
	return errors.new_literal(err_invalid_geojson, .invalid_input, 'unsupported geojson geometry type')
}

fn destroy_props_slice(mut props []FeatureProperty) {
	for i := 0; i < props.len; i++ {
		props[i].destroy()
	}
	if props.cap > 0 {
		unsafe { props.free() }
	}
}

fn destroy_features_slice(mut features []Feature) {
	for i := 0; i < features.len; i++ {
		features[i].destroy()
	}
	if features.cap > 0 {
		unsafe { features.free() }
	}
}

fn parse_geojson_props_tok(mut tok cjson.Tokenizer, pv cjson.JsonView, raw []u8) ![]FeatureProperty {
	n := pv.len()
	mut props := []FeatureProperty{cap: n}
	for {
		t, has_next := tok.next() or {
			destroy_props_slice(mut props)
			errors.destroy_error(err)
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'failed to tokenize properties')
		}
		if !has_next {
			break
		}
		if t.kind == .key_name && t.depth == 1 {
			key := decode_json_key(raw[t.start..t.end]) or {
				destroy_props_slice(mut props)
				return err
			}
			mut dup_found := false
			for i := 0; i < props.len; i++ {
				if props[i].key_s == key {
					dup_found = true
					break
				}
			}
			if dup_found {
				free_str_safe(key)
				continue
			}
			val_view := pv.get(key) or {
				free_str_safe(key)
				destroy_props_slice(mut props)
				return errors.new_literal(err_invalid_geojson, .invalid_input, 'missing property value')
			}
			match val_view.kind() {
				.null_val {
					props << FeatureProperty{
						key_s: key
						k:     .null_val
						valid: true
					}
				}
				.bool_val {
					b := val_view.as_bool() or {
						free_str_safe(key)
						destroy_props_slice(mut props)
						errors.destroy_error(err)
						return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid bool property')
					}
					props << FeatureProperty{
						key_s: key
						k:     .bool_val
						b_val: b
						valid: true
					}
				}
				.number_val {
					if iv := val_view.as_i64() {
						props << FeatureProperty{
							key_s: key
							k:     .i64_val
							i_val: iv
							valid: true
						}
					} else {
						errors.destroy_error(err)
						fv := val_view.as_f64() or {
							free_str_safe(key)
							destroy_props_slice(mut props)
							errors.destroy_error(err)
							return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid numeric property')
						}
						if math.is_nan(fv) || math.is_inf(fv, 0) {
							free_str_safe(key)
							destroy_props_slice(mut props)
							return errors.new_literal(err_invalid_coords, .invalid_input, 'property float must be finite')
						}
						props << FeatureProperty{
							key_s: key
							k:     .f64_val
							f_val: fv
							valid: true
						}
					}
				}
				.string_val {
					sv := view_str(val_view) or {
						free_str_safe(key)
						destroy_props_slice(mut props)
						return err
					}
					props << FeatureProperty{
						key_s: key
						k:     .string_val
						s_val: sv
						valid: true
					}
				}
				else {
					free_str_safe(key)
					destroy_props_slice(mut props)
					return errors.new_literal(err_invalid_geojson, .invalid_input, 'nested object or array property is unsupported')
				}
			}
		}
	}
	return props
}

fn parse_geojson_properties(pv cjson.JsonView, limits GeoJsonLimits) ![]FeatureProperty {
	if pv.kind() == .null_val {
		return []FeatureProperty{}
	}
	if pv.kind() != .object_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'feature properties must be object or null')
	}
	n := pv.len()
	if n > limits.max_properties {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'feature properties exceed max_properties')
	}
	if n == 0 {
		return []FeatureProperty{}
	}
	raw := pv.raw_bytes() or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid properties slice')
	}
	mut tok := cjson.new_tokenizer(raw, limits.json_limits) or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid properties tokens')
	}
	return parse_geojson_props_tok(mut tok, pv, raw)
}

fn parse_geojson_feature(fv cjson.JsonView, limits GeoJsonLimits) !Feature {
	if fv.kind() != .object_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'feature must be a json object')
	}
	if _ := fv.get('crs') {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'legacy geojson crs member is unsupported')
	}
	tv := fv.get('type') or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'feature missing type')
	}
	ftype := view_str(tv)!
	is_feat := ftype == 'Feature'
	free_str_safe(ftype)
	if !is_feat {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'expected Feature type')
	}
	mut has_id := false
	mut id_s := ''
	if iv := fv.get('id') {
		if iv.kind() != .string_val {
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'feature id must be a string')
		}
		id_s = view_str(iv)!
		has_id = true
	}
	mut has_bbox := false
	mut bbox_v := GeoBounds{}
	if bv := fv.get('bbox') {
		bbox_v = parse_geojson_bbox(bv) or {
			if has_id {
				free_str_safe(id_s)
			}
			return err
		}
		has_bbox = true
	}
	gv := fv.get('geometry') or {
		if has_id {
			free_str_safe(id_s)
		}
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'feature missing geometry')
	}
	mut geom := parse_geojson_geometry(gv, limits) or {
		if has_id {
			free_str_safe(id_s)
		}
		return err
	}
	pv := fv.get('properties') or {
		geom.destroy()
		if has_id {
			free_str_safe(id_s)
		}
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'feature missing properties')
	}
	props := parse_geojson_properties(pv, limits) or {
		geom.destroy()
		if has_id {
			free_str_safe(id_s)
		}
		return err
	}
	return Feature{
		id_s:     id_s
		has_id_v: has_id
		crs_val:  crs_wgs84_lon_lat()
		geom:     geom
		bbox_v:   bbox_v
		has_bbox: has_bbox
		props:    props
		valid:    true
	}
}

fn parse_geojson_doc(mut doc cjson.JsonDocument, limits GeoJsonLimits) !FeatureCollection {
	root := doc.root() or {
		errors.destroy_error(err)
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'missing geojson root')
	}
	if root.kind() != .object_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geojson root must be an object')
	}
	if _ := root.get('crs') {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'legacy geojson crs member is unsupported')
	}
	tv := root.get('type') or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'geojson root missing type')
	}
	rtype := view_str(tv)!
	is_fc := rtype == 'FeatureCollection'
	is_f := rtype == 'Feature'
	free_str_safe(rtype)
	if is_f {
		feat := parse_geojson_feature(root, limits)!
		mut features := []Feature{cap: 1}
		features << feat
		return FeatureCollection{
			crs_val:  crs_wgs84_lon_lat()
			features: features
			valid:    true
		}
	}
	if !is_fc {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'unsupported geojson root type')
	}
	mut has_bbox := false
	mut bbox_v := GeoBounds{}
	if bv := root.get('bbox') {
		bbox_v = parse_geojson_bbox(bv)!
		has_bbox = true
	}
	fsv := root.get('features') or {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'FeatureCollection missing features')
	}
	if fsv.kind() != .array_val {
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'FeatureCollection features must be an array')
	}
	n := fsv.len()
	if n > limits.max_features {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'feature count exceeds max_features')
	}
	mut features := []Feature{cap: n}
	for i := 0; i < n; i++ {
		fv := fsv.at(i) or {
			destroy_features_slice(mut features)
			return errors.new_literal(err_invalid_geojson, .invalid_input, 'missing feature element')
		}
		feat := parse_geojson_feature(fv, limits) or {
			destroy_features_slice(mut features)
			return err
		}
		features << feat
	}
	return FeatureCollection{
		crs_val:  crs_wgs84_lon_lat()
		features: features
		bbox_v:   bbox_v
		has_bbox: has_bbox
		valid:    true
	}
}

// parse_geojson parses the supported RFC 7946 GeoJSON subset (FeatureCollection or single Feature
// normalized into a 1-feature FeatureCollection; Point, MultiPoint, LineString, Polygon with holes;
// string IDs; scalar properties) via codec.json under explicit GeoJsonLimits and DuplicateKeyPolicy.
// Unsupported forms (MultiLineString, MultiPolygon, GeometryCollection, null geometry, numeric ID,
// nested property objects/arrays) fail closed with err_invalid_geojson.
pub fn parse_geojson(input []u8, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection {
	limits.validate()!
	if dup_policy == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'duplicate key policy must not be unset')
	}
	mut doc := cjson.parse(input, limits.json_limits, dup_policy) or {
		code := errors.code_of(err)
		errors.destroy_error(err)
		if code == cjson.err_limit_exceeded || code == cjson.err_depth_exceeded {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'geojson exceeds json limits')
		}
		return errors.new_literal(err_invalid_geojson, .invalid_input, 'invalid geojson input')
	}
	res := parse_geojson_doc(mut doc, limits) or {
		doc.destroy()
		return err
	}
	doc.destroy()
	return res
}

fn read_geojson_file(mut f os.File, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection {
	max_b := int(limits.json_limits.max_bytes)
	limit_plus_one := max_b + 1
	mut cap_b := if limit_plus_one < 4096 { limit_plus_one } else { 4096 }
	mut buf := []u8{len: cap_b}
	mut total := 0
	for total < limit_plus_one {
		if total == cap_b {
			next_cap := if cap_b > limit_plus_one / 2 { limit_plus_one } else { cap_b * 2 }
			mut next_buf := []u8{len: next_cap}
			for i := 0; i < total; i++ {
				next_buf[i] = buf[i]
			}
			unsafe {
				buf.free()
				buf = next_buf
			}
			cap_b = next_cap
		}
		n := f.read(mut buf[total..cap_b]) or {
			is_eof := err is os.Eof || err is io.Eof
			if is_eof {
				unsafe { free(err._object) }
				break
			}
			msg := err.msg()
			unsafe {
				err.free()
				if msg.len > 0 {
					msg.free()
				}
				buf.free()
			}
			return errors.new_literal(err_io, .unavailable, 'failed to read geojson file')
		}
		if n == 0 {
			break
		}
		total += n
	}
	if total > max_b {
		unsafe { buf.free() }
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'geojson file exceeds max_bytes')
	}
	res := parse_geojson(buf[..total], limits, dup_policy) or {
		unsafe { buf.free() }
		return err
	}
	unsafe { buf.free() }
	return res
}

// read_geojson reads a bounded GeoJSON file (enforcing limits.json_limits.max_bytes incrementally via
// os.open without os.stat and probing one extra byte so oversize files never parse as truncated prefixes)
// and parses it via parse_geojson. Single-owner result; call destroy() under -gc none.
pub fn read_geojson(path string, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection {
	limits.validate()!
	if dup_policy == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'duplicate key policy must not be unset')
	}
	if path == '' {
		return errors.new_literal(err_io, .invalid_input, 'empty geojson path')
	}
	if limits.json_limits.max_bytes > u64(max_int - 1) {
		return errors.new_literal(err_overflow, .invalid_input, 'max_bytes exceeds readable buffer limit')
	}
	mut f := os.open(path) or {
		msg := err.msg()
		unsafe {
			err.free()
			if msg.len > 0 {
				msg.free()
			}
		}
		return errors.new_literal(err_io, .unavailable, 'failed to open geojson file')
	}
	res := read_geojson_file(mut f, limits, dup_policy) or {
		f.close()
		return err
	}
	f.close()
	return res
}

fn write_geojson_position(mut enc cjson.OwnedEncoder, pt GeoPoint) ! {
	enc.begin_array()!
	enc.write_f64(pt.v0)!
	enc.write_f64(pt.v1)!
	if pt.z_set {
		enc.write_f64(pt.v2)!
	}
	enc.end_array()!
}

fn write_geojson_bbox(mut enc cjson.OwnedEncoder, b GeoBounds) ! {
	enc.write_key('bbox')!
	enc.begin_array()!
	enc.write_f64(b.west_v)!
	enc.write_f64(b.south_v)!
	enc.write_f64(b.east_v)!
	enc.write_f64(b.north_v)!
	enc.end_array()!
}

fn write_geojson_geometry(mut enc cjson.OwnedEncoder, g &GeoGeometry, limits GeoJsonLimits) ! {
	enc.begin_object()!
	enc.write_key('type')!
	match g.k {
		.point {
			enc.write_string('Point')!
			enc.write_key('coordinates')!
			write_geojson_position(mut enc, g.coords[0])!
		}
		.multi_point {
			if g.coords.len > limits.max_coords_per_geometry {
				return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'MultiPoint exceeds max_coords_per_geometry')
			}
			enc.write_string('MultiPoint')!
			enc.write_key('coordinates')!
			enc.begin_array()!
			for i := 0; i < g.coords.len; i++ {
				write_geojson_position(mut enc, g.coords[i])!
			}
			enc.end_array()!
		}
		.line_string {
			if g.coords.len > limits.max_coords_per_geometry {
				return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'LineString exceeds max_coords_per_geometry')
			}
			enc.write_string('LineString')!
			enc.write_key('coordinates')!
			enc.begin_array()!
			for i := 0; i < g.coords.len; i++ {
				write_geojson_position(mut enc, g.coords[i])!
			}
			enc.end_array()!
		}
		.polygon {
			rc := g.ring_count()
			if rc > limits.max_rings_per_polygon {
				return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon exceeds max_rings_per_polygon')
			}
			if g.coords.len > limits.max_coords_per_geometry {
				return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon exceeds max_coords_per_geometry')
			}
			enc.write_string('Polygon')!
			enc.write_key('coordinates')!
			enc.begin_array()!
			for r := 0; r < rc; r++ {
				s := g.ring_offsets[r]
				e := g.ring_offsets[r + 1]
				enc.begin_array()!
				for i := s; i < e; i++ {
					write_geojson_position(mut enc, g.coords[i])!
				}
				enc.end_array()!
			}
			enc.end_array()!
		}
		.unset {
			return errors.new_literal(err_uninitialized, .invalid_input, 'unset geometry kind')
		}
	}
	enc.end_object()!
}

fn write_geojson_fc(mut enc cjson.OwnedEncoder, fc &FeatureCollection, limits GeoJsonLimits) ! {
	if fc.features.len > limits.max_features {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'feature count exceeds max_features')
	}
	enc.begin_object()!
	enc.write_key('type')!
	enc.write_string('FeatureCollection')!
	if fc.has_bbox {
		write_geojson_bbox(mut enc, fc.bbox_v)!
	}
	enc.write_key('features')!
	enc.begin_array()!
	for i := 0; i < fc.features.len; i++ {
		f := &fc.features[i]
		if f.props.len > limits.max_properties {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'feature properties exceed max_properties')
		}
		enc.begin_object()!
		enc.write_key('type')!
		enc.write_string('Feature')!
		if f.has_id_v {
			enc.write_key('id')!
			enc.write_string(f.id_s)!
		}
		if f.has_bbox {
			write_geojson_bbox(mut enc, f.bbox_v)!
		}
		enc.write_key('geometry')!
		write_geojson_geometry(mut enc, &f.geom, limits)!
		enc.write_key('properties')!
		enc.begin_object()!
		for j := 0; j < f.props.len; j++ {
			p := &f.props[j]
			enc.write_key(p.key_s)!
			match p.k {
				.null_val { enc.write_null()! }
				.bool_val { enc.write_bool(p.b_val)! }
				.i64_val { enc.write_i64(p.i_val)! }
				.f64_val { enc.write_f64(p.f_val)! }
				.string_val { enc.write_string(p.s_val)! }
				.unset {
					return errors.new_literal(err_uninitialized, .invalid_input, 'unset property')
				}
			}
		}
		enc.end_object()!
		enc.end_object()!
	}
	enc.end_array()!
	enc.end_object()!
	enc.finish()!
}

fn map_encode_err(err IError) IError {
	code := errors.code_of(err)
	errors.destroy_error(err)
	if code == cjson.err_buffer_too_small {
		return errors.new_literal(err_buffer_too_small, .limit_exceeded, 'geojson destination buffer too small')
	}
	if code == cjson.err_limit_exceeded || code == cjson.err_depth_exceeded {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'geojson exceeds json encoding limits')
	}
	if code == cjson.err_non_finite_float {
		return errors.new_literal(err_invalid_coords, .invalid_input, 'non-finite float in geojson')
	}
	return errors.new_literal(err_invalid_geojson, .invalid_input, 'failed to encode geojson')
}

fn check_geojson_member_limits(fc &FeatureCollection, limits GeoJsonLimits) ! {
	max_m := limits.json_limits.max_members
	root_members := 2 + if fc.has_bbox { 1 } else { 0 }
	if root_members > max_m {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'FeatureCollection exceeds max_members')
	}
	if fc.has_bbox && 4 > max_m {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'FeatureCollection bbox exceeds max_members')
	}
	if fc.features.len > limits.max_features || fc.features.len > max_m {
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'feature count exceeds limits')
	}
	for i := 0; i < fc.features.len; i++ {
		f := &fc.features[i]
		feat_members := 3 + (if f.has_id_v { 1 } else { 0 }) + (if f.has_bbox { 1 } else { 0 })
		if feat_members > max_m {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Feature exceeds max_members')
		}
		if f.has_bbox && 4 > max_m {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Feature bbox exceeds max_members')
		}
		if f.props.len > limits.max_properties || f.props.len > max_m {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'feature properties exceed limits')
		}
		if 2 > max_m {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Geometry exceeds max_members')
		}
		g := &f.geom
		match g.k {
			.point {
				pos_len := if g.coords[0].z_set { 3 } else { 2 }
				if pos_len > max_m {
					return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Point position exceeds max_members')
				}
			}
			.multi_point, .line_string {
				if g.coords.len > limits.max_coords_per_geometry || g.coords.len > max_m {
					return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'geometry coordinates exceed limits')
				}
				for k := 0; k < g.coords.len; k++ {
					pos_len := if g.coords[k].z_set { 3 } else { 2 }
					if pos_len > max_m {
						return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'position exceeds max_members')
					}
				}
			}
			.polygon {
				rc := g.ring_count()
				if rc > limits.max_rings_per_polygon || rc > max_m {
					return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon rings exceed limits')
				}
				if g.coords.len > limits.max_coords_per_geometry {
					return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon exceeds max_coords_per_geometry')
				}
				for r := 0; r < rc; r++ {
					rlen := g.ring_offsets[r + 1] - g.ring_offsets[r]
					if rlen > max_m {
						return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'Polygon ring exceeds max_members')
					}
					for k := g.ring_offsets[r]; k < g.ring_offsets[r + 1]; k++ {
						pos_len := if g.coords[k].z_set { 3 } else { 2 }
						if pos_len > max_m {
							return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'position exceeds max_members')
						}
					}
				}
			}
			.unset {
				return errors.new_literal(err_uninitialized, .invalid_input, 'unset geometry kind')
			}
		}
	}
}

// encode_geojson_into serializes fc as RFC 7946 GeoJSON into dst via a bounded scratch codec.json.OwnedEncoder.
// Copies into dst only after validating size and member limits so dst is untouched on error.
pub fn encode_geojson_into(fc &FeatureCollection, mut dst []u8, limits GeoJsonLimits, esc cjson.EscapePolicy) !int {
	if !fc.is_valid() {
		return errors.new_literal(err_uninitialized, .invalid_input, 'uninitialized feature collection')
	}
	limits.validate()!
	if esc == .unset {
		return errors.new_literal(err_invalid_config, .invalid_input, 'escape policy must not be unset')
	}
	check_geojson_member_limits(fc, limits)!
	max_b := if limits.json_limits.max_bytes > u64(max_int) {
		max_int
	} else {
		int(limits.json_limits.max_bytes)
	}
	mut cap_b := if dst.len > 4096 { dst.len } else { 4096 }
	if cap_b > max_b {
		cap_b = max_b
	}
	mut enc := cjson.new_encoder(cap_b, limits.json_limits, esc) or {
		return map_encode_err(err)
	}
	write_geojson_fc(mut enc, fc, limits) or {
		code := errors.code_of(err)
		enc.destroy()
		if code == err_limit_exceeded || code == err_uninitialized {
			return err
		}
		return map_encode_err(err)
	}
	n := enc.written_len()
	if n > dst.len {
		enc.destroy()
		return errors.new_literal(err_buffer_too_small, .limit_exceeded, 'geojson destination buffer too small')
	}
	view := enc.bytes_view()
	for i := 0; i < n; i++ {
		dst[i] = view[i]
	}
	enc.destroy()
	return n
}
