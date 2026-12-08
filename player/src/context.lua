-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Host-independent player state values, store notifications, and the widget
-- scope that exposes the current snapshot to descendants.

---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local builder_mod = require 'src.widgets.builder'
local provider_mod = require 'src.widgets.provider'
local state_mod = require 'src.widgets.state'
local widget_mod = require 'src.widgets.framework'
local element_mod = require 'src.widgets.element'
local data_mod = require 'player.src.data'

local InheritedElement = element_mod.InheritedElement
local error = error
local ipairs = ipairs
local math = math
local pairs = pairs
local pcall = pcall
local setmetatable = setmetatable
local table = table
local type = type

local raise = std.raise
local Provider = provider_mod.Provider
local State = state_mod.State
local StatelessWidget = widget_mod.StatelessWidget
local StatefulWidget = widget_mod.StatefulWidget
local player_progress = data_mod.player_progress
local seek_ranges = data_mod.seek_ranges
local snapshot_number = data_mod.snapshot_number

---@class mod.player.src.context
local M = {}

-- LuaJIT weak-key tables are not ephemerons: a strong value that reaches its
-- key keeps both alive. Forward caches must also weaken values; reverse maps
-- keep the backing data alive only while a caller holds the view.
local readonly_table_views = setmetatable({}, { __mode = 'kv' })
local readonly_table_values = setmetatable({}, { __mode = 'k' })
local snapshot_views = setmetatable({}, { __mode = 'kv' })
local snapshot_view_values = setmetatable({}, { __mode = 'k' })

---@param value any
---@return any
local function unwrap_readonly(value)
    return readonly_table_values[value] or value
end

---@param left  any
---@param right any
---@param seen  table<table, table>?
---@return boolean
local function data_equal(left, right, seen)
    if left == right then
        return true
    end
    if type(left) ~= 'table' or type(right) ~= 'table' then
        return false
    end
    left = unwrap_readonly(left)
    right = unwrap_readonly(right)
    if left == right then
        return true
    end
    seen = seen or {}
    if seen[left] and seen[left][right] then
        return true
    end
    seen[left] = seen[left] or {}
    seen[left][right] = true
    for key, value in pairs(left) do
        if not data_equal(value, right[key], seen) then
            return false
        end
    end
    for key in pairs(right) do
        if left[key] == nil then
            return false
        end
    end
    return true
end

---@alias player.PlayerSnapshotValue string|number|boolean|table
---@alias player.PlayerSnapshotFields table<string, player.PlayerSnapshotValue>

---@alias player.CapabilityStatus
--- | 'available'
--- | 'unavailable'
--- | 'loading'
--- | 'error'

---@class player.CapabilityInfo
---@field status CapabilityStatus
---@field detail string?
---@field error  string?

---@class player._PlayerSnapshotOptions
---@field [string] PlayerSnapshotValue

---@param value number
---@return boolean
local function is_finite(value)
    return value == value and value ~= math.huge and value ~= -math.huge
end

---@param key any
---@return string | number | boolean
local function copy_key(key)
    local key_type = type(key)
    if key_type ~= 'string' and key_type ~= 'number' and key_type ~= 'boolean' then
        raise(std.TypeError('PlayerSnapshot table keys must be strings, numbers or booleans'))
    end
    if key_type == 'number' and not is_finite(key) then
        raise(std.ValueError('PlayerSnapshot table keys must be finite numbers'))
    end
    return key
end

---@param value  any
---@param copies table<table, table>
---@param active table<table, boolean>
---@return any
local function copy_value(value, copies, active)
    local value_type = type(value)
    if value == nil or value_type == 'string' or value_type == 'boolean' then
        return value
    end
    if value_type == 'number' then
        if not is_finite(value) then
            raise(std.ValueError('PlayerSnapshot values must be finite numbers'))
        end
        return value
    end
    if value_type ~= 'table' then
        raise(std.TypeError('PlayerSnapshot values must be data values'))
    end
    if active[value] then
        raise(std.ValueError('PlayerSnapshot values must not contain cycles'))
    end
    if copies[value] then
        return copies[value]
    end

    local copy = {}
    copies[value] = copy
    active[value] = true
    for key, item in pairs(value) do
        copy[copy_key(key)] = copy_value(item, copies, active)
    end
    active[value] = nil
    return copy
end

---@param fields _PlayerSnapshotOptions?
---@return PlayerSnapshotFields
local function copy_fields(fields)
    if fields == nil then
        fields = {}
    end
    if type(fields) ~= 'table' then
        raise(std.TypeError('PlayerSnapshot expects a fields table'))
    end
    for key in pairs(fields) do
        if type(key) ~= 'string' or key == '' then
            raise(std.TypeError('PlayerSnapshot fields must have non-empty string names'))
        end
        if key:sub(1, 1) == '_' then
            raise(std.ValueError('PlayerSnapshot field names beginning with _ are reserved'))
        end
    end
    local capabilities = fields.capabilities
    if capabilities ~= nil then
        if type(capabilities) ~= 'table' then
            raise(std.TypeError('PlayerSnapshot.capabilities must be a table'))
        end
        local statuses = { available = true, unavailable = true, loading = true, error = true }
        for name, info in pairs(capabilities) do
            if type(name) ~= 'string' or name == '' then
                raise(std.TypeError('PlayerSnapshot capability names must be non-empty strings'))
            end
            if type(info) ~= 'table' or not statuses[info.status] then
                raise(
                    std.ValueError('PlayerSnapshot capability status must be available, unavailable, loading or error')
                )
            end
            if info.detail ~= nil and type(info.detail) ~= 'string' then
                raise(std.TypeError('PlayerSnapshot capability detail must be a string'))
            end
            if info.error ~= nil and type(info.error) ~= 'string' then
                raise(std.TypeError('PlayerSnapshot capability error must be a string'))
            end
        end
    end
    return copy_value(fields, {}, {}) --[[@as PlayerSnapshotFields]]
