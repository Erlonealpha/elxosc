-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Design colors and surface defaults above the generic widgets runtime.
--
-- These values are immutable descriptions.  Runtime changes replace the
-- inherited widget, which lets listening descendants rebuild through the
-- existing InheritedWidget dependency mechanism.

---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local text_style_mod = require 'src.text.text_style'
local widget_mod = require 'src.widgets.framework'
local button_style_mod = require 'src.material.button_style'

local math = math
local pairs = pairs
local type = type

local raise = std.raise
local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local TextStyle = text_style_mod.TextStyle
local InheritedWidget = widget_mod.InheritedWidget
local ButtonStyle = button_style_mod.ButtonStyle
local ButtonStyleOverride = button_style_mod.ButtonStyleOverride
local CLEAR = button_style_mod.CLEAR

---@class mod.src.material.theme
local M = {}

---@param value number?
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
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

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_non_negative(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite(value) or value < 0 then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a non-negative finite number'))
    end
    return value
end

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_positive(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite(value) or value <= 0 then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a positive finite number'))
    end
    return value
end

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_finite(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite(value) then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a finite number'))
    end
    return value
end

---@param owner string
---@param name  string
---@param value any
---@return EdgeInsets?
local function optional_edge_insets(owner, name, value)
    if value == nil then
        return nil
    end
    if not dataclass.isinstance(value, EdgeInsets) then
        raise(std.TypeError(owner .. '.' .. name .. ' must be an EdgeInsets'))
    end
    return value --[[@as EdgeInsets]]
end

---@param owner string
---@param name  string
---@param value any
---@return TextStyle?
local function optional_text_style(owner, name, value)
    if value == nil then
        return nil
    end
    if not std.isinstance(value, TextStyle) then
        raise(std.TypeError(owner .. '.' .. name .. ' must be a TextStyle'))
    end
    return value --[[@as TextStyle]]
end

---@param owner string
---@param name  string
---@param value any
---@return boolean?
local function optional_boolean(owner, name, value)
    if value == nil then
        return nil
    end
    if type(value) ~= 'boolean' then
        raise(std.TypeError(owner .. '.' .. name .. ' must be a boolean'))
    end
    return value
end

---@param context Element
---@param name    string
local function require_context(context, name)
    if context == nil or type(context.depend_on_inherited_widget_of_exact_type) ~= 'function' then
        raise(std.TypeError(name .. ' lookup expects a BuildContext'))
    end
end

-- == Component Themes =======================================================

---@class material._SliderThemeDataOptions
---@field active_color            Color?
---@field inactive_color          Color?
---@field secondary_active_color  Color?
---@field thumb_color             Color?
---@field disabled_active_color   Color?
---@field disabled_inactive_color Color?
---@field disabled_thumb_color    Color?
---@field overlay_color           Color?
---@field hover_indicator_color   Color?
---@field hover_value_color       Color?
---@field hover_value_background  Color?
---@field show_hover_indicator    boolean?
---@field show_hover_value        boolean?
---@field height                  number?
---@field track_height            number?
---@field track_inset             number?
---@field thumb_radius            number?
---@field overlay_radius          number?

---@class material.SliderThemeData: std.object
---@field active_color            Color?
---@field inactive_color          Color?
---@field secondary_active_color  Color?
---@field thumb_color             Color?
---@field disabled_active_color   Color?
---@field disabled_inactive_color Color?
---@field disabled_thumb_color    Color?
---@field overlay_color           Color?
---@field hover_indicator_color   Color?
---@field hover_value_color       Color?
---@field hover_value_background  Color?
---@field show_hover_indicator    boolean?
---@field show_hover_value        boolean?
---@field height                  number?
---@field track_height            number?
---@field track_inset             number?
---@field thumb_radius            number?
---@field overlay_radius          number?
---@overload fun(options?: _SliderThemeDataOptions): self
local SliderThemeData = std.class.new('SliderThemeData')

---@param options _SliderThemeDataOptions?
function SliderThemeData:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('SliderThemeData expects an options table'))
    end
    options = options or {}
    self.active_color = optional_color('SliderThemeData', 'active_color', options.active_color)
    self.inactive_color = optional_color('SliderThemeData', 'inactive_color', options.inactive_color)
    self.secondary_active_color = optional_color(
        'SliderThemeData', 'secondary_active_color', options.secondary_active_color
    )
    self.thumb_color = optional_color('SliderThemeData', 'thumb_color', options.thumb_color)
    self.disabled_active_color = optional_color(
        'SliderThemeData', 'disabled_active_color', options.disabled_active_color
    )
    self.disabled_inactive_color = optional_color(
        'SliderThemeData', 'disabled_inactive_color', options.disabled_inactive_color
    )
    self.disabled_thumb_color = optional_color('SliderThemeData', 'disabled_thumb_color', options.disabled_thumb_color)
    self.overlay_color = optional_color('SliderThemeData', 'overlay_color', options.overlay_color)
    self.hover_indicator_color = optional_color(
        'SliderThemeData', 'hover_indicator_color', options.hover_indicator_color
    )
    self.hover_value_color = optional_color('SliderThemeData', 'hover_value_color', options.hover_value_color)
    self.hover_value_background = optional_color(
        'SliderThemeData', 'hover_value_background', options.hover_value_background
    )
    if options.show_hover_indicator ~= nil and type(options.show_hover_indicator) ~= 'boolean' then
        raise(std.TypeError('SliderThemeData.show_hover_indicator must be a boolean'))
    end
    if options.show_hover_value ~= nil and type(options.show_hover_value) ~= 'boolean' then
        raise(std.TypeError('SliderThemeData.show_hover_value must be a boolean'))
    end
    self.show_hover_indicator = options.show_hover_indicator
    self.show_hover_value = options.show_hover_value
    self.height = optional_positive('SliderThemeData', 'height', options.height)
    self.track_height = optional_positive('SliderThemeData', 'track_height', options.track_height)
    self.track_inset = optional_non_negative('SliderThemeData', 'track_inset', options.track_inset)
    self.thumb_radius = optional_non_negative('SliderThemeData', 'thumb_radius', options.thumb_radius)
    self.overlay_radius = optional_non_negative('SliderThemeData', 'overlay_radius', options.overlay_radius)
end

---@class material._ProgressIndicatorThemeDataOptions
---@field color            Color?
---@field background_color Color?
---@field min_height       number?
---@field border_radius    number?

---@class material.ProgressIndicatorThemeData: std.object
---@field color            Color?
---@field background_color Color?
---@field min_height       number?
---@field border_radius    number?
---@overload fun(options?: _ProgressIndicatorThemeDataOptions): self
local ProgressIndicatorThemeData = std.class.new('ProgressIndicatorThemeData')

---@param options _ProgressIndicatorThemeDataOptions?
function ProgressIndicatorThemeData:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ProgressIndicatorThemeData expects an options table'))
    end
    options = options or {}
    self.color = optional_color('ProgressIndicatorThemeData', 'color', options.color)
    self.background_color = optional_color('ProgressIndicatorThemeData', 'background_color', options.background_color)
    self.min_height = optional_positive('ProgressIndicatorThemeData', 'min_height', options.min_height)
    self.border_radius = optional_non_negative('ProgressIndicatorThemeData', 'border_radius', options.border_radius)
end

---@class material._TooltipThemeDataOptions
---@field style    TextStyle?
---@field gap      number?
---@field margin   number?
---@field offset_x number?
---@field offset_y number?

---@class material.TooltipThemeData: std.object
---@field style    TextStyle?
---@field gap      number?
---@field margin   number?
---@field offset_x number?
---@field offset_y number?
---@overload fun(options?: _TooltipThemeDataOptions): self
local TooltipThemeData = std.class.new('TooltipThemeData')

---@param options _TooltipThemeDataOptions?
function TooltipThemeData:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('TooltipThemeData expects an options table'))
    end
    options = options or {}
    if options.style ~= nil and not std.isinstance(options.style, TextStyle) then
        raise(std.TypeError('TooltipThemeData.style must be a TextStyle'))
    end
    self.style = options.style
    self.gap = optional_non_negative('TooltipThemeData', 'gap', options.gap)
    self.margin = optional_non_negative('TooltipThemeData', 'margin', options.margin)
    self.offset_x = optional_finite('TooltipThemeData', 'offset_x', options.offset_x)
    self.offset_y = optional_finite('TooltipThemeData', 'offset_y', options.offset_y)
end

---@param value ButtonStyleOverride | _ButtonStyleOverrideOptions?
---@return ButtonStyleOverride?
local function normalize_button_theme(value)
    if value == nil then
        return nil
    end
    return ButtonStyle.override(value)
end

---@param value SliderThemeData | _SliderThemeDataOptions?
---@return SliderThemeData?
local function normalize_slider_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, SliderThemeData) then
        return value --[[@as SliderThemeData]]
    end
    return SliderThemeData(value)
