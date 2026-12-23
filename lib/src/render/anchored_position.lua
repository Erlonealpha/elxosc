-- Single-child render object that positions an overlay child relative to an
-- anchor rectangle in parent coordinates with optional auto-flip and clamping.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local render_object = require 'src.render.render_object'

local math = math
local type = type

local max = math.max
local min = math.min
local huge = math.huge
local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Constraints = constraints_mod.Constraints
local RenderObject = render_object.RenderObject
local raise = std.raise

---@class mod.src.render.anchored_position
local M = {}

---@alias PopoverDirection
--- | 'top'
--- | 'bottom'
--- | 'left'
--- | 'right'

---@alias PopoverAlignment
--- | 'start'
--- | 'center'
--- | 'end'

local VALID_DIRECTIONS = { top = true, bottom = true, left = true, right = true }
local VALID_ALIGNMENTS = { start = true, center = true, ['end'] = true }

---@param value number
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= huge and value ~= -huge
end

---@param value any
---@param name  string
---@return number
local function non_negative(value, name)
    if not is_finite(value) or value < 0 then
        raise(std.ValueError('RenderAnchoredPosition.' .. name .. ' must be a finite non-negative number'))
    end
    return value
end

---@param value any
---@return PopoverDirection
local function validate_direction(value)
    if type(value) ~= 'string' or not VALID_DIRECTIONS[value] then
        raise(std.ValueError('RenderAnchoredPosition.direction must be top, bottom, left or right'))
    end
    return value --[[@as PopoverDirection]]
end

---@param value any
---@return PopoverAlignment
local function validate_alignment(value)
    if type(value) ~= 'string' or not VALID_ALIGNMENTS[value] then
        raise(std.ValueError('RenderAnchoredPosition.alignment must be start, center or end'))
    end
    return value --[[@as PopoverAlignment]]
end

---@param value any
---@return Rect
local function validate_rect(value)
    if not dataclass.isinstance(value, Rect) then
        raise(std.TypeError('RenderAnchoredPosition.anchor_rect must be a Rect'))
    end
    return value --[[@as Rect]]
end

---@param value number
---@param low   number
---@param high  number
---@return number
local function clamp_number(value, low, high)
    if high < low then
        return low
    end
    return max(low, min(high, value))
end

---@param direction PopoverDirection
---@return PopoverDirection
local function opposite_direction(direction)
    if direction == 'top' then
        return 'bottom'
    elseif direction == 'bottom' then
        return 'top'
    elseif direction == 'left' then
        return 'right'
    end
    return 'left'
end

---@class _RenderAnchoredPositionOptions
---@field anchor_rect            Rect
---@field direction?             PopoverDirection
---@field alignment?             PopoverAlignment
---@field gap?                   number
---@field margin?                number
---@field flip?                  boolean
---@field clamp?                 boolean
---@field on_resolved_direction? fun(direction: PopoverDirection)

---@class RenderAnchoredPosition: RenderObject
---@field anchor_rect           Rect
---@field direction             PopoverDirection
---@field alignment             PopoverAlignment
---@field gap                   number
---@field margin                number
---@field flip                  boolean
---@field clamp                 boolean
---@field resolved_direction    PopoverDirection
---@field on_resolved_direction (fun(direction: PopoverDirection))?
---@overload fun(child: RenderObject?, options: _RenderAnchoredPositionOptions): self
local RenderAnchoredPosition = std.class.new('RenderAnchoredPosition', RenderObject)

---@param child   RenderObject?
---@param options _RenderAnchoredPositionOptions
function RenderAnchoredPosition:__init(child, options)
    RenderObject.__init(self)
    if type(options) ~= 'table' then
        raise(std.TypeError('RenderAnchoredPosition expects an options table'))
    end
    self.anchor_rect = validate_rect(options.anchor_rect)
    self.direction = validate_direction(options.direction or 'bottom')
    self.alignment = validate_alignment(options.alignment or 'center')
    self.gap = non_negative(options.gap == nil and 6 or options.gap, 'gap')
    self.margin = non_negative(options.margin == nil and 8 or options.margin, 'margin')
    self.flip = options.flip ~= false
    self.clamp = options.clamp ~= false
    self.resolved_direction = self.direction
    self.on_resolved_direction = options.on_resolved_direction
    if self.on_resolved_direction ~= nil and type(self.on_resolved_direction) ~= 'function' then
        raise(std.TypeError('RenderAnchoredPosition.on_resolved_direction must be a function'))
    end
    if child then
        self:adopt_child(child)
    end
end

---@param options _RenderAnchoredPositionOptions
function RenderAnchoredPosition:update_options(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('RenderAnchoredPosition expects an options table'))
    end
    local anchor_rect = validate_rect(options.anchor_rect)
    local direction = validate_direction(options.direction or 'bottom')
    local alignment = validate_alignment(options.alignment or 'center')
    local gap = non_negative(options.gap == nil and 6 or options.gap, 'gap')
    local margin = non_negative(options.margin == nil and 8 or options.margin, 'margin')
    local flip = options.flip ~= false
    local clamp = options.clamp ~= false
    local on_resolved_direction = options.on_resolved_direction
    if on_resolved_direction ~= nil and type(on_resolved_direction) ~= 'function' then
        raise(std.TypeError('RenderAnchoredPosition.on_resolved_direction must be a function'))
    end

    local changed = self.anchor_rect ~= anchor_rect or self.direction ~= direction
        or self.alignment ~= alignment or self.gap ~= gap
        or self.margin ~= margin or self.flip ~= flip
        or self.clamp ~= clamp

    self.anchor_rect = anchor_rect
    self.direction = direction
    self.alignment = alignment
    self.gap = gap
    self.margin = margin
    self.flip = flip
    self.clamp = clamp
    self.on_resolved_direction = on_resolved_direction

    if changed then
        self:mark_needs_layout()
    end
