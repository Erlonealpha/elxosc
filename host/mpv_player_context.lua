-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- mpv property bridge for the host-independent PlayerStore.

---@namespace elxosc
---@using elxosc
---@using elxosc.host

local mp = require 'mp'

local std = require 'elxlibs.std'
local player_context = require 'player.src.context'

local tonumber = tonumber
local math = math
local tostring = tostring
local type = type
local pcall = pcall
local next = next
local string = string
local ipairs = ipairs
local pairs = pairs
local raise = std.raise
local PlayerSnapshot = player_context.PlayerSnapshot
local PlayerStore = player_context.PlayerStore

---@class mod.host.mpv_player_context
local M = {}

local DEFAULT_PLAYER_PROPERTIES = {
    { name = 'pause', field = 'pause' }, { name = 'eof-reached', field = 'eof_reached' },
    { name = 'seeking', field = 'seeking' }, { name = 'paused-for-cache', field = 'buffering' },
    { name = 'media-title', field = 'media_title' }, { name = 'filename', field = 'filename' },
    { name = 'path', field = 'path' }, { name = 'metadata', field = 'metadata' },
    { name = 'file-size', field = 'file_size' }, { name = 'time-pos', field = 'time_pos' },
    { name = 'duration', field = 'duration' }, { name = 'percent-pos', field = 'percent_pos' },
    { name = 'playtime-remaining', field = 'playtime_remaining' },
    { name = 'demuxer-cache-duration', field = 'buffered_duration' },
    { name = 'demuxer-cache-state', field = 'cache_state' }, { name = 'playlist-pos', field = 'playlist_pos' },
    { name = 'playlist-count', field = 'playlist_count' }, { name = 'chapter', field = 'chapter' },
    { name = 'chapter-list', field = 'chapter_list' }, { name = 'track-list', field = 'track_list' },
    { name = 'fullscreen', field = 'fullscreen' }, { name = 'border', field = 'border' },
    { name = 'title-bar', field = 'title_bar' }, { name = 'window-maximized', field = 'window_maximized' },
    { name = 'ontop', field = 'ontop' }, { name = 'idle-active', field = 'idle_active' },
    { name = 'mute', field = 'mute' }, { name = 'volume', field = 'volume' },
    { name = 'volume-max', field = 'volume_max' }, { name = 'loop-file', field = 'loop_file' }
}

---@class host.PropertyBooleanFields
local BOOLEAN_FIELDS = {
    pause = true,
    eof_reached = true,
    seeking = true,
    buffering = true,
    fullscreen = true,
    border = true,
    title_bar = true,
    window_maximized = true,
    ontop = true,
    idle_active = true,
    mute = true,
    loop_file = true
}

---@class host.PropertyTableFields
local TABLE_FIELDS = {
    cache_state = true,
    metadata = true,
    chapter_list = true,
    track_list = true
}

---@param value string | any?
---@return number?
local function normalize_number(value)
    if value == nil then
        return nil
    end
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge or value == -math.huge then
        return nil
    end
    return value
end

---@param value any
---@return string?
local function normalize_text(value)
    if value == nil then
        return nil
    end
    value = tostring(value)
    return value ~= '' and value or nil
end

---@param value boolean | 'yes' | 'no' | 'true' | 'false' | any
---@return boolean?
local function normalize_boolean(value)
    if value == nil then
        return nil
    end
    if type(value) == 'boolean' then
        return value
    end
    if value == 'yes' or value == 'true' or value == 1 then
        return true
    end
    if value == 'no' or value == 'false' or value == 0 then
        return false
    end
    return nil
end

---@param field string
---@param value any
---@return boolean | string | table | number?
---@overload fun(field: string, value: nil): nil
---@overload fun(field: keyof PropertyBooleanFields, value: boolean): boolean
---@overload fun(field: keyof PropertyTableFields, value: table): table
local function normalize_property(field, value)
    if BOOLEAN_FIELDS[field] then
        return normalize_boolean(value)
    end
    if field == 'media_title' or field == 'filename' or field == 'path' then
        return normalize_text(value)
    end
    if TABLE_FIELDS[field] then
        return value
    end
    return normalize_number(value)
end

