-- Public controlled numeric Slider; media behavior belongs to Timeline.
---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local widget_mod = require 'src.widgets.framework'
local ambient_mod = require 'src.widgets.ambient'
local slider_mod = require 'src.render.slider'
local color_mod = require 'src.foundation.color'
local theme_mod = require 'src.material.theme'

local Color = color_mod.Color
local Theme = theme_mod.Theme
local TextLayoutScope = ambient_mod.TextLayoutScope
local pairs = pairs

local LeafRenderObjectWidget = widget_mod.LeafRenderObjectWidget
local RenderSlider = slider_mod.RenderSlider

local VISUAL_KEYS = {
    active_color = true,
    inactive_color = true,
    secondary_active_color = true,
    thumb_color = true,
    disabled_active_color = true,
    disabled_inactive_color = true,
    disabled_thumb_color = true,
    overlay_color = true,
    hover_indicator_color = true,
    hover_value_color = true,
    hover_value_background = true,
    show_hover_indicator = true,
    show_hover_value = true,
    snap_hover_to_divisions = true,
    height = true,
    track_height = true,
    track_inset = true,
    thumb_radius = true,
    overlay_radius = true
}

---@class material._SliderOptions: _SliderInputOptions
---@field active_color            Color?
---@field inactive_color          Color?
---@field secondary_active_color  Color?
---@field thumb_color             Color?
---@field disabled_active_color   Color?
---@field disabled_inactive_color Color?
---@field disabled_thumb_color    Color?
---@field overlay_color           Color?
---@field hover_indicator_color   Color?
---@field hover_value_color       Color?
---@field hover_value_background  Color?
---@field height                  number? logical layout height; default 48
---@field track_height            number? default 4
---@field track_inset             number? horizontal padding; default 20
---@field thumb_radius            number? default 5.25
---@field overlay_radius          number? default 9.5

---@param options _SliderOptions?
---@param theme   SliderThemeData?
---@param layout  TextLayout?
---@return _RenderSliderOptions
local function normalize(options, theme, layout)
    local config = {}
    for name, value in pairs(options or {}) do
        config[name] = value
    end
    if layout ~= nil and config.text_layout == nil then
        config.text_layout = layout
    end
    if theme ~= nil then
        for name in pairs(VISUAL_KEYS) do
            if config[name] == nil and theme[name] ~= nil then
                config[name] = theme[name]
            end
        end
    end
    local active = config.active_color or Color.rgba255(70, 150, 240)
    local defaults = {
        active_color = active,
        inactive_color = Color.rgba255(255, 255, 255, 60),
        secondary_active_color = Color.rgba255(70, 150, 240, 102),
        thumb_color = active,
        disabled_active_color = Color.rgba255(255, 255, 255, 80),
        disabled_inactive_color = Color.rgba255(255, 255, 255, 30),
        disabled_thumb_color = Color.rgba255(255, 255, 255, 100),
        overlay_color = Color.rgba255(70, 150, 240, 38),
        hover_indicator_color = Color.rgba255(255, 255, 255, 195),
        hover_value_color = Color.rgba255(244, 248, 255, 255),
        hover_value_background = Color.rgba255(18, 26, 38, 232),
        show_hover_indicator = true,
        show_hover_value = false,
        snap_hover_to_divisions = true,
        height = 48,
        track_height = 4,
        track_inset = 20,
        thumb_radius = 5.25,
        overlay_radius = 9.5
    }
    if dataclass.isinstance(active, Color) then
        defaults.secondary_active_color = active:with_alpha(0.4)
        defaults.overlay_color = active:with_alpha(0.15)
    end
    for name, value in pairs(defaults) do
        if config[name] == nil then
            config[name] = value
        end
    end
    return slider_mod.normalize(
        config --[[@as _RenderSliderOptions]]
    )
end

---@class material.Slider: LeafRenderObjectWidget, _RenderSliderOptions
---@field _raw_options _SliderOptions
---@overload fun(options?: _SliderOptions): self
local Slider = std.class.new('Slider', LeafRenderObjectWidget)

---@param options _SliderOptions?
function Slider:__init(options)
    local raw = {}
    for name, value in pairs(options or {}) do
        raw[name] = value
    end
    local config = normalize(options)
    for name, value in pairs(config) do
        self[name] = value
    end
    self._raw_options = raw
end

---@param context Element?
---@return _RenderSliderOptions
function Slider:_resolve_options(context)
    local scope = context and Theme.maybe_of(context) or nil
    local slider_theme = scope and scope.data and scope.data.slider_theme or nil
    local layout_scope = context and TextLayoutScope.maybe_of(context) or nil
    local layout = layout_scope and layout_scope.layout or nil
    if slider_theme == nil and layout == nil then
        return self
    end
    return normalize(self._raw_options, slider_theme, layout)
end

---@param context Element?
---@return RenderSlider
function Slider:create_render_object(context)
    return RenderSlider(self:_resolve_options(context))
end

---@param render_object RenderSlider
---@param context       Element?
function Slider:update_render_object(render_object, context)
    render_object:configure(self:_resolve_options(context))
end

---@class mod.src.material.slider
local M = {
    Slider = Slider,
    normalize = normalize
}

return M
