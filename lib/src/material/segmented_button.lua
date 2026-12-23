-- Compact segmented radio selector with a sliding pill indicator animation.
-- Zero idle tickers when settled.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local paint_mod = require 'src.painting.paint'
local text_style_mod = require 'src.text.text_style'
local text_layout_mod = require 'src.text.text_layout'
local ambient_mod = require 'src.widgets.ambient'
local curve_mod = require 'src.animation.curve'
local animation_mod = require 'src.animation.controller'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local container_mod = require 'src.widgets.container'
local custom_paint_mod = require 'src.widgets.custom_paint'
local flex_mod = require 'src.widgets.flex'
local gesture_mod = require 'src.widgets.gesture_detector'
local stack_mod = require 'src.widgets.stack'
local sized_box_mod = require 'src.widgets.sized_box'
local text_widget_mod = require 'src.widgets.text'
local theme_mod = require 'src.material.theme'

local ipairs = ipairs
local math = math
local type = type

local max = math.max
local raise = std.raise
local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Color = color_mod.Color
local Paint = paint_mod.Paint
local TextStyle = text_style_mod.TextStyle
local Curves = curve_mod.Curves
local AnimationController = animation_mod.AnimationController
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State
local Container = container_mod.Container
local CustomPaint = custom_paint_mod.CustomPaint
local Row = flex_mod.Row
local GestureDetector = gesture_mod.GestureDetector
local Stack = stack_mod.Stack
local SizedBox = sized_box_mod.SizedBox
local Text = text_widget_mod.Text
local Theme = theme_mod.Theme
local SegmentedButtonThemeData = theme_mod.SegmentedButtonThemeData

---@class mod.src.material.segmented_button
local M = {}

---@class material.SegmentItem
---@field value    any
---@field label    string
---@field enabled? boolean

---@class material._SegmentedButtonOptions
---@field value               any
---@field segments            material.SegmentItem[]
---@field on_changed?         fun(value: any)
---@field enabled?            boolean
---@field width?              number
---@field height?             number
---@field animation_duration? number
---@field theme?              SegmentedButtonThemeData | _SegmentedButtonThemeDataOptions
---@field key?                any

---@class material.SegmentedButton: StatefulWidget
---@field value              any
---@field segments           material.SegmentItem[]
---@field on_changed         (fun(value: any))?
---@field enabled            boolean
---@field width              number?
---@field height             number?
---@field animation_duration number?
---@field theme              SegmentedButtonThemeData?
---@overload fun(options: material._SegmentedButtonOptions): self
local SegmentedButton = std.class.new('SegmentedButton', StatefulWidget)

---@param options material._SegmentedButtonOptions
function SegmentedButton:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('SegmentedButton expects an options table'))
    end
    if type(options.segments) ~= 'table' or #options.segments == 0 then
        raise(std.ValueError('SegmentedButton.segments must be a non-empty array'))
    end
    if options.on_changed ~= nil and type(options.on_changed) ~= 'function' then
        raise(std.TypeError('SegmentedButton.on_changed must be a function or nil'))
    end
    local seg_theme = options.theme
    if seg_theme ~= nil and not std.isinstance(seg_theme, SegmentedButtonThemeData) then
        seg_theme = SegmentedButtonThemeData(seg_theme)
    end
    local segments = {}
    for index, item in ipairs(options.segments) do
        if type(item) ~= 'table' or type(item.label) ~= 'string' then
            raise(std.TypeError('SegmentedButton.segments entries must have a string label'))
        end
        segments[index] = { value = item.value, label = item.label, enabled = item.enabled ~= false }
    end
    self.key = options.key
    self.value = options.value
    self.segments = segments
    self.on_changed = options.on_changed
    self.enabled = options.enabled ~= false and options.on_changed ~= nil
    self.width = options.width
    self.height = options.height
    self.animation_duration = options.animation_duration
    self.theme = seg_theme --[[@as SegmentedButtonThemeData?]]
end

