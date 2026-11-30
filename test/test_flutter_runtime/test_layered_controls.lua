-- Integration of logical layers with default player input and Overlay entries.
---@namespace test.layered_controls
---@using elxosc
---@diagnostic disable: undefined-field, inject-field, need-check-nil

local F = require 'framework'
local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local text_layout = require 'src.text.text_layout'
local widgets = require 'widgets'
local player_app_mod = require 'player.src.app'
local player_context = require 'player.src.context'
local timeline_mod = require 'player.src.timeline'
local actions_mod = require 'player.src.actions'
local ambient_mod = require 'player.src.ambients'
local widget_ambient_mod = require 'src.widgets.ambient'
local record_mod = require 'src.backends.record'
local ass_mod = require 'src.backends.ass_canvas'
local clock_mod = require 'src.scheduler.frame_clock'
local owner_mod = require 'src.render.render_owner'
local binding_mod = require 'src.widgets.binding'

local Offset = geometry.Offset
local Constraints = constraints_mod.Constraints
local RenderOwner = owner_mod.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local DisplaySnapshot = widget_ambient_mod.DisplaySnapshot
local HostActions = actions_mod.HostActions
local PlayerStore = player_context.PlayerStore
local PlayerScope = player_context.PlayerScope
local Timeline = timeline_mod.Timeline
local Tooltip = widgets.Tooltip
local RecordCanvas = record_mod.RecordCanvas
local AssCanvas = ass_mod.AssCanvas

---@class LayeredTestTextLayout: TextLayout
---@overload fun(): self
local TestTextLayout = std.class.new('LayeredTestTextLayout', text_layout.TextLayout)
function TestTextLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end

---@class LayeredTestClock: FrameClock
---@field time number
---@overload fun(): self
local ControlClock = std.class.new('LayeredTestClock', clock_mod.FrameClock)
function ControlClock:__init()
    clock_mod.FrameClock.__init(self)
    self.time = 0
end

function ControlClock:now()
    return self.time
end

function ControlClock:request_frame()
end

function ControlClock:tick(time)
    self.time = time
    self:_emit(time)
end

---@param element Element
---@return RenderObject?
local function find_timeline(element)
    if element.widget.__class == Timeline then
        return element:first_render_object()
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_timeline(child)
        if found then
            return found
        end
    end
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

F.section('layered player and Overlay controls')

F.test('default layered Timeline keeps stable hover out of the root and seekbar painters', function ()
    local owner = RenderOwner()
    local WidgetApp = ambient_mod.PlayerApp
    text_layout.set_default(TestTextLayout())
    local seeks = 0
    local binding = WidgetBinding.ensure_initialized():attach(WidgetApp({
            actions = HostActions({ seek_to = function () seeks = seeks + 1 end }),
            display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
            child = PlayerScope({
                store = PlayerStore({ duration = 100, percent_pos = 25, pause = true }),
                child = player_app_mod.DefaultApp()
            })
        }), owner)
    owner:set_viewport(Constraints.tight(1280, 720))
    owner:enable_paint_layers()
    local canvas = AssCanvas()
    local function frame()
        binding:flush_build()
        owner:flush_layout()
        canvas:reset()
        owner:flush_paint(canvas)
    end
    frame()
    local timeline = assert(find_timeline(assert(binding.root_element)))
    local root = owner.root
    local counts = { root = 0, timeline = 0 }
    local original_root = root.__paint
    local original_timeline = timeline.__paint --[[@as fun(node: RenderObject, context: PaintingContext, offset: Offset)]]
    root.__paint = function (self, ...)
        counts.root = counts.root + 1
        return original_root(self, ...)
    end
    ---@param node    RenderObject
    ---@param context PaintingContext
    ---@param offset  Offset
    local function count_timeline(node, context, offset)
        counts.timeline = counts.timeline + 1
        return original_timeline(node, context, offset)
    end
    rawset(timeline, '__paint', count_timeline)
    owner:dispatch_pointer('move', Offset(400, 615))
    frame()
    local first = canvas:text()
    local region = owner:region_snapshot()
    counts.root, counts.timeline = 0, 0
    owner:dispatch_pointer('move', Offset(410, 619))
    F.ok(not binding.build_owner:has_dirty() and not owner:needs_layout(), 'stable hover requests paint only')
    frame()
    F.eq(counts.root, 0, 'stable hover does not run the root painter')
    F.eq(counts.timeline, 0, 'stable hover does not run the Timeline painter')
    F.eq(owner:region_snapshot(), region, 'stable hover keeps input regions')
    F.ok(canvas:text() ~= first, 'hover layer changes')

    F.ok(Tooltip.dismiss_all_tooltips(assert(binding.root_element)), 'App dismissal closes the visible tip')
    frame()
    local closed = canvas:text()
    owner:dispatch_pointer('move', Offset(420, 619))
    F.ok(not owner:needs_paint(), 'dismissed tip stays closed inside the same hover')
    owner:dispatch_pointer('move', Offset(400, 590))
    owner:dispatch_pointer('move', Offset(420, 619))
    frame()
    F.ok(canvas:text() ~= closed, 'leaving the anchor allows hover to show again')
    owner:dispatch_pointer('down', Offset(400, 610), 'left')
    F.ok(owner:has_pointer_capture(), 'extended Timeline area captures')
    owner:dispatch_pointer('up', Offset(400, 610), 'left')
    F.ok(seeks > 0, 'extended Timeline area still seeks')
    binding:dispose()
end)

