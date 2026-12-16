module main

import base.errors
import drift_v
import geometry
import kernels.units
import math
import x.json2

fn decode_f64_any(any_val json2.Any) !f64 {
	match any_val {
		f64 { return any_val }
		i64 { return f64(any_val) }
		int { return f64(any_val) }
		else { return error('value is not numeric') }
	}
}

fn decode_f64_samples(any_val json2.Any) ![]f64 {
	arr := any_val as []json2.Any
	mut out := []f64{cap: arr.len}
	for item in arr {
		match item {
			f64 { out << item }
			i64 { out << f64(item) }
			int { out << f64(item) }
			else { return error('sample item is not numeric') }
		}
	}
	return out
}

fn orient_label(o geometry.Orientation) string {
	return match o {
		.unset { 'unset' }
		.clockwise { 'clockwise' }
		.collinear { 'collinear' }
		.counter_clockwise { 'counter_clockwise' }
	}
}

fn circle_label(r geometry.CircleRelation) string {
	return match r {
		.unset { 'unset' }
		.inside { 'inside' }
		.on_boundary { 'on_boundary' }
		.outside { 'outside' }
	}
}

fn loc_label(l geometry.PointLocation) string {
	return match l {
		.unset { 'unset' }
		.outside { 'outside' }
		.on_boundary { 'on_boundary' }
		.inside { 'inside' }
	}
}

fn sort_ints(mut a []int) {
	for i := 1; i < a.len; i++ {
		key := a[i]
		mut j := i - 1
		for j >= 0 && a[j] > key {
			a[j + 1] = a[j]
			j--
		}
		a[j + 1] = key
	}
}

fn check_poly_is_convex_int(p &geometry.Polygon2) !int {
	is_c := p.is_convex()!
	return if is_c { 1 } else { 0 }
}

fn check_sweep_has_int(segs []geometry.Segment2) !int {
	has := geometry.has_segment_intersections(segs)!
	return if has { 1 } else { 0 }
}

fn seg_inter_kind_label(k geometry.SegmentIntersectionKind) string {
	return match k {
		.unset { 'unset' }
		.disjoint { 'disjoint' }
		.proper { 'proper' }
		.touching { 'touching' }
		.collinear_overlap { 'collinear_overlap' }
	}
}

