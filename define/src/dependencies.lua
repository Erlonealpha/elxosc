-- Host-independent declaration validation and required dependency scheduling.
---@namespace elxosc
---@using elxosc
---@using elxosc.define

local modules_mod = require 'define.src.modules'

---@class mod.define.src.dependencies
local M = {}

---@alias define.InterfaceSpec string[] | table<string, integer>

---@class define.Manifest
---@field name?     string
---@field version?  string
---@field provides? { modules?: InterfaceSpec, slots?: InterfaceSpec }
---@field requires? InterfaceSpec
---@field optional? InterfaceSpec

---@alias define.Versions table<string, integer>

---@class define.Declaration
---@field name?    string
---@field version? string
---@field provides { modules: Versions, slots: Versions }
---@field requires Versions
---@field optional Versions

---@param value any
---@return boolean
function M.valid_major(value)
    return type(value) == 'number' and value > 0 and value <= 9007199254740991 and value % 1 == 0
end

--- Accept only plain data. A JSON null sentinel is not an empty map.
---@param value any
---@param field string
---@return table
local function object(value, field)
    if value == nil then
        return {}
    end
    if type(value) ~= 'table' or getmetatable(value) ~= nil then
        error('invalid manifest field: ' .. field, 0)
    end
    return value
end

---@param spec  InterfaceSpec?
---@param field string
---@param check fun(name: string)
---@return Versions
local function versions(spec, field, check)
    local entries = object(spec, field)
    local result = {}
    local count, last, indices = 0, 0, 0
    for key, value in pairs(entries) do
        local name, major = key, value
        if type(key) == 'number' then
            if not M.valid_major(key) then
                error('invalid array index: ' .. field, 0)
            end
            name, major = value, 1
            last = math.max(last, key)
            indices = indices + 1
        end
        if type(name) ~= 'string' or name == '' or name:find('%c') or not M.valid_major(major) then
            error('invalid interface or version: ' .. field, 0)
        end
        if result[name] then
            error('duplicate interface: ' .. name, 0)
        end
        check(name)
        count = count + 1
        result[name] = major
    end
    if last > 0 and (last ~= count or indices ~= count) then
        error('expected dense array or map: ' .. field, 0)
    end
    return result
end

---@param scope    string
---@param manifest Manifest
---@param registry ModuleRegistry
---@return Declaration
function M.normalize(scope, manifest, registry)
    local fields = object(manifest, 'root')
    for key, value in pairs(fields) do
        if key == 'name' or key == 'version' then
            if type(value) ~= 'string' or value == '' then
                error('invalid manifest field: ' .. key, 0)
            end
        elseif key ~= 'provides' and key ~= 'optional' and key ~= 'requires' then
            error('unsupported manifest field: ' .. tostring(key), 0)
        end
    end
    local provided = object(fields.provides, 'provides')
    if fields.provides ~= nil and next(provided) == nil then
        error('provides must declare modules or slots', 0)
    end
    for key in pairs(provided) do
        if key ~= 'modules' and key ~= 'slots' then
            error('unknown provides field: ' .. tostring(key), 0)
        end
    end
    local function check_local(name)
        if registry:is_reserved(name) then
            error('reserved interface name: ' .. name, 0)
        end
    end
    local function check_external(name)
        local owner, id = modules_mod.split_name(name)
        if not owner or owner == scope or not id or registry:is_reserved(id) then
            error('invalid external dependency: ' .. name, 0)
        end
    end
    local required = versions(fields.requires, 'requires', check_external)
    local optional = versions(fields.optional, 'optional', check_external)
    for name in pairs(required) do
        if optional[name] then
            error('required and optional: ' .. name, 0)
        end
    end
    return {
        name = fields.name,
        version = fields.version,
        provides = {
            modules = versions(provided.modules, 'provides.modules', check_local),
            slots = versions(provided.slots, 'provides.slots', check_local)
        },
        requires = required,
        optional = optional
    }
end

---@param a table
---@param b table
---@return boolean
local function equal(a, b)
    for key, value in pairs(a) do
        if type(value) == 'table' then
            if not equal(value, b[key]) then
                return false
            end
        elseif b[key] ~= value then
            return false
        end
    end
    for key in pairs(b) do
        if a[key] == nil then
            return false
        end
    end
    return true
end

M.equal = equal

