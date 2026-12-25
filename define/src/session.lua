-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- The host queues compiled candidates, then executes one transaction at a time.
--
-- Deliberately thin. It owns three things and nothing more:
--   * the phase machine and the message routing;
--   * the scopes — one environment per scope id, with failed-payload retries;
--   * the scope-aware DSL: `import` / `import_as` / `mod` / `bind`.
--
-- Everything else is injected. `builtins` are the names every scope can read
-- (widget constructors, `print`, ...); modules come from `define/src/modules.lua`; and
-- the host's own services are just modules the host publishes — mpv properties
-- and script messages are the `mp` module's business, not the framework's.

---@namespace elxosc
---@using elxosc
---@using elxosc.define

local std = require 'elxlibs.std'
local sandbox = require 'define.src.sandbox'
local modules_mod = require 'define.src.modules'
local bind_mod = require 'define.src.bind'

local pairs = pairs
local string = string
local ipairs = ipairs
local type = type
local tostring = tostring
local pcall = pcall
local rawset = rawset
local raise = std.raise
local ModuleRegistry = modules_mod.ModuleRegistry
local ContributionRegistry = bind_mod.ContributionRegistry

---@class mod.define.src.session
local M = {}

---@class define.Manifest
---@field name?    string
---@field version? string

---@class define._Registration
---@field scope      string
---@field manifest   Manifest
---@field candidates function[]

---@class define.DefineOptions
---@field builtins        table<string, any>?   names every scope can read as-is
---@field modules         ModuleRegistry?       shared module registry
---@field contributions   ContributionRegistry? shared contribution registry
---@field protected_names table<string, true>?  names a chunk may not overwrite

---@alias define.DefineSessionPhase
--- |> 'idle'
--- | 'defining'
--- | 'sealed'

--- One define phase: the scopes it declared, plus the DSL builtins that need to
--- know which scope is currently running.
---@class define.DefineSession: std.object
---@field modules                ModuleRegistry
---@field contributions          ContributionRegistry
---@field api                    table<string, any>
---@field protected_names        table<string, true>
---@field phase                  DefineSessionPhase
---@field defining_count         integer
---@field current_define         string?
---@field current_env            table?
---@field on_error               fun(scope_id: string, err: any)? called instead of raising when set
---@field on_payload_begin       fun(scope_id: string)?
---@field on_payload_commit      fun(scope_id: string)?
---@field on_payload_rollback    fun(scope_id: string)?
---@field _scopes                table<string, table>
---@field _defined_scopes        table<string, true>              scopes with an accepted initial payload
---@field _sealed_contributions  Contribution[]?
---@field private _registrations _Registration[]
---@field private _by_scope      table<string, _Registration>
---@overload fun(options: DefineOptions?): self
local DefineSession = std.class.new('DefineSession')

---@param options DefineOptions?
function DefineSession:__init(options)
    options = options or {}
    self.modules = options.modules or ModuleRegistry()
    self.contributions = options.contributions or ContributionRegistry()
    self.phase = 'idle'
    self.defining_count = 0
    self.current_define = nil
    self.current_env = nil
    self.on_error = nil
    self.on_payload_begin = nil
    self.on_payload_commit = nil
    self.on_payload_rollback = nil
    self._scopes = {}
    self._defined_scopes = {}
    self._registrations = {}
    self._by_scope = {}
    self._sealed_contributions = nil
    self.protected_names = {}
    for name in pairs(options.protected_names or {}) do
        self.protected_names[name] = true
    end
    local api = {}
    for name, value in pairs(options.builtins or {}) do
        api[name] = value
    end
    api['import'] = function (name)
        self:_import(name)
    end
    api['import_as'] = function (name)
        return self:_import_as(name)
    end
    api['require'] = api['import_as']
    api['mod'] = function (name, data)
        self:_mod(name, data)
    end
    api['bind'] = function (id, widget, opts)
        if self.phase == 'sealed' then
            raise(std.RuntimeError('bind(...) is not allowed after define_end'))
        end
        self.contributions:add(id, widget, opts, self.current_define)
    end
    self.api = api