end

---@param constraints Constraints
function RenderAnchoredPosition:__perform_layout(constraints)
    local viewport_w = constraints:has_bounded_width() and constraints.max_width or 0
    local viewport_h = constraints:has_bounded_height() and constraints.max_height or 0
    self.size = constraints:constrain_size(Size(viewport_w, viewport_h))

    local child = self._children[1]
    if child == nil then
        return
    end

    local rect = self.anchor_rect
    local margin = self.margin
    local gap = self.gap
    local max_w = max(0, self.size.width - margin * 2)
    local max_h = max(0, self.size.height - margin * 2)
    local dir = self.direction

    if dir == 'top' or dir == 'bottom' then
        local space_top = max(0, rect.top - margin - gap)
        local space_bottom = max(0, self.size.height - margin - rect.bottom - gap)
        local preferred_space = dir == 'top' and space_top or space_bottom
        local opposite_space = dir == 'top' and space_bottom or space_top
        local measure_h = self.flip and max(preferred_space, opposite_space) or preferred_space
        measure_h = min(max_h, max(0, measure_h))
        child:layout(Constraints(0, max_w, 0, measure_h), true)
        local resolved = dir
        if child.size.height > preferred_space and self.flip and opposite_space > preferred_space then
            resolved = opposite_direction(dir)
            if child.size.height > opposite_space then
                child:layout(Constraints(0, max_w, 0, min(max_h, opposite_space)), true)
            end
        elseif child.size.height > preferred_space and not self.flip then
            child:layout(Constraints(0, max_w, 0, min(max_h, preferred_space)), true)
        end
        self.resolved_direction = resolved
        local y = resolved == 'top' and (rect.top - gap - child.size.height) or (rect.bottom + gap)
        local x
        if self.alignment == 'start' then
            x = rect.left
        elseif self.alignment == 'end' then
            x = rect.right - child.size.width
        else
            x = rect.left + (rect:width() - child.size.width) * 0.5
        end
        if self.clamp then
            x = clamp_number(x, margin, self.size.width - margin - child.size.width)
            y = clamp_number(y, margin, self.size.height - margin - child.size.height)
        end
        child.parent_data.offset = Offset(x, y)
    else
        local space_left = max(0, rect.left - margin - gap)
        local space_right = max(0, self.size.width - margin - rect.right - gap)
        local preferred_space = dir == 'left' and space_left or space_right
        local opposite_space = dir == 'left' and space_right or space_left
        local measure_w = self.flip and max(preferred_space, opposite_space) or preferred_space
        measure_w = min(max_w, max(0, measure_w))
        child:layout(Constraints(0, measure_w, 0, max_h), true)
        local resolved = dir
        if child.size.width > preferred_space and self.flip and opposite_space > preferred_space then
            resolved = opposite_direction(dir)
            if child.size.width > opposite_space then
                child:layout(Constraints(0, min(max_w, opposite_space), 0, max_h), true)
            end
        elseif child.size.width > preferred_space and not self.flip then
            child:layout(Constraints(0, min(max_w, preferred_space), 0, max_h), true)
        end
        self.resolved_direction = resolved
        local x = resolved == 'left' and (rect.left - gap - child.size.width) or (rect.right + gap)
        local y
        if self.alignment == 'start' then
            y = rect.top
        elseif self.alignment == 'end' then
            y = rect.bottom - child.size.height
        else
            y = rect.top + (rect:height() - child.size.height) * 0.5
        end
        if self.clamp then
            x = clamp_number(x, margin, self.size.width - margin - child.size.width)
            y = clamp_number(y, margin, self.size.height - margin - child.size.height)
        end
        child.parent_data.offset = Offset(x, y)
    end

    if self.on_resolved_direction then
        self.on_resolved_direction(self.resolved_direction)
    end
end

---@param position Offset
---@return RenderObject?
function RenderAnchoredPosition:hit_test(position)
    if not self:__hit_test_bounds(position) then
        return nil
    end
    local child = self._children[1]
    if child == nil then
        return nil
    end
    local local_pos = position
    if child.parent_data and child.parent_data.offset then
        local_pos = (position - child.parent_data.offset) --[[@as Offset]]
    end
    return child:hit_test(local_pos)
end

---@param point Offset
---@param out   { node: RenderObject, point: Offset } []?
---@return { node: RenderObject, point: Offset } []
function RenderAnchoredPosition:pointer_path(point, out)
    out = out or {}
    if not self:__hit_test_bounds(point) then
        return out
    end
    local child = self._children[1]
    if child == nil then
        return out
    end
    local child_point = point
    if child.parent_data and child.parent_data.offset then
        child_point = (point - child.parent_data.offset) --[[@as Offset]]
    end
    if child:__hit_test_bounds(child_point) then
        child:pointer_path(child_point, out)
    end
    return out
end

M.RenderAnchoredPosition = RenderAnchoredPosition

return M
