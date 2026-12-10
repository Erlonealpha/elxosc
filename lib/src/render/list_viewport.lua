-- Virtualized multi-child viewport for ListView / ListView.builder.
-- Layouts, paints, and hit-tests only mounted window items while maintaining
-- exact or estimated total scroll extent. Zero Material, zero mp.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local transform_mod = require 'src.foundation.transform'
local constraints_mod = require 'src.layout.constraints'
local render_object = require 'src.render.render_object'
local context_mod = require 'src.render.painting_context'

local ipairs = ipairs
local math = math
local max = math.max
local min = math.min
local huge = math.huge
local type = type
local raise = std.raise
local Offset = geometry.Offset
local Size = geometry.Size
local Rect = geometry.Rect
local EdgeInsets = geometry.EdgeInsets
local Matrix2D = transform_mod.Matrix2D
local Constraints = constraints_mod.Constraints
local RenderObject = render_object.RenderObject

---@class mod.src.render.list_viewport
local M = {}

---@param value any
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= huge and value ~= -huge
end

---@alias ListViewportMetricsCallback fun(viewport_dim: number, content_dim: number, measured: table<integer, number>, average_extent: number)
---@alias ListViewportWheelHandler fun(self: RenderListViewport, delta: number, event: PointerEvent?): boolean | DispatchResult?

---@class _RenderListViewportOptions
---@field axis              ScrollAxis?
---@field scroll_offset     number?
---@field clip              boolean?
---@field item_count        integer?
---@field item_extent       number?
---@field estimated_extent  number?
---@field padding           EdgeInsets?
---@field shrink_wrap       boolean?
---@field on_layout_metrics ListViewportMetricsCallback?
---@field on_wheel          ListViewportWheelHandler?

---@class RenderListViewport: RenderObject
---@field axis                      ScrollAxis
---@field scroll_offset             number
---@field clip                      boolean
---@field item_count                integer
---@field item_extent               number?
---@field estimated_extent          number
---@field padding                   EdgeInsets
---@field shrink_wrap               boolean
---@field on_layout_metrics         ListViewportMetricsCallback?
---@field on_wheel                  ListViewportWheelHandler?
---@field viewport_dimension        number
---@field content_dimension         number
---@field private _effective_offset number
---@field private _measured         table<integer, number>
---@field private _measured_sum     number
---@field private _measured_count   integer
---@overload fun(options?: _RenderListViewportOptions): self
local RenderListViewport = std.class.new('RenderListViewport', RenderObject)

---@param options _RenderListViewportOptions?
function RenderListViewport:__init(options)
    RenderObject.__init(self)
    options = options or {}
    local axis = options.axis or 'vertical'
    if axis ~= 'vertical' and axis ~= 'horizontal' then
        raise(std.ValueError("RenderListViewport.axis must be 'vertical' or 'horizontal'"))
    end
    self.axis = axis
    self.scroll_offset = options.scroll_offset or 0
    self.clip = options.clip ~= false
    self.item_count = max(0, options.item_count or 0)
    self.item_extent = options.item_extent
    self.estimated_extent = options.estimated_extent or 40
    self.padding = options.padding or EdgeInsets.zero()
    self.shrink_wrap = options.shrink_wrap == true
    self.on_layout_metrics = options.on_layout_metrics
    self.on_wheel = options.on_wheel
    self.viewport_dimension = 0
    self.content_dimension = 0
    self._effective_offset = 0
    self._measured = {}
    self._measured_sum = 0
    self._measured_count = 0
end

---@return number
function RenderListViewport:average_extent()
    if self.item_extent ~= nil then
        return self.item_extent
    end
    if self._measured_count > 0 then
        return self._measured_sum / self._measured_count
    end
    return self.estimated_extent
end

---@return number
function RenderListViewport:leading_padding()
    return self.axis == 'horizontal' and self.padding.left or self.padding.top
end