end

--- The environment of `scope_id`, retained for failed-payload retries and
--- callbacks from its first accepted payload. Later payloads are ignored.
---@param scope_id string
---@return table env
function DefineSession:env_for(scope_id)
    local env = self._scopes[scope_id]
    if env == nil then
        env = sandbox.new_env(self.api, self.protected_names, scope_id)
        self._scopes[scope_id] = env
    end
    return env
end

---@param name string
function DefineSession:_import(name)
    local env = self.current_env
    if env == nil then
        raise(std.RuntimeError(string.format("import('%s') outside of a define payload", name)))
    end
    self.modules:import_into(
        name,
        env,
        self.current_define --[[@as string]]
    )
    -- Define packages also expose a registry-based bind helper. Keep the
    -- payload's scope-aware construction protocol after flattening a package.
    for _, builtin in ipairs({ 'import', 'import_as', 'require', 'mod', 'bind' }) do
        env[builtin] = self.api[builtin]
    end
end

---@param name string
---@return table
function DefineSession:_import_as(name)
    if self.current_env == nil then
        raise(std.RuntimeError(string.format("import_as('%s') outside of a define payload", name)))
    end
    return self.modules:import_as(
        name,
        self.current_define --[[@as string]]
    )
end

---@param name string
---@param data table?
function DefineSession:_mod(name, data)
    local env = data or self.current_env
    if env == nil then
        raise(std.RuntimeError(string.format("mod('%s') outside of a define payload", name)))
    end
    self.modules:publish(name, env)
end

---@param scope_id string
---@param err      any
function DefineSession:_fail(scope_id, err)
    if self.on_error ~= nil then
        self.on_error(scope_id, err)
    else
        raise(err)
    end
end

--- Enter the define phase. Everything a script may declare arrives between here
--- and `define_end`.
function DefineSession:define_start()
    if #self._registrations > 0 then
        raise(std.RuntimeError('define_start: cannot mix synchronous execution with pending registrations'))
    end
    if self.phase == 'sealed' then
        raise(std.RuntimeError('define_start: the session is already sealed'))
    end
    self.phase = 'defining'
    self.defining_count = self.defining_count + 1
end

