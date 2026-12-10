-- Stateful scroll driver owning ScrollPosition, smooth wheel interpolation via
-- FrameClock, nested scroll handoff, and outermost boundary wheel consumption.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local controller_mod = require 'src.widgets.scroll_controller'

local math = math
local exp = math.exp
local max = math.max
local min = math.min
local type = type
local raise = std.raise
local InheritedWidget = widget_mod.InheritedWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local ScrollPosition = controller_mod.ScrollPosition
local ScrollController = controller_mod.ScrollController

---@class mod.src.widgets.scrollable
local M = {}

local DEFAULT_WHEEL_STEP = 64
local DEFAULT_SMOOTH_DURATION = 0.16
local WHEEL_SNAP_EPSILON = 0.25

---@class _ScrollableScopeOptions
---@field state ScrollableState
---@field child Widget?
---@field key   any?

---@class ScrollableScope: InheritedWidget
---@field state ScrollableState
---@overload fun(options: _ScrollableScopeOptions): self
local ScrollableScope = std.class.new('ScrollableScope', InheritedWidget)

---@param options _ScrollableScopeOptions
function ScrollableScope:__init(options)
    self.key = options.key
    self.state = options.state
    self.child = options.child
end

---@param old_widget ScrollableScope
---@return boolean
function ScrollableScope:update_should_notify(old_widget)
    return self.state ~= old_widget.state
end

local ScrollableScopeClass = ScrollableScope --[[@as std.class]]

---@alias ScrollWheelHandler fun(render: RenderObject, delta: number, event: PointerEvent?): DispatchResult
---@alias ScrollViewportBuilder fun(context: BuildContext, position: ScrollPosition, on_wheel: ScrollWheelHandler): Widget

---@class _ScrollableOptions
---@field axis                     ScrollAxis?
---@field controller               ScrollController?
---@field wheel_step               number?
---@field smooth_scroll            boolean?
---@field smooth_duration          number?
---@field consume_boundary_wheel   boolean?
---@field propagate_boundary_wheel boolean?
---@field viewport_builder         ScrollViewportBuilder
---@field key                      any?

---@class Scrollable: StatefulWidget
---@field axis                     ScrollAxis
---@field controller               ScrollController?
---@field wheel_step               number
---@field smooth_scroll            boolean
---@field smooth_duration          number
---@field consume_boundary_wheel   boolean
---@field propagate_boundary_wheel boolean
---@field viewport_builder         ScrollViewportBuilder
---@overload fun(options: _ScrollableOptions): self
local Scrollable = std.class.new('Scrollable', StatefulWidget)

---@param options _ScrollableOptions
function Scrollable:__init(options)
    if type(options) ~= 'table' or type(options.viewport_builder) ~= 'function' then
        raise(std.TypeError('Scrollable expects an options table with viewport_builder'))
    end
    self.key = options.key
    self.axis = options.axis or 'vertical'
    if self.axis ~= 'vertical' and self.axis ~= 'horizontal' then
        raise(std.ValueError("Scrollable.axis must be 'vertical' or 'horizontal'"))
    end
    if options.controller ~= nil and not std.isinstance(options.controller, ScrollController) then
        raise(std.TypeError('Scrollable.controller must be a ScrollController'))
    end
    self.controller = options.controller
    self.wheel_step = options.wheel_step or DEFAULT_WHEEL_STEP
    self.smooth_scroll = options.smooth_scroll ~= false
    self.smooth_duration = options.smooth_duration or DEFAULT_SMOOTH_DURATION
    self.consume_boundary_wheel = options.consume_boundary_wheel ~= false
    self.propagate_boundary_wheel = options.propagate_boundary_wheel == true
    self.viewport_builder = options.viewport_builder
end

---@param context BuildContext
---@return ScrollableState?
function Scrollable.maybe_of(context)
    if context == nil or type(context.get_inherited_widget_of_exact_type) ~= 'function' then
        return nil
    end
    local scope = context:get_inherited_widget_of_exact_type(ScrollableScopeClass) --[[@as ScrollableScope?]]
    return scope and scope.state or nil