end

---@param value ProgressIndicatorThemeData | _ProgressIndicatorThemeDataOptions?
---@return ProgressIndicatorThemeData?
local function normalize_progress_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, ProgressIndicatorThemeData) then
        return value --[[@as ProgressIndicatorThemeData]]
    end
    return ProgressIndicatorThemeData(value)
end

---@param value TooltipThemeData | _TooltipThemeDataOptions?
---@return TooltipThemeData?
local function normalize_tooltip_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, TooltipThemeData) then
        return value --[[@as TooltipThemeData]]
    end
    return TooltipThemeData(value)
end

---@class material._DividerThemeDataOptions
---@field color      Color?
---@field space      number?
---@field thickness  number?
---@field indent     number?
---@field end_indent number?

---@class material.DividerThemeData: std.object
---@field color      Color?
---@field space      number?
---@field thickness  number?
---@field indent     number?
---@field end_indent number?
---@overload fun(options?: _DividerThemeDataOptions): self
local DividerThemeData = std.class.new('DividerThemeData')

---@param options _DividerThemeDataOptions?
function DividerThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('DividerThemeData expects an options table'))
    end
    self.color = optional_color('DividerThemeData', 'color', options.color)
    self.space = optional_non_negative('DividerThemeData', 'space', options.space)
    self.thickness = optional_non_negative('DividerThemeData', 'thickness', options.thickness)
    self.indent = optional_non_negative('DividerThemeData', 'indent', options.indent)
    self.end_indent = optional_non_negative('DividerThemeData', 'end_indent', options.end_indent)
end

---@param value DividerThemeData | _DividerThemeDataOptions?
---@return DividerThemeData?
local function normalize_divider_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, DividerThemeData) then
        return value --[[@as DividerThemeData]]
    end
    return DividerThemeData(value)
end

---@class material._CardThemeDataOptions
---@field color         Color?
---@field border_color  Color?
---@field border_width  number?
---@field border_radius number?
---@field elevation     number?
---@field margin        EdgeInsets?
---@field padding       EdgeInsets?

