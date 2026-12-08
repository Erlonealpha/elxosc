---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local layout_constraints_mod = require 'src.layout.constraints'
local text_style_mod = require 'src.text.text_style'
local align_mod = require 'src.widgets.align'
local ambient_mod = require 'src.widgets.ambient'
local constraints_mod = require 'src.widgets.constraints'
local decorated_box_mod = require 'src.widgets.decorated_box'
local flex_mod = require 'src.widgets.flex'
local gesture_mod = require 'src.widgets.gesture_detector'
local navigation_mod = require 'src.widgets.navigation'
local overflow_bar_mod = require 'src.widgets.overflow_bar'
local padding_mod = require 'src.widgets.padding'
local sized_box_mod = require 'src.widgets.sized_box'
local text_mod = require 'src.widgets.text'
local widget_mod = require 'src.widgets.framework'
local theme_mod = require 'src.material.theme'

local math = math
local type = type

local raise = std.raise
local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local Offset = geometry_mod.Offset
local Constraints = layout_constraints_mod.Constraints
local TextStyle = text_style_mod.TextStyle
local Center = align_mod.Center
local DefaultTextStyle = ambient_mod.DefaultTextStyle
local ConstrainedBox = constraints_mod.ConstrainedBox
local Decoration = decorated_box_mod.Decoration
local DecoratedBox = decorated_box_mod.DecoratedBox
local Column = flex_mod.Column
local GestureDetector = gesture_mod.GestureDetector
local NavigatorScope = navigation_mod.NavigatorScope
local NavigatorState = navigation_mod.NavigatorState
local PopupPage = navigation_mod.PopupPage
local OverflowBar = overflow_bar_mod.OverflowBar
local Padding = padding_mod.Padding
local SizedBox = sized_box_mod.SizedBox
local Text = text_mod.Text
local StatelessWidget = widget_mod.StatelessWidget
local Theme = theme_mod.Theme
local ThemeClass = Theme --[[@as std.class]]
local NavigatorScopeClass = NavigatorScope --[[@as std.class]]

local DEFAULT_BACKGROUND_COLOR = Color.rgba255(28, 35, 45, 246)
local DEFAULT_BORDER_COLOR = Color.rgba255(255, 255, 255, 36)
local DEFAULT_SHADOW_COLOR = Color.rgba255(0, 0, 0, 140)
local DEFAULT_BARRIER_COLOR = Color.rgba255(0, 0, 0, 128)
local DEFAULT_BORDER_RADIUS = 10
local DEFAULT_BORDER_WIDTH = 1
local DEFAULT_ELEVATION = 6
local DEFAULT_MAX_WIDTH = 420
local DEFAULT_INSET_PADDING = EdgeInsets.all(20)
local DEFAULT_CONTENT_PADDING = EdgeInsets.only({ left = 20, top = 14, right = 20, bottom = 16 })
local DEFAULT_ACTIONS_PADDING = EdgeInsets.only({ left = 16, top = 0, right = 16, bottom = 14 })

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

---@class material._DialogOptions
---@field child            Widget?
---@field background_color Color?
---@field border_color     Color?
---@field border_width     number?
---@field border_radius    number?
---@field elevation        number?
---@field inset_padding    EdgeInsets?
---@field max_width        number?
---@field key              any?

---@class material.Dialog: StatelessWidget
---@field child            Widget?
---@field background_color Color?
---@field border_color     Color?
---@field border_width     number?
---@field border_radius    number?
---@field elevation        number?
---@field inset_padding    EdgeInsets?
---@field max_width        number?
---@overload fun(options?: _DialogOptions): self
local Dialog = std.class.new('Dialog', StatelessWidget)

---@param options _DialogOptions?
function Dialog:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('Dialog expects an options table'))
    end
    if options.background_color ~= nil and not dataclass.isinstance(options.background_color, Color) then
        raise(std.TypeError('Dialog.background_color must be a Color'))
    end
    if options.border_color ~= nil and not dataclass.isinstance(options.border_color, Color) then
        raise(std.TypeError('Dialog.border_color must be a Color'))
    end
    if options.border_width ~= nil and not is_finite_non_negative(options.border_width) then
        raise(std.ValueError('Dialog.border_width must be a non-negative finite number'))
    end
    if options.border_radius ~= nil and not is_finite_non_negative(options.border_radius) then
        raise(std.ValueError('Dialog.border_radius must be a non-negative finite number'))
    end
    if options.elevation ~= nil and not is_finite_non_negative(options.elevation) then
        raise(std.ValueError('Dialog.elevation must be a non-negative finite number'))
    end
    if options.inset_padding ~= nil and not dataclass.isinstance(options.inset_padding, EdgeInsets) then
        raise(std.TypeError('Dialog.inset_padding must be an EdgeInsets'))
    end
    if options.max_width ~= nil and not is_finite_positive(options.max_width) then
        raise(std.ValueError('Dialog.max_width must be a positive finite number'))
    end
    self.key = options.key
    self.child = options.child
    self.background_color = options.background_color
    self.border_color = options.border_color
    self.border_width = options.border_width
    self.border_radius = options.border_radius
    self.elevation = options.elevation
    self.inset_padding = options.inset_padding
    self.max_width = options.max_width
