---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local paint_mod = require 'src.painting.paint'
local custom_paint_mod = require 'src.widgets.custom_paint'
local gesture_mod = require 'src.widgets.gesture_detector'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local theme_mod = require 'src.material.theme'

local math = math
local type = type

local raise = std.raise
local Color = color_mod.Color
local Size = geometry_mod.Size
local Rect = geometry_mod.Rect
local Paint = paint_mod.Paint
local Style = paint_mod.Style
local CustomPaint = custom_paint_mod.CustomPaint
local GestureDetector = gesture_mod.GestureDetector
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local Theme = theme_mod.Theme

local DEFAULT_ACTIVE_TRACK_COLOR = Color.rgba255(104, 160, 255)
local DEFAULT_INACTIVE_TRACK_COLOR = Color.rgba255(72, 82, 96)
local DEFAULT_ACTIVE_THUMB_COLOR = Color.rgba255(250, 252, 255)
local DEFAULT_INACTIVE_THUMB_COLOR = Color.rgba255(210, 218, 228)
local DEFAULT_HOVER_COLOR = Color.rgba255(255, 255, 255, 32)
local DEFAULT_DISABLED_TRACK_COLOR = Color.rgba255(64, 70, 78, 128)
local DEFAULT_DISABLED_THUMB_COLOR = Color.rgba255(146, 152, 160, 160)
local DEFAULT_TRACK_WIDTH = 38
local DEFAULT_TRACK_HEIGHT = 22
local DEFAULT_THUMB_RADIUS = 8
local DEFAULT_HIT_EXPAND = 4

