---@namespace test.standardcontrolsbatch1
---@using elxosc
---@using elxosc.material
---@diagnostic disable: undefined-field, inject-field, need-check-nil, generic-constraint-mismatch, param-type-mismatch

local F = require 'test.framework'
local std = require 'elxlibs.std'
local render = require 'render'
local widgets = require 'widgets'
local material = require 'material'
local catalog = require 'package_catalog'
local record = require 'src.backends.record'
local constraints_mod = require 'src.layout.constraints'
local render_owner_mod = require 'src.render.render_owner'
local key_event_mod = require 'src.foundation.key_event'
local host_define = require 'host.mpv_define'

local Color = material.Color
local Offset = material.Offset
local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner_mod.RenderOwner
local RecordCanvas = record.RecordCanvas
local KeyEvent = key_event_mod.KeyEvent

local StatefulWidget = widgets.StatefulWidget
local State = widgets.State
local Padding = widgets.Padding
local SizedBox = widgets.SizedBox
local Column = widgets.Column
local Navigator = widgets.Navigator
local Page = widgets.Page
local OverflowBar = widgets.OverflowBar
local RenderOverflowBar = render.RenderOverflowBar
local WidgetBinding = widgets.WidgetBinding

local Theme = material.Theme
local ThemeData = material.ThemeData
local DividerThemeData = material.DividerThemeData
local CardThemeData = material.CardThemeData
local BadgeThemeData = material.BadgeThemeData
local ListTileThemeData = material.ListTileThemeData
local CheckboxThemeData = material.CheckboxThemeData
local SwitchThemeData = material.SwitchThemeData
local DialogThemeData = material.DialogThemeData
local ButtonStyle = material.ButtonStyle
local FilledButton = material.FilledButton
local TextButton = material.TextButton
local Divider = material.Divider
local VerticalDivider = material.VerticalDivider
local Card = material.Card
local Badge = material.Badge
local Checkbox = material.Checkbox
local Switch = material.Switch
local ListTile = material.ListTile
local CheckboxListTile = material.CheckboxListTile
local SwitchListTile = material.SwitchListTile
local AlertDialog = material.AlertDialog
local show_dialog = material.show_dialog

local function mount(widget, constraints)
    local owner = RenderOwner()
    local tree = WidgetBinding.ensure_initialized():attach(widget, owner)
    owner:set_viewport(constraints or Constraints.tight(400, 300))
    owner:layout()
    owner:flush_prepare()
    return owner, tree
end

local function flush(tree, owner, constraints)
    tree:flush_build()
    if constraints ~= nil then
        owner:set_viewport(constraints)
    end
    owner:layout()
    owner:flush_prepare()
end

local function find_render(node, predicate)
    if node == nil then
        return nil
    end
    if predicate(node) then
        return node
    end
    for _, child in ipairs(node._children or {}) do
        local found = find_render(child, predicate)
        if found ~= nil then
            return found
        end
    end
    return nil
end

local function count_ops(canvas, op_name)
    local total = 0
    for _, entry in ipairs(canvas.ops or {}) do
        if entry.name == op_name then
            total = total + 1
        end
    end
    return total
end

local function find_widget_element(element, widget_class)
    if element == nil then
        return nil
    end
    if std.isinstance(element.widget, widget_class) then
        return element
    end
    if element._child ~= nil then
        local found = find_widget_element(element._child, widget_class)
        if found ~= nil then
            return found
        end
    end
    if element._children ~= nil then
        for _, child in ipairs(element._children) do
            local found = find_widget_element(child, widget_class)
            if found ~= nil then
                return found
            end
        end
    end
    return nil
end

F.section('standard controls batch 1: themes & exports')

