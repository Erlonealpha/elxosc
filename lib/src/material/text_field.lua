-- Material single-line text input control.
-- Thin presentation wrapper over `widgets.EditableText`, adding Material
-- decoration (fill, border, hover/focus/error states, optional prefix/suffix,
-- and error caption) while re-exporting `TextEditingController`.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local color_mod = require 'src.foundation.color'
local text_style_mod = require 'src.text.text_style'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local editable_text_mod = require 'src.widgets.editable_text'
local focus_mod = require 'src.widgets.focus'
local container_mod = require 'src.widgets.container'
local gesture_mod = require 'src.widgets.gesture_detector'
local flex_mod = require 'src.widgets.flex'
local text_widget_mod = require 'src.widgets.text'
local theme_mod = require 'src.material.theme'

local tostring = tostring
local type = type
local max = math.max
local raise = std.raise

local Color = color_mod.Color
local TextStyle = text_style_mod.TextStyle
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State
local TextEditingController = editable_text_mod.TextEditingController
local EditableText = editable_text_mod.EditableText
local FocusNode = focus_mod.FocusNode
local Container = container_mod.Container
local GestureDetector = gesture_mod.GestureDetector
local Column = flex_mod.Column
local Row = flex_mod.Row
local Expanded = flex_mod.Expanded
local Text = text_widget_mod.Text
local Theme = theme_mod.Theme
local TextFieldThemeData = theme_mod.TextFieldThemeData

---@class mod.src.material.text_field
local M = {}

---@class material._TextFieldOptions
---@field value?                string
---@field controller?           TextEditingController
---@field focus_node?           FocusNode
---@field placeholder?          string
---@field enabled?              boolean
---@field read_only?            boolean
---@field error_text?           string?
---@field max_length?           integer?
---@field width?                number?
---@field height?               number?
---@field style?                TextStyle?
---@field theme?                TextFieldThemeData | _TextFieldThemeDataOptions?
---@field cursor_blink_period?  number?
---@field show_inactive_cursor? boolean?
---@field revert_on_escape?     boolean?
---@field unfocus_on_submit?    boolean?
---@field prefix?               Widget?
---@field suffix?               Widget?
---@field on_changed?           fun(value: string)
---@field on_submitted?         fun(value: string)
---@field on_editing_complete?  fun(value: string)
---@field on_focus_changed?     fun(focused: boolean)
---@field key?                  any

---@class material.TextField: StatefulWidget
---@field value                string?
---@field controller           TextEditingController?
---@field focus_node           FocusNode?
---@field placeholder          string
---@field enabled              boolean
---@field read_only            boolean
---@field error_text           string?
---@field max_length           integer?
---@field width                number
---@field height               number?
---@field style                TextStyle?
---@field theme                TextFieldThemeData?
---@field cursor_blink_period  number?
---@field show_inactive_cursor boolean
---@field revert_on_escape     boolean
---@field unfocus_on_submit    boolean
---@field prefix               Widget?
---@field suffix               Widget?
---@field on_changed           (fun(value: string))?
---@field on_submitted         (fun(value: string))?
---@field on_editing_complete  (fun(value: string))?
---@field on_focus_changed     (fun(focused: boolean))?
---@overload fun(options?: _TextFieldOptions): self
local TextField = std.class.new('TextField', StatefulWidget)