---@class material.CardThemeData: std.object
---@field color         Color?
---@field border_color  Color?
---@field border_width  number?
---@field border_radius number?
---@field elevation     number?
---@field margin        EdgeInsets?
---@field padding       EdgeInsets?
---@overload fun(options?: _CardThemeDataOptions): self
local CardThemeData = std.class.new('CardThemeData')

---@param options _CardThemeDataOptions?
function CardThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('CardThemeData expects an options table'))
    end
    self.color = optional_color('CardThemeData', 'color', options.color)
    self.border_color = optional_color('CardThemeData', 'border_color', options.border_color)
    self.border_width = optional_non_negative('CardThemeData', 'border_width', options.border_width)
    self.border_radius = optional_non_negative('CardThemeData', 'border_radius', options.border_radius)
    self.elevation = optional_non_negative('CardThemeData', 'elevation', options.elevation)
    self.margin = optional_edge_insets('CardThemeData', 'margin', options.margin)
    self.padding = optional_edge_insets('CardThemeData', 'padding', options.padding)
end

---@param value CardThemeData | _CardThemeDataOptions?
---@return CardThemeData?
local function normalize_card_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, CardThemeData) then
        return value --[[@as CardThemeData]]
    end
    return CardThemeData(value)
end

---@class material._BadgeThemeDataOptions
---@field background_color Color?
---@field text_color       Color?
---@field small_size       number?
---@field large_size       number?
---@field padding          EdgeInsets?
---@field text_style       TextStyle?

---@class material.BadgeThemeData: std.object
---@field background_color Color?
---@field text_color       Color?
---@field small_size       number?
---@field large_size       number?
---@field padding          EdgeInsets?
---@field text_style       TextStyle?
---@overload fun(options?: _BadgeThemeDataOptions): self
local BadgeThemeData = std.class.new('BadgeThemeData')

---@param options _BadgeThemeDataOptions?
function BadgeThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('BadgeThemeData expects an options table'))
    end
    self.background_color = optional_color('BadgeThemeData', 'background_color', options.background_color)
    self.text_color = optional_color('BadgeThemeData', 'text_color', options.text_color)
    self.small_size = optional_positive('BadgeThemeData', 'small_size', options.small_size)
    self.large_size = optional_positive('BadgeThemeData', 'large_size', options.large_size)
    self.padding = optional_edge_insets('BadgeThemeData', 'padding', options.padding)
    self.text_style = optional_text_style('BadgeThemeData', 'text_style', options.text_style)
end

---@param value BadgeThemeData | _BadgeThemeDataOptions?
---@return BadgeThemeData?
local function normalize_badge_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, BadgeThemeData) then
        return value --[[@as BadgeThemeData]]
    end
    return BadgeThemeData(value)
end

---@class material._ListTileThemeDataOptions
---@field tile_color           Color?
---@field selected_tile_color  Color?
---@field hover_color          Color?
---@field pressed_color        Color?
---@field text_color           Color?
---@field selected_color       Color?
---@field subtitle_color       Color?
---@field disabled_color       Color?
---@field icon_color           Color?
---@field content_padding      EdgeInsets?
---@field horizontal_title_gap number?
---@field min_vertical_padding number?
---@field min_tile_height      number?
---@field border_radius        number?
---@field dense                boolean?

---@class material.ListTileThemeData: std.object
---@field tile_color           Color?
---@field selected_tile_color  Color?
---@field hover_color          Color?
---@field pressed_color        Color?
---@field text_color           Color?
---@field selected_color       Color?
---@field subtitle_color       Color?
---@field disabled_color       Color?
---@field icon_color           Color?
---@field content_padding      EdgeInsets?
---@field horizontal_title_gap number?
---@field min_vertical_padding number?
---@field min_tile_height      number?
---@field border_radius        number?
---@field dense                boolean?
---@overload fun(options?: _ListTileThemeDataOptions): self
local ListTileThemeData = std.class.new('ListTileThemeData')

---@param options _ListTileThemeDataOptions?
function ListTileThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('ListTileThemeData expects an options table'))
    end
    self.tile_color = optional_color('ListTileThemeData', 'tile_color', options.tile_color)
    self.selected_tile_color = optional_color('ListTileThemeData', 'selected_tile_color', options.selected_tile_color)
    self.hover_color = optional_color('ListTileThemeData', 'hover_color', options.hover_color)
    self.pressed_color = optional_color('ListTileThemeData', 'pressed_color', options.pressed_color)
    self.text_color = optional_color('ListTileThemeData', 'text_color', options.text_color)
    self.selected_color = optional_color('ListTileThemeData', 'selected_color', options.selected_color)
    self.subtitle_color = optional_color('ListTileThemeData', 'subtitle_color', options.subtitle_color)
    self.disabled_color = optional_color('ListTileThemeData', 'disabled_color', options.disabled_color)
    self.icon_color = optional_color('ListTileThemeData', 'icon_color', options.icon_color)
    self.content_padding = optional_edge_insets('ListTileThemeData', 'content_padding', options.content_padding)
    self.horizontal_title_gap = optional_non_negative(
        'ListTileThemeData', 'horizontal_title_gap', options.horizontal_title_gap
    )
    self.min_vertical_padding = optional_non_negative(
        'ListTileThemeData', 'min_vertical_padding', options.min_vertical_padding
    )
    self.min_tile_height = optional_positive('ListTileThemeData', 'min_tile_height', options.min_tile_height)
    self.border_radius = optional_non_negative('ListTileThemeData', 'border_radius', options.border_radius)
    self.dense = optional_boolean('ListTileThemeData', 'dense', options.dense)
end

