---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local paint_mod = require 'src.painting.paint'
local path_mod = require 'src.painting.path'
local animation_mod = require 'src.animation.controller'
local curve_mod = require 'src.animation.curve'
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
local Path = path_mod.Path
local AnimationController = animation_mod.AnimationController
local Curves = curve_mod.Curves
local CustomPaint = custom_paint_mod.CustomPaint
local GestureDetector = gesture_mod.GestureDetector
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local Theme = theme_mod.Theme

local DEFAULT_ACTIVE_COLOR = Color.rgba255(104, 160, 255)
local DEFAULT_CHECK_COLOR = Color.rgba255(16, 21, 29)
local DEFAULT_BORDER_COLOR = Color.rgba255(184, 196, 212)
local DEFAULT_HOVER_COLOR = Color.rgba255(255, 255, 255, 28)
local DEFAULT_PRESSED_COLOR = Color.rgba255(255, 255, 255, 48)
local DEFAULT_DISABLED_COLOR = Color.rgba255(132, 140, 152, 120)
local DEFAULT_SIZE = 18
local DEFAULT_BORDER_RADIUS = 3
local DEFAULT_BORDER_WIDTH = 2
local DEFAULT_HIT_EXPAND = 6
local DEFAULT_ANIM_DURATION = 0.12
local KAPPA = 0.5522847498307936

---@param path   Path
---@param rect   Rect
---@param radius number
local function add_rrect_ccw(path, rect, radius)
    local left, top, right, bottom = rect.left, rect.top, rect.right, rect.bottom
    local rad = math.min(math.max(0, radius or 0), math.min(right - left, bottom - top) * 0.5)
    if rad <= 0 then
        path:move_to(left, top)
        path:line_to(left, bottom)
        path:line_to(right, bottom)
        path:line_to(right, top)
        path:close()
        return
    end
    local ctrl = rad * KAPPA
    path:move_to(left + rad, top)
    path:cubic_to(left + rad - ctrl, top, left, top + rad - ctrl, left, top + rad)
    path:line_to(left, bottom - rad)
    path:cubic_to(left, bottom - rad + ctrl, left + rad - ctrl, bottom, left + rad, bottom)
    path:line_to(right - rad, bottom)
    path:cubic_to(right - rad + ctrl, bottom, right, bottom - rad + ctrl, right, bottom - rad)
    path:line_to(right, top + rad)
    path:cubic_to(right, top + rad - ctrl, right - rad + ctrl, top, right - rad, top)
    path:close()
end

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

---@param value    boolean?
---@param tristate boolean
---@return boolean?
local function next_checkbox_value(value, tristate)
    if not tristate then
        return not value
    end
    if value == false then
        return true
    end
    if value == true then
        return nil
    end
    return false
end

---@class material._CheckboxOptions
---@field value          boolean?
---@field tristate       boolean?
---@field on_changed     fun(value: boolean?)?
---@field enabled        boolean?
---@field interactive    boolean?
---@field active_color   Color?
---@field check_color    Color?
---@field border_color   Color?
---@field hover_color    Color?
---@field pressed_color  Color?
---@field disabled_color Color?
---@field size           number?
---@field border_radius  number?
---@field border_width   number?
---@field hit_expand     number?
---@field key            any?

---@class material.Checkbox: StatefulWidget
---@field value          boolean?
---@field tristate       boolean
---@field on_changed     fun(value: boolean?)?
---@field enabled        boolean
---@field interactive    boolean
---@field active_color   Color?
---@field check_color    Color?
---@field border_color   Color?
---@field hover_color    Color?
---@field pressed_color  Color?
---@field disabled_color Color?
---@field size           number?
---@field border_radius  number?
---@field border_width   number?
---@field hit_expand     number?
---@overload fun(options: _CheckboxOptions): self
local Checkbox = std.class.new('Checkbox', StatefulWidget)

