# geometry

[![CI](https://github.com/radoxv/geometry/actions/workflows/ci.yml/badge.svg)](https://github.com/radoxv/geometry/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![3 modules](https://img.shields.io/badge/modules-3-2ea44f.svg)](#modules)
[![GitHub Sponsors](https://img.shields.io/badge/Sponsor-rad--ox-ea4aaa?logo=githubsponsors)](https://github.com/sponsors/rad-ox)

Explicit-unit 2D/3D computational geometry, Shewchuk exact adaptive geometric
predicates, spatial hashing and R-tree indexes, WGS 84 CRS/GeoJSON GIS, and
SO(3)/SE(3) rigid pose transforms for **V**.

- **Explicit units, CRS, and frames — fail-closed by design** — every coordinate
  primitive carries a validated linear length `kernels.units.Unit`, every GIS
  coordinate carries an explicit `Crs` and `AxisOrder`, and every pose or rigid
  transform carries validated `FrameId` tags. Zero values and `.unset` policies
  fail closed without mutating state.
- **Exact adaptive predicates & honest precision bounds** — `orient2d`,
  `incircle`, segment intersection, and polygon winding/convex hull target
  Shewchuk adaptive floating-point expansion arithmetic on stack storage with
  overflow and underflow guards; floating-point projections and SO(3)/SE(3)
  operations document exact tolerances and scope boundaries.
- **Dual memory mode (GC default & `-gc none`)** — value types (`Point2`,
  `Point3`, `Bounds2`, `Bounds3`, `Crs`, `GeoPoint`, `GeoBounds`, `FrameId`,
  `Quaternion`, `Rotation`, `Pose`, `Transform`) are designed for 0 heap
  allocations (except explicit `FrameId.name()` copies; use `name_into()` for
  0-heap output); owning containers (`Polygon2`, `Grid[T]`, `RTree[T]`,
  `GeoGeometry`, `FeatureProperty`, `Feature`, `FeatureCollection`,
  `SpatialIndex[T]`) expose idempotent `destroy()` for GCC ASan/LSan/UBSan
  verification (`make lsan`).
- **Acyclic Phase-07 DAG** — depends exclusively on
  [`radoxv/base`](https://github.com/radoxv/base),
  [`radoxv/memory`](https://github.com/radoxv/memory),
  [`radoxv/kernels`](https://github.com/radoxv/kernels),
  [`radoxv/collections`](https://github.com/radoxv/collections), and
  [`radoxv/codec`](https://github.com/radoxv/codec) (tested baseline pinned in
  [`.github/workflows/ci.yml`](.github/workflows/ci.yml)), enforced by
  `python3 tools/check_imports.py`.

## Installation

Add `radoxv/geometry` and its Phase-07 runtime dependencies to your `v.mod`:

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

Or install directly into `VMODULES`:

```sh
v install https://github.com/radoxv/base
v install https://github.com/radoxv/memory
v install https://github.com/radoxv/kernels
v install https://github.com/radoxv/collections
v install https://github.com/radoxv/codec
v install https://github.com/radoxv/geometry
```

## Quick Start

Compute an exact Shewchuk `orient2d` predicate, query a 2D `RTree`, transform
WGS 84 coordinates across explicit CRS axis orders and antimeridian bounds, and
compose a rigid frame `Transform` under `-gc none`.

```v
module main

import base.errors
import codec.json as cjson
import geometry
import geometry.geo
import geometry.spatial
import kernels.units

fn check_geo_bounds() ! {
	crs84 := geo.crs_wgs84_lon_lat()
	epsg4326 := geo.crs_epsg4326()
	rome := geo.new_geo_point(crs84, 12.4964, 41.9028)!
	rome_lat_lon := crs84.transform(rome, epsg4326)!
	assert rome_lat_lon.c0() == 41.9028 && rome_lat_lon.c1() == 12.4964

	pacific := geo.new_geo_bounds(crs84, -20.0, 20.0, 170.0, -170.0)!
	assert pacific.crosses_antimeridian()
	fiji := geo.new_geo_point(crs84, 178.44, -18.14)!
	assert pacific.contains(fiji)!
}

fn run() ! {
	m := units.unit_meter()
	a := geometry.new_point2(0.0, 0.0, m)!
	b := geometry.new_point2(3.0, 4.0, m)!
	c := geometry.new_point2(0.0, 1.0, m)!
	dist := a.distance(b)!
	assert dist.value() == 5.0
	assert geometry.orient2d(a, b, c)! == .counter_clockwise

	check_geo_bounds()!

	mut rt := geometry.new_rtree[int](geometry.RTreeConfig{
		unit:        m
		max_entries: 4
		max_items:   32
	})!
	defer {
		rt.destroy()
	}
	box := geometry.new_bounds2(0.0, 0.0, 2.0, 2.0, m)!
	rt.insert(box, 7)!
	mut hits := []geometry.RTreeHit[int]{len: 4}
	defer {
		unsafe { hits.free() }
	}
	n := rt.query_into(geometry.new_bounds2(1.0, 1.0, 3.0, 3.0, m)!, mut hits)!
	assert n == 1 && hits[0].item == 7

	glim := geo.GeoJsonLimits{
		json_limits:             cjson.JsonLimits{
			max_bytes:        4096
			max_depth:        16
			max_tokens:       256
			max_string_bytes: 256
			max_members:      64
		}
		max_features:            16
		max_coords_per_geometry: 64
		max_rings_per_polygon:   8
		max_properties:          16
	}
	raw := '{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[12.4964,41.9028]},"properties":{"city":"Rome"}}]}'.bytes()
	defer {
		unsafe { raw.free() }
	}
	mut fc := geo.parse_geojson(raw, glim, .reject)!
	defer {
		fc.destroy()
	}
	assert fc.len() == 1

	world := spatial.new_frame_id('world')!
	sensor := spatial.new_frame_id('sensor')!
	t := spatial.new_transform(world, sensor, geometry.new_point3(1.0, 2.0, 3.0, m)!,
		spatial.quaternion_identity())!
	obs := spatial.pose_identity(sensor, m)!
	in_world := spatial.transform(t, obs)!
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

See [`examples/basic/main.v`](examples/basic/main.v) for the runnable public
API example.

## Modules

Root module `geometry.v` (`import geometry`) exposes `geometry.version` and
planar/3D computational geometry alongside two symmetric submodules covering
the 3 V6 `geometry` surfaces:

| Module | Import | Use it for |
| --- | --- | --- |
| [Geometry](docs/modules/geometry.md) | `import geometry` | Explicit-unit `Point2`/`Point3`, `Bounds2`/`Bounds3`, `Segment2`, Shewchuk exact `orient2d`/`incircle`/segment intersection, OGC `Polygon2` & `convex_hull`, negative-coordinate spatial-hashing `Grid[T]`, and 2D `RTree[T]` with Morton bulk-loading & k-NN |
| [Geo](docs/modules/geo.md) | `import geometry.geo` | Explicit-axis `Crs` (CRS84, EPSG:4326, EPSG:3857, EPSG:4978 ECEF, WGS 84 UTM 1..60 N/S, local ENU), ellipsoidal/spherical geodesics, antimeridian-aware `GeoBounds`, bounded RFC 7946 GeoJSON subset via `codec.json`, and Hilbert/Morton `SpatialIndex[T]` |
| [Spatial](docs/modules/spatial.md) | `import geometry.spatial` *(alias `as gspatial` alongside `collections.spatial`)* | 0-heap `FrameId`, Hamilton unit `Quaternion` (with SLERP and geodesic angular distance), SO(3) `Rotation` (orthogonality & `det = +1`), frame-tagged `Pose`, and frame-checked SE(3) `Transform` composition |

### Honest Scope Boundaries

- `geometry.geo` implements deterministic pure-V EPSG/Snyder/Krüger/Bowring
  transformations for the **WGS 84** family and does **not** link an external
  `libproj` datum/grid-shift database (arbitrary historical datum transforms
  such as NAD27/NTv2 are out of scope).
- `geometry.geo` implements an explicit **RFC 7946 GeoJSON subset**
  (`FeatureCollection` and single `Feature`, `Point`, `MultiPoint`,
  `LineString`, `Polygon` with holes, optional 3D elevation, string IDs, and
  scalar properties); unsupported forms (`MultiLineString`, `MultiPolygon`,
  `GeometryCollection`, `null` geometry, numeric IDs, and nested object/array
  property values) fail closed with `err_invalid_geojson` (`181006`).
- `geometry.spatial` owns reusable SO(3)/SE(3) rigid geometry and explicit
  frame composition; time-buffered kinematic transform trees and sensor-fusion
  filters belong to upper layers (`robotics.frames`).

## Documentation

- [Architecture and acyclic DAG](docs/architecture.md) · [API design standard](docs/api-design.md)
- [Ownership, lifetime (`-gc none`), and error atomicity](docs/ownership-lifetime.md) · [Mathematical laws](docs/laws.md)
- [DRIFT contracts](docs/contract.md) · [Testing strategy](docs/testing.md) · [Governance](docs/governance.md) · [Evidence](docs/evidence.md)
- [Release checklist](docs/release.md)

## Verification & Development

Toolchain pins live in machine-readable manifests: compiler version and commit
in [`.v-version`](.v-version) and [`tools/v-commit`](tools/v-commit), semantic
linter policy in [`vlint.toml`](vlint.toml), tested dependency tags in
[`.github/workflows/ci.yml`](.github/workflows/ci.yml), and DRIFT baseline in
[`tools/drift/cli-version`](tools/drift/cli-version) and
[`tools/drift/revision`](tools/drift/revision) (3 contracts / 36 cases).

Install the runtime dependencies into `~/.vmodules` or check them out as sibling
directories named `base`, `memory`, `kernels`, `collections`, and `codec`.

```sh
export V_C_ERROR_BUG_REPORT_DISABLED=1
make check   # full gate: imports, docs, ext-probe, fmt, vet, test, lsan, lint, provenance, drift
make package # reproducible source archive and SHA256SUMS in .build/dist
```

<details>
<summary>Individual verification targets</summary>

```sh
make check-imports     # enforce acyclic Phase-07 DAG and strict allow-list
make check-docs        # verify version parity, Markdown links, module docs, DRIFT counts, and Quick Start snippet
make ext-probe         # verify external VMODULES consumer imports (GC default and -gc none)
make fmt               # verify V formatting across root, submodules, and examples
make vet               # reject any v vet diagnostic across all .v files including *_test.v
make test              # run all 6 native unit/law suites + example (GC default)
make lsan              # run all test suites + example under -gc none + ASan/LSan/UBSan (0 leaks)
make lint              # run vlint policy check (gc_none = true)
make bridge-provenance # verify SHA-256 digests of vendored tools/drift/bridges/drift_v
make drift-check       # validate .drift/ config, profile, and 3 contracts
make drift-gate        # execute tools/drift/tests/ bridge suite + contract mutants and run drift gate
```

</details>

GitHub Actions CI uses the organization-wide reusable workflow in
[`radoxv/.github`](https://github.com/radoxv/.github) (`v-library-ci.yml`)
with shared linter defaults. The local DRIFT gate and opt-in Countergreen
replay (`make countergreen`) are separate from ordinary CI.

## Community & Support

- [Contributing](https://github.com/radoxv/.github/blob/main/CONTRIBUTING.md) · [Code of Conduct](https://github.com/radoxv/.github/blob/main/CODE_OF_CONDUCT.md)
- [Support](https://github.com/radoxv/.github/blob/main/SUPPORT.md) · [Security reporting](.github/SECURITY.md) · [Changelog](CHANGELOG.md)
- Sponsor development on GitHub Sponsors: [rad-ox](https://github.com/sponsors/rad-ox)

## License

MIT License ([`LICENSE`](LICENSE)).
