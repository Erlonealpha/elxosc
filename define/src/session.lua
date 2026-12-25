-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- The host queues compiled candidates, then executes one transaction at a time.
--
-- Deliberately thin. It owns three things and nothing more:
--   * the phase machine and the message routing;
--   * the scopes — a fresh environment per attempt, retaining only the winner;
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
local dependencies = require 'define.src.dependencies'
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

---@class define._Candidate
---@field chunk function
---@field env   table

---@class define._Registration
---@field scope      string
---@field manifest   Declaration
---@field candidates _Candidate[]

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
---@field on_payload_validate    fun(scope_id: string)?
---@field on_payload_commit      fun(scope_id: string)?
---@field on_payload_rollback    fun(scope_id: string)?
---@field _scopes                table<string, table>
---@field _defined_scopes        table<string, true>              scopes with an accepted initial payload
---@field _sealed_contributions  Contribution[]?
---@field private _registrations _Registration[]
---@field private _by_scope      table<string, _Registration>
---@field private _declarations  table<string, Declaration>
---@field private _failures      table<string, string>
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
    self._declarations = {}
    self._failures = {}
    self._sealed_contributions = nil
    self.protected_names = {}
    for name in pairs(options.protected_names or {}) do
        self.protected_names[name] = true
    end
    local api = {}
    for name, value in pairs(options.builtins or {}) do
        api[name] = value
    end
    self.api = api
end

--- A retry under the same name still gets a different environment. Functions
--- captured by a helper can only register during their own attempt.
---@private
---@param scope_id string
---@return table
function DefineSession:_new_env(scope_id)
    local protocol = setmetatable({}, { __index = self.api })
    local env = sandbox.new_env(protocol, self.protected_names, scope_id)
    local function check_active()
        if self.current_env ~= env then
            raise(
                std.RuntimeError(string.format("scope '%s' outside of its define payload (%s)", scope_id, self.phase))
            )
        end
    end
    local function resolve(name)
        check_active()
        local full_name = self.modules:resolve(scope_id, name)
        local declaration = self._declarations[scope_id]
        local owner = modules_mod.split_name(full_name)
        if declaration and owner and owner ~= scope_id and not declaration.requires[full_name] then
            raise(std.ImportError('not a required module for ' .. scope_id .. ': ' .. full_name))
        end
        return full_name
    end
    protocol.declared = function (scope)
        check_active()
        return self:declared(scope)
    end
    protocol.import_as = function (name)
        return self.modules:import_as(resolve(name), scope_id)
    end
    protocol.require = protocol.import_as
    protocol.import = function (name)
        self.modules:import_into(resolve(name), env, scope_id)
        -- A flattened package can contain the static bind helper. Restore the DSL.
        for key, fn in pairs(protocol) do
            rawset(env, key, fn)
        end
    end
    protocol.mod = function (name, exports)
        check_active()
        self.modules:publish_scoped(scope_id, name, exports)
    end
    protocol.bind = function (id, widget, opts)
        check_active()
        bind_mod.bind(self.contributions, id, widget, opts, scope_id)
    end
    return env
end

