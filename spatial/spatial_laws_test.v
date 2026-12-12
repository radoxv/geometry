module spatial

import geometry
import kernels.units
import math

struct SplitMix64 {
mut:
	state u64
}

fn (mut rng SplitMix64) next_u64() u64 {
	rng.state += u64(0x9e3779b97f4a7c15)
	mut z := rng.state
	z = (z ^ (z >> 30)) * u64(0xbf58476d1ce4e5b9)
	z = (z ^ (z >> 27)) * u64(0x94d049bb133111eb)
	return z ^ (z >> 31)
}

fn (mut rng SplitMix64) next_unit_f64() f64 {
	return f64(rng.next_u64() >> 11) / 9007199254740992.0
}

fn (mut rng SplitMix64) next_range(lo f64, hi f64) f64 {
	return lo + (hi - lo) * rng.next_unit_f64()
}

fn (mut rng SplitMix64) next_quaternion() !Quaternion {
	for {
		w := rng.next_range(-1.0, 1.0)
		x := rng.next_range(-1.0, 1.0)
		y := rng.next_range(-1.0, 1.0)
		z := rng.next_range(-1.0, 1.0)
		if w * w + x * x + y * y + z * z > 1e-6 {
			return quaternion_normalize(w, x, y, z)
		}
	}
	return quaternion_identity()
}

fn test_so3_group_and_conversion_laws() ! {
	mut rng := SplitMix64{
		state: u64(0x182000cafe0001)
	}
	qi := quaternion_identity()
	ri := rotation_identity()
	orders := [EulerOrder.zyx_intrinsic, EulerOrder.xyz_intrinsic]!

	for _ in 0 .. 40 {
		q1 := rng.next_quaternion()!
		q2 := rng.next_quaternion()!
		q3 := rng.next_quaternion()!

		// Identity & inverse.
		assert q1.mul(qi)!.approx_equal(q1, 1e-12)!
		assert qi.mul(q1)!.approx_equal(q1, 1e-12)!
		assert q1.mul(q1.inverse()!)!.approx_equal(qi, 1e-12)!
		assert q1.inverse()!.mul(q1)!.approx_equal(qi, 1e-12)!

		// Associativity (up to antipodal sign).
		lhs := q1.mul(q2)!.mul(q3)!
		rhs := q1.mul(q2.mul(q3)!)!
		assert lhs.approx_equal(rhs, 1e-12)!

		// Quaternion <-> Rotation <-> Quaternion round-trip & SO(3) invariants.
		r1 := q1.to_rotation()!
		assert math.abs(r1.determinant()! - 1.0) < 1e-12
		assert r1.orthogonality_error()! < 1e-12
		assert r1.mul(ri)!.approx_equal(r1, 1e-12)!
		assert r1.mul(r1.inverse()!)!.approx_equal(ri, 1e-12)!
		q1_rt := r1.to_quaternion()!
		assert q1.approx_equal(q1_rt, 1e-12)!

		// Isometry norm preservation & consistency with Rotation.rotate_vec3.
		vx := rng.next_range(-50.0, 50.0)
		vy := rng.next_range(-50.0, 50.0)
		vz := rng.next_range(-50.0, 50.0)
		v_norm := math.hypot(math.hypot(vx, vy), vz)
		qx, qy, qz := q1.rotate_vec3(vx, vy, vz)!
		rx, ry, rz := r1.rotate_vec3(vx, vy, vz)!
		q_norm := math.hypot(math.hypot(qx, qy), qz)
		assert math.abs(q_norm - v_norm) <= 1e-12 * math.max(1.0, v_norm)
		assert math.abs(qx - rx) <= 1e-12 * math.max(1.0, v_norm)
		assert math.abs(qy - ry) <= 1e-12 * math.max(1.0, v_norm)
		assert math.abs(qz - rz) <= 1e-12 * math.max(1.0, v_norm)

		// Axis-angle round-trip.
		ax, ay, az, ang := q1.to_axis_angle()!
		q_aa := quaternion_from_axis_angle(ax, ay, az, ang)!
		assert q1.approx_equal(q_aa, 1e-12)!

		// Euler round-trips for both orders.
		for order in orders {
			er, ep, ey := q1.to_euler(order)!
			q_eu := quaternion_from_euler(er, ep, ey, order)!
			assert q1.approx_equal(q_eu, 1e-11)!
		}

		// SLERP geodesic speed law.
		t := rng.next_unit_f64()
		qs := q1.slerp(q2, t)!
		d_total := q1.angular_distance(q2)!
		d_part := q1.angular_distance(qs)!
		assert math.abs(d_part - t * d_total) < 1e-11
	}
}

fn test_se3_transform_and_pose_group_laws() ! {
	mut rng := SplitMix64{
		state: u64(0x182000cafe0002)
	}
	m := units.unit_meter()
	tol := Tolerance{
		position_tol:  1e-10
		angle_tol_rad: 1e-10
	}

	fa := new_frame_id('frame_a')!
	fb := new_frame_id('frame_b')!
	fc := new_frame_id('frame_c')!
	fd := new_frame_id('frame_d')!

	id_a := transform_identity(fa, m)!
	id_b := transform_identity(fb, m)!
	mut chain := []Transform{len: 3}
	defer {
		unsafe { chain.free() }
	}

	for _ in 0 .. 40 {
		t_ab := new_transform(fa, fb, geometry.new_point3(rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0), m)!, rng.next_quaternion()!)!
		t_bc := new_transform(fb, fc, geometry.new_point3(rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0), m)!, rng.next_quaternion()!)!
		t_cd := new_transform(fc, fd, geometry.new_point3(rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0), m)!, rng.next_quaternion()!)!

		// Inverse laws.
		assert t_ab.compose(t_ab.inverse()!)!.approx_equal(id_a, tol)!
		assert t_ab.inverse()!.compose(t_ab)!.approx_equal(id_b, tol)!

		// Associativity & compose_chain equivalence.
		lhs := t_ab.compose(t_bc)!.compose(t_cd)!
		rhs := t_ab.compose(t_bc.compose(t_cd)!)!
		assert lhs.approx_equal(rhs, tol)!
		chain[0] = t_ab
		chain[1] = t_bc
		chain[2] = t_cd
		chained := compose_chain(chain)!
		assert chained.approx_equal(lhs, tol)!

		// Action homomorphism & inverse round-trip on Pose.
		p_c := new_pose(fc, geometry.new_point3(rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0), m)!, rng.next_quaternion()!)!
		p_a_seq := t_ab.apply_pose(t_bc.apply_pose(p_c)!)!
		p_a_comp := t_ab.compose(t_bc)!.apply_pose(p_c)!
		assert p_a_seq.approx_equal(p_a_comp, tol)!

		p_b := new_pose(fb, geometry.new_point3(rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0), m)!, rng.next_quaternion()!)!
		p_b_rt := t_ab.inverse()!.apply_pose(t_ab.apply_pose(p_b)!)!
		assert p_b_rt.approx_equal(p_b, tol)!

		// Rigid distance preservation.
		pt1 := geometry.new_point3(rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), m)!
		pt2 := geometry.new_point3(rng.next_range(-10.0, 10.0), rng.next_range(-10.0, 10.0),
			rng.next_range(-10.0, 10.0), m)!
		tp1 := t_ab.apply_point(pt1, fb)!
		tp2 := t_ab.apply_point(pt2, fb)!
		d_orig := pt1.distance(pt2)!
		d_rot := tp1.distance(tp2)!
		assert math.abs(d_orig.value() - d_rot.value()) < 1e-11
	}
}
