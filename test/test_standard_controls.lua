-- Standalone controls extracted from the player, without a player/host scope.
---@namespace test.standardcontrols
---@using elxosc
---@diagnostic disable: undefined-field, inject-field, need-check-nil

local F = require 'framework'
local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local text_layout = require 'src.text.text_layout'
local TextStyle = require('src.text.text_style').TextStyle
local Color = require('src.foundation.color').Color
local Constraints = require('src.layout.constraints').Constraints
local RenderOwner = require('src.render.render_owner').RenderOwner
local WidgetBinding = require('src.widgets.binding').WidgetBinding
local RecordCanvas = require('src.backends.record').RecordCanvas
local basic = require 'material'
local Tooltip = require('src.widgets.tooltip').Tooltip
local LinearProgressIndicator = require('src.material.progress_indicator').LinearProgressIndicator
local Slider = require('src.material.slider').Slider
local HoverText = require('src.widgets.hover_text').HoverText
local Offset = geometry.Offset
local FrameClock = require('src.scheduler.frame_clock').FrameClock

---@class ControlClock: FrameClock
---@field time number
---@overload fun(): self
local ControlClock = std.class.new('ControlClock', FrameClock)
function ControlClock:__init()
    FrameClock.__init(self)
    self.time = 0
end
function ControlClock:now()
    return self.time
end
function ControlClock:request_frame() end
function ControlClock:tick(time)
    self.time = time
    self:_emit(time)
end

---@class ControlTextLayout: TextLayout
---@field calls integer
---@overload fun(): self
local ControlTextLayout = std.class.new('ControlTextLayout', text_layout.TextLayout)
function ControlTextLayout:__init()
    self.calls = 0
end
function ControlTextLayout:line_width(line, style)
    self.calls = self.calls + 1
    return #line * style.font_size * 0.5
end

local function mount(widget, constraints)
    local owner = RenderOwner()
    local tree = WidgetBinding.ensure_initialized():attach(widget, owner)
    owner:set_viewport(constraints or Constraints.tight(200, 20))
    owner:layout()
    owner:paint(RecordCanvas())
    return owner, tree
end

local function label_draw(owner, label)
    owner:layout()
    local canvas = RecordCanvas()
    owner:paint(canvas)
    for _, op in ipairs(canvas.ops) do
        if op.name == 'draw_text' and op[1].text == label then
            return op, canvas
        end
    end
    return nil, canvas
end

F.section('standard controls')

F.test('standard aggregates and player adapters share the owning classes', function ()
    local widgets = require 'src.widgets'
    for name, class in pairs({
        Tooltip = Tooltip,
        LinearProgressIndicator = LinearProgressIndicator,
        Slider = Slider,
        HoverText = HoverText
    }) do
        F.eq(basic[name], class, 'material identity: ' .. name)
    end
    F.eq(widgets.Tooltip, Tooltip, 'base tooltip identity')
    F.eq(widgets.HoverText, HoverText, 'base hover text identity')
    local Timeline = require('player.src.timeline').Timeline
    F.eq(require('player').Timeline, Timeline, 'player timeline aggregate identity')
    F.ok(std.isinstance(Timeline(), Slider), 'timeline specializes the slider widget')
    F.eq(widgets.ProgressBar, nil, 'mixed progress/seek API removed')
    F.ok(not std.isinstance(Slider(), Timeline), 'standard slider is independent of timeline')
    F.eq(require('player.src.text_controls').PlayerHoverText, HoverText, 'text alias')
    local options = { text = 'tip' }
    local player_tip = require('player.src.tooltip').PlayerTooltip(options)
    F.ok(std.isinstance(player_tip, Tooltip), 'player inherits standard tooltip lifecycle')
    F.eq(options.style, nil, 'player default does not modify caller options')
    F.eq(player_tip.style.font_size, 18, 'player visual default is preserved')
    F.eq(Tooltip(options).style.font_size, 16, 'standard visual default is independent')
end)

