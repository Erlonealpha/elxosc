-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- The module registry behind `mod` / `import` (dev/design/HOST.md).
--
-- Two tables, exactly the shape the define DSL expects:
--   * `mods`    — data modules: `import(name)` copies these names into the scope;
--   * `loaders` — installers: `import(name)` runs `loader(env, scope_id)` after
--                 the copy, so a module can install functions that need the
--                 scope itself. mpv's `mp` module installs `on_message` this way;
--                 the framework never learns what `mp` is.
--
-- The registry deals in plain tables only: no sessions, no sandboxes, no
-- widgets. That narrow interface is the point.

---@namespace elxosc
---@using elxosc
---@using elxosc.define

local std = require 'elxlibs.std'

local type = type
local tostring = tostring
local pairs = pairs
local string = string
local raise = std.raise

---@class mod.define.src.modules
local M = {}

--- Escape each segment independently so delimiters cannot change the owner.
---@param value string
---@return string
function M.encode_segment(value)
    if type(value) ~= 'string' or value == '' or value:find('%c') then
        raise(std.ValueError('expected a non-empty name without control characters'))
    end
    return (value:gsub('[^a-zA-Z0-9_%-]', function (byte)
        return string.format('%%%02X', string.byte(byte))
    end))
end

---@param scope string
---@param name  string
---@return string
function M.qualify(scope, name)
    return 'ext.' .. M.encode_segment(scope) .. '.' .. M.encode_segment(name)
end

---@param segment string
---@return string
local function decode_segment(segment)
    return (segment:gsub('%%(%x%x)', function (hex)
        return string.char(assert(tonumber(hex, 16)))
    end))
end

--- Reject alternative escapes and ambiguous dotted names.
---@param full_name string
---@return string? scope
---@return string? name
function M.split_name(full_name)
    if type(full_name) ~= 'string' then
        return nil, nil
    end
    local first, second = full_name:match('^ext%.([^.]+)%.([^.]+)$')
    if not first or not second then
        return nil, nil
    end
    local scope, name = decode_segment(first), decode_segment(second)
    if scope:find('%c') or name:find('%c') or M.qualify(scope, name) ~= full_name then
        return nil, nil
    end
    return scope, name
end

---@class define.DefinePackageDescriptor: export.Package<table>
---@field loader fun(exports: table, scope_id: string)? scope-specific additions

---@class define.DefinePackage<T>: define.DefinePackageDescriptor
---@field exports T

---@param name string
local function check_host_name(name)
    if type(name) ~= 'string' or name == '' then
        raise(std.ValueError('the module name must be a non-empty string'))
    end
    if name == 'ext' or name:sub(1, 4) == 'ext.' then
        raise(std.ValueError('reserved extension namespace: ' .. name))
    end
end

--- Register a standard export descriptor as a protected host package.
---@param registry ModuleRegistry
---@param package  DefinePackageDescriptor
function M.register_package(registry, package)
    if type(package) ~= 'table' then
        raise(std.TypeError('Define package must be a table'))
    end
    check_host_name(package.name)
    if registry:has(package.name) then
        raise(std.RuntimeError('duplicate Define package: ' .. tostring(package.name)))
    end
    if package.loader ~= nil and type(package.loader) ~= 'function' then
        raise(std.TypeError('Define package loader must be a function'))
    end
    registry:add(package.name, package.exports)
    if package.loader then
        registry:add_loader(package.name, package.loader)
    end
    registry:protect(package.name)
end

---@class define.ModuleRegistry: std.object
---@field mods            table<string, table>
---@field loaders         table<string, fun(env: table, scope_id: string)>
---@field protected_names table<string, true>
---@overload fun(): self
local ModuleRegistry = std.class.new('ModuleRegistry')

function ModuleRegistry:__init()
    self.mods = {}
    self.loaders = {}
    self.protected_names = {}
end

--- Create a transaction-local registry with the same visible modules.
---@return ModuleRegistry
function ModuleRegistry:fork()
    local child = ModuleRegistry()
    for name, data in pairs(self.mods) do
        child.mods[name] = data
    end
    for name, loader in pairs(self.loaders) do
        child.loaders[name] = loader
    end
    for name in pairs(self.protected_names) do
        child.protected_names[name] = true
    end
    return child
end

