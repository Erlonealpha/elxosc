-- Reusable button visual state and style values.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'

local math = math
local pairs = pairs
local type = type

local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local raise = std.raise

---@class material.StyleClearSentinel
local CLEAR = {}

local OPTIONAL_FIELDS = {
    background_color = true,
    hover_foreground_color = true,
    pressed_foreground_color = true,
    disabled_foreground_color = true,
    hover_color = true,
    pressed_color = true,
    disabled_color = true,
    border_color = true,
    padding = true,
    hover_shadow_color = true
}

local COLOR_FIELDS = {
    background_color = true,
    foreground_color = true,
    hover_foreground_color = true,
    pressed_foreground_color = true,
    disabled_foreground_color = true,
    hover_color = true,
    pressed_color = true,
    disabled_color = true,
    border_color = true,
    hover_shadow_color = true
}

local NON_NEGATIVE_FIELDS = { border_width = true, radius = true, elevation = true, hover_shadow_radius = true }

---@param value number
---@return boolean
local function is_finite_number(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

---@param name  string
---@param value any
local function validate_style_field(name, value)
    if value == CLEAR then
        if not OPTIONAL_FIELDS[name] then
            raise(std.ValueError('ButtonStyle.' .. name .. ' cannot be cleared'))
        end
        return
    end
    if COLOR_FIELDS[name] then
        if not dataclass.isinstance(value, Color) then
            raise(std.TypeError('ButtonStyle.' .. name .. ' must be a Color'))
        end
        return
    end
    if name == 'padding' then
        if not dataclass.isinstance(value, EdgeInsets) then
            raise(std.TypeError('ButtonStyle.padding must be an EdgeInsets'))
        end
        return
    end
    if name == 'hover_scale' then
        if not is_finite_number(value) or value <= 0 then
            raise(std.ValueError('ButtonStyle.hover_scale must be a positive finite number'))
        end
        return
    end
    if NON_NEGATIVE_FIELDS[name] then
        if not is_finite_number(value) or value < 0 then
            raise(std.ValueError('ButtonStyle.' .. name .. ' must be a non-negative finite number'))
        end
        return
    end
end

---@class material._ButtonStyleOverrideOptions
---@field background_color          Color | material.StyleClearSentinel?
---@field color                     Color | material.StyleClearSentinel?
---@field foreground_color          Color?
---@field hover_foreground_color    Color | material.StyleClearSentinel?
---@field pressed_foreground_color  Color | material.StyleClearSentinel?
---@field disabled_foreground_color Color | material.StyleClearSentinel?
---@field hover_color               Color | material.StyleClearSentinel?
---@field pressed_color             Color | material.StyleClearSentinel?
---@field disabled_color            Color | material.StyleClearSentinel?
---@field border_color              Color | material.StyleClearSentinel?
---@field border_width              number?
---@field radius                    number?
---@field padding                   EdgeInsets | material.StyleClearSentinel?
---@field elevation                 number?
---@field hover_scale               number?
---@field hover_shadow_color        Color | material.StyleClearSentinel?
---@field hover_shadow_radius       number?

---@class material.ButtonStyleOverride: std.object
---@field _values table<string, any>
---@overload fun(options?: _ButtonStyleOverrideOptions): self
local ButtonStyleOverride = std.class.new('ButtonStyleOverride')

---@param options _ButtonStyleOverrideOptions?
function ButtonStyleOverride:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ButtonStyleOverride expects an options table'))
    end
    local values = {}
    if options ~= nil then
        local source = std.isinstance(options, ButtonStyleOverride) and options._values or options
        for key, value in pairs(source) do
            local field = key == 'color' and 'background_color' or key
            if field == 'background_color' and key == 'color' and source.background_color ~= nil then
                goto continue
            end
            if COLOR_FIELDS[field] or NON_NEGATIVE_FIELDS[field] or field == 'padding' or field == 'hover_scale' then
                validate_style_field(field, value)
                values[field] = value
            end
            ::continue::
        end
    end
    self._values = values
end

---@param name string
---@return any
function ButtonStyleOverride:get(name)
    return self._values[name]
end

---@param other ButtonStyleOverride | _ButtonStyleOverrideOptions?
---@return ButtonStyleOverride
function ButtonStyleOverride:merge(other)
    if other == nil then
        return self
    end
    local normalized = std.isinstance(other, ButtonStyleOverride) and other or ButtonStyleOverride(other)
    local merged = {}
    for key, value in pairs(self._values) do
        merged[key] = value
    end
    for key, value in pairs(normalized._values) do
        merged[key] = value
    end
    return ButtonStyleOverride(merged)
end

---@class material._ButtonStyleOptions
---@field background_color          Color?
---@field color                     Color?
---@field foreground_color          Color?
---@field hover_foreground_color    Color?
---@field pressed_foreground_color  Color?
---@field disabled_foreground_color Color?
---@field hover_color               Color?
---@field pressed_color             Color?
---@field disabled_color            Color?
---@field border_color              Color?
---@field border_width              number?
---@field radius                    number?
---@field padding                   EdgeInsets?
---@field elevation                 number?
---@field hover_scale               number?     positive paint-only scale used while hovered
---@field hover_shadow_color        Color?
---@field hover_shadow_radius       number?

---@class material.ButtonStyle: std.object
---@field background_color          Color?
---@field foreground_color          Color
---@field hover_foreground_color    Color?
---@field pressed_foreground_color  Color?
---@field disabled_foreground_color Color?
---@field hover_color               Color?
---@field pressed_color             Color?
---@field disabled_color            Color?
---@field border_color              Color?
---@field border_width              number
---@field radius                    number
---@field padding                   EdgeInsets?
---@field elevation                 number
---@field hover_scale               number
---@field hover_shadow_color        Color?
---@field hover_shadow_radius       number
---@overload fun(options: _ButtonStyleOptions?): self
local ButtonStyle = std.class.new('ButtonStyle')
ButtonStyle.CLEAR = CLEAR

---@param options _ButtonStyleOverrideOptions | ButtonStyleOverride?
---@return ButtonStyleOverride
function ButtonStyle.override(options)
    if std.isinstance(options, ButtonStyleOverride) then
        return options --[[@as ButtonStyleOverride]]
    end
    return ButtonStyleOverride(options)
end

---@param options _ButtonStyleOptions?
function ButtonStyle:__init(options)
    options = options or {}
    self.background_color = options.background_color or options.color
    self.foreground_color = options.foreground_color or Color.rgba255(255, 255, 255)
    self.hover_foreground_color = options.hover_foreground_color
    self.pressed_foreground_color = options.pressed_foreground_color
    self.disabled_foreground_color = options.disabled_foreground_color
    self.hover_color = options.hover_color
    self.pressed_color = options.pressed_color
    self.disabled_color = options.disabled_color or Color.rgba255(85, 85, 85)
    self.border_color = options.border_color
    self.border_width = options.border_width or 0
    self.radius = options.radius or 4
    self.padding = options.padding
    self.elevation = options.elevation or 0
    self.hover_scale = options.hover_scale == nil and 1 or options.hover_scale
    self.hover_shadow_color = options.hover_shadow_color
    self.hover_shadow_radius = options.hover_shadow_radius or 0
    if type(self.hover_scale) ~= 'number' or self.hover_scale <= 0
        or self.hover_scale == math.huge or self.hover_scale ~= self.hover_scale then
        raise(std.ValueError('ButtonStyle.hover_scale must be a positive finite number'))
    end
end

---@param state "normal" | "hover" | "pressed" | "disabled"
---@return Color
function ButtonStyle:foreground_for(state)
    if state == 'disabled' then
        return self.disabled_foreground_color or self.foreground_color
    end
    if state == 'pressed' then
        return self.pressed_foreground_color or self.hover_foreground_color or self.foreground_color
    end
    if state == 'hover' then
        return self.hover_foreground_color or self.foreground_color
    end
    return self.foreground_color
end

---@param state "normal" | "hover" | "pressed" | "disabled"
---@return Color?
function ButtonStyle:background_for(state)
    if state == 'disabled' then
        return self.disabled_color
    end
    if state == 'pressed' then
        return self.pressed_color or self.hover_color or self.background_color
    end
    if state == 'hover' then
        return self.hover_color or self.background_color
    end
    return self.background_color
end

---@param options _ButtonStyleOptions?
---@return ButtonStyle
function ButtonStyle:copy_with(options)
    options = options or {}
    local values = {}
    for key, value in pairs(self) do
        values[key] = value
    end
    for key, value in pairs(options) do
        values[key] = value
    end
    return ButtonStyle(values)
end

---@param override ButtonStyleOverride | _ButtonStyleOverrideOptions?
---@return ButtonStyle
function ButtonStyle:merge(override)
    if override == nil then
        return self
    end
    local sparse = std.isinstance(override, ButtonStyleOverride) and override or ButtonStyleOverride(override)
    local values = {
        background_color = self.background_color,
        foreground_color = self.foreground_color,
        hover_foreground_color = self.hover_foreground_color,
        pressed_foreground_color = self.pressed_foreground_color,
        disabled_foreground_color = self.disabled_foreground_color,
        hover_color = self.hover_color,
        pressed_color = self.pressed_color,
        disabled_color = self.disabled_color,
        border_color = self.border_color,
        border_width = self.border_width,
        radius = self.radius,
        padding = self.padding,
        elevation = self.elevation,
        hover_scale = self.hover_scale,
        hover_shadow_color = self.hover_shadow_color,
        hover_shadow_radius = self.hover_shadow_radius
    }
    local cleared_disabled_color = false
    for key, value in pairs(sparse._values) do
        if value == CLEAR then
            values[key] = nil
            if key == 'disabled_color' then
                cleared_disabled_color = true
            end
        else
            values[key] = value
        end
    end
    local merged = ButtonStyle(values)
    if cleared_disabled_color then
        merged.disabled_color = nil
    end
    return merged
end

---@param elevation number
---@return Color?
function ButtonStyle:shadow_for(elevation)
    if elevation <= 0 then
        return nil
    end
    return Color.rgba255(0, 0, 0, math.min(100, 18 + elevation * 8))
end

---@class mod.src.material.button_style
local M = {
    ButtonStyle = ButtonStyle,
    ButtonStyleOverride = ButtonStyleOverride,
    CLEAR = CLEAR
}

return M
