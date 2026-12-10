# Material widgets

`require 'material'` reexports basic widgets and collects Theme/ThemeData,
SliderThemeData, ProgressIndicatorThemeData, TooltipThemeData,
DividerThemeData, CardThemeData, BadgeThemeData, ListTileThemeData,
CheckboxThemeData, SwitchThemeData, DialogThemeData,
Button/ButtonBase/ButtonStyle/ButtonStyleOverride, ElevatedButton,
FilledButton (including `FilledButton.tonal`), OutlinedButton, TextButton,
IconButton, Divider, VerticalDivider, Card, Badge, Checkbox, Switch, ListTile,
CheckboxListTile, SwitchListTile, Dialog, AlertDialog, `show_dialog`, Slider,
LinearProgressIndicator and MaterialTooltip. It exports members, not source
module tables, and keeps basic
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
Divider/VerticalDivider, Card, Badge, ListTile, Checkbox, Switch and
Dialog/AlertDialog/`show_dialog`, plus `Scrollbar`, follow the same sparse theme slots
(`divider_theme`, `card_theme`, `badge_theme`, `list_tile_theme`,
`checkbox_theme`, `switch_theme`, `dialog_theme`, `filled_button_theme`,
`scrollbar_theme`),
keep layouts finite (zero-thickness dividers occupy space without drawing;
unbounded cross axes degrade safely to zero), and keep controlled inputs
single-commit (`CheckboxListTile`/`SwitchListTile` render non-interactive
visual controls inside `ListTile` so row and control clicks commit once).
The corresponding render sources receive explicit visual configuration and own
numeric validation, capture, layout/paint invalidation and painting. Indeterminate
progress still uses a State-owned frame-clock ticker. This is the existing widget
family, not a complete Flutter Material implementation.

`icons.lua` exports the named MaterialSymbols font resource also used by the
basic Icon. Fonts and generated glyph metadata stay in `lib/fonts/`.
Player Theme, Timeline and PlayerIcons are owned by player.

See [widgets](../../../dev/design/WIDGETS.md),
[basic widgets](../widgets/README.md) and [resources](../../fonts/README.md).