fn run_geometry_core_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	m := units.unit_meter()
	mm := units.unit_millimeter()
	km := units.unit_kilometer()

	mut ok := true
	mut err_code := ''
	mut category := ''
	mut int_out := i64(0)
	mut bool_out := false
	mut text_out := ''
	mut observed_writes := []string{cap: 2}
	mut index_before := 'none'
	mut index_after := 'none'
	mut dst_before := 'none'
	mut dst_after := 'none'
	defer {
		unsafe {
			if ctx.in_mutation && observed_writes.cap > 0 {
				observed_writes.free()
			}
			if index_before != 'none' {
				index_before.free()
			}
			if index_after != 'none' {
				index_after.free()
			}
			if dst_before != 'none' {
				dst_before.free()
			}
			if dst_after != 'none' {
				dst_after.free()
			}
		}
	}

	match op {
		'point_hypot_distance' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			scale := decode_f64_any(ctx.when_any(case_id, 'float_input')!)!
			defer {
				unsafe { s.free() }
			}
			a := geometry.new_point2(s[0], s[1], m)!
			b := geometry.new_point2(s[2], s[3], m)!
			d := a.distance(b)!
			a_big := geometry.new_point2(s[0] * scale, s[1] * scale, m)!
			b_big := geometry.new_point2(s[2] * scale, s[3] * scale, m)!
			d_big := a_big.distance(b_big)!
			b_km := b.convert(km)!
			a_km := a.convert(km)!
			d_km := a_km.distance(b_km)!
			bool_out = math.is_finite(d_big.value())
			text_out = '${d.value():.3f}|${d_big.value():.3e}|${d_km.value():.3f}'
		}
		'point_unit_mismatch' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			a := geometry.new_point2(s[0], s[1], m)!
			b := geometry.new_point2(s[2], s[3], mm)!
			if _ := a.distance(b) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'bounds_ops' {
			sa := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			sb := decode_f64_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe {
					sa.free()
					sb.free()
				}
			}
			ba := geometry.new_bounds2(sa[0], sa[1], sa[2], sa[3], m)!
			bb := geometry.new_bounds2(sb[0], sb[1], sb[2], sb[3], m)!
			ov := ba.intersects(bb)!
			inter, has_inter := ba.intersection(bb)!
			area := ba.area()!
			bool_out = ov && has_inter && area.unit().dimension().length == 2
			text_out = '${inter.min_x():.1f},${inter.min_y():.1f},${inter.max_x():.1f},${inter.max_y():.1f}|area=${area.value():.3f}'
		}
		'bounds_inverted' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			if _ := geometry.new_bounds2(s[0], s[1], s[2], s[3], m) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'orient2d_shewchuk' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			eps := decode_f64_any(ctx.when_any(case_id, 'float_input')!)!
			defer {
				unsafe { s.free() }
			}
			a := geometry.new_point2(s[0], s[1], m)!
			b := geometry.new_point2(s[2], s[3], m)!
			c := geometry.new_point2(s[4], s[5], m)!
			c_up := geometry.new_point2(s[4], s[5] + eps, m)!
			o0 := geometry.orient2d(a, b, c)!
			o1 := geometry.orient2d(a, b, c_up)!
			o2 := geometry.orient2d(a, c_up, b)!
			text_out = '${orient_label(o0)}|${orient_label(o1)}|${orient_label(o2)}'
		}
		'incircle_shewchuk' {
			sa := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			sb := decode_f64_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe {
					sa.free()
					sb.free()
				}
			}
			a := geometry.new_point2(sa[0], sa[1], m)!
			b := geometry.new_point2(sa[2], sa[3], m)!
			c := geometry.new_point2(sa[4], sa[5], m)!
			d0 := geometry.new_point2(sb[0], sb[1], m)!
			d1 := geometry.new_point2(sb[2], sb[3], m)!
			d2 := geometry.new_point2(sb[4], sb[5], m)!
			r0 := geometry.incircle(a, b, c, d0)!
			r0_perm := geometry.incircle(c, b, a, d0)!
			r1 := geometry.incircle(a, b, c, d1)!
			r2 := geometry.incircle(a, b, c, d2)!
			bool_out = r0 == r0_perm
			text_out = '${circle_label(r0)}|${circle_label(r1)}|${circle_label(r2)}'
		}
		'incircle_collinear' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			a := geometry.new_point2(s[0], s[1], m)!
			b := geometry.new_point2(s[2], s[3], m)!
			c := geometry.new_point2(s[4], s[5], m)!
			d := geometry.new_point2(s[6], s[7], m)!
			if _ := geometry.incircle(a, b, c, d) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'segment_and_polygon' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			p0 := geometry.new_point2(s[0], s[1], m)!
			p1 := geometry.new_point2(s[2], s[3], m)!
			p2 := geometry.new_point2(s[4], s[5], m)!
			p3 := geometry.new_point2(s[6], s[7], m)!
			d1 := geometry.new_segment2(p0, p2)!
			d2 := geometry.new_segment2(p1, p3)!
			si := geometry.segment_intersection(d1, d2)!
			ip := si.point() or { return error('expected proper crossing point') }
			verts := [p0, p1, p2, p3]
			defer {
				unsafe { verts.free() }
			}
			mut poly := geometry.new_polygon2(verts)!
			defer {
				poly.destroy()
			}
			in_loc := poly.contains_point(ip)!
			bd_loc := poly.contains_point(geometry.new_point2(2.0, 0.0, m)!)!
			out_loc := poly.contains_point(geometry.new_point2(5.0, 5.0, m)!)!
			area := poly.area()!
			wind := poly.winding()!
			hull_pts := [p0, p1, p2, p3, ip]
			defer {
				unsafe { hull_pts.free() }
			}
			mut hull := geometry.convex_hull(hull_pts)!
			defer {
				hull.destroy()
			}
			bool_out = si.kind() == .proper && wind == .counter_clockwise
			text_out = 'proper(${ip.x():.3f},${ip.y():.3f})|${loc_label(in_loc)}|${loc_label(bd_loc)}|${loc_label(out_loc)}|area=${area.value():.3f}|ccw|hull=${hull.len()}'
		}
		'grid_negative_coords' {
			cs := decode_f64_any(ctx.when_any(case_id, 'float_input')!)!
			q := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { q.free() }
			}
			mut g := geometry.new_grid[int](geometry.GridConfig{
				cell_size:       cs
				unit:            m
				max_items:       16
				bucket_count:    16
				max_item_cells:  32
				max_query_cells: 64
			})!
			defer {
				g.destroy()
			}
			mut dst := []geometry.GridHit[int]{len: 8}
			defer {
				unsafe { dst.free() }
			}
			index_before = 'len=${g.len()}'
			dst_before = 'id0=${dst[0].item}'
			g.insert(geometry.new_bounds2(-2.2, -1.5, -1.8, -0.5, m)!, 10)!
			g.insert(geometry.new_bounds2(-1.5, -0.8, -0.2, -0.1, m)!, 20)!
			g.insert(geometry.new_bounds2(0.1, 0.1, 0.8, 0.8, m)!, 30)!
			n := g.query_into(geometry.new_bounds2(q[0], q[1], q[2], q[3], m)!, mut dst)!
			mut ids := []int{cap: n}
			defer {
				unsafe { ids.free() }
			}
			for i := 0; i < n; i++ {
				ids << dst[i].item
			}
			sort_ints(mut ids)
			int_out = i64(n)
			text_out = '${ids[0]},${ids[1]}'
			index_after = 'len=${g.len()}'
			dst_after = 'id0=${dst[0].item}'
		}
		'grid_limit_rejected' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			mut g := geometry.new_grid[int](geometry.GridConfig{
				cell_size:       1.0
				unit:            m
				max_items:       lim
				bucket_count:    8
				max_item_cells:  16
				max_query_cells: 16
			})!
			defer {
				g.destroy()
			}
			g.insert(geometry.new_bounds2(0.0, 0.0, 0.5, 0.5, m)!, 1)!
			index_before = 'len=${g.len()}'
			if _ := g.insert(geometry.new_bounds2(1.0, 1.0, 1.5, 1.5, m)!, 2) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
			int_out = i64(g.len())
			index_after = 'len=${g.len()}'
		}
		'rtree_invariants_and_knn' {
			count := int(ctx.when_int(case_id, 'int_input')!)
			k := int(ctx.when_int(case_id, 'int_arg')!)
			cfg := geometry.RTreeConfig{
				unit:        m
				max_entries: 4
				max_items:   32
			}
			mut rt := geometry.new_rtree[int](cfg)!
			defer {
				rt.destroy()
			}
			mut items := []geometry.RTreeItem[int]{cap: count}
			defer {
				unsafe { items.free() }
			}
			mut dst := []geometry.NearestHit[int]{len: k}
			defer {
				unsafe { dst.free() }
			}
			index_before = 'len=${rt.len()}'
			dst_before = 'item0=${dst[0].item}'
			for i := 0; i < count; i++ {
				x0 := f64(i) * 2.0
				b := geometry.new_bounds2(x0, 0.0, x0 + 1.0, 1.0, m)!
				rt.insert(b, i + 1)!
				items << geometry.RTreeItem[int]{
					bounds: b
					item:   i + 1
				}
			}
			rt.verify_invariants()!
			mut bulk := geometry.bulk_load_rtree[int](cfg, items)!
			defer {
				bulk.destroy()
			}
			bulk.verify_invariants()!
			n := rt.nearest_into(geometry.new_point2(1.0, 0.5, m)!, k, mut dst)!
			bool_out = rt.len() == count && bulk.len() == count
			int_out = i64(n)
			text_out = 'knn=${dst[0].item},${dst[1].item}|d0=${dst[0].distance:.3f}|d1=${dst[1].distance:.3f}'
			index_after = 'len=${rt.len()}'
			dst_after = 'item0=${dst[0].item}'
		}
		'zero_value_point_distance' {
			z := geometry.Point2{}
			p := geometry.new_point2(1.0, 2.0, m)!
			if _ := z.distance(p) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'calipers_diameter_width' {
			sa := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { sa.free() }
			}
			sb := decode_f64_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe { sb.free() }
			}
			va := [
				geometry.new_point2(sa[0], sa[1], m)!,
				geometry.new_point2(sa[2], sa[3], m)!,
				geometry.new_point2(sa[4], sa[5], m)!,
				geometry.new_point2(sa[6], sa[7], m)!,
			]
			defer {
				unsafe { va.free() }
			}
			mut pa := geometry.new_polygon2(va)!
			defer {
				pa.destroy()
			}
			// CW with collinear perimeter midpoint on bottom edge.
			va_cw := [
				geometry.new_point2(sa[6], sa[7], m)!,
				geometry.new_point2(sa[4], sa[5], m)!,
				geometry.new_point2(sa[2], sa[3], m)!,
				geometry.new_point2(0.5 * (sa[0] + sa[2]), 0.5 * (sa[1] + sa[3]), m)!,
				geometry.new_point2(sa[0], sa[1], m)!,
			]
			defer {
				unsafe { va_cw.free() }
			}
			mut pa_cw := geometry.new_polygon2(va_cw)!
			defer {
				pa_cw.destroy()
			}
			vb := [
				geometry.new_point2(sb[0], sb[1], km)!,
				geometry.new_point2(sb[2], sb[3], km)!,
				geometry.new_point2(sb[4], sb[5], km)!,
				geometry.new_point2(sb[6], sb[7], km)!,
			]
			defer {
				unsafe { vb.free() }
			}
			mut pb := geometry.new_polygon2(vb)!
			defer {
				pb.destroy()
			}
			da := pa.diameter()!
			da_cw := pa_cw.diameter()!
			wa := pa.width()!
			wa_cw := pa_cw.width()!
			db := pb.diameter()!
			wb := pb.width()!
			c1 := check_poly_is_convex_int(&pa)!
			c2 := check_poly_is_convex_int(&pa_cw)!
			c3 := check_poly_is_convex_int(&pb)!
			bool_out = c1 == 1 && c2 == 1 && c3 == 1
				&& da.distance()!.value() == da_cw.distance()!.value()
				&& wa.distance()!.value() == wa_cw.distance()!.value()
				&& db.unit().scale() == km.scale() && wb.unit().scale() == km.scale()
			text_out = 'd=${da.distance()!.value():.3f}|w=${wa.distance()!.value():.3f}|rot_d=${db.distance()!.value():.3f}|rot_w=${wb.distance()!.value():.3f}'
		}
		'calipers_min_obb' {
			sa := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { sa.free() }
			}
			sb := decode_f64_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe { sb.free() }
			}
			va := [
				geometry.new_point2(sa[0], sa[1], m)!,
				geometry.new_point2(sa[2], sa[3], m)!,
				geometry.new_point2(sa[4], sa[5], m)!,
				geometry.new_point2(sa[6], sa[7], m)!,
			]
			defer {
				unsafe { va.free() }
			}
			mut pa := geometry.new_polygon2(va)!
			defer {
				pa.destroy()
			}
			vb := [
				geometry.new_point2(sb[0], sb[1], km)!,
				geometry.new_point2(sb[2], sb[3], km)!,
				geometry.new_point2(sb[4], sb[5], km)!,
				geometry.new_point2(sb[6], sb[7], km)!,
			]
			defer {
				unsafe { vb.free() }
			}
			mut pb := geometry.new_polygon2(vb)!
			defer {
				pb.destroy()
			}
			oa := pa.min_area_bounding_box()!
			obp := pa.min_perimeter_bounding_box()!
			ob := pb.min_area_bounding_box()!
			a_oa := oa.area()!
			p_oa := oa.perimeter()!
			a_op := obp.area()!
			p_op := obp.perimeter()!
			a_ob := ob.area()!
			p_ob := ob.perimeter()!
			aabb_b := pb.bounds()!.area()!
			bool_out = a_oa.value() < a_op.value() && p_op.value() < p_oa.value()
				&& a_ob.value() < aabb_b.value() && a_ob.unit().dimension().length == 2
				&& ob.unit().scale() == km.scale()
			text_out = 'min_a=${a_oa.value():.3f}/${p_oa.value():.3f}|min_p=${a_op.value():.3f}/${p_op.value():.3f}|rot_a=${a_ob.value():.3f}/${p_ob.value():.3f}'
		}
		'calipers_non_convex' {
			s := decode_f64_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			n := s.len / 2
			mut verts := []geometry.Point2{len: n}
			defer {
				unsafe { verts.free() }
			}
			for i := 0; i < n; i++ {
				verts[i] = geometry.new_point2(s[2 * i], s[2 * i + 1], m)!
			}
			mut poly := geometry.new_polygon2(verts)!
			defer {
				poly.destroy()
			}
			bool_out = check_poly_is_convex_int(&poly)! == 1
			if _ := poly.diameter() {
			} else {
				c_d := errors.code_of(err)
				cat_d := errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
				if _ := poly.min_area_bounding_box() {
					return error('expected min_area_bounding_box to reject non-convex polygon')
				} else {
					c_a := errors.code_of(err)
					errors.destroy_error(err)
					if c_d != c_a {
						return error('inconsistent non-convex error codes')
					}
					ok = false
					err_code = '${c_d}'
					category = cat_d
				}
			}
		}
		'calipers_zero_value' {
			zp := geometry.Polygon2{}
			bool_out = (geometry.OrientedBox2{}).is_valid()
			if _ := zp.diameter() {
			} else {
				c_p := errors.code_of(err)
				cat_p := errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
				if _ := (geometry.OrientedBox2{}).area() {
					return error('expected zero OrientedBox2.area to fail closed')
				} else {
					c_b := errors.code_of(err)
					errors.destroy_error(err)
					if c_p != c_b {
						return error('inconsistent zero-value error codes')
					}
					ok = false
					err_code = '${c_p}'
					category = cat_p
				}
			}
		}
		'rtree_str_parity' {
			count := int(ctx.when_int(case_id, 'int_input')!)
			k := int(ctx.when_int(case_id, 'int_arg')!)
			cfg := geometry.RTreeConfig{
				unit:        m
				max_entries: 4
				max_items:   count
			}
			mut items := []geometry.RTreeItem[int]{len: count}
			defer {
				unsafe { items.free() }
			}
			for i := 0; i < count; i++ {
				ring := i % 4
				dist := f64(ring + 1) * 5.0
				sx := if (i & 4) == 0 { dist } else { -dist }
				sy := if (i & 8) == 0 { dist } else { -dist }
				items[i] = geometry.RTreeItem[int]{
					bounds: geometry.new_bounds2(sx - 0.5, sy - 0.5, sx + 0.5, sy + 0.5, m)!
					item:   100 + i
				}
			}
			index_before = 'empty'
			mut rt_m := geometry.bulk_load_rtree_with_policy[int](cfg, items, .morton)!
			defer {
				rt_m.destroy()
			}
			mut rt_s := geometry.bulk_load_rtree_with_policy[int](cfg, items, .str)!
			defer {
				rt_s.destroy()
			}
			rt_m.verify_invariants()!
			rt_s.verify_invariants()!
			q := geometry.new_bounds2(-12.0, -12.0, 12.0, 12.0, m)!
			cm := rt_m.count_query(q)!
			cs := rt_s.count_query(q)!
			mut knn_m := []geometry.NearestHit[int]{len: k}
			mut knn_s := []geometry.NearestHit[int]{len: k}
			defer {
				unsafe {
					knn_m.free()
					knn_s.free()
				}
			}
			dst_before = 'item0=${knn_s[0].item}'
			origin := geometry.new_point2(0.0, 0.0, m)!
			nm := rt_m.nearest_into(origin, k, mut knn_m)!
			ns := rt_s.nearest_into(origin, k, mut knn_s)!
			mut exact_eq := nm == ns && cm == cs
			for i := 0; i < ns; i++ {
				if knn_m[i].item != knn_s[i].item || knn_m[i].distance != knn_s[i].distance {
					exact_eq = false
				}
			}
			bool_out = exact_eq && rt_s.len() == count
			int_out = i64(ns)
			req_i := if cm == cs { 1 } else { 0 }
			text_out = 'knn=${knn_s[0].item},${knn_s[1].item},${knn_s[2].item},${knn_s[3].item}|range_eq=${req_i}'
			index_after = 'len=${rt_s.len()}'
			dst_after = 'item0=${knn_s[0].item}'
		}
		'rtree_bulk_unset_policy' {
			cfg := geometry.RTreeConfig{
				unit:        m
				max_entries: 4
				max_items:   8
			}
			empty_items := []geometry.RTreeItem[int]{}
			if mut rt := geometry.bulk_load_rtree_with_policy[int](cfg, empty_items, .unset) {
				rt.destroy()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'sweep_line_degeneracies' {
			pad := int(ctx.when_int(case_id, 'int_input')!)
			mut segs := []geometry.Segment2{cap: 5 + pad}
			defer {
				unsafe { segs.free() }
			}
			segs << geometry.new_segment2(geometry.new_point2(0.0, 0.0, m)!, geometry.new_point2(10.0,
				0.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(4.0, 0.0, m)!, geometry.new_point2(14.0,
				0.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(0.0, 0.0, m)!, geometry.new_point2(10.0,
				0.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(5.0, -5.0, m)!, geometry.new_point2(5.0,
				5.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(1.0, 3.0, m)!, geometry.new_point2(5.0,
				3.0, m)!)!
			for i := 0; i < pad; i++ {
				off := 20.0 + f64(i) * 2.0
				segs << geometry.new_segment2(geometry.new_point2(off, 0.0, m)!, geometry.new_point2(off +
					1.0, 10.0, m)!)!
			}
			has_i := check_sweep_has_int(segs)!
			cnt := geometry.count_segment_intersections(segs)!
			mut dst := []geometry.SegmentPairIntersection{len: cnt + 1}
			defer {
				unsafe { dst.free() }
			}
			dst_before = 'v0=${dst[0].is_valid()}'
			found := geometry.find_segment_intersections_into(segs, mut dst)!
			mut ordered := found == cnt && found == 7
			for i := 1; i < found; i++ {
				if dst[i].index_a() < dst[i - 1].index_a() || (dst[i].index_a() == dst[i - 1].index_a()
					&& dst[i].index_b() <= dst[i - 1].index_b()) {
					ordered = false
				}
			}
			bool_out = ordered && has_i == 1
			int_out = i64(found)
			k0 := seg_inter_kind_label(dst[0].intersection().kind())
			k2 := seg_inter_kind_label(dst[2].intersection().kind())
			k6 := seg_inter_kind_label(dst[6].intersection().kind())
			text_out = 'has=${has_i}|cnt=${cnt}|k0=${k0}|k2=${k2}|k6=${k6}'
			dst_after = 'v0=${dst[0].is_valid()}'
		}
		'sweep_line_small_dst' {
			cap_n := int(ctx.when_int(case_id, 'int_limit')!)
			mut segs := []geometry.Segment2{cap: 40}
			defer {
				unsafe { segs.free() }
			}
			segs << geometry.new_segment2(geometry.new_point2(0.0, 0.0, m)!, geometry.new_point2(10.0,
				0.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(4.0, 0.0, m)!, geometry.new_point2(14.0,
				0.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(0.0, 0.0, m)!, geometry.new_point2(10.0,
				0.0, m)!)!
			segs << geometry.new_segment2(geometry.new_point2(5.0, -5.0, m)!, geometry.new_point2(5.0,
				5.0, m)!)!
			for i := 0; i < 32; i++ {
				off := 20.0 + f64(i) * 2.0
				segs << geometry.new_segment2(geometry.new_point2(off, 0.0, m)!, geometry.new_point2(off +
					1.0, 10.0, m)!)!
			}
			mut small_dst := []geometry.SegmentPairIntersection{len: cap_n}
			defer {
				unsafe { small_dst.free() }
			}
			dst_before = 'v0=${small_dst[0].is_valid()}'
			if _ := geometry.find_segment_intersections_into(segs, mut small_dst) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
			mut untouched := true
			for item in small_dst {
				if item.is_valid() {
					untouched = false
				}
			}
			bool_out = untouched
			dst_after = 'v0=${small_dst[0].is_valid()}'
		}
		else {
			return error('unsupported operation: ${op}')
		}
	}

	if index_before != index_after {
		observed_writes << 'index'
	}
	if dst_before != dst_after {
		observed_writes << 'dst'
	}

	mut idx_frame := map[string]json2.Any{}
	idx_frame['before'] = json2.Any(index_before)
	idx_frame['after'] = json2.Any(index_after)
	mut dst_frame := map[string]json2.Any{}
	dst_frame['before'] = json2.Any(dst_before)
	dst_frame['after'] = json2.Any(dst_after)
	mut frame_map := map[string]json2.Any{}
	frame_map['index'] = json2.Any(idx_frame)
	frame_map['dst'] = json2.Any(dst_frame)
	frame_json := json2.Any(frame_map).json_str()
	defer {
		unsafe { frame_json.free() }
	}
	ctx.check_frame(case_id, frame_json)!

	mut obs_map := map[string]json2.Any{}
	obs_map['ok'] = json2.Any(ok)
	obs_map['error_code'] = json2.Any(err_code)
	obs_map['category'] = json2.Any(category)
	obs_map['int_output'] = json2.Any(int_out)
	obs_map['bool_output'] = json2.Any(bool_out)
	obs_map['text_output'] = json2.Any(text_out)
	obs := json2.Any(obs_map).json_str()
	defer {
		unsafe {
			obs.free()
			if err_code != '' {
				err_code.free()
			}
			if text_out != '' {
				text_out.free()
			}
		}
	}
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, observed_writes)
	}
}

fn test_geometry_core_contract() ! {
	cases := [
		'point-hypot-distance-and-unit-convert',
		'point-unit-mismatch-rejected',
		'bounds-overlap-intersection-and-area',
		'bounds-inverted-min-gt-max-rejected',
		'orient2d-near-collinear-shewchuk-exact',
		'incircle-exact-cocircular-and-permutation-invariance',
		'incircle-collinear-triangle-rejected',
		'segment-crossing-polygon-winding-and-hull',
		'grid-negative-coordinates-spatial-hashing',
		'grid-max-items-limit-atomic-rejected',
		'rtree-containment-morton-bulk-and-knn',
		'zero-value-point-fail-closed',
		'calipers-convex-diameter-and-width',
		'calipers-min-area-and-min-perimeter-obb',
		'calipers-non-convex-polygon-rejected',
		'calipers-zero-value-polygon-rejected',
		'rtree-str-bulk-load-parity-and-knn-ties',
		'rtree-bulk-load-unset-policy-rejected',
		'sweep-line-exact-intersections-and-degeneracies',
		'sweep-line-undersized-dst-atomic-rejected',
	]
	outcome := drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'geometry-core'
		test:     'tools.drift.tests.geometry_core_drift_test#test_geometry_core_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for cid in ctx.cases {
			run_geometry_core_case(mut ctx, cid)!
		}
	})!
	assert outcome == 'passed'
}
