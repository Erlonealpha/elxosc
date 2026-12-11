-- mpv host configuration coordinator: resolves script-opts/elxosc.conf,
-- applies elxosc-scoped options/script-opts, and drives two-phase sealing.

---@namespace elxosc
---@using elxosc
---@using elxosc.config
---@using elxosc.host

local mp = require 'mp'
local std = require 'elxlibs.std'
local registry_mod = require 'config.src.registry'
local store_mod = require 'config.src.store'
local conf_mod = require 'host.mpv_config_conf'

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local table = table
local tostring = tostring
local type = type
local raise = std.raise
local ConfigRegistry = registry_mod.ConfigRegistry
local ConfigStore = store_mod.ConfigStore
local ConfBackend = conf_mod.ConfBackend

---@class mod.host.mpv_config
local M = {}

local PREFIX_DOT = 'elxosc.'
local PREFIX_DASH = 'elxosc-'

---@param path string
---@return string
function M.resolve_path(path)
    if type(path) ~= 'string' or path == '' then
        raise(std.ValueError('config path must be a non-empty string'))
    end
    if path:sub(1, 2) == '~~' then
        if mp.command_native then
            local ok, expanded = pcall(mp.command_native, { 'expand-path', path })
            if ok and type(expanded) == 'string' and expanded ~= '' then
                return expanded
            end
        end
        if path:sub(1, 3) == '~~/' then
            local rel = path:sub(4)
            if mp.find_config_file then
                local found = mp.find_config_file(rel)
                if type(found) == 'string' and found ~= '' then
                    return found
                end
            end
            if mp.get_script_directory then
                local dir = mp.get_script_directory()
                if type(dir) == 'string' and dir ~= '' then
                    return dir .. '/../../' .. rel
                end
            end
            return rel
        end
    end
    return path
end

---@return string
function M.default_conf_path()
    if mp.find_config_file then
        local found = mp.find_config_file('script-opts/elxosc.conf')
        if type(found) == 'string' and found ~= '' then
            return found
        end
    end
    if mp.command_native then
        local ok, expanded = pcall(mp.command_native, { 'expand-path', '~~/script-opts/elxosc.conf' })
        if ok and type(expanded) == 'string' and expanded ~= '' then
            return expanded
        end
    end
    if mp.get_script_directory then
        local dir = mp.get_script_directory()
        if type(dir) == 'string' and dir ~= '' then
            return dir .. '/../../script-opts/elxosc.conf'
        end
    end
    return 'script-opts/elxosc.conf'
end

