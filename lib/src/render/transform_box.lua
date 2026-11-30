-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- A pure-paint positive axis transform around a child. The child keeps its
-- normal layout size; only painting and input coordinates are transformed.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local transform_mod = require 'src.foundation.transform'
local render_object = require 'src.render.render_object'
local context_mod = require 'src.render.painting_context'

local math = math
local type = type

local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Matrix2D = transform_mod.Matrix2D
local RenderObject = render_object.RenderObject
local raise = std.raise
local huge = math.huge

---@class mod.src.render.transform_box
local M = {}

---@param value number
---@return boolean
local function is_finite(value)
    return value == value and value ~= huge and value ~= -huge
end

---@class _RenderTransformBoxOptions
---@field scale     Size?    positive axis scales; defaults to 1x1
---@field alignment Offset?  0..1 pivot inside the layout box; defaults to center
---@field clip      boolean? clip transformed paint to the layout box; defaults false

---@class RenderTransformBox: RenderObject
---@field scale            Size
---@field alignment        Offset
---@field clip             boolean
---@field _scale_animation table?
---@overload fun(child: RenderObject?, options?: _RenderTransformBoxOptions): self
local RenderTransformBox = std.class.new('RenderTransformBox', RenderObject)

---@param scale Size
---@return Size
local function validate_scale(scale)
    if type(scale) ~= 'table' or type(scale.width) ~= 'number' or type(scale.height) ~= 'number' then
        raise(std.TypeError('RenderTransformBox.scale must be a Size'))
    end
    if not is_finite(scale.width) or not is_finite(scale.height) or scale.width <= 0 or scale.height <= 0 then
        raise(std.ValueError('RenderTransformBox.scale must contain positive finite values'))
    end
    return scale
end

---@param alignment Offset
---@return Offset
local function validate_alignment(alignment)
    if type(alignment) ~= 'table' or type(alignment.x) ~= 'number' or type(alignment.y) ~= 'number' then
        raise(std.TypeError('RenderTransformBox.alignment must be an Offset'))
    end
    if not is_finite(alignment.x) or not is_finite(alignment.y) or alignment.x < 0 or alignment.x > 1 or alignment.y < 0
        or alignment.y > 1 then
        raise(std.ValueError('RenderTransformBox.alignment must be between 0 and 1'))
    end
    return alignment
end

---@param child   RenderObject?
---@param options _RenderTransformBoxOptions?
function RenderTransformBox:__init(child, options)
    RenderObject.__init(self)
    self.is_repaint_boundary = true
    options = options or {}
    self.scale = validate_scale(options.scale == nil and Size(1, 1) or options.scale)
    self.alignment = validate_alignment(options.alignment == nil and Offset(0.5, 0.5) or options.alignment)
    if options.clip == nil then
        self.clip = false
    else
        self.clip = options.clip
    end
    if type(self.clip) ~= 'boolean' then
        raise(std.TypeError('RenderTransformBox.clip must be a boolean'))
    end
    self._scale_animation = nil
    if child then
        self:adopt_child(child)
    end
end

---@param scale Size
function RenderTransformBox:set_scale(scale)
    scale = validate_scale(scale)
    if self.scale == scale then
        return
    end
    self.scale = scale
    self:mark_needs_input()
    self:mark_needs_composition()
end

---@param alignment Offset
function RenderTransformBox:set_alignment(alignment)
    alignment = validate_alignment(alignment)
    if self.alignment == alignment then
        return
    end
    self.alignment = alignment
    self:mark_needs_input()
    self:mark_needs_composition()
end

---@param clip boolean
function RenderTransformBox:set_clip(clip)
    if type(clip) ~= 'boolean' then
        raise(std.TypeError('RenderTransformBox.clip must be a boolean'))
    end
    if self.clip == clip then
        return
    end
    self.clip = clip
    self:mark_needs_input()
    self:mark_needs_composition()
end

---@param constraints Constraints
function RenderTransformBox:__perform_layout(constraints)
    local child = self._children[1]
    if child == nil then
        self.size = constraints:constrain_size(Size.zero())
        return
    end
    child:layout(constraints, true)
    child.parent_data.offset = Offset.zero()
    self.size = child.size
end

