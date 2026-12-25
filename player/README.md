# Player

For installation and overrides see the [language pack guide](../locales/README.md).

- `src/localizations.lua` builds the player and Material delegates, merges sealed
  extension delegates, and watches `core.locale` above the navigator and overlays.
  Use `local tr = PlayerLocalizations.translator(context)` in build for dynamic keys.
  If you also need typed labels, get `labels = PlayerLocalizations.of(context)` and
  reuse `labels.translate`. Pass the function to helpers and callbacks for that build.
  Resolve asynchronous host feedback at delivery with `message`.
- English settings use the schema metadata. `src/settings_zh_hans.lua` supplies
  translated labels and descriptions. Keys address the full setting ID, never
  its order or displayed title. Stored values and media metadata remain unchanged.

`player/` owns media state, actions, AutoHide and the default player composition.
It does not require mp. `require 'player'` returns explicit public components with
the same classes as `player.src.*`; internal State and assembly helpers stay in sources.

- `src/context.lua`: immutable PlayerSnapshot, PlayerStore, selector subscriptions,
  PlayerProvider/Scope and capability consumers. Retained readonly views own their
  data; discarded views use weak caches and can be collected.
- `src/actions.lua`: injected playback/window/preview actions and HostActionsScope.
- `src/ambients.lua`: PlayerApp explicitly wraps Theme, `PlayerThemeConfigBridge`
  (hot-deriving `PlayerTheme` from `ConfigScope` when mounted), HostActionsScope
  and the framework WidgetsApp. Host assembly wraps `ConfigScope` outside
  `PlayerApp` and adds `PlayerScope` / `PlayerSettingsScope` when stores exist.
- `src/app.lua`: Main, DefaultApp and WindowLayer on a single logical Theatre.
  Main and PlayerMain are the same public class; `Main` and `DefaultApp` watch
  `player.layout.scale` and `player.auto_hide.*` via `ConfigWatch` when mounted
  under `ConfigScope`, pause `AutoHide` while the settings panel is open, and
  mount `PersistentProgressLayer` outside `AutoHide` flush to the viewport bottom
  when `AutoHide` is hidden.
- `src/config_schema.lua`: built-in `core.*` and `player.*` schema inventory
  (`register_defaults`), category metadata, `derive_player_theme`, and
  `read_auto_hide` / `read_extension_popup` / `read_scale` / `resolve_overlay_scale`
  projection helpers (zero `mp`), including `player.controls.extension_popup_*`
  quick-popup trigger, delay, and animation settings.
- `src/mpv_config_schema.lua`: common `mpv.*` (`mpv.conf`) and `mpvnet.*`
  (`mpvnet.conf`) schemas with runtime-default seeding and `hot_apply_map`
  (zero `mp`).
- `src/settings_panel.lua`: `PlayerSettingsController`, `PlayerSettingsScope`,
  unified two-column scrollable `PlayerSettingsPanel` (flat functional domains,
  generic `Collapsible` sidebar sub-groups and collapsible content cards with
  rolled-up dirty counts,
  conditional `mpv.net` & dynamic `Extensions` partitions, session route
  memory, hover/collapse/entry transitions, outside-down + outside-up barrier
  dismiss, explicit Save & Apply / Discard / Reset Category / Reset All
  confirmation, unsaved close guard,
  `restart_required` tracking, and `ESC` handling) and `PlayerSettingsOverlay`.
- `src/composition.lua`: the five initialization Slot IDs (`app.extension`,
  `app.window_layer`, `player.controls.left`, `player.controls.right`,
  `player.controls.extension_popup`) and append ordering.
  All three append slots accept deferred targets at major 1. Initialization
  composition resolves them before the runtime tree is mounted.
- `src/timeline.lua`, `src/render/timeline.lua`: media Slider/RenderSlider
  specializations for chapters, cache ranges and seeking; generic numeric/dirty/
  capture behavior is inherited from the framework.
  Each interaction retains its starting seek callback across rebuilds and releases
  it on end/cancel. Default controls pause on changed drag movement, then restore
  only their own pause; click and initially paused media keep their playback state.
  The default player coalesces intermediate seeks into a 100 ms interval with a
  trailing update. Press and release submit a seek immediately. Timeline
  requests the optional async seek and pause path for this interaction.
  During capture the fill and handle follow the pointer's horizontal position,
  clamped to the track, including outside the Timeline's hit area.
