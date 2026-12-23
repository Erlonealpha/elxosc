-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Render tree node (Flutter's `RenderObject` + `RenderBox`, merged).
--
-- Layout follows Flutter's protocol exactly: the parent passes `Constraints`
-- down, the child computes a `Size` up, and the parent decides where the child
-- sits (via `child.parent_data.offset`). Nodes are mutable and survive between
-- frames; they recompute only when marked dirty.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local color_mod = require 'src.foundation.color'
local geometry = require 'src.foundation.geometry'
local transform_mod = require 'src.foundation.transform'
local pointer_event = require 'src.foundation.pointer_event'
local paint_mod = require 'src.painting.paint'
local painting_context = require 'src.render.painting_context'

local math = math

local Color = color_mod.Color
local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Matrix2D = transform_mod.Matrix2D
local Paint = paint_mod.Paint
local Style = paint_mod.Style
local legacy_pointer_data = pointer_event.legacy_data
local PaintingContext = painting_context.PaintingContext
local table = table
local ipairs = ipairs
local pcall = pcall
local error = error
local huge = math.huge
local raise = std.raise

local DEBUG_CONTAINER_BOUNDS_PAINT = Paint(Color.rgba255(255, 80, 200, 110), Style.STROKE, 1)
local DEBUG_LEAF_BOUNDS_PAINT = Paint(Color.rgba255(0, 230, 255, 190), Style.STROKE, 1)
local DEBUG_LEAF_CENTER_PAINT = Paint(Color.rgba255(255, 220, 40, 120), Style.STROKE, 1)

---@class mod.src.render.render_object
local M = {}

---@alias FlexFit
--- | 'tight'
--- | 'loose'

--- Per-child layout data written by the parent (Flutter's `BoxParentData`).
---@class BoxParentData
---@field offset     Offset
---@field flex       number?  main-axis flex weight (see RenderFlex)
---@field fit        FlexFit? flex fit (see RenderFlex)
---@field positioned boolean? root-relative Stack parent data
---@field left       number?
---@field top        number?
---@field right      number?
---@field bottom     number?
---@field width      number?
---@field height     number?

---@class PointerRegion
---@field node  RenderObject
---@field rect  Rect         root-space input bounds
---@field down  boolean
---@field wheel boolean

---@class DispatchResult
---@field handled          boolean whether a node handled the event
---@field capture          boolean whether a down event requests pointer capture
---@field stop_propagation boolean whether ancestor dispatch should stop

---@class RenderObject: std.object
---@field parent                        RenderObject?
---@field owner                         RenderOwner?
---@field parent_data                   BoxParentData
---@field size                          Size
---@field constraints                   Constraints?
---@field needs_layout                  boolean
---@field needs_paint                   boolean
---@field is_repaint_boundary           boolean
---@field _children                     RenderObject[]
---@field private _layout_values        number[]?
---@field _layout_pass                  integer                    internal layout entry generation
---@field sized_by_parent               boolean
---@field _parent_uses_size             boolean
---@field private _last_sized_by_parent boolean?
---@field _release_retained             (fun(self: RenderObject))? internal repaint capability
---@overload fun(): self
local RenderObject = std.class.new('RenderObject')

function RenderObject:__init()
    self.parent = nil
    self.owner = nil
    self.parent_data = { offset = Offset.zero() }
    self.size = Size(0, 0)
    self.constraints = nil
    self.needs_layout = true
    self.needs_paint = true
    self.is_repaint_boundary = false
    self._children = {}
    self._layout_values = nil
    self._layout_pass = 0
    self.sized_by_parent = false
    self._parent_uses_size = true
end

---@return RenderObject[]
function RenderObject:children()
    return self._children
end

---@param child RenderObject
---@return self
function RenderObject:adopt_child(child)
    child.parent = self
    if child.parent_data == nil then
        child.parent_data = { offset = Offset.zero() }
    end
    self._children[#self._children + 1] = child
    child:_set_owner(self.owner)
    self:mark_needs_layout()
    return self
end

---@param child RenderObject
function RenderObject:remove_child(child)
    for i, candidate in ipairs(self._children) do
        if candidate == child then
            table.remove(self._children, i)
            child.parent = nil
            child:_set_owner(nil)
            self:mark_needs_layout()
            return
        end
    end
end

--- Replace the whole child list, keeping the given order and detaching the
--- children that were dropped. A no-op (and no relayout) when the list is
--- already identical, which is what makes repeated builds cheap.
---@param list RenderObject[]
function RenderObject:set_children(list)
    local current = self._children
    if #current == #list then
        local same = true
        for i = 1, #list do
            if current[i] ~= list[i] then
                same = false
                break
            end
        end
        if same then
            return
        end
    end
    for _, child in ipairs(current) do
        local kept = false
        for i = 1, #list do
            if list[i] == child then
                kept = true
                break
            end
        end
        if not kept then
            child.parent = nil
            child:_set_owner(nil)
        end
    end
    local next_children = {}
    for i, child in ipairs(list) do
        child.parent = self
        child:_set_owner(self.owner)
        next_children[i] = child
    end
    self._children = next_children
    self:mark_needs_layout()
end

---@param owner RenderOwner?
function RenderObject:_set_owner(owner)
    if self.owner ~= owner and self.owner then
        self.owner:cancel_local_layout(self)
        self.owner:forget_paint_layer(self)
    end
    if self.owner ~= owner then
        self.needs_layout = true
        self.needs_paint = true
    end
    self.owner = owner
    for _, child in ipairs(self._children) do
        child:_set_owner(owner)
    end
end

-- == layout ===============================================================

--- Lay this node (and its subtree) out under `constraints`. A node whose
--- constraints are unchanged and that is not dirty is left untouched.
---@param constraints      Constraints
---@param parent_uses_size boolean?    defaults to true for existing Lua callers
function RenderObject:layout(constraints, parent_uses_size)
    self._parent_uses_size = parent_uses_size ~= false
    if not self.needs_layout and self._last_sized_by_parent == self.sized_by_parent
        and self:layout_constraints_match(constraints) then
        return
    end
    self.constraints = constraints
    self._layout_pass = self._layout_pass + 1
    self.needs_layout = false
    self.needs_paint = true
    if self.owner and self.owner:uses_paint_layers() then
        self:mark_needs_paint()
    end
    local sized_by_parent = self.sized_by_parent
    local ok, failure
    if sized_by_parent then
        ok, failure = pcall(self._layout_with_resize, self, constraints)
    else
        ok, failure = pcall(self.__perform_layout, self, constraints)
    end
    if not ok then
        self.needs_layout = true
        error(failure, 0)
    end
    local size = constraints:constrain_size(self.size)
    -- Flutter cannot render infinite geometry; the doc's Example 16 (an
    -- unbounded `Container(width: infinity)`) and Example 22 (`FittedBox` of an
    -- infinite child) both surface this as an error.
    if size.width == huge or size.width == -huge or size.width ~= size.width or size.width < 0 then
        self.needs_layout = true
        raise(std.RuntimeError('BoxConstraints forces an infinite width'))
    end
    if size.height == huge or size.height == -huge or size.height ~= size.height or size.height < 0 then
        self.needs_layout = true
        raise(std.RuntimeError('BoxConstraints forces an infinite height'))
    end
    self.size = size
    self._last_sized_by_parent = sized_by_parent
    local values = self._layout_values or {}
    values[1], values[2] = constraints.min_width, constraints.max_width
    values[3], values[4] = constraints.min_height, constraints.max_height
    self._layout_values = values
end

---@param constraints Constraints
function RenderObject:_layout_with_resize(constraints)
    self:__perform_resize(constraints)
    local size = self.size
    self:__perform_layout(constraints)
    self.size = size
end

--- Compare the last successful constraint values, including reused mutable objects.
---@param constraints Constraints
---@return boolean
function RenderObject:layout_constraints_match(constraints)
    local values = self._layout_values
    return values ~= nil and values[1] == constraints.min_width and values[2] == constraints.max_width
        and values[3] == constraints.min_height and values[4] == constraints.max_height
end

--- Decide whether a child can run layout without rebuilding its parent's geometry.
---@return boolean
function RenderObject:isolates_layout()
    local values = self._layout_values
    if not values or not self.constraints or not self:layout_constraints_match(self.constraints) then
        return false
    end
    local tight = values[1] == values[2] and values[3] == values[4] and values[2] < huge and values[4] < huge
    return self.parent == nil or not self._parent_uses_size or self.sized_by_parent or tight
end

--- This step runs before child layout for nodes whose size depends only on constraints.
---@param constraints Constraints
function RenderObject:__perform_resize(constraints)
    self.size = constraints:smallest()
end

---@param value boolean
function RenderObject:set_sized_by_parent(value)
    if self.sized_by_parent == value then
        return
    end
    self.sized_by_parent = value
    self.needs_layout = true
    if self.parent then
        self.parent:mark_needs_layout()
    else
        self:mark_needs_layout()
    end
end

--- Subclasses set `self.size` here (and lay out their children).
---@param constraints Constraints
function RenderObject:__perform_layout(constraints)
    self.size = constraints:constrain_size(self.size)
end

-- == painting =============================================================

---@param canvas Canvas | PaintingContext
---@param offset Offset                   top-left of this node in canvas space
function RenderObject:paint(canvas, offset)
    ---@type PaintingContext
    local context
    if canvas.canvas == nil then
        context = PaintingContext(
            canvas --[[@as Canvas]]
        )
    else
        context = canvas --[[@as PaintingContext]]
    end
    ---@cast context PaintingContext
    self.needs_paint = false
    local ok, failure = pcall(self.__paint, self, context, offset)
    if not ok then
        self:mark_needs_paint()
        error(failure, 0)
    end
    if self.owner and self.owner._debug_paint_bounds then
        local width = self.size.width
        local height = self.size.height
        if width > 0 and height > 0 then
            local is_leaf = #self._children == 0
            context:draw_rect(
                Rect.from_ltwh(offset.x, offset.y, width, height),
                is_leaf and DEBUG_LEAF_BOUNDS_PAINT or DEBUG_CONTAINER_BOUNDS_PAINT
            )
            if is_leaf and height >= 10 and height <= 160 then
                local center_y = offset.y + height * 0.5
                context:draw_line(
                    Offset(offset.x, center_y), Offset(offset.x + width, center_y), DEBUG_LEAF_CENTER_PAINT
                )
            end
        end
    end
end

--- Default paints nothing but the children. Subclasses draw their own content
--- first, then call `self:paint_children(canvas, offset)`.
---@param canvas PaintingContext
---@param offset Offset
function RenderObject:__paint(canvas, offset)
    self:paint_children(canvas, offset)
end

---@param canvas PaintingContext
---@param offset Offset
function RenderObject:paint_children(canvas, offset)
    canvas:paint_children(self._children, offset)
end

---@param child RenderObject
---@return Matrix2D?
function RenderObject:child_paint_transform(child)
    local offset = child.parent_data.offset
    return Matrix2D.translation(offset.x, offset.y)
end

--- Map coordinates into a paint ancestor, using the same transforms as child painting.
---@param ancestor RenderObject
---@return Matrix2D?
function RenderObject:paint_transform_to(ancestor)
    local current = self
    local transform = Matrix2D.identity()
    while current ~= ancestor do
        local parent = current.parent
        local step = parent and parent:child_paint_transform(current)
        if not parent or not step then
            return nil
        end
        transform = step:multiply(transform)
        current = parent
    end
    return transform
end

-- == hit testing ==========================================================

---@param position Offset #in this node's coordinate space
---@return RenderObject? the deepest node under the point, or nil
function RenderObject:hit_test(position)
    if not self:__hit_test_bounds(position) then
        return nil
    end
    for i = #self._children, 1, -1 do
        local child = self._children[i]
        local local_pos = position
        if child.parent_data and child.parent_data.offset then
            local_pos = (position - child.parent_data.offset) --[[@as Offset]]
        end
        local hit = child:hit_test(local_pos)
        if hit then
            return hit
        end
    end
    return self
end

---@param position Offset
---@return boolean
function RenderObject:__hit_test_bounds(position)
    return position.x >= 0 and position.y >= 0 and position.x < self.size.width and position.y < self.size.height
end

--- Nodes containing `point`, deepest first, each paired with the point
--- converted into that node's local coordinate space.
---@param point Offset
---@param out   { node: RenderObject, point: Offset } []?
---@return { node: RenderObject, point: Offset } []
function RenderObject:pointer_path(point, out)
    out = out or {}
    if not self:__hit_test_bounds(point) then
        return out
    end
    for i = #self._children, 1, -1 do
        local child = self._children[i]
        local local_point = point
        if child.parent_data and child.parent_data.offset then
            local_point = (point - child.parent_data.offset) --[[@as Offset]]
        end
        if child:__hit_test_bounds(local_point) then
            child:pointer_path(local_point, out)
            break
        end
    end
    out[#out + 1] = { node = self, point = point }
    return out
end

--- Collect interactive regions in root coordinates. Host input code can use the
--- result to constrain mpv sections without making the render layer depend on
--- mpv. Subclasses with paint/input transforms override this method to compose
--- their local-to-parent mapping.
---@param out           PointerRegion[]?
---@param local_to_root Matrix2D?
---@param ancestor_clip Rect?            internal ancestor clipping bounds
---@return PointerRegion[]
function RenderObject:collect_pointer_regions(out, local_to_root, ancestor_clip)
    out = out or {}
    local_to_root = local_to_root or Matrix2D.identity()

    self:_append_pointer_region(out, local_to_root, ancestor_clip)

    local child_clip = #self._children > 0 and self:_pointer_child_clip(local_to_root, ancestor_clip) or nil
    for _, child in ipairs(self._children) do
        local child_offset = child.parent_data and child.parent_data.offset or Offset.zero()
        local child_mapping = local_to_root
        if child_offset.x == 0 and child_offset.y == 0
            and child.collect_pointer_regions == child._clipped_region_collector and local_to_root.multiply
                == Matrix2D.multiply then
            -- Built-in collectors only read the incoming mapping. Custom ones
            -- still receive an independent matrix through their legacy path.
        elseif local_to_root.multiply == Matrix2D.multiply then
            local a, b, c, d = local_to_root.a, local_to_root.b, local_to_root.c, local_to_root.d
            child_mapping = Matrix2D(
                a * 1 + c * 0, b * 1 + d * 0, a * 0 + c * 1, b * 0 + d * 1,
                a * child_offset.x + c * child_offset.y + local_to_root.tx,
                b * child_offset.x + d * child_offset.y + local_to_root.ty
            )
        else
            child_mapping = local_to_root:multiply(Matrix2D.translation(child_offset.x, child_offset.y))
        end
        child:_collect_clipped_pointer_regions(out, child_mapping, child_clip)
    end
    return out
end

---@param local_to_root Matrix2D
---@param ancestor_clip Rect?
---@return Rect
function RenderObject:_pointer_child_clip(local_to_root, ancestor_clip)
    local clip = local_to_root:transform_rect(self:input_region_rect())
    return ancestor_clip and clip:intersect(ancestor_clip) or clip
end

---@param out           PointerRegion[]
---@param local_to_root Matrix2D
---@param ancestor_clip Rect?
function RenderObject:_collect_clipped_pointer_regions(out, local_to_root, ancestor_clip)
    if self.collect_pointer_regions == self._clipped_region_collector then
        self:collect_pointer_regions(out, local_to_root, ancestor_clip)
        return
    end
    -- Custom collectors keep their existing two-argument behavior.
    local start = #out
    self:collect_pointer_regions(out, local_to_root)
    if ancestor_clip then
        for index = #out, start + 1, -1 do
            local rect = out[index].rect:intersect(ancestor_clip)
            if rect:is_empty() then
                table.remove(out, index)
            else
                out[index].rect = rect
            end
        end
    end
end
RenderObject._clipped_region_collector = RenderObject.collect_pointer_regions

---@param out           PointerRegion[]
---@param local_to_root Matrix2D
---@param ancestor_clip Rect?
function RenderObject:_append_pointer_region(out, local_to_root, ancestor_clip)
    local wants_down = self:wants_pointer('down') or self:wants_pointer('up')
    local wants_wheel = self:wants_pointer('wheel')
    if not wants_down and not wants_wheel then
        return
    end
    local rect = local_to_root:transform_rect(self:input_region_rect())
    if ancestor_clip then
        rect = rect:intersect(ancestor_clip)
    end
    if rect:is_empty() then
        return
    end
    out[#out + 1] = { node = self, rect = rect, down = wants_down, wheel = wants_wheel }
end

---@param out           PointerRegion[]
---@param start         integer         number of entries already present before this node's children
---@param local_to_root Matrix2D
function RenderObject:_clip_pointer_regions(out, start, local_to_root)
    if #out == start then
        return
    end
    local clip = local_to_root:transform_rect(self:input_region_rect())
    for index = #out, start + 1, -1 do
        local rect = out[index].rect:intersect(clip)
        if rect:is_empty() then
            table.remove(out, index)
        else
            out[index].rect = rect
        end
    end
end

---@return Rect
function RenderObject:input_region_rect()
    return Rect.from_offset_size(Offset.zero(), self.size)
end

-- == pointer events =======================================================

--- Hook invoked by `RenderOwner:dispatch_pointer_result`. `point` is in this
--- node's local space; `event.point` remains in root space. Return a boolean
--- for the legacy contract or a DispatchResult to separate handling, capture,
--- and propagation. The default adapts to `on_pointer`.
---@param event PointerEvent
---@param point Offset?
---@return boolean | DispatchResult | nil
function RenderObject:on_pointer_event(event, point)
    local handled = self:on_pointer(event.type, point, legacy_pointer_data(event))
    return handled and true or false
end

--- Legacy pointer hook retained for existing RenderObject implementations.
---@param event PointerEvents
---@param point Offset?
---@param data  any?          wheel delta
---@return boolean handled
function RenderObject:on_pointer(event, point, data)
    return false
end

--- Observe real movement within the hover path, independently of capture.
--- This hook does not handle or retarget the captured pointer sequence.
---@param point Offset
---@param event PointerEvent
function RenderObject:on_hover_move(point, event)
end

--- Whether this node cares about `event`; the host uses it to decide which
--- mpv key bindings to enable while the cursor is over this subtree.
---@param event PointerEvents
---@return boolean
function RenderObject:wants_pointer(event)
    return false
end

-- == dirty tracking =======================================================

--- Call when paint-only geometry or event eligibility changes.
function RenderObject:mark_needs_input()
    if self.owner then
        self.owner:mark_needs_input()
    end
end

function RenderObject:mark_needs_layout()
    self.needs_layout = true
    self.needs_paint = true
    if self.owner and self:isolates_layout() then
        self.owner:schedule_local_layout(self)
        return
    end
    local parent = self.parent
    if parent then
        parent:mark_needs_layout()
    elseif self.owner then
        self.owner:mark_needs_layout()
    end
end

function RenderObject:mark_needs_paint()
    self.needs_paint = true
    local owner = self.owner
    if owner and owner:has_paint_layer(self) then
        owner:schedule_paint(self)
        return
    end
    local parent = self.parent
    if parent then
        parent:mark_needs_paint()
    elseif owner then
        owner:schedule_paint(self)
    end
end

--- Invalidate a property that is read when composing an established layer.
function RenderObject:mark_needs_composition()
    local owner = self.owner
    if owner and owner:has_paint_layer(self) then
        owner:schedule_paint_output()
    else
        self:mark_needs_paint()
    end
end

M.RenderObject = RenderObject

return M
