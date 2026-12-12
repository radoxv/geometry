# Architecture & Acyclic Phase-07 DAG

`radoxv/geometry` is a Phase-07 V6 scientific/vertical library providing
explicit-unit computational geometry, WGS 84 GIS coordinate systems and GeoJSON
I/O, and SO(3)/SE(3) rigid pose geometry.

## 1. Module Graph (Strictly Acyclic, 2 Internal Layers)

```text
          +-------------------+        +--------------------+
          |   geometry.geo    |        |  geometry.spatial  |
          +---------+---------+        +----------+---------+
                    |                             |
                    +--------------+--------------+
                                   v
                           +---------------+
                           |   geometry    |
                           +-------+-------+
                                   |
    +--------------+---------------+---------------+--------------+
    v              v               v               v              v
radoxv/base   radoxv/memory  radoxv/kernels  radoxv/collections  radoxv/codec
(base.errors)  (memory)       (units,         (collections.       (codec.json —
                               numeric,        spatial.morton2)    geo only)
                               bytes)
```

### Enforced Runtime Import Matrix (`tools/check_imports.py`)

| Module | Internal imports | External ecosystem imports | Audited `vlib` |
| --- | --- | --- | --- |
| `geometry` (root) | — | `base.errors`, `memory`, `kernels`, `kernels.units`, `kernels.numeric`, `collections.spatial` | `math` |
| `geometry.geo` | `geometry` | `base.errors`, `memory`, `kernels`, `kernels.units`, `kernels.bytes`, `collections.spatial`, `codec.json` | `io`, `math`, `os` |
| `geometry.spatial` | `geometry` | `base.errors`, `kernels`, `kernels.units`, `kernels.numeric` | `math` |

- `geometry.geo` and `geometry.spatial` never import each other.
- `drift_v` is strictly forbidden in production and example sources; it is
  confined to `tools/drift/tests/`.
- Bare `import geo` and `import spatial` are rejected inside the repository to
  prevent directory shadowing; all consumers use qualified `geometry.geo` and
  `geometry.spatial`.

## 2. Progressive Dogfooding of Lower Layers

Rather than duplicating lower-layer abstractions, `radoxv/geometry` directly
reuses:

- **`base.errors`**: `new_literal`, `destroy_error`, `code_of`, `category_of`,
  and canonical `errors.Code` categories across disjoint block `180000..182999`.
- **`memory`**: `memory.Buffer[T]`, `checked_add_u64`, `checked_mul_u64`, and
  `check_array_metadata_cap` for leak-free, overflow-checked backing storage in
  `Grid[T]`, `RTree[T]`, and `geo.SpatialIndex[T]` (while `Polygon2` and GeoJSON
  containers own pre-sized V slices released in `destroy()`).
- **`kernels.units` & `kernels.numeric` & `kernels.bytes`**:
  `units.Unit`/`units.Dimension`/`units.Quantity` for explicit coordinate length
  units and area/volume/distance quantities; `numeric.Accumulator` and
  `numeric.norm_l2` for compensated Shoelace area and overflow-safe Euclidean
  norms; `bytes.equal_bytes`/`bytes.validate_utf8` for zero-alloc byte checks.
- **`collections.spatial`**: `morton2` Z-order bit interleaving for R-tree
  Morton bulk-loading (`geometry.RTree` and `geo.SpatialIndex`).
- **`codec.json`**: RFC 8259 strict `parse`, `JsonView`, `JsonLimits`,
  `DuplicateKeyPolicy`, `Encoder`, and `EscapePolicy` for bounded RFC 7946
  GeoJSON parsing and serialization.

## 3. Architectural Boundaries & Non-Goals

- **`geometry` vs `collections.spatial`**: `collections.spatial` provides
  fixed-world uniform grids, quadtrees, and 3D ray BVHs over unitless raw
  descriptors. `geometry` provides explicit-unit primitives, Shewchuk exact
  predicates, validated OGC polygons, unbounded negative-coordinate spatial
  hashing (`Grid[T]`), and 2D dynamic/bulk-loaded `RTree[T]` with k-NN.
- **`geometry.geo` vs `libproj`**: Pure-V deterministic WGS 84 CRS family
  (CRS84, EPSG:4326, EPSG:3857, EPSG:4978 ECEF, WGS 84 UTM 1..60 N/S, local
  ENU); no external `libproj` C dependency or grid-shift datum tables.
- **`geometry.spatial` vs `robotics.frames`**: Reusable SO(3)/SE(3) rigid
  algebra and static frame composition chains; time-indexed TF trees,
  interpolation buffers, and sensor fusion live in upper robotics layers.