--- Committed scopes retain their environment. Failed attempts never replace it.
---@param scope_id string
---@return table env
function DefineSession:env_for(scope_id)
    local env = self._scopes[scope_id]
    if env == nil then
        env = self:_new_env(scope_id)
        self._scopes[scope_id] = env
    end
    return env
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
    local valid, declaration = pcall(dependencies.normalize, scope_id, manifest or {}, self.modules)
    if not valid then
        return false, tostring(declaration)
    end
    local entry = self._by_scope[scope_id]
    if entry and not dependencies.equal(entry.manifest, declaration) then
        return false, 'conflicting manifest'
    end
    local env = self:_new_env(scope_id)
    local chunk, err = sandbox.load_chunk(code, '@define:' .. scope_id, env)
    if not chunk then
        return false, err
    end
    if not entry then
        entry = { scope = scope_id, manifest = declaration, candidates = {} }
        self._registrations[#self._registrations + 1] = entry
        self._by_scope[scope_id] = entry
    end
    entry.candidates[#entry.candidates + 1] = { env = env, chunk = chunk }
    return true
end

function DefineSession:discard_pending()
    self._registrations = {}
    self._by_scope = {}
end

---@param scope string
---@return Declaration?
function DefineSession:declared(scope)
    local declaration = self._declarations[scope]
    if declaration then
        return dependencies.snapshot(declaration)
    end
    return nil
end

---@param scope string
---@return string?
function DefineSession:failure_reason(scope)
    return self._failures[scope]
end

---@param full_name string
---@param major?    integer
---@return boolean
---@return string? reason
function DefineSession:available(full_name, major)
    if self.phase ~= 'sealed' then
        return false, 'initialization incomplete'
    end
    if major ~= nil and not dependencies.valid_major(major) then
        raise(std.ValueError('invalid interface version'))
    end
    local owner, reason = dependencies.provider(self._declarations, full_name, major or 1)
    if not owner then
        return false, reason
    end
    if not self._defined_scopes[owner] then
        return false, self._failures[owner]
    end
    return true
end

---@param scope     string
---@param full_name string
---@return table? package
---@return string? reason
function DefineSession:try_import(scope, full_name)
    if self.phase ~= 'sealed' then
        return nil, 'initialization incomplete'
    end
    if self._defined_scopes[scope] and type(full_name) == 'string' and full_name:sub(1, 4) ~= 'ext.' then
        local local_name = modules_mod.qualify(scope, full_name)
        if not self.modules:has(local_name) then
            return nil, 'missing local module: ' .. local_name
        end
        return self.modules:import_as(local_name, scope)
    end
    local declaration = self._declarations[scope]
    local major = declaration and (declaration.requires[full_name] or declaration.optional[full_name])
    if not self._defined_scopes[scope] or not major then
        raise(std.ImportError('undeclared dependency or inactive consumer: ' .. scope))
    end
    local available, reason = self:available(full_name, major)
    if not available then
        return nil, reason
    end
    return self.modules:import_as(full_name, scope)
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
    local by_scope = self._by_scope
    self:discard_pending()
    self:define_start()
    local ranks, order = {}, {}
    local offset = #self.contributions:entries()
    for index, entry in ipairs(registrations) do
        order[index] = entry.scope
        ranks[entry.scope] = index
        self._declarations[entry.scope] = entry.manifest
    end
    dependencies.run(
        order, self._declarations,
        function (id)
            for index, candidate in ipairs(by_scope[id].candidates) do
                self:_execute(id, candidate.env, candidate.chunk, index)
                if self._defined_scopes[id] then
                    return true
                end
            end
            return false
        end,
        function (id, success, reason)
            if reason then
                self._failures[id] = reason
                if self.on_error and reason ~= 'initialization failed' then
                    self.on_error(id, reason)
                end
            end
            completed(id, success)
        end
    )
    self.contributions:order_scopes(ranks, offset)
    self:define_end()
end

--- Run one `define` payload against `scope_id`'s environment.
---@param scope_id string
---@param code     string
---@return table env
function DefineSession:define(scope_id, code)
    if self.current_env or self.phase ~= 'defining' then
        raise(std.RuntimeError('define(...) outside of the define phase'))
    end
    if type(scope_id) ~= 'string' or scope_id == '' or scope_id:find('%c') then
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
    local env = self:_new_env(scope_id)
    local chunk, err = sandbox.load_chunk(code, '@define:' .. scope_id, env)
    if not chunk then
        self:_fail(scope_id, string.format("define('%s'): %s", scope_id, tostring(err)))
        return env
    end
    self:_execute(scope_id, env, chunk)
    return self:env_for(scope_id)
end

---@private
---@param scope_id         string
---@param env              table
---@param chunk            function
---@param candidate_index? integer
function DefineSession:_execute(scope_id, env, chunk, candidate_index)
    local previous_modules = self.modules
    local previous_contributions = self.contributions
    local transaction_modules = previous_modules:fork()
    local transaction_contributions = previous_contributions:fork()
    self.modules = transaction_modules
    self.contributions = transaction_contributions
    local ok, run_err = pcall(function ()
        if self.on_payload_begin then
            self.on_payload_begin(scope_id)
        end
        self.current_define, self.current_env = scope_id, env
        chunk()
        self.current_define, self.current_env = nil, nil
        local declaration = self._declarations[scope_id]
        if declaration then
            for name in pairs(declaration.provides.modules) do
                local full_name = modules_mod.qualify(scope_id, name)
                if not transaction_modules:has(full_name) or previous_modules:has(full_name) then
                    raise(std.ImportError('missing promised export: ' .. full_name))
                end
            end
        end
        if self.on_payload_validate then
            self.on_payload_validate(scope_id)
        end
    end)
    self.current_define, self.current_env = nil, nil
    if not ok then
        for key in pairs(env) do
            rawset(env, key, nil)
        end
        self.modules = previous_modules
        self.contributions = previous_contributions
        if self.on_payload_rollback ~= nil then
            self.on_payload_rollback(scope_id)
        end
        if candidate_index then
            if self.on_error then
                self.on_error(
                    scope_id, string.format('initialization candidate %d: %s', candidate_index, tostring(run_err))
                )
            end
        else
            self:_fail(scope_id, run_err)
        end
    else
        previous_modules:commit_from(transaction_modules)
        previous_contributions:commit_from(transaction_contributions)
        self.modules = previous_modules
        self.contributions = previous_contributions
        self._scopes[scope_id] = env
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
