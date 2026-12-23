-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Tree owner: the viewport, the dirty flag and the layout/paint entry points
-- (the single-root `PipelineOwner`; RendererBinding is a shared role facade).
--
-- `on_dirty` is the hook the host backend wires to its frame clock, so a dirty
-- node schedules a frame -- and an idle tree schedules nothing.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local pointer_event = require 'src.foundation.pointer_event'
local paint_layers_mod = require 'src.render.paint_layers'
local painting_context = require 'src.render.painting_context'
local region_snapshot = require 'src.render.region_snapshot'

local error = error
local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local table = table
local type = type

local Offset = geometry.Offset
local Constraints = constraints_mod.Constraints
local PointerEvent = pointer_event.PointerEvent
local PaintLayers = paint_layers_mod.PaintLayers
local PaintingContext = painting_context.PaintingContext
local RegionSnapshot = region_snapshot.RegionSnapshot
local raise = std.raise
local POINTER_BUTTONS = { left = true, middle = true, right = true }

---@class mod.src.render.render_owner
local M = {}

---@param value boolean?
---@param name  string
local function validate_result_field(value, name)
    if value ~= nil and type(value) ~= 'boolean' then
        raise(std.TypeError('DispatchResult.' .. name .. ' must be a boolean'))
    end
end

---@param value any
---@param event PointerEvent
---@return DispatchResult
local function normalize_dispatch_result(value, event)
    if value == nil or value == false then
        return { handled = false, capture = false, stop_propagation = false }
    end
    if value == true then
        return { handled = true, capture = event.type == 'down', stop_propagation = event.type ~= 'move' }
    end
    if type(value) ~= 'table' then
        raise(std.TypeError('pointer dispatch must return boolean or DispatchResult'))
    end
    validate_result_field(value.handled, 'handled')
    validate_result_field(value.capture, 'capture')
    validate_result_field(value.stop_propagation, 'stop_propagation')
    return {
        handled = value.handled == true,
        capture = value.capture == true,
        stop_propagation = value.stop_propagation == true
    }
end

---@param target DispatchResult
---@param result DispatchResult
local function merge_dispatch_result(target, result)
    target.handled = target.handled or result.handled
    target.capture = target.capture or result.capture
    target.stop_propagation = target.stop_propagation or result.stop_propagation
end

---@param event PointerEvent
---@return PointerButton?
local function pointer_button(event)
    if event.button ~= nil then
        return event.button
    end
    if type(event.data) == 'string' and POINTER_BUTTONS[event.data] then
        return event.data --[[@as PointerButton]]
    end
    return nil
end

---@param path   { node: RenderObject, point: Offset } []
---@param target RenderObject
---@return Offset?
local function local_point_for(path, target)
    for _, entry in ipairs(path) do
        if entry.node == target then
            return entry.point
        end
    end
    return nil
end

---@class RenderOwner: std.object
---@field root                            RenderObject?
---@field viewport                        Constraints
---@field on_dirty                        fun()?
---@field _needs_layout                   boolean                                                                                  internal dirty state; inspected by regression consumers
---@field _needs_paint                    boolean                                                                                  internal dirty state; inspected by regression consumers
---@field private _hovered                table<RenderObject, true>
---@field hover_generation                integer
---@field private _capture                RenderObject?
---@field private _capture_buttons        table<PointerButton, true>
---@field private _cancelled_sequence     boolean
---@field private _input_generation       integer
---@field private _region_snapshot        RegionSnapshot?
---@field private _cancelled_buttons      table<PointerButton, true>
---@field private _prepare_callbacks      table<fun(), true>
---@field private _prepare_order          fun()[]
---@field private _active_prepare         table<fun(), true>?
---@field private _local_layout           table<RenderObject, true>
---@field private _flushing_layout        boolean
---@field private _paint_layers           PaintLayers?
---@field private _pointer_down_listeners table<fun(path: { node: RenderObject, point: Offset } [], pointer: PointerEvent?), true>
---@field private _pointer_up_listeners   table<fun(path: { node: RenderObject, point: Offset } [], pointer: PointerEvent?), true>
---@field _debug_paint_bounds             boolean
---@field _retained_bytes                 integer                                                                                  internal boundary resource accounting
---@field _retained_commands              integer                                                                                  internal boundary resource accounting
---@overload fun(root: RenderObject?): self
local RenderOwner = std.class.new('RenderOwner')

