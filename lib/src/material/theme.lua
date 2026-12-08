-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Design colors and surface defaults above the generic widgets runtime.
--
-- These values are immutable descriptions.  Runtime changes replace the
-- inherited widget, which lets listening descendants rebuild through the
-- existing InheritedWidget dependency mechanism.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local text_style_mod = require 'src.text.text_style'
local widget_mod = require 'src.widgets.framework'
local button_style_mod = require 'src.material.button_style'

local math = math
local pairs = pairs
local type = type

local raise = std.raise
local Color = color_mod.Color
local TextStyle = text_style_mod.TextStyle
local InheritedWidget = widget_mod.InheritedWidget
local ButtonStyle = button_style_mod.ButtonStyle
local ButtonStyleOverride = button_style_mod.ButtonStyleOverride
local CLEAR = button_style_mod.CLEAR

---@class mod.src.material.theme
local M = {}

---@param value number?
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

---@param owner string
---@param name  string
---@param value any
---@return Color?
local function optional_color(owner, name, value)
    if value == nil then
        return nil
    end
    if not dataclass.isinstance(value, Color) then
        raise(std.TypeError(owner .. '.' .. name .. ' must be a Color'))
    end
    return value --[[@as Color]]
end

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_non_negative(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite(value) or value < 0 then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a non-negative finite number'))
    end
    return value
end

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_positive(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite(value) or value <= 0 then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a positive finite number'))
    end
    return value
end

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_finite(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite(value) then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a finite number'))
    end
    return value
end

---@param context Element
---@param name    string
local function require_context(context, name)
    if context == nil or type(context.depend_on_inherited_widget_of_exact_type) ~= 'function' then
        raise(std.TypeError(name .. ' lookup expects a BuildContext'))
    end
end

-- == Component Themes =======================================================

---@class material._SliderThemeDataOptions
---@field active_color            Color?
---@field inactive_color          Color?
---@field secondary_active_color  Color?
---@field thumb_color             Color?
---@field disabled_active_color   Color?
---@field disabled_inactive_color Color?
---@field disabled_thumb_color    Color?
---@field overlay_color           Color?
---@field height                  number?
---@field track_height            number?
---@field track_inset             number?
---@field thumb_radius            number?
---@field overlay_radius          number?

---@class material.SliderThemeData: std.object
---@field active_color            Color?
---@field inactive_color          Color?
---@field secondary_active_color  Color?
---@field thumb_color             Color?
---@field disabled_active_color   Color?
---@field disabled_inactive_color Color?
---@field disabled_thumb_color    Color?
---@field overlay_color           Color?
---@field height                  number?
---@field track_height            number?
---@field track_inset             number?
---@field thumb_radius            number?
---@field overlay_radius          number?
---@overload fun(options?: _SliderThemeDataOptions): self
local SliderThemeData = std.class.new('SliderThemeData')

---@param options _SliderThemeDataOptions?
function SliderThemeData:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('SliderThemeData expects an options table'))
    end
    options = options or {}
    self.active_color = optional_color('SliderThemeData', 'active_color', options.active_color)
    self.inactive_color = optional_color('SliderThemeData', 'inactive_color', options.inactive_color)
    self.secondary_active_color = optional_color(
        'SliderThemeData', 'secondary_active_color', options.secondary_active_color
    )
    self.thumb_color = optional_color('SliderThemeData', 'thumb_color', options.thumb_color)
    self.disabled_active_color = optional_color(
        'SliderThemeData', 'disabled_active_color', options.disabled_active_color
    )
    self.disabled_inactive_color = optional_color(
        'SliderThemeData', 'disabled_inactive_color', options.disabled_inactive_color
    )
    self.disabled_thumb_color = optional_color('SliderThemeData', 'disabled_thumb_color', options.disabled_thumb_color)
    self.overlay_color = optional_color('SliderThemeData', 'overlay_color', options.overlay_color)
    self.height = optional_positive('SliderThemeData', 'height', options.height)
    self.track_height = optional_positive('SliderThemeData', 'track_height', options.track_height)
    self.track_inset = optional_non_negative('SliderThemeData', 'track_inset', options.track_inset)
    self.thumb_radius = optional_non_negative('SliderThemeData', 'thumb_radius', options.thumb_radius)
    self.overlay_radius = optional_non_negative('SliderThemeData', 'overlay_radius', options.overlay_radius)
end

---@class material._ProgressIndicatorThemeDataOptions
---@field color            Color?
---@field background_color Color?
---@field min_height       number?
---@field border_radius    number?

---@class material.ProgressIndicatorThemeData: std.object
---@field color            Color?
---@field background_color Color?
---@field min_height       number?
---@field border_radius    number?
---@overload fun(options?: _ProgressIndicatorThemeDataOptions): self
local ProgressIndicatorThemeData = std.class.new('ProgressIndicatorThemeData')

---@param options _ProgressIndicatorThemeDataOptions?
function ProgressIndicatorThemeData:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ProgressIndicatorThemeData expects an options table'))
    end
    options = options or {}
    self.color = optional_color('ProgressIndicatorThemeData', 'color', options.color)
    self.background_color = optional_color('ProgressIndicatorThemeData', 'background_color', options.background_color)
    self.min_height = optional_positive('ProgressIndicatorThemeData', 'min_height', options.min_height)
    self.border_radius = optional_non_negative('ProgressIndicatorThemeData', 'border_radius', options.border_radius)
end

---@class material._TooltipThemeDataOptions
---@field style    TextStyle?
---@field gap      number?
---@field margin   number?
---@field offset_x number?
---@field offset_y number?

---@class material.TooltipThemeData: std.object
---@field style    TextStyle?
---@field gap      number?
---@field margin   number?
---@field offset_x number?
---@field offset_y number?
---@overload fun(options?: _TooltipThemeDataOptions): self
local TooltipThemeData = std.class.new('TooltipThemeData')

---@param options _TooltipThemeDataOptions?
function TooltipThemeData:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('TooltipThemeData expects an options table'))
    end
    options = options or {}
    if options.style ~= nil and not std.isinstance(options.style, TextStyle) then
        raise(std.TypeError('TooltipThemeData.style must be a TextStyle'))
    end
    self.style = options.style
    self.gap = optional_non_negative('TooltipThemeData', 'gap', options.gap)
    self.margin = optional_non_negative('TooltipThemeData', 'margin', options.margin)
    self.offset_x = optional_finite('TooltipThemeData', 'offset_x', options.offset_x)
    self.offset_y = optional_finite('TooltipThemeData', 'offset_y', options.offset_y)
end

---@param value ButtonStyleOverride | _ButtonStyleOverrideOptions?
---@return ButtonStyleOverride?
local function normalize_button_theme(value)
    if value == nil then
        return nil
    end
    return ButtonStyle.override(value)
end

---@param value SliderThemeData | _SliderThemeDataOptions?
---@return SliderThemeData?
local function normalize_slider_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, SliderThemeData) then
        return value --[[@as SliderThemeData]]
    end
    return SliderThemeData(value)