---@param value ListTileThemeData | _ListTileThemeDataOptions?
---@return ListTileThemeData?
local function normalize_list_tile_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, ListTileThemeData) then
        return value --[[@as ListTileThemeData]]
    end
    return ListTileThemeData(value)
end

---@class material._CheckboxThemeDataOptions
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

---@class material.CheckboxThemeData: std.object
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
---@overload fun(options?: _CheckboxThemeDataOptions): self
local CheckboxThemeData = std.class.new('CheckboxThemeData')

---@param options _CheckboxThemeDataOptions?
function CheckboxThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('CheckboxThemeData expects an options table'))
    end
    self.active_color = optional_color('CheckboxThemeData', 'active_color', options.active_color)
    self.check_color = optional_color('CheckboxThemeData', 'check_color', options.check_color)
    self.border_color = optional_color('CheckboxThemeData', 'border_color', options.border_color)
    self.hover_color = optional_color('CheckboxThemeData', 'hover_color', options.hover_color)
    self.pressed_color = optional_color('CheckboxThemeData', 'pressed_color', options.pressed_color)
    self.disabled_color = optional_color('CheckboxThemeData', 'disabled_color', options.disabled_color)
    self.size = optional_positive('CheckboxThemeData', 'size', options.size)
    self.border_radius = optional_non_negative('CheckboxThemeData', 'border_radius', options.border_radius)
    self.border_width = optional_non_negative('CheckboxThemeData', 'border_width', options.border_width)
    self.hit_expand = optional_non_negative('CheckboxThemeData', 'hit_expand', options.hit_expand)
end

---@param value CheckboxThemeData | _CheckboxThemeDataOptions?
---@return CheckboxThemeData?
local function normalize_checkbox_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, CheckboxThemeData) then
        return value --[[@as CheckboxThemeData]]
    end
    return CheckboxThemeData(value)
end

---@class material._SwitchThemeDataOptions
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

---@class material.SwitchThemeData: std.object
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
---@overload fun(options?: _SwitchThemeDataOptions): self
local SwitchThemeData = std.class.new('SwitchThemeData')

---@param options _SwitchThemeDataOptions?
function SwitchThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('SwitchThemeData expects an options table'))
    end
    self.active_track_color = optional_color('SwitchThemeData', 'active_track_color', options.active_track_color)
    self.inactive_track_color = optional_color('SwitchThemeData', 'inactive_track_color', options.inactive_track_color)
    self.active_thumb_color = optional_color('SwitchThemeData', 'active_thumb_color', options.active_thumb_color)
    self.inactive_thumb_color = optional_color('SwitchThemeData', 'inactive_thumb_color', options.inactive_thumb_color)
    self.hover_color = optional_color('SwitchThemeData', 'hover_color', options.hover_color)
    self.disabled_track_color = optional_color('SwitchThemeData', 'disabled_track_color', options.disabled_track_color)
    self.disabled_thumb_color = optional_color('SwitchThemeData', 'disabled_thumb_color', options.disabled_thumb_color)
    self.track_width = optional_positive('SwitchThemeData', 'track_width', options.track_width)
    self.track_height = optional_positive('SwitchThemeData', 'track_height', options.track_height)
    self.thumb_radius = optional_positive('SwitchThemeData', 'thumb_radius', options.thumb_radius)
    self.hit_expand = optional_non_negative('SwitchThemeData', 'hit_expand', options.hit_expand)
end

---@param value SwitchThemeData | _SwitchThemeDataOptions?
---@return SwitchThemeData?
local function normalize_switch_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, SwitchThemeData) then
        return value --[[@as SwitchThemeData]]
    end
    return SwitchThemeData(value)
end

---@class material._DialogThemeDataOptions
---@field background_color   Color?
---@field border_color       Color?
---@field border_width       number?
---@field border_radius      number?
---@field elevation          number?
---@field title_text_style   TextStyle?
---@field content_text_style TextStyle?
---@field inset_padding      EdgeInsets?
---@field content_padding    EdgeInsets?
---@field actions_padding    EdgeInsets?
---@field max_width          number?
---@field barrier_color      Color?

---@class material.DialogThemeData: std.object
---@field background_color   Color?
---@field border_color       Color?
---@field border_width       number?
---@field border_radius      number?
---@field elevation          number?
---@field title_text_style   TextStyle?
---@field content_text_style TextStyle?
---@field inset_padding      EdgeInsets?
---@field content_padding    EdgeInsets?
---@field actions_padding    EdgeInsets?
---@field max_width          number?
---@field barrier_color      Color?
---@overload fun(options?: _DialogThemeDataOptions): self
local DialogThemeData = std.class.new('DialogThemeData')

---@param options _DialogThemeDataOptions?
function DialogThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('DialogThemeData expects an options table'))
    end
    self.background_color = optional_color('DialogThemeData', 'background_color', options.background_color)
    self.border_color = optional_color('DialogThemeData', 'border_color', options.border_color)
    self.border_width = optional_non_negative('DialogThemeData', 'border_width', options.border_width)
    self.border_radius = optional_non_negative('DialogThemeData', 'border_radius', options.border_radius)
    self.elevation = optional_non_negative('DialogThemeData', 'elevation', options.elevation)
    self.title_text_style = optional_text_style('DialogThemeData', 'title_text_style', options.title_text_style)
    self.content_text_style = optional_text_style('DialogThemeData', 'content_text_style', options.content_text_style)
    self.inset_padding = optional_edge_insets('DialogThemeData', 'inset_padding', options.inset_padding)
    self.content_padding = optional_edge_insets('DialogThemeData', 'content_padding', options.content_padding)
    self.actions_padding = optional_edge_insets('DialogThemeData', 'actions_padding', options.actions_padding)
    self.max_width = optional_positive('DialogThemeData', 'max_width', options.max_width)
    self.barrier_color = optional_color('DialogThemeData', 'barrier_color', options.barrier_color)