---@return number
function RenderListViewport:trailing_padding()
    return self.axis == 'horizontal' and self.padding.right or self.padding.bottom
end

---@param index integer
---@return number
function RenderListViewport:extent_for_index(index)
    if self.item_extent ~= nil then
        return self.item_extent
    end
    return self._measured[index] or self:average_extent()
end

---@param index integer 1-based item index
---@return number
function RenderListViewport:offset_for_index(index)
    local leading = self:leading_padding()
    if index <= 1 then
        return leading
    end
    if self.item_extent ~= nil then
        return leading + (index - 1) * self.item_extent
    end
    local avg = self:average_extent()
    local measured = self._measured
    local sum = leading
    local limit = min(index - 1, self.item_count)
    for i = 1, limit do
        sum = sum + (measured[i] or avg)
    end
    return sum
end

---@return number
function RenderListViewport:max_scroll_extent()
    return max(0, self.content_dimension - self.viewport_dimension)
end

---@return number
function RenderListViewport:effective_scroll_offset()
    return self._effective_offset
end

---@return number dx
---@return number dy
function RenderListViewport:_scroll_translation()
    if self.axis == 'horizontal' then
        return -self._effective_offset, 0
    end
    return 0, -self._effective_offset
end

---@param offset number
function RenderListViewport:set_scroll_offset(offset)
    if not is_finite(offset) or offset < 0 then
        raise(std.ValueError('RenderListViewport.scroll_offset must be finite and non-negative'))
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

---@param options _RenderListViewportOptions
function RenderListViewport:update_config(options)
    local next_axis = options.axis or 'vertical'
    local next_count = max(0, options.item_count or 0)
    local next_extent = options.item_extent
    local next_est = options.estimated_extent or 40
    local next_pad = options.padding or EdgeInsets.zero()
    local next_shrink = options.shrink_wrap == true
    local next_clip = options.clip ~= false

    local layout_dirty = self.axis ~= next_axis or self.item_count ~= next_count or self.item_extent ~= next_extent
        or self.estimated_extent ~= next_est or self.padding ~= next_pad or self.shrink_wrap ~= next_shrink

    if next_count < self.item_count then
        for idx, value in pairs(self._measured) do
            if idx > next_count then
                self._measured_sum = self._measured_sum - value
                self._measured_count = self._measured_count - 1
                self._measured[idx] = nil
            end
        end
    end

    local had_wheel = self.on_wheel ~= nil
    local has_wheel = options.on_wheel ~= nil
    self.axis = next_axis
    self.item_count = next_count
    self.item_extent = next_extent
    self.estimated_extent = next_est
    self.padding = next_pad
    self.shrink_wrap = next_shrink
    self.on_layout_metrics = options.on_layout_metrics
    self.on_wheel = options.on_wheel

    if self.clip ~= next_clip then
        self.clip = next_clip
        self:mark_needs_composition()
        self:mark_needs_input()
    end
    if had_wheel ~= has_wheel then
        self:mark_needs_input()
    end
    if layout_dirty then
        self:mark_needs_layout()
    end
    if options.scroll_offset ~= nil then
        self:set_scroll_offset(options.scroll_offset)
    end
end