---@param options _TextFieldOptions?
function TextField:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('TextField expects an options table'))
    end
    if options.value ~= nil and type(options.value) ~= 'string' then
        raise(std.TypeError('TextField.value must be a string or nil'))
    end
    if options.controller ~= nil and not std.isinstance(options.controller, TextEditingController) then
        raise(std.TypeError('TextField.controller must be a TextEditingController or nil'))
    end
    if options.focus_node ~= nil and not std.isinstance(options.focus_node, FocusNode) then
        raise(std.TypeError('TextField.focus_node must be a FocusNode or nil'))
    end
    if options.max_length ~= nil then
        local bad_len = type(options.max_length) ~= 'number' or options.max_length < 0 or options.max_length % 1 ~= 0
        if bad_len then
            raise(std.ValueError('TextField.max_length must be a non-negative integer'))
        end
    end
    local field_theme = options.theme
    if field_theme ~= nil and not std.isinstance(field_theme, TextFieldThemeData) then
        field_theme = TextFieldThemeData(field_theme)
    end
    self.key = options.key
    self.value = options.value
    self.controller = options.controller
    self.focus_node = options.focus_node
    self.placeholder = options.placeholder or ''
    self.enabled = options.enabled ~= false
    self.read_only = options.read_only == true
    self.error_text = options.error_text
    self.max_length = options.max_length
    self.width = options.width or 180
    self.height = options.height
    self.style = options.style
    self.theme = field_theme --[[@as TextFieldThemeData?]]
    self.cursor_blink_period = options.cursor_blink_period
    self.show_inactive_cursor = options.show_inactive_cursor == true
    self.revert_on_escape = options.revert_on_escape ~= false
    self.unfocus_on_submit = options.unfocus_on_submit ~= false
    self.prefix = options.prefix
    self.suffix = options.suffix
    self.on_changed = options.on_changed
    self.on_submitted = options.on_submitted
    self.on_editing_complete = options.on_editing_complete
    self.on_focus_changed = options.on_focus_changed
end

---@class material._TextFieldVisuals
---@field fill_color           Color
---@field disabled_fill_color  Color
---@field border_color         Color
---@field hover_border_color   Color
---@field focused_border_color Color
---@field error_border_color   Color
---@field text_color           Color
---@field placeholder_color    Color
---@field cursor_color         Color
---@field selection_color      Color
---@field error_color          Color
---@field radius               number
---@field height               number
---@field padding_x            number
---@field font_size            number

---@class material.TextFieldState: State
---@field widget             material.TextField
---@field focus_node         FocusNode
---@field hovered            boolean
---@field focused            boolean
---@field private _owns_node boolean
---@overload fun(): self
local TextFieldState = std.class.new('TextFieldState', State)

function TextFieldState:__init()
    std.super(TextFieldState, self, State).__init(self)
    self.focus_node = nil
    self.hovered = false
    self.focused = false
    self._owns_node = false
end

function TextFieldState:init_state()
    local widget = self.widget --[[@as material.TextField]]
    if widget.focus_node ~= nil then
        self._owns_node = false
        self.focus_node = widget.focus_node
    else
        self._owns_node = true
        self.focus_node = FocusNode({ debug_label = 'TextField', wants_text_input = true })
    end
end

---@param old_widget material.TextField
function TextFieldState:did_update_widget(old_widget)
    local widget = self.widget --[[@as material.TextField]]
    if widget.focus_node ~= old_widget.focus_node then
        if self._owns_node and self.focus_node ~= nil then
            self.focus_node:dispose()
        end
        if widget.focus_node ~= nil then
            self._owns_node = false
            self.focus_node = widget.focus_node
        else
            self._owns_node = true
            self.focus_node = FocusNode({ debug_label = 'TextField', wants_text_input = true })
        end
    end
end

function TextFieldState:dispose()
    if self._owns_node and self.focus_node ~= nil then
        self.focus_node:dispose()
        self.focus_node = nil
    end
end

---@return boolean
function TextFieldState:wants_text_input()
    local widget = self.widget --[[@as material.TextField]]
    return self.focused and widget ~= nil and widget.enabled and not widget.read_only
end

---@param context BuildContext
---@return material._TextFieldVisuals
function TextFieldState:_resolve_visuals(context)
    local widget = self.widget --[[@as material.TextField]]
    local theme_scope = Theme.maybe_of(context)
    local data = theme_scope and theme_scope.data
    local inherited = data and data.text_field_theme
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
        fill_color = pick('fill_color', Color.rgba(0x162030EE)),
        disabled_fill_color = pick('disabled_fill_color', Color.rgba(0x1C253299)),
        border_color = pick('border_color', Color.rgba(0x425670CC)),
        hover_border_color = pick('hover_border_color', Color.rgba(0x6E8BB0EE)),
        focused_border_color = pick('focused_border_color', accent),
        error_border_color = pick('error_border_color', Color.rgba(0xE05A5AFF)),
        text_color = pick('text_color', Color.rgba(0xF0F5FCFF)),
        placeholder_color = pick('placeholder_color', Color.rgba(0x7D90A8FF)),
        cursor_color = pick('cursor_color', Color.rgba(0xFFFFFFFF)),
        selection_color = pick('selection_color', accent:with_alpha(0.35)),
        error_color = pick('error_color', Color.rgba(0xFF7B7BFF)),
        radius = pick('radius', 6),
        height = widget.height or pick('height', 30),
        padding_x = pick('padding_x', 9),
        font_size = pick('font_size', 12)
    }
