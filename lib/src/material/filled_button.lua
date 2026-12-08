---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local base = require 'src.material.button_base'
local color = require 'src.foundation.color'

local ButtonBase = base.ButtonBase
local ButtonStyle = base.ButtonStyle
local copy_options = base.copy_options
local Color = color.Color

local DEFAULT_STYLE = ButtonStyle({
    background_color = Color.rgba255(84, 136, 232),
    hover_color = Color.rgba255(104, 154, 244),
    pressed_color = Color.rgba255(68, 118, 210),
    text_color = Color.rgba255(250, 252, 255),
    radius = 6
})

local TONAL_STYLE = ButtonStyle({
    background_color = Color.rgba255(52, 68, 92, 230),
    hover_color = Color.rgba255(68, 88, 118, 240),
    pressed_color = Color.rgba255(42, 56, 78, 245),
    text_color = Color.rgba255(232, 240, 252),
    radius = 6
})

---@class material._FilledButtonOptions: material._ButtonBaseOptions
---@field tonal boolean?

---@class material.FilledButton: material.ButtonBase
---@field is_tonal boolean
---@overload fun(options: _FilledButtonOptions?): self
local FilledButton = std.class.new('FilledButton', ButtonBase)

---@param options _FilledButtonOptions?
function FilledButton:__init(options)
    options = options or {}
    local config = copy_options(options)
    local is_tonal = options.tonal == true
    self.is_tonal = is_tonal
    config.default_style = is_tonal and TONAL_STYLE or DEFAULT_STYLE
    config.theme_slot = 'filled_button_theme'
    ButtonBase.__init(self, config)
end

---@param options _FilledButtonOptions?
---@return FilledButton
function FilledButton.tonal(options)
    local config = copy_options(options or {})
    config.tonal = true
    return FilledButton(config)
end

---@class mod.src.material.filled_button
local M = {
    FilledButton = FilledButton
}

return M
