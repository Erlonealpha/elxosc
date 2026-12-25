# Host

`host/` owns the mpv adapters outside the reusable framework. It adapts the
core contracts to mpv/mpv.net and keeps process, overlay, input, and Define behavior
outside the reusable layers.

## Public entry points

- `mpv_locales.load(store)` reads [language packs](../locales/README.md) from
  `~~/elxosc-locales` once at startup. `mpv_define` binds the protected `i18n`
  package to each scope. The entry point passes a fresh snapshot of committed
  delegates to the player when Define seals. No locale file is written.

- `mpv_app.lua` — generic App lifecycle and frame loop; display/text root wrapper,
  explicit root/activity/dispose hooks.
- `mpv_player_app.lua` — PlayerHostApp observer/action/scope/activity assembly.
- `package_catalog.lua`, `builtins.lua` — joins complete owning catalogs and selects the explicit
  default Define construction surface.
- `mpv_primitives.lua` — `MpFrameClock` and `AssPresenter`, the mpv-backed
  framework adapters owned by `App`.
- `mpv_input.lua` — mouse/keyboard binding and pointer event forwarding.
- `mpv_define.lua` — script-message Define transport, standard package registration,
  explicit default builtins, and host module facades. Pair `listen()` with a timer calling `close()`;
  reserve `elxosc-ext-` for Define. Observers have individual lifetimes even with shared callbacks.
- `mpv_config_conf.lua` — mpv-style `.conf` `ConfigBackend` preserving `#`
  comments, blank lines, order, unknown entries, `#RRGGBB` color values, and
  alias spellings on in-place write-back, plus `section_mode = 'top_level'` to
  safely read/write top-level keys in `mpv.conf` / `mpvnet.conf` without
  disturbing `[profile]` blocks or bare flags.
- `mpv_config.lua` — `MpConfig` two-phase host coordinator resolving
  `script-opts/elxosc.conf`, expanding arbitrary `~~/` or filesystem paths via
  `resolve_path`, mounting multiple `.conf` or custom backends (`mount_conf` /
  `mount_storage`), filtering elxosc-scoped `options/script-opts`, and sealing
  after the Define window with warning diagnostics for unknown keys.
- `mpv_config_bridge.lua` — probes runtime mpv defaults (`probe_mpv_defaults`),
  detects `mpv.net` via `user-data/frontend/name` / host-name fallback
  (`detect_mpvnet`), mounts `~~/mpv.conf` and conditional `~~/mpvnet.conf`
  (`setup_host_configs`), and hot-syncs runtime-mutable `mpv.*` changes via
  `mp.set_property_native` (`MpvConfigBridge`).
- `mpv_player_context.lua` — mpv property observers bridged to `PlayerStore`.
- `ass_measure.lua` — explicitly invoked general ASS `compute_bounds` utility,
  with fixed instance resolution and a reusable hidden overlay; App uses owned
  instances for its text service, and tools may use independent instances.

The app flushes Widget rebuilds, lays out and paints through a backend, then presents
only changed ASS output. Input is routed through `RenderOwner`; host code must not
call widget callbacks directly.

`App` owns exactly one `AssCanvas` and `AssPresenter`. Empty frames are submitted
as empty `ass-events` data to clear the same overlay; shutdown removes that one
overlay idempotently. `MpInput` consumes a cached `RegionSnapshot`, updates existing
section areas without recreating bindings, and clears only sections owned by the
current input instance.

`MpInput` receives a small owner/callback interface rather than an `App` reference.
It translates mpv mouse bindings into structured `PointerEvent` values with
button, held-button, wheel delta, click-count, source, pointer-id and timestamp
fields, and manages on-demand keyboard sections (`elxosc-navigation` for ESC
and `elxosc-text-input` enabled only while a focused text field reports
`wants_text_input()`, disabled immediately on blur and `shutdown()`).
Tree dispatch results are separate from mpv's section claim policy; the
host uses the result's capture field only for pointer capture. Modifier fields
remain absent when the mpv Lua binding does not expose reliable modifier state;
the host does not invent them.
On a captured mouse release, MpInput samples the current position from mpv.

