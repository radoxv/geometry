module spatial

import base.errors
import geometry
import kernels.units
import math

fn expect_spatial_err(err IError, expected_code int) {
	code := errors.code_of(err)
	errors.destroy_error(err)
	assert code == expected_code
}

fn test_spatial_identities() {
	q := quaternion_identity()
	assert q.is_valid()
	assert q.w() == 1.0
	assert q.x() == 0.0
	assert q.y() == 0.0
	assert q.z() == 0.0
	assert math.abs(q.norm() - 1.0) < 1e-15

	r := rotation_identity()
	assert r.is_valid()
	m := r.matrix()
	assert m[0] == 1.0 && m[4] == 1.0 && m[8] == 1.0
	assert m[1] == 0.0 && m[3] == 0.0 && m[6] == 0.0
}

fn test_frame_id_validation_and_name_into() ! {
	// Empty and >63 lengths rejected.
	if _ := new_frame_id('') {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_frame)
	}
	max_name := 'a'.repeat(max_frame_id_len)
	defer {
		unsafe { max_name.free() }
	}
	f_max := new_frame_id(max_name)!
	assert f_max.is_valid()
	assert f_max.len() == max_frame_id_len

	too_long := 'a'.repeat(max_frame_id_len + 1)
	defer {
		unsafe { too_long.free() }
	}
	if _ := new_frame_id(too_long) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_frame)
	}

	// Single char and allowed symbols.
	f1 := new_frame_id('x')!
	assert f1.len() == 1
	f_sym := new_frame_id('robot-1/arm_link:0.base')!
	assert f_sym.is_valid()
	got_name := f_sym.name()
	defer {
		unsafe { got_name.free() }
	}
	assert got_name == 'robot-1/arm_link:0.base'

	// Invalid bytes: space, NUL, control, non-ASCII.
	bad_names := ['bad frame', 'bad\x00frame', 'bad\nframe', 'badé']!
	for bad in bad_names {
		if _ := new_frame_id(bad) {
			assert false
		} else {
			expect_spatial_err(err, err_invalid_frame)
		}
	}

	// name_into exact fit and undersized atomic rejection.
	mut exact_buf := [23]u8{}
	mut exact_dst := unsafe {
		[]u8(array{
			data:         voidptr(exact_buf)
			len:          exact_buf.len
			cap:          exact_buf.len
			element_size: 1
			flags:        .nofree | .nogrow
		})
	}
	n := f_sym.name_into(mut exact_dst)!
	assert n == f_sym.len()
	expected := 'robot-1/arm_link:0.base'
	assert n == expected.len
	for i, b in exact_dst {
		assert b == expected[i]
	}

	mut small_buf := [u8(0x5a), 0x5a, 0x5a, 0x5a, 0x5a]!
	mut small_dst := unsafe {
		[]u8(array{
			data:         voidptr(small_buf)
			len:          small_buf.len
			cap:          small_buf.len
			element_size: 1
			flags:        .nofree | .nogrow
		})
	}
	if _ := f_sym.name_into(mut small_dst) {
		assert false
	} else {
		expect_spatial_err(err, err_buffer_too_small)
	}
	for b in small_dst {
		assert b == 0x5a
	}

	// Zero-value FrameId fails closed.
	z := FrameId{}
	assert !z.is_valid()
	assert z.len() == 0
	assert !z.equals(f1)
	if _ := z.name_into(mut exact_dst) {
		assert false
	} else {
		expect_spatial_err(err, err_uninitialized)
	}
}

fn test_quaternion_normalization_and_validation() ! {
	// Overflow-safe large norm, zero, subnormal, non-finite.
	q_huge := quaternion_normalize(1e200, 0.0, 0.0, 0.0)!
	assert math.abs(q_huge.w() - 1.0) < 1e-15

	if _ := quaternion_normalize(0.0, 0.0, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}
	if _ := quaternion_normalize(1e-310, 0.0, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}
	if _ := quaternion_normalize(math.nan(), 0.0, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_coords)
	}

	// new_unit_quaternion tolerance bounds.
	if _ := new_unit_quaternion(1.0, 0.0, 0.0, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_policy)
	}
	if _ := new_unit_quaternion(1.0, 0.0, 0.0, 0.0, 0.5) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_policy)
	}
	if _ := new_unit_quaternion(1.1, 0.0, 0.0, 0.0, 0.05) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}
}