F.test('tooltip centers on child size, reuses text layout and passes clicks through', function ()
    local measurer = ControlTextLayout()
    text_layout.set_default(measurer)
    local clicks, leaves, points = 0, 0, 0
    local owner, tree = mount(Tooltip({
            text = 'hint',
            child = basic.GestureDetector(basic.CustomPaint({ preferred_size = geometry.Size(80, 20) }), {
                on_tap = function () clicks = clicks + 1 end
            }),
            on_hover_point = function () points = points + 1 end,
            on_hover_leave = function () leaves = leaves + 1 end
        }), Constraints.loose(200, 100))
    F.eq(owner.root.size, geometry.Size(80, 20), 'tooltip preserves intrinsic child size')
    local snapshot = owner:region_snapshot()
    owner:dispatch_pointer('move', Offset(20, 10))
    local draw = label_draw(owner, 'hint')
    F.eq(draw[2].x, 40, 'default anchor centers on actual child width')
    local calls = measurer.calls
    owner:dispatch_pointer('move', Offset(40, 10))
    label_draw(owner, 'hint')
    local next_calls = measurer.calls
    F.eq(next_calls, calls, 'pointer motion reuses the measured paragraph')
    F.eq(owner:region_snapshot(), snapshot, 'hover reuses the input snapshot')
    F.ok(not owner:needs_layout() and not tree.build_owner:has_dirty(), 'hover only invalidates paint')
    owner:dispatch_pointer('down', Offset(40, 10), 'left')
    owner:dispatch_pointer('up', Offset(40, 10), 'left')
    F.eq(clicks, 1, 'child retains click handling')
    F.ok(points >= 2, 'preview hook works without pointer-following text')
    tree:dispose()
    tree:dispose()
    F.eq(leaves, 1, 'hover resource released once on disposal')
end)

F.test('tooltip on_hover_leave runs after finalize when unmounted while hovered', function ()
    text_layout.set_default(ControlTextLayout())
    local StatefulWidget = require('src.widgets.framework').StatefulWidget
    local State = require('src.widgets.state').State
    local leaves = 0
    ---@type HoverLeaveHostState?
    local host_state

    ---@class HoverLeaveHostState: State
    ---@field show_tip    boolean
    ---@field leave_count integer
    ---@overload fun(): self
    local HoverLeaveHostState = std.class.new('HoverLeaveHostState', State)
    function HoverLeaveHostState:init_state()
        self.show_tip = true
        self.leave_count = 0
        host_state = self
    end
    function HoverLeaveHostState:build()
        if not self.show_tip then
            return basic.SizedBox({ width = 80, height = 20 })
        end
        return Tooltip({
            text = 'hint',
            child = basic.SizedBox({ width = 80, height = 20 }),
            on_hover_leave = function ()
                leaves = leaves + 1
                if self:is_mounted() then
                    self:set_state(function ()
                        self.leave_count = self.leave_count + 1
                    end)
                end
            end
        })
    end

    ---@class HoverLeaveHost: StatefulWidget
    ---@overload fun(): self
    local HoverLeaveHost = std.class.new('HoverLeaveHost', StatefulWidget)
    function HoverLeaveHost:create_state()
        return HoverLeaveHostState()
    end

    local owner, tree = mount(HoverLeaveHost(), Constraints.loose(200, 100))
    owner:dispatch_pointer('move', Offset(20, 10))
    F.ok(label_draw(owner, 'hint') ~= nil, 'tooltip is hovered before unmount')

    host_state:set_state(function ()
        host_state.show_tip = false
    end)
    tree:flush_build()
    F.eq(leaves, 1, 'on_hover_leave runs after tooltip unmount finalize')
    F.eq(host_state.leave_count, 1, 'surviving parent can call set_state inside on_hover_leave')

    host_state:set_state(function ()
        host_state.show_tip = true
    end)
    tree:flush_build()
    owner:layout()
    owner:dispatch_pointer('move', Offset(20, 10))
    tree:set_root_widget(basic.SizedBox({ width = 80, height = 20 }))
    F.eq(leaves, 2, 'set_root_widget drains deferred on_hover_leave callbacks')
    tree:dispose()
end)

F.test('tooltip fits bounded labels, flips below a top edge and preserves disabled feedback', function ()
    text_layout.set_default(ControlTextLayout())
    local owner, tree = mount(Tooltip({
            text = 'active',
            disabled_text = 'disabled label',
            enabled = false,
            follow_pointer = true,
            bounds_width = 80,
            bounds_height = 100,
            anchor_width = 80,
            anchor_height = 20,
            margin = 10,
            style = TextStyle({ font_size = 16, wrap = false })
        }), Constraints.tight(80, 20))
    owner:dispatch_pointer('move', Offset(79, 10))
    local draw, canvas = label_draw(owner, 'disabled label')
    F.eq(draw[2].x, 40, 'wide label stays centered inside margins')
    F.eq(draw[2].y, 20, 'top edge flips label below the child')
    F.eq(draw[3].anchor, 'top_center', 'flipped anchor')
    F.eq(canvas:count('clip_rect'), 1, 'overwide label is clipped to available width')
    F.ok(not owner:dispatch_pointer('down', Offset(20, 10), 'left'), 'tooltip claims no click')
    owner:dispatch_pointer('move', Offset(90, 10))
    F.eq(label_draw(owner, 'disabled label'), nil, 'leave removes label')
    tree:dispose()
    F.raises(function () Tooltip({ bounds_width = math.huge }) end, 'finite', 'finite bounds')
    F.raises(function () Tooltip({ margin = -1 }) end, 'non-negative', 'non-negative margin')
end)

