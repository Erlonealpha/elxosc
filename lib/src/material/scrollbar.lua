-- Material themed wrapper over widgets.RawScrollbar.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local color_mod = require 'src.foundation.color'
local widget_mod = require 'src.widgets.framework'
local raw_scrollbar_mod = require 'src.widgets.raw_scrollbar'
local theme_mod = require 'src.material.theme'

local type = type
local raise = std.raise
local Color = color_mod.Color
local StatelessWidget = widget_mod.StatelessWidget
local RawScrollbar = raw_scrollbar_mod.RawScrollbar
local Theme = theme_mod.Theme

---@class mod.src.material.scrollbar
local M = {}

local DEFAULT_THUMB_COLOR = Color.rgba255(168, 190, 218, 160)
local DEFAULT_THUMB_HOVER_COLOR = Color.rgba255(198, 220, 248, 220)
local DEFAULT_THUMB_PRESSED_COLOR = Color.rgba255(120, 178, 255, 245)
local DEFAULT_TRACK_COLOR = Color.rgba255(255, 255, 255, 22)

---@class material._ScrollbarOptions: _RawScrollbarOptions

---@class material.Scrollbar: StatelessWidget
---@field _options _ScrollbarOptions
---@overload fun(options: _ScrollbarOptions): self
local Scrollbar = std.class.new('Scrollbar', StatelessWidget)

---@param options _ScrollbarOptions
function Scrollbar:__init(options)
    if type(options) ~= 'table' or options.child == nil then
        raise(std.TypeError('Scrollbar expects an options table with child'))
    end
    self.key = options.key
    self._options = options
end

---@param context BuildContext
---@return Widget
function Scrollbar:build(context)
    local opts = self._options
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local bar_theme = theme_data and theme_data.scrollbar_theme or nil

    local thickness = opts.thickness or (bar_theme and bar_theme.thickness) or 6
    local radius = opts.radius or (bar_theme and bar_theme.radius) or (thickness * 0.5)
    local min_thumb_length = opts.min_thumb_length or (bar_theme and bar_theme.min_thumb_length) or 28
    local track_margin = opts.track_margin or (bar_theme and bar_theme.track_margin) or 2
    local thumb_color = opts.thumb_color or (bar_theme and bar_theme.thumb_color) or DEFAULT_THUMB_COLOR
    local thumb_hover_color = opts.thumb_hover_color or (bar_theme and bar_theme.thumb_hover_color)
        or DEFAULT_THUMB_HOVER_COLOR
    local thumb_pressed_color = opts.thumb_pressed_color or (bar_theme and bar_theme.thumb_pressed_color)
        or (theme_data and theme_data.accent_color) or DEFAULT_THUMB_PRESSED_COLOR
    local track_color = opts.track_color
    if track_color == nil then
        track_color = bar_theme and bar_theme.track_color or DEFAULT_TRACK_COLOR
    end
    local thumb_visibility = opts.thumb_visibility
    if thumb_visibility == nil and bar_theme ~= nil then
        thumb_visibility = bar_theme.thumb_visibility
    end

    return RawScrollbar({
        child = opts.child,
        controller = opts.controller,
        axis = opts.axis,
        thickness = thickness,
        radius = radius,
        min_thumb_length = min_thumb_length,
        track_margin = track_margin,
        thumb_color = thumb_color,
        thumb_hover_color = thumb_hover_color,
        thumb_pressed_color = thumb_pressed_color,
        track_color = track_color,
        thumb_visibility = thumb_visibility
    })
end

M.Scrollbar = Scrollbar

return M
