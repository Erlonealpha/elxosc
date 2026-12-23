-- CE-3 unit tests: Collapsible, Dropdown, SegmentedButton, Slider hover
-- indicator/value, Switch/Checkbox/Button zero-idle micro-animations, and
-- settings/player/demo integration.

---@namespace test.controls_enhancement
---@using elxosc
---@using elxosc.material

---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused, param-type-mismatch, missing-fields, generic-constraint-mismatch, call-non-callable

local F = require 'framework'
local mp_stub = require 'mp_stub'
mp_stub.install()

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local text_layout = require 'src.text.text_layout'
local record_canvas = require 'src.backends.record'
local frame_clock_mod = require 'src.scheduler.frame_clock'
local scheduler_mod = require 'src.scheduler.scheduler'
local render_owner = require 'src.render.render_owner'
local transform_box_mod = require 'src.render.transform_box'
local binding_mod = require 'src.widgets.widgets_binding'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local widgets = require 'widgets'
local material = require 'material'
local config_mod = require 'config'
local config_scope_mod = require 'config.src.scope'
local config_settings_mod = require 'config.src.settings'
local player_config_schema = require 'player.src.config_schema'
local settings_panel_mod = require 'player.src.settings_panel'
local demo_mod = require 'demo'

local Offset = geometry.Offset
local Constraints = constraints_mod.Constraints
local RecordCanvas = record_canvas.RecordCanvas
local FrameClock = frame_clock_mod.FrameClock
local Scheduler = scheduler_mod.Scheduler
local RenderOwner = render_owner.RenderOwner
local RenderTransformBox = transform_box_mod.RenderTransformBox
local WidgetsBinding = binding_mod.WidgetsBinding
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State

local Collapsible = widgets.Collapsible
local Container = widgets.Container
local Column = widgets.Column
local Overlay = widgets.Overlay
local OverlayEntry = widgets.OverlayEntry
local SizedBox = widgets.SizedBox
local SingleChildScrollView = widgets.SingleChildScrollView
local Dropdown = material.Dropdown
local DropdownThemeData = material.DropdownThemeData
local SegmentedButton = material.SegmentedButton
local SegmentedButtonThemeData = material.SegmentedButtonThemeData
local Slider = material.Slider
local Switch = material.Switch
local Checkbox = material.Checkbox
local Button = material.Button
local ButtonStyle = material.ButtonStyle
local MaterialTooltip = material.MaterialTooltip
local Theme = material.Theme
local ThemeData = material.ThemeData

local ConfigStore = config_mod.ConfigStore
local ConfigScope = config_scope_mod.ConfigScope
local PlayerSettingsPanel = settings_panel_mod.PlayerSettingsPanel

---@class ControlsTestLayout: TextLayout
---@overload fun(): self
local ControlsTestLayout = std.class.new('ControlsTestLayout', text_layout.TextLayout)
function ControlsTestLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(
    ControlsTestLayout() --[[@as TextLayout]]
)

---@class ControlsManualClock: FrameClock
---@field time    number
---@field pending boolean
---@overload fun(): self
local ManualClock = std.class.new('ControlsManualClock', FrameClock)
function ManualClock:__init()
    self.time = 0
    self.pending = false
end
function ManualClock:now()
    return self.time
end
function ManualClock:request_frame()
    self.pending = true
end
function ManualClock:tick(dt)
    self.time = self.time + dt
    if self.pending then
        self.pending = false
        self:_emit()
    end
end

---@param child Widget
---@return Widget
local function with_overlay(child)
    return Overlay({
        initial_entries = {
            OverlayEntry({
                builder = function ()
                    return child
                end
            })
        }
    })
end

