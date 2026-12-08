-- Material themed wrapper over the standard widgets.Tooltip.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local tooltip_mod = require 'src.widgets.tooltip'
local theme_mod = require 'src.material.theme'

local pairs = pairs

local StatelessWidget = widget_mod.StatelessWidget
local Tooltip = tooltip_mod.Tooltip
local Theme = theme_mod.Theme

---@class material._MaterialTooltipOptions: _TooltipOptions

---@class material.MaterialTooltip: StatelessWidget
---@field _options _MaterialTooltipOptions
---@overload fun(options?: _MaterialTooltipOptions): self
local MaterialTooltip = std.class.new('MaterialTooltip', StatelessWidget)

---@param options _MaterialTooltipOptions?
function MaterialTooltip:__init(options)
    local copy = {}
    for name, value in pairs(options or {}) do
        copy[name] = value
    end
    self.key = copy.key
    self._options = copy
end

---@param context Element?
---@return Widget
function MaterialTooltip:build(context)
    local config = {}
    for name, value in pairs(self._options) do
        config[name] = value
    end
    local scope = context and Theme.maybe_of(context) or nil
    local tooltip_theme = scope and scope.data and scope.data.tooltip_theme or nil
    if tooltip_theme then
        if config.style == nil and tooltip_theme.style ~= nil then
            config.style = tooltip_theme.style
        end
        if config.gap == nil and tooltip_theme.gap ~= nil then
            config.gap = tooltip_theme.gap
        end
        if config.margin == nil and tooltip_theme.margin ~= nil then
            config.margin = tooltip_theme.margin
        end
        if config.offset_x == nil and tooltip_theme.offset_x ~= nil then
            config.offset_x = tooltip_theme.offset_x
        end
        if config.offset_y == nil and tooltip_theme.offset_y ~= nil then
            config.offset_y = tooltip_theme.offset_y
        end
    end
    return Tooltip(config)
end

---@class mod.src.material.tooltip
local M = {
    MaterialTooltip = MaterialTooltip
}

return M