---@param options _CheckboxOptions
function Checkbox:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Checkbox expects an options table'))
    end
    if options.tristate ~= nil and type(options.tristate) ~= 'boolean' then
        raise(std.TypeError('Checkbox.tristate must be a boolean'))
    end
    local tristate = options.tristate == true
    if not tristate then
        if type(options.value) ~= 'boolean' then
            raise(std.TypeError('Checkbox.value must be a boolean when tristate is false'))
        end
    elseif options.value ~= nil and type(options.value) ~= 'boolean' then
        raise(std.TypeError('Checkbox.value must be a boolean or nil when tristate is true'))
    end
    if options.on_changed ~= nil and type(options.on_changed) ~= 'function' then
        raise(std.TypeError('Checkbox.on_changed must be a function or nil'))
    end
    if options.enabled ~= nil and type(options.enabled) ~= 'boolean' then
        raise(std.TypeError('Checkbox.enabled must be a boolean'))
    end
    if options.interactive ~= nil and type(options.interactive) ~= 'boolean' then
        raise(std.TypeError('Checkbox.interactive must be a boolean'))
    end
    if options.size ~= nil and not is_finite_positive(options.size) then
        raise(std.ValueError('Checkbox.size must be a positive finite number'))
    end
    if options.border_radius ~= nil and not is_finite_non_negative(options.border_radius) then
        raise(std.ValueError('Checkbox.border_radius must be a non-negative finite number'))
    end
    if options.border_width ~= nil and not is_finite_non_negative(options.border_width) then
        raise(std.ValueError('Checkbox.border_width must be a non-negative finite number'))
    end
    if options.hit_expand ~= nil and not is_finite_non_negative(options.hit_expand) then
        raise(std.ValueError('Checkbox.hit_expand must be a non-negative finite number'))
    end
    self.key = options.key
    self.value = options.value
    self.tristate = tristate
    self.on_changed = options.on_changed
    self.enabled = options.enabled ~= nil and options.enabled or (options.on_changed ~= nil)
    self.interactive = options.interactive ~= false
    self.active_color = optional_color('Checkbox', 'active_color', options.active_color)
    self.check_color = optional_color('Checkbox', 'check_color', options.check_color)
    self.border_color = optional_color('Checkbox', 'border_color', options.border_color)
    self.hover_color = optional_color('Checkbox', 'hover_color', options.hover_color)
    self.pressed_color = optional_color('Checkbox', 'pressed_color', options.pressed_color)
    self.disabled_color = optional_color('Checkbox', 'disabled_color', options.disabled_color)
    self.size = options.size
    self.border_radius = options.border_radius
    self.border_width = options.border_width
    self.hit_expand = options.hit_expand
end

---@class material.CheckboxState: State
---@field widget        Checkbox
---@field hovered       boolean
---@field pressed       boolean
---@field fill_progress number
---@field private _anim AnimationController?
---@overload fun(): self
local CheckboxState = std.class.new('CheckboxState', State)

function CheckboxState:__init()
    std.super(CheckboxState, self, State).__init(self)
    self.hovered = false
    self.pressed = false
    self.fill_progress = 0
    self._anim = nil
end

function CheckboxState:init_state()
    local widget = self.widget
    local filled = widget.value == true or (widget.tristate and widget.value == nil)
    self.fill_progress = filled and 1 or 0
end

---@param old_widget Checkbox
function CheckboxState:did_update_widget(old_widget)
    local widget = self.widget
    if not widget.enabled or not widget.interactive then
        self.hovered = false
        self.pressed = false
    end
    local was_filled = old_widget.value == true or (old_widget.tristate and old_widget.value == nil)
    local is_filled = widget.value == true or (widget.tristate and widget.value == nil)
    if is_filled ~= was_filled then
        local scheduler = self.context and self.context.owner and self.context.owner.scheduler
        if scheduler == nil then
            self.fill_progress = is_filled and 1 or 0
        else
            if self._anim == nil then
                local anim = AnimationController(scheduler, {
                    duration = DEFAULT_ANIM_DURATION,
                    value = self.fill_progress,
                    curve = Curves.ease_out
                })
                anim:add_listener(function (controller)
                    local owner = self.context and self.context.owner
                    if self:is_mounted() and not (owner and owner._state_lock_depth > 0) then
                        self:set_state(function ()
                            self.fill_progress = controller.value
                        end)
                    end
                end)
                self._anim = anim
            end
            if is_filled then
                self._anim:forward()
            else
                self._anim:reverse()
            end
        end
    end
end

function CheckboxState:dispose()
    if self._anim ~= nil then
        self._anim:dispose()
        self._anim = nil
    end
end

