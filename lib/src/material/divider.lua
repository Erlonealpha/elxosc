---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local paint_mod = require 'src.painting.paint'
local render_object_mod = require 'src.render.render_object'
local widget_mod = require 'src.widgets.framework'
local theme_mod = require 'src.material.theme'

local math = math
local type = type
local huge = math.huge

local raise = std.raise
local Color = color_mod.Color
local Size = geometry_mod.Size
local Rect = geometry_mod.Rect
local Paint = paint_mod.Paint
local Style = paint_mod.Style
local RenderObject = render_object_mod.RenderObject
local LeafRenderObjectWidget = widget_mod.LeafRenderObjectWidget
local Theme = theme_mod.Theme

local DEFAULT_SPACE = 16
local DEFAULT_THICKNESS = 1
local DEFAULT_COLOR = Color.rgba255(255, 255, 255, 42)

---@param value any
---@return boolean
local function is_finite_non_negative(value)
    return type(value) == 'number' and value == value and value ~= huge and value ~= -huge and value >= 0
end

---@param owner string
---@param name  string
---@param value any
---@return number?
local function optional_non_negative(owner, name, value)
    if value == nil then
        return nil
    end
    if not is_finite_non_negative(value) then
        raise(std.ValueError(owner .. '.' .. name .. ' must be a non-negative finite number'))
    end
    return value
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

---@class material._RenderDivider: RenderObject
---@field vertical   boolean
---@field space      number
---@field thickness  number
---@field indent     number
---@field end_indent number
---@field color      Color
---@overload fun(vertical: boolean, space: number, thickness: number, indent: number, end_indent: number, color: Color): self
local RenderDivider = std.class.new('material._RenderDivider', RenderObject)

---@param vertical   boolean
---@param space      number
---@param thickness  number
---@param indent     number
---@param end_indent number
---@param color      Color
function RenderDivider:__init(vertical, space, thickness, indent, end_indent, color)
    std.super(RenderDivider, self, RenderObject).__init(self)
    self.vertical = vertical
    self.space = space
    self.thickness = thickness
    self.indent = indent
    self.end_indent = end_indent
    self.color = color
end

---@param vertical   boolean
---@param space      number
---@param thickness  number
---@param indent     number
---@param end_indent number
---@param color      Color
function RenderDivider:update_config(vertical, space, thickness, indent, end_indent, color)
    local layout_changed = self.vertical ~= vertical or self.space ~= space
    local paint_changed = self.thickness ~= thickness or self.indent ~= indent
        or self.end_indent ~= end_indent or self.color ~= color
    self.vertical = vertical
    self.space = space
    self.thickness = thickness
    self.indent = indent
    self.end_indent = end_indent
    self.color = color
    if layout_changed then
        self:mark_needs_layout()
    elseif paint_changed then
        self:mark_needs_paint()
    end
end

---@param constraints Constraints
function RenderDivider:__perform_layout(constraints)
    if self.vertical then
        local height = constraints.max_height < huge and constraints.max_height or 0
        self.size = constraints:constrain_size(Size(self.space, height))
    else
        local width = constraints.max_width < huge and constraints.max_width or 0
        self.size = constraints:constrain_size(Size(width, self.space))
    end
end

---@param context PaintingContext
---@param offset  Offset
function RenderDivider:__paint(context, offset)
    if self.thickness <= 0 then
        return
    end
    if self.vertical then
        local span = self.size.height - self.indent - self.end_indent
        if span <= 0 then
            return
        end
        local line_x = offset.x + (self.size.width - self.thickness) * 0.5
        local line_y = offset.y + self.indent
        context.canvas:draw_rect(Rect.from_ltwh(line_x, line_y, self.thickness, span), Paint(self.color, Style.FILL))
    else
        local span = self.size.width - self.indent - self.end_indent
        if span <= 0 then
            return
        end
        local line_x = offset.x + self.indent
        local line_y = offset.y + (self.size.height - self.thickness) * 0.5
        context.canvas:draw_rect(Rect.from_ltwh(line_x, line_y, span, self.thickness), Paint(self.color, Style.FILL))
    end
end