---@param widget     Widget
---@param with_sched boolean?
---@param width      number?
---@param height     number?
---@return RenderOwner, WidgetTree, Scheduler?, ControlsManualClock?
local function mount(widget, with_sched, width, height)
    local clock = with_sched and ManualClock() or nil
    local scheduler = clock and Scheduler(clock) or nil
    local owner = RenderOwner()
    owner:set_viewport(Constraints.tight(width or 800, height or 600))
    local tree = WidgetsBinding
        .ensure_initialized()
        :attach(Theme({ data = ThemeData(), child = widget }), owner, scheduler)
    owner:layout()
    return owner, tree, scheduler, clock
end

---@param scheduler Scheduler
---@param clock     ControlsManualClock
---@param owner     RenderOwner
---@param tree      WidgetTree
---@param steps     integer
---@param step_dt   number?
local function advance_frames(scheduler, clock, owner, tree, steps, step_dt)
    local dt = step_dt or 0.02
    for _ = 1, steps do
        clock:tick(dt)
        tree:flush_build()
        owner:layout()
    end
    local _ = scheduler
end

---@param element    Element?
---@param target_key any
---@return Element?
local function find_by_key(element, target_key)
    if element == nil then
        return nil
    end
    if element.widget and element.widget.key == target_key then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_by_key(child, target_key)
        if found ~= nil then
            return found
        end
    end
    return nil
end

---@param element Element?
---@param klass   std.class
---@return Element?
local function find_by_class(element, klass)
    if element == nil then
        return nil
    end
    if element.widget and std.isinstance(element.widget, klass) then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_by_class(child, klass)
        if found ~= nil then
            return found
        end
    end
    return nil
end

---@param owner   RenderOwner
---@param element Element
---@return Offset
local function center_of(owner, element)
    local ro = element:first_render_object()
    local tf = ro:paint_transform_to(owner.root)
    return Offset(tf.tx + ro.size.width * 0.5, tf.ty + ro.size.height * 0.5)
end

---@param owner RenderOwner
---@param point Offset
local function click_at(owner, point)
    owner:dispatch_pointer('move', point)
    owner:dispatch_pointer('down', point, 'left')
    owner:dispatch_pointer('up', point, 'left')
end

F.section('CE-3: collector identity and option boundaries')

F.test('CE-3 widgets and themes preserve source/collector identity and reject invalid options', function ()
    F.eq(Collapsible, require('src.widgets.collapsible').Collapsible, 'Collapsible collector identity')
    F.eq(Dropdown, require('src.material.dropdown').Dropdown, 'Dropdown collector identity')
    F.eq(
        SegmentedButton, require('src.material.segmented_button').SegmentedButton, 'SegmentedButton collector identity'
    )
    F.eq(DropdownThemeData, require('src.material.theme').DropdownThemeData, 'DropdownThemeData identity')
    F.eq(
        SegmentedButtonThemeData, require('src.material.theme').SegmentedButtonThemeData,
        'SegmentedButtonThemeData identity'
    )

    F.raises(
        function () Collapsible({ expanded = 'yes' }) end, 'Collapsible.expanded', 'Collapsible validates expanded'
    )
    F.raises(
        function () Collapsible({ expanded = true, duration = -1 }) end, 'Collapsible.duration',
        'Collapsible validates duration'
    )
    F.raises(function () Dropdown({ items = 'bad' }) end, 'Dropdown.items', 'Dropdown validates items array')
    F.raises(function () Dropdown({ items = { { value = 1 } } }) end, 'string label', 'Dropdown validates item label')
    F.raises(function () SegmentedButton({ segments = {} }) end, 'non-empty', 'SegmentedButton rejects empty segments')
    F.raises(
        function () Slider({ show_hover_indicator = 'yes' }) end, 'Slider.show_hover_indicator',
        'Slider validates hover bool'
    )
    F.raises(
        function () Slider({ show_hover_value = 1 }) end, 'Slider.show_hover_value', 'Slider validates hover value bool'
    )
end)

F.section('CE-3: Collapsible animated reveal and zero-idle')