- `src/auto_hide.lua`: frame-clock inactivity, scaled wake zones, local fade,
  reference-counted keep-visible leases (`AutoHideController:acquire_keep_visible`),
  and `AutoHideScope`.
- `src/tooltip.lua`: player style and hover eligibility for nested AutoHide ancestors.
  PlayerTimeTooltip retains PlayerTimeWidth in State across parent rebuilds.
  The width helper prepares ten digit-run candidates per format/sign/suffix and
  shape environment, then checks every actual whole label. Observed width cannot
  shrink within that template; replacement environments reset it. Candidates are
  not a universal proportional-font upper bound. Helpers retain at most 32 templates.
- `src/shell.lua` declares ordered player regions, control groups and media rows.
  Presets are frozen before use. Geometry assigns space before mounted content
  reads actions, snapshots and labels. These positions are not Define slots.
- `src/layout.lua`, `geometry.lua`, `controls.lua`, `visuals.lua`, `data.lua`,
  `description.lua`, `text_controls.lua`, `theme.lua`: default shell, media policy
  and decoupled role lookup (`PlayerTheme.role(context, role)` / `PlayerThemeData:role`
  for `side`, `middle`, `play`, `window`, returning immutable `PlayerControlRole`).
- `src/extension_controls.lua`: appended bottom button bars (`PlayerControlBar`,
  reading `side` role cell size and spacing in lockstep with `geometry.lua`),
  `PlayerControlButton` (supporting `tooltip`, `disabled_tooltip`, `role`,
  `style_override` and right/shift/wheel/repeat forwarding without manual
  tooltip coordinates), and `PlayerExtensionPopup` (universal quick-popup
  box mounted beside `settings` with bounded `min_width`/`max_width`/`max_height`,
  `PlayerExtensionPopupRow` helper, `player.controls.extension_popup` slot and
  `ConfigWatch` config reactivity, holding an `AutoHide` keep-visible lease while open).

The default App mounts on startup. At seal it assembles the extension contributions
into a fresh description and updates the root. [Player Slots](../dev/design/PLAYER.md#播放器-slot) ·
[Button placement](../dev/design/details/PLAYER_CONTROLS.md#扩展按钮)

Time/description/file-size previews keep their allocated anchors while their
interactive content shrinks to a measured box (or time reservation). Long content
clips within the available width, so blanks and neighboring controls remain passive.

AutoHide changes only Main. Capture within Main keeps it visible across
pointer movement and inactivity. At fade start it refreshes descendant hover policies;
PlayerTooltip clears thumbfast immediately and blocks fading preview requests.
Nested hiding, controller replacement, capability loss and disposal preserve cleanup.
Input capture remains until fade completion. Thumbnail/frame/text use shared rounded
pixel coordinates and the existing white border/black outline.

`host/mpv_player_app.lua` owns mpv observer/actions/activity assembly and gives the
generic App one context cleanup hook. App still owns frame/tree/input/presenter resources.
Host Define adds `get_snapshot`/`on_update` to the player package without changing classes.

`package_catalog.collect()` explicitly lists the root and all runtime sources.
Extensions use `import_as('player.context')` for snapshot/store primitives; the old
`player_context` package name has been removed. The root uses framework export to
collect selected public components; `PlayerIcons` remains the existing named API.
Module types use `elxosc.mod.player.*` and instances/options use `elxosc.player.*`.
The extension [meta entry](../meta/README.md) selects the host-augmented player type
for `import_as('player')`, including disposable snapshot subscriptions.

See [player design](../dev/design/PLAYER.md) and [host lifecycle](../dev/design/HOST.md).
## Local snapshot consumers

`player.src.context.PlayerSelector` and internal read-only channels
(`PlayerStore:channel('progress' | 'timeline')`, `PlayerChannelBuilder`) subscribe to
narrow Store state and own replacement/disposal of their subscriptions. Without a Store
association they read the nearest manual PlayerProvider snapshot. `DefaultAppState`
limits its AutoHide top-hover dependency to the derived top-bar visibility boolean, and
`Main` excludes `cache_state` / `seekable_ranges` from shell rebuilds. Timeline and
persistent progress consume the shared channels; `PlayerTimeDisplay` skips rebuilds when
its formatted time label is unchanged while keeping local click toggles.
`PlayerStore:patch` lets host batch observers commit incremental fields without
re-copying unchanged nested snapshot tables while keeping public `PlayerSnapshot:copy`
isolation intact. `PlayerProviderElement` separates Store identity from full snapshot
notification; full lookups upgrade dependencies, and ordinary unmount clears registrations.