---@param payload table | string | number?
---@param height  number | string?
---@return table?
---@overload fun(payload: table, height: any): table
local function parse_thumbfast_info(payload, height)
    if type(payload) == 'table' then
        return payload
    end
    if type(payload) == 'string' and mp.utils and type(mp.utils.parse_json) == 'function' then
        local ok, parsed = pcall(mp.utils.parse_json, payload)
        if ok and type(parsed) == 'table' then
            return parsed
        end
    end
    local width = tonumber(payload)
    local parsed_height = tonumber(height)
    if width and parsed_height then
        return { width = width, height = parsed_height }
    end
    return nil
end

---@param payload table | string | any
---@return table?
---@overload fun(payload: table): table
local function parse_json_table(payload)
    if type(payload) == 'table' then
        return payload
    end
    if type(payload) == 'string' and mp.utils and type(mp.utils.parse_json) == 'function' then
        local ok, parsed = pcall(mp.utils.parse_json, payload)
        if ok and type(parsed) == 'table' then
            return parsed
        end
    end
    return nil
end

---@class host.MpPropertySubscription: std.object
---@field _active      boolean
---@field _callback    fun(name: string, value: any)?
---@field _owner       MpPlayerContext?
---@field name         string
---@field _batch_group table?
---@overload fun(owner: MpPlayerContext, name: string, callback: fun(name: string, value: any)): self
local MpPropertySubscription = std.class.new('MpPropertySubscription')

---@param owner    MpPlayerContext
---@param name     string
---@param callback fun(name: string, value: any)
function MpPropertySubscription:__init(owner, name, callback)
    self._owner = owner
    self.name = name
    self._active = true
    self._callback = callback
    self._batch_group = nil
end

---@return boolean disposed
function MpPropertySubscription:dispose()
    if not self._active then
        return false
    end
    self._active = false
    local callback = self._callback
    local owner = self._owner
    self._callback = nil
    self._owner = nil
    if owner then
        owner:_remove_property(self.name, self)
    end
    if callback then
        mp.unobserve_property(callback)
    end
    return true
end

---@class host.MpCapabilitySubscription: std.object
---@field _active boolean
---@field _owner  MpPlayerContext?
---@field name    string
---@field _handle any
---@overload fun(owner: MpPlayerContext, name: string): self
local MpCapabilitySubscription = std.class.new('MpCapabilitySubscription')

---@param owner MpPlayerContext
---@param name  string
function MpCapabilitySubscription:__init(owner, name)
    self._active = true
    self._owner = owner
    self.name = name
    self._handle = nil
end

---@param handle any
function MpCapabilitySubscription:set_handle(handle)
    self._handle = handle
end

---@return boolean disposed
function MpCapabilitySubscription:dispose()
    if not self._active then
        return false
    end
    self._active = false
    local owner = self._owner
    local handle = self._handle
    self._owner = nil
    self._handle = nil
    if owner then
        owner:_remove_capability(self.name, self)
    end
    if type(handle) == 'function' then
        handle()
    elseif type(handle) == 'table' and type(handle.dispose) == 'function' then
        handle:dispose()
    elseif type(handle) == 'table' and type(handle.stop) == 'function' then
        handle:stop()
    end
    return true
end

---@return boolean
function MpCapabilitySubscription:is_active()
    return self._active
end

---@return boolean
function MpPropertySubscription:is_active()
    return self._active
end

---@class host.MpPlayerContextOptions
---@field on_error fun(name: string, error: any)?

---@class host.MpPlayerContext: std.object
---@field store          player.PlayerStore
---@field on_error       fun(name: string, error: any)?
---@field _properties    table<string, MpPropertySubscription>
---@field _batches       table<table, true>
---@field _capabilities  table<string, MpCapabilitySubscription>
---@field _async_handles table<function, true>
---@field _disposed      boolean
---@overload fun(store: player.PlayerStore, options: MpPlayerContextOptions?): self
local MpPlayerContext = std.class.new('MpPlayerContext')

---@param name         string
---@param subscription MpPropertySubscription
function MpPlayerContext:_remove_property(name, subscription)
    if self._properties[name] == subscription then
        self._properties[name] = nil
    end
    local group = subscription._batch_group
    if group then
        group.subscriptions[name] = nil
        if next(group.subscriptions) == nil then
            group.disposed = true
            if group.timer and type(group.timer.kill) == 'function' then
                group.timer:kill()
            end
            self._batches[group] = nil
        end
    end
