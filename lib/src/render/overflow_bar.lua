---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local render_object = require 'src.render.render_object'

local ipairs = ipairs
local math = math
local max = math.max
local huge = math.huge
local type = type

local raise = std.raise
local Offset = geometry.Offset
local Size = geometry.Size
local RenderObject = render_object.RenderObject

---@alias OverflowBarAlignment
--- | 'start'
--- | 'center'
--- | 'end'

local VALID_ALIGNMENTS = {
    start = true,
    center = true,
    ['end'] = true,
    space_between = true,
    space_around = true,
    space_evenly = true
}

local VALID_OVERFLOW_ALIGNMENTS = { start = true, center = true, ['end'] = true }

---@param value any
---@return boolean
local function is_finite_non_negative(value)
    return type(value) == 'number' and value == value and value ~= huge and value ~= -huge and value >= 0
end

---@class _RenderOverflowBarOptions
---@field spacing            number?
---@field overflow_spacing   number?
---@field alignment          MainAlignment?
---@field overflow_alignment OverflowBarAlignment?

---@class RenderOverflowBar: RenderObject
---@field spacing            number
---@field overflow_spacing   number
---@field alignment          MainAlignment
---@field overflow_alignment OverflowBarAlignment
---@field overflowed         boolean
---@overload fun(options?: _RenderOverflowBarOptions): self
local RenderOverflowBar = std.class.new('RenderOverflowBar', RenderObject)

---@param options _RenderOverflowBarOptions?
function RenderOverflowBar:__init(options)
    std.super(RenderOverflowBar, self, RenderObject).__init(self)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('RenderOverflowBar expects an options table'))
    end
    self.spacing = 0
    self.overflow_spacing = 0
    self.alignment = 'start'
    self.overflow_alignment = 'start'
    self.overflowed = false
    self:update_config(
        options.spacing or 0, options.overflow_spacing or 0, options.alignment or 'start',
        options.overflow_alignment or 'start'
    )
end

---@param spacing            number
---@param overflow_spacing   number
---@param alignment          MainAlignment
---@param overflow_alignment OverflowBarAlignment
function RenderOverflowBar:update_config(spacing, overflow_spacing, alignment, overflow_alignment)
    if not is_finite_non_negative(spacing) then
        raise(std.ValueError('OverflowBar.spacing must be a non-negative finite number'))
    end
    if not is_finite_non_negative(overflow_spacing) then
        raise(std.ValueError('OverflowBar.overflow_spacing must be a non-negative finite number'))
    end
    if not VALID_ALIGNMENTS[alignment] then
        raise(std.ValueError('OverflowBar.alignment must be a valid MainAlignment'))
    end
    if not VALID_OVERFLOW_ALIGNMENTS[overflow_alignment] then
        raise(std.ValueError('OverflowBar.overflow_alignment must be start, center or end'))
    end
    local changed = self.spacing ~= spacing or self.overflow_spacing ~= overflow_spacing
        or self.alignment ~= alignment or self.overflow_alignment ~= overflow_alignment
    self.spacing = spacing
    self.overflow_spacing = overflow_spacing
    self.alignment = alignment
    self.overflow_alignment = overflow_alignment
    if changed then
        self:mark_needs_layout()
    end
end

---@param constraints Constraints
function RenderOverflowBar:__perform_layout(constraints)
    local count = #self._children
    if count == 0 then
        self.overflowed = false
        self.size = constraints:constrain_size(Size(0, 0))
        return
    end

    local child_constraints = constraints:loosen()
    local sum_width = 0
    local max_width = 0
    local max_height = 0
    local sum_height = 0
    for _, child in ipairs(self._children) do
        child:layout(child_constraints, true)
        sum_width = sum_width + child.size.width
        max_width = max(max_width, child.size.width)
        max_height = max(max_height, child.size.height)
        sum_height = sum_height + child.size.height
    end

    local horizontal_width = sum_width + self.spacing * max(0, count - 1)
    if horizontal_width <= constraints.max_width then
        self.overflowed = false
        local desired_width = horizontal_width
        if self.alignment ~= 'start' and constraints.max_width < huge then
            desired_width = constraints.max_width
        end
        local bar_width = constraints:constrain_width(desired_width)
        local bar_height = constraints:constrain_height(max_height)
        self.size = Size(bar_width, bar_height)

        local free_space = max(0, bar_width - sum_width)
        local leading = 0
        local between = self.spacing
        if self.alignment == 'end' then
            leading = max(0, bar_width - horizontal_width)
        elseif self.alignment == 'center' then
            leading = max(0, bar_width - horizontal_width) * 0.5
        elseif self.alignment == 'space_between' then
            between = count > 1 and (free_space / (count - 1)) or 0
        elseif self.alignment == 'space_around' then
            between = free_space / count
            leading = between * 0.5
        elseif self.alignment == 'space_evenly' then
            between = free_space / (count + 1)
            leading = between
        end

        local cursor_x = leading
        for _, child in ipairs(self._children) do
            local child_y = (bar_height - child.size.height) * 0.5
            child.parent_data.offset = Offset(cursor_x, child_y)
            cursor_x = cursor_x + child.size.width + between
        end
        return
    end

    self.overflowed = true
    local desired_width = max_width
    if self.overflow_alignment ~= 'start' and constraints.max_width < huge then
        desired_width = constraints.max_width
    end
    local bar_width = constraints:constrain_width(desired_width)
    local total_height = sum_height + self.overflow_spacing * max(0, count - 1)
    local bar_height = constraints:constrain_height(total_height)
    self.size = Size(bar_width, bar_height)

    local cursor_y = 0
    for _, child in ipairs(self._children) do
        local child_x = 0
        if self.overflow_alignment == 'center' then
            child_x = (bar_width - child.size.width) * 0.5
        elseif self.overflow_alignment == 'end' then
            child_x = bar_width - child.size.width
        end
        child.parent_data.offset = Offset(child_x, cursor_y)
        cursor_y = cursor_y + child.size.height + self.overflow_spacing
    end
end

---@class mod.src.render.overflow_bar
local M = {
    RenderOverflowBar = RenderOverflowBar
}

return M
