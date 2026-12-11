-- Configuration schema registry with two-phase raw ingestion, Define rollback
-- marks, immutable sealing, and unknown-key warning diagnostics.

---@namespace elxosc
---@using elxosc
---@using elxosc.config

local std = require 'elxlibs.std'
local schema_mod = require 'config.src.schema'

local ipairs = ipairs
local pairs = pairs
local string = string
local table = table
local tostring = tostring
local type = type
local format = string.format
local raise = std.raise
local ConfigItem = schema_mod.ConfigItem

---@class mod.config.src.registry
local M = {}

---@class config._ConfigRegisterOptions
---@field owner? string

---@alias config.ConfigRawResolver fun(raw_key: string): ConfigItem?, string?, boolean

---@class config._StorageSealSpec
---@field id              string
---@field resolve         ConfigRawResolver
---@field ignore_unknown? boolean

---@class config._RegistrySealOptions
---@field storage_specs? _StorageSealSpec[]

---@alias config.ConfigItemSpec _ConfigItemOptions | ConfigItem

---@param key    string
---@param prefix string
---@return boolean
local function matches_prefix(key, prefix)
    if prefix == '' then
        return true
    end
    if prefix:sub(-1) == '.' then
        return key:sub(1, #prefix) == prefix
    end
    return key == prefix or key:sub(1, #prefix + 1) == prefix .. '.'
end

---@param map table<string, any>
---@return string[]
local function sorted_keys(map)
    local keys = {}
    for key in pairs(map) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

---@class config.ConfigRegistry: std.object
---@field private _sealed              boolean
---@field private _items               table<string, ConfigItem>
---@field private _aliases             table<string, string>
---@field private _order               string[]
---@field private _order_index         table<string, integer>
---@field private _pending_file_slots  table<string, table<string, string>>
---@field private _pending_script_opts table<string, string>
---@overload fun(): self
local ConfigRegistry = std.class.new('ConfigRegistry')

function ConfigRegistry:__init()
    self._sealed = false
    self._items = {}
    self._aliases = {}
    self._order = {}
    self._order_index = {}
    self._pending_file_slots = {}
    self._pending_script_opts = {}
end

---@return boolean
function ConfigRegistry:is_sealed()
    return self._sealed
end

---@param spec    ConfigItemSpec
---@param options _ConfigRegisterOptions?
---@return ConfigItem
function ConfigRegistry:_build_item(spec, options)
    if std.isinstance(spec, ConfigItem) then
        if options and options.owner ~= nil and spec.owner ~= options.owner then
            local cloned = {
                key = spec.key,
                type = spec.type,
                default = spec.default,
                owner = options.owner,
                access = spec.access,
                aliases = spec:get_aliases(),
                storage = spec.storage,
                integer = spec.integer,
                min = spec.min,
                max = spec.max,
                step = spec.step,
                allow_empty = spec.allow_empty,
                max_length = spec.max_length,
                pattern = spec.pattern,
                choices = spec:get_choices(),
                validate = spec.validate_fn,
                coerce = spec.coerce_fn,
                meta = spec:get_meta()
            }
            return ConfigItem(cloned)
        end
        return spec --[[@as ConfigItem]]
    end
    if type(spec) ~= 'table' then
        raise(std.TypeError('ConfigRegistry:register expects a spec table or ConfigItem'))
    end
    local copy = {}
    for field_name, field_value in pairs(spec) do
        copy[field_name] = field_value
    end
    if options and options.owner ~= nil then
        copy.owner = options.owner
    end
    return ConfigItem(
        copy --[[@as _ConfigItemOptions]]
    )
end

---@param item ConfigItem
function ConfigRegistry:_check_conflicts(item)
    if self._items[item.key] ~= nil then
        raise(std.ValueError(format("duplicate config key '%s'", item.key)))
    end
    if self._aliases[item.key] ~= nil then
        raise(std.ValueError(format("config key '%s' conflicts with existing alias", item.key)))
    end
    for _, alias in ipairs(item:get_aliases()) do
        if self._items[alias] ~= nil then
            raise(std.ValueError(format("config alias '%s' conflicts with existing key", alias)))
        end
        if self._aliases[alias] ~= nil then
            raise(std.ValueError(format("duplicate config alias '%s'", alias)))
        end
    end
end

---@param item ConfigItem
function ConfigRegistry:_commit_item(item)
    self._items[item.key] = item
    local next_index = #self._order + 1
    self._order[next_index] = item.key
    self._order_index[item.key] = next_index
    for _, alias in ipairs(item:get_aliases()) do
        self._aliases[alias] = item.key
    end
end

---@param spec    ConfigItemSpec
---@param options _ConfigRegisterOptions?
---@return ConfigItem
function ConfigRegistry:register(spec, options)
    if self._sealed then
        raise(std.RuntimeError('ConfigRegistry is sealed; dynamic registration is not allowed'))
    end
    local item = self:_build_item(spec, options)
    self:_check_conflicts(item)
    self:_commit_item(item)
    return item
end

---@param specs   ConfigItemSpec[]
---@param options _ConfigRegisterOptions?
---@return ConfigItem[]
function ConfigRegistry:register_many(specs, options)
    if self._sealed then
        raise(std.RuntimeError('ConfigRegistry is sealed; dynamic registration is not allowed'))
    end
    if type(specs) ~= 'table' then
        raise(std.TypeError('ConfigRegistry:register_many expects an array of specs'))
    end
    local items = {}
    local seen_keys = {}
    local seen_aliases = {}
    for index, spec in ipairs(specs) do
        local item = self:_build_item(spec, options)
        self:_check_conflicts(item)
        if seen_keys[item.key] or seen_aliases[item.key] then
            raise(std.ValueError(format("duplicate config key '%s' in batch", item.key)))
        end
        seen_keys[item.key] = true
        for _, alias in ipairs(item:get_aliases()) do
            if seen_keys[alias] or seen_aliases[alias] then
                raise(std.ValueError(format("duplicate config alias '%s' in batch", alias)))
            end
            seen_aliases[alias] = true
        end
        items[index] = item
    end
    for _, item in ipairs(items) do
        self:_commit_item(item)
    end
    return items
end

---@return integer mark
function ConfigRegistry:begin_transaction()
    if self._sealed then
        raise(std.RuntimeError('ConfigRegistry is sealed; cannot begin registration transaction'))
    end
    return #self._order
end

---@param mark integer
function ConfigRegistry:commit_transaction(mark)
    if type(mark) ~= 'number' or mark < 0 or mark > #self._order then
        raise(std.ValueError('invalid ConfigRegistry transaction mark'))
    end
end

---@param mark integer
function ConfigRegistry:rollback_transaction(mark)
    if self._sealed then
        raise(std.RuntimeError('ConfigRegistry is sealed; cannot rollback registration transaction'))
    end
    if type(mark) ~= 'number' or mark < 0 or mark > #self._order then
        raise(std.ValueError('invalid ConfigRegistry transaction mark'))
    end
    for index = #self._order, mark + 1, -1 do
        local key = self._order[index]
        local item = self._items[key]
        if item ~= nil then
            for _, alias in ipairs(item:get_aliases()) do
                self._aliases[alias] = nil
            end
            self._items[key] = nil
        end
        self._order_index[key] = nil
        self._order[index] = nil
    end
end

---@param key string
---@return boolean
function ConfigRegistry:has(key)
    return self._items[key] ~= nil
end

---@param key string
---@return ConfigItem?
function ConfigRegistry:get(key)
    return self._items[key]
end

---@param key string
---@return integer?
function ConfigRegistry:registration_index(key)
    return self._order_index[key]
end

---@param name_or_alias string
---@return ConfigItem? item
---@return string? canonical_key
function ConfigRegistry:resolve(name_or_alias)
    if type(name_or_alias) ~= 'string' then
        return nil, nil
    end
    local direct = self._items[name_or_alias]
    if direct ~= nil then
        return direct, direct.key
    end
    local canonical = self._aliases[name_or_alias]
    if canonical ~= nil then
        return self._items[canonical], canonical
    end
    return nil, nil
end

---@param prefix string?
---@return ConfigItem[]
function ConfigRegistry:list(prefix)
    if prefix ~= nil and type(prefix) ~= 'string' then
        raise(std.TypeError('ConfigRegistry:list expects an optional string prefix'))
    end
    local keys = sorted_keys(self._items)
    local result = {}
    for _, key in ipairs(keys) do
        if prefix == nil or matches_prefix(key, prefix) then
            result[#result + 1] = self._items[key]
        end
    end
    return result
end

---@param storage_id string?
---@return integer
function ConfigRegistry:pending_count(storage_id)
    if storage_id ~= nil then
        local bucket = self._pending_file_slots[storage_id]
        if bucket == nil then
            return 0
        end
        local slot_total = 0
        for _ in pairs(bucket) do
            slot_total = slot_total + 1
        end
        return slot_total
    end
    local total = 0
    for _, bucket in pairs(self._pending_file_slots) do
        for _ in pairs(bucket) do
            total = total + 1
        end
    end
    for _ in pairs(self._pending_script_opts) do
        total = total + 1
    end
    return total
end

---@param storage_id string
function ConfigRegistry:clear_storage_pending(storage_id)
    self._pending_file_slots[storage_id] = nil
end

---@param raw_key string
---@return ConfigItem? item
---@return string? canonical_key
---@return boolean is_canonical
function ConfigRegistry:_default_resolver(raw_key)
    local item, canonical = self:resolve(raw_key)
    if item == nil or canonical == nil then
        return nil, nil, false
    end
    return item, canonical, raw_key == canonical
end

---@param layer          ConfigLayer
---@param raw_map        table<string, string>
---@param storage_id     string?
---@param resolver       ConfigRawResolver?
---@param ignore_unknown boolean?
---@return table<string, ConfigValue> matched
---@return ConfigDiagnostic[] diagnostics
function ConfigRegistry:_resolve_raw_bucket(layer, raw_map, storage_id, resolver, ignore_unknown)
    local matched = {}
    local matched_source = {}
    local diagnostics = {}
    local raw_keys = sorted_keys(raw_map)

    for _, raw_key in ipairs(raw_keys) do
        local raw_value = raw_map[raw_key]
        local item, canonical, is_canonical
        if resolver ~= nil then
            item, canonical, is_canonical = resolver(raw_key)
        else
            item, canonical, is_canonical = self:_default_resolver(raw_key)
        end
        if item ~= nil and canonical ~= nil then
            local existing_source = matched_source[canonical]
            local should_apply = true
            if existing_source ~= nil then
                if existing_source == 'canonical' and not is_canonical then
                    should_apply = false
                    diagnostics[#diagnostics + 1] = {
                        level = 'warn',
                        code = 'alias_shadowed',
                        key = canonical,
                        raw_key = raw_key,
                        layer = layer,
                        storage_id = storage_id,
                        message = format(
                            "config alias '%s' ignored because canonical key '%s' is also set in %s", raw_key, canonical,
                            layer
                        )
                    }
                elseif existing_source == 'alias' and is_canonical then
                    diagnostics[#diagnostics + 1] = {
                        level = 'warn',
                        code = 'alias_shadowed',
                        key = canonical,
                        raw_key = raw_key,
                        layer = layer,
                        storage_id = storage_id,
                        message = format("canonical key '%s' overrides alias entry in %s", canonical, layer)
                    }
                end
            end
            if should_apply then
                local ok, normalized = item:validate(tostring(raw_value), true)
                if ok then
                    matched[canonical] = normalized
                    matched_source[canonical] = is_canonical and 'canonical' or 'alias'
                else
                    diagnostics[#diagnostics + 1] = {
                        level = 'warn',
                        code = 'invalid_value',
                        key = canonical,
                        raw_key = raw_key,
                        layer = layer,
                        storage_id = storage_id,
                        message = format(
                            "ignoring invalid %s value for '%s' (%s): %s", layer, canonical, raw_key,
                            tostring(normalized)
                        )
                    }
                end
            end
        elseif self._sealed then
            if not ignore_unknown then
                diagnostics[#diagnostics + 1] = {
                    level = 'warn',
                    code = 'unknown_key',
                    key = raw_key,
                    raw_key = raw_key,
                    layer = layer,
                    storage_id = storage_id,
                    message = format("ignoring unknown config key '%s' in %s", raw_key, layer)
                }
            end
        else
            if layer == 'file' then
                local slot = storage_id or 'default'
                local bucket = self._pending_file_slots[slot]
                if bucket == nil then
                    bucket = {}
                    self._pending_file_slots[slot] = bucket
                end
                bucket[raw_key] = tostring(raw_value)
            else
                self._pending_script_opts[raw_key] = tostring(raw_value)
            end
        end
    end

    return matched, diagnostics
end

---@param layer   ConfigLayer
---@param raw_map table<string, any>
---@return table<string, ConfigValue> matched
---@return ConfigDiagnostic[] diagnostics
function ConfigRegistry:ingest_raw(layer, raw_map)
    if layer ~= 'file' and layer ~= 'script_opts' then
        raise(std.ValueError("ConfigRegistry:ingest_raw only accepts 'file' or 'script_opts'"))
    end
    if type(raw_map) ~= 'table' then
        raise(std.TypeError('ConfigRegistry:ingest_raw expects a raw key-value table'))
    end
    local slot = layer == 'file' and 'default' or nil
    return self:_resolve_raw_bucket(layer, raw_map, slot, nil, false)
end

---@param storage_id     string
---@param raw_map        table<string, any>
---@param resolver       ConfigRawResolver?
---@param ignore_unknown boolean?
---@return table<string, ConfigValue> matched
---@return ConfigDiagnostic[] diagnostics
function ConfigRegistry:ingest_storage_raw(storage_id, raw_map, resolver, ignore_unknown)
    if type(storage_id) ~= 'string' or storage_id == '' then
        raise(std.ValueError('ConfigRegistry:ingest_storage_raw expects a non-empty storage_id'))
    end
    if type(raw_map) ~= 'table' then
        raise(std.TypeError('ConfigRegistry:ingest_storage_raw expects a raw key-value table'))
    end
    return self:_resolve_raw_bucket('file', raw_map, storage_id, resolver, ignore_unknown == true)
end

---@param options _RegistrySealOptions?
---@return table<ConfigLayer, table<string, ConfigValue>> resolved
---@return ConfigDiagnostic[] diagnostics
function ConfigRegistry:seal(options)
    if self._sealed then
        return { file = {}, script_opts = {} }, {}
    end
    self._sealed = true
    local pending_slots = self._pending_file_slots
    local pending_script_opts = self._pending_script_opts
    self._pending_file_slots = {}
    self._pending_script_opts = {}

    local file_matched = {}
    local diagnostics = {}
    local consumed_slots = {}
    local storage_specs = options and options.storage_specs or nil

    if storage_specs ~= nil then
        for _, spec in ipairs(storage_specs) do
            local bucket = pending_slots[spec.id]
            consumed_slots[spec.id] = true
            if bucket ~= nil then
                local slot_matched, slot_diags = self:_resolve_raw_bucket(
                    'file', bucket, spec.id, spec.resolve, spec.ignore_unknown == true
                )
                for key, value in pairs(slot_matched) do
                    file_matched[key] = value
                end
                for _, diag in ipairs(slot_diags) do
                    diagnostics[#diagnostics + 1] = diag
                end
            end
        end
    end

    local remaining_slots = {}
    for slot_id in pairs(pending_slots) do
        if not consumed_slots[slot_id] then
            remaining_slots[#remaining_slots + 1] = slot_id
        end
    end
    table.sort(remaining_slots)
    for _, slot_id in ipairs(remaining_slots) do
        local slot_matched, slot_diags = self:_resolve_raw_bucket('file', pending_slots[slot_id], slot_id, nil, false)
        for key, value in pairs(slot_matched) do
            file_matched[key] = value
        end
        for _, diag in ipairs(slot_diags) do
            diagnostics[#diagnostics + 1] = diag
        end
    end

    local opts_matched, opts_diags = self:_resolve_raw_bucket('script_opts', pending_script_opts, nil, nil, false)
    for _, diag in ipairs(opts_diags) do
        diagnostics[#diagnostics + 1] = diag
    end

    return {
        file = file_matched,
        script_opts = opts_matched
    },
        diagnostics
end

M.ConfigRegistry = ConfigRegistry
M.matches_prefix = matches_prefix

return M