fn test_quaternion_canonicalize_slerp_and_antipodal() ! {
	// Tie-breaking canonicalization at w == 0.
	q_x := quaternion_normalize(0.0, -1.0, 0.0, 0.0)!
	cx := q_x.canonicalize()!
	assert cx.w() == 0.0 && cx.x() == 1.0

	q_y := quaternion_normalize(0.0, 0.0, -1.0, 0.0)!
	cy := q_y.canonicalize()!
	assert cy.w() == 0.0 && cy.x() == 0.0 && cy.y() == 1.0

	q_z := quaternion_normalize(0.0, 0.0, 0.0, -1.0)!
	cz := q_z.canonicalize()!
	assert cz.w() == 0.0 && cz.x() == 0.0 && cz.y() == 0.0 && cz.z() == 1.0

	// SLERP boundaries and out-of-range rejection.
	q0 := quaternion_identity()
	q1 := quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi * 0.5)!
	s0 := q0.slerp(q1, 0.0)!
	s1 := q0.slerp(q1, 1.0)!
	sm := q0.slerp(q1, 0.5)!
	assert s0.approx_equal(q0, 1e-12)!
	assert s1.approx_equal(q1, 1e-12)!
	assert math.abs(q0.angular_distance(sm)! - math.pi * 0.25) < 1e-12

	// Near-coincident SLERP.
	q_near := quaternion_from_axis_angle(0.0, 0.0, 1.0, 1e-14)!
	s_near := q0.slerp(q_near, 0.5)!
	assert s_near.approx_equal(q0, 1e-12)!

	// Antipodal shortest-arc SLERP.
	neg_q1 := new_unit_quaternion(-q1.w(), -q1.x(), -q1.y(), -q1.z(), 1e-9)!
	s_anti := q0.slerp(neg_q1, 0.5)!
	assert s_anti.approx_equal(sm, 1e-12)!

	bad_ts := [-0.01, 1.01, math.nan()]!
	for bad_t in bad_ts {
		if _ := q0.slerp(q1, bad_t) {
			assert false
		} else {
			expect_spatial_err(err, err_invalid_policy)
		}
	}
}

fn test_rotation_validation_shepperd_and_euler_gimbal_lock() ! {
	// Non-orthogonal rejected with 182009.
	if _ := new_rotation([f64(2.0), 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]!, 1e-6) {
		assert false
	} else {
		expect_spatial_err(err, err_not_orthogonal)
	}
	// Reflection rejected with 182010.
	if _ := new_rotation([f64(-1.0), 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]!, 1e-6) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_determinant)
	}

	// Shepperd pi rotations along X, Y, Z (exercises all 3 non-trace branches).
	axes := [
		[1.0, 0.0, 0.0]!,
		[0.0, 1.0, 0.0]!,
		[0.0, 0.0, 1.0]!,
	]!
	for axis in axes {
		q_pi := quaternion_from_axis_angle(axis[0], axis[1], axis[2], math.pi)!
		r_pi := q_pi.to_rotation()!
		assert math.abs(r_pi.determinant()! - 1.0) < 1e-12
		assert r_pi.orthogonality_error()! < 1e-12
		q_rt := r_pi.to_quaternion()!
		assert q_pi.approx_equal(q_rt, 1e-12)!
	}

	// Euler .zyx_intrinsic and .xyz_intrinsic including gimbal lock +/-pi/2.
	euler_orders := [EulerOrder.zyx_intrinsic, EulerOrder.xyz_intrinsic]!
	pitch_signs := [1.0, -1.0]!
	for order in euler_orders {
		for pitch_sign in pitch_signs {
			q_gl := quaternion_from_euler(0.4, pitch_sign * math.pi * 0.5, -0.7, order)!
			er, ep, ey := q_gl.to_euler(order)!
			q_gl2 := quaternion_from_euler(er, ep, ey, order)!
			assert q_gl.approx_equal(q_gl2, 1e-11)!
		}
	}

	if _ := quaternion_from_euler(0.1, 0.2, 0.3, .unset) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_policy)
	}
}