end

---@param value DialogThemeData | _DialogThemeDataOptions?
---@return DialogThemeData?
local function normalize_dialog_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, DialogThemeData) then
        return value --[[@as DialogThemeData]]
    end
    return DialogThemeData(value)
end

---@class material._ScrollbarThemeDataOptions
---@field thumb_color         Color?
---@field thumb_hover_color   Color?
---@field thumb_pressed_color Color?
---@field track_color         Color?
---@field thickness           number?
---@field radius              number?
---@field min_thumb_length    number?
---@field track_margin        number?
---@field thumb_visibility    boolean?

---@class material.ScrollbarThemeData: std.object
---@field thumb_color         Color?
---@field thumb_hover_color   Color?
---@field thumb_pressed_color Color?
---@field track_color         Color?
---@field thickness           number?
---@field radius              number?
---@field min_thumb_length    number?
---@field track_margin        number?
---@field thumb_visibility    boolean?
---@overload fun(options?: _ScrollbarThemeDataOptions): self
local ScrollbarThemeData = std.class.new('ScrollbarThemeData')

---@param options _ScrollbarThemeDataOptions?
function ScrollbarThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('ScrollbarThemeData expects an options table'))
    end
    self.thumb_color = optional_color('ScrollbarThemeData', 'thumb_color', options.thumb_color)
    self.thumb_hover_color = optional_color('ScrollbarThemeData', 'thumb_hover_color', options.thumb_hover_color)
    self.thumb_pressed_color = optional_color('ScrollbarThemeData', 'thumb_pressed_color', options.thumb_pressed_color)
    self.track_color = optional_color('ScrollbarThemeData', 'track_color', options.track_color)
    self.thickness = optional_positive('ScrollbarThemeData', 'thickness', options.thickness)
    self.radius = optional_non_negative('ScrollbarThemeData', 'radius', options.radius)
    self.min_thumb_length = optional_positive('ScrollbarThemeData', 'min_thumb_length', options.min_thumb_length)
    self.track_margin = optional_non_negative('ScrollbarThemeData', 'track_margin', options.track_margin)
    if options.thumb_visibility ~= nil and type(options.thumb_visibility) ~= 'boolean' then
        raise(std.TypeError('ScrollbarThemeData.thumb_visibility must be a boolean'))
    end
    self.thumb_visibility = options.thumb_visibility
end

---@param value ScrollbarThemeData | _ScrollbarThemeDataOptions?
---@return ScrollbarThemeData?
local function normalize_scrollbar_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, ScrollbarThemeData) then
        return value --[[@as ScrollbarThemeData]]
    end
    return ScrollbarThemeData(value)
end

---@class material._TextFieldThemeDataOptions
---@field fill_color           Color?
---@field disabled_fill_color  Color?
---@field border_color         Color?
---@field hover_border_color   Color?
---@field focused_border_color Color?
---@field error_border_color   Color?
---@field text_color           Color?
---@field placeholder_color    Color?
---@field cursor_color         Color?
---@field selection_color      Color?
---@field error_color          Color?
---@field radius               number?
---@field height               number?
---@field padding_x            number?
---@field font_size            number?

---@class material.TextFieldThemeData: std.object
---@field fill_color           Color?
---@field disabled_fill_color  Color?
---@field border_color         Color?
---@field hover_border_color   Color?
---@field focused_border_color Color?
---@field error_border_color   Color?
---@field text_color           Color?
---@field placeholder_color    Color?
---@field cursor_color         Color?
---@field selection_color      Color?
---@field error_color          Color?
---@field radius               number?
---@field height               number?
---@field padding_x            number?
---@field font_size            number?
---@overload fun(options?: _TextFieldThemeDataOptions): self
local TextFieldThemeData = std.class.new('TextFieldThemeData')

---@param options _TextFieldThemeDataOptions?
function TextFieldThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('TextFieldThemeData expects an options table'))
    end
    self.fill_color = optional_color('TextFieldThemeData', 'fill_color', options.fill_color)
    self.disabled_fill_color = optional_color('TextFieldThemeData', 'disabled_fill_color', options.disabled_fill_color)
    self.border_color = optional_color('TextFieldThemeData', 'border_color', options.border_color)
    self.hover_border_color = optional_color('TextFieldThemeData', 'hover_border_color', options.hover_border_color)
    self.focused_border_color = optional_color(
        'TextFieldThemeData', 'focused_border_color', options.focused_border_color
    )
    self.error_border_color = optional_color('TextFieldThemeData', 'error_border_color', options.error_border_color)
    self.text_color = optional_color('TextFieldThemeData', 'text_color', options.text_color)
    self.placeholder_color = optional_color('TextFieldThemeData', 'placeholder_color', options.placeholder_color)
    self.cursor_color = optional_color('TextFieldThemeData', 'cursor_color', options.cursor_color)
    self.selection_color = optional_color('TextFieldThemeData', 'selection_color', options.selection_color)
    self.error_color = optional_color('TextFieldThemeData', 'error_color', options.error_color)
    self.radius = optional_non_negative('TextFieldThemeData', 'radius', options.radius)
    self.height = optional_positive('TextFieldThemeData', 'height', options.height)
    self.padding_x = optional_non_negative('TextFieldThemeData', 'padding_x', options.padding_x)
    self.font_size = optional_positive('TextFieldThemeData', 'font_size', options.font_size)
