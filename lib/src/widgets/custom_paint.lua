-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Custom painting widget.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local custom_paint_mod = require 'src.render.custom_paint'
local widget_mod = require 'src.widgets.framework'

local RenderCustomPaint = custom_paint_mod.RenderCustomPaint
local SingleChildRenderObjectWidget = widget_mod.SingleChildRenderObjectWidget

---@class mod.src.widgets.custom_paint
local M = {}

---@class _CustomPaintOptions
---@field draw           (fun(canvas: Canvas, offset: Offset, size: Size))?
---@field preferred_size Size?
---@field child          Widget?
---@field key            any?

---@class CustomPaint: SingleChildRenderObjectWidget
---@field preferred_size Size?
---@field draw           (fun(canvas: Canvas, offset: Offset, size: Size))?
---@overload fun(options: _CustomPaintOptions?): self
local CustomPaint = std.class.new('CustomPaint', SingleChildRenderObjectWidget)

---@param options _CustomPaintOptions?
function CustomPaint:__init(options)
    options = options or {}
    self.key = options.key
    self.child = options.child
    self.draw = options.draw
    self.preferred_size = options.preferred_size
end

---@return RenderCustomPaint
function CustomPaint:create_render_object()
    return RenderCustomPaint(self.draw, { preferred_size = self.preferred_size })
end

---@param render_object RenderCustomPaint
function CustomPaint:update_render_object(render_object)
    local old_size = render_object.preferred_size
    local new_size = self.preferred_size
    local size_changed = false
    if (old_size == nil) ~= (new_size == nil) then
        size_changed = true
    elseif old_size ~= nil and new_size ~= nil then
        size_changed = old_size.width ~= new_size.width or old_size.height ~= new_size.height
    end
    render_object.draw = self.draw
    render_object.preferred_size = new_size
    if size_changed then
        render_object:mark_needs_layout()
    else
        render_object:mark_needs_paint()
    end
end

M.CustomPaint = CustomPaint

return M
