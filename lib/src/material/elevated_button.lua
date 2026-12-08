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
    background_color = Color.rgba255(55, 95, 160),
    hover_color = Color.rgba255(70, 110, 180),
    pressed_color = Color.rgba255(40, 75, 130),
    elevation = 2
})

---@class material._ElevatedButtonOptions: material._ButtonBaseOptions

---@class material.ElevatedButton: material.ButtonBase
---@overload fun(options: _ElevatedButtonOptions?): self
local ElevatedButton = std.class.new('ElevatedButton', ButtonBase)
---@param options _ElevatedButtonOptions?
function ElevatedButton:__init(options)
    options = options or {}
    local config = copy_options(options)
    config.default_style = DEFAULT_STYLE
    config.theme_slot = 'elevated_button_theme'
    ButtonBase.__init(self, config)
end

---@class mod.src.material.elevated_button
local M = {
    ElevatedButton = ElevatedButton
}

return M