F.test('generic tooltip accepts a policy and cancels previews without changing input', function ()
    text_layout.set_default(ControlTextLayout())
    local enabled = true
    local requests, leaves, clicks = 0, 0, 0
    local owner, tree = mount(Tooltip({
            text = 'policy',
            hover_enabled = function (context)
                F.ok(context:is_active(), 'policy receives an active non-listening context')
                return enabled
            end,
            on_hover_point = function ()
                requests = requests + 1
            end,
            on_hover_leave = function ()
                leaves = leaves + 1
            end,
            child = basic.GestureDetector(require('src.widgets.sized_box').SizedBox({ width = 200, height = 20 }), {
                on_tap = function ()
                    clicks = clicks + 1
                end
            })
        }))
    owner:dispatch_pointer('move', Offset(100, 10))
    F.eq(requests, 1, 'visible hover requests a preview')
    owner:dispatch_pointer('down', Offset(100, 10), 'left')
    local state = tree.root_element.state
    enabled = false
    state:refresh_hover_visibility()
    state:refresh_hover_visibility()
    F.eq(leaves, 1, 'policy change clears the active preview once')
    owner:dispatch_pointer('move', Offset(120, 10))
    F.eq(requests, 1, 'disabled policy suppresses new previews')
    F.ok(owner:has_pointer_capture(), 'child capture remains active')
    owner:dispatch_pointer('up', Offset(120, 10), 'left')
    F.eq(clicks, 1, 'policy does not consume the child click')
    enabled = true
    state:refresh_hover_visibility()
    owner:dispatch_pointer('move', Offset(100, 10))
    F.eq(requests, 2, 'visible policy resumes on real pointer movement')
    tree:dispose()
    F.eq(leaves, 2, 'resumed preview releases on disposal')
    F.raises(function ()
        ---@diagnostic disable-next-line: param-type-mismatch
        Tooltip({ hover_enabled = true })
    end, 'must be a function', 'policy callback validated')
end)

F.test('fixed tooltip resumes on movement inside the same hitbox after policy suppression', function ()
    text_layout.set_default(ControlTextLayout())
    local enabled = true
    local owner, tree = mount(Tooltip({
            text = 'fixed',
            hover_enabled = function ()
                return enabled
            end
        }))
    owner:dispatch_pointer('move', Offset(100, 10))
    F.ok(label_draw(owner, 'fixed') ~= nil, 'fixed label initially appears')
    local state = tree.root_element.state
    enabled = false
    state:refresh_hover_visibility()
    F.eq(label_draw(owner, 'fixed'), nil, 'suppression removes the label')
    enabled = true
    state:refresh_hover_visibility()
    F.eq(label_draw(owner, 'fixed'), nil, 'policy change does not synthesize hover')
    owner:dispatch_pointer('move', Offset(101, 10))
    F.ok(label_draw(owner, 'fixed') ~= nil, 'same-hitbox movement restores the fixed label')
    F.ok(not owner:needs_layout() and not tree.build_owner:has_dirty(), 'recovery remains paint-only')
    tree:dispose()
end)

