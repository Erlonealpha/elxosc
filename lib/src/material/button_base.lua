-- Shared implementation for all button variants.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local animation_mod = require 'src.animation.controller'
local curve_mod = require 'src.animation.curve'
local text_style = require 'src.text.text_style'
local text_widgets = require 'src.widgets.text'
local gesture_widgets = require 'src.widgets.gesture_detector'
local container_mod = require 'src.widgets.container'
local decorated_mod = require 'src.widgets.decorated_box'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local style_mod = require 'src.material.button_style'
local theme_mod = require 'src.material.theme'
local transform_widgets = require 'src.widgets.transform_box'
local transform_box_mod = require 'src.render.transform_box'
local decorated_box_mod = require 'src.render.decorated_box'
local gesture_mod = require 'src.render.gesture'
local text_mod = require 'src.render.text'

local RenderTransformBox = transform_box_mod.RenderTransformBox
local RenderDecoratedBox = decorated_box_mod.RenderDecoratedBox
local RenderGesture = gesture_mod.RenderGesture
local RenderText = text_mod.RenderText
local ipairs = ipairs
local math = math
local pairs = pairs

local Color = color_mod.Color
local AnimationController = animation_mod.AnimationController
local Curves = curve_mod.Curves
local EdgeInsets = geometry.EdgeInsets
local Offset = geometry.Offset
local TextStyle = text_style.TextStyle
local Text = text_widgets.Text
local GestureDetector = gesture_widgets.GestureDetector
local Container = container_mod.Container
local Decoration = decorated_mod.Decoration
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local ButtonStyle = style_mod.ButtonStyle
local ButtonStyleOverride = style_mod.ButtonStyleOverride
local Theme = theme_mod.Theme
local TransformBox = transform_widgets.TransformBox
local Size = geometry.Size

local DEFAULT_BUTTON_STYLE = ButtonStyle()
local BUTTON_VISUAL_ANIM_DURATION = 0.09

---@param from_color Color?
---@param to_color   Color?
---@param progress   number
---@return Color?
local function lerp_optional_color(from_color, to_color, progress)
    if from_color == nil and to_color == nil then
        return nil
    end
    local clamped = math.max(0, math.min(1, progress))
    local start_c
    local end_c
    if from_color ~= nil and to_color ~= nil then
        start_c = from_color
        end_c = to_color
    elseif to_color ~= nil then
        start_c = Color(to_color.r, to_color.g, to_color.b, 0)
        end_c = to_color
    else
        ---@cast from_color - nil
        start_c = from_color
        end_c = Color(from_color.r, from_color.g, from_color.b, 0)
    end
    return Color(
        start_c.r + (end_c.r - start_c.r) * clamped, start_c.g + (end_c.g - start_c.g) * clamped,
        start_c.b + (end_c.b - start_c.b) * clamped, start_c.a + (end_c.a - start_c.a) * clamped
    )
end

---@class material._ButtonBaseOptions: material._ButtonStyleOptions
---@field key            any?
---@field label          string | number?
---@field child          Widget?
---@field on_click       fun()?
---@field on_right_click fun()?
---@field on_shift_click fun(button: PointerButton, event: PointerEvent?)?
---@field on_wheel       fun(delta: number)?
---@field soft_repeat    boolean?
---@field on_repeat      fun()?
---@field enabled        boolean?
---@field style          ButtonStyle?
---@field style_override ButtonStyleOverride | _ButtonStyleOverrideOptions?
---@field default_style  ButtonStyle?
---@field theme_slot     string?
---@field font_size      number?
---@field padding        EdgeInsets?

---@class material.ButtonState: State
---@field widget             ButtonBase
---@field hovered            boolean
---@field pressed            boolean
---@field _resolved_style    ButtonStyle?
---@field _repeat_ticker     Ticker?
---@field _repeat_ticks      integer
---@field _down_action_fired boolean
---@field _visual_anim       AnimationController?
---@field _visual_gesture    RenderGesture?
---@field _current_scale     number
---@field _from_scale        number
---@field _target_scale      number
---@field _current_bg        Color?
---@field _from_bg           Color?
---@field _target_bg         Color?
---@overload fun(): self
local ButtonState = std.class.new('ButtonState', State)
function ButtonState:init_state()
    self.hovered = false
    self.pressed = false
    self._resolved_style = nil
    self._repeat_ticker = nil
    self._repeat_ticks = 0
    self._down_action_fired = false
    self._visual_anim = nil
    self._visual_gesture = nil
    self._current_scale = 1
    self._from_scale = 1
    self._target_scale = 1
    self._current_bg = nil
    self._from_bg = nil
    self._target_bg = nil
end

function ButtonState:dispose()
    self:_stop_repeat()
    if self._visual_anim ~= nil then
        self._visual_anim:dispose()
        self._visual_anim = nil
    end
    self._visual_gesture = nil
end

function ButtonState:_stop_repeat()
    if self._repeat_ticker then
        self._repeat_ticker:stop()
        self._repeat_ticker = nil
    end
    self._repeat_ticks = 0
