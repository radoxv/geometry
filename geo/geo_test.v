module geo

fn test_geo_crs_presets() {
	assert crs_wgs84_lon_lat().axis_order() == .lon_lat
	assert crs_epsg4326().axis_order() == .lat_lon
}
