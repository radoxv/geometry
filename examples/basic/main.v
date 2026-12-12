module main

import base.errors
import geometry
import geometry.geo
import geometry.spatial

fn run() ! {
	assert geometry.version == '0.1.0'
	assert geo.crs_wgs84_lon_lat().is_valid()
	assert spatial.quaternion_identity().is_valid()
}

fn main() {
	run() or {
		errors.destroy_error(err)
		eprintln('geometry example failed')
		exit(1)
	}
}
