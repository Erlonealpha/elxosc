-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Single-child box that paints a background/border behind its child
-- (Flutter's `RenderDecoratedBox`, with a small `Decoration` value).

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local paint_mod = require 'src.painting.paint'
local render_object = require 'src.render.render_object'

local error = error
local math = math
local type = type

local Offset = geometry.Offset
local Size = geometry.Size
local Rect = geometry.Rect
local Paint = paint_mod.Paint
local Style = paint_mod.Style
local RenderObject = render_object.RenderObject
local huge = math.huge

---@param value number?
---@return number
local function validate_blur(value)
    if type(value) ~= 'number' or value ~= value or value == huge or value == -huge or value < 0 then
        error('Decoration.blur_radius must be a finite non-negative number', 3)
    end
    return value
end

---@class mod.src.render.decorated_box
local M = {}

---@class _DecorationOptions
---@field color         Color?
---@field radius        number?
---@field border_width  number?
---@field border_color  Color?
---@field shadow_color  Color?
---@field shadow_offset Offset?
---@field shadow_radius number?
---@field blur_radius   number? non-negative paint blur intent

---@class Decoration: std.object
---@field color         Color?
---@field radius        number
---@field border_width  number
---@field border_color  Color?
---@field shadow_color  Color?
---@field shadow_offset Offset?
---@field shadow_radius number?
---@field blur_radius   number
---@overload fun(options: _DecorationOptions?): self
local Decoration = std.class.new('Decoration')

---@param options _DecorationOptions?
function Decoration:__init(options)
    options = options or {}
    self.color = options.color
    self.radius = options.radius or 0
    self.border_width = options.border_width or 0
    self.border_color = options.border_color
    self.shadow_color = options.shadow_color
    self.shadow_offset = options.shadow_offset or Offset(0, 2)
    self.shadow_radius = options.shadow_radius or 0
    self.blur_radius = validate_blur(options.blur_radius or 0)
end

---@class RenderDecoratedBox: RenderObject
---@field decoration Decoration
---@overload fun(decoration: Decoration, child: RenderObject?): self
local RenderDecoratedBox = std.class.new('RenderDecoratedBox', RenderObject)

---@param decoration Decoration
---@param child      RenderObject?
function RenderDecoratedBox:__init(decoration, child)
    std.super(RenderDecoratedBox, self, RenderObject).__init(self)
    self.decoration = decoration
    if child then
        self:adopt_child(child)
    end
end

---@param decoration Decoration
function RenderDecoratedBox:set_decoration(decoration)
    if not std.isinstance(decoration, Decoration) then
        error('RenderDecoratedBox.decoration must be a Decoration', 2)
    end
    self.decoration = decoration
    self:mark_needs_paint()
end

---@param constraints Constraints
function RenderDecoratedBox:__perform_layout(constraints)
    local child = self._children[1]
    if child then
        child:layout(constraints, true)
        child.parent_data.offset = Offset.zero()
        self.size = child.size
    else
        self.size = constraints:constrain_size(Size(0, 0))
    end
end

---@param canvas PaintingContext
---@param offset Offset
function RenderDecoratedBox:__paint(canvas, offset)
    local decoration = self.decoration
    local rect = Rect.from_offset_size(offset, self.size)
    if decoration.shadow_color then
        local shadow_offset = decoration.shadow_offset or Offset(0, 2)
        local shadow_radius = decoration.shadow_radius or 0
        local shadow_rect = Rect.from_offset_size(offset:translate(shadow_offset.x, shadow_offset.y), self.size)
        local shadow = Paint(decoration.shadow_color)
        shadow.blur_radius = shadow_radius
        if decoration.radius > 0 then
            canvas:draw_rrect(shadow_rect, decoration.radius + shadow_radius, shadow)
        else
            canvas:draw_rect(shadow_rect, shadow)
        end
    end
    if decoration.color then
        local fill = Paint(decoration.color)
        fill.blur_radius = decoration.blur_radius
        if decoration.radius > 0 then
            canvas:draw_rrect(rect, decoration.radius, fill)
        else
            canvas:draw_rect(rect, fill)
        end
    end
    if decoration.border_width > 0 and decoration.border_color then
        local stroke = Paint(decoration.border_color, Style.STROKE, decoration.border_width)
        stroke.blur_radius = decoration.blur_radius
        if decoration.radius > 0 then
            canvas:draw_rrect(rect, decoration.radius, stroke)
        else
            canvas:draw_rect(rect, stroke)
        end
    end
    self:paint_children(canvas, offset)
end

M.Decoration = Decoration
M.RenderDecoratedBox = RenderDecoratedBox

return M