F.test('Collapsible animates height reveal and stops scheduler cleanly when settled', function ()
    local Host = std.class.new('CollapsibleHost', StatefulWidget)
    local HostState = std.class.new('CollapsibleHostState', State)
    local host_ref = nil
    function HostState:init_state()
        self.expanded = false
        host_ref = self
    end
    function HostState:build()
        return Column({
            main_axis_size = 'min',
            children = {
                Collapsible({
                    key = 'test-collapsible',
                    expanded = self.expanded,
                    duration = 0.1,
                    estimated_height = 60,
                    child = SizedBox({ key = 'collapsible-child', width = 200, height = 60 })
                })
            }
        })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, tree, scheduler, clock = mount(Host(), true)
    F.eq(find_by_key(tree.root_element, 'collapsible-child'), nil, 'collapsed omits child by default')
    F.eq(scheduler:is_frame_scheduled(), false, 'idle when collapsed')

    host_ref:set_state(function () host_ref.expanded = true end)
    tree:flush_build()
    owner:layout()
    F.eq(scheduler:is_frame_scheduled(), true, 'expanding schedules animation')

    advance_frames(scheduler, clock, owner, tree, 2, 0.03)
    local elem = find_by_key(tree.root_element, 'test-collapsible')
    F.ok(elem.state.progress > 0 and elem.state.progress < 1, 'mid-animation progress between 0 and 1')

    advance_frames(scheduler, clock, owner, tree, 10, 0.02)
    F.eq(elem.state.progress, 1, 'settled at progress 1')
    F.ok(find_by_key(tree.root_element, 'collapsible-child') ~= nil, 'expanded child mounted')
    F.eq(scheduler:is_frame_scheduled(), false, 'zero-idle after expand settles')

    host_ref:set_state(function () host_ref.expanded = false end)
    tree:flush_build()
    owner:layout()
    advance_frames(scheduler, clock, owner, tree, 12, 0.02)
    F.eq(elem.state.progress, 0, 'collapsed settled at progress 0')
    F.eq(find_by_key(tree.root_element, 'collapsible-child'), nil, 'collapsed child unmounted')
    F.eq(scheduler:is_frame_scheduled(), false, 'zero-idle after collapse settles')
    tree:dispose()
end)

F.test('Collapsible without estimated_height animates against real tall Column height without 48px jump', function ()
    local Host = std.class.new('TallCollapsibleHost', StatefulWidget)
    local HostState = std.class.new('TallCollapsibleHostState', State)
    local host_ref = nil
    function HostState:init_state()
        self.expanded = false
        host_ref = self
    end
    function HostState:build()
        return widgets.Align(Container({
                width = 240,
                child = Column({
                    main_axis_size = 'min',
                    cross_alignment = 'stretch',
                    children = {
                        Collapsible({
                            key = 'tall-collapsible',
                            expanded = self.expanded,
                            duration = 0.1,
                            child = Column({
                                main_axis_size = 'min',
                                cross_alignment = 'stretch',
                                children = {
                                    SizedBox({ height = 60 }),
                                    SizedBox({ height = 60 }),
                                    SizedBox({ height = 60 })
                                }
                            })
                        })
                    }
                })
            }), { alignment = Offset(0, 0) })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, tree, scheduler, clock = mount(Host(), true, 400, 600)
    host_ref:set_state(function () host_ref.expanded = true end)
    tree:flush_build()
    owner:layout()
    advance_frames(scheduler, clock, owner, tree, 3, 0.025)

    local elem = find_by_key(tree.root_element, 'tall-collapsible')
    local mid_ro = elem:first_render_object()
    local expected_mid = 180 * elem.state.progress
    F.ok(elem.state.progress > 0.3 and elem.state.progress < 0.99, 'mid-animation progress sampled')
    F.ok(mid_ro.size.height > 60, 'tall child mid-animation height is not capped at 48px fallback')
    F.close(mid_ro.size.height, expected_mid, 'mid-animation height matches real natural height * progress', 1)
    F.close(mid_ro.size.width, 240, 'mid-animation preserves tight parent width constraint', 0.5)

    advance_frames(scheduler, clock, owner, tree, 10, 0.02)
    local settled_ro = find_by_key(tree.root_element, 'tall-collapsible'):first_render_object()
    F.close(settled_ro.size.height, 180, 'settled height reaches full 180px smoothly', 0.5)
    F.eq(scheduler:is_frame_scheduled(), false, 'zero-idle after tall collapsible settles')
    tree:dispose()
end)

