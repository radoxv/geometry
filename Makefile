SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
export V_C_ERROR_BUG_REPORT_DISABLED := 1

# Verified compiler baseline is pinned in .v-version and tools/v-commit.
# If bootstrapping a local compiler archive under .toolchain/v, verify its
# SHA-256 before extraction and remove .toolchain/v/AGENTS.md after unzipping.
V ?= $(or $(abspath $(wildcard .toolchain/v/v)),$(shell command -v v))
VLINT ?= $(shell command -v vlint)
DRIFT ?= $(shell command -v drift)
COUNTERGREEN_RUNNER ?= v-hermetic
VERSION := $(shell sed -n "s/^[[:space:]]*version: '\(.*\)'[[:space:]]*$$/\1/p" v.mod)
EPOCH := $(shell git log -1 --format=%ct 2>/dev/null || date +%s)
OUT ?= .build/dist
BIN ?=
MODULE_DIRS := geo spatial
FMT_TARGETS := $(wildcard *.v) $(MODULE_DIRS) examples
VMOD_ROOT := $(CURDIR)/.build/vmodules
VMODULES_PATH := $(VMOD_ROOT):$(shell dirname '$(CURDIR)'):$(HOME)/.vmodules

COVERAGE_FILES := bounds.v calipers.v geo/bounds.v geo/crs.v geo/geojson.v \
	geo/spatial_index.v geometry.v grid.v polygon.v predicates.v rtree.v \
	spatial/pose.v spatial/rotation.v spatial/spatial.v sweep.v

.PHONY: vmod-shim check check-imports check-docs ext-probe test coverage fmt vet lsan tsan check-ci lint drift-check drift-gate bridge-provenance countergreen package clean

vmod-shim:
	@mkdir -p '$(VMOD_ROOT)'
	@ln -sfn '$(CURDIR)' '$(VMOD_ROOT)/geometry'

check-imports:
	python3 tools/check_imports.py

check-docs: vmod-shim
	V='$(V)' VMODULES='$(VMODULES_PATH)' python3 tools/check_docs.py --check-snippets

test: vmod-shim
	V='$(V)' VMODULES='$(VMODULES_PATH)' python3 tools/test.py

coverage: vmod-shim
	rm -rf -- .build/cover
	mkdir -p .build/cover
	VMODULES='$(VMODULES_PATH)' '$(V)' -coverage .build/cover test ./*_test.v $(MODULE_DIRS)
	'$(V)' cover --json .build/cover/report.json .build/cover
	@set --; for file in $(COVERAGE_FILES); do \
		path=$$(realpath -e -- "$$file") || exit 1; set -- "$$@" --expect "$$path"; \
	done; python3 tools/check_v_coverage.py .build/cover/report.json --fail-under 65 "$$@"

fmt:
	'$(V)' fmt -verify $(FMT_TARGETS)

vet: vmod-shim
	V='$(V)' VMODULES='$(VMODULES_PATH)' python3 tools/test.py --vet-only

# Compile and run every module test binary AND public example directly under
# -gc none + ASan/LSan/UBSan to verify 0 leaks without instrumenting vtest.
lsan: vmod-shim
	@mkdir -p .build/lsan
	@mapfile -t test_files < <(find . -maxdepth 2 \( -name '*_test.v' \) ! -path './tools/*' ! -path './.build/*' ! -path './.vendor/*' | sed 's|^\./||' | sort); \
	if [ "$${#test_files[@]}" -eq 0 ]; then echo "no *_test.v files found" >&2; exit 1; fi; \
	for f in "$${test_files[@]}"; do \
		slug="$${f%.v}"; \
		slug="$${slug//\//_}"; \
		out=".build/lsan/$$slug"; \
		echo "[lsan] $$f"; \
		VMODULES='$(VMODULES_PATH)' '$(V)' -nocache -skip-running -gc none -cc gcc -cflags '-O0 -fsanitize=address,leak,undefined' -o "$$out" "$$f"; \
		ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 LSAN_OPTIONS=exitcode=23 \
		UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 "$$out"; \
	done
	@shopt -s nullglob; examples=(examples/*/main.v); \
	if [ "$${#examples[@]}" -eq 0 ]; then echo "no examples/*/main.v files found" >&2; exit 1; fi; \
	for f in "$${examples[@]}"; do \
		dir="$${f%/main.v}"; \
		out=".build/lsan/$${dir//\//_}"; \
		echo "[lsan] $$f"; \
		VMODULES='$(VMODULES_PATH)' '$(V)' -nocache -gc none -cc gcc -cflags '-O0 -fsanitize=address,leak,undefined' -o "$$out" "$$dir"; \
		ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 LSAN_OPTIONS=exitcode=23 \
		UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 "$$out" >/dev/null; \
	done


