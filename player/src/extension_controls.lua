-- Fixed button cells and themed buttons for the player extension slots.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local layout_mod = require 'widgets'
local basic_mod = require 'material'
local geometry = require 'src.foundation.geometry'
local theme_mod = require 'player.src.theme'
local tooltip_mod = require 'player.src.tooltip'

local ipairs = ipairs

local StatelessWidget = widget_mod.StatelessWidget
local Widget = widget_mod.Widget
local Row = layout_mod.Row
local SizedBox = layout_mod.SizedBox
local PlayerTooltip = tooltip_mod.PlayerTooltip
local raise = std.raise

---@class player._PlayerControlBarOptions
---@field children Widget[]?
---@field key      any?

---@class player.PlayerControlBar: StatelessWidget
---@field children Widget[]
---@overload fun(options?: _PlayerControlBarOptions): self
local PlayerControlBar = std.class.new('PlayerControlBar', StatelessWidget)

---@param options _PlayerControlBarOptions?
function PlayerControlBar:__init(options)
    self.key = options and options.key
    self.children = {}
    for index, child in ipairs(options and options.children or {}) do
        if not std.isinstance(child, Widget) then
            raise(std.TypeError('PlayerControlBar.children must contain Widgets'))
        end
        self.children[index] = child
    end
end

---@return Widget[]
function PlayerControlBar:child_widgets()
    return self.children
end

---@return integer
function PlayerControlBar:control_count()
    return #self.children
end

---@param context Element
---@return Widget?
function PlayerControlBar:build(context)
    local role = theme_mod.PlayerTheme.role(context, 'side')
    local children = {}
    for index, child in ipairs(self.children) do
        children[index] = SizedBox({ width = role.cell_width, height = role.cell_height, child = child })
    end
    if #children == 0 then
        return SizedBox.shrink()
    end
    return Row({ children = children, spacing = role.spacing, main_axis_size = 'min', cross_alignment = 'center' })
end

---@class player._PlayerControlButtonOptions
---@field icon             string?
---@field on_click         fun()?
---@field on_right_click   fun()?
---@field on_shift_click   fun(button: PointerButton, event: PointerEvent?)?
---@field on_wheel         fun(delta: number)?
---@field soft_repeat      boolean?
---@field on_repeat        fun()?
---@field enabled          boolean?
---@field tooltip          string?
---@field disabled_tooltip string?
---@field role             PlayerControlRoleName?
---@field style            material.ButtonStyle?
---@field style_override   material.ButtonStyleOverride | material._ButtonStyleOverrideOptions?
---@field icon_size        number?
---@field icon_color       Color?
---@field key              any?

---@class player.PlayerControlButton: StatelessWidget
---@field icon             string
---@field on_click         fun()?
---@field on_right_click   fun()?
---@field on_shift_click   fun(button: PointerButton, event: PointerEvent?)?
---@field on_wheel         fun(delta: number)?
---@field soft_repeat      boolean
---@field on_repeat        fun()?
---@field enabled          boolean
---@field tooltip          string?
---@field disabled_tooltip string?
---@field role             PlayerControlRoleName
---@field style            material.ButtonStyle?
---@field style_override   material.ButtonStyleOverride | material._ButtonStyleOverrideOptions?
---@field icon_size        number?
---@field icon_color       Color?
---@overload fun(options?: _PlayerControlButtonOptions): self
local PlayerControlButton = std.class.new('PlayerControlButton', StatelessWidget)

---@param options _PlayerControlButtonOptions?
function PlayerControlButton:__init(options)
    options = options or {}
    self.key = options.key
    self.icon = options.icon or 'extension'
    self.on_click = options.on_click
    self.on_right_click = options.on_right_click
    self.on_shift_click = options.on_shift_click
    self.on_wheel = options.on_wheel
    self.soft_repeat = options.soft_repeat == true
    self.on_repeat = options.on_repeat
    self.enabled = options.enabled ~= false
    self.tooltip = options.tooltip
    self.disabled_tooltip = options.disabled_tooltip
    self.role = options.role or 'side'
    self.style = options.style
    self.style_override = options.style_override
    self.icon_size = options.icon_size
    self.icon_color = options.icon_color
end

---@param context Element
---@return Widget?
function PlayerControlButton:build(context)
    local role = theme_mod.PlayerTheme.role(context, self.role)
    local icon_color = self.icon_color or role.icon_color
    local icon_size = self.icon_size or role.icon_size
    local button = basic_mod.IconButton({
        icon = layout_mod.Container({
            alignment = geometry.Offset(0.5, 0.5),
            child = basic_mod.Icon(self.icon, { size = icon_size, color = icon_color })
        }),
        style = self.style or role.style,
        style_override = self.style_override,
        enabled = self.enabled,
        on_click = self.on_click,
        on_right_click = self.on_right_click,
        on_shift_click = self.on_shift_click,
        on_wheel = self.on_wheel,
        soft_repeat = self.soft_repeat,
        on_repeat = self.on_repeat
    })
    if self.tooltip or self.disabled_tooltip then
        return PlayerTooltip({
            child = button,
            text = self.tooltip,
            disabled_text = self.disabled_tooltip,
            enabled = self.enabled,
            style = role.tooltip_style
        })
    end
    return button
end

---@class mod.player.src.extension_controls
local M = {
    PlayerControlBar = PlayerControlBar,
    PlayerControlButton = PlayerControlButton
}

return M
