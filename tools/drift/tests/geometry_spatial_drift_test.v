module main

import base.errors
import drift_v
import geometry
import geometry.spatial
import kernels.units
import math
import x.json2

fn decode_sp_f64(any_val json2.Any) !f64 {
	match any_val {
		f64 { return any_val }
		i64 { return f64(any_val) }
		int { return f64(any_val) }
		else { return error('value is not numeric') }
	}
}

fn decode_sp_samples(any_val json2.Any) ![]f64 {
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

fn clean_zero(v f64) f64 {
	return if math.abs(v) < 1e-12 { 0.0 } else { v }
}

fn run_geometry_spatial_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	m := units.unit_meter()
	mm := units.unit_millimeter()
	tol := spatial.Tolerance{
		position_tol:  1e-9
		angle_tol_rad: 1e-9
	}

	mut ok := true
	mut err_code := ''
	mut category := ''
	mut int_out := i64(0)
	mut bool_out := false
	mut text_out := ''
	mut observed_writes := []string{cap: 1}
	mut dst_before := 'none'
	mut dst_after := 'none'
	defer {
		unsafe {
			if ctx.in_mutation && observed_writes.cap > 0 {
				observed_writes.free()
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
		'frame_id_name_into' {
			name := ctx.when_str(case_id, 'text_arg')!
			f := spatial.new_frame_id(name)!
			mut dst := []u8{len: 32}
			defer {
				unsafe { dst.free() }
			}
			dst_before = 'b0=${dst[0]}'
			n := f.name_into(mut dst)!
			int_out = i64(n)
			text_out = dst[..n].bytestr()
			dst_after = 'b0=${dst[0]}'
		}
		'frame_id_small_dst' {
			name := ctx.when_str(case_id, 'text_arg')!
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			f := spatial.new_frame_id(name)!
			mut dst := []u8{len: lim, init: u8(0x42)}
			defer {
				unsafe { dst.free() }
			}
			dst_before = 'b=${dst[0]},${dst[lim - 1]}'
			if _ := f.name_into(mut dst) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
			mut unchanged := true
			for b in dst {
				if b != 0x42 {
					unchanged = false
					break
				}
			}
			bool_out = unchanged
			dst_after = 'b=${dst[0]},${dst[lim - 1]}'
		}
		'frame_id_invalid' {
			name := ctx.when_str(case_id, 'text_arg')!
			if _ := spatial.new_frame_id(name) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'quaternion_zero_norm' {
			s := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			if _ := spatial.quaternion_normalize(s[0], s[1], s[2], s[3]) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'quaternion_rot_slerp' {
			s := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			t := decode_sp_f64(ctx.when_any(case_id, 'float_input')!)!
			defer {
				unsafe { s.free() }
			}
			q90 := spatial.quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi * 0.5)!
			rx, ry, rz := q90.rotate_vec3(s[0], s[1], s[2])!
			neg_q := spatial.new_unit_quaternion(-q90.w(), -q90.x(), -q90.y(), -q90.z(), 1e-9)!
			ang := q90.angular_distance(neg_q)!
			mid := spatial.quaternion_identity().slerp(q90, t)!
			sx, sy, sz := mid.rotate_vec3(s[0], s[1], s[2])!
			bool_out = q90.approx_equal(neg_q, 1e-12)!
			text_out = '${clean_zero(rx):.3f},${clean_zero(ry):.3f},${clean_zero(rz):.3f}|slerp=${clean_zero(sx):.3f},${clean_zero(sy):.3f},${clean_zero(sz):.3f}|ang=${clean_zero(ang):.3f}'
		}
		'rotation_reflection' {
			s := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			otol := decode_sp_f64(ctx.when_any(case_id, 'float_input')!)!
			defer {
				unsafe { s.free() }
			}
			mut mat := [9]f64{}
			for i := 0; i < 9; i++ {
				mat[i] = s[i]
			}
			if _ := spatial.new_rotation(mat, otol) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'rotation_shepperd_and_euler' {
			s := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			q := spatial.quaternion_from_euler(s[0], s[1], s[2], .zyx_intrinsic)!
			r := q.to_rotation()!
			q2 := r.to_quaternion()!
			er, ep, ey := q2.to_euler(.zyx_intrinsic)!
			q_pi := spatial.quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi)!
			r_pi := q_pi.to_rotation()!
			q_pi2 := r_pi.to_quaternion()!
			px, py, pz := q_pi2.rotate_vec3(1.0, 0.0, 0.0)!
			bool_out = q.approx_equal(q2, 1e-12)! && q_pi.approx_equal(q_pi2, 1e-12)!
			text_out = '${clean_zero(er):.3f},${clean_zero(ep):.3f},${clean_zero(ey):.3f}|pi_rot=${clean_zero(px):.3f},${clean_zero(py):.3f},${clean_zero(pz):.3f}'
		}
		'pose_convert_unit' {
			fname := ctx.when_str(case_id, 'text_arg')!
			s := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			fid := spatial.new_frame_id(fname)!
			p := spatial.new_pose(fid, geometry.new_point3(s[0], s[1], s[2], m)!, spatial.quaternion_identity())!
			p_mm := p.convert_unit(mm)!
			fn_s := p_mm.frame().name()
			defer {
				unsafe { fn_s.free() }
			}
			pos := p_mm.position()
			text_out = '${fn_s}|${pos.x():.3f},${pos.y():.3f},${pos.z():.3f}'
		}
		'transform_noncommuting' {
			sa := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			sb := decode_sp_samples(ctx.when_any(case_id, 'samples_b')!)!
			defer {
				unsafe {
					sa.free()
					sb.free()
				}
			}
			world := spatial.new_frame_id('world')!
			base := spatial.new_frame_id('base')!
			cam := spatial.new_frame_id('cam')!
			rz90 := spatial.quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi * 0.5)!
			rx90 := spatial.quaternion_from_axis_angle(1.0, 0.0, 0.0, math.pi * 0.5)!
			t_wb := spatial.new_transform(world, base, geometry.new_point3(sa[0], sa[1], sa[2], m)!,
				rz90)!
			t_bc := spatial.new_transform(base, cam, geometry.new_point3(sa[3], sa[4], sa[5], m)!,
				rx90)!
			t_wc := t_wb.compose(t_bc)!
			obs := spatial.new_pose(cam, geometry.new_point3(sb[0], sb[1], sb[2], m)!,
				spatial.quaternion_identity())!
			out_composed := spatial.transform(t_wc, obs)!
			out_seq := t_wb.apply_pose(t_bc.apply_pose(obs)!)!
			inv := t_wc.inverse()!
			id_check := t_wc.compose(inv)!
			id_ref := spatial.transform_identity(world, m)!
			inv_ok := id_check.approx_equal(id_ref, tol)!
			bool_out = out_composed.approx_equal(out_seq, tol)! && inv_ok
			p := out_composed.position()
			inv_i := if inv_ok { 1 } else { 0 }
			text_out = '${clean_zero(p.x()):.3f},${clean_zero(p.y()):.3f},${clean_zero(p.z()):.3f}|inv_id=${inv_i}'
		}
		'transform_chain' {
			s := decode_sp_samples(ctx.when_any(case_id, 'samples')!)!
			defer {
				unsafe { s.free() }
			}
			fa := spatial.new_frame_id('a')!
			fb := spatial.new_frame_id('b')!
			fc := spatial.new_frame_id('c')!
			fd := spatial.new_frame_id('d')!
			q := spatial.quaternion_identity()
			t1 := spatial.new_transform(fa, fb, geometry.new_point3(s[0], s[1], s[2], m)!, q)!
			t2 := spatial.new_transform(fb, fc, geometry.new_point3(s[3], s[4], s[5], m)!, q)!
			t3 := spatial.new_transform(fc, fd, geometry.new_point3(s[6], s[7], s[8], m)!, q)!
			chain := [t1, t2, t3]
			defer {
				unsafe { chain.free() }
			}
			res := spatial.compose_chain(chain)!
			pair := t1.compose(t2)!.compose(t3)!
			bool_out = res.approx_equal(pair, tol)!
			p := res.translation()
			text_out = '${clean_zero(p.x()):.3f},${clean_zero(p.y()):.3f},${clean_zero(p.z()):.3f}'
		}
		'transform_frame_mismatch' {
			fa_s := ctx.when_str(case_id, 'text_arg')!
			fb_s := ctx.when_str(case_id, 'text_secondary')!
			w := spatial.new_frame_id('world')!
			fa := spatial.new_frame_id(fa_s)!
			fb := spatial.new_frame_id(fb_s)!
			c := spatial.new_frame_id('cam')!
			q := spatial.quaternion_identity()
			t1 := spatial.new_transform(w, fa, geometry.new_point3(0.0, 0.0, 0.0, m)!, q)!
			t2 := spatial.new_transform(fb, c, geometry.new_point3(1.0, 0.0, 0.0, m)!, q)!
			if _ := t1.compose(t2) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		'transform_unit_mismatch' {
			w := spatial.new_frame_id('world')!
			b := spatial.new_frame_id('base')!
			c := spatial.new_frame_id('cam')!
			q := spatial.quaternion_identity()
			t1 := spatial.new_transform(w, b, geometry.new_point3(1.0, 0.0, 0.0, m)!, q)!
			t2 := spatial.new_transform(b, c, geometry.new_point3(10.0, 0.0, 0.0, mm)!, q)!
			if _ := t1.compose(t2) {
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				category = errors.code_name(errors.category_of(err))
				errors.destroy_error(err)
			}
		}
		else {
			return error('unsupported operation: ${op}')
		}
	}

	if dst_before != dst_after {
		observed_writes << 'dst'
	}

	mut dst_frame := map[string]json2.Any{}
	dst_frame['before'] = json2.Any(dst_before)
	dst_frame['after'] = json2.Any(dst_after)
	mut frame_map := map[string]json2.Any{}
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

fn test_geometry_spatial_contract() ! {
	cases := [
		'frame-id-valid-name-into',
		'frame-id-undersized-dst-atomic-rejected',
		'frame-id-invalid-name-rejected',
		'quaternion-zero-norm-rejected',
		'quaternion-hamilton-rot90-antipodal-and-slerp',
		'rotation-reflection-det-minus-one-rejected',
		'quaternion-rotation-shepperd-pi-and-euler-zyx-vector',
		'pose-explicit-frame-unit-convert-m-to-mm',
		'transform-noncommuting-compose-inverse-and-apply-pose',
		'transform-chain-composition',
		'transform-frame-mismatch-rejected',
		'transform-unit-mismatch-rejected',
	]
	outcome := drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'geometry-spatial'
		test:     'tools.drift.tests.geometry_spatial_drift_test#test_geometry_spatial_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for cid in ctx.cases {
			run_geometry_spatial_case(mut ctx, cid)!
		}
	})!
	assert outcome == 'passed'
}