F.section('CE-3: Dropdown anchored selection, scroll and Overlay-free fallback')

F.test('Dropdown opens anchored popover, selects item, supports scrolling and falls back without Overlay', function ()
    local selected = 'opt-1'
    local items = {}
    for index = 1, 10 do
        items[index] = {
            value = 'opt-' .. tostring(index),
            label = 'Option ' .. tostring(index),
            description = 'Description ' .. tostring(index),
            enabled = index ~= 2
        }
    end

    local Host = std.class.new('DropdownHost', StatefulWidget)
    local HostState = std.class.new('DropdownHostState', State)
    function HostState:build()
        return with_overlay(Container({
                alignment = Offset(0.2, 0.2),
                child = Dropdown({
                    key = 'test-dropdown',
                    value = selected,
                    items = items,
                    max_menu_height = 150,
                    on_changed = function (val)
                        selected = val
                        self:set_state()
                    end
                })
            }))
    end
    function Host:create_state()
        return HostState()
    end

    local owner, tree, scheduler, clock = mount(Host(), true)
    local trigger = find_by_key(tree.root_element, 'test-dropdown')
    F.ok(trigger ~= nil, 'Dropdown mounted')
    click_at(owner, center_of(owner, trigger))
    tree:flush_build()
    owner:layout()
    advance_frames(scheduler, clock, owner, tree, 10, 0.02)

    local row3 = find_by_key(tree.root_element, 'dropdown-item-3')
    F.ok(row3 ~= nil, 'Dropdown menu rendered items in Overlay')
    F.ok(find_by_class(tree.root_element, SingleChildScrollView) ~= nil, 'long Dropdown wraps list in scroll view')

    -- Disabled item 2 ignores clicks
    local row2 = find_by_key(tree.root_element, 'dropdown-item-2')
    click_at(owner, center_of(owner, row2))
    tree:flush_build()
    F.eq(selected, 'opt-1', 'disabled Dropdown item does not trigger on_changed')

    -- Enabled item 3 selects and closes menu
    click_at(owner, center_of(owner, row3))
    tree:flush_build()
    owner:layout()
    advance_frames(scheduler, clock, owner, tree, 10, 0.02)
    F.eq(selected, 'opt-3', 'enabled Dropdown item commits selection')
    F.eq(scheduler:is_frame_scheduled(), false, 'Dropdown zero-idle after close')
    tree:dispose()

    -- Overlay-free cycle fallback
    local fallback_val = 'first'
    local fb_owner, fb_tree = mount(Container({
            alignment = Offset(0.2, 0.2),
            child = Dropdown({
                key = 'fb-dropdown',
                value = fallback_val,
                items = {
                    { value = 'first', label = 'First' },
                    { value = 'second', label = 'Second', enabled = false },
                    { value = 'third', label = 'Third' }
                },
                on_changed = function (val) fallback_val = val end
            })
        }), false)
    local fb_elem = find_by_key(fb_tree.root_element, 'fb-dropdown')
    click_at(fb_owner, center_of(fb_owner, fb_elem))
    F.eq(fallback_val, 'third', 'Overlay-free Dropdown cycles to next enabled option')
    fb_tree:dispose()
end)

F.section('CE-3: SegmentedButton sliding indicator and zero-idle')