The default Timeline requests async seek and pause commands during its drag
interaction. Other callers can request that path explicitly through
`HostActions:seek_to(seconds, mode, true)` and `HostActions:set_pause(paused, true)`.
The methods use their synchronous callbacks by default and fall back to them
when the host has no async path. Set `--script-opts=elxosc-timeline-async-seek=no`
in mpv to use synchronous commands for Timeline, or pass `timeline_async_seek = false`
to `PlayerHostApp` when it supplies the default mpv actions.

The production presenter accepts an overlay z-order at construction. `MpPlayerContext`
feeds data updates into the player snapshot pipeline. An App with multiple named
production overlays remains a roadmap item. [Host design](../dev/design/HOST.md#多层-overlay)

`App` owns the clock, scheduler, display observers, input, canvas, presenter and
its tree. WidgetsApp supplies display/default text only. PlayerHostApp wraps the
player/theme/action ambients, observes media/capabilities and passes one idempotent
context disposer to App. Root-building, partial mount, observer/input installation
and user teardown failures release acquired resources while preserving the first
error. No player or Define modules are loaded by generic App.

App wraps both generic and custom roots with TextLayoutScope. Each valid OSD
environment has its own AssMeasure session and AssTextLayout cache. OSD/font changes
and `App:refresh_text_layout()` replace the environment and dispose the old session;
the default font is explicitly shared with AssCanvas. A failed native request disables
further requests in that layout until replacement. Initial invalid OSD uses estimates.
Shutdown/partial initialization release text IDs; failed removals retain ownership
for an explicit refresh or repeated shutdown cleanup retry. Further refreshes use
estimates until that removal succeeds, keeping hidden ID ownership bounded. Presenter IDs stay separate.

`MpDefine` owns facade subscriptions and `main.lua` owns the initialization timer.
Assembly checks the selected tree against the sealed session. A failed application
builder leaves the mounted default root in place.
The compatibility start/end messages cannot shorten the shared window. Senders
use the [readiness query](../dev/design/details/DEFINE.md#发送方就绪) before sending one-shot events.
Send to the returned `elxosc-ext-` address. Outbound `mp.emit` events use `elxosc-event-`;
the unqualified scope name no longer shares an address with host commands.
The host adds snapshot and subscription APIs to the `player` package and scoped
registration, read/write, reset, dirty/save, and subscription APIs to the
`config` package (rolling back registrations/subscriptions on failed payloads
and disposing subscriptions on shutdown). `PlayerHostApp` wraps the app tree
with `ConfigScope` when `config_store` is provided.
[Host transport and defaults](../dev/design/details/DEFINE.md#mpv-传输与默认环境) ·
[Facade and subscriptions](../dev/design/details/DEFINE.md#宿主包与订阅)

Host module types use `elxosc.mod.host.*`; instances/options/facades use
`elxosc.host.*`. `MpPackage` and `PlayerPackage` describe the exact scoped additions.
The development-only [meta entry](../meta/README.md) reuses those types and the
explicit builtin table; host code does not load metadata.

App teardown preserves the shared Binding and other owner trees. A user State.dispose
error is rethrown after the App releases its render root, clock and presenter.

`AssMeasure({res_x, res_y}):measure(data)` returns the raw host bounds table, `{}`
for an empty image, or `nil, error, kind` (`unavailable`/`error`). Resolution is
floored once at construction. The caller disposes the instance on completion and
on failure; failed removal closes measurement but allows an explicit disposal retry.
The hot path reuses one native command table and does not scan trusted ASS or wrap
results. External input validation and diagnostic conversion live in the offline
[tools](../tools/README.md) adapter. Bounds remain renderer image rectangles in
request coordinates, affected by the actual viewport and font configuration.

See [host design](../dev/design/HOST.md), [input](../dev/design/INPUT.md),
[player application](../dev/design/PLAYER.md), and [testing](../dev/design/TESTING.md).
## UI pointer guard

`MpInput` suppresses mpv `window-dragging` and `cursor-autohide` while the pointer
resides inside an interactive UI region or holds pointer capture, and restores
the user's prior property values on leaving UI regions, window leave, or shutdown.

## Traversal caches

App caches keyboard target traversal order, and PlayerHostApp caches activity
targets. Their BuildOwner clears retained targets immediately on lifecycle or
child-order changes. Capability and policy methods are read on every query;
shutdown drops the consumer's cache container. Navigator fallback keeps forward
preorder, while key target priority keeps reverse child order.
