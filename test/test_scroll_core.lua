-- Unit tests for ScrollMetrics, ScrollPosition, ScrollController,
-- RenderViewport, Viewport, Scrollable, and SingleChildScrollView.

---@namespace elxosc
---@using elxosc

local F = require 'test.framework'
local std = require 'elxlibs.std'
local render_mod = require 'render'
local widgets_mod = require 'widgets'
local catalog_mod = require 'package_catalog'
local geometry_mod = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local pointer_event_mod = require 'src.foundation.pointer_event'
local frame_clock_mod = require 'src.scheduler.frame_clock'
local scheduler_mod = require 'src.scheduler.scheduler'
local ass_canvas_mod = require 'src.backends.ass_canvas'
local render_object_mod = require 'src.render.render_object'
local viewport_render_mod = require 'src.render.viewport'
local controller_mod = require 'src.widgets.scroll_controller'
local viewport_widget_mod = require 'src.widgets.viewport'
local scrollable_mod = require 'src.widgets.scrollable'
local single_scroll_mod = require 'src.widgets.single_child_scroll_view'

local Offset = geometry_mod.Offset
local Size = geometry_mod.Size
local EdgeInsets = geometry_mod.EdgeInsets
local Constraints = constraints_mod.Constraints
local PointerEvent = pointer_event_mod.PointerEvent
local FrameClock = frame_clock_mod.FrameClock
local Scheduler = scheduler_mod.Scheduler
local AssCanvas = ass_canvas_mod.AssCanvas
local RenderOwner = render_mod.RenderOwner
local RenderObject = render_object_mod.RenderObject
local WidgetBinding = widgets_mod.WidgetBinding
local RenderViewport = viewport_render_mod.RenderViewport
local ScrollMetrics = controller_mod.ScrollMetrics
local ScrollPosition = controller_mod.ScrollPosition
local ScrollController = controller_mod.ScrollController
local Viewport = viewport_widget_mod.Viewport
local Scrollable = scrollable_mod.Scrollable
local SingleChildScrollView = single_scroll_mod.SingleChildScrollView
local Column = widgets_mod.Column
local Row = widgets_mod.Row
local SizedBox = widgets_mod.SizedBox
local Container = widgets_mod.Container
local GestureDetector = widgets_mod.GestureDetector

---@class ScrollTestClock: FrameClock
---@field time number
---@overload fun(): self
local ScrollTestClock = std.class.new('ScrollTestClock', FrameClock)

function ScrollTestClock:__init()
    FrameClock.__init(self)
    self.time = 0
end

function ScrollTestClock:now()
    return self.time
end

function ScrollTestClock:request_frame() end

---@param dt number
function ScrollTestClock:advance(dt)
    self.time = self.time + dt
    self:_emit(self.time)
end

---@param widget Widget
---@param width  number?
---@param height number?
---@return RenderOwner, WidgetTree, ScrollTestClock
local function mount(widget, width, height)
    local clock = ScrollTestClock()
    local scheduler = Scheduler(clock)
    local owner = RenderOwner()
    owner:set_viewport(Constraints.tight(width or 400, height or 200))
    local tree = WidgetBinding.ensure_initialized():attach(widget, owner, scheduler)
    tree:flush_build()
    owner:layout()
    return owner, tree, clock
end

F.test('ScrollMetrics, ScrollPosition, and ScrollController clamp and notify cleanly', function ()
    local metrics = ScrollMetrics({
        pixels = 40,
        max_scroll_extent = 160,
        viewport_dimension = 200,
        content_dimension = 360
    })
    F.eq(metrics:extent_before(), 40, 'extent_before')
    F.eq(metrics:extent_inside(), 200, 'extent_inside')
    F.eq(metrics:extent_after(), 120, 'extent_after')
    F.eq(metrics:can_scroll(), true, 'can_scroll')
    F.eq(metrics:at_edge(), false, 'not at edge')

    local controller = ScrollController({ initial_scroll_offset = 25 })
    F.eq(controller:has_clients(), false, 'initially detached')
    F.eq(controller:offset(), 25, 'initial offset before attach')

    local pos = ScrollPosition({ initial_pixels = controller.initial_scroll_offset })
    controller:attach(pos)
    F.eq(controller:has_clients(), true, 'attached')

    local notifications = 0
    local unsub = controller:add_listener(function ()
        notifications = notifications + 1
    end)

    pos:apply_viewport_dimensions(200, 500)
    F.eq(controller:max_scroll_extent(), 300, 'max_scroll_extent computed')
    F.eq(controller:offset(), 25, 'initial offset preserved within range')
    F.eq(notifications, 1, 'listener notified on dimension update')

    controller:jump_to(999)
    F.eq(controller:offset(), 300, 'jump_to clamped to max')
    controller:jump_to(-50)
    F.eq(controller:offset(), 0, 'jump_to clamped to min')

    -- Shrinking content clamps offset automatically.
    controller:jump_to(250)
    pos:apply_viewport_dimensions(200, 260)
    F.eq(controller:max_scroll_extent(), 60, 'shrunk max extent')
    F.eq(controller:offset(), 60, 'offset clamped after shrink')

    unsub()
    controller:detach(pos)
    F.eq(controller:has_clients(), false, 'detached cleanly')
    pos:dispose()
    controller:dispose()
end)