end

---@class player.PlayerSnapshot: std.object
---@field capabilities    table<string, CapabilityInfo>?
---@field [string]        PlayerSnapshotValue?           dynamic snapshot fields
---@field private _fields table<string, true>
---@overload fun(fields: _PlayerSnapshotOptions?): self
local PlayerSnapshot = std.class.new('PlayerSnapshot')

---@param value any
---@return any
local function readonly_value(value)
    if type(value) ~= 'table' then
        return value
    end
    local view = readonly_table_views[value]
    if view then
        return view
    end
    view = {}
    readonly_table_views[value] = view
    readonly_table_values[view] = value
    setmetatable(view, {
        __index = function (_, key)
            return readonly_value(value[key])
        end,
        __newindex = function ()
            raise(std.RuntimeError('PlayerSnapshot nested values are read-only'))
        end
    })
    return view
end

---@return PlayerSnapshot
---@param value table
local function snapshot_from_view(value)
    return snapshot_view_values[value]
end

local snapshot_view_mt = {
    __index = function (view, key)
        local snapshot = snapshot_from_view(view)
        if key == 'get' then
            return function (_, name)
                return snapshot:get(name)
            end
        elseif key == 'to_table' then
            return function ()
                return snapshot:to_table()
            end
        elseif key == 'copy' then
            return function (_, overrides)
                return snapshot:copy(overrides):readonly()
            end
        elseif key == 'readonly' then
            return function ()
                return view
            end
        end
        return readonly_value(snapshot[key])
    end,
    __newindex = function ()
        raise(std.RuntimeError('PlayerSnapshot is read-only'))
    end
}

---@return PlayerSnapshot
function PlayerSnapshot:readonly()
    local view = snapshot_views[self]
    if view then
        return view --[[@as PlayerSnapshot]]
    end
    view = {}
    snapshot_views[self] = view
    snapshot_view_values[view] = self
    setmetatable(view, snapshot_view_mt)
    -- The read-only facade delegates the public snapshot API; it is not a
    -- second class instance or a copy of private backing fields.
    return view --[[@as PlayerSnapshot]]
end

---@param fields _PlayerSnapshotOptions?
function PlayerSnapshot:__init(fields)
    if fields == nil then
        self._fields = {}
        return
    end
    local values = copy_fields(fields)
    self._fields = {}
    for key, value in pairs(values) do
        self._fields[key] = true
        self[key] = value
    end
end

---@param name string
---@return PlayerSnapshotValue?
function PlayerSnapshot:get(name)
    if type(name) ~= 'string' or name == '' then
        raise(std.TypeError('PlayerSnapshot.get expects a non-empty field name'))
    end
    return readonly_value(self[name])
end

---@param name string
---@return CapabilityInfo
function PlayerSnapshot:capability(name)
    if type(name) ~= 'string' or name == '' then
        raise(std.TypeError('PlayerSnapshot.capability expects a non-empty name'))
    end
    local capabilities = self.capabilities
    if type(capabilities) ~= 'table' or capabilities[name] == nil then
        return readonly_value({
            status = 'unavailable',
            detail = 'not provided'
        }) --[[@as CapabilityInfo]]
    end
    return readonly_value(capabilities[name]) --[[@as CapabilityInfo]]
end

---@return PlayerSnapshotFields
function PlayerSnapshot:to_table()
    local fields = {}
    for name in pairs(self._fields) do
        fields[name] = copy_value(self[name], {}, {})
    end
    return fields
end

---@param overrides _PlayerSnapshotOptions?
---@return PlayerSnapshot
function PlayerSnapshot:copy(overrides)
    local fields = self:to_table()
    if overrides ~= nil then
        local extra = copy_fields(overrides)
        for key, value in pairs(extra) do
            fields[key] = value
        end
    end
    return PlayerSnapshot(
        fields --[[@as _PlayerSnapshotOptions]]
    )
end

--- Internal copy used only by PlayerStore on its private sealed snapshot.
--- Unchanged nested values are already isolated from callers and stay shared
--- across consecutive store snapshots, while overrides are copied and validated.
---@param overrides _PlayerSnapshotOptions?
---@return PlayerSnapshot
function PlayerSnapshot:_copy_for_store(overrides)
    local snapshot = PlayerSnapshot()
    local next_fields = {}
    for name in pairs(self._fields) do
        next_fields[name] = true
        snapshot[name] = self[name]
    end
    if overrides ~= nil then
        local extra = copy_fields(overrides)
        for key, value in pairs(extra) do
            next_fields[key] = true
            snapshot[key] = value
        end
    end
    snapshot._fields = next_fields
    return snapshot
end

---@class player.PlayerSubscription: std.object
---@field private _active            boolean
---@field private _listener          fun(snapshot: PlayerSnapshot, previous: PlayerSnapshot)?
---@field private _selector          fun(snapshot: PlayerSnapshot): any?
---@field private _selector_listener fun(selected: any?, previous_selected: any?, snapshot: PlayerSnapshot, previous: PlayerSnapshot)?
---@field private _equals            fun(left: any?, right: any?): boolean
---@field private _selected          any?
---@field private _store             PlayerStore?
---@overload fun(options: _PlayerSubscriptionOptions): self
local PlayerSubscription = std.class.new('PlayerSubscription')

