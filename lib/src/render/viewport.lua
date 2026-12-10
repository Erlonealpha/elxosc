-- Single-child finite viewport that separates viewport size from child extent,
-- clips paint and pointer routing to viewport bounds, and updates scroll offset
-- without triggering child relayout.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local transform_mod = require 'src.foundation.transform'
local constraints_mod = require 'src.layout.constraints'
local render_object = require 'src.render.render_object'
local context_mod = require 'src.render.painting_context'

local math = math
local max = math.max
local min = math.min
local huge = math.huge
local type = type
local raise = std.raise
local Offset = geometry.Offset
local Size = geometry.Size
local Rect = geometry.Rect
local Matrix2D = transform_mod.Matrix2D
local Constraints = constraints_mod.Constraints
local RenderObject = render_object.RenderObject

---@class mod.src.render.viewport
local M = {}

---@param value any
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= huge and value ~= -huge
end

---@class _RenderViewportOptions
---@field child              RenderObject?
---@field axis               ScrollAxis?
---@field scroll_offset      number?
---@field clip               boolean?
---@field on_metrics_changed (fun(viewport_dimension: number, content_dimension: number))?
---@field on_wheel           (fun(self: RenderViewport, delta: number, event: PointerEvent?): boolean | DispatchResult?)?

---@class RenderViewport: RenderObject
---@field axis                       ScrollAxis
---@field scroll_offset              number
---@field clip                       boolean
---@field on_metrics_changed         (fun(viewport_dimension: number, content_dimension: number))?
---@field on_wheel                   (fun(self: RenderViewport, delta: number, event: PointerEvent?): boolean | DispatchResult?)?
---@field content_dimension          number
---@field viewport_dimension         number
---@field private _effective_offset  number
---@field private _reported_viewport number?
---@field private _reported_content  number?
---@overload fun(options?: _RenderViewportOptions): self
local RenderViewport = std.class.new('RenderViewport', RenderObject)

---@param options _RenderViewportOptions?
function RenderViewport:__init(options)
    RenderObject.__init(self)
    options = options or {}
    local axis = options.axis or 'vertical'
    if axis ~= 'vertical' and axis ~= 'horizontal' then
        raise(std.ValueError("RenderViewport.axis must be 'vertical' or 'horizontal'"))
    end
    local scroll_offset = options.scroll_offset or 0
    if not is_finite(scroll_offset) or scroll_offset < 0 then
        raise(std.ValueError('RenderViewport.scroll_offset must be a finite non-negative number'))
    end
    self.axis = axis
    self.scroll_offset = scroll_offset
    self.clip = options.clip ~= false
    self.on_metrics_changed = options.on_metrics_changed
    self.on_wheel = options.on_wheel
    self.content_dimension = 0
    self.viewport_dimension = 0
    self._effective_offset = 0
    self._reported_viewport = nil
    self._reported_content = nil
    if options.child ~= nil then
        self:adopt_child(options.child)
    end
end

---@return number dx
---@return number dy
function RenderViewport:_scroll_translation()
    if self.axis == 'horizontal' then
        return -self._effective_offset, 0
    end
    return 0, -self._effective_offset
end

---@return number
function RenderViewport:max_scroll_extent()
    return max(0, self.content_dimension - self.viewport_dimension)
end

---@return number
function RenderViewport:effective_scroll_offset()
    return self._effective_offset
end

---@param axis ScrollAxis
function RenderViewport:set_axis(axis)
    if axis ~= 'vertical' and axis ~= 'horizontal' then
        raise(std.ValueError("RenderViewport.axis must be 'vertical' or 'horizontal'"))
    end
    if self.axis == axis then
        return
    end
    self.axis = axis
    self:mark_needs_layout()
    self:mark_needs_input()
end

---@param clip boolean
function RenderViewport:set_clip(clip)
    if type(clip) ~= 'boolean' then
        raise(std.TypeError('RenderViewport.clip must be a boolean'))
    end
    if self.clip == clip then
        return
    end
    self.clip = clip
    self:mark_needs_composition()
    self:mark_needs_input()
end

---@param offset number
function RenderViewport:set_scroll_offset(offset)
    if not is_finite(offset) or offset < 0 then
        raise(std.ValueError('RenderViewport.scroll_offset must be a finite non-negative number'))
    end
    local clamped = max(0, min(self:max_scroll_extent(), offset))
    if self.scroll_offset == offset and self._effective_offset == clamped then
        return
    end
    self.scroll_offset = offset
    if self._effective_offset ~= clamped then
        self._effective_offset = clamped
        self:mark_needs_composition()
        self:mark_needs_input()
    end
end

---@param callback(fun(self: RenderViewport, delta: number, event: PointerEvent?): boolean | DispatchResult?)?
function RenderViewport:set_on_wheel(callback)
    local had = self.on_wheel ~= nil
    local has = callback ~= nil
    self.on_wheel = callback
    if had ~= has then
        self:mark_needs_input()
    end
end