end

---@param value TextFieldThemeData | _TextFieldThemeDataOptions?
---@return TextFieldThemeData?
local function normalize_text_field_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, TextFieldThemeData) then
        return value --[[@as TextFieldThemeData]]
    end
    return TextFieldThemeData(value)
end

---@class material._DropdownThemeDataOptions
---@field fill_color        Color?
---@field hover_color       Color?
---@field border_color      Color?
---@field menu_color        Color?
---@field menu_border_color Color?
---@field selected_color    Color?
---@field text_color        Color?
---@field description_color Color?
---@field radius            number?
---@field height            number?
---@field max_menu_height   number?
---@field font_size         number?

---@class material.DropdownThemeData: std.object
---@field fill_color        Color?
---@field hover_color       Color?
---@field border_color      Color?
---@field menu_color        Color?
---@field menu_border_color Color?
---@field selected_color    Color?
---@field text_color        Color?
---@field description_color Color?
---@field radius            number?
---@field height            number?
---@field max_menu_height   number?
---@field font_size         number?
---@overload fun(options?: _DropdownThemeDataOptions): self
local DropdownThemeData = std.class.new('DropdownThemeData')

---@param options _DropdownThemeDataOptions?
function DropdownThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('DropdownThemeData expects an options table'))
    end
    self.fill_color = optional_color('DropdownThemeData', 'fill_color', options.fill_color)
    self.hover_color = optional_color('DropdownThemeData', 'hover_color', options.hover_color)
    self.border_color = optional_color('DropdownThemeData', 'border_color', options.border_color)
    self.menu_color = optional_color('DropdownThemeData', 'menu_color', options.menu_color)
    self.menu_border_color = optional_color('DropdownThemeData', 'menu_border_color', options.menu_border_color)
    self.selected_color = optional_color('DropdownThemeData', 'selected_color', options.selected_color)
    self.text_color = optional_color('DropdownThemeData', 'text_color', options.text_color)
    self.description_color = optional_color('DropdownThemeData', 'description_color', options.description_color)
    self.radius = optional_non_negative('DropdownThemeData', 'radius', options.radius)
    self.height = optional_positive('DropdownThemeData', 'height', options.height)
    self.max_menu_height = optional_positive('DropdownThemeData', 'max_menu_height', options.max_menu_height)
    self.font_size = optional_positive('DropdownThemeData', 'font_size', options.font_size)
end

---@param value DropdownThemeData | _DropdownThemeDataOptions?
---@return DropdownThemeData?
local function normalize_dropdown_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, DropdownThemeData) then
        return value --[[@as DropdownThemeData]]
    end
    return DropdownThemeData(value)
end

---@class material._SegmentedButtonThemeDataOptions
---@field track_color         Color?
---@field indicator_color     Color?
---@field border_color        Color?
---@field text_color          Color?
---@field selected_text_color Color?
---@field hover_color         Color?
---@field radius              number?
---@field height              number?
---@field font_size           number?
---@field animation_duration  number?

---@class material.SegmentedButtonThemeData: std.object
---@field track_color         Color?
---@field indicator_color     Color?
---@field border_color        Color?
---@field text_color          Color?
---@field selected_text_color Color?
---@field hover_color         Color?
---@field radius              number?
---@field height              number?
---@field font_size           number?
---@field animation_duration  number?
---@overload fun(options?: _SegmentedButtonThemeDataOptions): self
local SegmentedButtonThemeData = std.class.new('SegmentedButtonThemeData')

---@param options _SegmentedButtonThemeDataOptions?
function SegmentedButtonThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('SegmentedButtonThemeData expects an options table'))
    end
    self.track_color = optional_color('SegmentedButtonThemeData', 'track_color', options.track_color)
    self.indicator_color = optional_color('SegmentedButtonThemeData', 'indicator_color', options.indicator_color)
    self.border_color = optional_color('SegmentedButtonThemeData', 'border_color', options.border_color)
    self.text_color = optional_color('SegmentedButtonThemeData', 'text_color', options.text_color)
    self.selected_text_color = optional_color(
        'SegmentedButtonThemeData', 'selected_text_color', options.selected_text_color
    )
    self.hover_color = optional_color('SegmentedButtonThemeData', 'hover_color', options.hover_color)
    self.radius = optional_non_negative('SegmentedButtonThemeData', 'radius', options.radius)
    self.height = optional_positive('SegmentedButtonThemeData', 'height', options.height)
    self.font_size = optional_positive('SegmentedButtonThemeData', 'font_size', options.font_size)
    self.animation_duration = optional_non_negative(
        'SegmentedButtonThemeData', 'animation_duration', options.animation_duration
    )
end

---@param value SegmentedButtonThemeData | _SegmentedButtonThemeDataOptions?
---@return SegmentedButtonThemeData?
local function normalize_segmented_button_theme(value)
    if value == nil then
        return nil
    end
    if std.isinstance(value, SegmentedButtonThemeData) then
        return value --[[@as SegmentedButtonThemeData]]
    end
    return SegmentedButtonThemeData(value)
end

-- == Theme ==================================================================