--- Compilation does not open a transaction or run extension code. The array
--- preserves the first valid registration order, including across retries.
---@param scope_id  string
---@param code      string
---@param manifest? Manifest
---@return boolean accepted
---@return string? reason
function DefineSession:register(scope_id, code, manifest)
    if self.phase ~= 'idle' then
        return false, 'registration closed'
    end
    if type(scope_id) ~= 'string' or scope_id == '' or scope_id:find('%c') then
        return false, 'invalid scope'
    end
    if type(code) ~= 'string' or code == '' then
        return false, 'missing source'
    end
    if manifest ~= nil and type(manifest) ~= 'table' then
        return false, 'invalid manifest'
    end
    manifest = manifest or {}
    for key, value in pairs(manifest) do
        if (key ~= 'name' and key ~= 'version') or type(value) ~= 'string' or value == '' then
            return false, 'invalid or unsupported manifest field: ' .. tostring(key)
        end
    end
    local entry = self._by_scope[scope_id]
    if entry and (entry.manifest.name ~= manifest.name or entry.manifest.version ~= manifest.version) then
        return false, 'conflicting manifest'
    end
    local chunk, err = sandbox.load_chunk(code, '@define:' .. scope_id, self:env_for(scope_id))
    if not chunk then
        return false, err
    end
    if not entry then
        entry = { scope = scope_id, manifest = { name = manifest.name, version = manifest.version }, candidates = {} }
        self._registrations[#self._registrations + 1] = entry
        self._by_scope[scope_id] = entry
    end
    entry.candidates[#entry.candidates + 1] = chunk
    return true
end

function DefineSession:discard_pending()
    self._registrations = {}
    self._by_scope = {}
end

---@param completed fun(scope_id: string, success: boolean)
function DefineSession:finish_registration(completed)
    if self.phase == 'defining' then
        -- Existing synchronous embedders may have outstanding starters.
        while self.phase == 'defining' do
            self:define_end()
        end
        return
    end
    local registrations = self._registrations
    self:discard_pending()
    self:define_start()
    for _, entry in ipairs(registrations) do
        local id = entry.scope
        for _, chunk in ipairs(entry.candidates) do
            self:_execute(id, self:env_for(id), chunk)
            if self._defined_scopes[id] then
                break
            end
        end
        completed(id, self._defined_scopes[id] == true)
    end
    self:define_end()
end

--- Run one `define` payload against `scope_id`'s environment.
---@param scope_id string
---@param code     string
---@return table env
function DefineSession:define(scope_id, code)
    if self.phase ~= 'defining' then
        raise(std.RuntimeError('define(...) outside of the define phase'))
    end
    if type(scope_id) ~= 'string' or scope_id == '' then
        raise(std.ValueError('define(...): the scope id must be a non-empty string'))
    end
    if type(code) ~= 'string' then
        raise(std.TypeError('define(...): the payload must be a string'))
    end
    if self._defined_scopes[scope_id] then
        if self.on_error ~= nil then
            self.on_error(scope_id, std.RuntimeError(string.format("define('%s'): duplicate scope ignored", scope_id)))
        end
        return self:env_for(scope_id)
    end
    local env = self:env_for(scope_id)
    local chunk, err = sandbox.load_chunk(code, '@define:' .. scope_id, env)
    if not chunk then
        self:_fail(scope_id, string.format("define('%s'): %s", scope_id, tostring(err)))
        return env
    end
    self:_execute(scope_id, env, chunk)
    return env
end

---@private
---@param scope_id string
---@param env      table
---@param chunk    function
function DefineSession:_execute(scope_id, env, chunk)
    if self.on_payload_begin ~= nil then
        self.on_payload_begin(scope_id)
    end
    local previous_modules = self.modules
    local previous_contributions = self.contributions
    local transaction_modules = previous_modules:fork()
    local transaction_contributions = previous_contributions:fork()
    local previous_env = {}
    for key, value in pairs(env) do
        previous_env[key] = value
    end
    self.modules = transaction_modules
    self.contributions = transaction_contributions
    self.current_define, self.current_env = scope_id, env
    local ok, run_err = pcall(chunk)
    self.current_define, self.current_env = nil, nil
    if not ok then
        for key in pairs(env) do
            rawset(env, key, nil)
        end
        for key, value in pairs(previous_env) do
            rawset(env, key, value)
        end
        self.modules = previous_modules
        self.contributions = previous_contributions
        if self.on_payload_rollback ~= nil then
            self.on_payload_rollback(scope_id)
        end
        self:_fail(scope_id, run_err)
    else
        previous_modules:commit_from(transaction_modules)
        previous_contributions:commit_from(transaction_contributions)
        self.modules = previous_modules
        self.contributions = previous_contributions
        self._defined_scopes[scope_id] = true
        if self.on_payload_commit ~= nil then
            self.on_payload_commit(scope_id)
        end
    end
end

--- Seal the Define contributions. The host then assembles a fresh Widget root
--- and mounts it.
function DefineSession:define_end()
    if self.phase == 'idle' then
        raise(std.RuntimeError('define_end: the session is not defining yet'))
    elseif self.phase == 'sealed' then
        raise(std.RuntimeError('define_end: the session already sealed'))
    end
    self.defining_count = self.defining_count - 1
    if self.defining_count <= 0 then
        self.phase = 'sealed'
        self._sealed_contributions = self.contributions:seal()
    end
end

---@return Contribution[]
function DefineSession:contribution_snapshot()
    if self._sealed_contributions ~= nil then
        return self.contributions:snapshot()
    end
    return self.contributions:entries()
end

M.ModuleRegistry = ModuleRegistry
M.DefineSession = DefineSession

return M