---@class player._PlayerSubscriptionOptions
---@field store              PlayerStore
---@field listener?          fun(snapshot: PlayerSnapshot, previous: PlayerSnapshot)
---@field selector?          fun(snapshot: PlayerSnapshot): any?
---@field selector_listener? fun(selected: any?, previous_selected: any?, snapshot: PlayerSnapshot, previous: PlayerSnapshot)
---@field equals?            fun(left: any?, right: any?): boolean
---@field selected?          any

---@param options _PlayerSubscriptionOptions
function PlayerSubscription:__init(options)
    self._active = true
    self._listener = options.listener
    self._selector = options.selector
    self._selector_listener = options.selector_listener
    self._equals = options.equals or data_equal
    self._selected = options.selected
    self._store = options.store
end

---@return boolean disposed
function PlayerSubscription:dispose()
    if not self._active then
        return false
    end
    self._active = false
    local store = self._store
    self._listener = nil
    self._store = nil
    if store then
        store:_remove_subscription(self)
    end
    return true
end

---@return boolean
function PlayerSubscription:is_active()
    return self._active
end

---@alias player.PlayerChannelDerive fun(snapshot: player.PlayerSnapshot): any?
---@alias player.PlayerChannelEquals fun(left: any?, right: any?): boolean
---@alias player.PlayerChannelListener fun(value: any?, previous: any?, generation: number?, revision: integer)

---@class player._PlayerChannelSpec
---@field derive player.PlayerChannelDerive
---@field equals player.PlayerChannelEquals?

---@class player.PlayerChannelSubscription: std.object
---@field private _active   boolean
---@field private _listener player.PlayerChannelListener?
---@field private _channel  PlayerChannel?
---@overload fun(channel: PlayerChannel, listener: player.PlayerChannelListener): self
local PlayerChannelSubscription = std.class.new('PlayerChannelSubscription')

---@param channel  PlayerChannel
---@param listener player.PlayerChannelListener
function PlayerChannelSubscription:__init(channel, listener)
    self._active = true
    self._channel = channel
    self._listener = listener
end

---@return boolean disposed
function PlayerChannelSubscription:dispose()
    if not self._active then
        return false
    end
    self._active = false
    local channel = self._channel
    self._listener = nil
    self._channel = nil
    if channel then
        channel:_remove_subscription(self)
    end
    return true
end

---@return boolean
function PlayerChannelSubscription:is_active()
    return self._active
end

---@param value      any?
---@param previous   any?
---@param generation number?
---@param revision   integer
function PlayerChannelSubscription:notify(value, previous, generation, revision)
    if not self._active then
        return
    end
    local listener = self._listener
    if listener then
        listener(value, previous, generation, revision)
    end
end

---@class player.PlayerChannel: std.object
---@field name                   string
---@field private _store         PlayerStore
---@field private _derive        player.PlayerChannelDerive
---@field private _equals        player.PlayerChannelEquals
---@field private _value         any?
---@field private _generation    number?
---@field private _revision      integer
---@field private _synced_rev    integer
---@field private _subscriptions PlayerChannelSubscription[]
---@field private _notifying     boolean
---@overload fun(store: PlayerStore, name: string, derive: player.PlayerChannelDerive, equals?: player.PlayerChannelEquals): self
local PlayerChannel = std.class.new('PlayerChannel')

---@param store  PlayerStore
---@param name   string
---@param derive player.PlayerChannelDerive
---@param equals player.PlayerChannelEquals?
function PlayerChannel:__init(store, name, derive, equals)
    self.name = name
    self._store = store
    self._derive = derive
    self._equals = equals or data_equal
    self._subscriptions = {}
    self._notifying = false
    self._revision = 0
    self._synced_rev = -1
    self._value = nil
    self._generation = nil
    self:_sync(store:get(), store:revision())
end

---@param snapshot PlayerSnapshot
---@return number?
local function snapshot_generation(snapshot)
    local value = snapshot:get('media_generation')
    return type(value) == 'number' and value or nil
end

---@param snapshot PlayerSnapshot
---@param revision integer
---@return boolean changed
---@return any? previous_value
function PlayerChannel:_sync(snapshot, revision)
    if self._synced_rev == revision then
        return false, self._value
    end
    local next_value = self._derive(snapshot)
    local next_generation = snapshot_generation(snapshot)
    local previous_value = self._value
    local previous_generation = self._generation
    local first_sync = self._synced_rev < 0
    self._synced_rev = revision
    if first_sync then
        self._value = next_value
        self._generation = next_generation
        self._revision = revision
        return false, previous_value
    end
    if next_generation == previous_generation and self._equals(next_value, previous_value) then
        return false, previous_value
    end
    self._value = next_value
    self._generation = next_generation
    self._revision = revision
    return true, previous_value
end

---@return any? value
---@return number? media_generation
---@return integer revision
function PlayerChannel:get()
    local store_revision = self._store:revision()
    if self._synced_rev ~= store_revision then
        self:_sync(self._store:get(), store_revision)
    end
    return self._value, self._generation, self._revision
end

---@return number?
function PlayerChannel:generation()
    local _, generation = self:get()
    return generation
end

---@return integer
function PlayerChannel:revision()
    local _, _, revision = self:get()
    return revision
end

---@return integer
function PlayerChannel:subscription_count()
    local count = 0
    for _, subscription in ipairs(self._subscriptions) do
        if subscription and subscription:is_active() then
            count = count + 1
        end
    end
    return count
end

---@param subscription PlayerChannelSubscription
function PlayerChannel:_remove_subscription(subscription)
    if self._notifying then
        return
    end
    for index, current in ipairs(self._subscriptions) do
        if current == subscription then
            table.remove(self._subscriptions, index)
            return
        end
    end
end