F.test('SegmentedButton switches selection with sliding indicator animation and stops idle', function ()
    local Host = std.class.new('SegHost', StatefulWidget)
    local HostState = std.class.new('SegHostState', State)
    local host_ref = nil
    function HostState:init_state()
        self.value = 'a'
        host_ref = self
    end
    function HostState:build()
        return Container({
            alignment = Offset(0.5, 0.5),
            child = SegmentedButton({
                key = 'test-seg',
                value = self.value,
                width = 180,
                animation_duration = 0.1,
                segments = {
                    { value = 'a', label = 'Alpha' },
                    { value = 'b', label = 'Beta' },
                    { value = 'c', label = 'Gamma', enabled = false }
                },
                on_changed = function (val)
                    self:set_state(function () self.value = val end)
                end
            })
        })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, tree, scheduler, clock = mount(Host(), true)
    local seg = find_by_key(tree.root_element, 'test-seg')
    local seg_ro = seg:first_render_object()
    local tf = seg_ro:paint_transform_to(owner.root)

    -- Click disabled 3rd segment (right third)
    click_at(owner, Offset(tf.tx + 150, tf.ty + seg_ro.size.height * 0.5))
    F.eq(host_ref.value, 'a', 'disabled segment ignores click')

    -- Click 2nd segment (middle third)
    click_at(owner, Offset(tf.tx + 90, tf.ty + seg_ro.size.height * 0.5))
    tree:flush_build()
    owner:layout()
    F.eq(host_ref.value, 'b', 'clicking enabled segment updates value')
    F.eq(scheduler:is_frame_scheduled(), true, 'indicator slide schedules animation')

    advance_frames(scheduler, clock, owner, tree, 2, 0.03)
    F.ok(seg.state.indicator_pos > 1 and seg.state.indicator_pos < 2, 'indicator animates smoothly between 1 and 2')

    advance_frames(scheduler, clock, owner, tree, 10, 0.02)
    F.eq(seg.state.indicator_pos, 2, 'indicator settles at target index')
    F.eq(scheduler:is_frame_scheduled(), false, 'SegmentedButton zero-idle when settled')

    local canvas = RecordCanvas()
    owner:paint(canvas)
    F.ok(canvas:count('draw_rrect') >= 3, 'SegmentedButton paints track, border, and sliding indicator')
    tree:dispose()
end)

F.section('CE-3: Slider hover indicator and live hover value preview')

