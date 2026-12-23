-- Anchored Material dropdown selector backed by Popover and scrollable menu
-- content. Supports selected state, hover feedback, optional item descriptions,
-- long-list scrolling, and Overlay-free cycle fallback.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local text_style_mod = require 'src.text.text_style'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local container_mod = require 'src.widgets.container'
local flex_mod = require 'src.widgets.flex'
local gesture_mod = require 'src.widgets.gesture_detector'
local overlay_mod = require 'src.widgets.overlay'
local popover_mod = require 'src.widgets.popover'
local scroll_controller_mod = require 'src.widgets.scroll_controller'
local scroll_view_mod = require 'src.widgets.single_child_scroll_view'
local sized_box_mod = require 'src.widgets.sized_box'
local text_widget_mod = require 'src.widgets.text'
local icon_widget_mod = require 'src.widgets.icon'
local scrollbar_mod = require 'src.material.scrollbar'
local theme_mod = require 'src.material.theme'

local ipairs = ipairs
local math = math
local tostring = tostring
local type = type

local raise = std.raise
local EdgeInsets = geometry.EdgeInsets
local Offset = geometry.Offset
local Color = color_mod.Color
local TextStyle = text_style_mod.TextStyle
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State
local Container = container_mod.Container
local Column = flex_mod.Column
local Row = flex_mod.Row
local Expanded = flex_mod.Expanded
local GestureDetector = gesture_mod.GestureDetector
local OverlayScope = overlay_mod.OverlayScope
local Popover = popover_mod.Popover
local PopoverController = popover_mod.PopoverController
local ScrollController = scroll_controller_mod.ScrollController
local SingleChildScrollView = scroll_view_mod.SingleChildScrollView
local SizedBox = sized_box_mod.SizedBox
local Text = text_widget_mod.Text
local Icon = icon_widget_mod.Icon
local Scrollbar = scrollbar_mod.Scrollbar
local Theme = theme_mod.Theme
local DropdownThemeData = theme_mod.DropdownThemeData

---@class mod.src.material.dropdown
local M = {}

---@class material.DropdownItem
---@field value        any
---@field label        string
---@field description? string
---@field enabled?     boolean

---@class material._DropdownMenuRowOptions
---@field label          string
---@field description?   string
---@field selected       boolean
---@field enabled        boolean
---@field text_color     Color
---@field desc_color     Color
---@field selected_color Color
---@field hover_color    Color
---@field font_size      number
---@field on_select      fun()
---@field key?           any

---@class material.DropdownMenuRow: StatefulWidget
---@field label          string
---@field description    string?
---@field selected       boolean
---@field enabled        boolean
---@field text_color     Color
---@field desc_color     Color
---@field selected_color Color
---@field hover_color    Color
---@field font_size      number
---@field on_select      fun()
---@overload fun(options: material._DropdownMenuRowOptions): self
local DropdownMenuRow = std.class.new('DropdownMenuRow', StatefulWidget)

---@param options material._DropdownMenuRowOptions
function DropdownMenuRow:__init(options)
    self.key = options.key
    self.label = options.label
    self.description = options.description
    self.selected = options.selected == true
    self.enabled = options.enabled ~= false
    self.text_color = options.text_color
    self.desc_color = options.desc_color
    self.selected_color = options.selected_color
    self.hover_color = options.hover_color
    self.font_size = options.font_size
    self.on_select = options.on_select
end

---@class material.DropdownMenuRowState: State
---@field widget  material.DropdownMenuRow
---@field hovered boolean
---@overload fun(): self
local DropdownMenuRowState = std.class.new('DropdownMenuRowState', State)

function DropdownMenuRowState:__init()
    std.super(DropdownMenuRowState, self, State).__init(self)
    self.hovered = false
end

---@return Widget
function DropdownMenuRowState:build()
    local widget = self.widget --[[@as material.DropdownMenuRow]]
    local bg = nil
    if widget.selected then
        bg = widget.selected_color
    elseif self.hovered and widget.enabled then
        bg = widget.hover_color
    end
    local label_color = widget.enabled and widget.text_color or widget.desc_color
    local text_children = {
        Text(widget.label, {
            style = TextStyle({
                font_size = widget.font_size,
                bold = widget.selected,
                color = label_color
            })
        })
    }
    if type(widget.description) == 'string' and widget.description ~= '' then
        text_children[#text_children + 1] = Text(widget.description, {
            style = TextStyle({
                font_size = math.max(10, widget.font_size - 2),
                color = widget.desc_color
            })
        })
    end
    local row_content = Container({
        padding = EdgeInsets.symmetric(10, 6),
        color = bg,
        radius = 5,
        child = Row({
            cross_alignment = 'center',
            spacing = 8,
            children = {
                Expanded(Column({
                        main_axis_size = 'min',
                        cross_alignment = 'start',
                        spacing = 2,
                        children = text_children
                    })),
                widget.selected and Icon('check', { size = 14, color = label_color })
                    or SizedBox({
                        width = 14,
                        height = 14
                    })
            }
        })
    })
    if not widget.enabled then
        return row_content
    end
    return GestureDetector(row_content, {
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
        end,
        on_click = function ()
            widget.on_select()
        end
    })
