-- mpv / mpv.net host configuration bridge: probes runtime defaults, detects
-- mpv.net frontend, mounts `~~/mpv.conf` and conditional `~~/mpvnet.conf`, and
-- hot-syncs runtime-mutable `mpv.*` options via `mp.set_property_native`.

---@namespace elxosc
---@using elxosc
---@using elxosc.config
---@using elxosc.host

local mp = require 'mp'
local std = require 'elxlibs.std'
local mpv_schema_mod = require 'player.src.mpv_config_schema'

local ipairs = ipairs
local pcall = pcall
local string = string
local table = table
local tostring = tostring
local type = type
local raise = std.raise

---@class mod.host.mpv_config_bridge
local M = {}

---@type table<string, true>
local IGNORED_SOURCES = { file = true, script_opts = true, save = true, external = true }

---@param name string
---@return any
local function default_get_property(name)
    if mp.get_property_native ~= nil then
        local ok, value = pcall(mp.get_property_native, name)
        if ok and value ~= nil then
            return value
        end
    end
    if mp.get_property ~= nil then
        local ok, value = pcall(mp.get_property, name)
        if ok and value ~= nil then
            return value
        end
    end
    return nil
end

---@param name  string
---@param value any
---@return boolean
local function default_set_property(name, value)
    if mp.set_property_native ~= nil then
        local ok, applied = pcall(mp.set_property_native, name, value)
        if ok and applied ~= false then
            return true
        end
    end
    if mp.set_property ~= nil then
        local str_value = value
        if type(value) == 'boolean' then
            str_value = value and 'yes' or 'no'
        elseif type(value) ~= 'string' then
            str_value = tostring(value)
        end
        local ok, applied = pcall(mp.set_property, name, str_value)
        if ok and applied ~= false then
            return true
        end
    end
    return false
end

---@param value any
---@return boolean
local function matches_mpvnet(value)
    if type(value) ~= 'string' or value == '' then
        return false
    end
    local lower = string.lower(value)
    return lower == 'mpv.net' or lower:find('mpv%.net', 1, false) ~= nil or lower:find('mpvnet', 1, true) ~= nil
end

---@class host._DetectMpvnetOptions
---@field frontend_name? string
---@field host_name?     string
---@field get_property?  fun(name: string): any

--- Detect whether the current host is mpv.net via `user-data/frontend/name`
--- or host-name fallback.
---@param options _DetectMpvnetOptions?
---@return boolean
function M.detect_mpvnet(options)
    options = options or {}
    if options.frontend_name ~= nil then
        if matches_mpvnet(options.frontend_name) then
            return true
        end
    end
    if options.host_name ~= nil then
        if matches_mpvnet(options.host_name) then
            return true
        end
    end
    if options.frontend_name ~= nil or options.host_name ~= nil then
        return false
    end
    local getter = options.get_property or default_get_property
    if matches_mpvnet(getter('user-data/frontend/name')) then
        return true
    end
    if matches_mpvnet(getter('user-data/frontend/id')) then
        return true
    end
    if matches_mpvnet(getter('mpv-version')) then
        return true
    end
    return false
end

