---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local layout_constraints_mod = require 'src.layout.constraints'
local text_style_mod = require 'src.text.text_style'
local ambient_mod = require 'src.widgets.ambient'
local constraints_mod = require 'src.widgets.constraints'
local decorated_box_mod = require 'src.widgets.decorated_box'
local flex_mod = require 'src.widgets.flex'
local gesture_mod = require 'src.widgets.gesture_detector'
local padding_mod = require 'src.widgets.padding'
local sized_box_mod = require 'src.widgets.sized_box'
local text_mod = require 'src.widgets.text'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local theme_mod = require 'src.material.theme'

local math = math
local type = type

local raise = std.raise
local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local Constraints = layout_constraints_mod.Constraints
local TextStyle = text_style_mod.TextStyle
local DefaultTextStyle = ambient_mod.DefaultTextStyle
local ConstrainedBox = constraints_mod.ConstrainedBox
local Decoration = decorated_box_mod.Decoration
local DecoratedBox = decorated_box_mod.DecoratedBox
local Row = flex_mod.Row
local Column = flex_mod.Column
local Expanded = flex_mod.Expanded
local GestureDetector = gesture_mod.GestureDetector
local Padding = padding_mod.Padding
local SizedBox = sized_box_mod.SizedBox
local Text = text_mod.Text
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local Theme = theme_mod.Theme

local DEFAULT_TEXT_COLOR = Color.rgba255(242, 245, 250)
local DEFAULT_SUBTITLE_COLOR = Color.rgba255(176, 186, 200)
local DEFAULT_DISABLED_COLOR = Color.rgba255(132, 140, 152, 160)
local DEFAULT_SELECTED_TILE_COLOR = Color.rgba255(104, 160, 255, 36)
local DEFAULT_HOVER_COLOR = Color.rgba255(255, 255, 255, 18)
local DEFAULT_PRESSED_COLOR = Color.rgba255(255, 255, 255, 32)
local DEFAULT_CONTENT_PADDING = EdgeInsets.symmetric(12, 6)
local DEFAULT_HORIZONTAL_TITLE_GAP = 12
local DEFAULT_MIN_VERTICAL_PADDING = 4
local DEFAULT_BORDER_RADIUS = 6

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

---@class material._ListTileOptions
---@field leading              Widget?
---@field title                string | Widget?
---@field subtitle             string | Widget?
---@field trailing             Widget?
---@field on_tap               fun()?
---@field enabled              boolean?
---@field selected             boolean?
---@field dense                boolean?
---@field is_three_line        boolean?
---@field content_padding      EdgeInsets?
---@field horizontal_title_gap number?
---@field min_vertical_padding number?
---@field min_tile_height      number?
---@field tile_color           Color?
---@field selected_tile_color  Color?
---@field hover_color          Color?
---@field pressed_color        Color?
---@field text_color           Color?
---@field selected_color       Color?
---@field subtitle_color       Color?
---@field disabled_color       Color?
---@field border_radius        number?
---@field key                  any?

---@class material.ListTile: StatefulWidget
---@field leading              Widget?
---@field title                string | Widget?
---@field subtitle             string | Widget?
---@field trailing             Widget?
---@field on_tap               fun()?
---@field enabled              boolean
---@field selected             boolean
---@field dense                boolean?
---@field is_three_line        boolean
---@field content_padding      EdgeInsets?
---@field horizontal_title_gap number?
---@field min_vertical_padding number?
---@field min_tile_height      number?
---@field tile_color           Color?
---@field selected_tile_color  Color?
---@field hover_color          Color?
---@field pressed_color        Color?
---@field text_color           Color?
---@field selected_color       Color?
---@field subtitle_color       Color?
---@field disabled_color       Color?
---@field border_radius        number?
---@overload fun(options?: _ListTileOptions): self
local ListTile = std.class.new('ListTile', StatefulWidget)