F.test('Slider paints track hover indicator and formatted live hover value pill', function ()
    local owner, tree = mount(Slider({
            key = 'hover-slider',
            value = 25,
            min = 0,
            max = 100,
            show_hover_indicator = true,
            show_hover_value = true,
            value_formatter = function (val)
                return string.format('%d%%', math.floor(val + 0.5))
            end,
            on_changed = function () end
        }), false, 240, 48)
    local slider_ro = owner.root
    F.eq(slider_ro.thumb_radius, 5.25, 'polished default thumb radius')
    F.eq(slider_ro.overlay_radius, 9.5, 'polished default overlay radius')

    local idle_canvas = RecordCanvas()
    slider_ro:mark_needs_paint()
    owner:paint(idle_canvas)
    F.eq(idle_canvas:count('draw_text'), 0, 'no hover value text painted when idle')

    -- Hover at 75% of track (track is [20, 220], so x = 170)
    owner:dispatch_pointer('move', Offset(170, 24))
    F.close(slider_ro.hover_fraction, 0.75, 'hover_fraction tracks pointer position along track')
    local hover_canvas = RecordCanvas()
    owner:paint(hover_canvas)
    F.eq(hover_canvas:count('draw_text'), 1, 'hover value badge draws formatted text')
    F.eq(
        hover_canvas:count('draw_rrect'), 4,
        'inactive, active, hover pill, thumb (no tick dots or overlay away from thumb)'
    )
    F.eq(hover_canvas:count('draw_path'), 1, 'hover indicator paints single inverted triangle above track')
    -- Moving pointer onto the thumb itself activates thumb hover overlay
    local thumb_pt = Offset(70, 24)
    owner:dispatch_pointer('move', thumb_pt)
    local thumb_canvas = RecordCanvas()
    owner:mark_needs_paint()
    owner:paint(thumb_canvas)
    F.eq(thumb_canvas:count('draw_rrect'), 5, 'hovering thumb adds thumb overlay circle')
    F.eq(thumb_canvas:count('draw_path'), 1, 'hovering thumb still paints inverted triangle indicator')
    -- Hit-test is converged to track band rather than full 48px layout height
    F.eq(slider_ro:__hit_test_bounds(Offset(120, 1)), false, 'far top of 48px box does not hit track')
    F.eq(slider_ro:__hit_test_bounds(Offset(120, 24)), true, 'track center hits')
    -- Debug layout bounds overlay paints bounding rect + leaf centerline when enabled
    owner:set_debug_paint_bounds(true)
    local debug_canvas = RecordCanvas()
    owner:paint(debug_canvas)
    F.ok(debug_canvas:count('draw_rect') >= 1, 'debug_paint_bounds draws layout bounding rect')
    F.ok(debug_canvas:count('draw_line') >= 1, 'debug_paint_bounds draws leaf centerline')
    owner:set_debug_paint_bounds(false)

    owner:dispatch_pointer('move', Offset(-10, -10))
    F.eq(slider_ro.hover_fraction, nil, 'pointer leave clears hover_fraction')
    tree:dispose()

    -- Discrete slider snaps hover indicator/value to divisions by default and preserves continuous opt-out
    local seen_snapped = nil
    local snap_owner, snap_tree = mount(Slider({
            value = 0,
            min = 0,
            max = 100,
            divisions = 4,
            show_hover_indicator = true,
            show_hover_value = true,
            value_formatter = function (val)
                seen_snapped = val
                return tostring(val)
            end,
            on_changed = function () end
        }), false, 240, 48)
    -- Track is [20, 220]; x = 90 -> fraction 0.35 -> snaps to 0.25 (value 25)
    snap_owner:dispatch_pointer('move', Offset(90, 24))
    snap_owner:paint(RecordCanvas())
    F.close(seen_snapped, 25, 'discrete slider snaps hover value to nearest division by default')
    snap_tree:dispose()

    local seen_continuous = nil
    local cont_owner, cont_tree = mount(Slider({
            value = 0,
            min = 0,
            max = 100,
            divisions = 4,
            snap_hover_to_divisions = false,
            show_hover_indicator = true,
            show_hover_value = true,
            value_formatter = function (val)
                seen_continuous = val
                return tostring(val)
            end,
            on_changed = function () end
        }), false, 240, 48)
    cont_owner:dispatch_pointer('move', Offset(90, 24))
    cont_owner:paint(RecordCanvas())
    F.close(seen_continuous, 35, 'snap_hover_to_divisions = false preserves continuous hover value')
    cont_tree:dispose()
end)

F.section('CE-3: Switch, Checkbox and ButtonBase zero-idle micro-animations')