end

function ButtonState:_start_repeat()
    self:_stop_repeat()
    local context = self.context
    local owner = context and context.owner
    if not self.widget.soft_repeat or not owner or not owner.scheduler then
        return
    end
    self._repeat_ticker = self:create_ticker(function ()
        if not self.pressed or not self:is_mounted() then
            self:_stop_repeat()
            return
        end
        self._repeat_ticks = self._repeat_ticks + 1
        if self._repeat_ticks >= 15 and self._repeat_ticks % 5 == 0 then
            local widget = self.widget
            local callback = widget.on_repeat or widget.on_click
            if callback then
                callback()
            end
        end
    end)
    self._repeat_ticker:start()
end
---@return "normal" | "hover" | "pressed" | "disabled"
function ButtonState:visual_state()
    if not self.widget.enabled then
        return 'disabled'
    end
    if self.pressed then
        return 'pressed'
    end
    if self.hovered then
        return 'hover'
    end
    return 'normal'
end

---@param state          "normal" | "hover" | "pressed" | "disabled"
---@param style          ButtonStyle
---@param color_override Color?
---@return Decoration
function ButtonState:_decoration(state, style, color_override)
    local shadow_color = style:shadow_for(style.elevation)
    local shadow_offset = style.elevation > 0 and Offset(0, style.elevation) or nil
    local shadow_radius = style.elevation
    return Decoration({
        color = color_override ~= nil and color_override or style:background_for(state),
        radius = style.radius,
        border_width = style.border_width,
        border_color = style.border_color,
        shadow_color = shadow_color,
        shadow_offset = shadow_offset,
        shadow_radius = shadow_radius
    })
end

---@param context Element?
---@return ButtonStyle
function ButtonState:_resolve_style(context)
    local button = self.widget
    ---@type ButtonStyle
    local resolved = button.explicit_style or button.default_style or DEFAULT_BUTTON_STYLE
    if not button.explicit_style then
        if context and button.theme_slot then
            local scope = Theme.maybe_of(context)
            local theme_override = scope and scope.data and scope.data[button.theme_slot]
            if theme_override then
                resolved = resolved:merge(theme_override)
            end
        end
    end
    if button.style_override then
        resolved = resolved:merge(button.style_override)
    end
    self._resolved_style = resolved
    return resolved
end

---@param gesture RenderGesture
---@param style   ButtonStyle
---@param state   "normal" | "hover" | "pressed" | "disabled"
---@param factor  number
---@param bg      Color?
function ButtonState:_apply_animated_visuals(gesture, style, state, factor, bg)
    local children = gesture:children()
    local transform = children[1]
    if not std.isinstance(transform, RenderTransformBox) then
        return
    end
    transform:set_scale(Size(factor, factor))
    local visual_children = transform:children()
    local decorated = visual_children[1]
    if std.isinstance(decorated, RenderDecoratedBox) then
        decorated:set_decoration(self:_decoration(state, style, bg))
    end
end

---@param gesture RenderGesture
function ButtonState:_update_visual(gesture)
    local button = self.widget
    local style = self._resolved_style or button.style
    self.hovered = gesture.hovered
    self.pressed = gesture.pressed
    if not self.pressed then
        self:_stop_repeat()
    end
    local state = self:visual_state()
    local children = gesture:children()
    local transform = children[1]
    if not std.isinstance(transform, RenderTransformBox) then
        return
    end
    local target_scale = state == 'hover' and style.hover_scale or 1
    local target_bg = style:background_for(state)
    local scheduler = self.context and self.context.owner and self.context.owner.scheduler
    if scheduler == nil then
        self._current_scale = target_scale
        self._current_bg = target_bg
        self._target_scale = target_scale
        self._target_bg = target_bg
        self:_apply_animated_visuals(gesture, style, state, target_scale, target_bg)
    else
        self._visual_gesture = gesture
        self._from_scale = self._current_scale
        self._from_bg = self._current_bg ~= nil and self._current_bg or style:background_for('normal')
        self._target_scale = target_scale
        self._target_bg = target_bg
        if self._from_scale == target_scale and self._from_bg == target_bg then
            self:_apply_animated_visuals(gesture, style, state, target_scale, target_bg)
        else
            if self._visual_anim == nil then
                local anim = AnimationController(scheduler, {
                    duration = BUTTON_VISUAL_ANIM_DURATION,
                    value = 0,
                    curve = Curves.ease_out
                })
                anim:add_listener(function (controller)
                    if not self:is_mounted() or self._visual_gesture == nil then
                        return
                    end
                    local progress = controller.value
                    local cur_scale = self._from_scale + (self._target_scale - self._from_scale) * progress
                    local cur_bg = lerp_optional_color(self._from_bg, self._target_bg, progress)
                    self._current_scale = cur_scale
                    self._current_bg = cur_bg
                    local active_style = self._resolved_style or button.style
                    self:_apply_animated_visuals(
                        self._visual_gesture, active_style, self:visual_state(), cur_scale, cur_bg
                    )
                end)
                self._visual_anim = anim
            end
            self._visual_anim:forward(0)
        end
    end
    local foreground = style:foreground_for(state)
    local shadow_color = state == 'hover' and style.hover_shadow_color or nil
    local shadow_radius = shadow_color and style.hover_shadow_radius or nil
    ---@param node RenderObject
    local function update_text(node)
        if std.isinstance(node, RenderText) then
            node:set_color_override(foreground)
            node:set_glow_override(shadow_color, shadow_radius)
        end
        for _, child in ipairs(node:children()) do
            update_text(child)
        end
    end
    update_text(transform)