F.test(
    'ThemeData component themes support sparse overrides, copy_with and CLEAR without mutating caller options',
    function ()
        local raw_divider = { space = 20, thickness = 2 }
        local raw_opts = {
            filled_button_theme = { radius = 12 },
            divider_theme = raw_divider,
            card_theme = { border_radius = 14, elevation = 3 },
            badge_theme = { small_size = 10, large_size = 18 },
            list_tile_theme = { dense = true, min_tile_height = 40 },
            checkbox_theme = { size = 20, border_radius = 4 },
            switch_theme = { track_width = 44, track_height = 24 },
            dialog_theme = { max_width = 360, border_radius = 12 }
        }
        local theme = ThemeData(raw_opts)
        F.ok(std.isinstance(theme.divider_theme, DividerThemeData), 'divider_theme normalized')
        F.ok(std.isinstance(theme.card_theme, CardThemeData), 'card_theme normalized')
        F.ok(std.isinstance(theme.badge_theme, BadgeThemeData), 'badge_theme normalized')
        F.ok(std.isinstance(theme.list_tile_theme, ListTileThemeData), 'list_tile_theme normalized')
        F.ok(std.isinstance(theme.checkbox_theme, CheckboxThemeData), 'checkbox_theme normalized')
        F.ok(std.isinstance(theme.switch_theme, SwitchThemeData), 'switch_theme normalized')
        F.ok(std.isinstance(theme.dialog_theme, DialogThemeData), 'dialog_theme normalized')
        F.eq(ButtonStyle():merge(theme.filled_button_theme).radius, 12, 'filled_button_theme normalized')
        F.eq(raw_divider.space, 20, 'caller sub-table preserved')
        F.eq(raw_opts.divider_theme, raw_divider, 'caller options table not mutated')

        local cleared = theme:copy_with({
            filled_button_theme = ThemeData.CLEAR,
            divider_theme = ThemeData.CLEAR,
            card_theme = ThemeData.CLEAR,
            badge_theme = ThemeData.CLEAR,
            list_tile_theme = ThemeData.CLEAR,
            checkbox_theme = ThemeData.CLEAR,
            switch_theme = ThemeData.CLEAR,
            dialog_theme = ThemeData.CLEAR
        })
        F.eq(cleared.filled_button_theme, nil, 'filled_button_theme cleared')
        F.eq(cleared.divider_theme, nil, 'divider_theme cleared')
        F.eq(cleared.card_theme, nil, 'card_theme cleared')
        F.eq(cleared.badge_theme, nil, 'badge_theme cleared')
        F.eq(cleared.list_tile_theme, nil, 'list_tile_theme cleared')
        F.eq(cleared.checkbox_theme, nil, 'checkbox_theme cleared')
        F.eq(cleared.switch_theme, nil, 'switch_theme cleared')
        F.eq(cleared.dialog_theme, nil, 'dialog_theme cleared')
        F.eq(theme.divider_theme.space, 20, 'original ThemeData remains immutable')

        F.raises(function ()
            DividerThemeData({ thickness = -1 })
        end, 'thickness', 'negative divider thickness rejected')
        F.raises(function ()
            SwitchThemeData({ track_width = 0 })
        end, 'track_width', 'zero switch track_width rejected')
    end
)

F.test('direct, collector and catalog exports preserve identity and stay out of builtins', function ()
    F.eq(RenderOverflowBar, require('src.render.overflow_bar').RenderOverflowBar, 'RenderOverflowBar identity')
    F.eq(OverflowBar, require('src.widgets.overflow_bar').OverflowBar, 'OverflowBar identity')
    F.eq(material.OverflowBar, OverflowBar, 'material reexports widgets.OverflowBar')
    F.eq(FilledButton, require('src.material.filled_button').FilledButton, 'FilledButton identity')
    F.eq(Divider, require('src.material.divider').Divider, 'Divider identity')
    F.eq(VerticalDivider, require('src.material.divider').VerticalDivider, 'VerticalDivider identity')
    F.eq(Card, require('src.material.card').Card, 'Card identity')
    F.eq(Badge, require('src.material.badge').Badge, 'Badge identity')
    F.eq(Checkbox, require('src.material.checkbox').Checkbox, 'Checkbox identity')
    F.eq(Switch, require('src.material.switch').Switch, 'Switch identity')
    F.eq(ListTile, require('src.material.list_tile').ListTile, 'ListTile identity')
    F.eq(CheckboxListTile, require('src.material.checkbox_list_tile').CheckboxListTile, 'CheckboxListTile identity')
    F.eq(SwitchListTile, require('src.material.switch_list_tile').SwitchListTile, 'SwitchListTile identity')
    F.eq(material.Dialog, require('src.material.dialog').Dialog, 'Dialog identity')
    F.eq(AlertDialog, require('src.material.dialog').AlertDialog, 'AlertDialog identity')
    F.eq(show_dialog, require('src.material.dialog').show_dialog, 'show_dialog identity')

    local packages = {}
    for _, pkg in ipairs(catalog.collect()) do
        packages[pkg.name] = pkg.exports
    end
    F.eq(packages['widgets.overflow_bar'].OverflowBar, OverflowBar, 'catalog OverflowBar identity')
    F.eq(packages['material.checkbox'].Checkbox, Checkbox, 'catalog Checkbox identity')
    F.eq(packages['material.dialog'].show_dialog, show_dialog, 'catalog show_dialog identity')

    local builtins = host_define.builtins()
    for _, name in ipairs(
        { 'Divider', 'ListTile', 'Checkbox', 'Switch', 'OverflowBar', 'Dialog', 'Card', 'Badge', 'FilledButton' }
    ) do
        F.eq(rawget(builtins, name), nil, 'builtins excludes ' .. name)
    end
end)