fn test_pose_transform_chain_and_errors() ! {
	m := units.unit_meter()
	mm := units.unit_millimeter()
	sec := units.unit_second()
	tol := Tolerance{
		position_tol:  1e-9
		angle_tol_rad: 1e-9
	}

	world := new_frame_id('world')!
	base := new_frame_id('base')!
	cam := new_frame_id('cam')!
	other := new_frame_id('other')!

	// Invalid unit in pose_identity / transform_identity / convert_unit.
	if _ := pose_identity(world, sec) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_unit)
	}
	if _ := transform_identity(world, sec) {
		assert false
	} else {
		expect_spatial_err(err, err_invalid_unit)
	}

	// Non-commuting SE(3) composition: (3, 6, 4).
	rz90 := quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi * 0.5)!
	rx90 := quaternion_from_axis_angle(1.0, 0.0, 0.0, math.pi * 0.5)!
	t_wb := new_transform(world, base, geometry.new_point3(1.0, 2.0, 3.0, m)!, rz90)!
	t_bc := new_transform(base, cam, geometry.new_point3(4.0, 0.0, 0.0, m)!, rx90)!
	t_wc := t_wb.compose(t_bc)!
	obs := new_pose(cam, geometry.new_point3(0.0, 1.0, 2.0, m)!, quaternion_identity())!
	out := transform(t_wc, obs)!
	assert math.abs(out.position().x() - 3.0) < 1e-12
	assert math.abs(out.position().y() - 6.0) < 1e-12
	assert math.abs(out.position().z() - 4.0) < 1e-12

	// Empty compose_chain rejected with err_out_of_bounds.
	empty_chain := []Transform{}
	if _ := compose_chain(empty_chain) {
		assert false
	} else {
		expect_spatial_err(err, err_out_of_bounds)
	}

	// Frame mismatch & unit mismatch.
	t_bad_frame := new_transform(other, cam, geometry.new_point3(0.0, 0.0, 0.0, m)!,
		quaternion_identity())!
	if _ := t_wb.compose(t_bad_frame) {
		assert false
	} else {
		expect_spatial_err(err, err_frame_mismatch)
	}
	t_mm := t_bc.convert_unit(mm)!
	if _ := t_wb.compose(t_mm) {
		assert false
	} else {
		expect_spatial_err(err, err_unit_mismatch)
	}

	// Zero values fail closed with err_uninitialized.
	z_pose := Pose{}
	z_tr := Transform{}
	if _ := z_pose.approx_equal(obs, tol) {
		assert false
	} else {
		expect_spatial_err(err, err_uninitialized)
	}
	if _ := z_tr.inverse() {
		assert false
	} else {
		expect_spatial_err(err, err_uninitialized)
	}
}

fn test_rotation_polar_projection_prevents_scaling() ! {
	r := new_rotation([f64(1.2), 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]!, 0.49)!
	assert r.orthogonality_error()! < 1e-12
	assert math.abs(r.determinant()! - 1.0) < 1e-12
	prod := r.mul(r.inverse()!)!
	assert prod.approx_equal(rotation_identity(), 1e-12)!
	rx, ry, rz := r.rotate_vec3(3.0, 4.0, 12.0)!
	assert math.abs(rx - 3.0) < 1e-12
	assert math.abs(ry - 4.0) < 1e-12
	assert math.abs(rz - 12.0) < 1e-12
	norm_in := math.hypot(math.hypot(3.0, 4.0), 12.0)
	norm_out := math.hypot(math.hypot(rx, ry), rz)
	assert math.abs(norm_out - norm_in) < 1e-12
}

fn test_rotate_vec3_extreme_magnitude_overflow_safe() ! {
	q_pi_z := quaternion_from_axis_angle(0.0, 0.0, 1.0, math.pi)!
	r_pi_z := q_pi_z.to_rotation()!

	qx, qy, qz := q_pi_z.rotate_vec3(1e308, 0.0, 0.0)!
	assert math.is_finite(qx) && math.is_finite(qy) && math.is_finite(qz)
	assert math.abs(qx - (-1e308)) <= 1e294
	assert math.abs(qy) <= 1e294
	assert math.abs(qz) <= 1e294

	rx, ry, rz := r_pi_z.rotate_vec3(1e308, 0.0, 0.0)!
	assert math.is_finite(rx) && math.is_finite(ry) && math.is_finite(rz)
	assert math.abs(rx - (-1e308)) <= 1e294
	assert math.abs(ry) <= 1e294
	assert math.abs(rz) <= 1e294
}