TSAN_TESTS := geometry_test.v geo/geo_test.v spatial/spatial_test.v

tsan: vmod-shim
	@mkdir -p .build/tsan
	@for f in $(TSAN_TESTS); do \
		slug="$${f%.v}"; \
		out=".build/tsan/$${slug//\//_}"; \
		echo "[tsan] $$f"; \
		VMODULES='$(VMODULES_PATH)' '$(V)' -nocache -skip-running -gc none -cc gcc -cflags '-O1 -g -fno-omit-frame-pointer -fsanitize=thread' -o "$$out" "$$f"; \
		TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1 setarch "$$(uname -m)" -R "$$out"; \
	done

# Verify an external VMODULES consumer can import and run geometry, geometry.geo,
# and geometry.spatial alongside lower layers under both GC default and -gc none.
ext-probe: vmod-shim
	@tmp=$$(mktemp -d); \
	trap 'rm -rf "$$tmp"' EXIT; \
	printf 'module main\nimport base.errors\nimport kernels.units\nimport codec.json as cjson\nimport geometry\nimport geometry.geo\nimport geometry.spatial\nfn probe() ! {\n\tassert geometry.version == \x27$(VERSION)\x27\n\tm := units.unit_meter()\n\ta := geometry.new_point2(0.0, 0.0, m)!\n\tb := geometry.new_point2(3.0, 4.0, m)!\n\td := a.distance(b)!\n\tassert d.value() == 5.0\n\tc := geometry.new_point2(0.0, 1.0, m)!\n\tassert geometry.orient2d(a, b, c)! == .counter_clockwise\n\trv := [geometry.new_point2(0.0, 0.0, m)!, geometry.new_point2(4.0, 0.0, m)!, geometry.new_point2(4.0, 3.0, m)!, geometry.new_point2(0.0, 3.0, m)!]\n\tdefer { unsafe { rv.free() } }\n\tmut poly := geometry.new_polygon2(rv)!\n\tdefer { poly.destroy() }\n\tassert poly.diameter()!.distance()!.value() == 5.0\n\tassert poly.width()!.distance()!.value() == 3.0\n\tassert poly.min_area_bounding_box()!.area()!.value() == 12.0\n\tassert poly.min_perimeter_bounding_box()!.perimeter()!.value() == 14.0\n\trt_items := [geometry.RTreeItem[int]{ bounds: geometry.new_bounds2(0.0, 0.0, 1.0, 1.0, m)!, item: 1 }, geometry.RTreeItem[int]{ bounds: geometry.new_bounds2(2.0, 2.0, 3.0, 3.0, m)!, item: 2 }]\n\tdefer { unsafe { rt_items.free() } }\n\tmut rt_str := geometry.bulk_load_rtree_with_policy[int](geometry.RTreeConfig{ unit: m, max_entries: 4, max_items: 8 }, rt_items, .str)!\n\tdefer { rt_str.destroy() }\n\tassert rt_str.len() == 2\n\tsw_segs := [geometry.new_segment2(a, b)!, geometry.new_segment2(geometry.new_point2(0.0, 4.0, m)!, geometry.new_point2(3.0, 0.0, m)!)!]\n\tdefer { unsafe { sw_segs.free() } }\n\tassert geometry.count_segment_intersections(sw_segs)! == 1\n\twgs := geo.crs_wgs84_lon_lat()\n\tepsg := geo.crs_epsg4326()\n\tgp := geo.new_geo_point(wgs, 12.4964, 41.9028)!\n\tswapped := wgs.transform(gp, epsg)!\n\tassert swapped.c0() == 41.9028 && swapped.c1() == 12.4964\n\tpf := geo.geodesic_radius_bounds(gp, 10000.0, .wgs84_ellipsoid)!\n\tassert pf.is_valid()\n\tlim := geo.GeoJsonLimits{ json_limits: cjson.JsonLimits{ max_bytes: 4096, max_depth: 16, max_tokens: 256, max_string_bytes: 256, max_members: 64 }, max_features: 16, max_coords_per_geometry: 64, max_rings_per_polygon: 8, max_properties: 16 }\n\traw := \x27{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[12.4964,41.9028]},"properties":{}}]}\x27.bytes()\n\tdefer { unsafe { raw.free() } }\n\tmut fc := geo.parse_geojson(raw, lim, .reject)!\n\tdefer { fc.destroy() }\n\tassert fc.len() == 1\n\tworld := spatial.new_frame_id(\x27world\x27)!\n\tbase_link := spatial.new_frame_id(\x27base_link\x27)!\n\tq := spatial.quaternion_identity()\n\tt := spatial.new_transform(world, base_link, geometry.new_point3(1.0, 2.0, 3.0, m)!, q)!\n\tp := spatial.pose_identity(base_link, m)!\n\tout := spatial.transform(t, p)!\n\tassert out.frame().equals(world) && out.position().x() == 1.0\n}\nfn main() {\n\tprobe() or {\n\t\terrors.destroy_error(err)\n\t\teprintln(\x27ext-probe failed\x27)\n\t\texit(1)\n\t}\n}\n' > "$$tmp/ext_probe.v"; \
	(cd "$$tmp" && VMODULES='$(VMODULES_PATH)' '$(V)' -W run ext_probe.v && VMODULES='$(VMODULES_PATH)' '$(V)' -W -gc none run ext_probe.v)