---@param options _ListTileOptions?
function ListTile:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('ListTile expects an options table'))
    end
    if options.on_tap ~= nil and type(options.on_tap) ~= 'function' then
        raise(std.TypeError('ListTile.on_tap must be a function or nil'))
    end
    if options.enabled ~= nil and type(options.enabled) ~= 'boolean' then
        raise(std.TypeError('ListTile.enabled must be a boolean'))
    end
    if options.selected ~= nil and type(options.selected) ~= 'boolean' then
        raise(std.TypeError('ListTile.selected must be a boolean'))
    end
    if options.dense ~= nil and type(options.dense) ~= 'boolean' then
        raise(std.TypeError('ListTile.dense must be a boolean'))
    end
    if options.is_three_line ~= nil and type(options.is_three_line) ~= 'boolean' then
        raise(std.TypeError('ListTile.is_three_line must be a boolean'))
    end
    if options.content_padding ~= nil and not dataclass.isinstance(options.content_padding, EdgeInsets) then
        raise(std.TypeError('ListTile.content_padding must be an EdgeInsets'))
    end
    if options.horizontal_title_gap ~= nil and not is_finite_non_negative(options.horizontal_title_gap) then
        raise(std.ValueError('ListTile.horizontal_title_gap must be a non-negative finite number'))
    end
    if options.min_vertical_padding ~= nil and not is_finite_non_negative(options.min_vertical_padding) then
        raise(std.ValueError('ListTile.min_vertical_padding must be a non-negative finite number'))
    end
    if options.min_tile_height ~= nil and not is_finite_positive(options.min_tile_height) then
        raise(std.ValueError('ListTile.min_tile_height must be a positive finite number'))
    end
    if options.border_radius ~= nil and not is_finite_non_negative(options.border_radius) then
        raise(std.ValueError('ListTile.border_radius must be a non-negative finite number'))
    end
    self.key = options.key
    self.leading = options.leading
    self.title = options.title
    self.subtitle = options.subtitle
    self.trailing = options.trailing
    self.on_tap = options.on_tap
    self.enabled = options.enabled ~= false
    self.selected = options.selected == true
    self.dense = options.dense
    self.is_three_line = options.is_three_line == true
    self.content_padding = options.content_padding
    self.horizontal_title_gap = options.horizontal_title_gap
    self.min_vertical_padding = options.min_vertical_padding
    self.min_tile_height = options.min_tile_height
    self.tile_color = optional_color('ListTile', 'tile_color', options.tile_color)
    self.selected_tile_color = optional_color('ListTile', 'selected_tile_color', options.selected_tile_color)
    self.hover_color = optional_color('ListTile', 'hover_color', options.hover_color)
    self.pressed_color = optional_color('ListTile', 'pressed_color', options.pressed_color)
    self.text_color = optional_color('ListTile', 'text_color', options.text_color)
    self.selected_color = optional_color('ListTile', 'selected_color', options.selected_color)
    self.subtitle_color = optional_color('ListTile', 'subtitle_color', options.subtitle_color)
    self.disabled_color = optional_color('ListTile', 'disabled_color', options.disabled_color)
    self.border_radius = options.border_radius
end

---@class material.ListTileState: State
---@field widget  ListTile
---@field hovered boolean
---@field pressed boolean
---@overload fun(): self
local ListTileState = std.class.new('ListTileState', State)

function ListTileState:__init()
    std.super(ListTileState, self, State).__init(self)
    self.hovered = false
    self.pressed = false
end

---@param old_widget ListTile
function ListTileState:did_update_widget(old_widget)
    local widget = self.widget
    if not widget.enabled or widget.on_tap == nil then
        self.hovered = false
        self.pressed = false
    end
    local _ = old_widget
end

