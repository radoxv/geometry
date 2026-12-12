module geo

import base.errors
import codec.json as cjson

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
	_ = pt
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// new_geo_line_string_geometry constructs a single-owner CRS84 LineString GeoGeometry (>= 2 positions).
pub fn new_geo_line_string_geometry(coords []GeoPoint) !GeoGeometry {
	_ = coords
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// new_geo_polygon_geometry constructs a single-owner CRS84 Polygon GeoGeometry from flat coords and ring_offsets
// (each ring must have >= 4 closed positions).
pub fn new_geo_polygon_geometry(coords []GeoPoint, ring_offsets []int) !GeoGeometry {
	_ = coords
	_ = ring_offsets
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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
	_ = key
	_ = value
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// new_property_i64 constructs an owned i64 FeatureProperty by cloning key.
pub fn new_property_i64(key string, value i64) !FeatureProperty {
	_ = key
	_ = value
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// new_property_f64 constructs an owned finite f64 FeatureProperty by cloning key.
pub fn new_property_f64(key string, value f64) !FeatureProperty {
	_ = key
	_ = value
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// new_property_bool constructs an owned bool FeatureProperty by cloning key.
pub fn new_property_bool(key string, value bool) !FeatureProperty {
	_ = key
	_ = value
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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

// new_feature constructs a single-owner CRS84 Feature by deep-cloning geom and props.
pub fn new_feature(id string, has_id bool, geom &GeoGeometry, props []FeatureProperty) !Feature {
	_ = id
	_ = has_id
	_ = geom
	_ = props
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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
	_ = features
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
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

// parse_geojson parses the supported RFC 7946 GeoJSON subset (FeatureCollection or single Feature
// normalized into a 1-feature FeatureCollection; Point, MultiPoint, LineString, Polygon with holes;
// string IDs; scalar properties) via codec.json under explicit GeoJsonLimits and DuplicateKeyPolicy.
// Unsupported forms (MultiLineString, MultiPolygon, GeometryCollection, null geometry, numeric ID,
// nested property objects/arrays) fail closed with err_invalid_geojson.
pub fn parse_geojson(input []u8, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection {
	limits.validate()!
	_ = input
	_ = dup_policy
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// read_geojson reads a bounded GeoJSON file (enforcing limits.json_limits.max_bytes incrementally via
// os.open without os.stat and probing one extra byte so oversize files never parse as truncated prefixes)
// and parses it via parse_geojson. Single-owner result; call destroy() under -gc none.
pub fn read_geojson(path string, limits GeoJsonLimits, dup_policy cjson.DuplicateKeyPolicy) !FeatureCollection {
	limits.validate()!
	_ = path
	_ = dup_policy
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}

// encode_geojson_into serializes fc as RFC 7946 GeoJSON into dst via codec.json.Encoder.
// Two-pass measure + write ensures dst is untouched if dst is too small or limits are exceeded.
pub fn encode_geojson_into(fc &FeatureCollection, mut dst []u8, limits GeoJsonLimits, esc cjson.EscapePolicy) !int {
	limits.validate()!
	_ = fc
	_ = dst
	_ = esc
	return errors.new_literal(err_stub_unimplemented, .internal, 'not implemented')
}