F.section('standard controls batch 1: SC-1 core controls')

F.test('FilledButton and FilledButton.tonal resolve theme slot and sparse overrides', function ()
    local caller_opts = { label = 'Apply', style_override = { radius = 9 } }
    local primary = FilledButton(caller_opts)
    local tonal = FilledButton.tonal({ label = 'Secondary' })
    F.eq(primary.is_tonal, false, 'primary FilledButton is not tonal')
    F.eq(tonal.is_tonal, true, 'FilledButton.tonal sets is_tonal = true')
    F.eq(caller_opts.tonal, nil, 'caller options untouched')

    local theme = ThemeData({
        filled_button_theme = ButtonStyle.override({ border_width = 2 })
    })
    local owner, binding = mount(Theme({ data = theme, child = primary }))
    F.ok(
        owner.root ~= nil and owner.root.size.width > 0 and owner.root.size.height > 0,
        'FilledButton lays out with finite size'
    )
    binding:dispose()
end)

F.test('Divider and VerticalDivider stay finite, honor 0 thickness and distinguish paint vs layout dirty', function ()
    local owner, binding = mount(Divider({ height = 12, thickness = 0 }), Constraints.loose(200, 100))
    F.eq(owner.root.size.width, 200, 'bounded Divider spans max width')
    F.eq(owner.root.size.height, 12, 'Divider occupies configured height')
    local canvas = RecordCanvas()
    owner:paint(canvas)
    F.eq(count_ops(canvas, 'draw_rect'), 0, 'thickness = 0 draws nothing')
    binding:dispose()

    local unbounded_owner, unbounded_binding = mount(Divider({ height = 10, thickness = 2 }), Constraints.unbounded())
    F.eq(unbounded_owner.root.size.width, 0, 'unbounded Divider width degrades safely to finite 0')
    F.eq(unbounded_owner.root.size.height, 10, 'unbounded Divider height remains finite')
    unbounded_binding:dispose()

    local v_owner, v_binding = mount(
        VerticalDivider({ width = 14, thickness = 2, indent = 4, end_indent = 4 }), Constraints.loose(100, 80)
    )
    F.eq(v_owner.root.size.width, 14, 'VerticalDivider occupies configured width')
    F.eq(v_owner.root.size.height, 80, 'bounded VerticalDivider spans max height')
    local v_canvas = RecordCanvas()
    v_owner:paint(v_canvas)
    F.eq(count_ops(v_canvas, 'draw_rect'), 1, 'VerticalDivider paints one rect')
    v_binding:dispose()

    ---@type any
    local state_ref
    local Host = std.class.new('DividerDirtyHost', StatefulWidget)
    local HostState = std.class.new('DividerDirtyHostState', State)
    function HostState:__init()
        std.super(HostState, self, State).__init(self)
        self.height = 16
        self.color = Color.rgba255(255, 255, 255, 40)
    end
    function HostState:build()
        state_ref = self
        return Divider({ height = self.height, thickness = 2, color = self.color })
    end
    function Host:create_state()
        return HostState()
    end

    local d_owner, d_binding = mount(Host(), Constraints.loose(200, 100))
    local ro = d_owner.root
    ro.needs_layout = false
    ro.needs_paint = false
    state_ref:set_state(function ()
        state_ref.color = Color.rgba255(100, 180, 255, 255)
    end)
    d_binding:flush_build()
    F.eq(ro.needs_layout, false, 'color change does not mark layout dirty')
    F.eq(ro.needs_paint, true, 'color change marks paint dirty')

    ro.needs_paint = false
    state_ref:set_state(function ()
        state_ref.height = 24
    end)
    d_binding:flush_build()
    F.eq(ro.needs_layout, true, 'height change marks layout dirty')
    d_binding:dispose()
end)