---@param root RenderObject?
function RenderOwner:__init(root)
    self.root = nil
    -- A host that never calls `set_viewport` gets an unbounded box (Flutter's
    -- default `BoxConstraints()`), not a tightly infinite one.
    self.viewport = Constraints.unbounded()
    self.on_dirty = nil
    self._input_generation = 0
    self._region_snapshot = nil
    self._needs_layout = false
    self._needs_paint = false
    ---@type table<RenderObject, true>
    self._hovered = {}
    self.hover_generation = 0
    ---@type RenderObject?
    ---@type RenderObject?
    self._capture = nil
    self._pointer_down_listeners = {}
    self._pointer_up_listeners = {}
    ---@type table<PointerButton, true>
    self._capture_buttons = {}
    self._cancelled_sequence = false
    self._cancelled_buttons = {}
    self._prepare_callbacks = {}
    self._prepare_order = {}
    self._active_prepare = nil
    self._local_layout = {}
    self._flushing_layout = false
    self._paint_layers = nil
    self._debug_paint_bounds = false
    self._retained_bytes = 0
    self._retained_commands = 0
    if root then
        self:set_root(root)
    end
end

---@param root   RenderObject?
---@param notify boolean?      whether the replacement should schedule layout
function RenderOwner:set_root(root, notify)
    -- Root replacement invalidates both sides of pointer state. Send leave and
    -- cancel while the old tree still has its owner, then detach it.
    self:clear_hover()
    if self.root then
        self.root:_set_owner(nil)
    end
    self.root = root
    self._local_layout = {}
    if self._paint_layers then
        self._paint_layers:reset()
    end
    if root then
        root:_set_owner(self)
    end
    self:mark_needs_input()
    if notify == false then
        self._needs_layout = false
        self._needs_paint = false
    else
        self:mark_needs_layout()
    end
end

---@param constraints Constraints
function RenderOwner:set_viewport(constraints)
    self.viewport = constraints
    self:mark_needs_layout()
end

function RenderOwner:mark_needs_layout()
    self:mark_needs_input()
    self._needs_layout = true
    self._needs_paint = true
    if self.on_dirty then
        self.on_dirty()
    end
end

--- Input geometry/policy invalidation does not synthesize pointer movement.
function RenderOwner:mark_needs_input()
    self._input_generation = self._input_generation + 1
    self._region_snapshot = nil
end

function RenderOwner:mark_needs_paint()
    if self._paint_layers then
        self._paint_layers:invalidate()
    end
    self:schedule_paint_output()
end

--- Use retained scene assembly for this owner's frame Canvas.
function RenderOwner:enable_paint_layers()
    self._paint_layers = self._paint_layers or PaintLayers()
    self:mark_needs_paint()
end

---@return boolean
function RenderOwner:uses_paint_layers()
    return self._paint_layers ~= nil
end

---@param node RenderObject
---@return boolean
function RenderOwner:has_paint_layer(node)
    return self._paint_layers ~= nil and self._paint_layers:contains(node)
end

---@return boolean
function RenderOwner:debug_paint_bounds()
    return self._debug_paint_bounds
end

---@param enabled boolean
function RenderOwner:set_debug_paint_bounds(enabled)
    local next_value = enabled == true
    if self._debug_paint_bounds == next_value then
        return
    end
    self._debug_paint_bounds = next_value
    self:mark_needs_paint()
end

---@param node RenderObject
function RenderOwner:forget_paint_layer(node)
    if self._paint_layers then
        self._paint_layers:forget(node)
    end
end