---@param declarations table<string, Declaration>
---@param full_name    string
---@param major        integer
---@return string? provider
---@return string? reason
function M.provider(declarations, full_name, major)
    local scope, name = modules_mod.split_name(full_name)
    local declaration = scope and declarations[scope]
    local exported = declaration and name and declaration.provides.modules[name]
    if not exported then
        return nil, 'missing module: ' .. full_name
    end
    if exported ~= major then
        return nil, string.format('version mismatch: %s (expected %d, declared %d)', full_name, major, exported)
    end
    return scope
end

---@param declaration Declaration
---@return Declaration
function M.snapshot(declaration)
    local function copy(source)
        local result = {}
        for name, major in pairs(source) do
            result[name] = major
        end
        return result
    end
    return {
        name = declaration.name,
        version = declaration.version,
        provides = { modules = copy(declaration.provides.modules), slots = copy(declaration.provides.slots) },
        requires = copy(declaration.requires),
        optional = copy(declaration.optional)
    }
end

--- Each scope waits only on required providers. Freeze a complete ready batch
--- before running it so registration order breaks ties at the same depth.
---@param order        string[]
---@param declarations table<string, Declaration>
---@param attempt      fun(scope: string): boolean
---@param completed    fun(scope: string, success: boolean, reason: string?)
function M.run(order, declarations, attempt, completed)
    ---@type table<string, string[]>
    local edges = {}
    ---@type table<string, string>
    local failed = {}
    local done = {}
    for _, scope in ipairs(order) do
        local required = declarations[scope].requires
        local names = {}
        for name in pairs(required) do
            names[#names + 1] = name
        end
        table.sort(names)
        local providers = {}
        for _, name in ipairs(names) do
            local owner, reason = M.provider(declarations, name, required[name])
            if owner then
                providers[#providers + 1] = owner
            elseif reason and not failed[scope] then
                failed[scope] = reason
            end
        end
        edges[scope] = providers
    end

    local pending = order
    while #pending > 0 do
        local waiting, ready, next_batch = {}, {}, {}
        for _, scope in ipairs(pending) do
            for _, owner in ipairs(edges[scope]) do
                if failed[owner] then
                    failed[scope] = failed[scope] or ('blocked by ' .. owner .. ': ' .. failed[owner])
                    break
                elseif not done[owner] then
                    local unresolved = waiting[scope]
                    if unresolved == nil then
                        unresolved = {}
                        waiting[scope] = unresolved
                    end
                    unresolved[#unresolved + 1] = owner
                end
            end
            if failed[scope] or not waiting[scope] then
                ready[#ready + 1] = scope
            else
                next_batch[#next_batch + 1] = scope
            end
        end
        if #ready == 0 then
            -- Mark every strongly connected component. Following one waiting
            -- edge can hide members of an overlapping required cycle.
            local visit_index, stack = 0, {}
            local indices, lowlinks, active = {}, {}, {}
            local function visit(scope)
                visit_index = visit_index + 1
                indices[scope], lowlinks[scope] = visit_index, visit_index
                stack[#stack + 1] = scope
                active[scope] = true
                for _, owner in ipairs(waiting[scope] or {}) do
                    if not indices[owner] then
                        visit(owner)
                        lowlinks[scope] = math.min(lowlinks[scope], lowlinks[owner])
                    elseif active[owner] then
                        lowlinks[scope] = math.min(lowlinks[scope], indices[owner])
                    end
                end
                if lowlinks[scope] == indices[scope] then
                    local component = {}
                    local member
                    repeat
                        member = table.remove(stack)
                        active[member] = nil
                        component[#component + 1] = member
                    until member == scope
                    local self_cycle = false
                    if #component == 1 then
                        for _, owner in ipairs(waiting[scope] or {}) do
                            if owner == scope then
                                self_cycle = true
                                break
                            end
                        end
                    end
                    if #component > 1 or self_cycle then
                        table.sort(component)
                        local reason = 'required cycle members: ' .. table.concat(component, ', ')
                        for _, cycle_member in ipairs(component) do
                            failed[cycle_member] = reason
                        end
                    end
                end
            end
            for _, scope in ipairs(pending) do
                if not indices[scope] then
                    visit(scope)
                end
            end
        end
        for _, scope in ipairs(ready) do
            if not failed[scope] and not attempt(scope) then
                failed[scope] = 'initialization failed'
            end
            done[scope] = true
            completed(scope, not failed[scope], failed[scope])
        end
        pending = next_batch
    end
end

return M
