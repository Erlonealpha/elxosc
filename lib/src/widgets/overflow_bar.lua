---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local overflow_bar_mod = require 'src.render.overflow_bar'
local widget_mod = require 'src.widgets.framework'

local RenderOverflowBar = overflow_bar_mod.RenderOverflowBar
local MultiChildRenderObjectWidget = widget_mod.MultiChildRenderObjectWidget

---@class _OverflowBarOptions
---@field children           Widget[]?
---@field spacing            number?
---@field overflow_spacing   number?
---@field alignment          MainAlignment?
---@field overflow_alignment OverflowBarAlignment?
---@field key                any?

---@class OverflowBar: MultiChildRenderObjectWidget
---@field spacing            number
---@field overflow_spacing   number
---@field alignment          MainAlignment
---@field overflow_alignment OverflowBarAlignment
---@overload fun(options?: _OverflowBarOptions): self
local OverflowBar = std.class.new('OverflowBar', MultiChildRenderObjectWidget)

---@param options _OverflowBarOptions?
function OverflowBar:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        std.raise(std.TypeError('OverflowBar expects an options table'))
    end
    self.key = options.key
    self.children = options.children or {}
    self.spacing = options.spacing or 0
    self.overflow_spacing = options.overflow_spacing or 0
    self.alignment = options.alignment or 'start'
    self.overflow_alignment = options.overflow_alignment or 'start'
end

---@return RenderOverflowBar
function OverflowBar:create_render_object()
    return RenderOverflowBar({
        spacing = self.spacing,
        overflow_spacing = self.overflow_spacing,
        alignment = self.alignment,
        overflow_alignment = self.overflow_alignment
    })
end

---@param render_object RenderOverflowBar
function OverflowBar:update_render_object(render_object)
    render_object:update_config(self.spacing, self.overflow_spacing, self.alignment, self.overflow_alignment)
end

---@class mod.src.widgets.overflow_bar
local M = {
    OverflowBar = OverflowBar
}

return M