---@param node RenderObject
function RenderOwner:schedule_paint(node)
    if self._paint_layers then
        self._paint_layers:mark(node)
    end
    self._needs_paint = true
    if not self._flushing_layout and not self._active_prepare then
        self:request_frame()
    end
end

--- Request composition of the current scene, including a failed submission.
function RenderOwner:schedule_paint_output()
    self._needs_paint = true
    self:request_frame()
end

function RenderOwner:request_frame()
    if self.on_dirty then
        self.on_dirty()
    end
end

---@return boolean
function RenderOwner:needs_layout()
    return self._needs_layout
end

---@return boolean
function RenderOwner:needs_paint()
    return self._needs_paint
end

--- Lay the tree out when the viewport changed or anything was marked dirty.
function RenderOwner:layout()
    self:_cleanup_detached_pointer_state()
    local root = self.root
    if root == nil then
        self._needs_layout = false
        self:flush_prepare()
        return
    end
    if not self._needs_layout and root:layout_constraints_match(self.viewport) then
        self:flush_prepare()
        return
    end
    self._needs_layout = false
    self._needs_paint = true
    local queued = self._local_layout
    self._local_layout = {}
    local passes = {}
    for node in pairs(queued) do
        passes[node] = node._layout_pass
    end
    self._flushing_layout = true
    local ok, failure = pcall(function ()
        root:layout(self.viewport, false)
        ---@type { node: RenderObject, path: integer[] } []
        local ordered = {}
        for node in pairs(queued) do
            local path, current = {}, node
            local parent = node.parent
            while parent do
                local index = 1
                for position, child in ipairs(parent:children()) do
                    if child == current then
                        index = position
                        break
                    end
                end
                table.insert(path, 1, index)
                current = parent
                parent = parent.parent
            end
            ordered[#ordered + 1] = { node = node, path = path }
        end
        table.sort(ordered, function (left, right)
            if #left.path ~= #right.path then
                return #left.path < #right.path
            end
            for index, value in ipairs(left.path) do
                if value ~= right.path[index] then
                    return value < right.path[index]
                end
            end
            return false
        end)
        for _, entry in ipairs(ordered) do
            local node = entry.node
            if node.owner == self and node.needs_layout and node._layout_pass == passes[node] then
                if node:isolates_layout() and node.constraints then
                    node:layout(node.constraints, node._parent_uses_size)
                else
                    node:mark_needs_layout()
                    root:layout(self.viewport, false)
                end
            end
        end
    end)
    self._flushing_layout = false
    if not ok then
        for node in pairs(queued) do
            if node.owner == self and node.needs_layout then
                self._local_layout[node] = true
            end
        end
        self:mark_needs_layout()
        error(failure, 0)
    end
    self:mark_needs_input()
    self:flush_prepare()
end

---@param node RenderObject
function RenderOwner:schedule_local_layout(node)
    self._local_layout[node] = true
    self:mark_needs_layout()
end

---@param node RenderObject
function RenderOwner:cancel_local_layout(node)
    self._local_layout[node] = nil
end

--- Internal repaint fragments share one owner-local resource budget.
---@param size_bytes integer
---@param commands   integer
---@return boolean
function RenderOwner:reserve_retained(size_bytes, commands)
    if self._retained_bytes + size_bytes > 1048576 or self._retained_commands + commands > 65536 then
        return false
    end
    self._retained_bytes = self._retained_bytes + size_bytes
    self._retained_commands = self._retained_commands + commands
    return true
end

---@param size_bytes integer
---@param commands   integer
function RenderOwner:release_retained(size_bytes, commands)
    self._retained_bytes = self._retained_bytes - size_bytes
    self._retained_commands = self._retained_commands - commands
end

--- Coalesce local preparation without dirtying the layout or input geometry.
---@param callback fun()
function RenderOwner:schedule_prepare(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('RenderOwner.schedule_prepare expects a callback'))
    end
    if not self._prepare_callbacks[callback] then
        self._prepare_callbacks[callback] = true
        self._prepare_order[#self._prepare_order + 1] = callback
    end
    self:request_frame()
end

---@param callback fun()
function RenderOwner:cancel_prepare(callback)
    self._prepare_callbacks[callback] = nil
    if self._active_prepare then
        self._active_prepare[callback] = nil
    end
    for index = #self._prepare_order, 1, -1 do
        if self._prepare_order[index] == callback then
            table.remove(self._prepare_order, index)
        end
    end
end

--- Run the current queue once. Work queued by a callback waits for the next flush.
function RenderOwner:flush_prepare()
    if self._active_prepare or #self._prepare_order == 0 then
        return
    end
    local queued = self._prepare_order
    local callbacks = self._prepare_callbacks
    self._prepare_order = {}
    self._prepare_callbacks = {}
    self._active_prepare = callbacks
    local failure
    for _, callback in ipairs(queued) do
        if callbacks[callback] then
            callbacks[callback] = nil
            local ok, err = pcall(callback)
            if not ok then
                failure = failure or err
            end
        end
    end
    self._active_prepare = nil
    if failure then
        error(failure, 0)
    end
end

---@param canvas Canvas
function RenderOwner:paint(canvas)
    local dirty = self._needs_paint
    self._needs_paint = false
    if self.root and dirty then
        local root = self.root
        local ok, failure = pcall(function ()
            if not self._paint_layers or not self._paint_layers:paint(root, canvas) then
                root:paint(PaintingContext(canvas), Offset.zero())
            end
        end)
        if not ok then
            self:schedule_paint_output()
            error(failure, 0)
        end
    end
end

--- Flutter-aligned pipeline names on the existing single-root owner.
function RenderOwner:flush_layout()
    self:layout()
end

---@param canvas Canvas
function RenderOwner:flush_paint(canvas)
    self:paint(canvas)
end

function RenderOwner:request_visual_update()
    self:mark_needs_paint()
end

function RenderOwner:dispose()
    self:set_root(nil, false)
    self.on_dirty = nil
    self._hovered = {}
    self._capture = nil
    self._capture_buttons = {}
    self._pointer_down_listeners = {}
    self._pointer_up_listeners = {}
    self._prepare_callbacks = {}
    self._prepare_order = {}
    if self._active_prepare then
        for callback in pairs(self._active_prepare) do
            self._active_prepare[callback] = nil
        end
    end
end

-- == pointer routing ======================================================

---@param point Offset
---@return { node: RenderObject, point: Offset } []
function RenderOwner:pointer_path(point)
    if not self.root then
        return {}
    end
    return self.root:pointer_path(point)
end

---@return PointerRegion[]
function RenderOwner:pointer_regions()
    return self:region_snapshot():regions()
end

---@return RegionSnapshot
function RenderOwner:region_snapshot()
    if not self._region_snapshot then
        self._region_snapshot = RegionSnapshot({
            generation = self._input_generation,
            root = self.root,
            regions = self.root and self.root:collect_pointer_regions() or {}
        })
    end
    return self._region_snapshot
end

--- Return whether a pointer sequence is captured by a mounted node. If a
--- subtree rebuild detached the target, cancel that sequence before returning.
---@param subtree RenderObject? optional ancestor of the captured target
---@return boolean
function RenderOwner:has_pointer_capture(subtree)
    local capture = self._capture
    if capture and (capture.owner ~= self or self.root == nil) then
        self:cancel_pointer()
    end
    capture = self._capture
    if subtree then
        while capture and capture ~= subtree do
            capture = capture.parent
        end
    end
    return capture ~= nil
end

---@param event PointerEvents
---@param point Offset
---@return boolean
function RenderOwner:wants_pointer(event, point)
    for _, entry in ipairs(self:pointer_path(point)) do
        if entry.node:wants_pointer(event) then
            return true
        end
    end
    return false
end

--- Route a structured pointer event down the tree. `move` bubbles and drives
--- hover tracking (`enter`/`leave`); other events honor structured propagation
--- results while retaining the legacy boolean behavior.
---@param callback fun(path: { node: RenderObject, point: Offset } [], pointer: PointerEvent?)
---@return fun(): boolean
function RenderOwner:add_pointer_down_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('RenderOwner:add_pointer_down_listener expects a function'))
    end
    self._pointer_down_listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._pointer_down_listeners[callback] = nil
        return true
    end
end

---@param callback fun(path: { node: RenderObject, point: Offset } [], pointer: PointerEvent?)
---@return fun(): boolean
function RenderOwner:add_pointer_up_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('RenderOwner:add_pointer_up_listener expects a function'))
    end
    self._pointer_up_listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._pointer_up_listeners[callback] = nil
        return true
    end
