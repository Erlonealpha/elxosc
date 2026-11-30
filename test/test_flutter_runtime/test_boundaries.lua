-- Boundary behavior, work isolation and exceptional dirty preservation.
local F = require 'framework'
local std = require 'elxlibs.std'
local RenderObject = require('src.render.render_object').RenderObject
local RenderOwner = require('src.render.render_owner').RenderOwner
local RenderRelayoutBoundary = require('src.render.relayout_boundary').RenderRelayoutBoundary
local Constraints = require('src.layout.constraints').Constraints
local geometry = require 'src.foundation.geometry'
local Size, Offset = geometry.Size, geometry.Offset
local RecordCanvas = require('src.backends.record').RecordCanvas
local RenderAlign = require('src.render.align').RenderAlign
local RenderFlex = require('src.render.flex').RenderFlex
local RenderRepaintBoundary = require('src.render.repaint_boundary').RenderRepaintBoundary
local decorated_mod = require 'src.render.decorated_box'
local Color = require('src.foundation.color').Color
local AssCanvas = require('src.backends.ass_canvas').AssCanvas
local RenderCustomPaint = require('src.render.custom_paint').RenderCustomPaint
local RenderOffsetBox = require('src.render.offset_box').RenderOffsetBox
local RenderOpacity = require('src.render.opacity').RenderOpacity
local Rect = geometry.Rect
local Paint = require('src.painting.paint').Paint

---@param actual   any
---@param expected any
---@param message  string?
local function eq(actual, expected, message)
    F.eq(actual, expected, message or 'boundary behavior matches')
end

---@param value   any
---@param message string?
local function ok(value, message)
    F.ok(value, message or 'boundary behavior holds')
end

---@class BoundaryTestNode: elxosc.RenderObject
---@field layouts integer
---@field desired number
---@field fail    boolean
---@field redirty boolean
---@overload fun(): self
local Node = std.class.new('BoundaryTestNode', RenderObject)
function Node:__init()
    RenderObject.__init(self)
    self.layouts = 0
    self.desired = 10
    self.fail = false
    self.redirty = false
end
function Node:__perform_layout()
    self.layouts = self.layouts + 1
    if self.fail then
        error('boundary layout probe failure')
    end
    self.size = Size(self.desired, 10)
end
function Node:__paint()
    if self.redirty then
        self:mark_needs_paint()
    end
end

F.section('runtime: explicit relayout boundary')

F.test('tight boundary lays out locally and preserves prepare and input', function ()
    local leaf, sibling = Node(), Node()
    local boundary = RenderRelayoutBoundary(leaf)
    local root = RenderObject()
    root:adopt_child(boundary)
    root:adopt_child(sibling)
    local layouts = 0
    ---@param self        elxosc.RenderObject
    ---@param constraints elxosc.Constraints
    root.__perform_layout = function (self, constraints)
        layouts = layouts + 1
        self.size = constraints:smallest()
        boundary:layout(Constraints.tight(40, 20))
        sibling:layout(Constraints.tight(10, 10))
    end
    local owner = RenderOwner(root)
    owner:set_viewport(Constraints.tight(100, 100))
    owner:layout()
    local input = owner:region_snapshot().generation
    local prepared = 0
    leaf:mark_needs_layout()
    owner:schedule_prepare(function () prepared = prepared + 1 end)
    owner:layout()
    eq(layouts, 1, 'ancestor layout skipped')
    eq(sibling.layouts, 1, 'sibling layout skipped')
    eq(leaf.layouts, 2, 'dirty leaf actually laid out')
    eq(boundary.size.width, 40, 'external size stays constrained')
    eq(prepared, 1, 'prepare still flushed')
    ok(owner:region_snapshot().generation > input, 'local layout updates input')
    ok(owner:needs_paint(), 'local layout requires painting')
end)