end

---@param context BuildContext
---@return ScrollableState
function Scrollable.of(context)
    local state = Scrollable.maybe_of(context)
    if state == nil then
        raise(std.RuntimeError('Scrollable.of(context) found no ancestor Scrollable'))
    end
    return state
end

---@class ScrollableState: State
---@field position              ScrollPosition
---@field private _controller   ScrollController
---@field private _owns_ctrl    boolean
---@field private _unsub_pos    fun()?
---@field private _ticker       Ticker?
---@field private _anim_start   number
---@field private _anim_target  number
---@field private _anim_elapsed number
---@field private _anim_dur     number
---@field private _anim_mode    'timed' | 'wheel'
---@field private _animating    boolean
---@field private _parent_scope ScrollableState?
---@field private _wheel_fn     ScrollWheelHandler
---@overload fun(): self
local ScrollableState = std.class.new('ScrollableState', State)

function ScrollableState:__init()
    State.__init(self)
    self._owns_ctrl = false
    self._unsub_pos = nil
    self._ticker = nil
    self._anim_start = 0
    self._anim_target = 0
    self._anim_elapsed = 0
    self._anim_dur = DEFAULT_SMOOTH_DURATION
    self._anim_mode = 'timed'
    self._animating = false
    self._parent_scope = nil
    self._wheel_fn = function (_render, delta, event)
        return self:_handle_wheel(delta, event)
    end
end

function ScrollableState:_stop_animation()
    self._animating = false
    if self._ticker ~= nil then
        self._ticker:stop()
    end
end

---@return Ticker
function ScrollableState:_ensure_ticker()
    if self._ticker ~= nil then
        return self._ticker
    end
    local ticker = self:create_ticker(function (dt)
        if not self._animating then
            return
        end
        local step = max(0, dt)
        if self._anim_mode == 'wheel' then
            if step <= 0 then
                return
            end
            local current = self.position.pixels
            local remaining = self._anim_target - current
            if math.abs(remaining) <= WHEEL_SNAP_EPSILON then
                self:_stop_animation()
                self.position:set_pixels(self._anim_target)
                return
            end
            local lambda = max(2, 1.8 / max(0.02, self._anim_dur))
            local alpha = 1 - exp(-lambda * step)
            local next_pixels = current + remaining * alpha
            if math.abs(self._anim_target - next_pixels) <= WHEEL_SNAP_EPSILON then
                self:_stop_animation()
                self.position:set_pixels(self._anim_target)
            else
                self.position:set_pixels(next_pixels)
            end
            return
        end
        self._anim_elapsed = self._anim_elapsed + step
        local progress = min(1, self._anim_elapsed / self._anim_dur)
        local inv = 1 - progress
        local eased = 1 - inv * inv * inv
        local next_pixels = self._anim_start + (self._anim_target - self._anim_start) * eased
        if progress >= 1 then
            self:_stop_animation()
            self.position:set_pixels(self._anim_target)
        else
            self.position:set_pixels(next_pixels)
        end
    end)
    self._ticker = ticker
    return ticker
end

---@param target   number
---@param duration number
function ScrollableState:_start_animation(target, duration)
    local clamped = self.position:clamp_pixels(target)
    if duration <= 0 or math.abs(clamped - self.position.pixels) < 0.01 then
        self:_stop_animation()
        self.position:set_pixels(clamped)
        return
    end
    self._anim_mode = 'timed'
    self._anim_start = self.position.pixels
    self._anim_target = clamped
    self._anim_elapsed = 0
    self._anim_dur = duration
    self._animating = true
    self:_ensure_ticker():start()
end

---@param target   number
---@param duration number
function ScrollableState:_start_wheel_smooth(target, duration)
    local clamped = self.position:clamp_pixels(target)
    if duration <= 0 or math.abs(clamped - self.position.pixels) <= WHEEL_SNAP_EPSILON then
        self:_stop_animation()
        self.position:set_pixels(clamped)
        return
    end
    self._anim_mode = 'wheel'
    self._anim_target = clamped
    self._anim_dur = duration
    self._animating = true
    self:_ensure_ticker():start()
