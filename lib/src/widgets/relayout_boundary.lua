-- Immutable description of the transparent render layout boundary.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local render_mod = require 'src.render.relayout_boundary'
local widget_mod = require 'src.widgets.framework'

local RenderRelayoutBoundary = render_mod.RenderRelayoutBoundary
local SingleChildRenderObjectWidget = widget_mod.SingleChildRenderObjectWidget

---@class _RelayoutBoundaryOptions
---@field child Widget?
---@field key   any?

---@class RelayoutBoundary: SingleChildRenderObjectWidget
---@overload fun(options: _RelayoutBoundaryOptions?): self
local RelayoutBoundary = std.class.new('RelayoutBoundary', SingleChildRenderObjectWidget)

---@param options _RelayoutBoundaryOptions?
function RelayoutBoundary:__init(options)
    local config = options or {}
    self.child = config.child
    self.key = config.key
end

---@return RenderRelayoutBoundary
function RelayoutBoundary:create_render_object()
    return RenderRelayoutBoundary()
end

---@class mod.src.widgets.relayout_boundary
local M = {
    RelayoutBoundary = RelayoutBoundary
}
return M