---@param context BuildContext
---@return Widget
function CheckboxState:build(context)
    local widget = self.widget
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local checkbox_theme = theme_data and theme_data.checkbox_theme or nil

    local active_color = widget.active_color or (checkbox_theme and checkbox_theme.active_color)
        or (theme_data and theme_data.accent_color) or DEFAULT_ACTIVE_COLOR
    local check_color = widget.check_color or (checkbox_theme and checkbox_theme.check_color) or DEFAULT_CHECK_COLOR
    local border_color = widget.border_color or (checkbox_theme and checkbox_theme.border_color) or DEFAULT_BORDER_COLOR
    local hover_color = widget.hover_color or (checkbox_theme and checkbox_theme.hover_color) or DEFAULT_HOVER_COLOR
    local pressed_color = widget.pressed_color or (checkbox_theme and checkbox_theme.pressed_color)
        or DEFAULT_PRESSED_COLOR
    local disabled_color = widget.disabled_color or (checkbox_theme and checkbox_theme.disabled_color)
        or DEFAULT_DISABLED_COLOR
    local size = widget.size or (checkbox_theme and checkbox_theme.size) or DEFAULT_SIZE
    local border_radius = widget.border_radius
    if border_radius == nil then
        border_radius = checkbox_theme and checkbox_theme.border_radius
    end
    if border_radius == nil then
        border_radius = DEFAULT_BORDER_RADIUS
    end
    local border_width = widget.border_width
    if border_width == nil then
        border_width = checkbox_theme and checkbox_theme.border_width
    end
    if border_width == nil then
        border_width = DEFAULT_BORDER_WIDTH
    end
    local hit_expand = widget.hit_expand
    if hit_expand == nil then
        hit_expand = checkbox_theme and checkbox_theme.hit_expand
    end
    if hit_expand == nil then
        hit_expand = DEFAULT_HIT_EXPAND
    end

    local enabled = widget.enabled
    local checked = widget.value == true
    local mixed = widget.tristate and widget.value == nil
    local fill_progress = math.max(0, math.min(1, self.fill_progress))
    local hovered = enabled and self.hovered
    local pressed = enabled and self.pressed

    local paint_widget = CustomPaint({
        preferred_size = Size(size, size),
        draw = function (canvas, offset, box_size)
            local box_rect = Rect.from_ltwh(offset.x, offset.y, box_size.width, box_size.height)
            if pressed then
                local overlay = Rect.from_ltwh(offset.x - 3, offset.y - 3, box_size.width + 6, box_size.height + 6)
                canvas:draw_rrect(overlay, border_radius + 3, Paint(pressed_color, Style.FILL))
            elseif hovered then
                local overlay = Rect.from_ltwh(offset.x - 3, offset.y - 3, box_size.width + 6, box_size.height + 6)
                canvas:draw_rrect(overlay, border_radius + 3, Paint(hover_color, Style.FILL))
            end

            if fill_progress < 0.999 and border_width > 0 then
                local stroke_color = enabled and border_color or disabled_color
                local inset = math.min(border_width, math.min(box_size.width, box_size.height) * 0.5)
                if inset > 0 and box_size.width > inset * 2 and box_size.height > inset * 2 then
                    local frame = Path()
                    frame:add_rrect(box_rect, border_radius)
                    local inner_rect = Rect.from_ltwh(
                        offset.x + inset, offset.y + inset, box_size.width - inset * 2, box_size.height - inset * 2
                    )
                    add_rrect_ccw(frame, inner_rect, math.max(0, border_radius - inset))
                    canvas:draw_path(frame, Paint(stroke_color, Style.FILL))
                else
                    canvas:draw_rrect(box_rect, border_radius, Paint(stroke_color, Style.FILL))
                end
            end
            if fill_progress > 0.01 then
                local base_fill = enabled and active_color or disabled_color
                local fill_color = fill_progress >= 0.999 and base_fill
                    or Color(base_fill.r, base_fill.g, base_fill.b, base_fill.a * fill_progress)
                canvas:draw_rrect(box_rect, border_radius, Paint(fill_color, Style.FILL))
            end

            if fill_progress > 0.05 and checked then
                local mark = Path()
                local offset_x = offset.x
                local offset_y = offset.y
                local box_width = box_size.width
                local box_height = box_size.height
                mark:move_to(offset_x + box_width * 0.21, offset_y + box_height * 0.48)
                mark:line_to(offset_x + box_width * 0.42, offset_y + box_height * 0.65)
                mark:line_to(offset_x + box_width * 0.76, offset_y + box_height * 0.27)
                mark:line_to(offset_x + box_width * 0.84, offset_y + box_height * 0.34)
                mark:line_to(offset_x + box_width * 0.42, offset_y + box_height * 0.78)
                mark:line_to(offset_x + box_width * 0.14, offset_y + box_height * 0.55)
                mark:close()
                local mark_color = fill_progress >= 0.999 and check_color
                    or Color(check_color.r, check_color.g, check_color.b, check_color.a * fill_progress)
                canvas:draw_path(mark, Paint(mark_color, Style.FILL))
            elseif fill_progress > 0.05 and mixed then
                local dash_height = math.max(2, box_size.height * 0.12)
                local dash_inset = box_size.width * 0.22
                local mark_color = fill_progress >= 0.999 and check_color
                    or Color(check_color.r, check_color.g, check_color.b, check_color.a * fill_progress)
                canvas:draw_rect(
                    Rect.from_ltwh(
                        offset.x + dash_inset, offset.y + (box_size.height - dash_height) * 0.5,
                        box_size.width - dash_inset * 2, dash_height
                    ), Paint(mark_color, Style.FILL)
                )
            end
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
                    current.on_changed(next_checkbox_value(current.value, current.tristate))
                end
            end or nil
    })
end

---@return CheckboxState
function Checkbox:create_state()
    return CheckboxState()
end

---@class mod.src.material.checkbox
local M = {
    Checkbox = Checkbox,
    CheckboxState = CheckboxState
}

return M