---@param constraints Constraints
function RenderListViewport:__perform_layout(constraints)
    local is_horiz = self.axis == 'horizontal'
    local main_max = is_horiz and constraints.max_width or constraints.max_height
    if main_max == huge and not self.shrink_wrap then
        raise(
            std.ValueError(
                'RenderListViewport received unbounded main-axis constraints; constrain viewport or set shrink_wrap = true'
            )
        )
    end

    local cross_pad_start = is_horiz and self.padding.top or self.padding.left
    local cross_pad_total = is_horiz and self.padding:vertical() or self.padding:horizontal()
    local cross_max = is_horiz and constraints.max_height or constraints.max_width
    local child_cross_max = cross_max < huge and max(0, cross_max - cross_pad_total) or huge
    local child_cross_min = cross_max < huge and child_cross_max or 0

    local child_constraints
    if is_horiz then
        if self.item_extent ~= nil then
            child_constraints = Constraints(self.item_extent, self.item_extent, child_cross_min, child_cross_max)
        else
            child_constraints = Constraints(0, huge, child_cross_min, child_cross_max)
        end
    else
        if self.item_extent ~= nil then
            child_constraints = Constraints(child_cross_min, child_cross_max, self.item_extent, self.item_extent)
        else
            child_constraints = Constraints(child_cross_min, child_cross_max, 0, huge)
        end
    end

    local max_child_cross = 0
    for _, child in ipairs(self._children) do
        child:layout(child_constraints, true)
        local main_size = is_horiz and child.size.width or child.size.height
        local cross_size = is_horiz and child.size.height or child.size.width
        if cross_size > max_child_cross then
            max_child_cross = cross_size
        end
        local idx = child.parent_data and (child.parent_data --[[@as any]]).list_index
        if type(idx) == 'number' and idx >= 1 and idx <= self.item_count and self.item_extent == nil then
            local slot = idx --[[@as integer]]
            local prev = self._measured[slot]
            if prev == nil then
                self._measured[slot] = main_size
                self._measured_sum = self._measured_sum + main_size
                self._measured_count = self._measured_count + 1
            elseif prev ~= main_size then
                self._measured[slot] = main_size
                self._measured_sum = self._measured_sum + (main_size - prev)
            end
        end
    end

    local total_content
    if self.item_extent ~= nil then
        total_content = self:leading_padding() + self:trailing_padding() + self.item_count * self.item_extent
    else
        local avg = self:average_extent()
        local sum = self:leading_padding() + self:trailing_padding()
        local measured = self._measured
        for i = 1, self.item_count do
            sum = sum + (measured[i] or avg)
        end
        total_content = sum
    end

    local final_cross = cross_max < huge and cross_max or (max_child_cross + cross_pad_total)
    local final_main
    if self.shrink_wrap then
        final_main = total_content
    else
        final_main = main_max
    end
    if is_horiz then
        self.size = constraints:constrain_size(Size(final_main, final_cross))
        self.viewport_dimension = self.size.width
    else
        self.size = constraints:constrain_size(Size(final_cross, final_main))
        self.viewport_dimension = self.size.height
    end
    self.content_dimension = total_content
    self._effective_offset = max(0, min(self:max_scroll_extent(), self.scroll_offset))

    for _, child in ipairs(self._children) do
        local idx = child.parent_data and (child.parent_data --[[@as any]]).list_index or 1
        local main_pos = self:offset_for_index(idx)
        if is_horiz then
            child.parent_data.offset = Offset(main_pos, cross_pad_start)
        else
            child.parent_data.offset = Offset(cross_pad_start, main_pos)
        end
    end

    if self.on_layout_metrics ~= nil then
        self.on_layout_metrics(self.viewport_dimension, self.content_dimension, self._measured, self:average_extent())
    end
end

---@param child RenderObject
---@return boolean
function RenderListViewport:_is_child_visible(child)
    local pos = child.parent_data and child.parent_data.offset
    if pos == nil then
        return false
    end
    local view_start = self._effective_offset
    local view_end = view_start + self.viewport_dimension
    if self.axis == 'horizontal' then
        return pos.x + child.size.width > view_start and pos.x < view_end
    end
    return pos.y + child.size.height > view_start and pos.y < view_end
end

---@param child RenderObject
---@return Matrix2D
function RenderListViewport:child_paint_transform(child)
    local pos = child.parent_data and child.parent_data.offset or Offset.zero()
    local dx, dy = self:_scroll_translation()
    return Matrix2D.translation(pos.x + dx, pos.y + dy)
end