end

---@param path    { node: RenderObject, point: Offset } []
---@param pointer PointerEvent
function RenderOwner:_notify_pointer_up(path, pointer)
    if next(self._pointer_up_listeners) == nil then
        return
    end
    local listeners = {}
    for callback in pairs(self._pointer_up_listeners) do
        listeners[#listeners + 1] = callback
    end
    for _, callback in ipairs(listeners) do
        callback(path, pointer)
    end
end

---@param event PointerEvent | string
---@param point Offset?
---@param data  any?
---@return DispatchResult
---@overload fun(event: PointerEvent): DispatchResult
function RenderOwner:dispatch_pointer_result(event, point, data)
    local pointer
    if type(event) == 'table' then
        if pointer_event.is_instance(event) then
            pointer = event --[[@as PointerEvent]]
        else
            pointer = PointerEvent(
                event --[[@as _PointerEventFields]]
            )
        end
    else
        pointer = PointerEvent(event, point, data)
    end

    self:_cleanup_detached_pointer_state()
    local button = pointer_button(pointer)
    if pointer.type == 'down' then
        self._cancelled_sequence = false
        if button then
            self._cancelled_buttons[button] = nil
        end
    end
    if pointer.type == 'up' and (self._cancelled_sequence or (button and self._cancelled_buttons[button])) then
        self._cancelled_sequence = false
        if button then
            self._cancelled_buttons[button] = nil
        end
        return { handled = true, capture = self:has_pointer_capture(), stop_propagation = true }
    end

    local path = pointer.point and self:pointer_path(pointer.point) or {}
    if pointer.type == 'move' then
        self:_update_hover(path, pointer)
        self:has_pointer_capture()
        if self._capture then
            local captured = self._capture
            local result = normalize_dispatch_result(
                captured:on_pointer_event(pointer, local_point_for(path, captured)), pointer
            )
            result.handled = true
            result.capture = true
            result.stop_propagation = true
            return result
        end
        local result = { handled = false, capture = false, stop_propagation = false }
        for _, entry in ipairs(path) do
            if entry.node.owner == self then
                local entry_result = normalize_dispatch_result(
                    entry.node:on_pointer_event(pointer, entry.point), pointer
                )
                merge_dispatch_result(result, entry_result)
                if entry_result.stop_propagation then
                    break
                end
            end
        end
        return result
    end

    if pointer.type == 'down' then
        if next(self._pointer_down_listeners) ~= nil then
            local listeners = {}
            for callback in pairs(self._pointer_down_listeners) do
                listeners[#listeners + 1] = callback
            end
            for _, callback in ipairs(listeners) do
                callback(path, pointer)
            end
        end
        button = pointer_button(pointer)
        if self._capture and button ~= nil and not self._capture_buttons[button] then
            local captured = self._capture
            self._capture_buttons[button] = true
            local result = normalize_dispatch_result(
                captured:on_pointer_event(pointer, local_point_for(path, captured)), pointer
            )
            result.handled = true
            result.capture = true
            result.stop_propagation = true
            return result
        end
        if self._capture then
            self:cancel_pointer()
            -- A new down for the same button supersedes the cancelled
            -- sequence; its later up belongs to the new target.
            if button then
                self._cancelled_buttons[button] = nil
            end
        end
        self._cancelled_sequence = false
    elseif pointer.type == 'up' or pointer.type == 'cancel' then
        local captured = self._capture
        if captured then
            local result = normalize_dispatch_result(
                captured:on_pointer_event(pointer, local_point_for(path, captured)), pointer
            )
            if pointer.type == 'cancel' then
                self._capture = nil
                self._capture_buttons = {}
            else
                button = pointer_button(pointer)
                if button == nil then
                    self._capture_buttons = {}
                else
                    self._capture_buttons[button] = nil
                end
                if next(self._capture_buttons) == nil then
                    self._capture = nil
                end
            end
            result.handled = true
            result.capture = self._capture ~= nil
            result.stop_propagation = true
            if pointer.type == 'up' then
                self:_notify_pointer_up(path, pointer)
            end
            return result
        end
    end

    local result = { handled = false, capture = false, stop_propagation = false }
    for _, entry in ipairs(path) do
        local entry_result = normalize_dispatch_result(entry.node:on_pointer_event(pointer, entry.point), pointer)
        merge_dispatch_result(result, entry_result)
        if pointer.type == 'down' and entry_result.capture and entry.node.owner == self and self._capture == nil then
            self._capture = entry.node
            self._capture_buttons = {}
            button = pointer_button(pointer)
            if button ~= nil then
                self._capture_buttons[button] = true
            end
        end
        if entry_result.stop_propagation then
            break
        end
    end
    if pointer.type == 'up' then
        self:_notify_pointer_up(path, pointer)
    end
    return result
end

--- Compatibility wrapper retaining the historical boolean return value.
---@param event PointerEvent | string
---@param point Offset?
---@param data  any?
---@return boolean handled
---@overload fun(event: PointerEvent): boolean
function RenderOwner:dispatch_pointer(event, point, data)
    local event_type
    local event_point
    if type(event) == 'table' then
        event_type = event.type
        event_point = event.point
    else
        event_type = event
        event_point = point
    end
    local result = self:dispatch_pointer_result(event, point, data)
    if event_type == 'move' and not result.handled and event_point ~= nil then
        return #self:pointer_path(event_point) > 0
    end
    return result.handled
end

--- Cancel a pending press when the host loses the pointer or the root changes.
function RenderOwner:cancel_pointer()
    local captured = self._capture
    self._capture = nil
    if captured then
        self._cancelled_sequence = next(self._capture_buttons) == nil
        for button in pairs(self._capture_buttons) do
            self._cancelled_buttons[button] = true
        end
        self._capture_buttons = {}
        captured:on_pointer_event(PointerEvent('cancel'), nil)
    end
    self._capture_buttons = {}
end

--- Mark every currently hovered node as left (pointer left the window).
function RenderOwner:clear_hover()
    self:cancel_pointer()
    for node in pairs(self._hovered) do
        node:on_pointer_event(PointerEvent('leave'), nil)
    end
    self._hovered = {}
end

---@return boolean detached_capture
function RenderOwner:_cleanup_detached_pointer_state()
    local detached_capture = false
    local capture = self._capture
    if capture and (capture.owner ~= self or self.root == nil) then
        detached_capture = true
        self:cancel_pointer()
    end
    for node in pairs(self._hovered) do
        if node.owner ~= self then
            self._hovered[node] = nil
        end
    end
    return detached_capture
end

---@param path    { node: RenderObject, point: Offset } []
---@param pointer PointerEvent
function RenderOwner:_update_hover(path, pointer)
    self.hover_generation = self.hover_generation + 1
    local current = {}
    for _, entry in ipairs(path) do
        current[entry.node] = true
    end
    for node in pairs(self._hovered) do
        if not current[node] then
            node:on_pointer_event(PointerEvent('leave', pointer.point), nil)
        end
    end
    for _, entry in ipairs(path) do
        if not self._hovered[entry.node] then
            entry.node:on_pointer_event(PointerEvent('enter', pointer.point), entry.point)
        end
        if entry.node.owner == self then
            entry.node:on_hover_move(entry.point, pointer)
        end
    end
    self._hovered = current
end

M.RenderOwner = RenderOwner

return M