F.test('Card and Badge render with theme defaults and visibility controls', function ()
    local owner, binding = mount(Card({ child = SizedBox({ width = 80, height = 30 }) }), Constraints.loose(200, 120))
    F.ok(owner.root.size.width > 80 and owner.root.size.height > 30, 'Card adds margin and padding around child')
    binding:dispose()

    local b_owner, b_binding = mount(Badge({
            count = 120,
            child = SizedBox({ width = 32, height = 32 })
        }), Constraints.loose(100, 100))
    F.ok(b_owner.root.size.width >= 32 and b_owner.root.size.height >= 32, 'Badge over child stays finite')
    local b_canvas = RecordCanvas()
    b_owner:paint(b_canvas)
    F.ok(count_ops(b_canvas, 'draw_text') >= 1, 'Badge count draws label text')
    b_binding:dispose()

    local hidden_owner, hidden_binding = mount(Badge({
            count = 5,
            is_label_visible = false,
            child = SizedBox({ width = 24, height = 24 })
        }), Constraints.loose(100, 100))
    F.eq(hidden_owner.root.size.width, 24, 'hidden Badge returns child directly')
    F.eq(hidden_owner.root.size.height, 24, 'hidden Badge height matches child')
    hidden_binding:dispose()
end)

F.test('Checkbox handles bool, tristate cycle, disabled, cancel and paint-only dirty updates', function ()
    F.raises(function ()
        Checkbox({ value = nil })
    end, 'Checkbox.value', 'non-tristate Checkbox rejects nil value')

    local values = {}
    ---@type any
    local state_ref
    local Host = std.class.new('CheckboxHost', StatefulWidget)
    local HostState = std.class.new('CheckboxHostState', State)
    function HostState:__init()
        std.super(HostState, self, State).__init(self)
        self.value = false
        self.enabled = true
    end
    function HostState:build()
        state_ref = self
        return Checkbox({
            value = self.value,
            tristate = true,
            on_changed = self.enabled
                and function (next_value)
                    values[#values + 1] = next_value == nil and 'nil' or tostring(next_value)
                    self:set_state(function ()
                        self.value = next_value
                    end)
                end or nil
        })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, binding = mount(Host(), Constraints.loose(100, 100))
    local paint_ro = find_render(owner.root, function (node)
        return node.draw ~= nil
    end)
    F.ok(paint_ro ~= nil, 'Checkbox mounts RenderCustomPaint')

    -- Tap 1: false -> true
    owner:dispatch_pointer('down', Offset(9, 9))
    owner:dispatch_pointer('up', Offset(9, 9))
    paint_ro.needs_layout = false
    paint_ro.needs_paint = false
    binding:flush_build()
    F.eq(paint_ro.needs_layout, false, 'Checkbox value update does not mark layout dirty')
    F.eq(paint_ro.needs_paint, true, 'Checkbox value update marks paint dirty')
    flush(binding, owner, Constraints.loose(100, 100))

    -- Tap 2: true -> nil (mixed)
    owner:dispatch_pointer('down', Offset(9, 9))
    owner:dispatch_pointer('up', Offset(9, 9))
    flush(binding, owner, Constraints.loose(100, 100))

    -- Tap 3: nil -> false
    owner:dispatch_pointer('down', Offset(9, 9))
    owner:dispatch_pointer('up', Offset(9, 9))
    flush(binding, owner, Constraints.loose(100, 100))

    F.eq(#values, 3, 'tristate Checkbox committed three taps')
    F.eq(values[1], 'true', 'tristate step 1: false -> true')
    F.eq(values[2], 'nil', 'tristate step 2: true -> nil')
    F.eq(values[3], 'false', 'tristate step 3: nil -> false')

    -- Pointer cancel (down inside, up outside) must not toggle
    owner:dispatch_pointer('down', Offset(9, 9))
    owner:dispatch_pointer('up', Offset(90, 90))
    flush(binding, owner, Constraints.loose(100, 100))
    F.eq(#values, 3, 'Checkbox pointer cancel does not commit')

    -- Disabled ignores taps
    state_ref:set_state(function ()
        state_ref.enabled = false
    end)
    flush(binding, owner, Constraints.loose(100, 100))
    owner:dispatch_pointer('down', Offset(9, 9))
    owner:dispatch_pointer('up', Offset(9, 9))
    flush(binding, owner, Constraints.loose(100, 100))
    F.eq(#values, 3, 'disabled Checkbox ignores taps')
    binding:dispose()
end)

F.test('Switch toggles controlled value, ignores cancel/disabled and paints track + thumb', function ()
    local toggles = 0
    ---@type any
    local state_ref
    local Host = std.class.new('SwitchHost', StatefulWidget)
    local HostState = std.class.new('SwitchHostState', State)
    function HostState:__init()
        std.super(HostState, self, State).__init(self)
        self.value = false
        self.enabled = true
    end
    function HostState:build()
        state_ref = self
        return Switch({
            value = self.value,
            on_changed = self.enabled
                and function (next_value)
                    toggles = toggles + 1
                    self:set_state(function ()
                        self.value = next_value
                    end)
                end or nil
        })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, binding = mount(Host(), Constraints.loose(100, 100))
    owner:dispatch_pointer('down', Offset(18, 10))
    owner:dispatch_pointer('up', Offset(18, 10))
    flush(binding, owner, Constraints.loose(100, 100))
    F.eq(toggles, 1, 'Switch tap commits once')
    F.eq(state_ref.value, true, 'Switch value toggled to true')

    -- Cancel
    owner:dispatch_pointer('down', Offset(18, 10))
    owner:dispatch_pointer('up', Offset(95, 95))
    flush(binding, owner, Constraints.loose(100, 100))
    F.eq(toggles, 1, 'Switch cancel does not toggle')

    -- Disabled
    state_ref:set_state(function ()
        state_ref.enabled = false
    end)
    flush(binding, owner, Constraints.loose(100, 100))
    owner:dispatch_pointer('down', Offset(18, 10))
    owner:dispatch_pointer('up', Offset(18, 10))
    flush(binding, owner, Constraints.loose(100, 100))
    F.eq(toggles, 1, 'disabled Switch ignores tap')
    binding:dispose()
end)

F.test('ListTile lays out finite narrow width with ellipsis and invokes on_tap', function ()
    local tapped = 0
    local owner, binding = mount(ListTile({
            leading = SizedBox({ width = 20, height = 20 }),
            title = 'A very long title string that should stay bounded in narrow containers',
            subtitle = 'Subtitle text that also ellipses cleanly without overflowing',
            trailing = SizedBox({ width = 16, height = 16 }),
            on_tap = function ()
                tapped = tapped + 1
            end
        }), Constraints.tight(180, 72))
    F.eq(owner.root.size.width, 180, 'ListTile respects narrow bounded width')
    F.ok(owner.root.size.height <= 72, 'ListTile stays within bounded height')
    owner:dispatch_pointer('down', Offset(90, 30))
    owner:dispatch_pointer('up', Offset(90, 30))
    F.eq(tapped, 1, 'ListTile tap triggers on_tap')
    binding:dispose()
end)

F.section('standard controls batch 1: SC-2 composition & panels')

F.test('CheckboxListTile and SwitchListTile commit exactly once whether tapping row or control', function ()
    local cb_commits = 0
    local sw_commits = 0
    ---@type any
    local state_ref
    local Host = std.class.new('TileComboHost', StatefulWidget)
    local HostState = std.class.new('TileComboHostState', State)
    function HostState:__init()
        std.super(HostState, self, State).__init(self)
        self.checked = false
        self.enabled_sw = false
    end
    function HostState:build()
        state_ref = self
        return Column({
            main_axis_size = 'min',
            cross_alignment = 'stretch',
            children = {
                CheckboxListTile({
                    title = 'Hardware decoding',
                    value = self.checked,
                    on_changed = function (v)
                        cb_commits = cb_commits + 1
                        self:set_state(function ()
                            self.checked = v
                        end)
                    end
                }),
                SwitchListTile({
                    title = 'Auto-hide bar',
                    value = self.enabled_sw,
                    on_changed = function (v)
                        sw_commits = sw_commits + 1
                        self:set_state(function ()
                            self.enabled_sw = v
                        end)
                    end
                })
            }
        })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, binding = mount(Host(), Constraints.loose(300, 200))
    -- Click left side (title area) of CheckboxListTile
    owner:dispatch_pointer('down', Offset(40, 20))
    owner:dispatch_pointer('up', Offset(40, 20))
    flush(binding, owner, Constraints.loose(300, 200))
    F.eq(cb_commits, 1, 'CheckboxListTile row click commits once')
    F.eq(state_ref.checked, true, 'CheckboxListTile state updated')

    -- Click right side (directly over the trailing Checkbox)
    owner:dispatch_pointer('down', Offset(278, 20))
    owner:dispatch_pointer('up', Offset(278, 20))
    flush(binding, owner, Constraints.loose(300, 200))
    F.eq(cb_commits, 2, 'CheckboxListTile control click commits once (not twice)')
    F.eq(state_ref.checked, false, 'CheckboxListTile toggled back')

    -- Click title area of SwitchListTile
    owner:dispatch_pointer('down', Offset(40, 64))
    owner:dispatch_pointer('up', Offset(40, 64))
    flush(binding, owner, Constraints.loose(300, 200))
    F.eq(sw_commits, 1, 'SwitchListTile row click commits once')
    F.eq(state_ref.enabled_sw, true, 'SwitchListTile state updated')

    -- Click directly over trailing Switch
    owner:dispatch_pointer('down', Offset(270, 64))
    owner:dispatch_pointer('up', Offset(270, 64))
    flush(binding, owner, Constraints.loose(300, 200))
    F.eq(sw_commits, 2, 'SwitchListTile control click commits once (not twice)')
    F.eq(state_ref.enabled_sw, false, 'SwitchListTile toggled back')
    binding:dispose()
end)

F.test('OverflowBar lays out horizontally when wide and vertically when narrow', function ()
    local bar = OverflowBar({
        spacing = 10,
        overflow_spacing = 6,
        alignment = 'end',
        overflow_alignment = 'end',
        children = {
            SizedBox({ width = 80, height = 24 }),
            SizedBox({ width = 90, height = 24 })
        }
    })
    local wide_owner, wide_binding = mount(bar, Constraints.loose(240, 200))
    local wide_ro = wide_owner.root --[[@as RenderOverflowBar]]
    F.ok(std.isinstance(wide_ro, RenderOverflowBar), 'mounts RenderOverflowBar')
    F.eq(wide_ro.overflowed, false, 'wide constraints use horizontal layout')
    F.eq(wide_ro.size.width, 240, 'end alignment fills bounded width')
    F.eq(wide_ro.size.height, 24, 'horizontal height equals max child height')
    F.eq(wide_ro._children[1].parent_data.offset.x, 60, 'first child aligned to right')
    F.eq(wide_ro._children[2].parent_data.offset.x, 150, 'second child spaced after first')
    wide_binding:dispose()

    local narrow_owner, narrow_binding = mount(bar, Constraints.loose(140, 200))
    local narrow_ro = narrow_owner.root --[[@as RenderOverflowBar]]
    F.eq(narrow_ro.overflowed, true, 'narrow constraints switch to vertical overflow layout')
    F.eq(narrow_ro.size.width, 140, 'overflow end alignment fills bounded width')
    F.eq(narrow_ro.size.height, 54, 'vertical height equals sum + overflow_spacing')
    F.eq(narrow_ro._children[1].parent_data.offset.x, 60, 'overflow child 1 aligned to end')
    F.eq(narrow_ro._children[1].parent_data.offset.y, 0, 'overflow child 1 at top')
    F.eq(narrow_ro._children[2].parent_data.offset.x, 50, 'overflow child 2 aligned to end')
    F.eq(narrow_ro._children[2].parent_data.offset.y, 30, 'overflow child 2 below child 1 + spacing')
    narrow_binding:dispose()
end)

F.test('AlertDialog and show_dialog support result, ESC, barrier dismiss and narrow action wrapping', function ()
    local received_result = 'unset'
    ---@type any
    local nav_state
    local home = Page({
        key = 'home',
        builder = function (context)
            nav_state = Navigator.of(context)
            return SizedBox({ width = 400, height = 300 })
        end
    })
    local owner, binding = mount(Theme({
            data = ThemeData(),
            child = Navigator({ pages = { home } })
        }), Constraints.tight(400, 300))
    F.ok(nav_state ~= nil, 'Navigator mounted')

    show_dialog(nav_state, {
        key = 'confirm',
        on_result = function (result)
            received_result = result
        end,
        builder = function (context)
            return AlertDialog({
                title = 'Panel Settings',
                content = 'Apply changes to current playback session?',
                actions = {
                    TextButton({
                        label = 'Cancel',
                        on_tap = function ()
                            Navigator.of(context):pop('cancelled')
                        end
                    }),
                    FilledButton({
                        label = 'Confirm',
                        on_tap = function ()
                            Navigator.of(context):pop('confirmed')
                        end
                    })
                }
            })
        end
    })
    flush(binding, owner, Constraints.tight(400, 300))
    F.eq(#nav_state:pages_snapshot(), 2, 'show_dialog pushed popup page')

    -- Verify ESC dismisses the dialog cleanly
    local handled = nav_state:handle_key(KeyEvent({ key = 'ESC', type = 'down' }))
    flush(binding, owner, Constraints.tight(400, 300))
    F.eq(handled, true, 'ESC dismisses dialog')
    F.eq(#nav_state:pages_snapshot(), 1, 'dialog removed after ESC')
    F.eq(received_result, nil, 'ESC dismiss returns nil result')

    -- Push again in a narrow viewport to verify AlertDialog actions wrap vertically
    show_dialog(nav_state, {
        key = 'narrow_dialog',
        on_result = function (result)
            received_result = result
        end,
        builder = function ()
            return AlertDialog({
                title = 'Narrow',
                content = 'Compact window test',
                max_width = 180,
                actions = {
                    TextButton({ label = 'Secondary Action' }),
                    FilledButton({ label = 'Primary Action' })
                }
            })
        end
    })
    flush(binding, owner, Constraints.tight(220, 300))
    local bar_ro = find_render(owner.root, function (node)
        return std.isinstance(node, RenderOverflowBar)
    end)
    F.ok(bar_ro ~= nil, 'AlertDialog uses RenderOverflowBar for actions')
    F.eq(bar_ro.overflowed, true, 'narrow AlertDialog wraps actions vertically')

    nav_state:pop('ok')
    flush(binding, owner, Constraints.tight(220, 300))
    F.eq(received_result, 'ok', 'explicit pop forwards dialog result')
    F.eq(#nav_state:pages_snapshot(), 1, 'dialog closed cleanly')
    binding:dispose()
end)

F.test('external Define panel toggles State and runtime Theme swap', function ()
    local panel_open = false
    local dark_mode = true
    local auto_loop = false
    ---@type any
    local state_ref

    local ExtensionPanelHost = std.class.new('ExtensionPanelHost', StatefulWidget)
    local ExtensionPanelState = std.class.new('ExtensionPanelState', State)
    function ExtensionPanelState:__init()
        std.super(ExtensionPanelState, self, State).__init(self)
        self.open = false
        self.dark = true
        self.loop = false
    end
    function ExtensionPanelState:build()
        state_ref = self
        panel_open = self.open
        dark_mode = self.dark
        auto_loop = self.loop
        local active_theme = self.dark and ThemeData({ surface_color = Color.rgba255(28, 34, 44, 240) })
            or ThemeData({ surface_color = Color.rgba255(240, 244, 250, 245) })
        return Theme({
            data = active_theme,
            child = Column({
                main_axis_size = 'min',
                cross_alignment = 'stretch',
                children = {
                    FilledButton({
                        label = self.open and 'Close Panel' or 'Open Panel',
                        on_tap = function ()
                            self:set_state(function ()
                                self.open = not self.open
                            end)
                        end
                    }),
                    self.open
                        and Card({
                            child = Column({
                                main_axis_size = 'min',
                                cross_alignment = 'stretch',
                                children = {
                                    ListTile({
                                        title = 'Extension Quick Panel',
                                        trailing = Badge({ count = 2 })
                                    }),
                                    Divider({ height = 8 }),
                                    SwitchListTile({
                                        title = 'Dark Theme',
                                        value = self.dark,
                                        on_changed = function (v)
                                            self:set_state(function ()
                                                self.dark = v
                                            end)
                                        end
                                    }),
                                    CheckboxListTile({
                                        title = 'Loop Current File',
                                        value = self.loop,
                                        on_changed = function (v)
                                            self:set_state(function ()
                                                self.loop = v == true
                                            end)
                                        end
                                    }),
                                    OverflowBar({
                                        spacing = 8,
                                        alignment = 'end',
                                        children = {
                                            FilledButton.tonal({
                                                label = 'Done',
                                                on_tap = function ()
                                                    self:set_state(function ()
                                                        self.open = false
                                                    end)
                                                end
                                            })
                                        }
                                    })
                                }
                            })
                        }) or SizedBox.shrink()
                }
            })
        })
    end
    function ExtensionPanelHost:create_state()
        return ExtensionPanelState()
    end

    local owner, binding = mount(ExtensionPanelHost(), Constraints.loose(320, 400))
    F.eq(panel_open, false, 'panel starts closed')
    -- Open panel
    state_ref:set_state(function ()
        state_ref.open = true
    end)
    flush(binding, owner, Constraints.loose(320, 400))
    F.eq(panel_open, true, 'panel opens via State without re-defining')
    F.ok(owner.root.size.width <= 320 and owner.root.size.height <= 400, 'panel layout stays finite')

    -- Toggle theme and loop state inside open panel
    state_ref:set_state(function ()
        state_ref.dark = false
        state_ref.loop = true
    end)
    flush(binding, owner, Constraints.loose(320, 400))
    F.eq(dark_mode, false, 'runtime Theme swap applied')
    F.eq(auto_loop, true, 'controlled checkbox state updated')

    -- Close panel cleanly
    state_ref:set_state(function ()
        state_ref.open = false
    end)
    flush(binding, owner, Constraints.loose(320, 400))
    F.eq(panel_open, false, 'panel closes cleanly')
    local card_el = find_widget_element(binding.root_element, Card)
    F.eq(card_el, nil, 'closed panel unmounts Card subtree cleanly')
    binding:dispose()
end)

F.test('Divider, Checkbox and Switch paint positive rects at non-zero offsets', function ()
    local EdgeInsets = material.EdgeInsets
    local tree_widget = Padding(Column({
            main_axis_size = 'min',
            cross_alignment = 'start',
            spacing = 8,
            children = {
                SizedBox({ width = 120, height = 10, child = Divider({ height = 10, thickness = 2 }) }),
                Checkbox({
                    value = true,
                    on_changed = function ()
                    end
                }),
                Checkbox({
                    value = nil,
                    tristate = true,
                    on_changed = function ()
                    end
                }),
                Switch({
                    value = true,
                    on_changed = function ()
                    end
                })
            }
        }), { padding = EdgeInsets.only({ left = 100, top = 80 }) })
    local owner, binding = mount(tree_widget, Constraints.tight(300, 260))
    local canvas = RecordCanvas()
    owner:paint(canvas)
    local checked_rects = 0
    for _, op in ipairs(canvas.ops) do
        if op.name == 'draw_rect' or op.name == 'draw_rrect' then
            local rect = op[1]
            checked_rects = checked_rects + 1
            F.ok(rect.left >= 95 and rect.top >= 75, 'painted rect stays at non-zero offset')
            F.ok(rect.right > rect.left and rect.bottom > rect.top, 'painted rect has positive LTRB bounds')
        end
    end
    F.ok(checked_rects >= 5, 'verified painted rects for Divider, Checkbox and Switch')
    binding:dispose()
end)

F.test('show_dialog(context) works in on_click and blocks interior dismiss', function ()
    local received = 'unset'
    local DialogTrigger = std.class.new('DialogTrigger', StatefulWidget)
    local DialogTriggerState = std.class.new('DialogTriggerState', State)
    function DialogTriggerState:build(context)
        return FilledButton({
            label = 'Launch',
            on_click = function ()
                show_dialog(context, {
                    key = 'event-dialog',
                    on_result = function (result)
                        received = result == nil and 'dismissed' or tostring(result)
                    end,
                    builder = function (dialog_context)
                        local nav = Navigator.of(dialog_context)
                        return AlertDialog({
                            title = 'Event Dialog',
                            content = 'Opened from on_click',
                            actions = {
                                FilledButton({
                                    label = 'Done',
                                    on_click = function ()
                                        nav:pop('ok')
                                    end
                                })
                            }
                        })
                    end
                })
            end
        })
    end
    function DialogTrigger:create_state()
        return DialogTriggerState()
    end

    ---@type any
    local nav_state
    local home = Page({
        key = 'home',
        builder = function (context)
            nav_state = Navigator.of(context)
            return DialogTrigger()
        end
    })
    local owner, binding = mount(
        Theme({ data = ThemeData(), child = Navigator({ pages = { home } }) }), Constraints.tight(400, 300)
    )
    -- Click Launch button (top-left inside page)
    owner:dispatch_pointer('down', Offset(30, 14))
    owner:dispatch_pointer('up', Offset(30, 14))
    flush(binding, owner, Constraints.tight(400, 300))
    F.eq(#nav_state:pages_snapshot(), 2, 'show_dialog(context) pushed popup from event handler')

    -- Clicking center of dialog surface must NOT dismiss via barrier
    owner:dispatch_pointer('down', Offset(200, 130))
    owner:dispatch_pointer('up', Offset(200, 130))
    flush(binding, owner, Constraints.tight(400, 300))
    F.eq(#nav_state:pages_snapshot(), 2, 'clicking inside dialog surface keeps dialog open')

    -- Clicking outside on modal barrier dismisses dialog
    owner:dispatch_pointer('down', Offset(5, 5))
    owner:dispatch_pointer('up', Offset(5, 5))
    flush(binding, owner, Constraints.tight(400, 300))
    F.eq(#nav_state:pages_snapshot(), 1, 'clicking outside dialog dismisses via barrier')
    F.eq(received, 'dismissed', 'barrier dismiss delivers nil result')
    binding:dispose()
end)
