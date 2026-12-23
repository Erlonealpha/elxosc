-- Generic single-line editable text widget (widgets layer, Material-independent).
-- Owns TextEditingController, focus integration, ASCII editing, cursor navigation,
-- horizontal scroll clipping, select-all, active cursor blink animation (zero-idle
-- when blurred/disabled), and optional inactive cursor rendering.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local anchor_mod = require 'src.foundation.anchor'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local paint_mod = require 'src.painting.paint'
local text_style_mod = require 'src.text.text_style'
local text_layout_mod = require 'src.text.text_layout'
local text_paint_mod = require 'src.painting.text_paint'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local ambient_mod = require 'src.widgets.ambient'
local focus_mod = require 'src.widgets.focus'
local custom_paint_mod = require 'src.widgets.custom_paint'
local gesture_mod = require 'src.widgets.gesture_detector'
local sized_box_mod = require 'src.widgets.sized_box'

local ipairs = ipairs
local math = math
local pairs = pairs
local string = string
local type = type

local max = math.max
local min = math.min
local cos = math.cos
local pi = math.pi
local sub = string.sub
local byte = string.byte
local raise = std.raise
local Anchor = anchor_mod.Anchor
local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Color = color_mod.Color
local Paint = paint_mod.Paint
local TextStyle = text_style_mod.TextStyle
local TextPaint = text_paint_mod.TextPaint
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State
local TextLayoutScope = ambient_mod.TextLayoutScope
local FocusNode = focus_mod.FocusNode
local FocusScope = focus_mod.FocusScope
local CustomPaint = custom_paint_mod.CustomPaint
local GestureDetector = gesture_mod.GestureDetector
local SizedBox = sized_box_mod.SizedBox

local DEFAULT_TEXT_COLOR = Color.rgba(0xF0F5FCFF)
local DEFAULT_PLACEHOLDER_COLOR = Color.rgba(0x7E92AEFF)
local DEFAULT_CURSOR_COLOR = Color.rgba(0x5AA4FFFF)
local DEFAULT_INACTIVE_CURSOR_COLOR = Color.rgba(0x7E92AE66)
local DEFAULT_SELECTION_COLOR = Color.rgba(0x4696F055)
local DEFAULT_BLINK_PERIOD = 1.0
local TEXT_PAINT_CENTER_LEFT = TextPaint({ anchor = Anchor.CENTER_LEFT })

---@class mod.src.widgets.editable_text
local M = {}

---@param value integer
---@param low   integer
---@param high  integer
---@return integer
local function clamp_int(value, low, high)
    if value < low then
        return low
    end
    if value > high then
        return high
    end
    return value
end

---@param value string
---@return boolean
local function is_printable_text(value)
    if type(value) ~= 'string' or #value == 0 then
        return false
    end
    for index = 1, #value do
        local code = byte(value, index)
        if code < 32 or code == 127 then
            return false
        end
    end
    return true
end

-- == TextEditingController ==================================================

---@alias TextEditingListener fun(controller: TextEditingController)

---@class TextEditingController: std.object
---@field text               string
---@field cursor             integer
---@field selected_all       boolean
---@field private _listeners table<TextEditingListener, true>
---@overload fun(initial_text?: string): self
local TextEditingController = std.class.new('TextEditingController')

---@param initial_text string?
function TextEditingController:__init(initial_text)
    if initial_text ~= nil and type(initial_text) ~= 'string' then
        raise(std.TypeError('TextEditingController.initial_text must be a string or nil'))
    end
    self.text = initial_text or ''
    self.cursor = #self.text
    self.selected_all = false
    self._listeners = {}
end

---@param callback TextEditingListener
---@return fun(): boolean
function TextEditingController:add_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('TextEditingController listener must be a function'))
    end
    self._listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._listeners[callback] = nil
        return true
    end
end

