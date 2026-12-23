# Foundation

`lib/src/foundation/` contains host-independent value types shared by every framework layer.
It must remain usable without mpv.

Source modules load as `src.foundation.*`; the host-independent collector is
[`lib/foundation.lua](../../foundation.lua), available through `require 'foundation'`.

## Public entry points

- `locale.lua` — normalized language tags and ordered per-message fallback candidates.

- `geometry.lua` — `Offset`, `Point`, `Size`, `Rect`, and `EdgeInsets`.
- `color.lua` — immutable-by-convention RGBA `Color` values.
- `anchor.lua` — nine paint anchors and box fractions.
- `transform.lua` — finite 2D matrix composition, point/rect mapping, and inverse.
- `pointer_event.lua` — validated mouse event values. It accepts the historical
  `(type, point, data, extra)` constructor as well as a fields table, copies
  points and modifier/button snapshots, and retains arbitrary extension fields.
  The supported event types are `down`, `up`, `move`, `cancel`, `enter`,
  `leave`, `wheel`, and `double`.
- `key_event.lua` — validated structured keyboard event values. They
  contain a non-empty key, `down`/`up`/`press` type, copied modifier snapshot,
  finite timestamp when supplied, and an `is_repeat` flag defaulting to `false`.
  Focus routing is owned by a later host/application layer.
- `key.lua` — host-independent `Key`, `LocalKey`, `ValueKey` and `UniqueKey` identity
  primitives used by Widget reconciliation.
- `binding_base.lua` — host-independent concrete Binding lifecycle and singleton registry.
  Per-tree owners are created by the WidgetsBinding composition instead of by another Binding.
  Explicit `WidgetsBinding.shutdown()` releases the concrete registry; shutdown in
  progress rejects initialization/attachment until cleanup finishes.

Value helpers return new objects and do not mutate caller-owned geometry.
Geometry, Matrix2D and Color values use independent `elxlibs.dataclass`, with direct mutable fields and shared
methods. Their type guards/subclasses use dataclass interfaces; std reflection and
std `__dict` storage do not apply. Positional defaults, custom comparison, helper
results remain. Geometry and Matrix2D still ignore extra arguments. Color uses
generated initialization with channel converters preserving nil/false defaults;
extra positional arguments now raise a dataclass error. Define preserves value identity.

This layer does not know about layout, ASS, widgets, focus, routing, or `mp`. Pointer events
also expose `legacy_data()`: an explicit non-`nil` payload wins, buttons are used
for button events, and wheel deltas retain the historical scalar vertical form
when no horizontal movement is present.

See [architecture](../../../dev/design/ARCHITECTURE.md) for dependency ownership.