fn test_hardening_quaternion_extreme_scale_overflow_and_underflow() ! {
	// 1. quaternion_normalize must not overflow norm on finite 1e308 components.
	q_big := quaternion_normalize(1e308, 1e308, 1e308, 1e308)!
	assert math.abs(q_big.w() - 0.5) < 1e-15
	assert math.abs(q_big.x() - 0.5) < 1e-15
	assert math.abs(q_big.y() - 0.5) < 1e-15
	assert math.abs(q_big.z() - 0.5) < 1e-15
	assert math.abs(q_big.norm() - 1.0) < 1e-15

	// Subnormal / < 1e-300 norm must still fail closed with err_not_unit (including compensated boundary).
	if _ := quaternion_normalize(1e-305, 0.0, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}
	if _ := quaternion_normalize(math.nextafter(1e-300, 0.0), 1e-308, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}
	q_min_ok := quaternion_normalize(1e-300, 0.0, 0.0, 0.0)!
	assert q_min_ok.w() == 1.0
	// Exact Shewchuk expansion boundary: w^2 + x^2 > (1e-300)^2 accepted, w^2 + x^2 < (1e-300)^2 rejected.
	q_above := quaternion_normalize(7.071150000000001e-301, 7.070985622775654e-301, 0.0, 0.0)!
	assert math.abs(q_above.norm() - 1.0) < 1e-15
	if _ := quaternion_normalize(7.074e-301, 7.068134407324184e-301, 0.0, 0.0) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}

	// 2. quaternion_from_axis_angle must normalize axis first so sin(half)/n cannot underflow to 0.
	q_tiny := quaternion_from_axis_angle(1e200, 0.0, 0.0, 1e-130)!
	assert math.abs(q_tiny.w() - 1.0) < 1e-15
	assert math.abs(q_tiny.x() - 5e-131) < 1e-145
	assert q_tiny.y() == 0.0 && q_tiny.z() == 0.0

	// 3. quaternion_from_axis_angle must handle finite axes whose Euclidean norm exceeds f64_max.
	q_huge := quaternion_from_axis_angle(1.5e308, 1.5e308, 0.0, math.pi * 0.5)!
	q_ref := quaternion_from_axis_angle(1.0, 1.0, 0.0, math.pi * 0.5)!
	assert q_huge.approx_equal(q_ref, 1e-15)!

	// Near-zero axis (< 1e-300) must still fail closed with err_not_unit.
	if _ := quaternion_from_axis_angle(1e-305, 0.0, 0.0, 1.0) {
		assert false
	} else {
		expect_spatial_err(err, err_not_unit)
	}

	// 4. Tiny subnormal angles must not collapse to identity via unnecessary normalization scaling.
	min_sub := math.ldexp(1.0, -1074)
	q_sub := quaternion_from_axis_angle(1.0, 0.0, 0.0, 2.0 * min_sub)!
	assert q_sub.w() == 1.0 && q_sub.x() == min_sub && q_sub.y() == 0.0 && q_sub.z() == 0.0
	q_e308 := quaternion_from_axis_angle(1.0, 0.0, 0.0, 1e-308)!
	assert q_e308.w() == 1.0 && q_e308.x() == 5e-309

	// 5. Quaternion and matrix rotations must preserve mixed-magnitude and subnormal components identically.
	qi := quaternion_identity()
	ri := rotation_identity()
	qmx, qmy, qmz := qi.rotate_vec3(1e308, 1e-30, min_sub)!
	assert qmx == 1e308 && qmy == 1e-30 && qmz == min_sub
	rmx, rmy, rmz := ri.rotate_vec3(1e308, 1e-30, min_sub)!
	assert rmx == 1e308 && rmy == 1e-30 && rmz == min_sub

	// Exact cyclic permutation q = (0.5, 0.5, 0.5, 0.5): (2^100, 1, 0) -> (0, 2^100, 1).
	q_cyc := quaternion_normalize(0.5, 0.5, 0.5, 0.5)!
	v_hi := math.ldexp(1.0, 100)
	cx, cy, cz := q_cyc.rotate_vec3(v_hi, 1.0, 0.0)!
	assert cx == 0.0 && cy == v_hi && cz == 1.0

	// Subnormal Y component under X rotation pi/4 must agree with matrix rotation and avoid double-rounding.
	q_x45 := quaternion_from_axis_angle(1.0, 0.0, 0.0, math.pi * 0.25)!
	r_x45 := q_x45.to_rotation()!
	sx_q, sy_q, sz_q := q_x45.rotate_vec3(math.ldexp(1.0, -1000), min_sub, 0.0)!
	sx_r, sy_r, sz_r := r_x45.rotate_vec3(math.ldexp(1.0, -1000), min_sub, 0.0)!
	assert sx_q == sx_r && sy_q == sy_r && sz_q == sz_r && sz_q == min_sub
	// Mixed-exponent subnormal row: (2^-960, s, s) rotated by Rx(pi/4) has Z = round(sqrt(2)*s) = s (not 2s).
	_, _, dz_q := q_x45.rotate_vec3(math.ldexp(1.0, -960), min_sub, min_sub)!
	_, _, dz_r := r_x45.rotate_vec3(math.ldexp(1.0, -960), min_sub, min_sub)!
	assert dz_q == min_sub && dz_r == min_sub
}