end

---@param name         string
---@param subscription MpCapabilitySubscription
function MpPlayerContext:_remove_capability(name, subscription)
    if self._capabilities[name] == subscription then
        self._capabilities[name] = nil
    end
end

---@param store   player.PlayerStore
---@param options MpPlayerContextOptions?
function MpPlayerContext:__init(store, options)
    if not std.isinstance(store, PlayerStore) then
        raise(std.TypeError('MpPlayerContext expects a PlayerStore'))
    end
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('MpPlayerContext options must be a table'))
    end
    self.store = store
    self.on_error = options.on_error
    self._properties = {}
    self._batches = {}
    self._capabilities = {}
    self._async_handles = {}
    self._disposed = false
end

---@param cancel fun()
---@return fun()
function MpPlayerContext:register_async(cancel)
    if self._disposed then
        return function () end
    end
    if type(cancel) ~= 'function' then
        raise(std.TypeError('MpPlayerContext.register_async expects a cancel function'))
    end
    self._async_handles[cancel] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._async_handles[cancel] = nil
        return true
    end
end

---@param snapshot player.PlayerSnapshot | player.PlayerSnapshotFields
---@return player.PlayerSnapshot
function MpPlayerContext:publish(snapshot)
    if self._disposed then
        raise(std.RuntimeError('MpPlayerContext is disposed'))
    end
    return self.store:replace(snapshot)
end

---@param name       string
---@param transform? fun(value: any, current: player.PlayerSnapshot): player.PlayerSnapshot | player.PlayerSnapshotFields?
---@return MpPropertySubscription
function MpPlayerContext:observe(name, transform)
    if self._disposed then
        raise(std.RuntimeError('MpPlayerContext is disposed'))
    end
    if type(name) ~= 'string' or name == '' then
        raise(std.ValueError('MpPlayerContext property name must be a non-empty string'))
    end
    if self._properties[name] then
        raise(std.RuntimeError(string.format("MpPlayerContext property '%s' is already observed", name)))
    end
    if transform ~= nil and type(transform) ~= 'function' then
        raise(std.TypeError('MpPlayerContext transform must be a function'))
    end

    local callback
    local subscription
    callback = function (property_name, value)
        if self._disposed or (subscription and not subscription:is_active()) then
            return
        end
        local make_snapshot = transform
            or function (next_value, current)
                return current:copy({ [property_name] = next_value })
            end
        local ok, transformed = pcall(make_snapshot, value, self.store:get())
        ---@type player.PlayerSnapshot | player.PlayerSnapshotFields?
        local next_snapshot = transformed
        if not ok then
            if self.on_error then
                self.on_error(property_name, next_snapshot)
            end
            return
        end
        if next_snapshot == nil then
            return
        end
        local replaced, replace_error = pcall(function ()
            self.store:replace(next_snapshot)
        end)
        if not replaced and self.on_error then
            self.on_error(property_name, replace_error)
        end
    end

    mp.observe_property(name, 'native', callback)
    subscription = MpPropertySubscription(self, name, callback)
    self._properties[name] = subscription
    return subscription
end

---@class host.MpBatchPropertyDefinition
---@field name      string                mpv property name
---@field field     string                player.PlayerSnapshot field name
---@field normalize fun(value: any): any?