function TextEditingController:_notify()
    local snapshot = {}
    for listener in pairs(self._listeners) do
        snapshot[#snapshot + 1] = listener
    end
    for _, listener in ipairs(snapshot) do
        listener(self)
    end
end

---@param next_text string
---@param cursor?   integer
---@return boolean
function TextEditingController:set_text(next_text, cursor)
    if type(next_text) ~= 'string' then
        raise(std.TypeError('TextEditingController:set_text expects a string'))
    end
    local target_cursor = cursor ~= nil and clamp_int(cursor, 0, #next_text) or #next_text
    if self.text == next_text and self.cursor == target_cursor and not self.selected_all then
        return false
    end
    self.text = next_text
    self.cursor = target_cursor
    self.selected_all = false
    self:_notify()
    return true
end

---@param position integer
---@return boolean
function TextEditingController:set_cursor(position)
    local next_cursor = clamp_int(position, 0, #self.text)
    if self.cursor == next_cursor and not self.selected_all then
        return false
    end
    self.cursor = next_cursor
    self.selected_all = false
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:select_all()
    if #self.text == 0 then
        return false
    end
    if self.selected_all and self.cursor == #self.text then
        return false
    end
    self.selected_all = true
    self.cursor = #self.text
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:clear_selection()
    if not self.selected_all then
        return false
    end
    self.selected_all = false
    self:_notify()
    return true
end

---@param insertion   string
---@param max_length? integer
---@return boolean
function TextEditingController:insert(insertion, max_length)
    if not is_printable_text(insertion) then
        return false
    end
    local base_text = self.selected_all and '' or self.text
    local base_cursor = self.selected_all and 0 or clamp_int(self.cursor, 0, #base_text)
    local to_insert = insertion
    if max_length ~= nil then
        local room = max(0, max_length - #base_text)
        if room <= 0 then
            if self.selected_all then
                self.text = ''
                self.cursor = 0
                self.selected_all = false
                self:_notify()
                return true
            end
            return false
        end
        if #to_insert > room then
            to_insert = sub(to_insert, 1, room)
        end
    end
    local left = base_cursor > 0 and sub(base_text, 1, base_cursor) or ''
    local right = base_cursor < #base_text and sub(base_text, base_cursor + 1) or ''
    self.text = left .. to_insert .. right
    self.cursor = base_cursor + #to_insert
    self.selected_all = false
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:backspace()
    if self.selected_all then
        self.text = ''
        self.cursor = 0
        self.selected_all = false
        self:_notify()
        return true
    end
    if self.cursor <= 0 then
        return false
    end
    local left = self.cursor > 1 and sub(self.text, 1, self.cursor - 1) or ''
    local right = self.cursor < #self.text and sub(self.text, self.cursor + 1) or ''
    self.text = left .. right
    self.cursor = self.cursor - 1
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:delete_forward()
    if self.selected_all then
        self.text = ''
        self.cursor = 0
        self.selected_all = false
        self:_notify()
        return true
    end
    if self.cursor >= #self.text then
        return false
    end
    local left = self.cursor > 0 and sub(self.text, 1, self.cursor) or ''
    local right = self.cursor + 1 < #self.text and sub(self.text, self.cursor + 2) or ''
    self.text = left .. right
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:move_left()
    if self.selected_all then
        self.selected_all = false
        self.cursor = 0
        self:_notify()
        return true
    end
    if self.cursor <= 0 then
        return false
    end
    self.cursor = self.cursor - 1
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:move_right()
    if self.selected_all then
        self.selected_all = false
        self.cursor = #self.text
        self:_notify()
        return true
    end
    if self.cursor >= #self.text then
        return false
    end
    self.cursor = self.cursor + 1
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:move_home()
    if self.cursor == 0 and not self.selected_all then
        return false
    end
    self.cursor = 0
    self.selected_all = false
    self:_notify()
    return true
end

---@return boolean
function TextEditingController:move_end()
    if self.cursor == #self.text and not self.selected_all then
        return false
    end
    self.cursor = #self.text
    self.selected_all = false
    self:_notify()
    return true
end

-- == EditableText ===========================================================

---@class _EditableTextOptions
---@field value?                 string
---@field controller?            TextEditingController
---@field focus_node?            FocusNode
---@field placeholder?           string
---@field enabled?               boolean
---@field read_only?             boolean
---@field max_length?            integer?
---@field width?                 number?
---@field expand_width?          boolean?
---@field height?                number?
---@field padding_x?             number?
---@field style?                 TextStyle?
---@field placeholder_style?     TextStyle?
---@field cursor_color?          Color?
---@field inactive_cursor_color? Color?
---@field selection_color?       Color?
---@field cursor_width?          number?
---@field cursor_blink_period?   number?
---@field show_inactive_cursor?  boolean?
---@field revert_on_escape?      boolean?
---@field unfocus_on_submit?     boolean?
---@field on_changed?            fun(value: string)
---@field on_submitted?          fun(value: string)
---@field on_editing_complete?   fun(value: string)
---@field on_focus_changed?      fun(focused: boolean)
---@field key?                   any

---@class EditableText: StatefulWidget
---@field value                 string?
---@field controller            TextEditingController?
---@field focus_node            FocusNode?
---@field placeholder           string
---@field enabled               boolean
---@field read_only             boolean
---@field max_length            integer?
---@field width                 number
---@field expand_width          boolean
---@field height                number
---@field padding_x             number
---@field style                 TextStyle?
---@field placeholder_style     TextStyle?
---@field cursor_color          Color
---@field inactive_cursor_color Color
---@field selection_color       Color
---@field cursor_width          number
---@field cursor_blink_period   number
---@field show_inactive_cursor  boolean
---@field revert_on_escape      boolean
---@field unfocus_on_submit     boolean
---@field on_changed            (fun(value: string))?
---@field on_submitted          (fun(value: string))?
---@field on_editing_complete   (fun(value: string))?
---@field on_focus_changed      (fun(focused: boolean))?
---@overload fun(options?: _EditableTextOptions): self
local EditableText = std.class.new('EditableText', StatefulWidget)

---@param options _EditableTextOptions?
function EditableText:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('EditableText expects an options table'))
    end
    if options.value ~= nil and type(options.value) ~= 'string' then
        raise(std.TypeError('EditableText.value must be a string or nil'))
    end
    if options.controller ~= nil and not std.isinstance(options.controller, TextEditingController) then
        raise(std.TypeError('EditableText.controller must be a TextEditingController or nil'))
    end
    if options.focus_node ~= nil and not std.isinstance(options.focus_node, FocusNode) then
        raise(std.TypeError('EditableText.focus_node must be a FocusNode or nil'))
    end
    if options.max_length ~= nil then
        local bad_len = type(options.max_length) ~= 'number' or options.max_length < 0 or options.max_length % 1 ~= 0
        if bad_len then
            raise(std.ValueError('EditableText.max_length must be a non-negative integer'))
        end
    end
    self.key = options.key
    self.value = options.value
    self.controller = options.controller
    self.focus_node = options.focus_node
    self.placeholder = options.placeholder or ''
    self.enabled = options.enabled ~= false
    self.read_only = options.read_only == true
    self.max_length = options.max_length
    self.width = options.width or 160
    self.expand_width = options.expand_width == true
    self.height = options.height or 24
    self.padding_x = options.padding_x ~= nil and options.padding_x or 0
    self.style = options.style
    self.placeholder_style = options.placeholder_style
    self.cursor_color = options.cursor_color or DEFAULT_CURSOR_COLOR
    self.inactive_cursor_color = options.inactive_cursor_color or DEFAULT_INACTIVE_CURSOR_COLOR
    self.selection_color = options.selection_color or DEFAULT_SELECTION_COLOR
    self.cursor_width = options.cursor_width or 1.5
    self.cursor_blink_period = options.cursor_blink_period ~= nil and options.cursor_blink_period
        or DEFAULT_BLINK_PERIOD
    self.show_inactive_cursor = options.show_inactive_cursor == true
    self.revert_on_escape = options.revert_on_escape ~= false
    self.unfocus_on_submit = options.unfocus_on_submit ~= false
    self.on_changed = options.on_changed
    self.on_submitted = options.on_submitted
    self.on_editing_complete = options.on_editing_complete
    self.on_focus_changed = options.on_focus_changed
end

---@param layout TextLayout?
---@param text   string
---@param style  TextStyle
---@return number, Paragraph?
local function measure_line(layout, text, style)
    if #text == 0 then
        return 0, nil
    end
    if layout ~= nil then
        local paragraph = layout:layout(text, style, math.huge)
        return paragraph.size.width, paragraph
    end
    return #text * (style.font_size * 0.58), nil
end

---@class EditableTextState: State
---@field widget                 EditableText
---@field controller             TextEditingController
---@field focus_node             FocusNode
---@field focused                boolean
---@field cursor_opacity         number
---@field private _owns_ctrl     boolean
---@field private _owns_focus    boolean
---@field private _unsub_ctrl    (fun(): boolean)?
---@field private _unsub_focus   (fun(): boolean)?
---@field private _scroll_x      number
---@field private _esc_reverted  boolean
---@field private _last_text     string
---@field private _blink_ticker  Ticker?
---@field private _blink_elapsed number
---@overload fun(): self
local EditableTextState = std.class.new('EditableTextState', State)

function EditableTextState:__init()
    std.super(EditableTextState, self, State).__init(self)
    self.controller = nil
    self.focus_node = nil
    self.focused = false
    self.cursor_opacity = 1
    self._owns_ctrl = false
    self._owns_focus = false
    self._unsub_ctrl = nil
    self._unsub_focus = nil
    self._scroll_x = 0
    self._esc_reverted = false
    self._last_text = ''
    self._blink_ticker = nil
    self._blink_elapsed = 0
end

function EditableTextState:_stop_blink()
    if self._blink_ticker ~= nil then
        self._blink_ticker:stop()
        self._blink_ticker = nil
    end
    self._blink_elapsed = 0
    self.cursor_opacity = 1
end

function EditableTextState:_sync_blink()
    local widget = self.widget --[[@as EditableText]]
    local should_blink = self.focused and widget ~= nil
        and widget.enabled and not widget.read_only
        and widget.cursor_blink_period > 0
    if not should_blink then
        self:_stop_blink()
        return
    end
    local owner = self.context and self.context.owner
    local scheduler = owner and owner.scheduler
    if scheduler == nil then
        self:_stop_blink()
        return
    end
    self._blink_elapsed = 0
    self.cursor_opacity = 1
    if self._blink_ticker == nil then
        self._blink_ticker = self:create_ticker(function (dt)
            if not self:is_mounted() or not self.focused then
                self:_stop_blink()
                return
            end
            local current_widget = self.widget --[[@as EditableText]]
            local period = current_widget and current_widget.cursor_blink_period or DEFAULT_BLINK_PERIOD
            if period <= 0 or not current_widget.enabled or current_widget.read_only then
                self:_stop_blink()
                return
            end
            self._blink_elapsed = (self._blink_elapsed + (dt or 0)) % period
            local phase = self._blink_elapsed / period
            local next_opacity = phase < 0.45 and 1 or (0.5 + 0.5 * cos((phase - 0.45) / 0.55 * 2 * pi))
            local current_owner = self.context and self.context.owner
            if not (current_owner and current_owner._state_lock_depth > 0) then
                self:set_state(function ()
                    self.cursor_opacity = next_opacity
                end)
            else
                self.cursor_opacity = next_opacity
            end
        end)
        self._blink_ticker:start()
    end
end

function EditableTextState:_reset_blink_solid()
    self._blink_elapsed = 0
    self.cursor_opacity = 1
end

---@param ctrl TextEditingController
function EditableTextState:_attach_controller(ctrl)
    if self._unsub_ctrl ~= nil then
        self._unsub_ctrl()
        self._unsub_ctrl = nil
    end
    self.controller = ctrl
    self._last_text = ctrl.text
    self._unsub_ctrl = ctrl:add_listener(function (current)
        if not self:is_mounted() then
            return
        end
        local changed = current.text ~= self._last_text
        self._last_text = current.text
        self:_reset_blink_solid()
        local owner = self.context and self.context.owner
        if not (owner and owner._state_lock_depth > 0) then
            self:set_state()
        end
        if changed then
            local widget = self.widget --[[@as EditableText]]
            if widget and widget.on_changed then
                widget.on_changed(current.text)
            end
        end
    end)
end

---@param node FocusNode
function EditableTextState:_attach_focus_node(node)
    if self._unsub_focus ~= nil then
        self._unsub_focus()
        self._unsub_focus = nil
    end
    self.focus_node = node
    self.focused = node:has_focus()
    self._unsub_focus = node:add_listener(function (is_focused)
        if not self:is_mounted() then
            return
        end
        local was_focused = self.focused
        self.focused = is_focused
        if is_focused then
            self._esc_reverted = false
            self:_sync_blink()
        else
            self:_stop_blink()
            self.controller:clear_selection()
        end
        local owner = self.context and self.context.owner
        if not (owner and owner._state_lock_depth > 0) then
            self:set_state()
        end
        local widget = self.widget --[[@as EditableText]]
        if was_focused ~= is_focused and widget then
            if widget.on_focus_changed then
                widget.on_focus_changed(is_focused)
            end
            if not is_focused and not self._esc_reverted and widget.on_editing_complete then
                widget.on_editing_complete(self.controller.text)
            end
        end
    end)
end

function EditableTextState:init_state()
    local widget = self.widget --[[@as EditableText]]
    if widget.controller ~= nil then
        self._owns_ctrl = false
        self:_attach_controller(widget.controller)
    else
        self._owns_ctrl = true
        self:_attach_controller(TextEditingController(widget.value or ''))
    end
    if widget.focus_node ~= nil then
        self._owns_focus = false
        self:_attach_focus_node(widget.focus_node)
    else
        self._owns_focus = true
        self:_attach_focus_node(FocusNode({
                debug_label = 'EditableText',
                wants_text_input = true
            }))
    end
end

---@param old_widget EditableText
function EditableTextState:did_update_widget(old_widget)
    local widget = self.widget --[[@as EditableText]]
    if widget.controller ~= old_widget.controller then
        if widget.controller ~= nil then
            self._owns_ctrl = false
            self:_attach_controller(widget.controller)
        elseif not self._owns_ctrl then
            self._owns_ctrl = true
            self:_attach_controller(TextEditingController(widget.value or ''))
        end
    elseif self._owns_ctrl and widget.value ~= nil and not self.focused and widget.value ~= self.controller.text then
        self._last_text = widget.value
        self.controller:set_text(widget.value)
    end
    if widget.focus_node ~= old_widget.focus_node then
        if self._owns_focus and self.focus_node ~= nil then
            self.focus_node:dispose()
        end
        if widget.focus_node ~= nil then
            self._owns_focus = false
            self:_attach_focus_node(widget.focus_node)
        else
            self._owns_focus = true
            self:_attach_focus_node(FocusNode({
                    debug_label = 'EditableText',
                    wants_text_input = true
                }))
        end
    end
    if not widget.enabled and self.focus_node ~= nil and self.focus_node:has_focus() then
        self.focus_node:unfocus()
    end
    if not widget.enabled or widget.read_only or widget.cursor_blink_period <= 0 then
        self:_stop_blink()
    elseif self.focused and self._blink_ticker == nil then
        self:_sync_blink()
    end
end

function EditableTextState:dispose()
    self:_stop_blink()
    if self._unsub_ctrl ~= nil then
        self._unsub_ctrl()
        self._unsub_ctrl = nil
    end
    if self._unsub_focus ~= nil then
        self._unsub_focus()
        self._unsub_focus = nil
    end
    if self.focus_node ~= nil then
        self.focus_node:_set_render_node(nil)
        if self._owns_focus then
            self.focus_node:dispose()
        else
            self.focus_node:unfocus()
        end
        self.focus_node = nil
    end
end

---@param _event KeyEvent?
---@return boolean
function EditableTextState:can_handle_key(_event)
    local widget = self.widget --[[@as EditableText]]
    return self.focused and widget ~= nil and widget.enabled
end

---@return boolean
function EditableTextState:wants_text_input()
    local widget = self.widget --[[@as EditableText]]
    return self.focused and widget ~= nil and widget.enabled and not widget.read_only
end

---@param event KeyEvent
---@return boolean
function EditableTextState:handle_key(event)
    if not self:can_handle_key(event) then
        return false
    end
    return self:_handle_key_event(event)
end

---@param event KeyEvent
---@return boolean
function EditableTextState:_handle_key_event(event)
    local widget = self.widget --[[@as EditableText]]
    if not widget or not widget.enabled then
        return false
    end
    local key = event.key
    local mods = event.modifiers or {}
    local ctrl = self.controller
    self:_reset_blink_solid()

    if key == 'ESC' then
        if widget.revert_on_escape and widget.value ~= nil and not widget.read_only then
            self._esc_reverted = true
            ctrl:set_text(widget.value)
        else
            self._esc_reverted = true
        end
        self.focus_node:unfocus()
        return true
    end
    if key == 'ENTER' or key == 'KP_ENTER' then
        if widget.on_submitted then
            widget.on_submitted(ctrl.text)
        end
        if widget.unfocus_on_submit then
            self._esc_reverted = true
            self.focus_node:unfocus()
        end
        return true
    end
    if (mods.ctrl == true) and (key == 'a' or key == 'A') then
        ctrl:select_all()
        return true
    end
    if key == 'LEFT' then
        ctrl:move_left()
        return true
    end
    if key == 'RIGHT' then
        ctrl:move_right()
        return true
    end
    if key == 'HOME' then
        ctrl:move_home()
        return true
    end
    if key == 'END' then
        ctrl:move_end()
        return true
    end
    if widget.read_only then
        return false
    end
    if key == 'BS' or key == 'BACKSPACE' then
        ctrl:backspace()
        return true
    end
    if key == 'DEL' or key == 'DELETE' then
        ctrl:delete_forward()
        return true
    end
    if event.text ~= nil and is_printable_text(event.text) then
        ctrl:insert(event.text, widget.max_length)
        return true
    end
    if key == 'SPACE' then
        ctrl:insert(' ', widget.max_length)
        return true
    end
    if type(key) == 'string' and #key == 1 and not mods.ctrl and not mods.alt and is_printable_text(key) then
        ctrl:insert(key, widget.max_length)
        return true
    end
    return false
end

---@param layout    TextLayout?
---@param local_x   number
---@param padding_x number
---@param style     TextStyle
---@return integer
function EditableTextState:_cursor_for_x(layout, local_x, padding_x, style)
    local text = self.controller.text
    if #text == 0 then
        return 0
    end
    local target = max(0, local_x - padding_x + self._scroll_x)
    local best_index = 0
    local best_dist = target
    for index = 1, #text do
        local width = measure_line(layout, sub(text, 1, index), style)
        local dist = math.abs(width - target)
        if dist < best_dist then
            best_dist = dist
            best_index = index
        end
    end
    return best_index
end

---@param context BuildContext
---@return Widget
function EditableTextState:build(context)
    local widget = self.widget --[[@as EditableText]]
    local manager = FocusScope.maybe_of(context)
    local render_node = self.context and self.context:first_render_object()
    self.focus_node:_attach(manager, render_node)
    if self.context and self.context.owner then
        self.context.owner:after_finalize(function ()
            if self:is_mounted() and self.context then
                self.focus_node:_set_render_node(self.context:first_render_object())
            end
        end)
    end
    self.focus_node.wants_text_input = widget.enabled and not widget.read_only
    if self.focused and self._blink_ticker == nil and widget.enabled and not widget.read_only
        and widget.cursor_blink_period > 0 then
        self:_sync_blink()
    end

    local layout_scope = TextLayoutScope.maybe_of(context)
    local active_layout = (layout_scope and layout_scope.layout) or text_layout_mod.get_default()
    local base_style = widget.style or TextStyle({ font_size = 12, color = DEFAULT_TEXT_COLOR })
    local placeholder_style = widget.placeholder_style
        or TextStyle({
            font_size = base_style.font_size,
            font_family = base_style.font_family,
            color = DEFAULT_PLACEHOLDER_COLOR
        })
    local padding_x = widget.padding_x
    local box_height = widget.height

    local painter = CustomPaint({
        preferred_size = Size(widget.expand_width and 0 or widget.width, box_height),
        draw = function (canvas, offset, size)
            local inner_w = max(0, size.width - padding_x * 2)
            local inner_rect = Rect.from_ltwh(offset.x + padding_x, offset.y + 1, inner_w, max(0, size.height - 2))
            local text = self.controller.text
            local cursor_pos = clamp_int(self.controller.cursor, 0, #text)
            local text_w, paragraph = measure_line(active_layout, text, base_style)
            local cursor_x = measure_line(active_layout, sub(text, 1, cursor_pos), base_style)

            if cursor_x - self._scroll_x > inner_w - 2 then
                self._scroll_x = max(0, cursor_x - (inner_w - 2))
            elseif cursor_x - self._scroll_x < 0 then
                self._scroll_x = max(0, cursor_x)
            end
            if text_w <= inner_w then
                self._scroll_x = 0
            end

            local text_height = paragraph and paragraph.size.height or (base_style.font_size * 1.2)
            local center_y = offset.y + size.height * 0.5
            local text_top = center_y - text_height * 0.5
            local draw_x = inner_rect.left - self._scroll_x

            canvas:save()
            canvas:clip_rect(inner_rect)
            if self.focused and self.controller.selected_all and #text > 0 then
                local sel_rect = Rect.from_ltwh(draw_x, text_top, text_w, text_height)
                canvas:draw_rect(sel_rect, Paint(widget.selection_color, 'fill'))
            end
            if #text > 0 and paragraph ~= nil then
                canvas:draw_text(paragraph, Offset(draw_x, center_y), TEXT_PAINT_CENTER_LEFT)
            elseif #text == 0 and #widget.placeholder > 0 then
                local _, ph_para = measure_line(active_layout, widget.placeholder, placeholder_style)
                if ph_para ~= nil then
                    canvas:draw_text(ph_para, Offset(inner_rect.left, center_y), TEXT_PAINT_CENTER_LEFT)
                end
            end
            if widget.enabled and not widget.read_only then
                local caret_x = draw_x + cursor_x
                local caret_half = min(max(4, text_height * 0.5), max(4, size.height * 0.5 - 4))
                local caret_top = center_y - caret_half
                local caret_bottom = center_y + caret_half
                if self.focused then
                    local alpha_scale = max(0, min(1, self.cursor_opacity))
                    if alpha_scale > 0.02 then
                        local caret_color = widget.cursor_color:with_alpha(widget.cursor_color.a * alpha_scale)
                        canvas:draw_line(
                            Offset(caret_x, caret_top), Offset(caret_x, caret_bottom),
                            Paint(caret_color, 'stroke', widget.cursor_width)
                        )
                    end
                elseif widget.show_inactive_cursor then
                    canvas:draw_line(
                        Offset(caret_x, caret_top), Offset(caret_x, caret_bottom),
                        Paint(widget.inactive_cursor_color, 'stroke', widget.cursor_width)
                    )
                end
            end
            canvas:restore()
        end
    })

    return SizedBox({
        width = widget.expand_width and nil or widget.width,
        height = box_height,
        child = GestureDetector(painter, {
            on_down = function (_node, local_point)
                if not widget.enabled then
                    return
                end
                if self.context then
                    self.focus_node:_set_render_node(self.context:first_render_object())
                end
                self.focus_node:request_focus()
                self:_reset_blink_solid()
                if local_point ~= nil then
                    local next_cursor = self:_cursor_for_x(active_layout, local_point.x, padding_x, base_style)
                    self.controller:set_cursor(next_cursor)
                end
            end,
            on_up = function ()
            end
        })
    })
end

---@return EditableTextState
function EditableText:create_state()
    return EditableTextState()
end

M.TextEditingController = TextEditingController
M.EditableText = EditableText
M.EditableTextState = EditableTextState
return M