---@param value any
---@return boolean
local function is_finite_positive(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge and value > 0
end

---@param value any
---@return boolean
local function is_finite_non_negative(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge and value >= 0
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

---@class material._SwitchOptions
---@field value                boolean
---@field on_changed           fun(value: boolean)?
---@field enabled              boolean?
---@field interactive          boolean?
---@field active_track_color   Color?
---@field inactive_track_color Color?
---@field active_thumb_color   Color?
---@field inactive_thumb_color Color?
---@field hover_color          Color?
---@field disabled_track_color Color?
---@field disabled_thumb_color Color?
---@field track_width          number?
---@field track_height         number?
---@field thumb_radius         number?
---@field hit_expand           number?
---@field key                  any?

---@class material.Switch: StatefulWidget
---@field value                boolean
---@field on_changed           fun(value: boolean)?
---@field enabled              boolean
---@field interactive          boolean
---@field active_track_color   Color?
---@field inactive_track_color Color?
---@field active_thumb_color   Color?
---@field inactive_thumb_color Color?
---@field hover_color          Color?
---@field disabled_track_color Color?
---@field disabled_thumb_color Color?
---@field track_width          number?
---@field track_height         number?
---@field thumb_radius         number?
---@field hit_expand           number?
---@overload fun(options: _SwitchOptions): self
local Switch = std.class.new('Switch', StatefulWidget)

---@param options _SwitchOptions
function Switch:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Switch expects an options table'))
    end
    if type(options.value) ~= 'boolean' then
        raise(std.TypeError('Switch.value must be a boolean'))
    end
    if options.on_changed ~= nil and type(options.on_changed) ~= 'function' then
        raise(std.TypeError('Switch.on_changed must be a function or nil'))
    end
    if options.enabled ~= nil and type(options.enabled) ~= 'boolean' then
        raise(std.TypeError('Switch.enabled must be a boolean'))
    end
    if options.interactive ~= nil and type(options.interactive) ~= 'boolean' then
        raise(std.TypeError('Switch.interactive must be a boolean'))
    end
    if options.track_width ~= nil and not is_finite_positive(options.track_width) then
        raise(std.ValueError('Switch.track_width must be a positive finite number'))
    end
    if options.track_height ~= nil and not is_finite_positive(options.track_height) then
        raise(std.ValueError('Switch.track_height must be a positive finite number'))
    end
    if options.thumb_radius ~= nil and not is_finite_positive(options.thumb_radius) then
        raise(std.ValueError('Switch.thumb_radius must be a positive finite number'))
    end
    if options.hit_expand ~= nil and not is_finite_non_negative(options.hit_expand) then
        raise(std.ValueError('Switch.hit_expand must be a non-negative finite number'))
    end
    self.key = options.key
    self.value = options.value
    self.on_changed = options.on_changed
    self.enabled = options.enabled ~= nil and options.enabled or (options.on_changed ~= nil)
    self.interactive = options.interactive ~= false
    self.active_track_color = optional_color('Switch', 'active_track_color', options.active_track_color)
    self.inactive_track_color = optional_color('Switch', 'inactive_track_color', options.inactive_track_color)
    self.active_thumb_color = optional_color('Switch', 'active_thumb_color', options.active_thumb_color)
    self.inactive_thumb_color = optional_color('Switch', 'inactive_thumb_color', options.inactive_thumb_color)
    self.hover_color = optional_color('Switch', 'hover_color', options.hover_color)
    self.disabled_track_color = optional_color('Switch', 'disabled_track_color', options.disabled_track_color)
    self.disabled_thumb_color = optional_color('Switch', 'disabled_thumb_color', options.disabled_thumb_color)
    self.track_width = options.track_width
    self.track_height = options.track_height
    self.thumb_radius = options.thumb_radius
    self.hit_expand = options.hit_expand
end

---@class material.SwitchState: State
---@field widget  Switch
---@field hovered boolean
---@field pressed boolean
---@overload fun(): self
local SwitchState = std.class.new('SwitchState', State)

function SwitchState:__init()
    std.super(SwitchState, self, State).__init(self)
    self.hovered = false
    self.pressed = false
end

---@param old_widget Switch
function SwitchState:did_update_widget(old_widget)
    local widget = self.widget
    if not widget.enabled or not widget.interactive then
        self.hovered = false
        self.pressed = false
    end
    local _ = old_widget
end

---@param context BuildContext
---@return Widget
function SwitchState:build(context)
    local widget = self.widget
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local switch_theme = theme_data and theme_data.switch_theme or nil

    local active_track_color = widget.active_track_color or (switch_theme and switch_theme.active_track_color)
        or (theme_data and theme_data.accent_color) or DEFAULT_ACTIVE_TRACK_COLOR
    local inactive_track_color = widget.inactive_track_color or (switch_theme and switch_theme.inactive_track_color)
        or DEFAULT_INACTIVE_TRACK_COLOR
    local active_thumb_color = widget.active_thumb_color or (switch_theme and switch_theme.active_thumb_color)
        or DEFAULT_ACTIVE_THUMB_COLOR
    local inactive_thumb_color = widget.inactive_thumb_color or (switch_theme and switch_theme.inactive_thumb_color)
        or DEFAULT_INACTIVE_THUMB_COLOR
    local hover_color = widget.hover_color or (switch_theme and switch_theme.hover_color) or DEFAULT_HOVER_COLOR
    local disabled_track_color = widget.disabled_track_color or (switch_theme and switch_theme.disabled_track_color)
        or DEFAULT_DISABLED_TRACK_COLOR
    local disabled_thumb_color = widget.disabled_thumb_color or (switch_theme and switch_theme.disabled_thumb_color)
        or DEFAULT_DISABLED_THUMB_COLOR
    local track_width = widget.track_width or (switch_theme and switch_theme.track_width) or DEFAULT_TRACK_WIDTH
    local track_height = widget.track_height or (switch_theme and switch_theme.track_height) or DEFAULT_TRACK_HEIGHT
    local thumb_radius = widget.thumb_radius or (switch_theme and switch_theme.thumb_radius) or DEFAULT_THUMB_RADIUS
    local hit_expand = widget.hit_expand
    if hit_expand == nil then
        hit_expand = switch_theme and switch_theme.hit_expand
    end
    if hit_expand == nil then
        hit_expand = DEFAULT_HIT_EXPAND
    end

    local enabled = widget.enabled
    local is_on = widget.value == true
    local hovered = enabled and self.hovered
    local pressed = enabled and self.pressed

    local paint_widget = CustomPaint({
        preferred_size = Size(track_width, track_height),
        draw = function (canvas, offset, box_size)
            local track_rect = Rect.from_ltwh(offset.x, offset.y, box_size.width, box_size.height)
            local track_radius = box_size.height * 0.5
            local track_color = not enabled and disabled_track_color
                or (is_on and active_track_color or inactive_track_color)
            canvas:draw_rrect(track_rect, track_radius, Paint(track_color, Style.FILL))

            local radius = math.min(thumb_radius, box_size.height * 0.5 - 1)
            local inset = math.max(2, (box_size.height - radius * 2) * 0.5)
            local thumb_center_x = is_on and (offset.x + box_size.width - inset - radius) or (offset.x + inset + radius)
            local thumb_center_y = offset.y + box_size.height * 0.5

            if hovered or pressed then
                local halo_radius = radius + (pressed and 4 or 3)
                canvas:draw_rrect(
                    Rect.from_ltwh(
                        thumb_center_x - halo_radius, thumb_center_y - halo_radius, halo_radius * 2, halo_radius * 2
                    ), halo_radius, Paint(hover_color, Style.FILL)
                )
            end

            local thumb_color = not enabled and disabled_thumb_color
                or (is_on and active_thumb_color or inactive_thumb_color)
            canvas:draw_rrect(
                Rect.from_ltwh(thumb_center_x - radius, thumb_center_y - radius, radius * 2, radius * 2), radius,
                Paint(thumb_color, Style.FILL)
            )
        end
    })

    if not widget.interactive then
        return paint_widget
    end

    local interactive_enabled = enabled and widget.on_changed ~= nil
    return GestureDetector(paint_widget, {
        expand = hit_expand,
        initial_hovered = self.hovered,
        initial_pressed = self.pressed,
        on_state_change = interactive_enabled
            and function (gesture)
                local next_hovered = gesture.hovered == true
                local next_pressed = gesture.pressed == true
                if next_hovered ~= self.hovered or next_pressed ~= self.pressed then
                    self:set_state(function ()
                        self.hovered = next_hovered
                        self.pressed = next_pressed
                    end)
                end
            end or nil,
        on_tap = interactive_enabled
            and function ()
                local current = self.widget
                if current.on_changed ~= nil then
                    current.on_changed(not current.value)
                end
            end or nil
    })
end

---@return SwitchState
function Switch:create_state()
    return SwitchState()
end

---@class mod.src.material.switch
local M = {
    Switch = Switch,
    SwitchState = SwitchState
}

return M
