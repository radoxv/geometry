# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| Latest release | Yes |

## Reporting a Vulnerability

Do not disclose vulnerabilities in public issues, discussions, or pull requests.
Use [GitHub Private Vulnerability Reporting](https://github.com/radoxv/geometry/security/advisories/new).

Include the affected version, OS and architecture, V version (`v version`),
a minimal reproduction, and the impact and conditions needed to trigger it.

## Security Model and Verification

- **Minimal acyclic dependencies.** All 3 modules (`geometry`, `geometry.geo`,
  `geometry.spatial`) depend exclusively on `radoxv/base`, `radoxv/memory`,
  `radoxv/kernels`, `radoxv/collections`, `radoxv/codec`, and audited V `vlib`
  (`.v-version`), enforced by `python3 tools/check_imports.py`.
- **Untrusted input bounds.** GeoJSON parsing (`geo.parse_geojson` and
  `geo.read_geojson`) enforces explicit `GeoJsonLimits` (bytes, JSON depth,
  tokens, features, coordinates per geometry, polygon rings, properties) before
  allocating output storage; `Grid` and `RTree` enforce explicit `max_items`,
  `max_item_cells`, and `max_query_cells` bounds.
- **No external C GIS runtime.** CRS transformations are deterministic pure-V
  implementations for the WGS 84 family; no untrusted native plugins or
  external `libproj` libraries are loaded.
- **Manual-memory safety.** `make lsan` verifies 0 leaks and 0 ASan/UBSan
  findings under `-gc none`, and `vlint` enforces `vlint.toml`.
- **Offline verification.** The Makefile exports
  `V_C_ERROR_BUG_REPORT_DISABLED=1` so V checks never upload compile snippets.
  `make bridge-provenance` verifies the vendored DRIFT V bridge against
  `tools/drift/bridges/drift_v/PROVENANCE.sha256`.
