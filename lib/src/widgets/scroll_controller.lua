-- Scroll metrics, position state, and controller (zero Material, zero mp).

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'

local ipairs = ipairs
local math = math
local type = type
local max = math.max
local min = math.min
local huge = math.huge
local raise = std.raise

---@class mod.src.widgets.scroll_controller
local M = {}

---@alias ScrollAxis 'vertical' | 'horizontal'
---@alias ScrollPositionListener fun(position: ScrollPosition)
---@alias ScrollControllerListener fun(controller: ScrollController)
---@alias ScrollIndexOffsetResolver fun(index: integer, alignment: number?): number?

---@param value any
---@param name  string
---@return number
local function require_finite(value, name)
    if type(value) ~= 'number' or value ~= value or value == huge or value == -huge then
        raise(std.ValueError(name .. ' must be a finite number'))
    end
    return value
end

---@param axis any
---@return ScrollAxis
local function normalize_axis(axis)
    if axis == nil then
        return 'vertical'
    end
    if axis ~= 'vertical' and axis ~= 'horizontal' then
        raise(std.ValueError("scroll axis must be 'vertical' or 'horizontal'"))
    end
    return axis
end

---@class _ScrollMetricsOptions
---@field pixels             number?
---@field min_scroll_extent  number?
---@field max_scroll_extent  number?
---@field viewport_dimension number?
---@field content_dimension  number?
---@field axis               ScrollAxis?

---@class ScrollMetrics: std.object
---@field pixels             number
---@field min_scroll_extent  number
---@field max_scroll_extent  number
---@field viewport_dimension number
---@field content_dimension  number
---@field axis               ScrollAxis
---@overload fun(options?: _ScrollMetricsOptions): self
local ScrollMetrics = std.class.new('ScrollMetrics')

---@param options _ScrollMetricsOptions?
function ScrollMetrics:__init(options)
    options = options or {}
    self.pixels = require_finite(options.pixels or 0, 'ScrollMetrics.pixels')
    self.min_scroll_extent = require_finite(options.min_scroll_extent or 0, 'ScrollMetrics.min_scroll_extent')
    self.max_scroll_extent = max(
        self.min_scroll_extent, require_finite(options.max_scroll_extent or 0, 'ScrollMetrics.max_scroll_extent')
    )
    self.viewport_dimension = max(
        0, require_finite(options.viewport_dimension or 0, 'ScrollMetrics.viewport_dimension')
    )
    self.content_dimension = max(0, require_finite(options.content_dimension or 0, 'ScrollMetrics.content_dimension'))
    self.axis = normalize_axis(options.axis)
end

---@return number
function ScrollMetrics:extent_before()
    return max(0, self.pixels - self.min_scroll_extent)
end

---@return number
function ScrollMetrics:extent_inside()
    return self.viewport_dimension
end

---@return number
function ScrollMetrics:extent_after()
    return max(0, self.max_scroll_extent - self.pixels)
end

---@return boolean
function ScrollMetrics:out_of_range()
    return self.pixels < self.min_scroll_extent or self.pixels > self.max_scroll_extent
end

---@return boolean
function ScrollMetrics:at_edge()
    return self.pixels <= self.min_scroll_extent or self.pixels >= self.max_scroll_extent
end

---@return boolean
function ScrollMetrics:can_scroll()
    return self.max_scroll_extent > self.min_scroll_extent
end

---@class _ScrollAnimateOptions
---@field duration number?

---@class _ScrollPositionOptions
---@field axis           ScrollAxis?
---@field initial_pixels number?

---@class ScrollPosition: std.object
---@field axis                      ScrollAxis
---@field pixels                    number
---@field min_scroll_extent         number
---@field max_scroll_extent         number
---@field viewport_dimension        number
---@field content_dimension         number
---@field private _listeners        ScrollPositionListener[]
---@field private _has_dimensions   boolean
---@field private _animate_handler  (fun(target: number, duration: number))?
---@field private _cancel_animation (fun())?
---@field private _disposed         boolean
---@overload fun(options?: _ScrollPositionOptions): self
local ScrollPosition = std.class.new('ScrollPosition')

---@param options _ScrollPositionOptions?
function ScrollPosition:__init(options)
    options = options or {}
    self.axis = normalize_axis(options.axis)
    self.min_scroll_extent = 0
    self.max_scroll_extent = 0
    self.viewport_dimension = 0
    self.content_dimension = 0
    self.pixels = max(0, require_finite(options.initial_pixels or 0, 'ScrollPosition.initial_pixels'))
    self._listeners = {}
    self._has_dimensions = false
    self._animate_handler = nil
    self._cancel_animation = nil
    self._disposed = false