F.test('loose boundary propagates size dependency and repositions siblings', function ()
    local leaf, sibling = Node(), Node()
    local boundary = RenderRelayoutBoundary(leaf)
    local root = RenderFlex('row', { children = { boundary, sibling }, main_axis_size = 'min' })
    local owner = RenderOwner(root)
    owner:set_viewport(Constraints.loose(100, 30))
    owner:layout()
    eq(sibling.parent_data.offset.x, 10)
    leaf.desired = 20
    leaf:mark_needs_layout()
    owner:layout()
    eq(sibling.parent_data.offset.x, 20, 'dependent sibling follows changed width')
    eq(root.size.width, 30)
end)

F.test('automatic boundaries honor loose independence, same-constraint changes and resize', function ()
    local leaf = Node()
    local root = Node()
    root:adopt_child(leaf)
    local uses_size = false
    local constraints = Constraints.loose(100, 40)
    root.__perform_layout = function (self)
        self.layouts = self.layouts + 1
        self.size = Size(100, 40)
        leaf:layout(constraints, uses_size)
        leaf.parent_data.offset = Offset(uses_size and 100 - leaf.size.width or 0, 0)
    end
    local owner = RenderOwner(root)
    owner:set_viewport(Constraints.tight(100, 40))
    owner:layout()
    leaf.desired = 20
    leaf:mark_needs_layout()
    owner:layout()
    eq(root.layouts, 1, 'loose child with an independent parent runs locally')
    eq(leaf.layouts, 2)
    uses_size = true
    root:mark_needs_layout()
    owner:layout()
    eq(leaf.layouts, 2, 'unchanged constraints can retain layout when dependency changes')
    leaf.desired = 30
    leaf:mark_needs_layout()
    owner:layout()
    eq(root.layouts, 3, 'same-constraint dependency change propagates')
    eq(leaf.parent_data.offset.x, 70, 'dependent parent updates placement')

    leaf.__perform_resize = function (self)
        self.size = Size(40, 10)
    end
    leaf:set_sized_by_parent(true)
    owner:layout()
    eq(root.layouts, 4, 'resize protocol change first updates the parent')
    eq(leaf.parent_data.offset.x, 60)
    leaf.desired = 15
    leaf:mark_needs_layout()
    owner:layout()
    eq(root.layouts, 4, 'sized-by-parent child runs local layout under loose constraints')
    eq(leaf.size.width, 40, 'resize owns the reported size')
    leaf:set_sized_by_parent(false)
    owner:layout()
    eq(root.layouts, 5, 'returning to dependent layout repositions the child')
    eq(leaf.size.width, 15)
    eq(leaf.parent_data.offset.x, 85)

    constraints = Constraints.tight(50, 10)
    root:mark_needs_layout()
    owner:layout()
    leaf:mark_needs_layout()
    owner:layout()
    eq(root.layouts, 6, 'tight child isolates even when the parent reads size')
    eq(leaf.size.width, 50)
    ok(root:isolates_layout(), 'root owns its layout boundary')
    owner:dispose()
end)

F.test('tight wrapper around Align updates internal child placement', function ()
    local leaf = Node()
    local align = RenderAlign(Offset(1, 0), leaf)
    local boundary = RenderRelayoutBoundary(align)
    local owner = RenderOwner(boundary)
    owner:set_viewport(Constraints.tight(50, 20))
    owner:layout()
    eq(leaf.parent_data.offset.x, 40)
    leaf.desired = 20
    leaf:mark_needs_layout()
    owner:layout()
    eq(leaf.parent_data.offset.x, 30)
end)

F.test('constraint values detect mutation and equal fresh values remain clean', function ()
    local node = Node()
    local constraints = Constraints.tight(10, 10)
    node:layout(constraints)
    node:layout(Constraints.tight(10, 10))
    eq(node.layouts, 1)
    constraints.min_width, constraints.max_width = 20, 20
    node:layout(constraints)
    eq(node.size.width, 20)
    eq(node.layouts, 2)
end)