end

---@return material.DropdownMenuRowState
function DropdownMenuRow:create_state()
    return DropdownMenuRowState()
end

-- == Dropdown ===============================================================

---@class material._DropdownOptions
---@field value                any
---@field items                material.DropdownItem[]
---@field on_changed?          fun(value: any)
---@field enabled?             boolean
---@field placeholder?         string
---@field width?               number
---@field menu_width?          number
---@field max_menu_height?     number
---@field preferred_direction? PopoverDirection
---@field alignment?           PopoverAlignment
---@field group?               string
---@field theme?               DropdownThemeData | _DropdownThemeDataOptions
---@field key?                 any

---@class material.Dropdown: StatefulWidget
---@field value               any
---@field items               material.DropdownItem[]
---@field on_changed          (fun(value: any))?
---@field enabled             boolean
---@field placeholder         string
---@field width               number
---@field menu_width          number?
---@field max_menu_height     number?
---@field preferred_direction PopoverDirection
---@field alignment           PopoverAlignment
---@field group               string
---@field theme               DropdownThemeData?
---@overload fun(options: material._DropdownOptions): self
local Dropdown = std.class.new('Dropdown', StatefulWidget)

---@param options material._DropdownOptions
function Dropdown:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Dropdown expects an options table'))
    end
    if type(options.items) ~= 'table' then
        raise(std.TypeError('Dropdown.items must be an array of DropdownItem tables'))
    end
    if options.on_changed ~= nil and type(options.on_changed) ~= 'function' then
        raise(std.TypeError('Dropdown.on_changed must be a function or nil'))
    end
    local dropdown_theme = options.theme
    if dropdown_theme ~= nil and not std.isinstance(dropdown_theme, DropdownThemeData) then
        dropdown_theme = DropdownThemeData(dropdown_theme)
    end
    local items = {}
    for index, item in ipairs(options.items) do
        if type(item) ~= 'table' or type(item.label) ~= 'string' then
            raise(std.TypeError('Dropdown.items entries must be tables with a string label'))
        end
        items[index] = {
            value = item.value,
            label = item.label,
            description = item.description,
            enabled = item.enabled ~= false
        }
    end
    self.key = options.key
    self.value = options.value
    self.items = items
    self.on_changed = options.on_changed
    self.enabled = options.enabled ~= false and options.on_changed ~= nil
    self.placeholder = options.placeholder or ''
    self.width = options.width or 176
    self.menu_width = options.menu_width
    self.max_menu_height = options.max_menu_height
    self.preferred_direction = options.preferred_direction or 'bottom'
    self.alignment = options.alignment or 'start'
    self.group = options.group or 'material.dropdown'
    self.theme = dropdown_theme --[[@as DropdownThemeData?]]
end

---@class material._DropdownVisuals
---@field fill_color        Color
---@field hover_color       Color
---@field border_color      Color
---@field menu_color        Color
---@field menu_border_color Color
---@field selected_color    Color
---@field text_color        Color
---@field description_color Color
---@field radius            number
---@field height            number
---@field max_menu_height   number
---@field font_size         number

---@class material.DropdownState: State
---@field widget               material.Dropdown
---@field hovered              boolean
---@field is_open              boolean
---@field controller           PopoverController
---@field private _scroll_ctrl ScrollController
---@overload fun(): self
local DropdownState = std.class.new('DropdownState', State)

function DropdownState:__init()
    std.super(DropdownState, self, State).__init(self)
    self.hovered = false
    self.is_open = false
    self.controller = PopoverController(false)
    self._scroll_ctrl = ScrollController()
end

function DropdownState:dispose()
    self.controller:close()
    self._scroll_ctrl:dispose()
end

---@param context BuildContext
---@return material._DropdownVisuals
function DropdownState:_resolve_visuals(context)
    local widget = self.widget --[[@as material.Dropdown]]
    local theme_scope = Theme.maybe_of(context)
    local data = theme_scope and theme_scope.data
    local inherited = data and data.dropdown_theme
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
        fill_color = pick('fill_color', Color.rgba(0x1B2638EE)),
        hover_color = pick('hover_color', Color.rgba(0x283850EE)),
        border_color = pick('border_color', Color.rgba(0x465C7ACC)),
        menu_color = pick('menu_color', Color.rgba(0x141C29F5)),
        menu_border_color = pick('menu_border_color', Color.rgba(0x526A8ACC)),
        selected_color = pick('selected_color', accent:with_alpha(0.28)),
        text_color = pick('text_color', Color.rgba(0xF0F5FCFF)),
        description_color = pick('description_color', Color.rgba(0x95A8C2FF)),
        radius = pick('radius', 6),
        height = pick('height', 28),
        max_menu_height = widget.max_menu_height or pick('max_menu_height', 240),
        font_size = pick('font_size', 12)
    }
end

