# Basic widgets and runtime

`Localizations` supplies a scoped Locale and `LocalizationsDelegate` resources. Listening lookups rebuild on changes, while `read` performs a one-time lookup. [Resource contract](../../../dev/design/details/LOCALIZATION.md)
Use `local tr = Localizations.of(context):translator(domain)` to bind the domain once per build.
Outside a widget tree, use `delegate:translator(locale)`. Both return a function taking a key, optional arguments and an optional literal fallback.

`require 'widgets'` collects members from the flat `src.widgets.*` modules.
`require 'src.widgets'` is a one-way alias for that collector. Sources import
other sources directly; they do not load collectors, Material, player or Define.

- `framework.lua`, `element.lua`, `state.lua` own immutable descriptions,
  reconciliation and lifecycle. Each class has one defining source.
  `RenderObjectElement` passes itself as `BuildContext` to `create_render_object`
  and `update_render_object` inside the build phase so `RenderObjectWidget`s can
  depend on `InheritedWidget`s and update in place when themes change.
- `binding.lua`, `widgets_binding.lua`, `build_owner.lua`, `build_scope.lua`
  connect the shared Binding composition to independently owned trees.
  BuildOwner invalidates registered traversal caches immediately on mount,
  unmount, active-state or child-order changes. Owners hold cache containers
  weakly; consumers query live State capabilities rather than caching decisions.
- Layout wrappers, Text, CustomPaint, Icon, GestureDetector, Provider, Visibility,
  OverflowBar, Collapsible, Overlay, Popover, FocusRoot and Navigator are basic
  widgets. Display/DefaultTextStyle
  belong to `ambient.lua`; design Theme belongs to Material.
  `OverflowBar` lays children horizontally when they fit within `max_width` and
  switches to vertical stacking otherwise, keeping all returned sizes finite.
  `Collapsible` provides clipped real-height reveal, opacity, and subtle slide
  animations with zero idle tickers when settled (and optional `maintain_state`).
  `FocusNode`, `FocusManager`, `FocusScope` and `FocusRoot` (mounted in
  `WidgetsApp`) coordinate single primary focus and automatic click-outside blur.
  `EditableText` and `TextEditingController` provide Material-independent single-line
  ASCII editing, horizontal scroll clipping, centered text alignment, `expand_width`
  flexible sizing, active cursor blink animation (zero-idle on blur/disable) and
  optional inactive cursor rendering.
  `Popover`, `PopoverController` and `AnchoredPosition` host anchored overlays
  with configurable trigger modes (`click`, `hover`, `manual`, `hover_and_click`),
  open/close delays, hover-bridge grace, mutual-exclusion groups, press+release
  outside barrier dismissal, popup surface click/hover shielding, clickable-child
  coordination, `ESC` dismissal, `LayoutScaleBox` scale inheritance,
  and zero-idle entry/exit animations.
- `ambient.TextLayoutScope({layout, generation, child})` supplies tree-local text
  measurement. Text prefers its explicit text_layout, then the nearest scope, then
  the offline module default. Replacing layout/generation reuses RenderText and
  invalidates its layout; Tooltip drops its paragraph on the same change.
- HoverText uses GestureDetector and RenderText setters. Hover/press/leave change
  foreground/glow without rebuilding, measuring text or invalidating layout.
  Align preserves the allocated position while the gesture surrounds content and
  optional min_width; overwide text clips to its box, leaving allocated blanks passive.
- Tooltip owns hover, measurement, anchoring and preview hooks. PlayerTooltip
  supplies player styling and AutoHide eligibility from above this layer.
  The nearest Overlay composes the floating layer after its source Entry.
  The anchor retains inherited dependencies and input. An app can dismiss
  visible and pending tips with `Tooltip.dismiss_all_tooltips(context)`.
  Real hit-path movement restores suppressed hover and updates previews during
  child capture; policy changes alone do not synthesize hover or rebuild layout.
  Text changes enqueue one stable callback on RenderOwner; layout/flush_prepare
  prepares the final label before paint. Fixed label motion does not measure.
  Dispose cancels queued work. width_for_text may reserve a stable visual width
  without changing the displayed paragraph; it must return a finite non-negative value.
  Finite bounds_width minus margins supplies the preparation width, so an explicit
  wrapping/ellipsis style is resolved before paint. Changing these bounds renews
  the prepared paragraph; default Tooltip styles remain unwrapped. When
  `anchor_left`/`anchor_top`/`bounds_width`/`bounds_height` are omitted inside
  an `Overlay`, Tooltip derives logical anchor coordinates and viewport bounds
  from `OverlayPortal` (`paint_transform_to` + `overlay.size`) for paint-only
  edge clamping and top-edge flipping.
- Text passes TextStyle.max_lines/overflow to layout. Clip/ellipsis crop a naturally
  overflowing constrained box; Text.clip remains the explicit width-only option.
- Icon owns nominal glyph layout and paint offsets. Its bundled font default is
  supplied by the resource contract in `fonts.material_symbols`; custom font
  families do not acquire Material Symbols variation intent.

`WidgetBinding` is the existing identity alias for `WidgetsBinding`; `RenderOwner`
and `PipelineOwner` likewise remain the same class. These class aliases are not
old module-path fallbacks. The old widget/widget.widgets/basic/layout collectors
have been removed; use widgets, material or the owning source.

`RepaintBoundary({child, key})` and `RelayoutBoundary({child, key})` are
single-child descriptions for render-owned boundaries. In production frames,
repaint boundaries can record standard Canvas operations from custom painters.
The direct Canvas path retains the existing conservative replay rules.
The layout wrapper uses the same automatic boundary rules as other RenderObjects.

Scrolling primitives (`ScrollMetrics`, `ScrollPosition`, `ScrollController`,
`Viewport`, `Scrollable`, `SingleChildScrollView`, `RawScrollbar`, and lazy
virtualized `ListView` / `ListView.builder` / `ListView.separated`) stay
independent of Material and `mp`. `Scrollable` drives framerate-independent
exponential ease-out wheel smoothing through `State:create_ticker`, consumes
boundary wheel events by default (isolated nested scroll), and optionally hands
off to same-axis ancestors when `propagate_boundary_wheel = true`.

See [widgets](../../../dev/design/WIDGETS.md),
[architecture](../../../dev/design/ARCHITECTURE.md) and
[Material](../material/README.md).