F.test('layout failure retries and paint redirty survives the pass', function ()
    local node = Node()
    local boundary = RenderRelayoutBoundary(node)
    local owner = RenderOwner(boundary)
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    node.fail = true
    node:mark_needs_layout()
    ok(not pcall(function () owner:layout() end))
    node.fail = false
    owner:layout()
    eq(node.layouts, 3)
    node.redirty = true
    owner:paint(RecordCanvas())
    ok(owner:needs_paint(), 'paint callback requests next pass')
    ok(node.needs_paint)
end)

F.test('queued detach and owner transfer cannot lay out the old tree', function ()
    local leaf = Node()
    local boundary = RenderRelayoutBoundary(leaf)
    local owner = RenderOwner(boundary)
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    leaf:mark_needs_layout()
    owner:set_root(nil)
    owner:layout()
    eq(leaf.layouts, 1)
    local next_owner = RenderOwner(boundary)
    next_owner:set_viewport(Constraints.tight(30, 30))
    next_owner:layout()
    eq(leaf.layouts, 2)
    eq(boundary.size.width, 30)
end)

F.test('boundary public collectors preserve identity and caller options', function ()
    local widget = require('src.widgets.relayout_boundary').RelayoutBoundary
    local options = { key = 'boundary' }
    local description = widget(options)
    eq(options.child, nil)
    eq(description.key, options.key)
    eq(require('widgets').RelayoutBoundary, widget)
    eq(require('material').RelayoutBoundary, widget)
    eq(require('render').RenderRelayoutBoundary, RenderRelayoutBoundary)
    eq(require('src.render.pipeline_owner').PipelineOwner, RenderOwner)
end)

local function decoration()
    return decorated_mod.RenderDecoratedBox(decorated_mod.Decoration({ color = Color(1, 0, 0, 1), radius = 2 }))
end

F.section('runtime: retained repaint boundary')

F.test('clean sibling retains complete ASS across Canvas reset', function ()
    local first, second = decoration(), decoration()
    local a, b = RenderRepaintBoundary(first), RenderRepaintBoundary(second)
    local root = RenderObject()
    root:adopt_child(a)
    root:adopt_child(b)
    a:layout(Constraints.tight(20, 20))
    b:layout(Constraints.tight(20, 20))
    local owner = RenderOwner(root)
    owner:set_viewport(Constraints.tight(40, 20))
    owner:layout()
    local canvas = AssCanvas()
    owner:paint(canvas)
    local expected = canvas:text()
    local calls = 0
    local mt = assert(debug.getmetatable(Paint))
    local original = mt.__call
    mt.__call = function (...)
        calls = calls + 1
        return original(...)
    end
    second:mark_needs_paint()
    canvas:reset()
    owner:paint(canvas)
    mt.__call = original
    eq(calls, 1, 'only dirty sibling constructs a Paint')
    eq(canvas:text(), expected, 'both static and refreshed events remain')
    ok(owner._retained_bytes > 0, 'owner accounts retained data')
    owner:dispose()
    eq(owner._retained_bytes, 0, 'detach releases retained data')
end)

F.test('mutable decoration source and ancestor offset are fresh', function ()
    local child = decoration()
    local boundary = RenderRepaintBoundary(child)
    local root = RenderOffsetBox(Offset(0, 0), boundary)
    local owner = RenderOwner(root)
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    local canvas = AssCanvas()
    owner:paint(canvas)
    local old = canvas:text()
    local color = assert(child.decoration.color)
    color.r = 0
    color.g = 1
    owner:mark_needs_paint()
    canvas:reset()
    owner:paint(canvas)
    ok(canvas:text() ~= old, 'direct mutable color is observed')
    root:set_offset(Offset(3, 4))
    canvas:reset()
    owner:paint(canvas)
    local expected = AssCanvas()
    root:paint(expected, Offset.zero())
    eq(canvas:text(), expected:text(), 'effective placement is current')
end)