---@return string
function DropdownState:_current_label()
    local widget = self.widget --[[@as material.Dropdown]]
    for _, item in ipairs(widget.items) do
        if item.value == widget.value then
            return item.label
        end
    end
    if widget.placeholder ~= '' then
        return widget.placeholder
    end
    return widget.value ~= nil and tostring(widget.value) or ''
end

function DropdownState:_cycle_next()
    local widget = self.widget --[[@as material.Dropdown]]
    if not widget.enabled or #widget.items == 0 or widget.on_changed == nil then
        return
    end
    local count = #widget.items
    local start_index = 0
    for index, item in ipairs(widget.items) do
        if item.value == widget.value then
            start_index = index
            break
        end
    end
    for step = 1, count do
        local candidate = widget.items[((start_index + step - 1) % count) + 1]
        if candidate ~= nil and candidate.enabled then
            widget.on_changed(candidate.value)
            return
        end
    end
end

---@param context BuildContext
---@return Widget
function DropdownState:build(context)
    local widget = self.widget --[[@as material.Dropdown]]
    local visuals = self:_resolve_visuals(context)
    local has_overlay = OverlayScope.maybe_of(context) ~= nil
    local label = self:_current_label()
    local trigger_bg = (self.hovered or self.is_open) and widget.enabled and visuals.hover_color or visuals.fill_color
    local text_color = widget.enabled and visuals.text_color or visuals.description_color

    local trigger_box = Container({
        width = widget.width,
        height = visuals.height,
        padding = EdgeInsets.symmetric(10, 4),
        color = trigger_bg,
        border_color = self.is_open and visuals.menu_border_color or visuals.border_color,
        border_width = 1,
        radius = visuals.radius,
        alignment = Offset(0, 0.5),
        child = Row({
            cross_alignment = 'center',
            spacing = 6,
            children = {
                Expanded(Text(label, {
                        style = TextStyle({ font_size = visuals.font_size, color = text_color })
                    })),
                Icon(self.is_open and 'expand_less' or 'expand_more', { size = 16, color = text_color })
            }
        })
    })

    if not has_overlay then
        if not widget.enabled then
            return trigger_box
        end
        return GestureDetector(trigger_box, {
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
            end,
            on_click = function ()
                self:_cycle_next()
            end
        })
    end

    local hover_trigger = GestureDetector(trigger_box, {
        on_enter = function ()
            if widget.enabled and not self.hovered then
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

    return Popover({
        controller = self.controller,
        trigger = 'click',
        enabled = widget.enabled,
        preferred_direction = widget.preferred_direction,
        alignment = widget.alignment,
        gap = 4,
        margin = 8,
        flip = true,
        clamp = true,
        barrier_dismissible = true,
        dismiss_on_escape = true,
        group = widget.group,
        animation_duration = 0.12,
        slide_offset = 4,
        on_open_changed = function (opened)
            if self.is_open ~= opened then
                self.is_open = opened
                local owner = self.context and self.context.owner
                if self:is_mounted() and not (owner and owner._state_lock_depth > 0) then
                    self:set_state()
                end
            end
        end,
        child = hover_trigger,
        content_builder = function (_, pop_ctrl)
            local rows = {}
            local estimated_h = 8
            for index, item in ipairs(widget.items) do
                local is_selected = item.value == widget.value
                local has_desc = type(item.description) == 'string' and item.description ~= ''
                estimated_h = estimated_h + (has_desc and 44 or 30)
                rows[index] = DropdownMenuRow({
                    key = 'dropdown-item-' .. tostring(index),
                    label = item.label,
                    description = item.description,
                    selected = is_selected,
                    enabled = item.enabled,
                    text_color = visuals.text_color,
                    desc_color = visuals.description_color,
                    selected_color = visuals.selected_color,
                    hover_color = visuals.hover_color,
                    font_size = visuals.font_size,
                    on_select = function ()
                        pop_ctrl:close()
                        if widget.on_changed and item.value ~= widget.value then
                            widget.on_changed(item.value)
                        end
                    end
                })
            end
            local list_col = Column({
                main_axis_size = 'min',
                cross_alignment = 'stretch',
                spacing = 2,
                children = rows
            })
            local menu_width = widget.menu_width or math.max(widget.width, 180)
            local inner
            if estimated_h > visuals.max_menu_height then
                inner = SizedBox({
                    width = menu_width,
                    height = visuals.max_menu_height,
                    child = Scrollbar({
                        controller = self._scroll_ctrl,
                        child = SingleChildScrollView({
                            controller = self._scroll_ctrl,
                            child = list_col
                        })
                    })
                })
            else
                inner = SizedBox({
                    width = menu_width,
                    child = list_col
                })
            end
            return Container({
                padding = EdgeInsets.all(4),
                color = visuals.menu_color,
                border_color = visuals.menu_border_color,
                border_width = 1,
                radius = visuals.radius + 2,
                child = inner
            })
        end
    })
end

---@return material.DropdownState
function Dropdown:create_state()
    return DropdownState()
end

M.Dropdown = Dropdown
M.DropdownState = DropdownState

return M