end

function ScrollableState:_sync_render_offset()
    local render = self.context and self.context:first_render_object()
    if render ~= nil and type((render --[[@as any]]).set_scroll_offset) == 'function' then
        (render --[[@as any]]):set_scroll_offset(self.position.pixels)
    end
end

function ScrollableState:init_state()
    local widget = self.widget --[[@as Scrollable]]
    local controller = widget.controller or ScrollController()
    self._controller = controller
    self._owns_ctrl = widget.controller == nil
    self.position = ScrollPosition({
        axis = widget.axis,
        initial_pixels = controller.initial_scroll_offset
    })
    self.position:set_animation_driver(function (target, duration)
        self:_start_animation(target, duration)
    end,
        function ()
            self:_stop_animation()
        end)
    controller:attach(self.position)
    self._unsub_pos = self.position:add_listener(function ()
        self:_sync_render_offset()
    end)
end

---@param old_widget Scrollable
function ScrollableState:did_update_widget(old_widget)
    local widget = self.widget --[[@as Scrollable]]
    if widget.axis ~= old_widget.axis then
        self.position.axis = widget.axis
    end
    if widget.controller ~= old_widget.controller then
        self._controller:detach(self.position)
        if self._owns_ctrl then
            self._controller:dispose()
        end
        local next_controller = widget.controller or ScrollController({ initial_scroll_offset = self.position.pixels })
        self._controller = next_controller
        self._owns_ctrl = widget.controller == nil
        next_controller:attach(self.position)
    end
end

function ScrollableState:dispose()
    self:_stop_animation()
    if self._unsub_pos ~= nil then
        self._unsub_pos()
        self._unsub_pos = nil
    end
    self._controller:detach(self.position)
    self.position:dispose()
    if self._owns_ctrl then
        self._controller:dispose()
    end
end

---@param axis ScrollAxis
---@return boolean
function ScrollableState:_has_outer_same_axis(axis)
    local parent = self._parent_scope
    while parent ~= nil do
        if parent.position.axis == axis then
            return true
        end
        parent = parent._parent_scope
    end
    return false
end

---@param delta  number
---@param _event PointerEvent?
---@return DispatchResult
function ScrollableState:_handle_wheel(delta, _event)
    local widget = self.widget --[[@as Scrollable]]
    local axis = widget.axis
    local delta_px = axis == 'horizontal' and (delta * widget.wheel_step) or (-delta * widget.wheel_step)
    local base = self._animating and self._anim_target or self.position.pixels
    local target = self.position:clamp_pixels(base + delta_px)
    local can_move = math.abs(target - base) > 0.001 or math.abs(target - self.position.pixels) > 0.001

    if can_move then
        if widget.smooth_scroll and widget.smooth_duration > 0 then
            self:_start_wheel_smooth(target, widget.smooth_duration)
        else
            self.position:jump_to(target)
        end
        return { handled = true, capture = false, stop_propagation = true }
    end

    if widget.propagate_boundary_wheel and self:_has_outer_same_axis(axis) then
        return { handled = false, capture = false, stop_propagation = false }
    end
    if widget.consume_boundary_wheel then
        return { handled = true, capture = false, stop_propagation = true }
    end
    return { handled = false, capture = false, stop_propagation = false }
end

---@param context BuildContext
---@return Widget
function ScrollableState:build(context)
    local widget = self.widget --[[@as Scrollable]]
    self._parent_scope = Scrollable.maybe_of(context)
    local viewport = widget.viewport_builder(context, self.position, self._wheel_fn)
    return ScrollableScope({
        state = self,
        child = viewport
    })
end

---@return ScrollableState
function Scrollable:create_state()
    return ScrollableState()
end

M.ScrollableScope = ScrollableScope
M.ScrollableState = ScrollableState
M.Scrollable = Scrollable

return M
