-- Immutable single-child repaint boundary description.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local render_mod = require 'src.render.repaint_boundary'
local widget_mod = require 'src.widgets.framework'

local RenderRepaintBoundary = render_mod.RenderRepaintBoundary
local SingleChildRenderObjectWidget = widget_mod.SingleChildRenderObjectWidget

---@class _RepaintBoundaryOptions
---@field child Widget?
---@field key   any?

---@class RepaintBoundary: SingleChildRenderObjectWidget
---@overload fun(options: _RepaintBoundaryOptions?): self
local RepaintBoundary = std.class.new('RepaintBoundary', SingleChildRenderObjectWidget)

---@param options _RepaintBoundaryOptions?
function RepaintBoundary:__init(options)
    local config = options or {}
    self.child = config.child
    self.key = config.key
end

---@return RenderRepaintBoundary
function RepaintBoundary:create_render_object()
    return RenderRepaintBoundary()
end

---@class mod.src.widgets.repaint_boundary
local M = {
    RepaintBoundary = RepaintBoundary
}
return M