---@param context    BuildContext?
---@param space      number?
---@param thickness  number?
---@param indent     number?
---@param end_indent number?
---@param color      Color?
---@return number, number, number, number, Color
local function resolve_divider_config(context, space, thickness, indent, end_indent, color)
    local scope = context and Theme.maybe_of(context) or nil
    local divider_theme = scope and scope.data and scope.data.divider_theme or nil
    local resolved_space = space
    if resolved_space == nil then
        resolved_space = divider_theme and divider_theme.space or DEFAULT_SPACE
    end
    local resolved_thickness = thickness
    if resolved_thickness == nil then
        resolved_thickness = divider_theme and divider_theme.thickness or DEFAULT_THICKNESS
    end
    local resolved_indent = indent
    if resolved_indent == nil then
        resolved_indent = divider_theme and divider_theme.indent or 0
    end
    local resolved_end_indent = end_indent
    if resolved_end_indent == nil then
        resolved_end_indent = divider_theme and divider_theme.end_indent or 0
    end
    local resolved_color = color
    if resolved_color == nil then
        resolved_color = divider_theme and divider_theme.color or DEFAULT_COLOR
    end
    return resolved_space, resolved_thickness, resolved_indent, resolved_end_indent, resolved_color
end

---@class material._DividerOptions
---@field height     number?
---@field thickness  number?
---@field indent     number?
---@field end_indent number?
---@field color      Color?
---@field key        any?

---@class material.Divider: LeafRenderObjectWidget
---@field height     number?
---@field thickness  number?
---@field indent     number?
---@field end_indent number?
---@field color      Color?
---@overload fun(options?: _DividerOptions): self
local Divider = std.class.new('Divider', LeafRenderObjectWidget)

---@param options _DividerOptions?
function Divider:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('Divider expects an options table'))
    end
    self.key = options.key
    self.height = optional_non_negative('Divider', 'height', options.height)
    self.thickness = optional_non_negative('Divider', 'thickness', options.thickness)
    self.indent = optional_non_negative('Divider', 'indent', options.indent)
    self.end_indent = optional_non_negative('Divider', 'end_indent', options.end_indent)
    self.color = optional_color('Divider', 'color', options.color)
end

---@param context BuildContext?
---@return material._RenderDivider
function Divider:create_render_object(context)
    local space, thickness, indent, end_indent, color = resolve_divider_config(
        context, self.height, self.thickness, self.indent, self.end_indent, self.color
    )
    return RenderDivider(false, space, thickness, indent, end_indent, color)
end

---@param render_object material._RenderDivider
---@param context       BuildContext?
function Divider:update_render_object(render_object, context)
    local space, thickness, indent, end_indent, color = resolve_divider_config(
        context, self.height, self.thickness, self.indent, self.end_indent, self.color
    )
    render_object:update_config(false, space, thickness, indent, end_indent, color)
end

---@class material._VerticalDividerOptions
---@field width      number?
---@field thickness  number?
---@field indent     number?
---@field end_indent number?
---@field color      Color?
---@field key        any?

---@class material.VerticalDivider: LeafRenderObjectWidget
---@field width      number?
---@field thickness  number?
---@field indent     number?
---@field end_indent number?
---@field color      Color?
---@overload fun(options?: _VerticalDividerOptions): self
local VerticalDivider = std.class.new('VerticalDivider', LeafRenderObjectWidget)

---@param options _VerticalDividerOptions?
function VerticalDivider:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('VerticalDivider expects an options table'))
    end
    self.key = options.key
    self.width = optional_non_negative('VerticalDivider', 'width', options.width)
    self.thickness = optional_non_negative('VerticalDivider', 'thickness', options.thickness)
    self.indent = optional_non_negative('VerticalDivider', 'indent', options.indent)
    self.end_indent = optional_non_negative('VerticalDivider', 'end_indent', options.end_indent)
    self.color = optional_color('VerticalDivider', 'color', options.color)
end

---@param context BuildContext?
---@return material._RenderDivider
function VerticalDivider:create_render_object(context)
    local space, thickness, indent, end_indent, color = resolve_divider_config(
        context, self.width, self.thickness, self.indent, self.end_indent, self.color
    )
    return RenderDivider(true, space, thickness, indent, end_indent, color)
end

---@param render_object material._RenderDivider
---@param context       BuildContext?
function VerticalDivider:update_render_object(render_object, context)
    local space, thickness, indent, end_indent, color = resolve_divider_config(
        context, self.width, self.thickness, self.indent, self.end_indent, self.color
    )
    render_object:update_config(true, space, thickness, indent, end_indent, color)
end

---@class mod.src.material.divider
local M = {
    Divider = Divider,
    VerticalDivider = VerticalDivider
}

return M