end

---@param value ProgressIndicatorThemeData | _ProgressIndicatorThemeDataOptions?
---@return ProgressIndicatorThemeData?
local function normalize_progress_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, ProgressIndicatorThemeData) then
        return value --[[@as ProgressIndicatorThemeData]]
    end
    return ProgressIndicatorThemeData(value)
end

---@param value TooltipThemeData | _TooltipThemeDataOptions?
---@return TooltipThemeData?
local function normalize_tooltip_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, TooltipThemeData) then
        return value --[[@as TooltipThemeData]]
    end
    return TooltipThemeData(value)
end

-- == Theme ==================================================================

---@class material._ThemeDataOptions
---@field scale                    number?                                                                                        positive finite uniform layout scale
---@field background_color         Color?
---@field surface_color            Color?
---@field accent_color             Color?
---@field text_style               TextStyle?
---@field button_theme             ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field elevated_button_theme    ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field outlined_button_theme    ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field text_button_theme        ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field icon_button_theme        ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field slider_theme             SliderThemeData | _SliderThemeDataOptions | material.StyleClearSentinel?
---@field progress_indicator_theme ProgressIndicatorThemeData | _ProgressIndicatorThemeDataOptions | material.StyleClearSentinel?
---@field tooltip_theme            TooltipThemeData | _TooltipThemeDataOptions | material.StyleClearSentinel?

---@class material.ThemeData: std.object
---@field scale                    number
---@field background_color         Color
---@field surface_color            Color
---@field accent_color             Color
---@field text_style               TextStyle
---@field button_theme             ButtonStyleOverride?
---@field elevated_button_theme    ButtonStyleOverride?
---@field outlined_button_theme    ButtonStyleOverride?
---@field text_button_theme        ButtonStyleOverride?
---@field icon_button_theme        ButtonStyleOverride?
---@field slider_theme             SliderThemeData?
---@field progress_indicator_theme ProgressIndicatorThemeData?
---@field tooltip_theme            TooltipThemeData?
---@overload fun(options?: _ThemeDataOptions): self
local ThemeData = std.class.new('ThemeData')
ThemeData.CLEAR = CLEAR

local THEME_COMPONENT_FIELDS = {
    button_theme = true,
    elevated_button_theme = true,
    outlined_button_theme = true,
    text_button_theme = true,
    icon_button_theme = true,
    slider_theme = true,
    progress_indicator_theme = true,
    tooltip_theme = true
}