--- Equal-width cells must accommodate every selection without resizing.
---@param context   BuildContext
---@param segments  material.SegmentItem[]
---@param font_size number?
---@return number?
function SegmentedButton.measure_width(context, segments, font_size)
    local scope = ambient_mod.TextLayoutScope.maybe_of(context)
    local layout = (scope and scope.layout) or text_layout_mod.get_default()
    if not layout then
        return nil
    end
    if not font_size then
        local theme = Theme.maybe_of(context)
        local inherited = theme and theme.data.segmented_button_theme
        font_size = inherited and inherited.font_size or 11
    end
    local style = TextStyle({ font_size = font_size, bold = true })
    local width = 52
    for _, item in ipairs(segments) do
        width = max(width, layout:measure_line(item.label, style) + 18)
    end
    return width * #segments
end

---@class material._SegmentedButtonVisuals
---@field track_color         Color
---@field indicator_color     Color
---@field border_color        Color
---@field text_color          Color
---@field selected_text_color Color
---@field hover_color         Color
---@field radius              number
---@field height              number
---@field font_size           number
---@field animation_duration  number

---@param segments material.SegmentItem[]
---@param value    any
---@return integer
local function find_selected_index(segments, value)
    for index, item in ipairs(segments) do
        if item.value == value then
            return index
        end
    end
    return 1
end

---@class material.SegmentedButtonState: State
---@field widget              material.SegmentedButton
---@field hovered_index       integer?
---@field indicator_pos       number
---@field private _from_pos   number
---@field private _target_pos number
---@field private _anim       AnimationController?
---@overload fun(): self
local SegmentedButtonState = std.class.new('SegmentedButtonState', State)

function SegmentedButtonState:__init()
    std.super(SegmentedButtonState, self, State).__init(self)
    self.hovered_index = nil
    self.indicator_pos = 1
    self._from_pos = 1
    self._target_pos = 1
    self._anim = nil
end

function SegmentedButtonState:init_state()
    local widget = self.widget --[[@as material.SegmentedButton]]
    local idx = find_selected_index(widget.segments, widget.value)
    self.indicator_pos = idx
    self._from_pos = idx
    self._target_pos = idx
end

---@param old_widget material.SegmentedButton
function SegmentedButtonState:did_update_widget(old_widget)
    local widget = self.widget --[[@as material.SegmentedButton]]
    local next_idx = find_selected_index(widget.segments, widget.value)
    if next_idx == self._target_pos then
        local _ = old_widget
        return
    end
    local duration = widget.animation_duration
    if duration == nil then
        duration = 0.14
    end
    local scheduler = self.context and self.context.owner and self.context.owner.scheduler
    if scheduler == nil or duration <= 0 then
        self.indicator_pos = next_idx
        self._from_pos = next_idx
        self._target_pos = next_idx
        return
    end
    self._from_pos = self.indicator_pos
    self._target_pos = next_idx
    if self._anim == nil then
        local anim = AnimationController(scheduler, {
            duration = duration,
            value = 0,
            curve = Curves.ease_out
        })
        anim:add_listener(function (controller)
            local owner = self.context and self.context.owner
            if self:is_mounted() and not (owner and owner._state_lock_depth > 0) then
                self:set_state(function ()
                    self.indicator_pos = self._from_pos + (self._target_pos - self._from_pos) * controller.value
                end)
            end
        end)
        self._anim = anim
    else
        self._anim.duration = duration
    end
    self._anim:forward(0)
end

function SegmentedButtonState:dispose()
    if self._anim ~= nil then
        self._anim:dispose()
        self._anim = nil
    end
end