function PlayerChannel:_compact_subscriptions()
    local active = {}
    for _, subscription in ipairs(self._subscriptions) do
        if subscription and subscription:is_active() then
            active[#active + 1] = subscription
        end
    end
    self._subscriptions = active
end

---@param listener player.PlayerChannelListener
---@return PlayerChannelSubscription
function PlayerChannel:subscribe(listener)
    if type(listener) ~= 'function' then
        raise(std.TypeError('PlayerChannel.subscribe expects a function'))
    end
    self:get()
    local subscription = PlayerChannelSubscription(self, listener)
    self._subscriptions[#self._subscriptions + 1] = subscription
    return subscription
end

---@param snapshot PlayerSnapshot
---@param revision integer
---@return any? first_error
---@return PlayerChannelSubscription? first_subscription
function PlayerChannel:_publish(snapshot, revision)
    if #self._subscriptions == 0 then
        return nil, nil
    end
    local changed, previous_value = self:_sync(snapshot, revision)
    if not changed then
        return nil, nil
    end
    local value = self._value
    local generation = self._generation
    local count = #self._subscriptions
    local first_error = nil
    ---@type PlayerChannelSubscription?
    local first_subscription = nil
    self._notifying = true
    for index = 1, count do
        local subscription = self._subscriptions[index]
        if subscription and subscription:is_active() then
            local ok, notify_error = pcall(
                subscription.notify, subscription, value, previous_value, generation, revision
            )
            if not ok and first_error == nil then
                first_error = notify_error
                first_subscription = subscription
            end
        end
    end
    self._notifying = false
    self:_compact_subscriptions()
    return first_error, first_subscription
end

---@param snapshot PlayerSnapshot
---@return { time_pos: number?, percent_pos: number?, duration: number?, progress: number, media_generation: number? }
local function derive_progress_channel(snapshot)
    local time_pos = snapshot_number(snapshot, 'time_pos')
    local percent_pos = snapshot_number(snapshot, 'percent_pos')
    local duration = snapshot_number(snapshot, 'duration')
    local media_generation = snapshot_number(snapshot, 'media_generation')
    return {
        time_pos = time_pos,
        percent_pos = percent_pos,
        duration = duration,
        progress = player_progress(snapshot),
        media_generation = media_generation
    }
end

---@param left  table?
---@param right table?
---@return boolean
local function progress_channel_equal(left, right)
    if left == right then
        return true
    end
    if type(left) ~= 'table' or type(right) ~= 'table' then
        return false
    end
    return left.time_pos == right.time_pos and left.percent_pos == right.percent_pos and left.duration == right.duration
        and left.progress == right.progress and left.media_generation == right.media_generation
end

---@param snapshot PlayerSnapshot
---@return { progress: number, ranges: table[], media_generation: number? }
local function derive_timeline_channel(snapshot)
    local duration = snapshot_number(snapshot, 'duration')
    return {
        progress = player_progress(snapshot),
        ranges = seek_ranges(snapshot, duration),
        media_generation = snapshot_number(snapshot, 'media_generation')
    }
end

---@param left  table?
---@param right table?
---@return boolean
local function timeline_channel_equal(left, right)
    if left == right then
        return true
    end
    if type(left) ~= 'table' or type(right) ~= 'table' then
        return false
    end
    if left.progress ~= right.progress or left.media_generation ~= right.media_generation then
        return false
    end
    local left_ranges = left.ranges
    local right_ranges = right.ranges
    if left_ranges == right_ranges then
        return true
    end
    if type(left_ranges) ~= 'table' or type(right_ranges) ~= 'table' or #left_ranges ~= #right_ranges then
        return false
    end
    for index = 1, #left_ranges do
        local a = left_ranges[index]
        local b = right_ranges[index]
        if a.start ~= b.start or a['end'] ~= b['end'] then
            return false
        end
    end
    return true
end

---@type table<string, player._PlayerChannelSpec>
local BUILTIN_CHANNELS = {
    progress = {
        derive = derive_progress_channel,
        equals = progress_channel_equal
    },
    timeline = {
        derive = derive_timeline_channel,
        equals = timeline_channel_equal
    }
}

---@param snapshot PlayerSnapshot
---@param previous PlayerSnapshot
function PlayerSubscription:notify(snapshot, previous)
    if not self._active then
        return
    end
    if self._selector then
        local selected = self._selector(snapshot)
        local previous_selected = self._selected
        self._selected = selected
        if self._equals(selected, previous_selected) then
            return
        end
        local selector_listener = self._selector_listener
        if selector_listener then
            selector_listener(selected, previous_selected, snapshot, previous)
        end
        return
    end
    local listener = self._listener
    if listener then
        listener(snapshot, previous)
    end
end

---@alias player.PlayerStoreListener fun(snapshot: player.PlayerSnapshot, previous: player.PlayerSnapshot)

---@param value PlayerSnapshot | PlayerSnapshotFields | _PlayerSnapshotOptions?
---@return PlayerSnapshot
local function normalize_snapshot(value)
    if std.isinstance(value, PlayerSnapshot) then
        return value
    end
    local raw = type(value) == 'table' and snapshot_from_view(value) or nil
    if raw then
        return raw
    end
    if type(value) == 'table' then
        return PlayerSnapshot(
            value --[[@as _PlayerSnapshotOptions]]
        )
    end
    raise(std.TypeError('PlayerStore expects a PlayerSnapshot or fields table'))
end

---@class player.PlayerStore: std.object
---@field private _snapshot      PlayerSnapshot
---@field private _subscriptions PlayerSubscription[]
---@field private _channels      table<string, PlayerChannel>
---@field private _channel_order PlayerChannel[]
---@field private _revision      integer
---@field private _notifying     boolean
---@field on_error               fun(error: any, subscription: PlayerSubscription | PlayerChannelSubscription | nil)?
---@overload fun(snapshot: PlayerSnapshot | _PlayerSnapshotOptions?, options: _PlayerStoreOptions?): self
local PlayerStore = std.class.new('PlayerStore')

---@class player._PlayerStoreOptions
---@field on_error fun(error: any, subscription: PlayerSubscription?)

---@param snapshot PlayerSnapshot | _PlayerSnapshotOptions?
---@param options  _PlayerStoreOptions?
function PlayerStore:__init(snapshot, options)
    if snapshot == nil then
        snapshot = {}
    end
    self._snapshot = normalize_snapshot(snapshot)
    self._subscriptions = {}
    self._channels = {}
    self._channel_order = {}
    self._revision = 0
    self._notifying = false
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerStore options must be a table'))
    end
    if options.on_error ~= nil and type(options.on_error) ~= 'function' then
        raise(std.TypeError('PlayerStore.on_error must be a function'))
    end
    self.on_error = options.on_error
end

---@return PlayerSnapshot
function PlayerStore:get()
    return self._snapshot:readonly() --[[@as PlayerSnapshot]]
end

---@return integer
function PlayerStore:revision()
    return self._revision
end

--- Return an internal read-only channel backed by this Store.
---@param name string
---@return PlayerChannel
function PlayerStore:channel(name)
    if type(name) ~= 'string' or name == '' then
        raise(std.TypeError('PlayerStore.channel expects a non-empty channel name'))
    end
    local existing = self._channels[name]
    if existing then
        return existing
    end
    local spec = BUILTIN_CHANNELS[name]
    if not spec then
        raise(std.ValueError('Unknown PlayerStore channel: ' .. name))
    end
    local channel = PlayerChannel(self, name, spec.derive, spec.equals)
    self._channels[name] = channel
    self._channel_order[#self._channel_order + 1] = channel
    return channel
end

--- Commit an incremental field patch against the Store's private snapshot.
--- Unchanged nested fields stay isolated from callers without full re-copying.
---@param overrides _PlayerSnapshotOptions
---@return PlayerSnapshot
function PlayerStore:patch(overrides)
    if type(overrides) ~= 'table' then
        raise(std.TypeError('PlayerStore.patch expects a fields table'))
    end
    if next(overrides) == nil then
        return self._snapshot:readonly() --[[@as PlayerSnapshot]]
    end
    return self:replace(self._snapshot:_copy_for_store(overrides))
end

---@param subscription PlayerSubscription
function PlayerStore:_remove_subscription(subscription)
    if self._notifying then
        return
    end
    for index, current in ipairs(self._subscriptions) do
        if current == subscription then
            table.remove(self._subscriptions, index)
            return
        end
    end
end

function PlayerStore:_compact_subscriptions()
    local active = {}
    for _, subscription in ipairs(self._subscriptions) do
        if subscription and subscription:is_active() then
            active[#active + 1] = subscription
        end
    end
    self._subscriptions = active
end

---@param snapshot PlayerSnapshot | PlayerSnapshotFields
---@return PlayerSnapshot
function PlayerStore:replace(snapshot)
    local next_snapshot = normalize_snapshot(snapshot)
    local previous = self._snapshot
    if next_snapshot == previous then
        return next_snapshot:readonly() --[[@as PlayerSnapshot]]
    end
    self._snapshot = next_snapshot
    self._revision = self._revision + 1

    local next_view = next_snapshot:readonly()
    local previous_view = previous:readonly()
    local count = #self._subscriptions
    local first_error = nil
    ---@type (PlayerSubscription | PlayerChannelSubscription)?
    local first_subscription = nil
    self._notifying = true
    for index = 1, count do
        local subscription = self._subscriptions[index]
        if subscription and subscription:is_active() then
            local ok, notify_error = pcall(subscription.notify, subscription, next_view, previous_view)
            if not ok and first_error == nil then
                first_error = notify_error
                first_subscription = subscription
            end
        end
    end
    self._notifying = false
    self:_compact_subscriptions()
    local channel_count = #self._channel_order
    for index = 1, channel_count do
        local channel = self._channel_order[index]
        if channel then
            local channel_error, channel_sub = channel:_publish(next_view, self._revision)
            if channel_error ~= nil and first_error == nil then
                first_error = channel_error
                first_subscription = channel_sub
            end
        end
    end
    if first_error ~= nil then
        if self.on_error then
            self.on_error(first_error, first_subscription)
        else
            raise(first_error)
        end
    end
    return next_view --[[@as PlayerSnapshot]]
end

---@param listener PlayerStoreListener
---@return PlayerSubscription
function PlayerStore:subscribe(listener)
    if type(listener) ~= 'function' then
        raise(std.TypeError('PlayerStore.subscribe expects a function'))
    end
    local subscription = PlayerSubscription({
        store = self,
        listener = listener
    })
    self._subscriptions[#self._subscriptions + 1] = subscription
    return subscription
end

---@param selector fun(snapshot: PlayerSnapshot): any?
---@param listener fun(selected: any?, previous_selected: any?, snapshot: PlayerSnapshot, previous: PlayerSnapshot)
---@param equals?  fun(left: any?, right: any?): boolean
---@return PlayerSubscription
function PlayerStore:subscribe_selector(selector, listener, equals)
    if type(selector) ~= 'function' then
        raise(std.TypeError('PlayerStore.subscribe_selector expects a selector function'))
    end
    if type(listener) ~= 'function' then
        raise(std.TypeError('PlayerStore.subscribe_selector expects a listener function'))
    end
    if equals ~= nil and type(equals) ~= 'function' then
        raise(std.TypeError('PlayerStore.subscribe_selector equals must be a function'))
    end
    local current = self._snapshot:readonly()
    local selected = selector(current)
    local subscription = PlayerSubscription({
        store = self,
        selector = selector,
        selector_listener = listener,
        equals = equals or data_equal,
        selected = selected
    })
    self._subscriptions[#self._subscriptions + 1] = subscription
    return subscription
end

---@class player._PlayerProviderOptions
---@field snapshot PlayerSnapshot
---@field store    PlayerStore?
---@field child    Widget?
---@field key      any?

---@class player.PlayerProvider: Provider
---@field snapshot PlayerSnapshot
---@field store    PlayerStore?
---@field child    Widget?
---@field key      any?
---@overload fun(options: _PlayerProviderOptions): self
local PlayerProvider = std.class.new('PlayerProvider', Provider)

---@param options _PlayerProviderOptions
function PlayerProvider:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerProvider expects an options table'))
    end
    self.key = options.key
    self.snapshot = normalize_snapshot(options.snapshot):readonly()
    self.store = options.store
    self.child = options.child
end

---@param old_widget PlayerProvider
---@return boolean
function PlayerProvider:update_should_notify(old_widget)
    return self.snapshot ~= old_widget.snapshot or self.store ~= old_widget.store
end

---@alias player.PlayerProviderDependency true | 'store'

---@class player.PlayerProviderElement: InheritedElement
---@field widget        PlayerProvider
---@field store_changed boolean
---@field dependents    table<Element, PlayerProviderDependency>
---@overload fun(widget: PlayerProvider): self
local PlayerProviderElement = std.class.new('PlayerProviderElement', InheritedElement)

---@param widget PlayerProvider
function PlayerProviderElement:__init(widget)
    InheritedElement.__init(self, widget)
    self.store_changed = false
end

---@param new_widget PlayerProvider
function PlayerProviderElement:update(new_widget)
    self.store_changed = self.widget.store ~= new_widget.store
    InheritedElement.update(self, new_widget)
end

---@param dependents Element[]?
function PlayerProviderElement:notify_dependents(dependents)
    if dependents == nil then
        dependents = {}
        for dependent in pairs(self.dependents) do
            dependents[#dependents + 1] = dependent
        end
    end
    for _, dependent in ipairs(dependents) do
        if dependent.mounted then
            if self.dependents[dependent] ~= 'store' or self.store_changed then
                dependent:dependency_changed()
            end
        else
            self.dependents[dependent] = nil
        end
    end
end

---@return PlayerProviderElement
function PlayerProvider:create_element()
    return PlayerProviderElement(self)
end

---@param context BuildContext
---@return PlayerProvider
function PlayerProvider.of(context)
    return Provider.of(
        context,
        PlayerProvider --[[@as std.class]]
    ) --[[@as PlayerProvider]]
end

---@param context BuildContext
---@return PlayerProvider?
function PlayerProvider.maybe_of(context)
    return Provider.maybe_of(
        context,
        PlayerProvider --[[@as std.class]]
    ) --[[@as PlayerProvider?]]
end

---@param context BuildContext
---@return PlayerProvider
function PlayerProvider.read(context)
    return Provider.read(
        context,
        PlayerProvider --[[@as std.class]]
    ) --[[@as PlayerProvider]]
end

---@param context BuildContext
---@return PlayerProvider?
function PlayerProvider.maybe_read(context)
    return Provider.maybe_read(
        context,
        PlayerProvider --[[@as std.class]]
    ) --[[@as PlayerProvider?]]
end

---@param context BuildContext
---@return PlayerSnapshot
function PlayerProvider.snapshot_of(context)
    return PlayerProvider.of(context).snapshot
end

---@alias player.PlayerSelectorFunction fun(snapshot: PlayerSnapshot): any?
---@alias player.PlayerSelectorBuilder fun(selected: any?, snapshot: PlayerSnapshot?, context: BuildContext): Widget?

---@class player._PlayerSelectorOptions
---@field selector PlayerSelectorFunction
---@field builder  PlayerSelectorBuilder
---@field equals?  fun(left: any?, right: any?): boolean
---@field key      any?

---@class player.PlayerSelector: StatefulWidget
---@field selector PlayerSelectorFunction
---@field builder  PlayerSelectorBuilder
---@field equals?  fun(left: any?, right: any?): boolean
---@overload fun(options: _PlayerSelectorOptions): self
local PlayerSelector = std.class.new('PlayerSelector', StatefulWidget)

---@param options _PlayerSelectorOptions
function PlayerSelector:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerSelector expects an options table'))
    end
    builder_mod.validate_callback(options.selector, 'PlayerSelector.selector')
    builder_mod.validate_callback(options.builder, 'PlayerSelector.builder')
    if options.equals ~= nil then
        builder_mod.validate_callback(options.equals, 'PlayerSelector.equals')
    end
    self.key = options.key
    self.selector = options.selector
    self.builder = options.builder
    self.equals = options.equals
end

---@class player.PlayerSelectorState: State
---@field store        PlayerStore?
---@field subscription PlayerSubscription?
---@field snapshot     PlayerSnapshot?
---@field selected     any?
---@overload fun(): self
local PlayerSelectorState = std.class.new('PlayerSelectorState', State)

function PlayerSelectorState:__init()
    State.__init(self)
    self.store = nil
    self.subscription = nil
    self.snapshot = nil
    self.selected = nil
end

---@param store PlayerStore?
function PlayerSelectorState:_attach(store)
    if self.subscription then
        self.subscription:dispose()
        self.subscription = nil
    end
    self.store = store
    if store then
        local widget = self.widget --[[@as PlayerSelector]]
        self.snapshot = store:get()
        self.selected = widget.selector(self.snapshot)
        self.subscription = store:subscribe_selector(widget.selector, function (selected, _, snapshot)
            if self:is_mounted() then
                self:set_state(function ()
                    self.selected = selected
                    self.snapshot = snapshot
                end)
            end
        end, widget.equals
        )
    end
end

---@alias player._PlayerSelectionWidget { selector?: PlayerSelectorFunction, equals?: fun(left: any?, right: any?): boolean }

---@param old_widget _PlayerSelectionWidget
function PlayerSelectorState:did_update_widget(old_widget)
    local widget = self.widget --[[@as PlayerSelector]]
    if old_widget.selector ~= widget.selector or old_widget.equals ~= widget.equals then
        self:_attach(self.store)
    end
end

---@param context BuildContext
function PlayerSelectorState:read_selection(context)
    local widget = self.widget --[[@as PlayerSelector]]
    local player_element = context:find_inherited_exact(
        PlayerProvider --[[@as std.class]]
    ) --[[@as PlayerProviderElement?]]
    local player = PlayerProvider.maybe_of(context)
    local store = player and player.store or nil
    if store and player_element then
        -- The framework clears this registration through its ordinary inherited
        -- dependency lifecycle. A later full lookup by the builder restores true.
        player_element.dependents[context] = 'store'
    end
    if store ~= self.store or store and self.subscription == nil then
        self:_attach(store)
    end
    if store then
        self.snapshot = store:get()
        self.selected = widget.selector(self.snapshot)
    else
        self.snapshot = player and player.snapshot or nil
        self.selected = nil
        if self.snapshot then
            self.selected = widget.selector(self.snapshot)
        end
    end
end

---@param context Element
---@return Widget?
function PlayerSelectorState:build(context)
    self:read_selection(context)
    local widget = self.widget --[[@as PlayerSelector]]
    return builder_mod.validate_result(widget.builder(self.selected, self.snapshot, context), 'PlayerSelector.builder')
end

function PlayerSelectorState:dispose()
    if self.subscription then
        self.subscription:dispose()
        self.subscription = nil
    end
    self.store = nil
    self.snapshot = nil
    self.selected = nil
end

---@return PlayerSelectorState
function PlayerSelector:create_state()
    return PlayerSelectorState()
end

---@alias player.PlayerChannelBuilderFunction fun(value: any?, snapshot: player.PlayerSnapshot?, context: BuildContext): Widget?

---@class player._PlayerChannelBuilderOptions
---@field channel  string
---@field fallback (fun(snapshot: player.PlayerSnapshot?): any?)?
---@field builder  player.PlayerChannelBuilderFunction
---@field key      any?

---@class player.PlayerChannelBuilder: StatefulWidget
---@field channel  string
---@field fallback (fun(snapshot: player.PlayerSnapshot?): any?)?
---@field builder  player.PlayerChannelBuilderFunction
---@overload fun(options: _PlayerChannelBuilderOptions): self
local PlayerChannelBuilder = std.class.new('PlayerChannelBuilder', StatefulWidget)

---@param options _PlayerChannelBuilderOptions
function PlayerChannelBuilder:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerChannelBuilder expects an options table'))
    end
    if type(options.channel) ~= 'string' or options.channel == '' then
        raise(std.ValueError('PlayerChannelBuilder.channel must be non-empty'))
    end
    if options.fallback ~= nil then
        builder_mod.validate_callback(options.fallback, 'PlayerChannelBuilder.fallback')
    end
    builder_mod.validate_callback(options.builder, 'PlayerChannelBuilder.builder')
    self.key = options.key
    self.channel = options.channel
    self.fallback = options.fallback
    self.builder = options.builder
end

---@class player.PlayerChannelBuilderState: State
---@field store        PlayerStore?
---@field channel_name string?
---@field subscription PlayerChannelSubscription?
---@field snapshot     PlayerSnapshot?
---@field value        any?
---@overload fun(): self
local PlayerChannelBuilderState = std.class.new('PlayerChannelBuilderState', State)

function PlayerChannelBuilderState:__init()
    State.__init(self)
    self.store = nil
    self.channel_name = nil
    self.subscription = nil
    self.snapshot = nil
    self.value = nil
end

---@param store        PlayerStore?
---@param channel_name string
function PlayerChannelBuilderState:_attach(store, channel_name)
    if self.subscription then
        self.subscription:dispose()
        self.subscription = nil
    end
    self.store = store
    self.channel_name = channel_name
    if store then
        local channel = store:channel(channel_name)
        self.snapshot = store:get()
        self.value = channel:get()
        self.subscription = channel:subscribe(function (next_value)
            if self:is_mounted() then
                self:set_state(function ()
                    self.value = next_value
                    self.snapshot = store:get()
                end)
            end
        end)
    end
end

---@param old_widget PlayerChannelBuilder
function PlayerChannelBuilderState:did_update_widget(old_widget)
    local widget = self.widget --[[@as PlayerChannelBuilder]]
    if old_widget.channel ~= widget.channel and self.store then
        self:_attach(self.store, widget.channel)
    end
end

---@param context Element
function PlayerChannelBuilderState:read_channel(context)
    local widget = self.widget --[[@as PlayerChannelBuilder]]
    local channel_name = widget.channel
    local player_element = context:find_inherited_exact(
        PlayerProvider --[[@as std.class]]
    ) --[[@as PlayerProviderElement?]]
    local player = PlayerProvider.maybe_of(context)
    local store = player and player.store or nil
    if store and player_element then
        player_element.dependents[context] = 'store'
    end
    if store ~= self.store or channel_name ~= self.channel_name or (store and self.subscription == nil) then
        self:_attach(store, channel_name)
    end
    if store then
        self.snapshot = store:get()
        self.value = store:channel(channel_name):get()
    else
        self.snapshot = player and player.snapshot or nil
        if self.snapshot then
            local spec = BUILTIN_CHANNELS[channel_name]
            local derive = widget.fallback or (spec and spec.derive)
            self.value = derive and derive(self.snapshot) or nil
        else
            self.value = nil
        end
    end
end

---@param context Element
---@return Widget?
function PlayerChannelBuilderState:build(context)
    self:read_channel(context)
    local widget = self.widget --[[@as PlayerChannelBuilder]]
    return builder_mod.validate_result(
        widget.builder(self.value, self.snapshot, context), 'PlayerChannelBuilder.builder'
    )
end

function PlayerChannelBuilderState:dispose()
    if self.subscription then
        self.subscription:dispose()
        self.subscription = nil
    end
    self.store = nil
    self.channel_name = nil
    self.snapshot = nil
    self.value = nil
end

---@return PlayerChannelBuilderState
function PlayerChannelBuilder:create_state()
    return PlayerChannelBuilderState()
end

---@alias player.PlayerCapabilityBuilder fun(info: player.CapabilityInfo, snapshot: player.PlayerSnapshot, context: BuildContext): Widget?

---@class player._PlayerCapabilityOptions
---@field name    string
---@field builder PlayerCapabilityBuilder
---@field key     any?

---@class player.PlayerCapability: StatelessWidget
---@field name    string
---@field builder PlayerCapabilityBuilder
---@overload fun(options: _PlayerCapabilityOptions): self
local PlayerCapability = std.class.new('PlayerCapability', StatelessWidget)

---@param options _PlayerCapabilityOptions
function PlayerCapability:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerCapability expects an options table'))
    end
    if type(options.name) ~= 'string' or options.name == '' then
        raise(std.ValueError('PlayerCapability.name must be non-empty'))
    end
    builder_mod.validate_callback(options.builder, 'PlayerCapability.builder')
    self.key = options.key
    self.name = options.name
    self.builder = options.builder
end

---@param context BuildContext
---@return Widget?
function PlayerCapability:build(context)
    local provider = PlayerProvider.of(context)
    local snapshot = provider.snapshot
    local info = snapshot:capability(self.name)
    return builder_mod.validate_result(self.builder(info, snapshot, context), 'PlayerCapability.builder')
end

---@class player._PlayerScopeOptions
---@field store PlayerStore
---@field child Widget?
---@field key   any?

---@class player.PlayerScopeState: State
---@field snapshot     PlayerSnapshot
---@field subscription PlayerSubscription?
---@overload fun(): self
local PlayerScopeState = std.class.new('PlayerScopeState', State)

function PlayerScopeState:__init()
    std.super(PlayerScopeState, self, State).__init(self)
    self.snapshot = nil
    self.subscription = nil
end

---@param store PlayerStore
function PlayerScopeState:_attach_store(store)
    if self.subscription then
        self.subscription:dispose()
    end
    self.snapshot = store:get()
    self.subscription = store:subscribe(function (snapshot)
        if self:is_mounted() then
            self:set_state(function ()
                self.snapshot = snapshot
            end)
        end
    end)
end

function PlayerScopeState:init_state()
    local scope = self.widget --[[@as PlayerScope]]
    self:_attach_store(scope.store)
end

---@param old_widget StatefulWidget
function PlayerScopeState:did_update_widget(old_widget)
    local old_scope = old_widget --[[@as PlayerScope]]
    local scope = self.widget --[[@as PlayerScope]]
    if old_scope.store ~= scope.store then
        self:_attach_store(scope.store)
    end
end

function PlayerScopeState:dispose()
    if self.subscription then
        self.subscription:dispose()
        self.subscription = nil
    end
end

---@param context BuildContext
---@return Widget
function PlayerScopeState:build(context)
    local scope = self.widget --[[@as PlayerScope]]
    return PlayerProvider({
        store = scope.store,
        snapshot = self.snapshot,
        child = scope.child
    })
end

---@class player.PlayerScope: StatefulWidget
---@field store PlayerStore
---@field child Widget?
---@field key   any?
---@overload fun(options: _PlayerScopeOptions): self
local PlayerScope = std.class.new('PlayerScope', StatefulWidget)

---@param options _PlayerScopeOptions
function PlayerScope:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerScope expects an options table'))
    end
    if not std.isinstance(options.store, PlayerStore) then
        raise(std.TypeError('PlayerScope.store must be a PlayerStore'))
    end
    self.key = options.key
    self.store = options.store
    self.child = options.child
end

---@return PlayerScopeState
function PlayerScope:create_state()
    return PlayerScopeState()
end

---@return Widget[]
function PlayerScope:child_widgets()
    return self.child and { self.child } or {}
end

M.PlayerSnapshot = PlayerSnapshot
M.PlayerSubscription = PlayerSubscription
M.PlayerChannelSubscription = PlayerChannelSubscription
M.PlayerChannel = PlayerChannel
M.PlayerStore = PlayerStore
M.PlayerProvider = PlayerProvider
M.PlayerCapability = PlayerCapability
M.PlayerScopeState = PlayerScopeState
M.PlayerScope = PlayerScope
M.PlayerSelector = PlayerSelector
M.PlayerSelectorState = PlayerSelectorState
M.PlayerChannelBuilder = PlayerChannelBuilder
M.PlayerChannelBuilderState = PlayerChannelBuilderState

return M