end

---@return boolean
function ScrollPosition:has_dimensions()
    return self._has_dimensions
end

---@param animate_handler  fun(target: number, duration: number) )?
---@param cancel_animation fun()                                 )?
function ScrollPosition:set_animation_driver(animate_handler, cancel_animation)
    self._animate_handler = animate_handler
    self._cancel_animation = cancel_animation
end

---@param value number
---@return number
function ScrollPosition:clamp_pixels(value)
    local finite = require_finite(value, 'ScrollPosition.pixels')
    if not self._has_dimensions then
        return max(self.min_scroll_extent, finite)
    end
    return max(self.min_scroll_extent, min(self.max_scroll_extent, finite))
end

function ScrollPosition:_notify()
    if self._disposed or #self._listeners == 0 then
        return
    end
    local snapshot = {}
    for index, listener in ipairs(self._listeners) do
        snapshot[index] = listener
    end
    for _, listener in ipairs(snapshot) do
        listener(self)
    end
end

---@param viewport_dimension number
---@param content_dimension  number
---@return boolean changed
function ScrollPosition:apply_viewport_dimensions(viewport_dimension, content_dimension)
    local next_viewport = max(0, require_finite(viewport_dimension, 'viewport_dimension'))
    local next_content = max(0, require_finite(content_dimension, 'content_dimension'))
    local next_max = max(0, next_content - next_viewport)
    local next_pixels = max(self.min_scroll_extent, min(next_max, self.pixels))

    local changed = not self._has_dimensions or self.viewport_dimension ~= next_viewport
        or self.content_dimension ~= next_content or self.max_scroll_extent ~= next_max
        or self.pixels ~= next_pixels

    self._has_dimensions = true
    self.viewport_dimension = next_viewport
    self.content_dimension = next_content
    self.max_scroll_extent = next_max
    self.pixels = next_pixels
    if changed then
        self:_notify()
    end
    return changed
end

---@param value number
---@return number applied_delta
function ScrollPosition:set_pixels(value)
    local clamped = self:clamp_pixels(value)
    local delta = clamped - self.pixels
    if delta == 0 then
        return 0
    end
    self.pixels = clamped
    self:_notify()
    return delta
end

---@param value number
---@return number applied_delta
function ScrollPosition:jump_to(value)
    if self._cancel_animation then
        self._cancel_animation()
    end
    return self:set_pixels(value)
end

---@param value   number
---@param options _ScrollAnimateOptions?
function ScrollPosition:animate_to(value, options)
    local target = self:clamp_pixels(value)
    local duration = options and options.duration or 0.16
    if duration <= 0 or self._animate_handler == nil then
        self:jump_to(target)
        return
    end
    self._animate_handler(target, duration)
end

---@return ScrollMetrics
function ScrollPosition:metrics()
    return ScrollMetrics({
        pixels = self.pixels,
        min_scroll_extent = self.min_scroll_extent,
        max_scroll_extent = self.max_scroll_extent,
        viewport_dimension = self.viewport_dimension,
        content_dimension = self.content_dimension,
        axis = self.axis
    })
end