end

---@param context BuildContext
---@return Widget
function Dialog:build(context)
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local dialog_theme = theme_data and theme_data.dialog_theme or nil

    local background_color = self.background_color or (dialog_theme and dialog_theme.background_color)
        or (theme_data and theme_data.surface_color) or DEFAULT_BACKGROUND_COLOR
    local border_color = self.border_color or (dialog_theme and dialog_theme.border_color) or DEFAULT_BORDER_COLOR
    local border_width = self.border_width
    if border_width == nil then
        border_width = dialog_theme and dialog_theme.border_width
    end
    if border_width == nil then
        border_width = DEFAULT_BORDER_WIDTH
    end
    local border_radius = self.border_radius
    if border_radius == nil then
        border_radius = dialog_theme and dialog_theme.border_radius
    end
    if border_radius == nil then
        border_radius = DEFAULT_BORDER_RADIUS
    end
    local elevation = self.elevation
    if elevation == nil then
        elevation = dialog_theme and dialog_theme.elevation
    end
    if elevation == nil then
        elevation = DEFAULT_ELEVATION
    end
    local inset_padding = self.inset_padding or (dialog_theme and dialog_theme.inset_padding) or DEFAULT_INSET_PADDING
    local max_width = self.max_width or (dialog_theme and dialog_theme.max_width) or DEFAULT_MAX_WIDTH

    local surface = GestureDetector(ConstrainedBox({
        constraints = Constraints(0, max_width, 0, math.huge),
        child = DecoratedBox(self.child or SizedBox.shrink(), {
            decoration = Decoration({
                color = background_color,
                radius = border_radius,
                border_width = border_width,
                border_color = border_width > 0 and border_color or nil,
                shadow_color = elevation > 0 and DEFAULT_SHADOW_COLOR or nil,
                shadow_offset = elevation > 0 and Offset(0, elevation) or nil
            })
        })
    }), {
        on_down = function ()
        end,
        on_up = function ()
        end
    })

    return Padding(Center(surface), { padding = inset_padding })
end

---@class material._AlertDialogOptions: material._DialogOptions
---@field title                    string | Widget?
---@field content                  string | Widget?
---@field actions                  Widget[]?
---@field content_padding          EdgeInsets?
---@field actions_padding          EdgeInsets?
---@field actions_spacing          number?
---@field actions_overflow_spacing number?
---@field actions_alignment        MainAlignment?
---@field title_text_style         TextStyle?
---@field content_text_style       TextStyle?

---@class material.AlertDialog: StatelessWidget
---@field title                    string | Widget?
---@field content                  string | Widget?
---@field actions                  Widget[]?
---@field background_color         Color?
---@field border_color             Color?
---@field border_width             number?
---@field border_radius            number?
---@field elevation                number?
---@field inset_padding            EdgeInsets?
---@field content_padding          EdgeInsets?
---@field actions_padding          EdgeInsets?
---@field max_width                number?
---@field actions_spacing          number
---@field actions_overflow_spacing number
---@field actions_alignment        MainAlignment
---@field title_text_style         TextStyle?
---@field content_text_style       TextStyle?
---@overload fun(options?: _AlertDialogOptions): self
local AlertDialog = std.class.new('AlertDialog', StatelessWidget)

---@param options _AlertDialogOptions?
function AlertDialog:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('AlertDialog expects an options table'))
    end
    if options.actions ~= nil and type(options.actions) ~= 'table' then
        raise(std.TypeError('AlertDialog.actions must be an array of Widgets'))
    end
    if options.content_padding ~= nil and not dataclass.isinstance(options.content_padding, EdgeInsets) then
        raise(std.TypeError('AlertDialog.content_padding must be an EdgeInsets'))
    end
    if options.actions_padding ~= nil and not dataclass.isinstance(options.actions_padding, EdgeInsets) then
        raise(std.TypeError('AlertDialog.actions_padding must be an EdgeInsets'))
    end
    if options.title_text_style ~= nil and not std.isinstance(options.title_text_style, TextStyle) then
        raise(std.TypeError('AlertDialog.title_text_style must be a TextStyle'))
    end
    if options.content_text_style ~= nil and not std.isinstance(options.content_text_style, TextStyle) then
        raise(std.TypeError('AlertDialog.content_text_style must be a TextStyle'))
    end
    self.key = options.key
    self.title = options.title
    self.content = options.content
    self.actions = options.actions
    self.background_color = options.background_color
    self.border_color = options.border_color
    self.border_width = options.border_width
    self.border_radius = options.border_radius
    self.elevation = options.elevation
    self.inset_padding = options.inset_padding
    self.content_padding = options.content_padding
    self.actions_padding = options.actions_padding
    self.max_width = options.max_width
    self.actions_spacing = options.actions_spacing or 8
    self.actions_overflow_spacing = options.actions_overflow_spacing or 8
    self.actions_alignment = options.actions_alignment or 'end'
    self.title_text_style = options.title_text_style
    self.content_text_style = options.content_text_style