---@param definitions MpBatchPropertyDefinition[]
---@return MpPropertySubscription[]
function MpPlayerContext:observe_batch(definitions)
    if self._disposed then
        raise(std.RuntimeError('MpPlayerContext is disposed'))
    end
    if type(definitions) ~= 'table' or #definitions == 0 then
        raise(std.TypeError('MpPlayerContext.observe_batch expects definitions'))
    end

    local group = {
        subscriptions = {},
        definitions = {},
        pending_names = {},
        pending_values = {},
        timer = nil,
        disposed = false
    }
    local seen = {}
    for _, definition in ipairs(definitions) do
        if type(definition) ~= 'table' or type(definition.name) ~= 'string' or definition.name == ''
            or type(definition.field) ~= 'string' or definition.field == '' then
            raise(std.TypeError('MpPlayerContext batch definitions need name and field'))
        end
        if seen[definition.name] or self._properties[definition.name] then
            raise(std.RuntimeError(string.format("MpPlayerContext property '%s' is already observed", definition.name)))
        end
        if definition.normalize ~= nil and type(definition.normalize) ~= 'function' then
            raise(std.TypeError('MpPlayerContext batch normalize must be a function'))
        end
        seen[definition.name] = true
        group.definitions[#group.definitions + 1] = definition
    end

    local function flush()
        group.timer = nil
        if group.disposed or self._disposed then
            return
        end
        local pending_names = group.pending_names
        local pending_values = group.pending_values
        group.pending_names = {}
        group.pending_values = {}

        local fields = {}
        local error_name
        local error_value
        for _, definition in ipairs(group.definitions) do
            if pending_names[definition.name] then
                ---@type fun(value: any): any?
                local normalize = definition.normalize
                    or function (value)
                        return value
                    end
                local ok, value = pcall(normalize, pending_values[definition.name])
                if not ok then
                    error_name = definition.name
                    error_value = value
                    break
                end
                fields[definition.field] = value
            end
        end
        if error_name then
            if self.on_error then
                self.on_error(error_name, error_value)
            end
            return
        end
        if next(fields) == nil then
            return
        end
        local ok, replace_error = pcall(function ()
            self.store:replace(self.store:get():copy(fields))
        end)
        if not ok and self.on_error then
            self.on_error('batch', replace_error)
        end
    end

    local function schedule()
        if group.timer or group.disposed or self._disposed then
            return
        end
        if type(mp.add_timeout) == 'function' then
            group.timer = mp.add_timeout(0, flush)
        else
            flush()
        end
    end

    self._batches[group] = true
    local subscriptions = {}
    for _, definition in ipairs(group.definitions) do
        local property_name = definition.name
        local callback
        callback = function (_, value)
            local subscription = group.subscriptions[property_name]
            if group.disposed or self._disposed or not subscription or not subscription:is_active() then
                return
            end
            group.pending_names[property_name] = true
            group.pending_values[property_name] = value
            schedule()
        end
        mp.observe_property(property_name, 'native', callback)
        local subscription = MpPropertySubscription(self, property_name, callback)
        subscription._batch_group = group
        group.subscriptions[property_name] = subscription
        self._properties[property_name] = subscription
        subscriptions[#subscriptions + 1] = subscription
    end
    return subscriptions
end

--- Observe the stable playback fields consumed by the default player shell.
--- The method remains host-side; widgets only receive the immutable snapshot.
---@param options? { batch: boolean? }
---@return MpPropertySubscription[]
function MpPlayerContext:observe_default_properties(options)
    options = options or {}
    if options.batch == true then
        local definitions = {}
        for _, definition in ipairs(DEFAULT_PLAYER_PROPERTIES) do
            definitions[#definitions + 1] = {
                name = definition.name,
                field = definition.field,
                normalize = function (value)
                    return normalize_property(definition.field, value)
                end
            }
        end
        return self:observe_batch(definitions)
    end
    local subscriptions = {}
    for _, definition in ipairs(DEFAULT_PLAYER_PROPERTIES) do
        subscriptions[#subscriptions + 1] = self:observe(definition.name, function (value, current)
            ---@diagnostic disable-next-line: param-type-mismatch
            return current:copy({
                [definition.field] = normalize_property(definition.field, value)
            })
        end)
    end
    return subscriptions
end

--- Fence Timeline interactions to one load, including reloads of the same path.
function MpPlayerContext:observe_media_lifecycle()
    ---@param event { event: string }
    local function on_media_event(event)
        local snapshot = self.store:get()
        local loaded = event.event == 'file-loaded'
        local generation = tonumber(snapshot:get('media_generation')) or 0
        if not loaded then
            generation = generation + 1
        end
        self.store:replace(snapshot:copy({ media_generation = generation, media_loaded = loaded }))
    end
    self:register_async(function ()
        mp.unregister_event(on_media_event)
    end)
    mp.register_event('start-file', on_media_event)
    mp.register_event('end-file', on_media_event)
    mp.register_event('file-loaded', on_media_event)
end

---@param name          string
---@param status        player.CapabilityStatus
---@param detail        string?
---@param error_message string?
function MpPlayerContext:set_capability(name, status, detail, error_message)
    if self._disposed then
        raise(std.RuntimeError('MpPlayerContext is disposed'))
    end
    if type(name) ~= 'string' or name == '' then
        raise(std.ValueError('MpPlayerContext capability name must be non-empty'))
    end
    if status ~= 'available' and status ~= 'unavailable' and status ~= 'loading' and status ~= 'error' then
        raise(std.ValueError('MpPlayerContext capability status is invalid'))
    end
    if detail ~= nil and type(detail) ~= 'string' then
        raise(std.TypeError('MpPlayerContext capability detail must be a string'))
    end
    if error_message ~= nil and type(error_message) ~= 'string' then
        raise(std.TypeError('MpPlayerContext capability error must be a string'))
    end
    local current = self.store:get()
    local next_capabilities = current:to_table().capabilities or {}
    next_capabilities[name] = { status = status, detail = detail, error = error_message }
    return self.store:replace(current:copy({ capabilities = next_capabilities }))
end

---@class host.MpCapabilityAdapter
---@field start fun(report: fun(status: player.CapabilityStatus, detail: string?, error: string?)): any

---@param name    string
---@param adapter MpCapabilityAdapter | fun(report: fun(status: player.CapabilityStatus, detail: string?, error: string?)): any
---@return MpCapabilitySubscription
function MpPlayerContext:observe_capability(name, adapter)
    if self._disposed then
        raise(std.RuntimeError('MpPlayerContext is disposed'))
    end
    if type(name) ~= 'string' or name == '' then
        raise(std.ValueError('MpPlayerContext capability name must be non-empty'))
    end
    if self._capabilities[name] then
        raise(std.RuntimeError(string.format("MpPlayerContext capability '%s' is already observed", name)))
    end
    local start = type(adapter) == 'function' and adapter or type(adapter) == 'table' and adapter.start or nil
    if type(start) ~= 'function' then
        raise(std.TypeError('MpPlayerContext capability adapter needs a start function'))
    end

    local subscription = MpCapabilitySubscription(self, name)
    self._capabilities[name] = subscription
    self:set_capability(name, 'loading', 'starting')

    local function report(status, detail, error_message)
        if self._disposed or not subscription:is_active() then
            return
        end
        if status ~= 'available' and status ~= 'unavailable' and status ~= 'loading' and status ~= 'error' then
            local invalid = 'adapter reported invalid capability status: ' .. tostring(status)
            pcall(self.set_capability, self, name, 'error', 'adapter failed', invalid)
            if self.on_error then
                self.on_error(name, invalid)
            end
            return
        end
        local ok, report_error = pcall(function ()
            self:set_capability(name, status, detail, error_message)
        end)
        if not ok and self.on_error then
            self.on_error(name, report_error)
        end
    end

    local ok, handle = pcall(start, report)
    if not ok then
        report('error', 'adapter failed', tostring(handle))
    elseif handle ~= nil and type(handle) ~= 'function'
        and not (type(handle) == 'table' and (type(handle.dispose) == 'function' or type(handle.stop) == 'function')) then
        report('error', 'adapter returned an invalid handle', 'invalid disposable')
    else
        subscription:set_handle(handle)
    end
    return subscription
end

--- Observe the optional thumbfast script without making it a core dependency.
--- thumbfast announces its dimensions through the `thumbfast-info` script
--- message; the timeout turns a missing script into an explicit fallback state.
---@return MpCapabilitySubscription
function MpPlayerContext:observe_thumbfast()
    return self:observe_capability('thumbfast', function (report)
        local timeout
        local function kill_timeout()
            if timeout and type(timeout.kill) == 'function' then
                timeout:kill()
                timeout = nil
            end
        end
        local callback
        callback = function (payload, height)
            local info = parse_thumbfast_info(payload, height)
            if info == nil then
                kill_timeout()
                report('error', 'invalid thumbfast-info', 'invalid thumbnail information')
                return
            end
            local width = tonumber(info.width)
            local info_height = tonumber(info.height)
            kill_timeout()
            if info.disabled == true or info.available == false then
                report('unavailable', 'thumbfast unavailable')
            elseif width and width > 0 and info_height and info_height > 0 then
                report('available', string.format('%dx%d', width, info_height))
            else
                report('unavailable', 'thumbnail information unavailable')
            end
        end
        if type(mp.register_script_message) ~= 'function' then
            report('unavailable', 'script messages unavailable')
            return
        end
        mp.register_script_message('thumbfast-info', callback)
        if type(mp.add_timeout) == 'function' then
            timeout = mp.add_timeout(2, function ()
                timeout = nil
                report('unavailable', 'thumbfast script not installed')
            end)
        end
        return function ()
            kill_timeout()
            if type(mp.unregister_script_message) == 'function' then
                mp.unregister_script_message('thumbfast-info')
            end
        end
    end)
end

--- Probe the optional yt-dlp executable through mpv's async subprocess API.
--- The core only receives capability state; it never launches a subprocess.
---@return MpCapabilitySubscription
function MpPlayerContext:observe_yt_dlp()
    return self:observe_capability('yt_dlp', function (report)
        if type(mp.command_native_async) ~= 'function' then
            report('unavailable', 'async subprocess API unavailable')
            return
        end
        local finished = false
        local request = mp.command_native_async({
            name = 'subprocess',
            args = { 'yt-dlp', '--version' },
            playback_only = false,
            capture_stdout = true,
            capture_stderr = true
        },
            function (success, result, error_message)
                if finished then
                    return
                end
                finished = true
                if success and type(result) == 'table' and (result.status == nil or result.status == 0) then
                    local version = type(result.stdout) == 'string' and result.stdout:gsub('%s+$', '') or nil
                    report('available', version ~= '' and version or 'yt-dlp available')
                else
                    report('error', 'yt-dlp probe failed', tostring(error_message or 'not installed'))
                end
            end)
        return function ()
            finished = true
            if request ~= nil and type(mp.abort_async_command) == 'function' then
                mp.abort_async_command(request)
            end
        end
    end)
end

--- Observe the optional SponsorBlock script message. Segments are stored as
--- capability data and never rewrite the user's chapter list.
---@return MpCapabilitySubscription
function MpPlayerContext:observe_sponsorblock()
    return self:observe_capability('sponsorblock', function (report)
        local finished = false
        local timeout
        local function cleanup()
            if timeout and type(timeout.kill) == 'function' then
                timeout:kill()
                timeout = nil
            end
            if type(mp.unregister_script_message) == 'function' then
                mp.unregister_script_message('sponsorblock-done')
            end
        end
        local callback = function (payload)
            if finished then
                return
            end
            local data = parse_json_table(payload)
            local segments = data and (data.segments or data)
            if type(segments) ~= 'table' then
                finished = true
                cleanup()
                report('error', 'invalid SponsorBlock data', 'invalid segment payload')
                return
            end
            local current = self.store:get()
            self.store:replace(current:copy({ sponsor_segments = segments }))
            finished = true
            cleanup()
            report('available', tostring(#segments) .. ' segments')
        end
        if type(mp.register_script_message) ~= 'function' then
            report('unavailable', 'script messages unavailable')
            finished = true
            return
        end
        mp.register_script_message('sponsorblock-done', callback)
        if type(mp.add_timeout) == 'function' then
            timeout = mp.add_timeout(0.5, function ()
                if not finished then
                    finished = true
                    cleanup()
                    report('unavailable', 'SponsorBlock script not installed')
                end
            end)
        end
        return function ()
            finished = true
            cleanup()
        end
    end)
end

---@param name string
---@return MpPropertySubscription?
function MpPlayerContext:subscription(name)
    return self._properties[name]
end

---@param name string
---@return MpCapabilitySubscription?
function MpPlayerContext:capability_subscription(name)
    return self._capabilities[name]
end

---@return boolean disposed
function MpPlayerContext:dispose()
    if self._disposed then
        return false
    end
    self._disposed = true
    local async_handles = self._async_handles
    self._async_handles = {}
    for cancel in pairs(async_handles) do
        pcall(cancel)
    end
    local subscriptions = {}
    for name, subscription in pairs(self._properties) do
        subscriptions[#subscriptions + 1] = subscription
        self._properties[name] = nil
    end
    for _, subscription in ipairs(subscriptions) do
        subscription:dispose()
    end
    local capabilities = {}
    for name, subscription in pairs(self._capabilities) do
        capabilities[#capabilities + 1] = subscription
        self._capabilities[name] = nil
    end
    for _, subscription in ipairs(capabilities) do
        subscription:dispose()
    end
    return true
end

M.MpPropertySubscription = MpPropertySubscription
M.MpCapabilitySubscription = MpCapabilitySubscription
M.MpPlayerContext = MpPlayerContext

return M
