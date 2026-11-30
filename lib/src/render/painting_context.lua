-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Child painting and Canvas scopes shared by direct and layered drawing.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'

local error = error
local ipairs = ipairs
local pcall = pcall

local Offset = geometry.Offset

---@class mod.src.render.painting_context
local M = {}

---@alias PaintScope fun(canvas: Canvas, paint: fun())
---@alias PaintLayerChild fun(child: RenderObject, offset: Offset, scope: PaintScope?): boolean

---@class PaintingContext: std.object
---@field canvas                     Canvas
---@field estimated_bounds           Rect?
---@field private _paint_layer_child PaintLayerChild?
---@overload fun(canvas: Canvas, estimated_bounds: Rect?, paint_layer_child: PaintLayerChild?): self
local PaintingContext = std.class.new('PaintingContext')

---@param canvas            Canvas
---@param estimated_bounds  Rect?
---@param paint_layer_child PaintLayerChild?
function PaintingContext:__init(canvas, estimated_bounds, paint_layer_child)
    self.canvas = canvas
    self.estimated_bounds = estimated_bounds
    self._paint_layer_child = paint_layer_child
end

---@param child  RenderObject
---@param offset Offset
---@param scope  PaintScope?
function PaintingContext:paint_child(child, offset, scope)
    if self._paint_layer_child and self._paint_layer_child(child, offset, scope) then
        return
    end
    if scope then
        scope(self.canvas, function ()
            child:paint(self, offset)
        end)
    else
        child:paint(self, offset)
    end
end

---@return boolean
function PaintingContext:is_recording_layers()
    return self._paint_layer_child ~= nil
end

---@param children RenderObject[]
---@param offset   Offset
function PaintingContext:paint_children(children, offset)
    for _, child in ipairs(children) do
        local child_offset = offset
        if child.parent_data and child.parent_data.offset then
            child_offset = (offset + child.parent_data.offset) --[[@as Offset]]
        end
        self:paint_child(child, child_offset)
    end
end

---@param rect    Rect
---@param painter fun()
function PaintingContext:clip_rect_and_paint(rect, painter)
    self:with_save(function ()
        self.canvas:clip_rect(rect)
        painter()
    end)
end

--- Restore clipping/transforms even if a child's painter fails.
---@param painter fun()
function PaintingContext:with_save(painter)
    M.with_canvas_save(self.canvas, painter)
end

---@param canvas  Canvas
---@param painter fun()
function M.with_canvas_save(canvas, painter)
    canvas:save()
    local ok, err = pcall(painter)
    canvas:restore()
    if not ok then
        error(err, 0)
    end
end

-- Existing RenderObject implementations can still call Canvas methods on
-- their paint argument while the public boundary migrates to this context.
function PaintingContext:save()
    return self.canvas:save()
end

function PaintingContext:restore()
    return self.canvas:restore()
end

---@param dx number
---@param dy number
function PaintingContext:translate(dx, dy)
    return self.canvas:translate(dx, dy)
end

---@param sx number
---@param sy number?
function PaintingContext:scale(sx, sy)
    return self.canvas:scale(sx, sy)
end

---@param rect Rect
function PaintingContext:clip_rect(rect)
    return self.canvas:clip_rect(rect)
end

---@param opacity number 0..1
function PaintingContext:opacity(opacity)
    return self.canvas:opacity(opacity)
end

--- Paint a subtree with a multiplicative opacity scope.
---@param opacity number 0..1
---@param painter fun()
function PaintingContext:with_opacity(opacity, painter)
    self:with_save(function ()
        self:opacity(opacity)
        painter()
    end)
end

---@param rect  Rect
---@param paint Paint
function PaintingContext:draw_rect(rect, paint)
    return self.canvas:draw_rect(rect, paint)
end

---@param rect   Rect
---@param radius number
---@param paint  Paint
function PaintingContext:draw_rrect(rect, radius, paint)
    return self.canvas:draw_rrect(rect, radius, paint)
end

---@param path  Path
---@param paint Paint
function PaintingContext:draw_path(path, paint)
    return self.canvas:draw_path(path, paint)
end

---@param from  Offset
---@param to    Offset
---@param paint Paint
function PaintingContext:draw_line(from, to, paint)
    return self.canvas:draw_line(from, to, paint)
end

---@param paragraph  Paragraph
---@param position   Offset
---@param text_paint TextPaint?
function PaintingContext:draw_text(paragraph, position, text_paint)
    return self.canvas:draw_text(paragraph, position, text_paint)
end

---@param image Image?
---@param rect  Rect
function PaintingContext:draw_image(image, rect)
    return self.canvas:draw_image(image, rect)
end

M.PaintingContext = PaintingContext

return M
