---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local decorated_box_mod = require 'src.widgets.decorated_box'
local padding_mod = require 'src.widgets.padding'
local sized_box_mod = require 'src.widgets.sized_box'
local widget_mod = require 'src.widgets.framework'
local theme_mod = require 'src.material.theme'

local math = math
local type = type

local raise = std.raise
local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local Offset = geometry_mod.Offset
local Decoration = decorated_box_mod.Decoration
local DecoratedBox = decorated_box_mod.DecoratedBox
local Padding = padding_mod.Padding
local SizedBox = sized_box_mod.SizedBox
local StatelessWidget = widget_mod.StatelessWidget
local Theme = theme_mod.Theme

local DEFAULT_COLOR = Color.rgba255(32, 40, 50, 238) -- #202832EE
local DEFAULT_BORDER_COLOR = Color.rgba255(255, 255, 255, 28) -- #FFFFFF1C
local DEFAULT_SHADOW_COLOR = Color.rgba255(0, 0, 0, 96) -- #00000060
local DEFAULT_BORDER_RADIUS = 8
local DEFAULT_BORDER_WIDTH = 1
local DEFAULT_ELEVATION = 1
local DEFAULT_MARGIN = EdgeInsets.all(4)
local DEFAULT_PADDING = EdgeInsets.all(12)

---@param value any
---@return boolean
local function is_finite_non_negative(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge and value >= 0
end

---@class material._CardOptions
---@field child         Widget?
---@field color         Color?
---@field border_color  Color?
---@field border_width  number?
---@field border_radius number?
---@field elevation     number?
---@field margin        EdgeInsets?
---@field padding       EdgeInsets?
---@field key           any?

---@class material.Card: StatelessWidget
---@field child         Widget?
---@field color         Color?
---@field border_color  Color?
---@field border_width  number?
---@field border_radius number?
---@field elevation     number?
---@field margin        EdgeInsets?
---@field padding       EdgeInsets?
---@overload fun(options?: _CardOptions): self
local Card = std.class.new('Card', StatelessWidget)

---@param options _CardOptions?
function Card:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('Card expects an options table'))
    end
    self.key = options.key
    self.child = options.child
    if options.color ~= nil and not dataclass.isinstance(options.color, Color) then
        raise(std.TypeError('Card.color must be a Color'))
    end
    if options.border_color ~= nil and not dataclass.isinstance(options.border_color, Color) then
        raise(std.TypeError('Card.border_color must be a Color'))
    end
    if options.border_width ~= nil and not is_finite_non_negative(options.border_width) then
        raise(std.ValueError('Card.border_width must be a non-negative finite number'))
    end
    if options.border_radius ~= nil and not is_finite_non_negative(options.border_radius) then
        raise(std.ValueError('Card.border_radius must be a non-negative finite number'))
    end
    if options.elevation ~= nil and not is_finite_non_negative(options.elevation) then
        raise(std.ValueError('Card.elevation must be a non-negative finite number'))
    end
    if options.margin ~= nil and not dataclass.isinstance(options.margin, EdgeInsets) then
        raise(std.TypeError('Card.margin must be an EdgeInsets'))
    end
    if options.padding ~= nil and not dataclass.isinstance(options.padding, EdgeInsets) then
        raise(std.TypeError('Card.padding must be an EdgeInsets'))
    end
    self.color = options.color
    self.border_color = options.border_color
    self.border_width = options.border_width
    self.border_radius = options.border_radius
    self.elevation = options.elevation
    self.margin = options.margin
    self.padding = options.padding
end

---@param context BuildContext
---@return Widget
function Card:build(context)
    local scope = Theme.maybe_of(context)
    local theme_data = scope and scope.data or nil
    local card_theme = theme_data and theme_data.card_theme or nil

    local color = self.color or (card_theme and card_theme.color)
        or (theme_data and theme_data.surface_color) or DEFAULT_COLOR
    local border_color = self.border_color or (card_theme and card_theme.border_color) or DEFAULT_BORDER_COLOR
    local border_width = self.border_width
    if border_width == nil then
        border_width = card_theme and card_theme.border_width
    end
    if border_width == nil then
        border_width = DEFAULT_BORDER_WIDTH
    end
    local border_radius = self.border_radius
    if border_radius == nil then
        border_radius = card_theme and card_theme.border_radius
    end
    if border_radius == nil then
        border_radius = DEFAULT_BORDER_RADIUS
    end
    local elevation = self.elevation
    if elevation == nil then
        elevation = card_theme and card_theme.elevation
    end
    if elevation == nil then
        elevation = DEFAULT_ELEVATION
    end
    local margin = self.margin or (card_theme and card_theme.margin) or DEFAULT_MARGIN
    local padding = self.padding or (card_theme and card_theme.padding) or DEFAULT_PADDING

    local inner = self.child or SizedBox.shrink()
    if padding.left > 0 or padding.right > 0 or padding.top > 0 or padding.bottom > 0 then
        inner = Padding(inner, { padding = padding })
    end

    local surface = DecoratedBox(inner, {
        decoration = Decoration({
            color = color,
            radius = border_radius,
            border_width = border_width,
            border_color = border_width > 0 and border_color or nil,
            shadow_color = elevation > 0 and DEFAULT_SHADOW_COLOR or nil,
            shadow_offset = elevation > 0 and Offset(0, elevation) or nil
        })
    })

    if margin.left > 0 or margin.right > 0 or margin.top > 0 or margin.bottom > 0 then
        return Padding(surface, { padding = margin })
    end
    return surface
end

---@class mod.src.material.card
local M = {
    Card = Card
}

return M