F.test('RenderViewport stays finite under unbounded constraints and skips child relayout', function ()
    local layout_count = 0
    ---@class ScrollCountingBox: RenderObject
    ---@field _w number
    ---@field _h number
    ---@overload fun(width: number, height: number): self
    local CountingBox = std.class.new('ScrollCountingBox', RenderObject)
    function CountingBox:__init(width, height)
        RenderObject.__init(self)
        self._w = width
        self._h = height
    end
    function CountingBox:__perform_layout(constraints)
        layout_count = layout_count + 1
        self.size = constraints:constrain_size(Size(self._w, self._h))
    end

    local child = CountingBox(300, 800)
    local vp = RenderViewport({ axis = 'vertical', child = child })
    local owner = RenderOwner()
    owner:set_root(vp)

    -- Unbounded main-axis must degrade to finite child size (no math.huge).
    owner:set_viewport(Constraints(0, 300, 0, math.huge))
    owner:layout()
    F.eq(vp.size.width, 300, 'finite width under unbounded height')
    F.eq(vp.size.height, 800, 'finite height equals content under unbounded main axis')
    F.eq(vp:max_scroll_extent(), 0, 'max_scroll_extent is 0 when unbounded')

    -- Tight finite viewport constrains height to 200 while child stays 800.
    owner:set_viewport(Constraints.tight(300, 200))
    owner:layout()
    F.eq(vp.size.height, 200, 'viewport constrained to 200')
    F.eq(child.size.height, 800, 'child keeps full 800 extent')
    F.eq(vp:max_scroll_extent(), 600, 'max_scroll_extent = 600')

    local before_scroll_layouts = layout_count
    vp:set_scroll_offset(150)
    owner:layout()
    F.eq(layout_count, before_scroll_layouts, 'scrolling does not trigger child relayout')
    F.eq(vp:effective_scroll_offset(), 150, 'effective offset updated')
end)