---@param spec config._ConfigItemOptions
---@param raw  any
---@return any
local function convert_runtime_value(spec, raw)
    if raw == nil then
        return nil
    end
    if spec.type == 'enum' then
        if type(raw) == 'boolean' then
            return raw and 'yes' or 'no'
        end
        if type(raw) == 'number' then
            return tostring(raw)
        end
        return raw
    end
    if spec.type == 'string' then
        if type(raw) == 'table' then
            local parts = {}
            for _, entry in ipairs(raw) do
                parts[#parts + 1] = tostring(entry)
            end
            return table.concat(parts, ',')
        end
        return tostring(raw)
    end
    if spec.type == 'color' and type(raw) == 'string' then
        -- mpv reports `#AARRGGBB`; normalize to `#RRGGBBAA` for ConfigItem.
        if #raw == 9 and raw:sub(1, 1) == '#' then
            local aa = raw:sub(2, 3)
            local rrggbb = raw:sub(4, 9)
            return '#' .. rrggbb .. aa
        end
        return raw
    end
    return raw
end

---@class host._ProbeMpvDefaultsOptions
---@field get_property? fun(name: string): any

--- Probe current runtime mpv property values to seed `mpv.*` defaults before
--- `~~/mpv.conf` is mounted.
---@param specs   config._ConfigItemOptions[]?
---@param options _ProbeMpvDefaultsOptions?
---@return table<string, any>
function M.probe_mpv_defaults(specs, options)
    specs = specs or mpv_schema_mod.MPV_SPECS
    options = options or {}
    local getter = options.get_property or default_get_property
    local defaults = {}
    for _, spec in ipairs(specs) do
        local meta = spec.meta
        local prop = type(meta) == 'table' and meta.mpv_property or spec.name
        if type(prop) == 'string' and prop ~= '' then
            local raw = getter(prop)
            local converted = convert_runtime_value(spec, raw)
            if converted ~= nil then
                defaults[spec.namespace .. '.' .. spec.name] = converted
            end
        end
    end
    return defaults
end

---@class host._MpvConfigBridgeOptions
---@field set_property? fun(name: string, value: any): boolean
---@field hot_map?      table<string, string>

---@class host.MpvConfigBridge: std.object
---@field store             ConfigStore
---@field hot_map           table<string, string>
---@field private _setter   fun(name: string, value: any): boolean
---@field private _sub      ConfigSubscription?
---@field private _applying table<string, boolean>
---@overload fun(store: ConfigStore, options?: _MpvConfigBridgeOptions): self
local MpvConfigBridge = std.class.new('MpvConfigBridge')

---@param store   ConfigStore
---@param options _MpvConfigBridgeOptions?
function MpvConfigBridge:__init(store, options)
    if store == nil or type(store.on_prefix) ~= 'function' then
        raise(std.TypeError('MpvConfigBridge expects a ConfigStore'))
    end
    options = options or {}
    self.store = store
    self.hot_map = options.hot_map or mpv_schema_mod.hot_apply_map()
    self._setter = options.set_property or default_set_property
    self._applying = {}
    self._sub = store:on_prefix(
        'mpv.',
        function (event)
            self:_on_change(event)
        end,
        {
            phase = 'internal',
            only_effective = true
        }
    )
end

---@param event ConfigChangeEvent
function MpvConfigBridge:_on_change(event)
    if event == nil or IGNORED_SOURCES[tostring(event.source)] then
        return
    end
    local key = event.key
    if self._applying[key] then
        return
    end
    local prop = self.hot_map[key]
    if prop == nil then
        return
    end
    self._applying[key] = true
    pcall(self._setter, prop, event.new_value)
    self._applying[key] = nil
end

function MpvConfigBridge:dispose()
    if self._sub ~= nil then
        self._sub:dispose()
        self._sub = nil
    end
end

---@class host._SetupHostConfigsOptions: host._DetectMpvnetOptions, host._ProbeMpvDefaultsOptions, host._MpvConfigBridgeOptions
---@field mpv_conf_path?    string
---@field mpvnet_conf_path? string

---@class host.HostConfigWiring
---@field is_mpvnet boolean
---@field bridge    host.MpvConfigBridge

--- Register `mpv.*` (seeded from runtime defaults), mount `~~/mpv.conf`,
--- conditionally register and mount `mpvnet.*` (`~~/mpvnet.conf`), and attach
--- the hot-apply bridge.
---@param config_host MpConfig
---@param options     _SetupHostConfigsOptions?
---@return host.HostConfigWiring
function M.setup_host_configs(config_host, options)
    options = options or {}
    local runtime_defaults = M.probe_mpv_defaults(mpv_schema_mod.MPV_SPECS, options)
    mpv_schema_mod.register_mpv_defaults(config_host.registry, runtime_defaults)
    config_host:mount_conf({
        id = 'mpv',
        path = options.mpv_conf_path or '~~/mpv.conf',
        prefixes = { 'mpv.' },
        key_mode = 'name',
        section_mode = 'top_level',
        ignore_unknown = true,
        auto_load = true
    })

    local is_mpvnet = M.detect_mpvnet(options)
    if is_mpvnet then
        mpv_schema_mod.register_mpvnet_defaults(config_host.registry)
        config_host:mount_conf({
            id = 'mpvnet',
            path = options.mpvnet_conf_path or '~~/mpvnet.conf',
            prefixes = { 'mpvnet.' },
            key_mode = 'name',
            section_mode = 'top_level',
            ignore_unknown = true,
            auto_load = true
        })
    end

    local bridge = MpvConfigBridge(config_host.store, options)
    return { is_mpvnet = is_mpvnet, bridge = bridge }
end

M.MpvConfigBridge = MpvConfigBridge

return M