--- Extract only options belonging to elxosc from mpv's global script-opts map,
--- avoiding spurious unknown-key warnings for unrelated mpv scripts.
---@param raw_opts table<string, any>?
---@param registry ConfigRegistry
---@return table<string, string>
function M.extract_script_opts(raw_opts, registry)
    local extracted = {}
    if type(raw_opts) ~= 'table' then
        return extracted
    end
    local keys = {}
    for key in pairs(raw_opts) do
        if type(key) == 'string' then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    for _, raw_key in ipairs(keys) do
        local raw_value = tostring(raw_opts[raw_key])
        if registry:resolve(raw_key) ~= nil then
            extracted[raw_key] = raw_value
        elseif raw_key:sub(1, #PREFIX_DOT) == PREFIX_DOT then
            local stripped = raw_key:sub(#PREFIX_DOT + 1)
            if stripped ~= '' then
                extracted[stripped] = raw_value
            end
        elseif raw_key:sub(1, #PREFIX_DASH) == PREFIX_DASH then
            extracted[raw_key] = raw_value
        end
    end
    return extracted
end

---@param diagnostic ConfigDiagnostic
local function log_diagnostic(diagnostic)
    local text = 'elxosc: config: ' .. tostring(diagnostic.message)
    if diagnostic.level == 'error' then
        mp.msg.error(text)
    elseif diagnostic.level == 'warn' then
        mp.msg.warn(text)
    else
        mp.msg.info(text)
    end
end

---@class host._MpConfigOptions
---@field conf_path?     string
---@field backend?       ConfigBackend
---@field registry?      ConfigRegistry
---@field script_opts?   table<string, any>
---@field on_diagnostic? fun(diagnostic: ConfigDiagnostic)

---@class host._MpConfigMountConfOptions
---@field id              string
---@field path            string
---@field prefixes?       string[]
---@field key_mode?       ConfigKeyMode
---@field section_mode?   ConfSectionMode
---@field ignore_unknown? boolean
---@field writable?       boolean
---@field auto_load?      boolean

---@class host.MpConfig: std.object
---@field conf_path            string
---@field registry             ConfigRegistry
---@field backend              ConfigBackend
---@field store                ConfigStore
---@field diagnostics          ConfigDiagnostic[]
---@field private _script_opts table<string, any>?
---@field private _loaded      boolean
---@overload fun(options?: _MpConfigOptions): self
local MpConfig = std.class.new('MpConfig')

---@param options _MpConfigOptions?
function MpConfig:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('MpConfig expects an options table'))
    end
    options = options or {}
    self.conf_path = options.conf_path or M.default_conf_path()
    self.registry = options.registry or ConfigRegistry()
    self.backend = options.backend or ConfBackend({ path = self.conf_path })
    self.diagnostics = {}
    self._script_opts = options.script_opts
    self._loaded = false

    local user_handler = options.on_diagnostic
    self.store = ConfigStore({
        registry = self.registry,
        backend = self.backend,
        on_diagnostic = function (diagnostic)
            self.diagnostics[#self.diagnostics + 1] = diagnostic
            log_diagnostic(diagnostic)
            if user_handler ~= nil then
                user_handler(diagnostic)
            end
        end
    })
end

--- Phase 1 startup load: reads .conf into `file` and elxosc-scoped
--- `options/script-opts` into `script_opts`, holding unmatched keys pending.
---@return boolean ok
---@return ConfigDiagnostic[] diagnostics
function MpConfig:load_initial()
    self._loaded = true
    local loaded_ok, file_diags = self.store:load_backend({ silent = true })
    local raw_opts = self._script_opts
    if raw_opts == nil then
        raw_opts = mp.get_property_native('options/script-opts')
    end
    local filtered = M.extract_script_opts(raw_opts, self.registry)
    local _, opts_diags = self.store:apply_raw('script_opts', filtered, { silent = true })
    local all_diags = {}
    for _, diag in ipairs(file_diags) do
        all_diags[#all_diags + 1] = diag
    end
    for _, diag in ipairs(opts_diags) do
        all_diags[#all_diags + 1] = diag
    end
    return loaded_ok, all_diags
end

--- Phase 2 seal point (after Define window closes): freezes registry, applies
--- newly matched extension keys from pending raw layers, and warns on unknowns.
---@return ConfigDiagnostic[] diagnostics
function MpConfig:seal()
    return self.store:seal({ silent = false })
end

---@param spec _StorageMountOptions
---@return StorageMount mount
---@return ConfigDiagnostic[] diagnostics
function MpConfig:mount_storage(spec)
    return self.store:mount_storage(spec)
end

---@param options _MpConfigMountConfOptions
---@return StorageMount mount
---@return ConfigDiagnostic[] diagnostics
function MpConfig:mount_conf(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('MpConfig:mount_conf expects an options table'))
    end
    local resolved_path = M.resolve_path(options.path)
    local backend = ConfBackend({
        path = resolved_path,
        section_mode = options.section_mode
    })
    return self.store:mount_storage({
        id = options.id,
        backend = backend,
        prefixes = options.prefixes,
        key_mode = options.key_mode,
        ignore_unknown = options.ignore_unknown,
        writable = options.writable,
        auto_load = options.auto_load
    })
end

---@param options _ConfigSaveOptions?
---@return boolean ok
---@return string? err
---@return table<string, string>? errors
function MpConfig:save(options)
    return self.store:save(options)
end

M.MpConfig = MpConfig

return M