end

---@param context Element?
---@return Widget
function ButtonState:build(context)
    local button = self.widget
    local style = self:_resolve_style(context)
    local state = self:visual_state()
    local child = button.child
    if not child then
        child = Text(button.label or '', {
            style = TextStyle({
                font_size = button.font_size or 16,
                color = style:foreground_for(state)
            })
        })
    end
    local decoration = self:_decoration(state, style)
    local body = Container({
        child = child,
        padding = style.padding or EdgeInsets.symmetric(12, 6),
        decoration = decoration
    })
    if not button.enabled
        or (not button.on_click and not button.on_right_click and not button.on_shift_click and not button.on_wheel) then
        return GestureDetector(TransformBox(body), {
            on_state_change = function (gesture)
                self:_update_visual(gesture)
            end
        })
    end
    local factor = state == 'hover' and style.hover_scale or 1
    local visual = TransformBox(body, { scale = Size(factor, factor) })
    return GestureDetector(visual, {
        initial_hovered = self.hovered,
        initial_pressed = self.pressed,
        on_enter = function () end,
        on_leave = function () end,
        on_state_change = function (gesture)
            self:_update_visual(gesture)
        end,
        on_button_down = function (_, button_name, _, event)
            self._down_action_fired = false
            if button_name == 'left' and not (event and event.modifiers and event.modifiers.shift) then
                if button.soft_repeat and button.on_click then
                    button.on_click()
                    self._down_action_fired = true
                end
                self:_start_repeat()
            end
            if button_name ~= nil and event and event.modifiers and event.modifiers.shift and button.on_shift_click then
                button.on_shift_click(button_name, event)
                return true
            end
            if button_name == 'middle' and button.on_shift_click then
                button.on_shift_click('left', event)
                return true
            end
            if button_name == 'right' and button.on_right_click then
                button.on_right_click()
                return true
            end
            return false
        end,
        on_wheel = button.on_wheel
            and function (_, delta)
                button.on_wheel(delta)
                return true
            end or nil,
        on_tap = function ()
            if self._down_action_fired then
                self._down_action_fired = false
            elseif button.on_click then
                button.on_click()
            end
        end
    })
end

---@class material.ButtonBase: StatefulWidget
---@field label          string | number?
---@field child          Widget?
---@field on_click       fun()?
---@field on_right_click fun()?
---@field on_shift_click fun(button: PointerButton, event: PointerEvent?)?
---@field on_wheel       fun(delta: number)?
---@field soft_repeat    boolean
---@field on_repeat      fun()?
---@field enabled        boolean
---@field style          ButtonStyle
---@field explicit_style ButtonStyle?
---@field style_override ButtonStyleOverride?
---@field default_style  ButtonStyle
---@field theme_slot     string?
---@field font_size      number?
---@overload fun(options: _ButtonBaseOptions?): self
local ButtonBase = std.class.new('ButtonBase', StatefulWidget)
---@param options _ButtonBaseOptions?
function ButtonBase:__init(options)
    options = options or {}
    self.key = options.key
    self.label = options.label
    self.child = options.child
    self.on_click = options.on_click
    self.on_right_click = options.on_right_click
    self.on_shift_click = options.on_shift_click
    self.on_wheel = options.on_wheel
    self.soft_repeat = options.soft_repeat == true
    self.on_repeat = options.on_repeat
    self.enabled = options.enabled ~= false
    self.default_style = options.default_style or DEFAULT_BUTTON_STYLE
    self.theme_slot = options.theme_slot
    self.explicit_style = options.style
    self.style_override = options.style_override ~= nil and ButtonStyle.override(options.style_override) or nil
    local base_style = self.explicit_style or self.default_style
    self.style = self.style_override and base_style:merge(self.style_override) or base_style
    self.font_size = options.font_size
end

---@generic T: table
---@param options T
---@return T
local function copy_options(options)
    local copy = {}
    for key, value in pairs(options) do
        copy[key] = value
    end
    return copy
end
---@return ButtonState
function ButtonBase:create_state()
    return ButtonState()
end

---@return Widget[]
function ButtonBase:child_widgets()
    if self.child then
        return { self.child }
    end
    return {}
end

---@class mod.src.material.button_base
local M = {
    ButtonBase = ButtonBase,
    ButtonStyle = ButtonStyle,
    copy_options = copy_options
}

return M