F.test('slider separates start, change and end callbacks and quantizes numeric selection', function ()
    local changes = {}
    local options = {
        min = 10,
        max = 110,
        value = 35,
        divisions = 4,
        track_inset = 0,
        on_changed = function (value) changes[#changes + 1] = { value, 'change' } end,
        on_change_start = function (value) changes[#changes + 1] = { value, 'start' } end,
        on_change_end = function (value) changes[#changes + 1] = { value, 'end' } end
    }
    local slider = Slider(options)
    F.eq(options.thumb_radius, nil, 'slider defaults do not mutate options')
    local owner, tree = mount(slider)
    owner:dispatch_pointer('down', Offset(110, 10), 'left')
    owner:dispatch_pointer('move', Offset(111, 10))
    owner:dispatch_pointer('move', Offset(155, 10))
    owner:dispatch_pointer('up', Offset(500, 10), 'left')
    F.eq(changes[1][1], 35, 'start reports previous controlled value')
    F.eq(changes[1][2], 'start', 'start precedes change')
    F.eq(changes[2][1], 60, 'tap maps to the numeric range')
    F.eq(changes[3][1], 85, 'drag maps to the next division')
    F.eq(changes[4][1], 85, 'outside release retains last captured value')
    F.eq(changes[4][2], 'end', 'end has its own callback')
    F.eq(#changes, 4, 'duplicate division emits no change')
    F.eq(slider.value, 35, 'displayed value remains controlled')
    owner:dispatch_pointer('down', Offset(199, 10), 'left')
    owner:dispatch_pointer('cancel', nil)
    F.eq(changes[#changes][1], 110, 'cancel reports final drag value')
    F.eq(changes[#changes][2], 'end', 'cancel completes interaction like Flutter')
    tree:dispose()
end)

F.test('slider updates reuse render identity and disabled/empty ranges have no input', function ()
    local callback = function () end
    local owner, tree = mount(Slider({ value = 0.1, on_changed = callback }))
    local render = owner.root
    tree:set_root_widget(Slider({ value = 0.7, on_changed = callback }))
    tree:flush_build()
    F.eq(owner.root, render, 'persistent render target')
    F.ok(owner:needs_paint() and not owner:needs_layout(), 'controlled value is paint-only')
    F.close(render.value, 0.7, 'new controlled value painted')
    tree:set_root_widget(Slider({ value = 0.7 }))
    tree:flush_build()
    F.eq(#owner:pointer_regions(), 0, 'missing on_changed disables slider')
    F.ok(not owner:dispatch_pointer('down', Offset(20, 10), 'left'), 'disabled slider rejects drag')
    tree:set_root_widget(Slider({ value = 1, min = 1, max = 1, on_changed = callback }))
    tree:flush_build()
    F.eq(#owner:pointer_regions(), 0, 'equal bounds disable slider')
    tree:dispose()
    for _, invalid in ipairs({
        { min = 2, max = 1 },
        { value = 2 },
        { value = 0 / 0 },
        { max = math.huge },
        { divisions = 0 },
        { divisions = 1.5 },
        { secondary_track_value = 2 },
        { min = -1e308, max = 1e308 }
    }) do
        F.raises(function () Slider(invalid) end, 'Slider.', 'invalid numeric boundary rejected')
    end
end)

F.test('slider geometry uses track padding and paints thumb, secondary track and disabled colors', function ()
    local owner, tree = mount(Slider({
            value = 0.25,
            secondary_track_value = 0.6,
            on_changed = function () end
        }), Constraints.tight(200, 48))
    F.eq(owner.root:track_rect(), geometry.Rect(20, 22, 180, 26), 'padded track geometry')
    local canvas = RecordCanvas()
    owner.root:mark_needs_paint()
    owner:paint(canvas)
    F.eq(canvas:count('draw_rrect'), 4, 'track, secondary track, active track and thumb')
    owner:dispatch_pointer('move', Offset(60, 24))
    canvas = RecordCanvas()
    owner:paint(canvas)
    F.eq(canvas:count('draw_rrect'), 5, 'overlay is separate from thumb (no tick rrect)')
    F.eq(canvas:count('draw_path'), 1, 'hover indicator draws inverted triangle path above track')
    tree:dispose()
    local disabled_owner, disabled_tree = mount(Slider({ value = 0.25 }), Constraints.tight(200, 48))
    local disabled_canvas = RecordCanvas()
    disabled_owner.root:mark_needs_paint()
    disabled_owner:paint(disabled_canvas)
    F.eq(
        disabled_canvas.ops[1][3].color, disabled_owner.root.disabled_inactive_color,
        'disabled track has explicit styling'
    )
    disabled_tree:dispose()
    local loose_owner, loose_tree = mount(Slider(), Constraints())
    F.eq(loose_owner.root.size, geometry.Size(184, 48), 'unbounded slider uses finite preferred size')
    loose_tree:dispose()
end)

F.test('disabling or removing an active slider completes its interaction exactly once', function ()
    local endings = {}
    local owner, tree = mount(Slider({
            value = 0.25,
            track_inset = 0,
            on_changed = function () end,
            on_change_end = function (value) endings[#endings + 1] = value end
        }))
    owner:dispatch_pointer('down', Offset(100, 10), 'left')
    tree:set_root_widget(Slider({ value = 0.25 }))
    tree:flush_build()
    F.eq(#endings, 1, 'callback removal completes old interaction')
    F.eq(endings[1], 0.5, 'completion retains drag value')
    tree:dispose()
    F.eq(#endings, 1, 'dispose does not duplicate completion')
end)

F.test('controlled slider suppresses redundant values while retaining each distinct drag proposal', function ()
    local changes = {}
    local owner, tree = mount(Slider({
            value = 0,
            track_inset = 0,
            on_changed = function (value) changes[#changes + 1] = value end
        }))
    owner:dispatch_pointer('down', Offset(100, 10), 'left')
    owner:dispatch_pointer('move', Offset(0, 10))
    owner:dispatch_pointer('move', Offset(100, 10))
    F.eq(#changes, 2, 'returning to controlled value resets duplicate suppression')
    F.eq(changes[2], 0.5, 'distinct proposal can repeat after a different value')
    owner:dispatch_pointer('cancel')
    tree:dispose()
end)

F.test('linear progress is read-only, clamps finite values and has no thumb or seek API', function ()
    local owner, tree = mount(LinearProgressIndicator({ value = 0.25 }), Constraints.tight(200, 4))
    local canvas = RecordCanvas()
    owner.root:mark_needs_paint()
    owner:paint(canvas)
    F.eq(canvas:count('draw_rrect'), 2, 'only track and completed segment')
    F.eq(canvas.ops[2][1]:width(), 50, 'determinate fill width')
    F.eq(#owner:pointer_regions(), 0, 'progress never claims pointer input')
    F.eq(owner.root.on_seek, nil, 'progress has no seek callback')
    local identity = owner.root
    tree:set_root_widget(LinearProgressIndicator({ value = 2 }))
    tree:flush_build()
    F.eq(owner.root, identity, 'progress render identity preserved')
    F.eq(owner.root.value, 1, 'progress clamps above one')
    F.ok(owner:needs_paint() and not owner:needs_layout(), 'progress value is paint-only')
    tree:set_root_widget(LinearProgressIndicator({ value = -1 }))
    tree:flush_build()
    F.eq(owner.root.value, 0, 'progress clamps below zero')
    tree:dispose()
    F.raises(function () LinearProgressIndicator({ value = 0 / 0 }) end, 'finite', 'invalid value rejected')
    F.raises(function () LinearProgressIndicator({ min_height = 0 }) end, 'invalid', 'invalid height rejected')
end)

F.test('indeterminate progress uses owned ticker without rebuilds and releases it on mode/dispose', function ()
    local Scheduler = require('src.scheduler.scheduler').Scheduler
    local clock = ControlClock()
    local scheduler = Scheduler(clock)
    local owner = RenderOwner()
    local tree = WidgetBinding.ensure_initialized():attach(LinearProgressIndicator(), owner, scheduler)
    owner:set_viewport(Constraints.tight(200, 4))
    owner:layout()
    owner:paint(RecordCanvas())
    local state = tree.root_element.state --[[@as material.LinearProgressIndicatorState]]
    F.ok(state._ticker:is_active(), 'indeterminate ticker starts')
    clock:tick(0)
    clock:tick(0.5)
    F.ok(owner.root.phase > 0, 'frame clock advances activity')
    F.ok(
        owner:needs_paint() and not owner:needs_layout() and not tree.build_owner:has_dirty(),
        'animation updates paint without rebuild/layout'
    )
    tree:set_root_widget(LinearProgressIndicator({ value = 0.3 }))
    tree:flush_build()
    F.ok(not state._ticker:is_active(), 'determinate mode stops ticker')
    tree:set_root_widget(LinearProgressIndicator())
    tree:flush_build()
    F.ok(state._ticker:is_active(), 'returning to indeterminate restarts ticker')
    tree:dispose()
    F.ok(not state._ticker:is_active(), 'dispose releases ticker')
end)

F.test('standalone HoverText retains paint-only hover and click behavior', function ()
    text_layout.set_default(ControlTextLayout())
    local clicks = 0
    local owner, tree = mount(HoverText({
            text = 'action',
            on_tap = function () clicks = clicks + 1 end,
            hover_color = Color.rgba255(0, 255, 0),
            hover_shadow_radius = 2
        }))
    owner:dispatch_pointer('move', Offset(100, 10))
    F.ok(not owner:needs_layout() and not tree.build_owner:has_dirty(), 'text hover is paint-only')
    owner:dispatch_pointer('down', Offset(100, 10), 'left')
    owner:dispatch_pointer('up', Offset(100, 10), 'left')
    F.eq(clicks, 1, 'standard text click')
    tree:dispose()
end)

F.test('HoverText restores color and glow after press, rebuild and leave', function ()
    text_layout.set_default(ControlTextLayout())
    local normal = Color.rgba255(100, 110, 120)
    local hover = Color.rgba255(0, 255, 0)
    local glow = Color.rgba255(255, 255, 255)
    local options = {
        text = 'action',
        style = TextStyle({ color = normal, wrap = false }),
        on_tap = function () end,
        hover_color = hover,
        hover_shadow_color = glow,
        hover_shadow_radius = 2
    }
    local owner, tree = mount(HoverText(options))
    local snapshot = owner:region_snapshot()
    local function render_text(node)
        if std.isinstance(node, require('src.render.text').RenderText) then
            return node
        end
        for _, child in ipairs(node:children()) do
            local found = render_text(child)
            if found then
                return found
            end
        end
    end
    local text = render_text(owner.root)
    owner:dispatch_pointer('move', Offset(100, 10))
    F.eq(text.color_override, hover, 'hover foreground')
    F.eq(text.glow_color_override, glow, 'hover glow')
    F.eq(owner:region_snapshot(), snapshot, 'visual changes keep input region')
    owner:dispatch_pointer('down', Offset(100, 10), 'left')
    F.eq(text.color_override, hover, 'pressed foreground')
    F.eq(text.glow_color_override, nil, 'pressed suppresses glow')
    tree:set_root_widget(HoverText(options))
    tree:flush_build()
    F.eq(render_text(owner.root), text, 'rebuild retains render text')
    F.eq(text.glow_color_override, nil, 'rebuild retains pressed visual')
    owner:layout()
    owner:paint(RecordCanvas())
    owner:dispatch_pointer('up', Offset(100, 10), 'left')
    F.eq(text.glow_color_override, glow, 'release restores hover glow')
    owner:dispatch_pointer('leave', Offset(100, 10))
    F.eq(text.color_override, normal, 'leave restores foreground')
    F.eq(text.glow_color_override, nil, 'leave clears glow')
    F.ok(not owner:needs_layout() and not tree.build_owner:has_dirty(), 'feedback remains paint-only')
    F.eq(options.hover_color, hover, 'caller options retained')
    tree:dispose()
end)

F.test('Material retains visual defaults and render requires explicit visual config', function ()
    local slider = Slider()
    F.eq(slider.height, 48, 'Material slider layout height')
    F.eq(slider.track_height, 4, 'Material track height')
    F.eq(slider.track_inset, 20, 'Material track inset')
    F.eq(slider.thumb_radius, 5.25, 'Material thumb size')
    F.eq(slider.overlay_radius, 9.5, 'Material overlay size')
    F.eq(slider.active_color, Color.rgba255(70, 150, 240), 'Material active color')
    local options = { value = 0.25, active_color = Color.rgba255(10, 20, 30) }
    local customized = Slider(options)
    F.eq(customized.secondary_active_color, options.active_color:with_alpha(0.4), 'derived secondary color')
    F.eq(customized.overlay_color, options.active_color:with_alpha(0.15), 'derived overlay color')
    F.eq(options.height, nil, 'visual defaults do not mutate caller')
    local indicator = LinearProgressIndicator()
    F.eq(indicator.min_height, 4, 'Material progress height')
    F.eq(indicator.border_radius, 2, 'Material progress radius')
    F.eq(indicator.color, slider.active_color, 'Material progress foreground')
    local render_slider = require 'src.render.slider'
    local render_progress = require 'src.render.progress_indicator'
    -- Deliberately incomplete runtime input tests the validation boundary.
    ---@type any
    local incomplete = { value = 0.5 }
    F.raises(function () render_slider.normalize(incomplete) end, 'active_color', 'render excludes visual palette')
    F.raises(function () render_progress.normalize(incomplete) end, 'min_height', 'render excludes visual sizing')
    F.eq(render_slider.RenderSlider(customized).value, 0.25, 'explicit render config uses controlled value')
    F.eq(render_progress.RenderLinearProgressIndicator(indicator).min_height, 4, 'explicit progress config')
end)

F.test('ButtonStyle sparse overrides merge, clear optional fields and keep final style compatibility', function ()
    local ButtonStyle = require('src.material.button_style').ButtonStyle
    local base = ButtonStyle({
        background_color = Color.rgba255(10, 20, 30),
        hover_color = Color.rgba255(20, 30, 40),
        hover_shadow_color = Color.rgba255(255, 255, 255),
        border_color = Color.rgba255(100, 100, 100),
        radius = 8,
        elevation = 2
    })
    local raw = { background_color = Color.rgba255(200, 10, 20), hover_shadow_color = ButtonStyle.CLEAR }
    local override = ButtonStyle.override(raw)
    local merged = base:merge(override)
    F.eq(merged.background_color, Color.rgba255(200, 10, 20), 'override replaces specified color')
    F.eq(merged.hover_color, base.hover_color, 'unspecified color inherited from base')
    F.eq(merged.radius, 8, 'unspecified radius inherited from base')
    F.eq(merged.elevation, 2, 'unspecified elevation inherited from base')
    F.eq(merged.hover_shadow_color, nil, 'CLEAR clears optional hover shadow')
    F.eq(raw.radius, nil, 'caller override table is not mutated')
    local cleared_disabled = base:merge({ disabled_color = ButtonStyle.CLEAR })
    F.eq(cleared_disabled.disabled_color, nil, 'CLEAR can clear default disabled_color')
    ---@type any
    local invalid_clear = { foreground_color = ButtonStyle.CLEAR }
    F.raises(function ()
        ButtonStyle.override(invalid_clear)
    end, 'cannot be cleared', 'required foreground_color rejects CLEAR')
    F.raises(function ()
        ButtonStyle.override({ hover_scale = 0 })
    end, 'hover_scale', 'invalid hover_scale rejected')
end)

F.test(
    'Theme component themes and live Theme replacement update buttons, Slider, progress and MaterialTooltip',
    function ()
        local theme_mod = require 'src.material.theme'
        local Theme = theme_mod.Theme
        local ThemeData = theme_mod.ThemeData
        local ButtonStyle = require('src.material.button_style').ButtonStyle
        local ElevatedButton = require('src.material.elevated_button').ElevatedButton
        local IconButton = require('src.material.icon_button').IconButton
        local MaterialTooltip = require('src.material.tooltip').MaterialTooltip
        local Column = require('src.widgets.flex').Column
        local Text = require('src.widgets.text').Text
        local SizedBox = require('src.widgets.sized_box').SizedBox
        local RenderDecoratedBox = require('src.render.decorated_box').RenderDecoratedBox
        local RenderSlider = require('src.render.slider').RenderSlider
        local RenderProgress = require('src.render.progress_indicator').RenderLinearProgressIndicator

        local theme_bg = Color.rgba255(120, 40, 160)
        local local_hover = Color.rgba255(240, 200, 50)
        local slider_color = Color.rgba255(40, 200, 120)
        local progress_color = Color.rgba255(220, 90, 40)
        local tip_style = TextStyle({ font_size = 20, color = Color.rgba255(250, 240, 120) })

        local data1 = ThemeData({
            elevated_button_theme = { background_color = theme_bg, radius = 12 },
            icon_button_theme = { hover_color = local_hover },
            slider_theme = { active_color = slider_color },
            progress_indicator_theme = { color = progress_color, min_height = 6 },
            tooltip_theme = { style = tip_style, gap = 14 }
        })

        local function build_tree(theme_data)
            return Theme({
                data = theme_data,
                child = Column({
                    children = {
                        ElevatedButton({
                            label = 'Themed',
                            on_click = function () end,
                            style_override = { elevation = 5 }
                        }),
                        ElevatedButton({
                            label = 'Final',
                            on_click = function () end,
                            style = ButtonStyle({ background_color = Color.rgba255(1, 2, 3), radius = 3 })
                        }),
                        IconButton({
                            icon = Text('i'),
                            radius = 10,
                            on_click = function () end
                        }),
                        Slider({ value = 0.4, on_changed = function () end }),
                        LinearProgressIndicator({ value = 0.5 }),
                        MaterialTooltip({ text = 'Help', child = SizedBox({ width = 20, height = 20 }) })
                    }
                })
            })
        end

        local owner, tree = mount(build_tree(data1), Constraints.tight(300, 300))
        local function find_all(node, class, out)
            out = out or {}
            if std.isinstance(node, class) then
                out[#out + 1] = node
            end
            for _, child in ipairs(node:children()) do
                find_all(child, class, out)
            end
            return out
        end

        local boxes = find_all(owner.root, RenderDecoratedBox)
        F.eq(boxes[1].decoration.color, theme_bg, 'ElevatedButton reads elevated_button_theme background')
        F.eq(boxes[1].decoration.radius, 12, 'ElevatedButton reads elevated_button_theme radius')
        F.eq(boxes[1].decoration.shadow_radius, 5, 'style_override overrides elevation without losing theme')
        F.eq(boxes[2].decoration.color, Color.rgba255(1, 2, 3), 'explicit final ButtonStyle replaces theme')
        F.eq(boxes[2].decoration.radius, 3, 'explicit final ButtonStyle preserves its own radius')
        F.eq(boxes[3].decoration.radius, 10, 'IconButton direct radius overrides default cleanly')

        local sliders = find_all(owner.root, RenderSlider)
        F.eq(sliders[1].active_color, slider_color, 'Slider reads slider_theme active_color')
        F.eq(sliders[1].overlay_color, slider_color:with_alpha(0.15), 'Slider derives overlay_color from themed active')

        local indicators = find_all(owner.root, RenderProgress)
        F.eq(indicators[1].color, progress_color, 'LinearProgressIndicator reads progress_indicator_theme color')
        F.eq(indicators[1].min_height, 6, 'LinearProgressIndicator reads min_height from theme')

        local next_bg = Color.rgba255(30, 140, 210)
        local next_slider = Color.rgba255(210, 60, 90)
        local data2 = data1:copy_with({
            elevated_button_theme = { background_color = next_bg },
            slider_theme = { active_color = next_slider },
            progress_indicator_theme = ThemeData.CLEAR
        })
        tree:set_root_widget(build_tree(data2))
        tree:flush_build()

        local boxes2 = find_all(owner.root, RenderDecoratedBox)
        F.eq(boxes2[1].decoration.color, next_bg, 'Theme replacement updates ElevatedButton background')
        F.eq(boxes2[1].decoration.radius, 4, 'replaced theme uses default radius when omitted')
        F.eq(sliders[1].active_color, next_slider, 'Theme replacement updates persistent RenderSlider')
        F.eq(indicators[1].color, Color.rgba255(70, 150, 240), 'ThemeData.CLEAR restores default progress color')
        F.eq(indicators[1].min_height, 4, 'ThemeData.CLEAR restores default progress height')
        tree:dispose()
    end
)

F.test('Tooltip automatically anchors and fits edges inside OverlayPortal without manual coordinates', function ()
    local Overlay = require('src.widgets.overlay').Overlay
    local OverlayEntry = require('src.widgets.overlay').OverlayEntry
    local Stack = require('src.widgets.stack').Stack
    local Positioned = require('src.widgets.positioned').Positioned
    local SizedBox = require('src.widgets.sized_box').SizedBox
    local Anchor = require('src.foundation.anchor').Anchor
    local LayoutScaleBox = require('src.widgets.transform_box').LayoutScaleBox
    local Size = geometry.Size

    -- Right edge clamp & top edge flip without anchor_left/anchor_top/bounds_width/bounds_height
    local entry = OverlayEntry({
        builder = function ()
            return Stack({
                children = {
                    Positioned({
                        left = 266,
                        top = 120,
                        width = 24,
                        height = 24,
                        child = Tooltip({
                            text = 'Right edge tooltip label',
                            margin = 10,
                            child = SizedBox({ width = 24, height = 24 })
                        })
                    }),
                    Positioned({
                        left = 100,
                        top = 2,
                        width = 24,
                        height = 24,
                        child = Tooltip({
                            text = 'Top edge',
                            margin = 10,
                            child = SizedBox({ width = 24, height = 24 })
                        })
                    })
                }
            })
        end
    })
    local owner, tree = mount(Overlay({ initial_entries = { entry } }), Constraints.tight(300, 200))
    local function text_ops(rec)
        local out = {}
        for _, op in ipairs(rec.ops) do
            if op.name == 'draw_text' then
                out[#out + 1] = op
            end
        end
        return out
    end
    owner:dispatch_pointer('move', Offset(275, 130))
    owner:flush_prepare()
    local canvas = RecordCanvas()
    owner:paint(canvas)
    local texts = text_ops(canvas)
    F.eq(#texts, 1, 'right-edge auto tooltip painted')
    local para = texts[1][1]
    local pos = texts[1][2]
    local paint_opts = texts[1][3]
    F.eq(paint_opts.anchor, Anchor.BOTTOM_CENTER, 'normal vertical position stays above anchor')
    local world_x = 266 + pos.x
    F.ok(world_x + para.size.width / 2 <= 290 + 0.01, 'right-edge tooltip clamps within overlay width minus margin')
    F.ok(world_x - para.size.width / 2 >= 10 - 0.01, 'right-edge tooltip stays inside left margin')

    owner:dispatch_pointer('move', Offset(110, 12))
    owner:flush_prepare()
    canvas = RecordCanvas()
    owner:paint(canvas)
    texts = text_ops(canvas)
    F.eq(#texts, 1, 'top-edge auto tooltip painted')
    F.eq(texts[1][3].anchor, Anchor.TOP_CENTER, 'top-edge tooltip automatically flips below anchor')
    F.ok(2 + texts[1][2].y >= 26 - 0.01, 'flipped tooltip starts below anchor')
    tree:dispose()

    -- Scaled subtree inside Overlay clamps in logical coordinates
    local scaled_entry = OverlayEntry({
        builder = function ()
            return LayoutScaleBox(Stack({
                    children = {
                        Positioned({
                            left = 130,
                            top = 60,
                            width = 20,
                            height = 20,
                            child = Tooltip({
                                text = 'Scaled tip',
                                margin = 8,
                                child = SizedBox({ width = 20, height = 20 })
                            })
                        })
                    }
                }), { scale = Size(2, 2) })
        end
    })
    local s_owner, s_tree = mount(Overlay({ initial_entries = { scaled_entry } }), Constraints.tight(300, 200))
    s_owner:dispatch_pointer('move', Offset(270, 130))
    s_owner:flush_prepare()
    local s_canvas = RecordCanvas()
    s_owner:paint(s_canvas)
    local s_texts = text_ops(s_canvas)
    F.eq(#s_texts, 1, 'scaled auto tooltip painted')
    local s_para = s_texts[1][1]
    local s_pos = s_texts[1][2]
    -- Logical viewport width is 300 / 2 = 150, margin 8 => max right = 142, physical = 284
    local logical_x = 130 + s_pos.x
    F.ok(logical_x + s_para.size.width / 2 <= 142 + 0.01, 'scaled tooltip clamps to logical viewport minus margin')
    s_tree:dispose()
end)