---@param constraints Constraints
function RenderViewport:__perform_layout(constraints)
    local child = self._children[1]
    if child == nil then
        self.size = constraints:constrain_size(Size.zero())
        self.viewport_dimension = self.axis == 'horizontal' and self.size.width or self.size.height
        self.content_dimension = 0
        self._effective_offset = 0
        self:_report_metrics()
        return
    end

    local child_constraints
    if self.axis == 'horizontal' then
        child_constraints = Constraints(0, huge, constraints.min_height, constraints.max_height)
    else
        child_constraints = Constraints(constraints.min_width, constraints.max_width, 0, huge)
    end

    child:layout(child_constraints, true)
    child.parent_data.offset = Offset.zero()

    local content_w, content_h = child.size.width, child.size.height
    self.size = constraints:constrain_size(Size(content_w, content_h))

    if self.axis == 'horizontal' then
        self.viewport_dimension = self.size.width
        self.content_dimension = content_w
    else
        self.viewport_dimension = self.size.height
        self.content_dimension = content_h
    end

    local max_extent = self:max_scroll_extent()
    self._effective_offset = max(0, min(max_extent, self.scroll_offset))
    self:_report_metrics()
end

function RenderViewport:_report_metrics()
    if self.on_metrics_changed == nil then
        return
    end
    if self._reported_viewport == self.viewport_dimension and self._reported_content == self.content_dimension then
        return
    end
    self._reported_viewport = self.viewport_dimension
    self._reported_content = self.content_dimension
    self.on_metrics_changed(self.viewport_dimension, self.content_dimension)
end

---@param _child RenderObject
---@return Matrix2D
function RenderViewport:child_paint_transform(_child)
    local dx, dy = self:_scroll_translation()
    return Matrix2D.translation(dx, dy)
end

---@param canvas PaintingContext
---@param offset Offset
function RenderViewport:__paint(canvas, offset)
    local child = self._children[1]
    if child == nil then
        return
    end
    local dx, dy = self:_scroll_translation()
    local clip_bounds = self.clip and Rect.from_offset_size(offset, self.size) or nil

    if canvas:is_recording_layers() then
        canvas:paint_child(child, Offset.zero(), function (target, paint)
            context_mod.with_canvas_save(target, function ()
                if clip_bounds ~= nil then
                    target:clip_rect(clip_bounds)
                end
                target:translate(offset.x + dx, offset.y + dy)
                paint()
            end)
        end)
        return
    end

    canvas:with_save(function ()
        if clip_bounds ~= nil then
            canvas:clip_rect(clip_bounds)
        end
        canvas:translate(offset.x + dx, offset.y + dy)
        canvas:paint_child(child, Offset.zero())
    end)
end

---@param position Offset
---@return RenderObject?
function RenderViewport:hit_test(position)
    if not self:__hit_test_bounds(position) then
        return nil
    end
    local child = self._children[1]
    if child ~= nil then
        local dx, dy = self:_scroll_translation()
        local child_pos = Offset(position.x - dx, position.y - dy)
        local hit = child:hit_test(child_pos)
        if hit ~= nil then
            return hit
        end
    end
    return self
end

---@param point Offset
---@param out   { node: RenderObject, point: Offset } []?
---@return { node: RenderObject, point: Offset } []
function RenderViewport:pointer_path(point, out)
    out = out or {}
    if not self:__hit_test_bounds(point) then
        return out
    end
    local child = self._children[1]
    if child ~= nil then
        local dx, dy = self:_scroll_translation()
        local child_point = Offset(point.x - dx, point.y - dy)
        if child:__hit_test_bounds(child_point) then
            child:pointer_path(child_point, out)
        end
    end
    out[#out + 1] = { node = self, point = point }
    return out
end

---@param out           PointerRegion[]?
---@param local_to_root Matrix2D?
---@param ancestor_clip Rect?
---@return PointerRegion[]
function RenderViewport:collect_pointer_regions(out, local_to_root, ancestor_clip)
    out = out or {}
    local_to_root = local_to_root or Matrix2D.identity()
    self:_append_pointer_region(out, local_to_root, ancestor_clip)
    local child = self._children[1]
    if child ~= nil then
        local child_clip = self:_pointer_child_clip(local_to_root, ancestor_clip)
        local dx, dy = self:_scroll_translation()
        local child_mapping = local_to_root:multiply(Matrix2D.translation(dx, dy))
        child:_collect_clipped_pointer_regions(out, child_mapping, child_clip)
    end
    return out
end

---@param event PointerEvents
---@return boolean
function RenderViewport:wants_pointer(event)
    return event == 'wheel' and self.on_wheel ~= nil
end

---@param event  PointerEvent
---@param _point Offset?
---@return boolean | DispatchResult?
function RenderViewport:on_pointer_event(event, _point)
    if event.type ~= 'wheel' or self.on_wheel == nil then
        return false
    end
    local delta
    if self.axis == 'horizontal' then
        delta = event.delta_x
        if delta == nil and event.delta_y ~= nil then
            delta = -event.delta_y
        end
    else
        delta = event.delta_y
    end
    if delta == nil then
        if type(event.data) == 'number' then
            delta = event.data
        elseif type(event.data) == 'table' then
            delta = self.axis == 'horizontal' and event.data.x or event.data.y
        end
    end
    if type(delta) ~= 'number' or delta == 0 then
        return false
    end
    return self.on_wheel(self, delta, event)
end

M.RenderViewport = RenderViewport

return M