---@class material._ThemeDataOptions
---@field scale                    number?                                                                                        positive finite uniform layout scale
---@field background_color         Color?
---@field surface_color            Color?
---@field accent_color             Color?
---@field text_style               TextStyle?
---@field button_theme             ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field elevated_button_theme    ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field filled_button_theme      ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field outlined_button_theme    ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field text_button_theme        ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field icon_button_theme        ButtonStyleOverride | _ButtonStyleOverrideOptions | material.StyleClearSentinel?
---@field slider_theme             SliderThemeData | _SliderThemeDataOptions | material.StyleClearSentinel?
---@field progress_indicator_theme ProgressIndicatorThemeData | _ProgressIndicatorThemeDataOptions | material.StyleClearSentinel?
---@field tooltip_theme            TooltipThemeData | _TooltipThemeDataOptions | material.StyleClearSentinel?
---@field divider_theme            DividerThemeData | _DividerThemeDataOptions | material.StyleClearSentinel?
---@field card_theme               CardThemeData | _CardThemeDataOptions | material.StyleClearSentinel?
---@field badge_theme              BadgeThemeData | _BadgeThemeDataOptions | material.StyleClearSentinel?
---@field list_tile_theme          ListTileThemeData | _ListTileThemeDataOptions | material.StyleClearSentinel?
---@field checkbox_theme           CheckboxThemeData | _CheckboxThemeDataOptions | material.StyleClearSentinel?
---@field switch_theme             SwitchThemeData | _SwitchThemeDataOptions | material.StyleClearSentinel?
---@field dialog_theme             DialogThemeData | _DialogThemeDataOptions | material.StyleClearSentinel?
---@field scrollbar_theme          ScrollbarThemeData | _ScrollbarThemeDataOptions | material.StyleClearSentinel?
---@field text_field_theme         TextFieldThemeData | _TextFieldThemeDataOptions | material.StyleClearSentinel?
---@field dropdown_theme           DropdownThemeData | _DropdownThemeDataOptions | material.StyleClearSentinel?
---@field segmented_button_theme   SegmentedButtonThemeData | _SegmentedButtonThemeDataOptions | material.StyleClearSentinel?

---@class material.ThemeData: std.object
---@field scale                    number
---@field background_color         Color
---@field surface_color            Color
---@field accent_color             Color
---@field text_style               TextStyle
---@field button_theme             ButtonStyleOverride?
---@field elevated_button_theme    ButtonStyleOverride?
---@field filled_button_theme      ButtonStyleOverride?
---@field outlined_button_theme    ButtonStyleOverride?
---@field text_button_theme        ButtonStyleOverride?
---@field icon_button_theme        ButtonStyleOverride?
---@field slider_theme             SliderThemeData?
---@field progress_indicator_theme ProgressIndicatorThemeData?
---@field tooltip_theme            TooltipThemeData?
---@field divider_theme            DividerThemeData?
---@field card_theme               CardThemeData?
---@field badge_theme              BadgeThemeData?
---@field list_tile_theme          ListTileThemeData?
---@field checkbox_theme           CheckboxThemeData?
---@field switch_theme             SwitchThemeData?
---@field dialog_theme             DialogThemeData?
---@field scrollbar_theme          ScrollbarThemeData?
---@field text_field_theme         TextFieldThemeData?
---@field dropdown_theme           DropdownThemeData?
---@field segmented_button_theme   SegmentedButtonThemeData?
---@overload fun(options?: _ThemeDataOptions): self
local ThemeData = std.class.new('ThemeData')
ThemeData.CLEAR = CLEAR

local THEME_COMPONENT_FIELDS = {
    button_theme = true,
    elevated_button_theme = true,
    filled_button_theme = true,
    outlined_button_theme = true,
    text_button_theme = true,
    icon_button_theme = true,
    slider_theme = true,
    progress_indicator_theme = true,
    tooltip_theme = true,
    divider_theme = true,
    card_theme = true,
    badge_theme = true,
    list_tile_theme = true,
    checkbox_theme = true,
    switch_theme = true,
    dialog_theme = true,
    scrollbar_theme = true,
    text_field_theme = true,
    dropdown_theme = true,
    segmented_button_theme = true
}

