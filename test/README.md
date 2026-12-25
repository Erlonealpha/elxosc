# elxosc test-suite

Smoke/regression tests for the elxosc framework core, run by the pinned
[mpv-luatest](../mpv-luatest/README.md) development dependency. They use bare
**LuaJIT**: framework modules load as `src.*` from `lib/src/`, public collectors
load from `lib/*.lua`, and config/player/Define/host modules load from the repository root.
The sibling `elxlib` supplies `elxlibs.*`, without its native `init.lua` setup.

Configuration system regressions live in `test_config_core.lua` (zero-`mp`/zero-UI
data and management layers, `namespace`/`name`/`alias` separation and multi-backend
storage routing), `test_config_host.lua` (`.conf` parser/writer including
`section_mode = 'top_level'`, `script-opts` filtering, two-phase seal, Define
`config.use_storage` rollback and `PlayerHostApp` settings wiring),
`test_config_ui.lua` (`ConfigScope`/`ConfigWatch` rebuild isolation, detachable
semi-embedded metadata and Demo `ConfigShowcase`), and `test_player_config.lua`
(built-in `core.*`/`player.*` schema default parity, targeted hot-update isolation,
and two-column scrollable `PlayerSettingsPanel` interactions); real-host storage
routing, settings save/cold-restart restore, and unknown-key warning checks are
covered in `real_host/test_player_extensions.py`.

The isolated `real_host/test_ass_text_probe.py` captures ASS alignment spans with
production encoding, real viewport resize, font changes and virtual resolution.
It records raw data in ignored `tmp/ass-text-probe-*.json`, checks finite Latin
font-file references and keeps image bounds distinct from logical text size.
It starts no production App and is not a player hover benchmark.

Localization regressions cover locale matching, bound translators, lazy fallback,
per-call arguments, retained callbacks and widget dependencies in
`test_localizations.lua`, scoped registration in `test_host_define.lua`, and
live selection, settings state, text input and controls in the player and UI tests.
Run `python tools/generate_locale.py --check` to compare the translation template.
`python -m pytest -q test/real_host/test_localizations.py` uses the checked-in
[examples](../locales/README.md) in isolated configurations across three launches
to verify discovery, conflicts, persistence, extension upgrades, agreement between
bound and single-message lookups, and file integrity.

## Running

`test_flutter_runtime/test_boundaries.lua` covers automatic layout isolation, loose dependency changes, resize,
dirty/exception retry, static replay across reset, nested/mutable/unknown paths and resource
release. It also checks independent painter counts, draw order, translation, visibility
and retry through the layered frame path. `test_ass_primitives.lua` compares direct rect/rrect bytes against generic Path.
`test_flutter_runtime/test_layered_controls.lua` covers Tooltip ordering, dismissing
pending hover and paint isolation through the default Timeline path.
Real-host hover/transform/scale checks cover the shared pipeline; isolated boundary probes
must additionally verify an actual retained hit, because instrumented method overrides
intentionally force the conservative fallback.