end

---@param context BuildContext
---@return Widget
function TextFieldState:build(context)
    local widget = self.widget --[[@as material.TextField]]
    local visuals = self:_resolve_visuals(context)
    local box_height = visuals.height
    local has_error = type(widget.error_text) == 'string' and widget.error_text ~= ''
    local base_style = widget.style
        or TextStyle({
            font_size = visuals.font_size,
            color = widget.enabled and visuals.text_color or visuals.placeholder_color
        })
    local placeholder_style = base_style:copy_with({ color = visuals.placeholder_color })

    local border_color = visuals.border_color
    if has_error then
        border_color = visuals.error_border_color
    elseif self.focused then
        border_color = visuals.focused_border_color
    elseif self.hovered and widget.enabled then
        border_color = visuals.hover_border_color
    end
    local fill_color = widget.enabled and visuals.fill_color or visuals.disabled_fill_color
    local border_width = (self.focused or has_error) and 1.5 or 1
    local has_affix = widget.prefix ~= nil or widget.suffix ~= nil

    local editable = EditableText({
        value = widget.value,
        controller = widget.controller,
        focus_node = self.focus_node,
        placeholder = widget.placeholder,
        enabled = widget.enabled,
        read_only = widget.read_only,
        max_length = widget.max_length,
        width = max(16, widget.width - border_width * 2),
        expand_width = has_affix,
        height = max(16, box_height - border_width * 2),
        padding_x = visuals.padding_x,
        style = base_style,
        placeholder_style = placeholder_style,
        cursor_color = visuals.cursor_color,
        selection_color = visuals.selection_color,
        cursor_blink_period = widget.cursor_blink_period,
        show_inactive_cursor = widget.show_inactive_cursor,
        revert_on_escape = widget.revert_on_escape,
        unfocus_on_submit = widget.unfocus_on_submit,
        on_changed = widget.on_changed,
        on_submitted = widget.on_submitted,
        on_editing_complete = widget.on_editing_complete,
        on_focus_changed = function (is_focused)
            if self.focused ~= is_focused then
                self.focused = is_focused
                local owner = self.context and self.context.owner
                if self:is_mounted() and not (owner and owner._state_lock_depth > 0) then
                    self:set_state()
                end
            end
            if widget.on_focus_changed then
                widget.on_focus_changed(is_focused)
            end
        end
    })

    local inner_child = editable
    if has_affix then
        local row_children = {}
        if widget.prefix ~= nil then
            row_children[#row_children + 1] = widget.prefix
        end
        row_children[#row_children + 1] = Expanded(editable)
        if widget.suffix ~= nil then
            row_children[#row_children + 1] = widget.suffix
        end
        inner_child = Row({
            cross_alignment = 'center',
            children = row_children
        })
    end

    local field_box = GestureDetector(Container({
        width = widget.width,
        height = box_height,
        color = fill_color,
        border_color = border_color,
        border_width = border_width,
        radius = visuals.radius,
        child = inner_child
    }), {
        on_enter = function ()
            if not self.hovered then
                self.hovered = true
                self:set_state()
            end
        end,
        on_leave = function ()
            if self.hovered then
                self.hovered = false
                self:set_state()
            end
        end
    })

    if has_error then
        return Column({
            main_axis_size = 'min',
            cross_alignment = 'start',
            spacing = 3,
            children = {
                field_box,
                Text(tostring(widget.error_text), {
                    style = TextStyle({ font_size = 11, color = visuals.error_color })
                })
            }
        })
    end
    return field_box
end

---@return material.TextFieldState
function TextField:create_state()
    return TextFieldState()
end

M.TextEditingController = TextEditingController
M.TextField = TextField
M.TextFieldState = TextFieldState
return M