---@param context BuildContext
---@return Widget
function ListTileState:build(context)
    local widget = self.widget
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local tile_theme = theme_data and theme_data.list_tile_theme or nil

    local dense = widget.dense
    if dense == nil then
        dense = tile_theme and tile_theme.dense or false
    end
    local content_padding = widget.content_padding or (tile_theme and tile_theme.content_padding)
        or DEFAULT_CONTENT_PADDING
    local horizontal_title_gap = widget.horizontal_title_gap
    if horizontal_title_gap == nil then
        horizontal_title_gap = tile_theme and tile_theme.horizontal_title_gap or DEFAULT_HORIZONTAL_TITLE_GAP
    end
    local min_vertical_padding = widget.min_vertical_padding
    if min_vertical_padding == nil then
        min_vertical_padding = tile_theme and tile_theme.min_vertical_padding or DEFAULT_MIN_VERTICAL_PADDING
    end
    local default_height = widget.subtitle ~= nil
        and (widget.is_three_line and (dense and 60 or 72) or (dense and 48 or 56))
        or (dense and 36 or 44)
    local min_tile_height = widget.min_tile_height or (tile_theme and tile_theme.min_tile_height) or default_height
    local border_radius = widget.border_radius
    if border_radius == nil then
        border_radius = tile_theme and tile_theme.border_radius or DEFAULT_BORDER_RADIUS
    end

    local base_text_style = theme_data and theme_data.text_style or TextStyle({ font_size = 14 })
    local accent_color = theme_data and theme_data.accent_color or Color.rgba255(104, 160, 255)
    local text_color = widget.text_color or (tile_theme and tile_theme.text_color)
        or base_text_style.color or DEFAULT_TEXT_COLOR
    local selected_color = widget.selected_color or (tile_theme and tile_theme.selected_color) or accent_color
    local subtitle_color = widget.subtitle_color or (tile_theme and tile_theme.subtitle_color) or DEFAULT_SUBTITLE_COLOR
    local disabled_color = widget.disabled_color or (tile_theme and tile_theme.disabled_color) or DEFAULT_DISABLED_COLOR
    local tile_color = widget.tile_color or (tile_theme and tile_theme.tile_color)
    local selected_tile_color = widget.selected_tile_color or (tile_theme and tile_theme.selected_tile_color)
        or DEFAULT_SELECTED_TILE_COLOR
    local hover_color = widget.hover_color or (tile_theme and tile_theme.hover_color) or DEFAULT_HOVER_COLOR
    local pressed_color = widget.pressed_color or (tile_theme and tile_theme.pressed_color) or DEFAULT_PRESSED_COLOR

    local enabled = widget.enabled
    local interactive = enabled and widget.on_tap ~= nil
    local resolved_title_color = not enabled and disabled_color or (widget.selected and selected_color or text_color)
    local resolved_subtitle_color = not enabled and disabled_color or subtitle_color
    local title_size = dense and math.max(12, base_text_style.font_size - 1) or base_text_style.font_size
    local subtitle_size = math.max(11, title_size - 2)

    local title_style = TextStyle({
        font_family = base_text_style.font_family,
        font_size = title_size,
        color = resolved_title_color,
        bold = widget.selected or base_text_style.bold,
        max_lines = 1,
        overflow = 'ellipsis'
    })
    local subtitle_style = TextStyle({
        font_family = base_text_style.font_family,
        font_size = subtitle_size,
        color = resolved_subtitle_color,
        max_lines = widget.is_three_line and 2 or 1,
        overflow = 'ellipsis'
    })

    local text_children = {}
    if widget.title ~= nil then
        if type(widget.title) == 'string' then
            text_children[#text_children + 1] = Text(widget.title, { style = title_style })
        else
            text_children[#text_children + 1] = DefaultTextStyle({ style = title_style, child = widget.title })
        end
    end
    if widget.subtitle ~= nil then
        if type(widget.subtitle) == 'string' then
            text_children[#text_children + 1] = Text(widget.subtitle, { style = subtitle_style })
        else
            text_children[#text_children + 1] = DefaultTextStyle({ style = subtitle_style, child = widget.subtitle })
        end
    end

    local middle = #text_children > 0
        and Column({
            children = text_children,
            spacing = 2,
            cross_alignment = 'start',
            main_axis_size = 'min'
        }) or SizedBox.shrink()

    local row_children = {}
    if widget.leading ~= nil then
        row_children[#row_children + 1] = widget.leading
    end
    row_children[#row_children + 1] = Expanded(middle)
    if widget.trailing ~= nil then
        row_children[#row_children + 1] = widget.trailing
    end

    local effective_padding = EdgeInsets.only({
        left = content_padding.left,
        top = math.max(content_padding.top, min_vertical_padding),
        right = content_padding.right,
        bottom = math.max(content_padding.bottom, min_vertical_padding)
    })

    local background_color = tile_color
    if widget.selected then
        background_color = selected_tile_color
    end
    if interactive then
        if self.pressed then
            background_color = pressed_color
        elseif self.hovered then
            background_color = hover_color
        end
    end

    local content = ConstrainedBox({
        constraints = Constraints(0, math.huge, min_tile_height, math.huge),
        child = DecoratedBox(Padding(Row({
                children = row_children,
                spacing = horizontal_title_gap,
                cross_alignment = 'center',
                main_axis_size = 'max'
            }), { padding = effective_padding }), {
            decoration = Decoration({
                color = background_color,
                radius = border_radius
            })
        })
    })

    if not interactive then
        return content
    end

    return GestureDetector(content, {
        initial_hovered = self.hovered,
        initial_pressed = self.pressed,
        on_state_change = function (gesture)
            local next_hovered = gesture.hovered == true
            local next_pressed = gesture.pressed == true
            if next_hovered ~= self.hovered or next_pressed ~= self.pressed then
                self:set_state(function ()
                    self.hovered = next_hovered
                    self.pressed = next_pressed
                end)
            end
        end,
        on_tap = function ()
            local current = self.widget
            if current.enabled and current.on_tap ~= nil then
                current.on_tap()
            end
        end
    })
end

---@return ListTileState
function ListTile:create_state()
    return ListTileState()
end

---@class mod.src.material.list_tile
local M = {
    ListTile = ListTile,
    ListTileState = ListTileState
}

return M