end

---@param context BuildContext
---@return Widget
function AlertDialog:build(context)
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local dialog_theme = theme_data and theme_data.dialog_theme or nil
    local base_text = theme_data and theme_data.text_style or TextStyle({ font_size = 14 })

    local title_style = self.title_text_style or (dialog_theme and dialog_theme.title_text_style) or TextStyle({
            font_family = base_text.font_family,
            font_size = base_text.font_size + 3,
            color = base_text.color or Color.rgba255(245, 248, 252),
            bold = true
        })
    local content_style = self.content_text_style or (dialog_theme and dialog_theme.content_text_style) or TextStyle({
            font_family = base_text.font_family,
            font_size = base_text.font_size,
            color = base_text.color or Color.rgba255(216, 224, 236)
        })
    local content_padding = self.content_padding or (dialog_theme and dialog_theme.content_padding)
        or DEFAULT_CONTENT_PADDING
    local actions_padding = self.actions_padding or (dialog_theme and dialog_theme.actions_padding)
        or DEFAULT_ACTIONS_PADDING

    local sections = {}
    if self.title ~= nil then
        local title_widget = type(self.title) == 'string' and Text(self.title, { style = title_style })
            or DefaultTextStyle({ style = title_style, child = self.title })
        sections[#sections + 1] = Padding(title_widget, {
            padding = EdgeInsets.only({
                left = content_padding.left,
                top = content_padding.top,
                right = content_padding.right,
                bottom = self.content ~= nil and 0 or content_padding.bottom
            })
        })
    end

    if self.content ~= nil then
        local content_widget = type(self.content) == 'string' and Text(self.content, { style = content_style })
            or DefaultTextStyle({ style = content_style, child = self.content })
        sections[#sections + 1] = Padding(content_widget, {
            padding = EdgeInsets.only({
                left = content_padding.left,
                top = self.title ~= nil and 10 or content_padding.top,
                right = content_padding.right,
                bottom = content_padding.bottom
            })
        })
    end

    if self.actions ~= nil and #self.actions > 0 then
        sections[#sections + 1] = Padding(OverflowBar({
                children = self.actions,
                spacing = self.actions_spacing,
                overflow_spacing = self.actions_overflow_spacing,
                alignment = self.actions_alignment,
                overflow_alignment = 'end'
            }), { padding = actions_padding })
    end

    return Dialog({
        background_color = self.background_color,
        border_color = self.border_color,
        border_width = self.border_width,
        border_radius = self.border_radius,
        elevation = self.elevation,
        inset_padding = self.inset_padding,
        max_width = self.max_width,
        child = Column({
            children = sections,
            cross_alignment = 'stretch',
            main_axis_size = 'min'
        })
    })
end

---@class material._ShowDialogOptions
---@field key                 any?
---@field name                string?
---@field barrier_color       Color?
---@field barrier_dismissible boolean?
---@field on_result           fun(result: any)?
---@field builder             fun(context: BuildContext): Widget

---@param target  BuildContext | NavigatorState
---@param options _ShowDialogOptions
---@return PopupRoute
local function show_dialog(target, options)
    if type(options) ~= 'table' then
        raise(std.TypeError('show_dialog expects an options table'))
    end
    if options.on_result ~= nil and type(options.on_result) ~= 'function' then
        raise(std.TypeError('show_dialog.on_result must be a function or nil'))
    end
    local navigator
    local barrier_color = options.barrier_color
    if std.isinstance(target, NavigatorState) then
        navigator = target --[[@as NavigatorState]]
    else
        local context = target --[[@as BuildContext]]
        if context == nil or type(context.get_inherited_widget_of_exact_type) ~= 'function' then
            raise(std.TypeError('show_dialog expects a BuildContext or NavigatorState'))
        end
        local nav_scope = context:get_inherited_widget_of_exact_type(NavigatorScopeClass) --[[@as NavigatorScope?]]
        if nav_scope == nil then
            raise(std.RuntimeError('no Navigator ancestor was found'))
        end
        navigator = nav_scope.state
        if barrier_color == nil then
            local scope = context:get_inherited_widget_of_exact_type(ThemeClass) --[[@as Theme?]]
            local dialog_theme = scope and scope.data and scope.data.dialog_theme or nil
            barrier_color = dialog_theme and dialog_theme.barrier_color or nil
        end
    end
    local page = PopupPage({
        key = options.key or 'dialog',
        name = options.name,
        barrier_color = barrier_color or DEFAULT_BARRIER_COLOR,
        barrier_dismissible = options.barrier_dismissible,
        builder = options.builder
    })
    local route = navigator:push_popup(page)
    if options.on_result ~= nil then
        route.result:add_listener(options.on_result)
    end
    return route
end

---@class mod.src.material.dialog
local M = {
    Dialog = Dialog,
    AlertDialog = AlertDialog,
    show_dialog = show_dialog
}

return M