The shared direct-pointer driver has focused Lua/Python regressions in
`test_hover_driver.lua` / `test_hover_driver.py`; the real renderer comparison is
`real_host/test_hover_driver_real.py`. It runs the same versioned scene through
production clock/scheduler/app phases, compares per-frame ASS/input/Tooltip/actions,
and verifies resource and process cleanup. The real-host scope is this one file;
it does not use the physical mouse or replace native binding tests. Driver CLI and
measurement limits are documented in [tools/README.md](../tools/README.md#hover-probes).
Timeline regressions in `test_flutter_runtime/test_layered_controls.lua` use a
controlled frame clock to check seek coalescing, trailing delivery, release and
cancellation. They verify the handle follows the captured pointer outside the
hit area before the next seek and across playback updates. They also check local
repaint and input snapshot reuse during dragging. `real_host/test_elxosc.py`
checks the default async Timeline and synchronous opt-out on mpv, including
release outside the wake zone, preview, pause ownership and file reload.
`test_hover_profiler.lua` covers nested/recursive scope accounting, multiple returns,
exceptions, bounded capacity and hook restoration. `test_hover_measure.py` checks
separate modes against validation and rejects unknown native replay requests.
The real-host fixture defaults to `quiet=True`. On Windows each quiet host starts
on a private Win32 desktop, including its launcher, video window and IME windows.
The test checks that the host has no windows on the caller's desktop. App input tests use
`direct_input=True` and `DirectInput`, which serializes coordinates and events
into the staged production `MpInput`, acknowledges every event and avoids the
desktop cursor. Physical input tools must explicitly request `quiet=False`.

```sh
cd scripts/elxosc
git submodule update --init --recursive
luajit test/run.lua             # whole suite
luajit test/run.lua flutter_runtime/lifecycle # matching group/file components
luajit test/run.lua -v          # full file/section/success logs
uv run --group test python -m pytest -q test/test_runner.py # CLI regression tests
luajit mpv-luatest/run.lua --bootstrap test/bootstrap.lua # direct dependency CLI
```

Exit code is `0` when everything passes, `1` otherwise.

`test/run.lua` delegates to `mpv_luatest.suite`; `dependency.lua` locates the
root-level submodule and reports the initialization command when it is absent.
`support.lua` owns project/elxlib paths and `debug_msg`; `bootstrap.lua` configures
the primary `elxosc-input` section and legacy mouse persistence. The dependency
contains no project-specific adapter. `framework.lua`, `runner.lua`, and
`mp_stub.lua` are thin compatibility imports of its canonical module objects.
Core benchmark setup adds module paths without loading mp or the fake host.

The submodule URL is `https://github.com/Erlonealpha/mpv-luatest`. Publish the
recorded framework commit there before consumers initialize it. Upgrade the
submodule pointer after verifying the project suite, and commit that pointer
with the relevant adapter/documentation changes.

Discovery is automatic and sorted by relative path: `test_*.lua` files at the root
or recursively below directories starting with `test`. Other directories are ignored.
Each slash-separated filter component is a literal substring, with optional `test_`
prefix and `.lua` suffix. For example, `player/layout` selects
`test_player/test_layout.lua`; `flutter_runtime` selects the entire runtime group.
Both `-v filter` and `filter -v` work. Default output contains failures (with file,
section and test name) and the summary. `-h` shows usage; invalid options and empty
matches fail. Tests with failed assertions are never printed as successful.

The framework isolation test stages only lib and elxlib, with player/Define/mp
imports rejected, then mounts, paints text, dispatches input and disposes. Run
`uv run --group test python -m pytest -q test/test_framework_packages.py`.

## Static analysis

Check Lua formatting with `python tools/format_lua.py check`; it selects staged,
modified and untracked Lua files by default. Explicit paths select files or directories.
Formatter configuration, writing and checking are described in
[tools/README.md](../tools/README.md#lua-formatting).

The project is also checked with the EmmyLua analyzer; run it from the project
root so `.emmyrc.json` (library paths, `runtime.special.raise`, ...) applies:

```sh
emmylua_check .
```

`test_exports.lua` checks consumers annotated with canonical module types and
module/record/array intersections; Define tests cover standard descriptors,
local `import_as` packages, transactional rollback, and owned subscription cleanup.

Both gates are expected to be clean: `No issues found` and `ALL GOOD`.
The framework directories are meant to stay free of *all* diagnostics; the
test files disable the codes that stem from limits of the `std.class` model
(see the header in `test_widget.lua`).

Production analysis uses
`emmylua_check . --warnings-as-errors -i '**/tmp/**,**/meta/**,**/.plan/**'`; metadata generation
and editor acceptance are separate scopes. Runtime checks do not prove editor hints.

The isolated framework test checks initial require orders, catalog identity,
mount/paint/input/dispose and runtime source coverage. Module-loading tests reject
removed paths; Define tests cover explicit package construction/publication,
scoped loaders and the returning `require = import_as` alias without implicit
component injection. Testing strategy and evidence limits are in
[TESTING.md](../dev/design/TESTING.md). Actual run results belong in local planning
records and commit or handoff reports, without duplicating counts in this README.

## Real host (Python + uv)

The Define suites check strict message arity, scoped observer rollback, address ownership and expired facades.
In `test_player_extensions.py`, `shared_observers` checks independent callback lifetimes on mpv.
`search_composition` exercises both registration orders, missing/failed providers, replacement and
version mismatches with actual clicks. The peer script can also be loaded alongside elxosc for manual review.
Define window regressions in `test_host_define.lua` and `test_host_app.lua` cover
deferred execution, mixed legacy messages, first-success retries, late queries,
empty windows and shutdown before the deadline. The real-host extension tests
check two independent senders with Demo disabled, including a one-shot message
after readiness and a failed scope. A submission alone does not imply readiness.
Scope tests cover canonical names, same-name exports from different owners,
stale closures on retry and cross-scope calls, and receiver cleanup when a
scope shares its name with the settings command.
Configuration tests cover failed candidate writes, nested batches, deferred events,
save refusal, storage conflicts and recovery before a module becomes visible.
The host suite executes the extension template under `example-ui` with both bindings.
`.venv/Scripts/python.exe -m pytest -q test/test_generate_meta.py` checks scoped package names, aliases and conflicts.
Define dependency cases compare registration, initialization and binding order;
they cover missing exports, failed providers, cycles, versions and optional peers.
Deferred binding tests check local publication order, target and module versions,
unstable paths, option snapshots, expired contexts and single factory invocation.
Composition cases cover real player slots, rejected ancestors, grouped stable IDs,
duplicate and cyclic locations, empty child removal and branch-local failures.

`test/real_host/` starts a **real** mpv.net/mpv process in a temporary, empty
`--config-dir` and queries its JSON IPC endpoint. It stages and loads the elxosc
directory package (rather than a standalone `main.lua`), with `--load-scripts=no`
to avoid loading the staged scripts twice and `--osc=no` to prevent the built-in
OSC from intercepting controller input. The fixture owns the complete
process tree: it sends IPC `quit` first, then uses a Windows Job Object (or a
POSIX process group) as a bounded fallback. It never searches for or kills
processes by image name. Existing Lua host tests above still use an `mp` stub;
these Python tests do not.

Run real-host tests when changes affect behavior they cover, such as script loading,
presentation, input, Define wiring, or player integration. In most cases, select
only the affected files or cases. Documentation-only changes and changes without
relevant host impact do not need real-host tests. Avoid full real-host runs by
default; use the full suite when host impact is broad or cannot reasonably be
bounded, or when explicitly requested, and report why. Passed checks need not be
repeated without new changes, failures, or unresolved concerns.

From this repository root, for an extension-button change:

```sh
uv run --group test python -m pytest -q test/real_host/test_player_extensions.py
# or, if pytest is already installed in your Python:
python -m pytest -q test/real_host/test_player_extensions.py
```

`uv` resolves the declared pytest test dependency into the ignored local
`.venv` (the first run may need a package index). To use an already cached
dependency without network access, add `--offline` before `run`. Set
`ELXOSC_MPV_BINARY` to a full executable path (or a name on PATH) to select a
host explicitly; otherwise the search is `mpvnet.com`, `mpv.com`, `mpv.exe`.
The current entry reads `core.demo.enabled` from the staged configuration and
defaults to enabled. Leave `ELXOSC_TEST_DEMO_ENTRY` unset. For older entries
with a literal `local demo_enabled = false` switch, set
`ELXOSC_TEST_DEMO_ENTRY=1` to enable that recognized switch only in the temporary
staged `main.lua`. The source file and Git index remain untouched; an unknown
entry pattern fails explicitly. Run without this option to test the workspace
entry as it stands, and report the two modes separately.
The isolated host creates a unique temporary IPC socket/named pipe, is stopped
after the test, and has no user scripts. A missing host executable reports
**SKIPPED** with a reason. Hosts that exit, IPC startup timeouts, and unexpected
command or assertion failures fail the test.

Every automated case under `test/real_host/` uses the quiet fixture when it
starts a player. The same launch path serves `ass_measure.py`, the host part of
`benchmark.py --host-measure`, both hover driver/measurement tools (including
`--native-pair`), and every `investigate_memory.py` scene. Windows console
helpers such as LuaJIT, Git and FFmpeg also start without a console window.

The suite also includes elxosc integration tests. It loads
`main.lua`, opens the injected Demo with `elxosc-demo-open`, sends `elxosc-demo`, checks that the host remains alive, and reads
back `osd-dimensions`. The navigation demo test opens Page/Popup routes, sends
`keypress ESC` over IPC, checks results and retained State, then verifies that home releases ESC
to a separate host-script binding. The button fixture sends mpv `mouse` commands
over IPC and checks interactive double-click capture against a lower native
fallback section. The fallback records delivery without changing fullscreen.
This retains native section selection coverage; it does not prove every user's
input.conf precedence or desktop clicks. These tests are not pixel-level OSD checks.
The Demo launcher test loads generated paused media and hovers the extension popup
trigger before clicking Demo inside the popup and Close Demo. Both presets are
resized to check that the settings target disappears and returns at scale 1.5.
Offline, `test_player_layout.lua` covers custom shells, replacement hit targets,
role sizes and switching presets during a drag; `test_main_layout.lua` counts
builds on media updates. Demo, timeline drag, extension buttons and text
consumers send direct move/down/up events through a test-only bridge installed
in the staged App. The bridge isolates physical mouse observers and position
refresh, retains production activity/capture/dispatch and frame scheduling, and
confirms down before a drag move. It adds no production input API. Native section
and keyboard transport are independently checked; desktop acceptance remains manual.
The thumbfast test loads a temporary protocol peer, keeps the direct pointer
stationary over the timeline until AutoHide, checks one clear, and checks recovery
on a new move. It verifies the production transport and lifecycle; frame geometry
and ASS output are covered by Lua tests, without claiming external decoder pixels.

Text resize selects the owned video window and sets its restore rectangle outside
the virtual desktop with a nonactivating show mode. It waits for matching OSD
dimensions and retains real VO/libass. This path moves no cursor; its resized
window is offscreen instead of minimized. `WindowInput` rejects quiet processes
before touching desktop input. Screenshots and the explicitly native mouse
benchmark require a visible opt-in and are separate from automatic quiet tests.

`test_ass_measure.py` loads the standalone measurement driver and exercises the
host service with bundled fonts, repeat stability, custom JSON, clipping, empty
payloads, fixed-instance reuse/cleanup and resolution coordinates. It also verifies
the three benchmark strategies against real bounds. `test_ass_measure_cli.py` covers invalid
input, missing host and timeout reporting. CLI use and schema are in
[tools/README.md](../tools/README.md); reports are in
[dev/measure](../dev/measure/ass-measure-2026-11-06.md).

`test_benchmark_cli.py` runs the real four-scene core benchmark, checks no `mp` is
loaded, verifies output hashes and rejects incompatible baselines. Performance data
is produced separately by `tools/benchmark.py`; behavior tests do not assert speed.

The only maintained tool that takes foreground focus and moves the Windows cursor
is `tools/benchmark_real_player_hover.py`. Its `observe` and `mouse_move`
modes both drive physical pointer movement during paused and playing runs.
`test_hover_benchmark.py` checks the statistics with synthetic samples.
See the [native hover benchmark options](../tools/README.md#hover-probes).

### Demo navigation

The default `demo_enabled` switch injects a right control next to pin and a shared
launcher in WindowLayer. Click the Demo control to open it; **Close Demo** disposes
the Demo, and reopening creates fresh State. From the mpv console:

```text
script-message elxosc-demo-open
script-message elxosc-demo page
script-message elxosc-demo popup
```

**Open Page** opens an opaque page; **Back with result** returns `Page: done`,
and ESC returns `Page: dismissed`. **Open Popup** creates a barrier and card;
**Confirm / Cancel** return `Popup: confirmed / cancelled`. Barrier click or ESC
returns `Popup: dismissed`; clicking empty card space keeps it open.

Home **Result / Returns** displays the latest result and completion count. Change
the original counter before opening a route to check retained home State. Home
releases ESC to the host. Repeated open commands while a route is open are ignored.
`elxosc-demo` without an argument runs the counter example. The observable
`user-data/elxosc-demo-route`, `elxosc-demo-result` and `elxosc-demo-returns` values
support lifecycle checks; disposal releases message handlers and result listeners.
These operations are reproducible checks, without recording a particular run's result.

## Layout

| File | Contents |
| --- | --- |
| `run.lua`, `dependency.lua` | Project entry and pinned dependency lookup |
| `runner.lua`, `framework.lua`, `mp_stub.lua` | Compatibility imports; shared implementation lives in mpv-luatest |
| `test_runner.py` | Real CLI subprocess checks: groups, filters, verbosity, failures, paths with spaces |
| `test_flutter_runtime/` | `core`, `binding`, `lifecycle`, `keys`, `paint`, `host_pipeline` runtime groups |
| `runtime_support.lua` | Mounted State probe and deterministic clocks for runtime tests |
| `support.lua`, `bootstrap.lua` | Project/elxlib paths, debug global and project stub configuration |
| `test_foundation.lua` | Geometry value types, colour, paint, path, canvas contract |
| `test_text.lua` | Options-only `TextStyle`/`TextPaint`, copying and invalid boundaries; default/overridden logical line advance and wrapping |
| `test_text_service.lua` | Native line spans, bounded cache, scope/generation, Tooltip invalidation and App session cleanup/recovery |
| `test_text_consumers.lua` | Ordered local preparation, final-label coalescing, no paint measurement, bounded content hits and time reservations |
| `test_multiline_text.lua` | Original byte ranges, whitespace, finite clusters, line limits/ellipsis, ASS row advances and bounded Tooltip preparation |
| `test_scheduler.lua` | Frame clock contract, the two-phase scheduler, tickers |
| `test_animation.lua` | Matrix2D, paint-only OffsetBox/TransformBox, layout scale, curves/tweens, controllers and State resource lifecycle |
| `test_layout.lua` | Constraints, fitted/finite scale boxes, crop/input mapping, owner driving, paint + hit test |
| `test_input.lua` | Root-space regions, transform clipping, structured dispatch, gesture dispatch, hover and capture |
| `test_widget.lua` | Widget -> element -> render object, reuse, state rebuilds, constrained text anchors, paint-only updates and scale boxes |
| `test_button_contract.lua` | Button options/style immutability and PointerEvent/KeyEvent construction |
| `test_icon.lua` | Icon options, nominal box/center anchor, optical offset, font/style propagation and aggregate identity |
| `test_bind.lua` | Inherited widgets and immutable SlotSpec/Contribution assembly |
| `test_player_context.lua` | Provider lookup, immutable snapshot views, Store subscriptions and State lifecycle |
| `test_define.lua` | Sandbox env primitives, transactional module/contribution publish and the define protocol |
| `test_export.lua` | Source snapshots/selection, raw identity, sparse arrays, conflicts, atomic publication and repeated collection |
| `test_module_loading.lua` | Canonical aliases, owning collectors, exact multi-level imports, protocol rollback and stable builtins |
| `test_dsl.lua` | The define DSL factories: `new_widget` / `new_state` / `builtins` |
| `test_host_define.lua` | `MpDefine`: the `mp` module, message routing, the window (`mp` stubbed) |
| `test_host_player_context.lua` | mpv property bridge, observer disposal and Define player updates (`mp` stubbed) |
| `test_host_app.lua` | `App`: frame clock, overlay, input areas/capture, demo output and the define window (`mp` stubbed) |
| `test_demo_navigation.lua` | Mounted demo buttons, retained home State, results, popup card/barrier hit testing, ESC and cleanup |
| `test_navigation.lua` | Page/Route reconciliation, push/pop results, Popup barrier and ESC |
| `test_presentation.lua` | RegionSnapshot isolation, ASS event boundaries, presenter retry/cache, clear and shutdown |
| `test_ass.lua` | ASS colour/anchor encoding, axis scaling, clipping, drawing emission, visual offsets and estimating text layout |
| `constraints_examples.lua` | Fixtures: the 29 doc examples as elxosc widget trees (not a test file) |
| `test_constraints_examples.lua` | The 29 `flutter/constraints` examples: raw `ass-events` vs expected |
| `test_layering.lua` | Scan `lib/`, `player/`, `define/`, `host/` and `main.lua` directly, excluding staged copies. Only the host and entry points may require `mp` |

The real-host suite also includes `test_text_anchor.py`, `test_scale.py` and
`test_transform.py`, which
stage the corresponding Lua fixtures and ask the actual host/libass to compute
non-empty bounds for the text, Icon and finite-scale events. It checks ASS output
and host consumption; it does not claim exact glyph ink metrics or optical-centre proof.

`real_host/test_multiline_text.py` covers native line provenance, two/three-row
advances across all anchors/scales, blank rows, wrapping/ellipsis and constrained
clipping. It records per-row events, payload bytes and separate cold/hot layout,
paint and compute_bounds timings in ignored tmp/multiline-ATL-3.json. These timings
measure the isolated fixture rather than whole player frames or display latency.
The test-only multiline_preview.lua builds review pages with explicit expectations,
solid constraint boxes, dashed natural paragraph bounds, expected row centers and
paint anchors/offsets. It compares visible/clip/ellipsis under identical constraints.
Screenshots in tmp/multiline-ATL-3.png and tmp/multiline-ATL-3-overflow.png include
these guides; the guides represent logical layout rather than glyph ink or baselines.

`real_host/test_text_cache_endurance.py` runs 120 seconds of unique short/long
labels, sampling both cache limits and Lua heap while replacing environments. It
checks old-layout collection, a second App's independent lifetime and owned IDs.
The workload target and actual rate are separate; full GC samples and bounded
retention do not prove long-term native process memory stability.

Nothing here is loaded by mpv: the directory has no `main.lua`, so mpv's script
auto-loader ignores it.

Scrolling and virtualization offline suites live in `test_scroll_core.lua`,
`test_scrollbar.lua` (including `MpInput` `window-dragging` / `cursor-autohide`
guard), and `test_list_view.lua` (1,000-item `ListView.builder` virtualization
and `demo.ScrollableShowcase` mount checks); `real_host/test_player_extensions.py`
verifies `elxosc-demo scroll` in a real mpv process.

Controls enhancement offline suites live in `test_popover.lua` (`RenderAnchoredPosition`,
`Popover` triggers/delays/groups/barrier/ESC/scale/zero-idle, `AutoHide` keep-visible
leases, and `PlayerExtensionPopup` inside `ConfigScope`), `test_text_field.lua`
(`KeyEvent.text`, `FocusManager`/`FocusRoot`, `TextField` editing/paint/zero-idle,
host `elxosc-text-input` lifecycle, and settings inline editors), and
`test_controls_enhancement.lua` (`Collapsible`, `Dropdown`, `SegmentedButton`,
`Slider` hover indicator/value, `Switch`/`Checkbox`/`ButtonBase` micro-animations,
and settings/Demo integration). Real-host coverage in `real_host/test_elxosc.py`
verifies hovering `player-extension-popup-trigger` and opening Demo from
`player.controls.extension_popup`; `real_host/test_player_extensions.py` verifies
reordered right-bar button clicks, `elxosc-text-input` focus capture & blur
shortcut restoration, and Overlay `Dropdown` selection in a live `mpv.net` session.