lint:
	@test -n '$(VLINT)' || { echo 'vlint not found in PATH' >&2; exit 2; }
	'$(VLINT)' check-config --config vlint.toml .
	'$(VLINT)' --config vlint.toml --fail-on-warn --check-suppressions .

drift-check:
	@test -n '$(DRIFT)' || { echo 'drift not found in PATH' >&2; exit 2; }
	'$(DRIFT)' check .drift

drift-gate: vmod-shim bridge-provenance
	@test -n '$(DRIFT)' || { echo 'drift not found in PATH' >&2; exit 2; }
	@rm -rf .build/events .build/mut-events .build/resolved
	@mkdir -p .build/resolved .build/events .build/mut-events
	'$(DRIFT)' show .drift/contracts --as json --out .build/resolved >/dev/null
	'$(DRIFT)' mutants .drift/contracts --out .build/mutants.json >/dev/null
	VJOBS=1 VMODULES='$(VMODULES_PATH):$(CURDIR)/tools/drift/bridges' DRIFT_CLI='$(DRIFT)' \
		DRIFT_RESOLVED=.build/resolved DRIFT_EVENTS=.build/events \
		DRIFT_MUTANTS=.build/mutants.json DRIFT_MUTATION_EVENTS=.build/mut-events \
		'$(V)' -W -gc none test tools/drift/tests
	'$(DRIFT)' gate .drift/contracts --events .build/events \
		--mutants .build/mutants.json --mutation-events .build/mut-events --explain

bridge-provenance:
	sha256sum -c --quiet tools/drift/bridges/drift_v/PROVENANCE.sha256

check: check-imports check-docs ext-probe fmt vet test lsan lint bridge-provenance drift-check drift-gate

check-ci: check tsan

countergreen: export CG_DIR_INPUT := $(COUNTERGREEN_DIR)
countergreen: export CG_CONFIG_INPUT := $(COUNTERGREEN_CONFIG)
countergreen: export CG_RUNNER_INPUT := $(COUNTERGREEN_RUNNER)
countergreen:
	@repo=$$(pwd -P); \
	for name in COUNTERGREEN_DIR COUNTERGREEN_CONFIG; do \
		case "$$name" in \
			COUNTERGREEN_DIR) input="$$CG_DIR_INPUT";; \
			COUNTERGREEN_CONFIG) input="$$CG_CONFIG_INPUT";; \
		esac; \
		if [[ -z "$$input" ]]; then echo "countergreen: $$name is required and must be outside the candidate repo" >&2; exit 2; fi; \
		if ! path=$$(realpath -e -- "$$input"); then echo "countergreen: invalid $$name: $$input" >&2; exit 2; fi; \
		case "$$path" in "$$repo"|"$$repo"/*) echo "countergreen: $$name must be outside the candidate repo" >&2; exit 2;; esac; \
		case "$$name" in COUNTERGREEN_DIR) cg_dir="$$path";; COUNTERGREEN_CONFIG) config="$$path";; esac; \
	done; \
	if ! replay=$$(realpath -e -- "$$cg_dir/scripts/review_replay.py") || \
	   [[ ! -f "$$config" || ! -f "$$replay" || "$$replay" == "$$repo/"* ]]; then \
		echo "countergreen: expected an external policy file and Countergreen replay script" >&2; exit 2; \
	fi; \
	cd -- "$$(dirname -- "$$config")"; \
	python3 -B "$$replay" $(COUNTERGREEN_ARGS) --config "$$config" \
		--runner "$$CG_RUNNER_INPUT" --repo-root "$$repo"

package:
	tools/package.sh geometry '$(VERSION)' '$(EPOCH)' '$(OUT)' $(if $(BIN),'$(BIN)')

clean:
	rm -rf .build dist
