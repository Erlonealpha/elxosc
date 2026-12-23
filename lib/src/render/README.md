# Render

`lib/src/render/` owns the mutable, persistent RenderObject tree. It is host-free and does
not import Widget modules or mpv.

Source modules load as `src.render.*`; the host-independent collector is
[`lib/render.lua](../../render.lua), available through `require 'render'`.

## Public entry points

- `render_object.lua` — child ownership, layout/paint, hit testing, pointer paths,
  root-space pointer regions, parent data, and dirty propagation.
  Layout derives boundaries from parent size dependence, constraint-sized nodes,
  finite tight constraints, and the root. Existing one-argument layout calls
  continue to declare dependent parents.
- `render_owner.lua` — compatibility implementation for the single-root owner.
  schedule_prepare/cancel_prepare/flush_prepare manage ordered, coalesced local
  preparation after layout and before paint. The queue requests a frame; a callback
  marks its changed output. Its snapshot preserves later work and runs other callbacks
  after a failure. `add_pointer_down_listener(callback)` provides a lightweight
  root-level observer used by focus managers to blur on outside pointer-down
  without interfering with hit-testing or capture, paired with
  `add_pointer_up_listener(callback)` (both cleared on `RenderOwner:dispose()`).
  `debug_paint_bounds()` / `set_debug_paint_bounds(enabled)` toggles a debug
  overlay that draws container/leaf bounding rects and leaf centerlines for
  alignment inspection.
- `region_snapshot.lua` — immutable copies of one root's effective pointer regions;
  `RenderOwner:region_snapshot()` caches one snapshot per input generation.
- `pipeline_owner.lua` — canonical `PipelineOwner` name; exports the same class as
  `RenderOwner`.
- `painting_context.lua` — Canvas/child paint/clip boundary and ordered child layer references.
  All built-in child traversal uses `paint_child`/`paint_children`; `with_save` and
  `clip_rect_and_paint` restore Canvas state on failure as well as success; `with_opacity`
  applies a backend-neutral paint-only subtree alpha scope.
- `paint_layers.lua` — private owner-local command recording and composition used by
  production frames. Established repaint boundaries update independently; the owner
  composes the resulting scene into the frame Canvas.
- Opacity and paint-only offsets and scales update composition properties.
  Linear progress indicators retain an independent content layer.
- `renderer_binding.lua` — RendererBinding role facade; it resolves to the shared WidgetsBinding
  composition and creates per-tree PipelineOwner copies.
- Layout boxes — padding, align, flex, stack/positioned, sized/constrained/overflow/fitted boxes.
- `anchored_position.lua` — `RenderAnchoredPosition` lays out floating content
  relative to an anchor rect with automatic viewport flipping, edge clamping,
  and transparent hit-testing outside the floating child.
- Visual boxes — decorated/custom paint/text, offset, `TransformBox`, and
  `LayoutScaleBox`.
- `RenderDecoratedBox` accepts backend-neutral border, blur and shadow intent;
  the ASS backend lowers it to static tags.
- `slider.lua` — controlled numeric Slider with padded track, thumb/overlay,
  discrete steps, secondary track, disabled styles, optional track hover indicator
  tick + formatted hover value preview pill, and start/change/end callbacks.
- `progress_indicator.lua` — read-only linear progress, determinate fill and
  indeterminate phase paint; ticker ownership belongs to its Widget State.
- Both numeric render controls require explicit visual configuration. Palette
  and size defaults belong to the Material wrappers, not the render layer.
- `offstage.lua` — lifecycle-preserving layout boundary that suppresses paint,
  hit testing and pointer regions while hidden.
- `opacity.lua` — paint-only subtree alpha; layout, hit testing and pointer regions remain
  unchanged until a visibility owner explicitly sets `hidden`.
- `RenderText:set_glow_override()` paints a second blurred glyph at the same position;
  it is paint-only and does not change text measurement or input geometry.
  Prepared paragraph rows/metrics survive foreground and glow copies. Style line
  limits/wrapping affect layout; overflow crops the finite box without expanding
  hit regions, and painting never remeasures or breaks lines.
- `gesture.lua` — pointer-to-gesture behavior used by Widget controls.

RenderObject layout must return finite sizes within Constraints. Paint-only setters
must not request layout; layout-affecting setters must request both. Transform boxes
accept only finite positive axis-aligned scales and map input through the inverse.

`RenderOwner:pointer_regions()` returns non-empty, root-space rectangles for nodes
that claim down/up or wheel input. Child mappings are composed through offsets and
supported paint/layout transforms. Built-in collectors carry accumulated ancestor
clips and crop each appended region; custom two-argument collectors keep their
existing entry point and have their results clipped at the boundary. Output stays
ordered and independent. Regions are clipped by every ancestor's rectangular
hit bounds. `RenderOwner:has_pointer_capture()` reports whether the captured node
is still mounted; it cancels a detached capture before returning false, and the
cancelled sequence's stale up/cancel is not retargeted to the replacement tree.
Pass a subtree root to query capture within that subtree.
Capture keeps the original target while additional button sequences are active;
the target is released only after the final captured button is released or the
sequence is cancelled.
Real movement also calls `on_hover_move(local_point, event)` on the current hit
path, including during capture. GestureDetector exposes the same observer in its
handlers. It has no dispatch result and does not retarget captured move/up events;
outside the hit path, ordinary leave cleanup still applies.

`RegionSnapshot` is invalidated by layout/tree changes and explicit paint-only
input changes. Host code receives copied region values and cannot mutate the
owner's cache. Snapshot invalidation never synthesizes a hover event.

`RenderStack` accepts `Positioned` parent data (`left`/`top`/`right`/`bottom` plus optional
`width`/`height`). The parent computes child constraints and offsets; paint, hit testing and
root-space pointer regions use the same offset. It is a finite root-relative layout contract,
not an ASS coordinate escape hatch.

`relayout_boundary.lua` exports `RenderRelayoutBoundary`: a transparent single child that
isolates layout dirty only under finite tight constraints on both axes. Loose/unbounded sizes
propagate. The owner flushes local work in tree order, then prepare and input invalidation.
Constraint comparisons preserve the last successful values; exceptions and reentrant dirty
requests remain retryable. `repaint_boundary.lua` exports `RenderRepaintBoundary`: private
retained logical commands replay into the same Canvas after reset. Known built-in source
values are checked; custom painters/subclasses/method overrides and unsupported backends
use full paint. Nested dirty invalidates the outer fragment. Limits are 64KiB/4096 commands
per boundary and 1MiB/65536 commands per owner, estimated from private data.
The retained implementation is internal, without a public Picture/Layer contract. ASS encoding
still runs on a hit; use measured evidence before inserting boundaries into an application.
A paint-only animation that changes transform, offset, alignment or input eligibility must
still invalidate the input snapshot explicitly.

`RenderOwner:dispatch_pointer_result()` returns a structured result with separate
`handled`, `capture`, and `stop_propagation` fields. `dispatch_pointer()` remains
the boolean compatibility wrapper. Render objects may implement
`on_pointer_event(event, local_point)` to inspect structured root-space events;
the default adapter preserves existing `on_pointer(event, local_point, data)`
implementations.

`RenderViewport` and `RenderListViewport` separate finite viewport bounds from
scrollable content extent, apply `clip_rect` and translation consistently across
direct/layered paint, hit-testing and `collect_pointer_regions`, and update
scroll offsets via composition/paint + input invalidation without full child
relayout.

See [rendering](../../../dev/design/RENDERING.md) and [architecture](../../../dev/design/ARCHITECTURE.md).

The retained PipelineOwner/RenderOwner identity aliases are recorded in
[widget ownership](../widgets/README.md).