F.test('nested inner updates invalidate outer output and retain event order', function ()
    local child = decoration()
    local inner = RenderRepaintBoundary(child)
    local outer = RenderRepaintBoundary(inner)
    local owner = RenderOwner(outer)
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    local canvas = AssCanvas()
    owner:paint(canvas)
    local old = canvas:text()
    child:set_decoration(decorated_mod.Decoration({ color = Color(0, 0, 1, 1) }))
    canvas:reset()
    owner:paint(canvas)
    ok(canvas:text() ~= old, 'outer uses updated inner output')
    local expected = AssCanvas()
    RenderObject.paint(child, expected, Offset.zero())
    eq(canvas:text(), expected:text())
end)

F.test('custom painter uses its real Canvas on every requested frame', function ()
    local calls = 0
    local custom = RenderCustomPaint(function (canvas)
        calls = calls + 1
        ok(canvas.__class == AssCanvas, 'custom painter retains backend identity')
    end)
    local owner = RenderOwner(RenderRepaintBoundary(custom))
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    local canvas = AssCanvas()
    owner:paint(canvas)
    owner:mark_needs_paint()
    canvas:reset()
    owner:paint(canvas)
    eq(calls, 2, 'unknown closure is not cached')
end)

F.test('Record replay keeps semantic operations and widget identity', function ()
    local child = decoration()
    local boundary = RenderRepaintBoundary(child)
    boundary:layout(Constraints.tight(20, 20))
    local canvas = RecordCanvas()
    boundary:paint(canvas, Offset.zero())
    local count = #canvas.ops
    canvas:reset()
    boundary:paint(canvas, Offset.zero())
    eq(#canvas.ops, count, 'logical operations repeat after reset')
    local expected, actual = AssCanvas(), AssCanvas()
    for _, op in ipairs(canvas.ops) do
        actual[op.name](actual, unpack(op, 1, op.n))
    end
    RenderObject.paint(child, expected, Offset.zero())
    eq(actual:text(), expected:text())
    eq(require('widgets').RepaintBoundary, require('src.widgets.repaint_boundary').RepaintBoundary)
    eq(require('render').RenderRepaintBoundary, RenderRepaintBoundary)
end)

F.test('unsupported overridden paint and backend preserve full drawing', function ()
    local child = decoration()
    local calls = 0
    local original = child.paint
    child.paint = function (self, ...)
        calls = calls + 1
        return original(self, ...)
    end
    local boundary = RenderRepaintBoundary(child)
    boundary:layout(Constraints.tight(20, 20))
    local canvas = AssCanvas()
    boundary:paint(canvas, Offset.zero())
    canvas:reset()
    boundary:paint(canvas, Offset.zero())
    eq(calls, 2, 'overridden entry stays uncached')
    child.paint = nil
    canvas._retained_state = function () return nil end
    boundary:paint(canvas, Offset.zero())
    ok(#canvas:text() > 0, 'unknown capability still paints')
end)

F.test('paint failure and replay failure retain retry without partial cache', function ()
    local child = decoration()
    local boundary = RenderRepaintBoundary(child)
    local owner = RenderOwner(boundary)
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    local canvas = AssCanvas()
    local draw = canvas.draw_rrect
    canvas.draw_rrect = function () error('backend failure') end
    ok(not pcall(function () owner:paint(canvas) end), 'first record failed')
    ok(owner:needs_paint(), 'failed record retries')
    canvas.draw_rrect = draw
    canvas:reset()
    owner:paint(canvas)
    owner:mark_needs_paint()
    canvas.draw_rrect = function () error('replay failure') end
    ok(not pcall(function () owner:paint(canvas) end), 'replay failed')
    canvas.draw_rrect = draw
    canvas:reset()
    owner:paint(canvas)
    ok(#canvas:text() > 0, 'retry redraws complete output')
end)

F.test('capacity fallback and empty root release owner resources', function ()
    local root = RenderObject()
    for _ = 1, 300 do
        local child = decoration()
        child:layout(Constraints.tight(20, 20))
        root:adopt_child(child)
    end
    local owner = RenderOwner(RenderRepaintBoundary(root))
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    local canvas = AssCanvas()
    owner:paint(canvas)
    eq(#canvas.events, 300, 'over capacity output is complete')
    eq(owner._retained_bytes, 0, 'over capacity data is not retained')
    owner:set_root(nil)
    canvas:reset()
    owner:paint(canvas)
    eq(canvas:text(), '', 'empty tree has no stale fragment')
end)

F.test('local queue preserves tree order and dirtied-during-layout work', function ()
    local a, b = Node(), Node()
    local first, second = RenderRelayoutBoundary(a), RenderRelayoutBoundary(b)
    local root = RenderObject()
    root:adopt_child(first)
    root:adopt_child(second)
    local order = {}
    ---@param self        elxosc.RenderObject
    ---@param constraints elxosc.Constraints
    root.__perform_layout = function (self, constraints)
        self.size = constraints:smallest()
        first:layout(Constraints.tight(20, 20))
        second:layout(Constraints.tight(20, 20))
    end
    local owner = RenderOwner(root)
    owner:set_viewport(Constraints.tight(40, 20))
    owner:layout()
    local perform = Node.__perform_layout
    a.__perform_layout = function (self)
        order[#order + 1] = 'a'
        perform(self)
        if #order == 1 then
            self:mark_needs_layout()
        end
    end
    b.__perform_layout = function (self)
        order[#order + 1] = 'b'
        perform(self)
    end
    b:mark_needs_layout()
    a:mark_needs_layout()
    owner:layout()
    eq(table.concat(order), 'ab', 'same-depth work follows child order')
    ok(owner:needs_layout(), 'redirty survives snapshot flush')
    owner:layout()
    eq(table.concat(order), 'aba', 'redirty processed in next flush')
end)

F.test('mutating exported Record operations cannot poison retained state', function ()
    local child = decoration()
    local boundary = RenderRepaintBoundary(child)
    boundary:layout(Constraints.tight(20, 20))
    local canvas = RecordCanvas()
    boundary:paint(canvas, Offset.zero())
    canvas:reset()
    boundary:paint(canvas, Offset.zero())
    assert(canvas.ops[1])[1].left = 100
    canvas:reset()
    boundary:paint(canvas, Offset.zero())
    eq(assert(canvas.ops[1])[1].left, 0, 'private geometry remains independent')
end)

F.test('root boundary redirty waits for the next owner flush', function ()
    local leaf = Node()
    local boundary = RenderRelayoutBoundary(leaf)
    local owner = RenderOwner(boundary)
    owner:set_viewport(Constraints.tight(20, 20))
    owner:layout()
    local perform = Node.__perform_layout
    leaf.__perform_layout = function (self)
        perform(self)
        if self.layouts == 2 then
            self:mark_needs_layout()
        end
    end
    leaf:mark_needs_layout()
    owner:layout()
    eq(leaf.layouts, 2, 'root traversal does not run snapshot item again')
    owner:layout()
    eq(leaf.layouts, 3, 'next flush retries dirtied root')
end)

F.test('known value method overrides fall back instead of replaying old data', function ()
    local child = decoration()
    local color = assert(child.decoration.color)
    rawset(color, 'custom', function () return 1 end)
    local boundary = RenderRepaintBoundary(child)
    boundary:layout(Constraints.tight(20, 20))
    local canvas = AssCanvas()
    boundary:paint(canvas, Offset.zero())
    canvas:reset()
    boundary:paint(canvas, Offset.zero())
    ok(#canvas:text() > 0, 'unsupported nested value is fully drawn')
end)

F.test('frame composition updates only the dirty layer and keeps draw order', function ()
    local calls = { before = 0, content = 0, after = 0 }
    local tint = Color(0, 1, 0, 1)
    local bad = false
    local again = false
    local content = RenderCustomPaint()
    content.draw = function (canvas, offset)
        calls.content = calls.content + 1
        if bad then
            error('layer painter failed')
        end
        canvas:draw_rect(Rect.from_ltwh(offset.x, offset.y, 5, 5), Paint(tint))
        if again then
            again = false
            content:mark_needs_paint()
        end
    end
    local inner = RenderRepaintBoundary(content)
    local motion = RenderOffsetBox(Offset(2, 3), inner)
    local outer = RenderRepaintBoundary(motion)
    local opacity = RenderOpacity(0.5, outer)
    local front = RenderCustomPaint(function (canvas, offset)
        calls.after = calls.after + 1
        canvas:draw_rect(Rect.from_ltwh(offset.x, offset.y, 2, 3), Paint(Color(0, 0, 1, 1)))
    end)
    local root = RenderCustomPaint(function (canvas, offset)
        calls.before = calls.before + 1
        canvas:draw_rect(Rect.from_ltwh(offset.x, offset.y, 6, 7), Paint(Color(1, 0, 0, 1)))
    end)
    root:set_children({ opacity, front })
    local owner = RenderOwner(root)
    owner:enable_paint_layers()
    owner:set_viewport(Constraints.tight(20, 20))
    owner:flush_layout()
    local canvas = AssCanvas()
    owner:flush_paint(canvas)
    local before, original_content, after = unpack(canvas.events)
    eq(#canvas.events, 3)
    local direct = AssCanvas()
    root:paint(direct, Offset.zero())
    eq(canvas:text(), direct:text(), 'initial layer output matches direct rendering')
    calls.before, calls.content, calls.after = 0, 0, 0
    local region = owner:region_snapshot()
    tint = Color(1, 1, 1, 1)
    content:mark_needs_paint()
    ok(not root.needs_paint and not outer.needs_paint, 'dirty stops at the inner boundary')
    canvas:reset()
    owner:flush_paint(canvas)
    eq(calls.before, 0)
    eq(calls.after, 0)
    eq(calls.content, 1)
    eq(canvas.events[1], before)
    ok(canvas.events[2] ~= original_content, 'updated layer stays between its siblings')
    eq(canvas.events[3], after)
    eq(owner:region_snapshot(), region)

    motion:set_offset(Offset(4, 7))
    canvas:reset()
    owner:flush_paint(canvas)
    eq(calls.before, 0, 'ancestor layer does not reach the root')
    eq(calls.content, 1, 'changed translation reuses the clean inner layer')

    bad = true
    content:mark_needs_paint()
    canvas:reset()
    F.raises(function () owner:flush_paint(canvas) end, 'layer painter failed', 'failed recording surfaces the error')
    ok(owner:needs_paint(), 'failed recording stays pending')
    eq(#canvas.events, 0, 'failed recording does not produce a partial composition')
    bad = false
    again = true
    owner:flush_paint(canvas)
    ok(owner:needs_paint(), 'dirtied during recording requests a later paint')
    canvas:reset()
    owner:flush_paint(canvas)
    ok(not owner:needs_paint())

    opacity:set_hidden(true)
    canvas:reset()
    owner:flush_paint(canvas)
    eq(#canvas.events, 2, 'hidden subtree is omitted')
    opacity:set_hidden(false)
    canvas:reset()
    owner:flush_paint(canvas)
    eq(#canvas.events, 3, 'restored subtree paints')
    root:remove_child(opacity)
    content:mark_needs_paint()
    owner:flush_layout()
    canvas:reset()
    owner:flush_paint(canvas)
    eq(#canvas.events, 2, 'removed boundary cannot contribute stale content')
    owner:dispose()
end)
