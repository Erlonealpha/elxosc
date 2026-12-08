---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local base = require 'src.material.button_base'
local color = require 'src.foundation.color'
local geometry = require 'src.foundation.geometry'

local ButtonBase = base.ButtonBase
local ButtonStyle = base.ButtonStyle
local copy_options = base.copy_options
local Color = color.Color
local EdgeInsets = geometry.EdgeInsets

local DEFAULT_STYLE = ButtonStyle({
    foreground_color = Color.rgba255(235, 235, 235),
    hover_color = Color.rgba255(55, 55, 55),
    pressed_color = Color.rgba255(75, 75, 75),
    radius = 20,
    padding = EdgeInsets.all(8)
})

---@class material._IconButtonOptions: material._ButtonBaseOptions
---@field icon   Widget?
---@field radius number?

---@class material.IconButton: material.ButtonBase
---@overload fun(options: _IconButtonOptions?): self
local IconButton = std.class.new('IconButton', ButtonBase)
---@param options _IconButtonOptions?
function IconButton:__init(options)
    options = options or {}
    local config = copy_options(options)
    config.child = config.child or config.icon
    config.default_style = DEFAULT_STYLE
    config.theme_slot = 'icon_button_theme'
    if config.radius ~= nil or config.padding ~= nil then
        local direct = ButtonStyle.override({ radius = config.radius, padding = config.padding })
        config.style_override = config.style_override and direct:merge(config.style_override) or direct
    end
    ButtonBase.__init(self, config)
end

---@class mod.src.material.icon_button
local M = {
    IconButton = IconButton
}

return M