F.test('portals use the nearest Overlay and dismissal cancels delayed hover', function ()
    local scheduler_mod = require 'src.scheduler.scheduler'
    local clock = ControlClock()
    local owner = RenderOwner()
    local key = widgets.GlobalKey('nested-tip')
    local outer_tip = Tooltip({
        text = 'outer-tip',
        child = widgets.SizedBox({ width = 200, height = 30 })
    })
    local inner = widgets.Overlay({
        initial_entries = {
            widgets.OverlayEntry({
                builder = function ()
                    return Tooltip({
                        key = key,
                        text = 'inner-tip',
                        show_delay = 0.1,
                        child = widgets.SizedBox({ width = 100, height = 20 })
                    })
                end
            }),
            widgets.OverlayEntry({
                builder = function () return widgets.Text('inner-foreground') end
            })
        }
    })
    local root = widgets.Overlay({
        initial_entries = {
            widgets.OverlayEntry({ builder = function () return outer_tip end }),
            widgets.OverlayEntry({ builder = function () return inner end })
        }
    })
    text_layout.set_default(TestTextLayout())
    local scheduler = scheduler_mod.Scheduler(clock)
    local tree = WidgetBinding.ensure_initialized():attach(root, owner, scheduler)
    owner:enable_paint_layers()
    owner:set_viewport(Constraints.tight(200, 30))
    owner:layout()
    owner:paint(RecordCanvas())
    owner:dispatch_pointer('move', Offset(10, 10))
    F.ok(Tooltip.dismiss_all_tooltips(assert(tree.root_element)), 'pending inner tooltip is cancelled')
    clock:tick(0)
    clock:tick(0.2)
    F.ok(not owner:needs_paint(), 'cancelled delay cannot repaint')
    owner:dispatch_pointer('move', Offset(199, 29))
    local outer_label = label_draw(owner, 'outer-tip')
    F.ok(outer_label ~= nil, 'outer tooltip shows outside the nested anchor')
    owner:dispatch_pointer('move', Offset(10, 10))
    clock:tick(0.3)
    clock:tick(0.5)
    local label, output = label_draw(owner, 'inner-tip')
    F.ok(label ~= nil, 'nested tooltip shows after its delay')
    local labels = {}
    for _, op in ipairs(output.ops) do
        if op.name == 'draw_text' then
            labels[#labels + 1] = op[1].text
        end
    end
    F.eq(table.concat(labels, ','), 'inner-tip,inner-foreground', 'source Entry draws below the next Entry')
    F.ok(Tooltip.dismiss_all_tooltips(assert(tree.root_element)), 'the outer context can close the inner tooltip')
    local tip = key:current_state() --[[@as elxosc.TooltipState]]
    F.ok(tip:ensure_tooltip_visible(), 'manual trigger can reopen during the same hover')
    tree:dispose()
    scheduler:dispose()
end)
