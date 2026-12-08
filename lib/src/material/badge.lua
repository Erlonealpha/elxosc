---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local layout_constraints_mod = require 'src.layout.constraints'
local text_style_mod = require 'src.text.text_style'
local decorated_box_mod = require 'src.widgets.decorated_box'
local padding_mod = require 'src.widgets.padding'
local sized_box_mod = require 'src.widgets.sized_box'
local constraints_mod = require 'src.widgets.constraints'
local align_mod = require 'src.widgets.align'
local stack_mod = require 'src.widgets.stack'
local positioned_mod = require 'src.widgets.positioned'
local text_mod = require 'src.widgets.text'
local widget_mod = require 'src.widgets.framework'
local theme_mod = require 'src.material.theme'

local math = math
local tostring = tostring
local type = type

local raise = std.raise
local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local Constraints = layout_constraints_mod.Constraints
local TextStyle = text_style_mod.TextStyle
local Decoration = decorated_box_mod.Decoration
local DecoratedBox = decorated_box_mod.DecoratedBox
local Padding = padding_mod.Padding
local SizedBox = sized_box_mod.SizedBox
local ConstrainedBox = constraints_mod.ConstrainedBox
local Center = align_mod.Center
local Stack = stack_mod.Stack
local Positioned = positioned_mod.Positioned
local Text = text_mod.Text
local StatelessWidget = widget_mod.StatelessWidget
local Theme = theme_mod.Theme

local DEFAULT_BACKGROUND_COLOR = Color.rgba255(214, 72, 72)
local DEFAULT_TEXT_COLOR = Color.rgba255(255, 255, 255)
local DEFAULT_SMALL_SIZE = 8
local DEFAULT_LARGE_SIZE = 16
local DEFAULT_PADDING = EdgeInsets.symmetric(4, 0)

---@param value any
---@return boolean
local function is_finite_positive(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge and value > 0
end

---@param value any
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

---@class material._BadgeOptions
---@field child            Widget?
---@field label            string | Widget?
---@field count            number?
---@field is_label_visible boolean?
---@field background_color Color?
---@field text_color       Color?
---@field small_size       number?
---@field large_size       number?
---@field padding          EdgeInsets?
---@field text_style       TextStyle?
---@field offset_right     number?
---@field offset_top       number?
---@field key              any?

---@class material.Badge: StatelessWidget
---@field child            Widget?
---@field label            string | Widget?
---@field count            number?
---@field is_label_visible boolean
---@field background_color Color?
---@field text_color       Color?
---@field small_size       number?
---@field large_size       number?
---@field padding          EdgeInsets?
---@field text_style       TextStyle?
---@field offset_right     number
---@field offset_top       number
---@overload fun(options?: _BadgeOptions): self
local Badge = std.class.new('Badge', StatelessWidget)

---@param options _BadgeOptions?
function Badge:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('Badge expects an options table'))
    end
    self.key = options.key
    self.child = options.child
    self.label = options.label
    if options.count ~= nil and not is_finite(options.count) then
        raise(std.ValueError('Badge.count must be a finite number'))
    end
    if options.is_label_visible ~= nil and type(options.is_label_visible) ~= 'boolean' then
        raise(std.TypeError('Badge.is_label_visible must be a boolean'))
    end
    if options.background_color ~= nil and not dataclass.isinstance(options.background_color, Color) then
        raise(std.TypeError('Badge.background_color must be a Color'))
    end
    if options.text_color ~= nil and not dataclass.isinstance(options.text_color, Color) then
        raise(std.TypeError('Badge.text_color must be a Color'))
    end
    if options.small_size ~= nil and not is_finite_positive(options.small_size) then
        raise(std.ValueError('Badge.small_size must be a positive finite number'))
    end
    if options.large_size ~= nil and not is_finite_positive(options.large_size) then
        raise(std.ValueError('Badge.large_size must be a positive finite number'))
    end
    if options.padding ~= nil and not dataclass.isinstance(options.padding, EdgeInsets) then
        raise(std.TypeError('Badge.padding must be an EdgeInsets'))
    end
    if options.text_style ~= nil and not std.isinstance(options.text_style, TextStyle) then
        raise(std.TypeError('Badge.text_style must be a TextStyle'))
    end
    if options.offset_right ~= nil and not is_finite(options.offset_right) then
        raise(std.ValueError('Badge.offset_right must be a finite number'))
    end
    if options.offset_top ~= nil and not is_finite(options.offset_top) then
        raise(std.ValueError('Badge.offset_top must be a finite number'))
    end
    self.count = options.count
    self.is_label_visible = options.is_label_visible ~= false
    self.background_color = options.background_color
    self.text_color = options.text_color
    self.small_size = options.small_size
    self.large_size = options.large_size
    self.padding = options.padding
    self.text_style = options.text_style
    self.offset_right = options.offset_right or 0
    self.offset_top = options.offset_top or 0
end

---@param context BuildContext
---@return Widget
function Badge:build(context)
    if not self.is_label_visible then
        return self.child or SizedBox.shrink()
    end

    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local badge_theme = theme_data and theme_data.badge_theme or nil

    local background_color = self.background_color or (badge_theme and badge_theme.background_color)
        or DEFAULT_BACKGROUND_COLOR
    local text_color = self.text_color or (badge_theme and badge_theme.text_color) or DEFAULT_TEXT_COLOR
    local small_size = self.small_size or (badge_theme and badge_theme.small_size) or DEFAULT_SMALL_SIZE
    local large_size = self.large_size or (badge_theme and badge_theme.large_size) or DEFAULT_LARGE_SIZE
    local padding = self.padding or (badge_theme and badge_theme.padding) or DEFAULT_PADDING
    local base_text_style = self.text_style or (badge_theme and badge_theme.text_style)

    local badge_widget
    local label_value = self.label
    if label_value == nil and self.count ~= nil then
        label_value = self.count > 99 and '99+' or tostring(self.count)
    end

    if label_value == nil then
        badge_widget = SizedBox({
            width = small_size,
            height = small_size,
            child = DecoratedBox(nil, {
                decoration = Decoration({
                    color = background_color,
                    radius = small_size * 0.5
                })
            })
        })
    else
        local content
        if type(label_value) == 'string' then
            local style = base_text_style
                or TextStyle({
                    font_size = math.max(9, math.floor(large_size * 0.65)),
                    color = text_color,
                    bold = true,
                    max_lines = 1,
                    overflow = 'ellipsis'
                })
            content = Text(label_value, { style = style })
        else
            content = label_value
        end
        badge_widget = ConstrainedBox({
            constraints = Constraints(large_size, math.huge, large_size, math.huge),
            child = DecoratedBox(Padding(Center(content), { padding = padding }), {
                decoration = Decoration({
                    color = background_color,
                    radius = large_size * 0.5
                })
            })
        })
    end

    if self.child == nil then
        return badge_widget
    end

    return Stack({
        fit = 'loose',
        children = {
            self.child,
            Positioned({
                child = badge_widget,
                right = self.offset_right,
                top = self.offset_top
            })
        }
    })
end

---@class mod.src.material.badge
local M = {
    Badge = Badge
}

return M