---@return Matrix2D
---@return Matrix2D?
function RenderTransformBox:_mapping()
    local origin = Offset(self.size.width * self.alignment.x, self.size.height * self.alignment.y)
    local matrix = Matrix2D.translation(origin.x, origin.y)
        :multiply(Matrix2D.scale(self.scale.width, self.scale.height))
        :multiply(Matrix2D.translation(-origin.x, -origin.y))
    return matrix, matrix:inverse() -- positive scales are always invertible
end

function RenderTransformBox:child_paint_transform(_child)
    local transform = self:_mapping()
    return transform
end

---@param offset Offset
---@param canvas PaintingContext
function RenderTransformBox:__paint(canvas, offset)
    local child = self._children[1]
    if child == nil then
        return
    end
    if canvas:is_recording_layers() then
        canvas:paint_child(child, Offset.zero(), function (target, paint)
            context_mod.with_canvas_save(target, function ()
                local origin_x = self.size.width * self.alignment.x
                local origin_y = self.size.height * self.alignment.y
                if self.clip then
                    target:clip_rect(Rect.from_offset_size(offset, self.size))
                end
                target:translate(offset.x + origin_x, offset.y + origin_y)
                target:scale(self.scale.width, self.scale.height)
                target:translate(-origin_x, -origin_y)
                paint()
            end)
        end)
        return
    end
    local origin = Offset(self.size.width * self.alignment.x, self.size.height * self.alignment.y)
    canvas:with_save(function ()
        if self.clip then
            canvas:clip_rect(Rect.from_offset_size(offset, self.size))
        end
        canvas:translate(offset.x + origin.x, offset.y + origin.y)
        canvas:scale(self.scale.width, self.scale.height)
        canvas:translate(-origin.x, -origin.y)
        canvas:paint_child(child, Offset.zero())
    end)
end

---@param position Offset
---@return RenderObject?
function RenderTransformBox:hit_test(position)
    if not self:__hit_test_bounds(position) then
        return nil
    end
    local child = self._children[1]
    local _, inverse = self:_mapping()
    if child and inverse then
        local hit = child:hit_test(inverse:transform_point(position))
        if hit then
            return hit
        end
    end
    return self
end

---@param point Offset
---@param out   { node: RenderObject, point: Offset } []?
---@return { node: RenderObject, point: Offset } []
function RenderTransformBox:pointer_path(point, out)
    out = out or {}
    if not self:__hit_test_bounds(point) then
        return out
    end
    local child = self._children[1]
    local _, inverse = self:_mapping()
    if child and inverse then
        local child_point = inverse:transform_point(point)
        if child:__hit_test_bounds(child_point) then
            child:pointer_path(child_point, out)
        end
    end
    out[#out + 1] = { node = self, point = point }
    return out
end

---@param out           PointerRegion[]?
---@param local_to_root Matrix2D?
---@param ancestor_clip Rect?            internal ancestor clipping bounds
---@return PointerRegion[]
function RenderTransformBox:collect_pointer_regions(out, local_to_root, ancestor_clip)
    out = out or {}
    local_to_root = local_to_root or Matrix2D.identity()
    self:_append_pointer_region(out, local_to_root, ancestor_clip)
    local child = self._children[1]
    if child then
        local mapping = self:_mapping()
        child:_collect_clipped_pointer_regions(
            out, local_to_root:multiply(mapping), self:_pointer_child_clip(local_to_root, ancestor_clip)
        )
    end
    return out
end
RenderTransformBox._clipped_region_collector = RenderTransformBox.collect_pointer_regions

---@param controller AnimationController?
---@param tween      Tween<Size>?
function RenderTransformBox:set_scale_animation(controller, tween)
    local current = self._scale_animation
    if current and current.controller == controller and current.tween == tween then
        return
    end
    self:unbind_scale_animation()
    if controller == nil or tween == nil then
        return
    end
    local listener = function ()
        self:set_scale(tween:value_at(controller.value))
    end
    controller:add_listener(listener)
    self._scale_animation = { controller = controller, tween = tween, listener = listener }
    listener()
end

function RenderTransformBox:unbind_scale_animation()
    local binding = self._scale_animation
    if not binding then
        return
    end
    binding.controller:remove_listener(binding.listener)
    self._scale_animation = nil
end

---@param owner RenderOwner?
function RenderTransformBox:_set_owner(owner)
    RenderObject._set_owner(self, owner)
    if owner == nil then
        self:unbind_scale_animation()
    end
end

M.RenderTransformBox = RenderTransformBox

return M