F.test('SingleChildScrollView clips paint, hit-testing, and pointer regions to viewport bounds', function ()
    local controller = ScrollController()
    local clicks = {}

    local function item_row(id)
        return GestureDetector(Container({
            width = 300,
            height = 100,
            color = require('src.foundation.color').Color.rgba(0x334455FF)
        }), {
            on_tap = function ()
                clicks[#clicks + 1] = id
            end
        })
    end

    local view = SingleChildScrollView({
        controller = controller,
        smooth_scroll = false,
        child = Column({
            main_axis_size = 'min',
            children = { item_row('a'), item_row('b'), item_row('c'), item_row('d') }
        })
    })

    local owner, binding = mount(view, 300, 150)
    F.eq(controller:max_scroll_extent(), 250, '400 content in 150 viewport => 250 max scroll')

    -- Paint into AssCanvas must emit a \clip(0,0,300,150) tag.
    local canvas = AssCanvas()
    owner:paint(canvas)
    local ass_text = canvas:text()
    F.ok(ass_text:find('\\clip%(0,0,300,150%)') ~= nil, 'AssCanvas emitted viewport clip tag')

    -- Pointer regions must all stay inside [0, 300] x [0, 150].
    local regions = owner:pointer_regions()
    F.ok(#regions > 0, 'pointer regions collected')
    for _, region in ipairs(regions) do
        F.ok(region.rect.top >= 0 and region.rect.bottom <= 150, 'pointer region clipped vertically to viewport')
        F.ok(region.rect.left >= 0 and region.rect.right <= 300, 'pointer region clipped horizontally to viewport')
    end

    -- Point (50, 220) is outside viewport (height 150): must not hit item 'c'.
    owner:dispatch_pointer_result(PointerEvent('down', Offset(50, 220), 'left'))
    owner:dispatch_pointer_result(PointerEvent('up', Offset(50, 220), 'left'))
    F.eq(#clicks, 0, 'out-of-viewport point cannot trigger child tap')

    -- Point (50, 50) hits item 'a' at offset 0.
    owner:dispatch_pointer_result(PointerEvent('down', Offset(50, 50), 'left'))
    owner:dispatch_pointer_result(PointerEvent('up', Offset(50, 50), 'left'))
    F.eq(clicks[1], 'a', 'top item hit at offset 0')

    -- Scroll down by 200: item 'c' (y=200..300) now occupies viewport y=0..100.
    controller:jump_to(200)
    owner:dispatch_pointer_result(PointerEvent('down', Offset(50, 50), 'left'))
    owner:dispatch_pointer_result(PointerEvent('up', Offset(50, 50), 'left'))
    F.eq(clicks[2], 'c', 'item c hit at y=50 after scrolling 200px')

    binding:dispose()
    controller:dispose()
end)

F.test(
    'Scrollable supports smooth wheel interpolation via FrameClock, nested handoff, and boundary consumption',
    function ()
        local outer_ctrl = ScrollController()
        local inner_ctrl = ScrollController()

        local tree = SingleChildScrollView({
            controller = outer_ctrl,
            wheel_step = 50,
            smooth_scroll = false,
            child = Column({
                main_axis_size = 'min',
                children = {
                    SizedBox({
                        width = 300,
                        height = 120,
                        child = SingleChildScrollView({
                            controller = inner_ctrl,
                            wheel_step = 50,
                            smooth_scroll = false,
                            child = SizedBox({ width = 300, height = 220 })
                        })
                    }),
                    SizedBox({ width = 300, height = 400 })
                }
            })
        })

        local owner, binding = mount(tree, 300, 200)
        F.eq(inner_ctrl:max_scroll_extent(), 100, 'inner max scroll = 100')
        F.eq(outer_ctrl:max_scroll_extent(), 320, 'outer max scroll = 320')

        -- Wheel down inside inner viewport: inner scrolls 0 -> 50 -> 100 while outer stays 0.
        local r1 = owner:dispatch_pointer_result(PointerEvent('wheel', Offset(50, 50), -1, { delta_y = -1 }))
        F.eq(r1.handled, true, 'inner wheel handled')
        F.eq(inner_ctrl:offset(), 50, 'inner scrolled to 50')
        F.eq(outer_ctrl:offset(), 0, 'outer untouched while inner has room')

        owner:dispatch_pointer_result(PointerEvent('wheel', Offset(50, 50), -1, { delta_y = -1 }))
        F.eq(inner_ctrl:offset(), 100, 'inner reached bottom 100')
        F.eq(outer_ctrl:offset(), 0, 'outer still 0 on hitting inner bottom')

        -- By default (propagate_boundary_wheel = false), inner consumes boundary wheel without leaking to outer.
        local r_isolated = owner:dispatch_pointer_result(PointerEvent('wheel', Offset(50, 50), -1, { delta_y = -1 }))
        F.eq(r_isolated.handled, true, 'default inner boundary wheel consumed')
        F.eq(r_isolated.stop_propagation, true, 'default inner boundary stops propagation')
        F.eq(outer_ctrl:offset(), 0, 'outer remains at 0 when inner propagate_boundary_wheel is false')

        -- Jump outer to bottom and wheel down again: outermost boundary consumes wheel (does not leak to mpv).
        outer_ctrl:jump_to(320)
        local r_edge = owner:dispatch_pointer_result(PointerEvent('wheel', Offset(50, 150), -1, { delta_y = -1 }))
        F.eq(r_edge.handled, true, 'outermost boundary consumes wheel')
        F.eq(r_edge.stop_propagation, true, 'outermost boundary stops propagation')
        F.eq(outer_ctrl:offset(), 320, 'outer remains clamped at bottom')

        binding:dispose()
        outer_ctrl:dispose()
        inner_ctrl:dispose()

        -- Opt-in propagate_boundary_wheel = true hands off to outer once inner reaches boundary.
        local handoff_outer = ScrollController()
        local handoff_inner = ScrollController()
        local handoff_tree = SingleChildScrollView({
            controller = handoff_outer,
            wheel_step = 50,
            smooth_scroll = false,
            child = Column({
                main_axis_size = 'min',
                children = {
                    SizedBox({
                        width = 300,
                        height = 120,
                        child = SingleChildScrollView({
                            controller = handoff_inner,
                            wheel_step = 50,
                            smooth_scroll = false,
                            propagate_boundary_wheel = true,
                            child = SizedBox({ width = 300, height = 170 })
                        })
                    }),
                    SizedBox({ width = 300, height = 300 })
                }
            })
        })
        local ho_owner, ho_binding = mount(handoff_tree, 300, 200)
        ho_owner:dispatch_pointer_result(PointerEvent('wheel', Offset(50, 50), -1, { delta_y = -1 }))
        F.eq(handoff_inner:offset(), 50, 'opt-in inner scrolled to bottom 50')
        F.eq(handoff_outer:offset(), 0, 'opt-in outer still 0')
        local r_handoff = ho_owner:dispatch_pointer_result(PointerEvent('wheel', Offset(50, 50), -1, { delta_y = -1 }))
        F.eq(r_handoff.handled, true, 'opt-in handoff handled by outer')
        F.eq(handoff_outer:offset(), 50, 'opt-in outer scrolled to 50 after inner hit boundary')
        ho_binding:dispose()
        handoff_outer:dispose()
        handoff_inner:dispose()

        -- Smooth exponential ease-out wheel curve via FrameClock + horizontal axis test.
        local h_ctrl = ScrollController()
        local h_view = SingleChildScrollView({
            axis = 'horizontal',
            controller = h_ctrl,
            wheel_step = 80,
            smooth_scroll = true,
            smooth_duration = 0.1,
            padding = EdgeInsets.symmetric(10, 0),
            child = Row({
                main_axis_size = 'min',
                children = { SizedBox({ width = 500, height = 80 }) }
            })
        })
        local h_owner, h_binding, clock = mount(h_view, 200, 100)
        F.eq(h_ctrl:max_scroll_extent(), 320, 'horizontal content 520 in 200 viewport => 320 max')
        h_owner:dispatch_pointer_result(
            PointerEvent('wheel', Offset(50, 50), { x = 1, y = 0 }, { delta_x = 1, delta_y = 0 })
        )
        clock:advance(0.016)
        clock:advance(0.04)
        local step1 = h_ctrl:offset()
        F.ok(step1 > 0 and step1 < 80, 'smooth wheel interpolated mid-flight')
        clock:advance(0.04)
        local step2 = h_ctrl:offset() - step1
        F.ok(step2 > 0 and step2 < step1, 'exponential wheel curve decelerates smoothly (step2 < step1)')
        for _ = 1, 10 do
            clock:advance(0.05)
        end
        F.eq(h_ctrl:offset(), 80, 'smooth wheel settled at target 80')
        h_binding:dispose()
        h_ctrl:dispose()
    end
)

F.test('SR-1 scroll modules preserve direct, collector, and catalog identity', function ()
    local packages = {}
    for _, pkg in ipairs(catalog_mod.collect()) do
        packages[pkg.name] = pkg.exports
    end
    F.eq(render_mod.RenderViewport, RenderViewport, 'render collector RenderViewport identity')
    F.eq(packages['render.viewport'].RenderViewport, RenderViewport, 'catalog RenderViewport identity')
    F.eq(widgets_mod.ScrollMetrics, ScrollMetrics, 'widgets collector ScrollMetrics identity')
    F.eq(widgets_mod.ScrollPosition, ScrollPosition, 'widgets collector ScrollPosition identity')
    F.eq(widgets_mod.ScrollController, ScrollController, 'widgets collector ScrollController identity')
    F.eq(widgets_mod.Viewport, Viewport, 'widgets collector Viewport identity')
    F.eq(widgets_mod.Scrollable, Scrollable, 'widgets collector Scrollable identity')
    F.eq(widgets_mod.SingleChildScrollView, SingleChildScrollView, 'widgets collector SingleChildScrollView identity')
    F.eq(
        packages['widgets.single_child_scroll_view'].SingleChildScrollView, SingleChildScrollView,
        'catalog SingleChildScrollView identity'
    )
end)