---@param canvas PaintingContext
---@param offset Offset
function RenderListViewport:__paint(canvas, offset)
    if #self._children == 0 then
        return
    end
    local dx, dy = self:_scroll_translation()
    local clip_bounds = self.clip and Rect.from_offset_size(offset, self.size) or nil

    if canvas:is_recording_layers() then
        for _, child in ipairs(self._children) do
            if self:_is_child_visible(child) then
                local pos = child.parent_data and child.parent_data.offset or Offset.zero()
                canvas:paint_child(child, Offset.zero(), function (target, paint)
                    context_mod.with_canvas_save(target, function ()
                        if clip_bounds ~= nil then
                            target:clip_rect(clip_bounds)
                        end
                        target:translate(offset.x + dx + pos.x, offset.y + dy + pos.y)
                        paint()
                    end)
                end)
            end
        end
        return
    end

    canvas:with_save(function ()
        if clip_bounds ~= nil then
            canvas:clip_rect(clip_bounds)
        end
        canvas:translate(offset.x + dx, offset.y + dy)
        for _, child in ipairs(self._children) do
            if self:_is_child_visible(child) then
                local pos = child.parent_data and child.parent_data.offset or Offset.zero()
                canvas:paint_child(child, pos)
            end
        end
    end)
end

---@param position Offset
---@return RenderObject?
function RenderListViewport:hit_test(position)
    if not self:__hit_test_bounds(position) then
        return nil
    end
    local dx, dy = self:_scroll_translation()
    for index = #self._children, 1, -1 do
        local child = self._children[index]
        if self:_is_child_visible(child) then
            local pos = child.parent_data and child.parent_data.offset or Offset.zero()
            local child_pos = Offset(position.x - dx - pos.x, position.y - dy - pos.y)
            local hit = child:hit_test(child_pos)
            if hit ~= nil then
                return hit
            end
        end
    end
    return self
end

---@param point Offset
---@param out   { node: RenderObject, point: Offset } []?
---@return { node: RenderObject, point: Offset } []
function RenderListViewport:pointer_path(point, out)
    out = out or {}
    if not self:__hit_test_bounds(point) then
        return out
    end
    local dx, dy = self:_scroll_translation()
    for index = #self._children, 1, -1 do
        local child = self._children[index]
        if self:_is_child_visible(child) then
            local pos = child.parent_data and child.parent_data.offset or Offset.zero()
            local child_point = Offset(point.x - dx - pos.x, point.y - dy - pos.y)
            if child:__hit_test_bounds(child_point) then
                child:pointer_path(child_point, out)
                break
            end
        end
    end
    out[#out + 1] = { node = self, point = point }
    return out
end

---@param out           PointerRegion[]?
---@param local_to_root Matrix2D?
---@param ancestor_clip Rect?
---@return PointerRegion[]
function RenderListViewport:collect_pointer_regions(out, local_to_root, ancestor_clip)
    out = out or {}
    local_to_root = local_to_root or Matrix2D.identity()
    self:_append_pointer_region(out, local_to_root, ancestor_clip)
    local child_clip = #self._children > 0 and self:_pointer_child_clip(local_to_root, ancestor_clip) or nil
    local dx, dy = self:_scroll_translation()
    for _, child in ipairs(self._children) do
        if self:_is_child_visible(child) then
            local pos = child.parent_data and child.parent_data.offset or Offset.zero()
            local child_mapping = local_to_root:multiply(Matrix2D.translation(dx + pos.x, dy + pos.y))
            child:_collect_clipped_pointer_regions(out, child_mapping, child_clip)
        end
    end
    return out
end

---@param event PointerEvents
---@return boolean
function RenderListViewport:wants_pointer(event)
    return event == 'wheel' and self.on_wheel ~= nil
end

---@param event  PointerEvent
---@param _point Offset?
---@return boolean | DispatchResult?
function RenderListViewport:on_pointer_event(event, _point)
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

M.RenderListViewport = RenderListViewport

return M
