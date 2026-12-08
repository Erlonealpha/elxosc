# Material widgets

`require 'material'` reexports basic widgets and collects Theme/ThemeData,
SliderThemeData, ProgressIndicatorThemeData, TooltipThemeData,
Button/ButtonBase/ButtonStyle/ButtonStyleOverride, ElevatedButton,
OutlinedButton, TextButton, IconButton, Slider, LinearProgressIndicator and
MaterialTooltip. It exports members, not source module tables, and keeps basic
`widgets.Tooltip` unshadowed. `require 'src.material'` is a one-way collector alias.

Each styled class is defined once in `src.material.*`; direct imports and the
collector share class identity. Construction normalizes into fresh configuration
and does not modify caller options. `ButtonStyle(options)` stays a complete
final style for backward-compatible full replacement; sparse per-property
overrides use `ButtonStyle.override(options)` / `style_override` (with
`ButtonStyle.CLEAR` / `ThemeData.CLEAR` to clear optional fields) and resolve in
order `explicit override → nearest ThemeData component theme → variant default`.
`ThemeData:copy_with(options)` produces a fresh immutable theme.

Slider, LinearProgressIndicator and MaterialTooltip own their existing defaults
and subscribe to nearest `Theme` component themes (`slider_theme`,
`progress_indicator_theme`, `tooltip_theme`).
The corresponding render sources receive explicit visual configuration and own
numeric validation, capture, layout/paint invalidation and painting. Indeterminate
progress still uses a State-owned frame-clock ticker. This is the existing widget
family, not a complete Flutter Material implementation.

`icons.lua` exports the named MaterialSymbols font resource also used by the
basic Icon. Fonts and generated glyph metadata stay in `lib/fonts/`.
Player Theme, Timeline and PlayerIcons are owned by player.

See [widgets](../../../dev/design/WIDGETS.md),
[basic widgets](../widgets/README.md) and [resources](../../fonts/README.md).