---@param context BuildContext
---@return material._SegmentedButtonVisuals
function SegmentedButtonState:_resolve_visuals(context)
    local widget = self.widget --[[@as material.SegmentedButton]]
    local theme_scope = Theme.maybe_of(context)
    local data = theme_scope and theme_scope.data
    local inherited = data and data.segmented_button_theme
    local explicit = widget.theme
    local accent = data and data.accent_color or Color.rgba(0x4696F0FF)

    local function pick(field, fallback)
        if explicit and explicit[field] ~= nil then
            return explicit[field]
        end
        if inherited and inherited[field] ~= nil then
            return inherited[field]
        end
        return fallback
    end

    return {
        track_color = pick('track_color', Color.rgba(0x162030EE)),
        indicator_color = pick('indicator_color', accent:with_alpha(0.85)),
        border_color = pick('border_color', Color.rgba(0x425670BB)),
        text_color = pick('text_color', Color.rgba(0xB8C7DCFF)),
        selected_text_color = pick('selected_text_color', Color.rgba(0xFFFFFFFF)),
        hover_color = pick('hover_color', Color.rgba(0xFFFFFF18)),
        radius = pick('radius', 7),
        height = widget.height or pick('height', 28),
        font_size = pick('font_size', 11),
        animation_duration = widget.animation_duration ~= nil and widget.animation_duration
            or pick('animation_duration', 0.14)
    }
end

---@param context BuildContext
---@return Widget
function SegmentedButtonState:build(context)
    local widget = self.widget --[[@as material.SegmentedButton]]
    local visuals = self:_resolve_visuals(context)
    local count = #widget.segments
    local total_w = widget.width or SegmentedButton.measure_width(context, widget.segments, visuals.font_size)
        or 64 * count
    local seg_w = total_w / count
    local height = visuals.height
    local selected_idx = find_selected_index(widget.segments, widget.value)

    local background = CustomPaint({
        preferred_size = Size(total_w, height),
        draw = function (canvas, offset, size)
            local outer = Rect.from_ltwh(offset.x, offset.y, size.width, size.height)
            canvas:draw_rrect(outer, visuals.radius, Paint(visuals.track_color, 'fill'))
            canvas:draw_rrect(outer, visuals.radius, Paint(visuals.border_color, 'stroke', 1))

            local cell_w = size.width / count
            local inset = 2
            local is_animating = self._anim ~= nil and self._anim:is_animating()
            if not is_animating and self.hovered_index ~= nil and self.hovered_index ~= selected_idx and widget.enabled then
                local hx = offset.x + (self.hovered_index - 1) * cell_w + inset
                local hover_rect = Rect.from_ltwh(
                    hx, offset.y + inset, max(0, cell_w - inset * 2), max(0, size.height - inset * 2)
                )
                canvas:draw_rrect(hover_rect, max(1, visuals.radius - 2), Paint(visuals.hover_color, 'fill'))
            end

            local ix = offset.x + (self.indicator_pos - 1) * cell_w + inset
            local ind_rect = Rect.from_ltwh(
                ix, offset.y + inset, max(0, cell_w - inset * 2), max(0, size.height - inset * 2)
            )
            canvas:draw_rrect(ind_rect, max(1, visuals.radius - 2), Paint(visuals.indicator_color, 'fill'))
        end
    })

    local cells = {}
    for index, item in ipairs(widget.segments) do
        local is_selected = index == selected_idx
        local interactive = widget.enabled and item.enabled
        local cell = Container({
            width = seg_w,
            height = height,
            alignment = Offset(0.5, 0.5),
            child = Text(item.label, {
                style = TextStyle({
                    font_size = visuals.font_size,
                    bold = is_selected,
                    color = is_selected and visuals.selected_text_color or visuals.text_color
                })
            })
        })
        if interactive then
            cells[index] = GestureDetector(cell, {
                on_enter = function ()
                    if self.hovered_index ~= index then
                        self.hovered_index = index
                        self:set_state()
                    end
                end,
                on_leave = function ()
                    if self.hovered_index == index then
                        self.hovered_index = nil
                        self:set_state()
                    end
                end,
                on_click = function ()
                    if widget.on_changed and item.value ~= widget.value then
                        self.hovered_index = nil
                        widget.on_changed(item.value)
                    end
                end
            })
        else
            cells[index] = cell
        end
    end

    return SizedBox({
        width = total_w,
        height = height,
        child = Stack({
            children = {
                background,
                Row({
                    main_axis_size = 'min',
                    cross_alignment = 'center',
                    children = cells
                })
            }
        })
    })
end

---@return material.SegmentedButtonState
function SegmentedButton:create_state()
    return SegmentedButtonState()
end

M.SegmentedButton = SegmentedButton
M.SegmentedButtonState = SegmentedButtonState

return M
