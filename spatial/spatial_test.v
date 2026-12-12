module spatial

fn test_spatial_identities() {
	assert quaternion_identity().is_valid()
	assert rotation_identity().is_valid()
}
