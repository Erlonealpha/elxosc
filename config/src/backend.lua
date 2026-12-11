-- Pluggable configuration persistence backend abstraction and in-memory implementation.
-- Pure data layer: zero mpv and zero UI/Widget dependencies.

---@namespace elxosc
---@using elxosc
---@using elxosc.config

local std = require 'elxlibs.std'

local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local type = type
local raise = std.raise

---@class mod.config.src.backend
local M = {}

---@class config.ConfigSavePayload
---@field storage_id?     string
---@field values          table<string, ConfigValue>
---@field formatted       table<string, string>
---@field dirty_values    table<string, ConfigValue>
---@field dirty_formatted table<string, string>
---@field removed         table<string, true>
---@field items           table<string, ConfigItem>

---@class config.ConfigBackendLike
---@field load fun(self: any): table<string, string>, ConfigDiagnostic[]
---@field save fun(self: any, payload: ConfigSavePayload): boolean, string?

---@alias config.ConfigBackendSpec ConfigBackend | ConfigBackendLike

---@param value any
---@return boolean
function M.is_backend(value)
    return type(value) == 'table' and type(value.load) == 'function' and type(value.save) == 'function'
end

---@class config.ConfigBackend: std.object
---@overload fun(): self
local ConfigBackend = std.class.new('ConfigBackend')

function ConfigBackend:__init()
end

---@return table<string, string> raw_map
---@return ConfigDiagnostic[] diagnostics
function ConfigBackend:load()
    raise(std.NotImplementedError('ConfigBackend:load must be implemented by subclasses'))
end

---@param payload ConfigSavePayload
---@return boolean ok
---@return string? err
function ConfigBackend:save(payload)
    raise(std.NotImplementedError('ConfigBackend:save must be implemented by subclasses'))
end

---@class config._MemoryBackendOptions
---@field initial?   table<string, any>
---@field fail_load? string
---@field fail_save? string

---@class config.MemoryBackend: ConfigBackend
---@field save_count    integer
---@field load_count    integer
---@field fail_load     string?
---@field fail_save     string?
---@field last_payload  ConfigSavePayload?
---@field private _data table<string, string>
---@overload fun(options?: _MemoryBackendOptions): self
local MemoryBackend = std.class.new('MemoryBackend', ConfigBackend)

---@param options _MemoryBackendOptions?
function MemoryBackend:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('MemoryBackend expects an options table'))
    end
    options = options or {}
    self.save_count = 0
    self.load_count = 0
    self.fail_load = options.fail_load
    self.fail_save = options.fail_save
    self.last_payload = nil
    self._data = {}
    if options.initial ~= nil then
        if type(options.initial) ~= 'table' then
            raise(std.TypeError('MemoryBackend.initial must be a table'))
        end
        for key, value in pairs(options.initial) do
            if type(key) ~= 'string' then
                raise(std.TypeError('MemoryBackend.initial keys must be strings'))
            end
            self._data[key] = tostring(value)
        end
    end
end

---@return table<string, string> raw_map
---@return ConfigDiagnostic[] diagnostics
function MemoryBackend:load()
    self.load_count = self.load_count + 1
    if self.fail_load ~= nil then
        return {}, {
                {
                    level = 'error',
                    code = 'backend_load_failed',
                    message = tostring(self.fail_load)
                }
            }
    end
    local copy = {}
    for key, value in pairs(self._data) do
        copy[key] = value
    end
    return copy, {}
end

---@param payload ConfigSavePayload
---@return boolean ok
---@return string? err
function MemoryBackend:save(payload)
    if type(payload) ~= 'table' then
        raise(std.TypeError('MemoryBackend:save expects a save payload table'))
    end
    if self.fail_save ~= nil then
        return false, tostring(self.fail_save)
    end
    local next_data = {}
    for key, value in pairs(self._data) do
        next_data[key] = value
    end
    for key in pairs(payload.removed or {}) do
        next_data[key] = nil
        local item = payload.items and payload.items[key]
        if item then
            for _, alias in ipairs(item:get_aliases()) do
                next_data[alias] = nil
            end
        end
    end
    for key, formatted in pairs(payload.dirty_formatted or payload.formatted or {}) do
        local item = payload.items and payload.items[key]
        if item then
            for _, alias in ipairs(item:get_aliases()) do
                next_data[alias] = nil
            end
        end
        next_data[key] = formatted
    end
    self._data = next_data
    self.save_count = self.save_count + 1
    self.last_payload = payload
    return true, nil
end

---@return table<string, string>
function MemoryBackend:snapshot()
    local copy = {}
    for key, value in pairs(self._data) do
        copy[key] = value
    end
    return copy
end

M.ConfigBackend = ConfigBackend
M.MemoryBackend = MemoryBackend

return M
