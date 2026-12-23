# Development tools

These tools are explicitly invoked for development. They are not loaded by the
production entry, do not change Widget/layout contracts, and do not add a Define
content entry point.

## Lua formatting

`format_lua.py` runs EmmyLua `luafmt` using `project.conf`'s `luafmt` executable
or PATH. The committed `luafmt.toml` selects LuaJIT syntax, four-space indentation,
120-column layout and EmmyLua annotation alignment. Existing quote choices, call
parentheses and line endings are preserved; semantic style and complete type
contracts still require review and static analysis.

```text
python tools/format_lua.py check
python tools/format_lua.py write
python tools/format_lua.py check --json
python tools/format_lua.py write lib/src/layout
python tools/format_lua.py check lib/src/layout
python tools/format_lua.py write host/mpv_define.lua
python tools/format_lua.py check host/mpv_define.lua
```

Run from any working directory; paths are relative to the repository root.
With no paths, the tool selects staged, modified and untracked Lua files from Git;
deleted files and Git-ignored untracked files are excluded. Explicit paths select
files/directories independently of Git changes. `check` is read-only and
returns 1 for required changes, including JSON mode (the wrapper corrects
luafmt 0.25.1's zero exit code for JSON differences); `write` invokes
`--write --verify`. Run `check` after writing, then the Lua and EmmyLua checks
required by the repository guide. An empty default selection succeeds without
starting the formatter. These rules apply equally to every source directory.

Equivalent direct commands are:

```text
luafmt --config luafmt.toml --recursive --check lib/src/layout
luafmt --config luafmt.toml --recursive --write --verify lib/src/layout
luafmt --explain-config lib/src/layout/constraints.lua
```

`.luafmtignore` excludes local planning/scratch/environments, the third-party
test runner, generated metadata and historical design sources. Preserve those
boundaries when selecting explicit paths. Formatting does not supply missing
type annotations or establish runtime equivalence.

## Annotation review

`audit_lua_annotations.py` lists likely missing named-function parameter and return
annotations, constructor overloads, and unlocalized global reads. `--fields` adds
approximate own/inherited instance-field coverage. It uses a small Lua lexer so
strings and comments do not produce fake declarations; the output is a review
list, not proof of complete types. Inline callbacks normally inherit a field/call
signature, exact overrides may inherit annotations, and generic/dynamic table
contracts still need manual inspection.

```text
python tools/audit_lua_annotations.py player lib
python tools/audit_lua_annotations.py host define --fields --json
python tools/audit_lua_annotations.py player lib --compare-ref HEAD --allow-local-aliases --json
```

Paths default to `player` and `lib`; generated glyph annotations are excluded.
The optional comparison checks executable token sequences without running Lua.
`--allow-local-aliases` removes `local name = name` declarations from comparison;
it does not prove that caching a global is behaviorally equivalent. Import
reordering or normal formatting changes can also produce differences and need
review. The command is read-only; exit 1 indicates token differences and 2 an
input/tool error. Annotation findings alone do not set a failing exit code.

## Language pack template

Run `python tools/generate_locale.py` from the project root to update
[the English template](../locales/en.json) from the player and Material catalogs.
It uses LuaJIT and the same bootstrap as the Lua suite. Pass `--check` to detect
drift without writing. The command only targets the repository template.

## Extension metadata

`generate_meta.py` derives package/type hints from the three owning catalogs and
host-selected builtins. `--check` verifies the committed `meta/elxosc.lua`;
repeatable `--declarations` composes extension JSON descriptors, checking names,
named type intersections and same-name conflicts before writing `--output`.
Generated metadata is editor input only. Setup and a typed payload example are
documented in [meta/README.md](../meta/README.md).
It declares `elxosc.meta.Builtins` table members for scope functions and the two
default class factories, without adding editor globals or implicit component exports.

## ASS measurement

The general host utility accepts already encoded ASS without report metadata:

```lua
local measure_mod = require 'host.ass_measure'
local service = measure_mod.AssMeasure({ res_x = 640, res_y = 360 })
local raw, err, kind = service:measure(ass_data)
local removed, cleanup_error = service:dispose()
```

It fixes and floors resolution at initialization, allocates one private hidden overlay
and reuses the native command table. `raw` is the host table unchanged, including `{}`
for an empty image; failures return nil/error/kind. Callers own disposal in both success
and exception paths. `dispose()` is idempotent after success; failed removal retains
the ID for an explicit cleanup retry but closes measurement. It does not cache bounds,
scan trusted ASS for NUL or produce report objects. Generators and external input
adapters validate their content. Existing AssCanvas/Paragraph output can be passed
directly; no Widget mounting or Record replay is required for ordinary measurement.

Run from the repository root with the test dependencies and a working mpv/mpv.net:

```text
uv run --group test python tools/ass_measure.py --output tmp/ass-measure.json --markdown tmp/ass-measure.md
uv run --group test python tools/ass_measure.py --input my-samples.json --repeats 3 --output tmp/custom-bounds.json
```

`--host` or `ELXOSC_MPV_BINARY` selects the executable. The tool uses the real-host
fixture's temporary config and ownership-bounded cleanup. It loads only its driver,
disables built-in OSC, and supplies the repository font directory. It waits for a
nonzero OSD viewport stable for 250 ms, rejects viewport changes during sampling,
and never retries a timed-out measurement. `--timeout` defaults to 5 seconds per
wait/IPC operation (maximum 60); fixture startup and cleanup have their own bounds.

Omitting `--input` selects six Widget/Element/RenderObject samples: Latin text, CJK
text, Material Symbols play icon, paint-only scaled text, clipped text and a composed
row. `ass_measure_samples.lua` paints to RecordCanvas, replays those drawing calls
into AssCanvas at (50, 50), and retains the logical box and operation names.

Custom input schema v1:

```json
{
  "schema_version": 1,
  "scene": "my-text",
  "scene_version": 1,
  "samples": [
    {
      "name": "label",
      "data": "{\\an7\\pos(50,50)\\fs24\\fnArial\\bord0}Label",
      "res_x": 640,
      "res_y": 360,
      "metadata": {"font_family": "Arial", "font_size": 24}
    }
  ]
}
```

Names must be unique and nonempty; 1–64 samples are allowed. `data` is a NUL-free
static `ass-events` payload and may be empty. Resolution is an integer in 1–16384;
scene version is a positive integer. Optional `metadata` and `logical` evidence
are retained without interpreting them as host metrics. Built-in requests use
640×360; actual OSD dimensions are recorded separately.

The CLI driver reuses one hidden measurement instance per resolution for the entire
batch, then disposes all instances. `tools/ass_measure_report.lua` audits raw bounds
and converts them to schema v1; `lifecycle` records instance/removal counts. Results distinguish `ok`,
`empty`, `unavailable`, and `error`; cleanup errors prevent success. Empty host
tables omit bounds. Nonempty bounds have `left/top/right/bottom/width/height` in ASS
request coordinates. The report keeps all repeats, stability, payload/request
SHA-256, source commit, font-file hash, platform, actual OSD, mpv/FFmpeg/Lua versions,
available libass version logs and font fallback selection. JSON is the full artifact;
Markdown is a compact table.

Exit code is 0 for stable successful/empty measurements, 1 for invalid input,
host/command/timeout/cleanup errors or unstable results, and 2 for an unavailable
host/API. Failure reports contain no fabricated bounds. A missing real-host test
executable skips; the CLI always emits an explicit unavailable report instead.

Bounds describe renderer image rectangles and may include padding. They do not
prove precise glyph ink, baseline, ascent/descent, optical centering or scan-out.
Logical boxes and painted host bounds are deliberately compared as different
quantities. Font fallback and actual viewport affect measurements. The service
does not supply runtime text measurement or update the framework estimator.

## Hover probes

`hover_driver.py` validates one shared direct-pointer workload on bare LuaJIT and
an isolated real host. It uses the production `MpFrameClock → Scheduler → App`
pipeline: a scoped mp boundary supplies logical time and requested timer delivery,
without replacing Scheduler state or manually duplicating render phases.

```text
uv run --group test python tools/hover_driver.py --frames 16 --adapter both --output tmp/hover-driver.json
uv run --group test python tools/hover_driver.py --scenes playing burst --frames 64 --adapter lua --output tmp/hover-lua.json
```

The versioned scenes cover paused fixed/varying time labels, playing/stationary
state updates, burst, clean frames, nested data, viewport/font replacement and
preview capability/leave. The two adapters share composition, state, event order
and logical frames. Both encode ASS; only the host submits real overlays and runs
an independent final `compute_bounds`. Both use the same estimate fallback at the
measurement boundary. `hover_measure.py --native-pair` separately checks native
text request record/replay and paced raster checkpoints. Visible frames remain
unobserved. Logical 240Hz timestamps are not measured FPS.

The default validation command publishes behavior evidence: per-frame
ASS, ordered regions, hit paths/local points, dispatch/capture, player snapshots,
Tooltip/prepared text and actual draw positions/rows, preview actions, dirty/build/
layout/prepare/paint/present counts and enabled sections. It checks pointer/state/
requested timer conservation and compares normalized outputs. Heavy oracle work
is outside service timers, and measurement modes omit per-frame oracle work. CLI reports contain source/trace/
behavior/font hashes and runtime identity; dependencies changing during a run fail.

Native mouse/media observers and key callbacks are isolated only in the staged
driver. Input section/mouse-area policy and production frame/presenter deduplication
still run. This is not proof of native input delivery latency or key binding routing.
State updates precede pointer dispatch and the frame build, so a capability change
can dispatch once through the previous callback before that build clears it; the
oracle preserves this existing ordering.

`--frames` is bounded to 0–512, `--timeout` to 0.1–60 seconds, and JSON reports to
64 MiB. Timers, observer/event registrations, active sections, root/clock state and
owned overlay IDs are checked after shutdown; boundary slots and instance hooks
are restored on failure. The fixture exits via owned process cleanup. `--host` or
`ELXOSC_MPV_BINARY` selects the executable; local defaults come from `project.conf`.
Direct-pointer hosts opt into fixture `quiet=True`. Windows starts the host on
a private desktop, with file logging and no console. Its video and IME windows
are isolated from the user's input desktop throughout startup and teardown.
Real VO/ASS/libass remain active; this is not `vo=null` or an offscreen estimate.
The fixture defaults to quiet. `quiet=False` is an explicit opt-in for physical
mouse input, screenshots or visual inspection; keyboard IPC needs no foreground.
After script readiness, the fixture checks stable minimization. Fixed-viewport
probes can restore and resize the video window on the same private desktop.
Use `test/test_hover_driver.py` and `test/real_host/test_hover_driver_real.py` for
the related behavior/timeout/real renderer regressions.

`hover_measure.py` runs the same driver in separate `baseline`, `phase`,
`class-count`, `table-sites`, `sample-function`, `sample-line`, `gc`, and `gc-off`
processes. It compares their actual pointer/state/frame/paint/prepare/submit work
and final ASS against independent validation passes. Class and selected table-site
counts must also match between adapters. Baseline omits deep instrumentation;
every mode retains the small driver counters and timer-dispatch boundary cost.

```text
uv run --group test python tools/hover_measure.py --scenes paused-ms playing --frames 256 --warmup 64 --rounds 3 --native-pair --output tmp/hover-measure.json
uv run --group test python tools/hover_measure.py --scenes environment preview --frames 64 --warmup 16 --rounds 3 --modes baseline phase table-sites --output tmp/hover-environment.json
```

`--data-entries 4|32|128` fixes metadata/chapter/track/cache pressure; `--burst-moves
1|4|16` fixes moves per frame, and `--environment-scale` adds scale replacement.
`--style-updates` alternates title/time/description colors every four steps through
the production root update while keeping pointer positions and logical time unchanged.
The phase mode also records text-layout calls on the initially active App service
beneath build/layout/prepare. Explicit layouts and services created by environment
replacement need separate instrumentation; an absent phase does not imply zero calls.
Variants are recorded in the trace and compared separately from the defaults.

Warmup replays the same scene with a monotonic logical-time offset. `service`
includes frame-outside state copy/notification, activity and dispatch, then any
requested Scheduler frame. Nested phase records contain calls, frame/batch IDs,
inclusive/exclusive durations and mean/p50/p95/p99/max. `layout` contains `prepare`,
`regions` contains navigation, and state contains Store notification. Their tail
percentiles cannot be added. Phase wrappers include clock, pcall and return-table
cost; separate mode ratios describe observed overhead plus natural JIT/GC noise,
without subtracting an empty-function constant or claiming negative overhead.

The `style_updates` trace changes text color through the production root while
preserving the pointer and clock sequence. Phase mode tracks the initial App
service's text layout separately from native measurements. Its timing includes
the probe. If an explicit service or replacement environment is used, the probe
cannot establish how many calls it made.

Class mode counts the default `object.__new` entry once per actual runtime class,
with constructor definition and stage, after warmup and before final oracle/GC/
export/cleanup. It does not count every inherited `__init` as another instance.
Custom `__new` paths and name/definition collisions require renewed coverage audit
when dependencies change. It does not measure physical allocator bytes or exact
constructor self time; function/line samples provide separate class-call evidence.

Class mode also registers independent dataclasses exported by geometry, transform,
constraints, color, Paint, TextPaint and Paragraph. It completes them before warmup
and wraps each cached class call, preserving custom allocation/init and restoring
the original call on stop.
Calls that throw count as entries; direct `dataclass.allocate`, unregistered classes
and custom std allocators are outside coverage. Inherited init is not another
instance. Baseline mode does not finish or wrap these classes. Probe timing includes
the changed call path and is compared separately from uninstrumented service.

Table mode loads checked source markers in four modules through fresh-process
preloads; production files remain untouched. Sites distinguish table/record
creation, field writes, node/clip visits, child-array-return calls and repeated
dirty propagation. A multichild array-return call returns an existing array.
Coverage names/categories and original source hashes are recorded; absent sites
do not establish zero global table allocation. Marker mismatches fail explicitly.

Sampling uses 10ms function or line intervals, at most 2048 stack keys, and records
sample/VM-state/overflow counts. A sparse stack is a clue, not a precise call-time
ranking. GC controls independently record starting/ending heap and heap after two
full collections; GC-off is bounded by the trace. Retained heap still contains the
live App, caches, JIT metadata and profiler structures, not just production objects.

`--native-pair` records full ASS measurement requests/bounds/errors from a real
host and strictly replays them in Lua; native durations are separate. It also runs
a paced trace with three independent raster checkpoints after yielding execution
to mpv. Waiting, checkpoints and final raster work are outside the service timer;
the minimized window's actual visible frames and scanout remain unobserved.

Each adapter/runtime gets its own at least-three-round report, baseline range and
pre-candidate noise gate; cross-runtime subtraction is not a libass measurement.
Every completed scene is additionally saved as `.partial.json`, explicitly marked
partial. Failure output is `status:error`, never a successful zero-cost result.
Reports and mode keys/calls are bounded; all hosts use quiet owned cleanup. Source
and dependency hashes are checked before/after each complete run. The related
regressions are `test_hover_profiler.lua` and `test_hover_measure.py`.

`benchmark_player_hover.lua` investigates the offline Lua path;
`benchmark_real_player_hover.py` and `player_hover_probe.lua` measure real-player
input through ASS submission. This benchmark brings its Windows player to the
foreground and moves the desktop cursor in both `--modes observe` and
`--modes mouse_move`, for both paused and playing media. The default rates are
60 and 240 Hz. The `--offline` option changes text measurement and still drives
the same cursor. The automated input tests and memory probe use IPC or staged
App input on their quiet hosts.

```text
uv run --group test python tools/benchmark_real_player_hover.py --seconds 4 --output tmp/player-hover.json
uv run --group test python tools/benchmark_real_player_hover.py --rates 240 --modes observe --debug true --seconds 4 --output tmp/player-hover-debug.json
```

The tool generates H.264 media with ffmpeg and supports 60/240 Hz input, pause/play
and debug toggles. Windows moves target a fixture-owned native window; only temporary
staging loads the probe. Production uses the `mouse-pos` observer; `mouse_move` is a
staging-only forced-binding experiment, not a replacement production input mode.
`--host` or `ELXOSC_MPV_BINARY` selects the executable.

Latency ends at the first ASS submission for each input sequence; repeated paints
from playback do not count as new input latency. Dirty counts include all frames.
Input and OS-move timing use the same monotonic clock; p50/p95 use nearest-rank.
The report records actual input rate, received events, tooltip submissions and
frame phases. It does not measure libass pixels, scan-out, external thumbfast or
ModernX. Short samples and probe overhead cannot establish universal frame rates.

The real hover trace records local prepare separately from layout (exclusive
timings), native text-call deltas and cache hits per frame. JSON distributions
include p50/p95/p99. Native shaping, cache work and ASS encoding remain synchronous;
moving measurement out of paint is a phase contract, not a throughput guarantee.
The probe also records each hidden native request's elapsed time, complete-frame
native counts, unique labels, input coalescing, ASS event/payload sizes, generations
and hashes of staged sources. `--warmup`, `--label-mode fixed`, `--milliseconds`,
`--cold`, `--font`, `--resize WIDTHxHEIGHT`, and `--scale` select text/environment
workloads. `--offline` disables native only in staging as a same-code estimate
control; `--thumbfast` uses a protocol peer, without thumbnail decoding.
`--title` supplies a generated long-media-title workload. A `--cold` refresh clears
the layout's result cache after warmup; it does not cool the host's font cache.

```text
uv run --group test python tools/benchmark_real_player_hover.py --warmup 3 --seconds 8 --rates 240 --modes observe --playback paused --milliseconds --cold --output tmp/hover-cold.json
```

Selected historical data:

- [Real-player scenes](../dev/benchmark/player-hover-real-2026-11-05.json)
- [Debug supplement](../dev/benchmark/player-hover-real-debug-2026-11-05.json)

Use each artifact's source version and environment when interpreting it. Playback
can rebuild the Main provider chain and refresh layout/input regions; compare the
same real scenes after an optimization rather than inferring performance from
paused or offline output.

## Framework and measurement benchmark

```text
uv run --group test python tools/benchmark.py --output tmp/core.json --markdown tmp/core.md
uv run --group test python tools/benchmark.py --baseline tmp/core.json --output tmp/core-comparison.json
uv run --group test python tools/benchmark.py --host-measure --host /path/to/mpv --output tmp/core-host.json
```

`benchmark_core.lua` runs on bare LuaJIT without `mp` or a stub. Fixed small, 64-level
deep, 128-child and default Main scenes measure description, mount/dispose, reconcile,
State dirty rebuild/finalize, Element/Render traversal, dirty/clean layout, dirty/cached
regions, Record/ASS paint and payload concatenation. Every iteration compares direct
ASS with replayed Record operations byte for byte outside timing. Dirty layout marks
all nodes before timing. These are phase samples, not a single production-frame sum.

Defaults are 100 measured iterations, 30 warmup iterations and three fresh LuaJIT
processes. JSON retains each round's mean/p50/p95/max; displayed p50/p95 are medians
of per-round percentiles. Comparisons require matching runtime/platform/JIT/clock,
viewport, scenario version, sampling and output hash. Ratios are descriptive with no
automatic threshold; shared machine load and GC/JIT noise must be considered.

`--host-measure` supplements the core result using the isolated fixture. It reads
the original service from Git (`--legacy-ref`, default `46bc4a2`). Its temporary
copy adapts the old empty class declaration for the current elxlib and the report
records the Git and staged SHA-256 values. It compares legacy/update/native-reuse for identical and changed ASS,
and checks bounds equivalence before timing. Cold requests, initialization and disposal
are separate; timed hot iterations include native/libass but no IPC or result cache.
Host order rotates across rounds. Live heap delta is not cumulative allocation.
Host default is 50 iterations/10 warmup per round. The host must be available;
the runner reports failure instead of silently replacing it with a stub.

`benchmark_animation.lua` adds a simulated 240 Hz clock/controller, paint-only offset
animation and an experimental cached Record replay for each scene. It verifies zero
layout frames and exact ASS equivalence. The cached run avoids render-tree traversal
but still encodes ASS every frame; it neither implements RepaintBoundary nor changes
the production renderer. Ticker/full-paint/replay costs and dirty counts are reported
separately. Host changed payloads vary both placement and text size; empty changed
payloads stay empty. Timed batches use libass warn logging, with font/version evidence
collected separately by the calibration CLI.

Executable defaults come from `project.conf`. Selected historical reports keep
their original source and sampling scope:

- [Framework and ASS baseline](../dev/benchmark/framework-ass-baseline-2026-11-06.md)
- [Matching regression comparison](../dev/benchmark/framework-regression-2026-11-06.md)
- [ASS calibration](../dev/measure/ass-measure-2026-11-06.md)
- [Persistent measurement instance calibration](../dev/measure/ass-measure-reuse-2026-11-06.md)

These artifacts are references, not acceptance results for the current checkout.
Ordinary run results belong in local planning records; shared reports must explain
their method, versions and limitations.

`gen_font_glyphs.py` generates glyph metadata from the bundled font.

## Memory investigation

```text
luajit tools/investigate_memory.lua tmp/memory-lua.json
luajit tools/investigate_memory.lua tmp/memory-legacy.json tmp/player-context-legacy.txt
uv run --group test python tools/investigate_memory.py --host /path/to/mpvnet.com --seconds 60 --output tmp/memory-host.json
uv run --group test python tools/investigate_memory.py --host /path/to/mpvnet.com --seconds 60 --cases current_visible_no_present,ass_static,ass_dynamic,current_visible --output tmp/memory-controls.json
```

The optional Lua input is a saved `player/src/context.lua` revision, loaded
only in the fresh probe process. Five batches track weak references after two
full collections for snapshots/views, ordinary instances, dynamic classes, live
store replacement, Main reconciliation and mount/dispose. Windows also records
the probe process's private bytes/working set after GC. Batch heap includes
JIT metadata and weak-table capacity; it is not cumulative allocation. Cases
share a process, so retained objects from earlier cases affect later baselines.

The Windows host driver generates 720p/60 H.264 video and uses the existing isolated
fixture and owned window process. Default cases compare no UI, old/current snapshot
module with hidden Main and continuous display. Demo/debug are off. Only staging
enables the entry, suppresses activity after explicitly hiding Main, or disables
AutoHide for continuous display; every sample verifies visibility. It records
normal Lua heap plus initial/final full-GC samples, a 128-slot weak-reference ring,
private bytes and working set separately. Additional controls keep Main's Lua
build/layout/paint while suppressing ASS submission, or submit a simple static/
changing ASS label at 60 Hz without the framework. Final samples stop presentation,
then shut down App, each with a five-second wait and full GC; these are separate
from the measured interval's delta. `memory_host_probe.lua` is never loaded
by production. The legacy cases stage the historical snapshot and its read-only
caches alongside the current store, selectors and UI. Each UI case records the
SHA-256 of the staged context module.

The memory driver uses quiet hosts and direct staged App input, with owned video
process lookup that does not activate a window. It shares no desktop cursor.
Run measurements alone to avoid host/CPU load contaminating timing. Reports
retain versions, source hashes and finite samples; no user media is needed. Short
runs can identify retained Lua objects but cannot prove absence of long-term
native leaks. Process memory also includes decoder, GPU and libass allocations.
`--collect-each-sample` adds an isolated full-GC control for allocation high-water
growth; it is a diagnostic intervention and does not change production GC policy.