F.test('Switch, Checkbox and ButtonBase animate transitions and settle with zero idle frames', function ()
    local Host = std.class.new('AnimControlsHost', StatefulWidget)
    local HostState = std.class.new('AnimControlsHostState', State)
    local host_ref = nil
    function HostState:init_state()
        self.sw = false
        self.cb = false
        host_ref = self
    end
    function HostState:build()
        return Column({
            main_axis_size = 'min',
            spacing = 12,
            children = {
                Switch({ key = 'anim-switch', value = self.sw, on_changed = function (v) self.sw = v end }),
                Checkbox({ key = 'anim-checkbox', value = self.cb, on_changed = function (v) self.cb = v end }),
                Button({
                    key = 'anim-button',
                    label = 'Hover Me',
                    style = ButtonStyle({ hover_scale = 1.15 }),
                    on_click = function () end
                })
            }
        })
    end
    function Host:create_state()
        return HostState()
    end

    local owner, tree, scheduler, clock = mount(Host(), true)
    F.eq(scheduler:is_frame_scheduled(), false, 'idle at mount')

    local sw_elem = find_by_key(tree.root_element, 'anim-switch')
    local cb_elem = find_by_key(tree.root_element, 'anim-checkbox')
    local btn_elem = find_by_key(tree.root_element, 'anim-button')

    host_ref:set_state(function ()
        host_ref.sw = true
        host_ref.cb = true
    end)
    tree:flush_build()
    owner:layout()
    F.eq(scheduler:is_frame_scheduled(), true, 'Switch and Checkbox value change schedules animation')

    advance_frames(scheduler, clock, owner, tree, 2, 0.03)
    F.ok(sw_elem.state.position > 0 and sw_elem.state.position < 1, 'Switch thumb slides smoothly')
    F.ok(cb_elem.state.fill_progress > 0 and cb_elem.state.fill_progress < 1, 'Checkbox fill animates smoothly')

    advance_frames(scheduler, clock, owner, tree, 15, 0.02)
    F.eq(sw_elem.state.position, 1, 'Switch settled at 1')
    F.eq(cb_elem.state.fill_progress, 1, 'Checkbox settled at 1')
    F.eq(scheduler:is_frame_scheduled(), false, 'Switch and Checkbox zero-idle when settled')

    -- Button hover micro-animation
    local btn_center = center_of(owner, btn_elem)
    owner:dispatch_pointer('move', btn_center)
    F.eq(scheduler:is_frame_scheduled(), true, 'Button hover schedules micro-animation')
    advance_frames(scheduler, clock, owner, tree, 10, 0.02)
    local btn_ro = btn_elem:first_render_object()
    local tf_box = btn_ro:children()[1]
    F.ok(std.isinstance(tf_box, RenderTransformBox), 'Button transform box mounted')
    F.close(tf_box.scale.width, 1.15, 'Button hover scale settled at 1.15')
    F.eq(scheduler:is_frame_scheduled(), false, 'Button zero-idle after hover settles')

    tree:dispose()
end)

F.section('CE-3: settings, player settings panel and demo integration')

F.test(
    'config settings uses SegmentedButton for short enums, Dropdown for long enums and Tooltip for descriptions',
    function ()
        local store = ConfigStore()
        store.registry:register_many({
            {
                key = 'ext.test.short_enum',
                type = 'enum',
                choices = { 'auto', 'yes', 'no' },
                default = 'auto',
                meta = {
                    label = 'Short Mode',
                    description = 'Short three-way mode selector.',
                    choice_labels = { auto = 'Auto', yes = 'Always', no = 'Never' }
                }
            },
            {
                key = 'ext.test.uneven_enum',
                type = 'enum',
                choices = { 'a', 'b', 'c' },
                default = 'a',
                access = 'public',
                meta = { choice_labels = { b = 'Very wide label' } }
            },
            {
                key = 'ext.test.long_enum',
                type = 'enum',
                choices = { 'gap', 'bar', 'single-bar', 'triangle' },
                default = 'gap',
                meta = {
                    label = 'Marker Style',
                    description = 'Detailed marker style selector.',
                    choice_labels = { gap = 'Gap', bar = 'Bar', ['single-bar'] = 'Single Bar', triangle = 'Triangle' },
                    choice_descriptions = { gap = 'Clean gap divider', bar = 'Full vertical bar' }
                }
            },
            {
                key = 'ext.test.ratio',
                type = 'number',
                default = 1.0,
                min = 0.5,
                max = 2.0,
                step = 0.25,
                meta = { label = 'Ratio', description = 'Bounded ratio', unit = 'x' }
            }
        })

        local owner, tree = mount(with_overlay(ConfigScope({
                    store = store,
                    child = SizedBox({
                        width = 620,
                        child = config_settings_mod.build_settings_sections(store)
                    })
                })), false)

        local short_ctrl = find_by_key(tree.root_element, 'cfg-ctrl-ext.test.short_enum')
        local uneven = find_by_key(tree.root_element, 'cfg-ctrl-ext.test.uneven_enum')
        F.ok(uneven and std.isinstance(uneven.widget, Dropdown), 'one wide label exceeds the equal-cell budget')
        local long_ctrl = find_by_key(tree.root_element, 'cfg-ctrl-ext.test.long_enum')
        local slider_ctrl = find_by_key(tree.root_element, 'cfg-ctrl-ext.test.ratio')
        F.ok(
            short_ctrl ~= nil and std.isinstance(short_ctrl.widget, SegmentedButton), 'short enum uses SegmentedButton'
        )
        F.ok(
            long_ctrl ~= nil and std.isinstance(long_ctrl.widget, Dropdown), 'long enum with descriptions uses Dropdown'
        )
        F.ok(slider_ctrl ~= nil and slider_ctrl.widget.show_hover_value == true, 'settings Slider enables hover value')
        F.ok(
            find_by_class(tree.root_element, MaterialTooltip) ~= nil,
            'settings row attaches MaterialTooltip for description'
        )

        -- Click Dropdown to open and select 4th option ('triangle')
        click_at(owner, center_of(owner, long_ctrl))
        tree:flush_build()
        owner:layout()
        local item4 = find_by_key(tree.root_element, 'dropdown-item-4')
        F.ok(item4 ~= nil, 'settings Dropdown opens in Overlay')
        click_at(owner, center_of(owner, item4))
        tree:flush_build()
        F.eq(store:get('ext.test.long_enum'), 'triangle', 'settings Dropdown updates ConfigStore')
        tree:dispose()
    end
)

