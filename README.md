# geometry

[![CI](https://img.shields.io/github/actions/workflow/status/radoxv/geometry/ci.yml?branch=main&label=CI&style=flat-square)](https://github.com/radoxv/geometry/actions/workflows/ci.yml)
![V 0.5.3](https://img.shields.io/badge/V-0.5.3-5D87BF?style=flat-square)
[![License: MIT](https://img.shields.io/badge/license-MIT-455A64?style=flat-square)](LICENSE)
[![Sponsor](https://img.shields.io/badge/sponsor-rad--ox-EA4AAA?style=flat-square&logo=githubsponsors)](https://github.com/sponsors/rad-ox)

Unit-checked 2D/3D computational geometry, Shewchuk exact adaptive predicates,
R-tree and grid spatial indexes, WGS 84 GIS/GeoJSON, and SO(3)/SE(3) rigid
frame transforms for V.

- **Units, CRS, and frames checked:** coordinates carry a `kernels.units` length unit, GIS values carry an explicit `Crs` and `AxisOrder`, and rigid transforms check `FrameId` tags.
- **Stack value types:** `Point2`/`Point3`, `Bounds2`/`Bounds3`, `Crs`, `GeoPoint`, `FrameId`, `Quaternion`, `Rotation`, `Pose`, and `Transform` perform zero heap allocations; owning containers (`Polygon2`, `Grid[T]`, `RTree[T]`, GeoJSON collections) free via `destroy()`.
- **GC and `-gc none`:** depends on `base`, `memory`, `kernels`, `collections`, and `codec`; Linux CI checks 0 leaks under ASan/LSan/UBSan.

## Installation

Add `geometry` and its direct dependencies to your `v.mod` (exact tested refs live in [`.github/workflows/ci.yml`](.github/workflows/ci.yml)):

```v
Module {
	name: 'my_app'
	version: '0.1.0'
	dependencies: [
		'https://github.com/radoxv/geometry',
		'https://github.com/radoxv/codec',
		'https://github.com/radoxv/collections',
		'https://github.com/radoxv/kernels',
		'https://github.com/radoxv/memory',
		'https://github.com/radoxv/base',
	]
}
```

For verified multi-module installation from pinned release tarballs, see the
[organization distribution guide](https://github.com/radoxv/.github/blob/main/README.md#ecosystem-bill-of-materials-bom-and-clean-room-smoke-test)
([`ecosystem/versions.json`](https://github.com/radoxv/.github/blob/main/ecosystem/versions.json)
and [`tools/bootstrap_vmodules.py`](https://github.com/radoxv/.github/blob/main/tools/bootstrap_vmodules.py)).

## Quick Start

Evaluate an exact `orient2d` predicate, convert a WGS 84 coordinate across CRS
axis orders with antimeridian bounds, and compose a frame-checked SE(3)
`Transform`:

```v
module main

import base.errors
import geometry
import geometry.geo
import geometry.spatial
import kernels.units

fn run() ! {
	m := units.unit_meter()
	a := geometry.new_point2(0.0, 0.0, m)!
	b := geometry.new_point2(3.0, 4.0, m)!
	c := geometry.new_point2(0.0, 1.0, m)!
	assert a.distance(b)!.value() == 5.0
	assert geometry.orient2d(a, b, c)! == .counter_clockwise

	crs84 := geo.crs_wgs84_lon_lat()
	epsg4326 := geo.crs_epsg4326()
	rome := geo.new_geo_point(crs84, 12.4964, 41.9028)!
	rome_lat_lon := crs84.transform(rome, epsg4326)!
	assert rome_lat_lon.c0() == 41.9028 && rome_lat_lon.c1() == 12.4964

	pacific := geo.new_geo_bounds(crs84, -20.0, 20.0, 170.0, -170.0)!
	assert pacific.crosses_antimeridian()
	assert pacific.contains(geo.new_geo_point(crs84, 178.44, -18.14)!)!

	world := spatial.new_frame_id('world')!
	sensor := spatial.new_frame_id('sensor')!
	t := spatial.new_transform(world, sensor, geometry.new_point3(1.0, 2.0, 3.0, m)!,
		spatial.quaternion_identity())!
	in_world := spatial.transform(t, spatial.pose_identity(sensor, m)!)!
	assert in_world.frame().equals(world) && in_world.position().x() == 1.0
}

fn main() {
	run() or {
		errors.destroy_error(err)
		eprintln('geometry quick start failed')
		exit(1)
	}
}
```

See [`examples/basic/main.v`](examples/basic/main.v) for 2D `RTree` queries and
RFC 7946 GeoJSON parsing (verified leak-free under `-gc none` with `make lsan`).

## Modules

| Module | Import | Summary |
| :--- | :--- | :--- |
| [Geometry](docs/modules/geometry.md) | `import geometry` | `Point2`/`Point3`, `Bounds2`/`Bounds3`, Shewchuk `orient2d`/`incircle`, Bentley–Ottmann/Shamos–Hoey sweep-line intersection, `Polygon2`, `convex_hull`, rotating calipers (`diameter`, `width`, `OrientedBox2`), `Grid[T]`, `RTree[T]` (Morton & STR bulk load) |
| [Geo](docs/modules/geo.md) | `import geometry.geo` | `Crs` (CRS84, EPSG:4326/3857/4978, UTM, ENU), geodesics, antimeridian `GeoBounds` & geodesic radius search, GeoJSON subset, `SpatialIndex[T]` |
| [Spatial](docs/modules/spatial.md) | `import geometry.spatial` *(alias `as gspatial` alongside `collections.spatial`)* | `FrameId`, unit `Quaternion` (SLERP), SO(3) `Rotation`, `Pose`, frame-checked SE(3) `Transform` |

## Scope & Limits

- **WGS 84 family only:** `geometry.geo` uses pure-V EPSG/Snyder/Krüger/Bowring transforms and does not link `libproj` datum/grid-shift tables (e.g., NAD27/NTv2).
- **RFC 7946 GeoJSON subset:** supports `FeatureCollection`, `Feature`, `Point`, `MultiPoint`, `LineString`, and `Polygon` (with holes) with string IDs and scalar properties; unsupported forms return `err_invalid_geojson`.
- **Static rigid transforms only:** `geometry.spatial` handles SO(3)/SE(3) poses; time-buffered kinematic trees belong in robotics layers.

## Documentation

- [Architecture & Import DAG](docs/architecture.md) · [API Design](docs/api-design.md)
- [Ownership & Lifetime (`-gc none`)](docs/ownership-lifetime.md) · [Mathematical Laws](docs/laws.md)
- [Behaviour Contracts (DRIFT)](docs/contract.md) · [Testing](docs/testing.md) · [Governance](docs/governance.md) · [Evidence](docs/evidence.md) · [Release Checklist](docs/release.md)

## Verification & Development

Pins live in [`.v-version`](.v-version), [`tools/v-commit`](tools/v-commit),
[`vlint.toml`](vlint.toml), [`tools/drift/cli-version`](tools/drift/cli-version),
and [`.github/workflows/ci.yml`](.github/workflows/ci.yml) (3 contracts / 47
cases). Install dependencies in `~/.vmodules` or as sibling checkouts.

```sh
V_C_ERROR_BUG_REPORT_DISABLED=1 make check   # full local verification gate
make package                                  # reproducible source archive and SHA256SUMS in .build/dist
```

<details>
<summary>Individual verification targets</summary>

```sh
make check-imports     # enforce acyclic DAG and allow-list
make check-docs        # version parity, Markdown links, DRIFT counts, Quick Start check
make ext-probe         # external VMODULES consumer build (GC default and -gc none)
make fmt               # check V formatting
make vet               # reject v vet diagnostics across native production, test, and example files
make test              # run all 6 native unit/law suites + example (GC default)
make lsan              # run native suites + example under -gc none + ASan/LSan/UBSan
make tsan              # run concurrent suites under -gc none + GCC ThreadSanitizer
make check-ci          # full local verification gate + ThreadSanitizer
make lint              # run vlint against vlint.toml
make bridge-provenance # verify SHA-256 digests of vendored tools/drift/bridges/drift_v
make drift-check       # validate .drift/ config, profile, and 3 contracts
make drift-gate        # run bridge suite + contract mutants + drift gate
```

</details>

Shared CI in [`radoxv/.github`](https://github.com/radoxv/.github) runs docs
checks, native Linux/Windows tests, Linux ASan/LSan/UBSan checks, `vlint`, and
DRIFT schema validation. The mutation-backed DRIFT gate runs locally and on
protected releases.

## Community & Support

- [Contributing](https://github.com/radoxv/.github/blob/main/CONTRIBUTING.md) · [Code of Conduct](https://github.com/radoxv/.github/blob/main/CODE_OF_CONDUCT.md)
- [Support](https://github.com/radoxv/.github/blob/main/SUPPORT.md) · [Security reporting](.github/SECURITY.md) · [Changelog](CHANGELOG.md)
- Sponsor development on GitHub Sponsors: [rad-ox](https://github.com/sponsors/rad-ox)

## License

MIT — see [`LICENSE`](LICENSE).