---@param options _ThemeDataOptions?
function ThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('ThemeData expects an options table'))
    end
    local scale = options.scale == nil and 1 or options.scale
    if not is_finite(scale) or scale <= 0 then
        raise(std.ValueError('ThemeData.scale must be a positive finite number'))
    end
    self.scale = scale
    self.background_color = options.background_color or Color.rgba(0x10151DDD)
    self.surface_color = options.surface_color or Color.rgba(0x202832EE)
    self.accent_color = options.accent_color or Color.rgba(0x68A0FFFF)
    self.text_style = options.text_style or TextStyle({ font_size = 14 })
    if not dataclass.isinstance(self.background_color, Color) or not dataclass.isinstance(self.surface_color, Color)
        or not dataclass.isinstance(self.accent_color, Color) then
        raise(std.TypeError('ThemeData colors must be Color values'))
    end
    if not std.isinstance(self.text_style, TextStyle) then
        raise(std.TypeError('ThemeData.text_style must be a TextStyle'))
    end
    self.button_theme = normalize_button_theme(options.button_theme ~= CLEAR and options.button_theme or nil)
    self.elevated_button_theme = normalize_button_theme(
        options.elevated_button_theme ~= CLEAR and options.elevated_button_theme or nil
    )
    self.outlined_button_theme = normalize_button_theme(
        options.outlined_button_theme ~= CLEAR and options.outlined_button_theme or nil
    )
    self.text_button_theme = normalize_button_theme(
        options.text_button_theme ~= CLEAR and options.text_button_theme or nil
    )
    self.icon_button_theme = normalize_button_theme(
        options.icon_button_theme ~= CLEAR and options.icon_button_theme or nil
    )
    self.slider_theme = normalize_slider_theme(options.slider_theme ~= CLEAR and options.slider_theme or nil)
    self.progress_indicator_theme = normalize_progress_theme(
        options.progress_indicator_theme ~= CLEAR and options.progress_indicator_theme or nil
    )
    self.tooltip_theme = normalize_tooltip_theme(options.tooltip_theme ~= CLEAR and options.tooltip_theme or nil)
end

---@param options _ThemeDataOptions?
---@return ThemeData
function ThemeData:copy_with(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ThemeData:copy_with expects an options table'))
    end
    local values = {
        scale = self.scale,
        background_color = self.background_color,
        surface_color = self.surface_color,
        accent_color = self.accent_color,
        text_style = self.text_style,
        button_theme = self.button_theme,
        elevated_button_theme = self.elevated_button_theme,
        outlined_button_theme = self.outlined_button_theme,
        text_button_theme = self.text_button_theme,
        icon_button_theme = self.icon_button_theme,
        slider_theme = self.slider_theme,
        progress_indicator_theme = self.progress_indicator_theme,
        tooltip_theme = self.tooltip_theme
    }
    for key, value in pairs(options or {}) do
        if value == CLEAR and THEME_COMPONENT_FIELDS[key] then
            values[key] = nil
        else
            values[key] = value
        end
    end
    return ThemeData(values)
end

---@class material._ThemeOptions
---@field data  ThemeData
---@field child Widget?
---@field key   any?

---@class material.Theme: InheritedWidget
---@field data  ThemeData
---@field child Widget?
---@overload fun(options: _ThemeOptions): self
local Theme = std.class.new('Theme', InheritedWidget)
local ThemeClass = Theme --[[@as std.class]]

---@param options _ThemeOptions
function Theme:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Theme expects an options table'))
    end
    self.key = options.key
    self.data = options.data or ThemeData()
    self.child = options.child
    if not std.isinstance(self.data, ThemeData) then
        raise(std.TypeError('Theme.data must be a ThemeData'))
    end
end

---@param old_widget Theme
---@return boolean
function Theme:update_should_notify(old_widget)
    return self.data ~= old_widget.data
end

---@param context BuildContext
---@return Theme
function Theme.of(context)
    require_context(context, 'Theme')
    local value = context:depend_on_inherited_widget_of_exact_type(ThemeClass)
    if value == nil then
        raise(std.RuntimeError('no Theme ancestor was found'))
    end
    return value --[[@as Theme]]
end

---@param context BuildContext
---@return Theme?
function Theme.maybe_of(context)
    require_context(context, 'Theme')
    return context:depend_on_inherited_widget_of_exact_type(ThemeClass) --[[@as Theme?]]
end

M.ThemeData = ThemeData
M.Theme = Theme
M.SliderThemeData = SliderThemeData
M.ProgressIndicatorThemeData = ProgressIndicatorThemeData
M.TooltipThemeData = TooltipThemeData
M.CLEAR = CLEAR

return M