F.test(
    'PlayerSettingsPanel uses generic Collapsible for sidebar and content sections, and Demo mounts CE-3 showcase',
    function ()
        local store = ConfigStore()
        player_config_schema.register_defaults(store.registry)

        local owner, tree = mount(with_overlay(ConfigScope({
                    store = store,
                    child = PlayerSettingsPanel({
                        store = store,
                        initial_category = 'layout'
                    })
                })), false, 1024, 720)

        local nav_collapsible = find_by_key(tree.root_element, 'player-settings-group-children-interface')
        F.ok(
            nav_collapsible ~= nil and std.isinstance(nav_collapsible.widget, Collapsible),
            'sidebar uses generic Collapsible'
        )
        local content_body = find_by_key(tree.root_element, 'player-settings-group-body-Layout & Window')
        F.ok(
            content_body ~= nil and std.isinstance(content_body.widget, Collapsible),
            'content section uses generic Collapsible'
        )
        tree:dispose()

        -- Demo StandardControlsShowcase mounts all CE-3 widgets and paints cleanly
        local demo_owner, demo_tree = mount(
            with_overlay(demo_mod.StandardControlsShowcase({ on_back = function () end })), false, 960, 760
        )
        F.ok(find_by_key(demo_tree.root_element, 'demo-controls-textfield') ~= nil, 'Demo mounts TextField')
        F.ok(find_by_key(demo_tree.root_element, 'demo-controls-dropdown') ~= nil, 'Demo mounts Dropdown')
        F.ok(find_by_key(demo_tree.root_element, 'demo-controls-popover') ~= nil, 'Demo mounts Popover')
        F.ok(find_by_key(demo_tree.root_element, 'demo-controls-segmented') ~= nil, 'Demo mounts SegmentedButton')
        F.ok(find_by_key(demo_tree.root_element, 'demo-controls-slider') ~= nil, 'Demo mounts polished Slider')
        F.ok(find_by_key(demo_tree.root_element, 'demo-controls-collapsible') ~= nil, 'Demo mounts Collapsible')
        local demo_canvas = RecordCanvas()
        demo_owner:paint(demo_canvas)
        F.ok(
            demo_canvas:count('draw_rrect') > 0 and demo_canvas:count('draw_text') > 0,
            'Demo CE-3 showcase paints cleanly'
        )
        demo_tree:dispose()
    end
)