--- Publish only modules that were added or replaced in a successful payload.
---@param transaction ModuleRegistry
function ModuleRegistry:commit_from(transaction)
    for name, data in pairs(transaction.mods) do
        if self.mods[name] ~= data then
            self.mods[name] = data
        end
    end
end

--- Register a data module (host side).
---@param name string
---@param data table
function ModuleRegistry:add(name, data)
    check_host_name(name)
    if type(data) ~= 'table' then
        raise(std.TypeError(string.format("module '%s' must be a table", name)))
    end
    self.mods[name] = data
end

--- Low-level publication for an exact registry key.
---@param name string
---@param data table
function ModuleRegistry:publish(name, data)
    if self:is_protected(name) then
        raise(std.RuntimeError(string.format("mod('%s'): the module is protected", name)))
    end
    self:add(name, data)
end

---@param name string
---@return boolean
function ModuleRegistry:is_reserved(name)
    return name == 'ext' or name:sub(1, 4) == 'ext.' or self:is_protected(name) or self:has(name)
end

---@param scope   string
---@param name    string
---@param exports table
function ModuleRegistry:publish_scoped(scope, name, exports)
    local full_name = M.qualify(scope, name)
    if type(exports) ~= 'table' then
        raise(std.TypeError('mod requires an explicit export table: ' .. full_name))
    end
    if self:is_reserved(name) then
        raise(std.RuntimeError('protected module name: ' .. name))
    end
    if self:has(full_name) then
        raise(std.RuntimeError('duplicate module: ' .. full_name))
    end
    local snapshot = {}
    for key, value in pairs(exports) do
        snapshot[key] = value
    end
    self.mods[full_name] = snapshot
end

---@param scope string
---@param name  string
---@return string
function ModuleRegistry:resolve(scope, name)
    if type(name) ~= 'string' or name == '' then
        raise(std.ValueError('import requires a non-empty module name'))
    end
    if name:sub(1, 4) == 'ext.' then
        if not M.split_name(name) then
            raise(std.ImportError('invalid qualified module name: ' .. name))
        end
        return name
    end
    if self:has(name) then
        return name
    end
    return M.qualify(scope, name)
end

--- Install the loader that runs on every `import(name)`.
---@param name   string
---@param loader fun(env: table, scope_id: string)
function ModuleRegistry:add_loader(name, loader)
    check_host_name(name)
    if type(loader) ~= 'function' then
        raise(std.TypeError(string.format("the loader for '%s' must be a function", name)))
    end
    self.loaders[name] = loader
end

--- Forbid `mod(name, exports)` from redefining this module.
---@param name string
function ModuleRegistry:protect(name)
    self.protected_names[name] = true
end

---@param name string
---@return boolean
function ModuleRegistry:is_protected(name)
    while name do
        if self.protected_names[name] then
            return true
        end
        name = name:match('^(.*)%.[^.]*$')
    end
    return false
end

---@param name string
---@return boolean
function ModuleRegistry:has(name)
    return self.mods[name] ~= nil or self.loaders[name] ~= nil
end

---@param name string
---@return table?
function ModuleRegistry:get(name)
    return self.mods[name]
end

--- Resolve into a fresh package table without injecting into the caller environment.
---@param name     string
---@param scope_id string
---@return table
function ModuleRegistry:import_as(name, scope_id)
    local data = self.mods[name]
    local loader = self.loaders[name]
    if data == nil and loader == nil then
        raise(std.ImportError(string.format("import_as('%s'): module '%s' has not been published", name, name)))
    end
    local package = {}
    for key, value in pairs(data or {}) do
        package[key] = value
    end
    if loader then
        loader(package, scope_id)
    end
    return package
end

--- Flatten `name` into `env`, then run its loader.
---@param name     string
---@param env      table<string, any>
---@param scope_id string
function ModuleRegistry:import_into(name, env, scope_id)
    local data = self.mods[name]
    local loader = self.loaders[name]
    if data == nil and loader == nil then
        raise(std.ImportError(string.format("import('%s'): module '%s' has not been published", name, name)))
    end
    if data ~= nil then
        for key, value in pairs(data) do
            env[key] = value
        end
    end
    if loader ~= nil then
        loader(env, scope_id)
    end
end

M.ModuleRegistry = ModuleRegistry

return M