---@param listener fun(position: ScrollPosition)
---@return fun()
function ScrollPosition:add_listener(listener)
    if type(listener) ~= 'function' then
        raise(std.TypeError('ScrollPosition:add_listener expects a function'))
    end
    for _, existing in ipairs(self._listeners) do
        if existing == listener then
            return function ()
                self:remove_listener(listener)
            end
        end
    end
    self._listeners[#self._listeners + 1] = listener
    return function ()
        self:remove_listener(listener)
    end
end

---@param listener fun(position: ScrollPosition)
function ScrollPosition:remove_listener(listener)
    for index, existing in ipairs(self._listeners) do
        if existing == listener then
            table.remove(self._listeners, index)
            return
        end
    end
end

function ScrollPosition:dispose()
    if self._cancel_animation then
        self._cancel_animation()
    end
    self._disposed = true
    self._listeners = {}
    self._animate_handler = nil
    self._cancel_animation = nil
end

---@class _ScrollControllerOptions
---@field initial_scroll_offset number?

---@class ScrollController: std.object
---@field initial_scroll_offset   number
---@field private _positions      ScrollPosition[]
---@field private _position_cbs   table<ScrollPosition, fun()>
---@field private _listeners      ScrollControllerListener[]
---@field private _index_resolver ScrollIndexOffsetResolver?
---@field private _disposed       boolean
---@overload fun(options?: _ScrollControllerOptions): self
local ScrollController = std.class.new('ScrollController')

---@param options _ScrollControllerOptions?
function ScrollController:__init(options)
    options = options or {}
    self.initial_scroll_offset = max(
        0, require_finite(options.initial_scroll_offset or 0, 'ScrollController.initial_scroll_offset')
    )
    self._positions = {}
    self._position_cbs = {}
    self._listeners = {}
    self._index_resolver = nil
    self._disposed = false
end

---@param resolver ScrollIndexOffsetResolver?
function ScrollController:set_index_resolver(resolver)
    self._index_resolver = resolver
end

---@param index     integer
---@param alignment number? 0 = leading edge, 0.5 = center, 1 = trailing edge
---@return boolean
function ScrollController:jump_to_index(index, alignment)
    if self._index_resolver == nil then
        return false
    end
    local target = self._index_resolver(index, alignment)
    if target == nil then
        return false
    end
    self:jump_to(target)
    return true
end

---@param index     integer
---@param alignment number?
---@param options   _ScrollAnimateOptions?
---@return boolean
function ScrollController:animate_to_index(index, alignment, options)
    if self._index_resolver == nil then
        return false
    end
    local target = self._index_resolver(index, alignment)
    if target == nil then
        return false
    end
    self:animate_to(target, options)
    return true
end

function ScrollController:_notify()
    if self._disposed or #self._listeners == 0 then
        return
    end
    local snapshot = {}
    for index, listener in ipairs(self._listeners) do
        snapshot[index] = listener
    end
    for _, listener in ipairs(snapshot) do
        listener(self)
    end
end

---@param position ScrollPosition
function ScrollController:attach(position)
    if not std.isinstance(position, ScrollPosition) then
        raise(std.TypeError('ScrollController:attach expects a ScrollPosition'))
    end
    if self._position_cbs[position] ~= nil then
        return
    end
    self._positions[#self._positions + 1] = position
    self._position_cbs[position] = position:add_listener(function ()
        self:_notify()
    end)
end

---@param position ScrollPosition
function ScrollController:detach(position)
    local unsub = self._position_cbs[position]
    if unsub ~= nil then
        unsub()
        self._position_cbs[position] = nil
    end
    for index, current in ipairs(self._positions) do
        if current == position then
            table.remove(self._positions, index)
            return
        end
    end
end

---@return boolean
function ScrollController:has_clients()
    return #self._positions > 0
end

---@return ScrollPosition?
function ScrollController:maybe_position()
    return self._positions[1]
end

---@return ScrollPosition
function ScrollController:position()
    if #self._positions == 0 then
        raise(std.RuntimeError('ScrollController is not attached to any ScrollPosition'))
    end
    if #self._positions > 1 then
        raise(std.RuntimeError('ScrollController is attached to multiple ScrollPositions'))
    end
    return self._positions[1] --[[@as ScrollPosition]]
end

---@return number
function ScrollController:offset()
    local active = self._positions[1]
    return active and active.pixels or self.initial_scroll_offset
end

---@return number
function ScrollController:max_scroll_extent()
    local active = self._positions[1]
    return active and active.max_scroll_extent or 0
end

---@return number
function ScrollController:viewport_dimension()
    local active = self._positions[1]
    return active and active.viewport_dimension or 0
end

---@param value number
function ScrollController:jump_to(value)
    for _, position in ipairs(self._positions) do
        position:jump_to(value)
    end
end

---@param value   number
---@param options _ScrollAnimateOptions?
function ScrollController:animate_to(value, options)
    for _, position in ipairs(self._positions) do
        position:animate_to(value, options)
    end
end

---@param listener fun(controller: ScrollController)
---@return fun()
function ScrollController:add_listener(listener)
    if type(listener) ~= 'function' then
        raise(std.TypeError('ScrollController:add_listener expects a function'))
    end
    for _, existing in ipairs(self._listeners) do
        if existing == listener then
            return function ()
                self:remove_listener(listener)
            end
        end
    end
    self._listeners[#self._listeners + 1] = listener
    return function ()
        self:remove_listener(listener)
    end
end

---@param listener fun(controller: ScrollController)
function ScrollController:remove_listener(listener)
    for index, existing in ipairs(self._listeners) do
        if existing == listener then
            table.remove(self._listeners, index)
            return
        end
    end
end

function ScrollController:dispose()
    for position, unsub in pairs(self._position_cbs) do
        unsub()
        self._position_cbs[position] = nil
    end
    self._positions = {}
    self._listeners = {}
    self._index_resolver = nil
    self._disposed = true
end

M.ScrollMetrics = ScrollMetrics
M.ScrollPosition = ScrollPosition
M.ScrollController = ScrollController

return M