---@param options _ThemeDataOptions?
function ThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('ThemeData expects an options table'))
    end
    local scale = options.scale == nil and 1 or options.scale
    if not is_finite(scale) or scale <= 0 then
        raise(std.ValueError('ThemeData.scale must be a positive finite number'))
    end
    self.scale = scale
    self.background_color = options.background_color or Color.rgba(0x10151DDD)
    self.surface_color = options.surface_color or Color.rgba(0x202832EE)
    self.accent_color = options.accent_color or Color.rgba(0x68A0FFFF)
    self.text_style = options.text_style or TextStyle({ font_size = 14 })
    if not dataclass.isinstance(self.background_color, Color) or not dataclass.isinstance(self.surface_color, Color)
        or not dataclass.isinstance(self.accent_color, Color) then
        raise(std.TypeError('ThemeData colors must be Color values'))
    end
    if not std.isinstance(self.text_style, TextStyle) then
        raise(std.TypeError('ThemeData.text_style must be a TextStyle'))
    end
    self.button_theme = normalize_button_theme(options.button_theme ~= CLEAR and options.button_theme or nil)
    self.elevated_button_theme = normalize_button_theme(
        options.elevated_button_theme ~= CLEAR and options.elevated_button_theme or nil
    )
    self.filled_button_theme = normalize_button_theme(
        options.filled_button_theme ~= CLEAR and options.filled_button_theme or nil
    )
    self.outlined_button_theme = normalize_button_theme(
        options.outlined_button_theme ~= CLEAR and options.outlined_button_theme or nil
    )
    self.text_button_theme = normalize_button_theme(
        options.text_button_theme ~= CLEAR and options.text_button_theme or nil
    )
    self.icon_button_theme = normalize_button_theme(
        options.icon_button_theme ~= CLEAR and options.icon_button_theme or nil
    )
    self.slider_theme = normalize_slider_theme(options.slider_theme ~= CLEAR and options.slider_theme or nil)
    self.progress_indicator_theme = normalize_progress_theme(
        options.progress_indicator_theme ~= CLEAR and options.progress_indicator_theme or nil
    )
    self.tooltip_theme = normalize_tooltip_theme(options.tooltip_theme ~= CLEAR and options.tooltip_theme or nil)
    self.divider_theme = normalize_divider_theme(options.divider_theme ~= CLEAR and options.divider_theme or nil)
    self.card_theme = normalize_card_theme(options.card_theme ~= CLEAR and options.card_theme or nil)
    self.badge_theme = normalize_badge_theme(options.badge_theme ~= CLEAR and options.badge_theme or nil)
    self.list_tile_theme = normalize_list_tile_theme(
        options.list_tile_theme ~= CLEAR and options.list_tile_theme or nil
    )
    self.checkbox_theme = normalize_checkbox_theme(options.checkbox_theme ~= CLEAR and options.checkbox_theme or nil)
    self.switch_theme = normalize_switch_theme(options.switch_theme ~= CLEAR and options.switch_theme or nil)
    self.dialog_theme = normalize_dialog_theme(options.dialog_theme ~= CLEAR and options.dialog_theme or nil)
    self.scrollbar_theme = normalize_scrollbar_theme(
        options.scrollbar_theme ~= CLEAR and options.scrollbar_theme or nil
    )
    self.text_field_theme = normalize_text_field_theme(
        options.text_field_theme ~= CLEAR and options.text_field_theme or nil
    )
    self.dropdown_theme = normalize_dropdown_theme(options.dropdown_theme ~= CLEAR and options.dropdown_theme or nil)
    self.segmented_button_theme = normalize_segmented_button_theme(
        options.segmented_button_theme ~= CLEAR and options.segmented_button_theme or nil
    )
end

---@param options _ThemeDataOptions?
---@return ThemeData
function ThemeData:copy_with(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ThemeData:copy_with expects an options table'))
    end
    local values = {
        scale = self.scale,
        background_color = self.background_color,
        surface_color = self.surface_color,
        accent_color = self.accent_color,
        text_style = self.text_style,
        button_theme = self.button_theme,
        elevated_button_theme = self.elevated_button_theme,
        filled_button_theme = self.filled_button_theme,
        outlined_button_theme = self.outlined_button_theme,
        text_button_theme = self.text_button_theme,
        icon_button_theme = self.icon_button_theme,
        slider_theme = self.slider_theme,
        progress_indicator_theme = self.progress_indicator_theme,
        tooltip_theme = self.tooltip_theme,
        divider_theme = self.divider_theme,
        card_theme = self.card_theme,
        badge_theme = self.badge_theme,
        list_tile_theme = self.list_tile_theme,
        checkbox_theme = self.checkbox_theme,
        switch_theme = self.switch_theme,
        dialog_theme = self.dialog_theme,
        scrollbar_theme = self.scrollbar_theme,
        text_field_theme = self.text_field_theme,
        dropdown_theme = self.dropdown_theme,
        segmented_button_theme = self.segmented_button_theme
    }
    for key, value in pairs(options or {}) do
        if value == CLEAR and THEME_COMPONENT_FIELDS[key] then
            values[key] = nil
        else
            values[key] = value
        end
    end
    return ThemeData(values)
end

---@class material._ThemeOptions
---@field data  ThemeData
---@field child Widget?
---@field key   any?

---@class material.Theme: InheritedWidget
---@field data  ThemeData
---@field child Widget?
---@overload fun(options: _ThemeOptions): self
local Theme = std.class.new('Theme', InheritedWidget)
local ThemeClass = Theme --[[@as std.class]]

---@param options _ThemeOptions
function Theme:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Theme expects an options table'))
    end
    self.key = options.key
    self.data = options.data or ThemeData()
    self.child = options.child
    if not std.isinstance(self.data, ThemeData) then
        raise(std.TypeError('Theme.data must be a ThemeData'))
    end
end

---@param old_widget Theme
---@return boolean
function Theme:update_should_notify(old_widget)
    return self.data ~= old_widget.data
end

---@param context BuildContext
---@return Theme
function Theme.of(context)
    require_context(context, 'Theme')
    local value = context:depend_on_inherited_widget_of_exact_type(ThemeClass)
    if value == nil then
        raise(std.RuntimeError('no Theme ancestor was found'))
    end
    return value --[[@as Theme]]
end

---@param context BuildContext
---@return Theme?
function Theme.maybe_of(context)
    require_context(context, 'Theme')
    return context:depend_on_inherited_widget_of_exact_type(ThemeClass) --[[@as Theme?]]
end

M.ThemeData = ThemeData
M.Theme = Theme
M.SliderThemeData = SliderThemeData
M.ProgressIndicatorThemeData = ProgressIndicatorThemeData
M.TooltipThemeData = TooltipThemeData
M.DividerThemeData = DividerThemeData
M.CardThemeData = CardThemeData
M.BadgeThemeData = BadgeThemeData
M.ListTileThemeData = ListTileThemeData
M.CheckboxThemeData = CheckboxThemeData
M.SwitchThemeData = SwitchThemeData
M.DialogThemeData = DialogThemeData
M.ScrollbarThemeData = ScrollbarThemeData
M.TextFieldThemeData = TextFieldThemeData
M.DropdownThemeData = DropdownThemeData
M.SegmentedButtonThemeData = SegmentedButtonThemeData
M.CLEAR = CLEAR

return M
