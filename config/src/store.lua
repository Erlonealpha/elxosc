-- Configuration management store: 5-layer value resolution, per-item access
-- guard, batch transactions, tiered/source-filtered listeners, reset,
-- transient overrides, dirty tracking, and explicit persistence.

---@namespace elxosc
---@using elxosc
---@using elxosc.config

local std = require 'elxlibs.std'
local schema_mod = require 'config.src.schema'
local registry_mod = require 'config.src.registry'
local backend_mod = require 'config.src.backend'

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local string = string
local table = table
local tostring = tostring
local type = type
local format = string.format
local raise = std.raise
local ConfigRegistry = registry_mod.ConfigRegistry
local matches_prefix = registry_mod.matches_prefix
local can_write = schema_mod.can_write

---@class mod.config.src.store
local M = {}

local MAX_DISPATCH_PASSES = 64

---@alias config.ConfigKeyMode 'full' | 'relative' | 'name'

---@type table<ConfigKeyMode, true>
local KEY_MODES = { full = true, relative = true, name = true }

---@class config._StorageMountOptions
---@field id              string
---@field backend         ConfigBackendSpec
---@field prefixes?       string[]
---@field key_mode?       ConfigKeyMode
---@field ignore_unknown? boolean
---@field writable?       boolean
---@field auto_load?      boolean

---@class config.StorageMount
---@field id             string
---@field backend        ConfigBackendSpec
---@field prefixes       string[]
---@field key_mode       ConfigKeyMode
---@field ignore_unknown boolean
---@field writable       boolean
---@field loaded         boolean

---@class config._ConfigSaveOptions
---@field storage? string
---@field prefix?  string

---@class config._ConfigStoreTransaction
---@field registry_mark  integer?
---@field storage_mark   integer
---@field routes         table<string, { mount: StorageMount?, key: string? }>
---@field layers         table<ConfigLayer, table<string, ConfigValue>>
---@field persisted_file table<string, ConfigValue>

---@class config.ConfigChangeEvent
---@field key               string
---@field old_value         ConfigValue
---@field new_value         ConfigValue
---@field old_layer         ConfigLayer
---@field new_layer         ConfigLayer
---@field layer             ConfigLayer
---@field source            string
---@field actor             string
---@field effective_changed boolean

---@alias config.ConfigChangeListener fun(event: ConfigChangeEvent)

---@class config.ConfigInspectEntry
---@field key             string
---@field type            ConfigValueType
---@field owner           string
---@field access          ConfigAccess
---@field value           ConfigValue
---@field effective_layer ConfigLayer
---@field default         ConfigValue
---@field layers          table<ConfigLayer, ConfigValue?>
---@field dirty           boolean
---@field storage_id?     string
---@field item            ConfigItem

---@class config._ConfigStoreOptions
---@field registry?      ConfigRegistry
---@field backend?       ConfigBackendSpec
---@field on_diagnostic? fun(diagnostic: ConfigDiagnostic)

---@class config._ConfigWriteOptions
---@field layer?  ConfigLayer
---@field actor?  string
---@field source? string

---@class config._ConfigResetOptions
---@field actor?          string
---@field source?         string
---@field transient_only? boolean
---@field keep_file?      boolean

---@class config._ConfigListenerOptions
---@field phase?          ConfigPhase
---@field sources?        string[]
---@field ignore_sources? string[]
---@field layers?         ConfigLayer[]
---@field only_effective? boolean

---@class config._ConfigApplyOptions
---@field source?  string
---@field actor?   string
---@field silent?  boolean
---@field storage? string
---@field reload?  boolean

---@class config._ConfigDiscardOptions
---@field actor?           string
---@field source?          string
---@field clear_transient? boolean

---@param list       string[]?
---@param field_name string
---@return table<string, true>?
local function to_string_set(list, field_name)
    if list == nil then
        return nil
    end
    if type(list) ~= 'table' then
        raise(std.TypeError(format('%s must be an array of strings', field_name)))
    end
    local set = {}
    for _, value in ipairs(list) do
        if type(value) ~= 'string' or value == '' then
            raise(std.TypeError(format('%s entries must be non-empty strings', field_name)))
        end
        set[value] = true
    end
    return set
end

---@param source table<string, any>
---@return table<string, any>
local function shallow_copy(source)
    local copy = {}
    for key, value in pairs(source) do
        copy[key] = value
    end
    return copy
end

---@class config.ConfigSubscription: std.object
---@field kind              'key' | 'prefix' | 'any'
---@field target            string?
---@field phase             ConfigPhase
---@field sources           table<string, true>?
---@field ignore_sources    table<string, true>?
---@field layers            table<string, true>?
---@field only_effective    boolean
---@field private _active   boolean
---@field private _callback ConfigChangeListener?
---@field private _store    ConfigStore?
---@overload fun(options: table): self
local ConfigSubscription = std.class.new('ConfigSubscription')

---@param options table
function ConfigSubscription:__init(options)
    self.kind = options.kind
    self.target = options.target
    self.phase = options.phase
    self.sources = options.sources
    self.ignore_sources = options.ignore_sources
    self.layers = options.layers
    self.only_effective = options.only_effective
    self._active = true
    self._callback = options.callback
    self._store = options.store
end

---@return boolean
function ConfigSubscription:is_active()
    return self._active
end

---@return boolean disposed
function ConfigSubscription:dispose()
    if not self._active then
        return false
    end
    self._active = false
    local store = self._store
    self._callback = nil
    self._store = nil
    if store ~= nil then
        store:_remove_subscription(self)
    end
    return true
end

---@param event ConfigChangeEvent
---@return boolean
function ConfigSubscription:matches(event)
    if not self._active then
        return false
    end
    if self.only_effective and not event.effective_changed then
        return false
    end
    local event_key = event.key
    if self.kind == 'key' and event_key ~= self.target then
        return false
    end
    if self.kind == 'prefix' then
        local prefix = self.target
        if type(prefix) ~= 'string' then
            return false
        end
        if not matches_prefix(event_key, prefix) then
            return false
        end
    end
    if self.sources ~= nil and not self.sources[event.source] then
        return false
    end
    if self.ignore_sources ~= nil and self.ignore_sources[event.source] then
        return false
    end
    if self.layers ~= nil and not self.layers[event.layer] then
        return false
    end
    return true
end

---@param event ConfigChangeEvent
function ConfigSubscription:notify(event)
    if not self._active then
        return
    end
    local callback = self._callback
    if callback ~= nil then
        callback(event)
    end
end

---@class config.ConfigStore: std.object
---@field registry                ConfigRegistry
---@field backend                 ConfigBackendSpec?
---@field on_diagnostic           (fun(diagnostic: ConfigDiagnostic))?
---@field private _storages       table<string, StorageMount>
---@field private _storage_order  string[]
---@field private _layers         table<ConfigLayer, table<string, ConfigValue>>
---@field private _persisted_file table<string, ConfigValue>
---@field private _subscriptions  ConfigSubscription[]
---@field private _batch_depth    integer
---@field private _batch_events   ConfigChangeEvent[]
---@field private _transaction    _ConfigStoreTransaction?
---@field private _dispatching    boolean
---@field private _pending_events ConfigChangeEvent[]
---@overload fun(options?: _ConfigStoreOptions): self
local ConfigStore = std.class.new('ConfigStore')

---@param options _ConfigStoreOptions?
function ConfigStore:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore expects an options table'))
    end
    options = options or {}
    if options.registry ~= nil and not std.isinstance(options.registry, ConfigRegistry) then
        raise(std.TypeError('ConfigStore.registry must be a ConfigRegistry'))
    end
    if options.backend ~= nil and not backend_mod.is_backend(options.backend) then
        raise(std.TypeError('ConfigStore.backend must be a ConfigBackend'))
    end
    if options.on_diagnostic ~= nil and type(options.on_diagnostic) ~= 'function' then
        raise(std.TypeError('ConfigStore.on_diagnostic must be a function'))
    end
    self.registry = options.registry or ConfigRegistry()
    self.backend = options.backend
    self.on_diagnostic = options.on_diagnostic
    self._storages = {}
    self._storage_order = {}
    self._layers = { file = {}, script_opts = {}, user = {}, transient = {} }
    self._persisted_file = {}
    self._subscriptions = {}
    self._batch_depth = 0
    self._batch_events = {}
    self._dispatching = false
    self._pending_events = {}
    if options.backend ~= nil then
        self._storages.default = {
            id = 'default',
            backend = options.backend,
            prefixes = {},
            key_mode = 'full',
            ignore_unknown = false,
            writable = true,
            loaded = false
        }
        self._storage_order[1] = 'default'
    end
end

---@param diagnostics ConfigDiagnostic[]
function ConfigStore:_emit_diagnostics(diagnostics)
    local handler = self.on_diagnostic
    if handler == nil then
        return
    end
    for _, diagnostic in ipairs(diagnostics) do
        handler(diagnostic)
    end
end

---@param prefixes string[]?
---@return string[]
local function normalize_prefixes(prefixes)
    if prefixes == nil then
        return {}
    end
    if type(prefixes) ~= 'table' then
        raise(std.TypeError('storage prefixes must be an array of strings'))
    end
    local normalized = {}
    local seen = {}
    for _, raw_prefix in ipairs(prefixes) do
        if type(raw_prefix) ~= 'string' or raw_prefix == '' then
            raise(std.ValueError('storage prefix must be a non-empty string'))
        end
        local cleaned = raw_prefix:gsub('%.+$', '')
        if not schema_mod.is_valid_key(cleaned) then
            raise(std.ValueError(format("invalid storage prefix '%s'", raw_prefix)))
        end
        if not seen[cleaned] then
            seen[cleaned] = true
            normalized[#normalized + 1] = cleaned
        end
    end
    return normalized
end

---@param mount StorageMount
---@param item  ConfigItem
---@return string
local function compute_persisted_key(mount, item)
    if mount.key_mode == 'full' then
        return item.key
    end
    if mount.key_mode == 'name' then
        return item.name
    end
    local best_prefix = nil
    for _, prefix in ipairs(mount.prefixes) do
        if matches_prefix(item.key, prefix) then
            if best_prefix == nil or #prefix > #best_prefix then
                best_prefix = prefix
            end
        end
    end
    if best_prefix ~= nil and item.key:sub(1, #best_prefix + 1) == best_prefix .. '.' then
        return item.key:sub(#best_prefix + 2)
    end
    return item.key
end

---@param id string
---@return StorageMount?
function ConfigStore:get_storage(id)
    if type(id) ~= 'string' then
        return nil
    end
    return self._storages[id]
end

---@return StorageMount[]
function ConfigStore:list_storages()
    local list = {}
    for index, storage_id in ipairs(self._storage_order) do
        list[index] = self._storages[storage_id]
    end
    return list
end

---@param key_or_item string | ConfigItem
---@return StorageMount? mount
---@return string? persisted_key
function ConfigStore:resolve_storage(key_or_item)
    local item
    if type(key_or_item) == 'string' then
        item = self:_require_item(key_or_item)
    else
        item = key_or_item
    end
    local mount
    if item.storage ~= nil then
        mount = self._storages[item.storage]
    else
        local best_len = -1
        for _, storage_id in ipairs(self._storage_order) do
            local candidate = self._storages[storage_id]
            for _, prefix in ipairs(candidate.prefixes) do
                if matches_prefix(item.key, prefix) and #prefix > best_len then
                    best_len = #prefix
                    mount = candidate
                end
            end
        end
        if mount == nil then
            mount = self._storages.default
        end
    end
    if mount == nil then
        return nil, nil
    end
    return mount, compute_persisted_key(mount, item)
end

---@param transaction? _ConfigStoreTransaction
function ConfigStore:_validate_storage_routing(transaction)
    ---@type table<string, table<string, string>>
    local seen_by_mount = {}
    ---@type table<string, table<string, string>>
    local readable_by_mount = {}
    local allowed = {}
    if transaction then
        for index = transaction.storage_mark + 1, #self._storage_order do
            allowed[self._storage_order[index]] = true
        end
        allowed.default = true
    end
    for _, item in ipairs(self.registry:list()) do
        if item.storage ~= nil and self._storages[item.storage] == nil then
            raise(std.ValueError(format("config item '%s' references unknown storage '%s'", item.key, item.storage)))
        end
        local mount, persisted_key = self:resolve_storage(item)
        if transaction then
            local previous = transaction.routes[item.key]
            if previous then
                if previous.mount ~= mount or previous.key ~= persisted_key then
                    raise(std.ValueError('cannot redirect existing config item: ' .. item.key))
                end
            elseif mount and not allowed[mount.id] then
                raise(std.ValueError(format("storage '%s' is not open to '%s'", mount.id, item.key)))
            end
        end
        if mount ~= nil and persisted_key ~= nil then
            local seen = seen_by_mount[mount.id]
            if seen == nil then
                seen = {}
                seen_by_mount[mount.id] = seen
            end
            local existing = seen[persisted_key]
            if existing ~= nil and existing ~= item.key then
                raise(
                    std.ValueError(
                        format(
                            "config storage '%s' key_mode '%s' collision on '%s' between '%s' and '%s'", mount.id,
                            mount.key_mode, persisted_key, existing, item.key
                        )
                    )
                )
            end
            seen[persisted_key] = item.key
            local readable = readable_by_mount[mount.id]
            if readable == nil then
                readable = {}
                readable_by_mount[mount.id] = readable
            end
            local function claim(raw_key)
                local previous = readable[raw_key]
                if previous ~= nil and previous ~= item.key then
                    raise(
                        std.ValueError(
                            format(
                                "config storage '%s' raw key '%s' resolves to both '%s' and '%s'", mount.id, raw_key,
                                previous, item.key
                            )
                        )
                    )
                end
                readable[raw_key] = item.key
            end
            claim(persisted_key)
            for _, alias in ipairs(item:get_aliases()) do
                claim(alias)
            end
        end
    end
end

---@param mount StorageMount
---@return ConfigRawResolver
function ConfigStore:_build_storage_resolver(mount)
    ---@type table<string, ConfigItem>
    local canonical_map = {}
    ---@type table<string, ConfigItem>
    local alias_map = {}
    for _, item in ipairs(self.registry:list()) do
        local owner_mount, persisted_key = self:resolve_storage(item)
        if owner_mount == mount and persisted_key ~= nil then
            canonical_map[persisted_key] = item
            for _, alias in ipairs(item:get_aliases()) do
                alias_map[alias] = item
            end
        end
    end
    return function (raw_key)
        local direct = canonical_map[raw_key]
        if direct ~= nil then
            return direct, direct.key, true
        end
        local aliased = alias_map[raw_key]
        if aliased ~= nil then
            return aliased, aliased.key, false
        end
        return nil, nil, false
    end
end

---@param mount   StorageMount
---@param options _ConfigApplyOptions?
---@return boolean ok
---@return ConfigDiagnostic[] diagnostics
function ConfigStore:_load_storage_mount(mount, options)
    options = options or {}
    local raw_map, load_diags = mount.backend:load()
    local diagnostics = {}
    local has_error = false
    for _, diag in ipairs(load_diags or {}) do
        if diag.storage_id == nil then
            diag.storage_id = mount.id
        end
        diagnostics[#diagnostics + 1] = diag
        if diag.level == 'error' then
            has_error = true
        end
    end
    self:_emit_diagnostics(load_diags or {})
    if has_error then
        return false, diagnostics
    end
    mount.loaded = true
    local resolver = self:_build_storage_resolver(mount)
    local matched, ingest_diags = self.registry:ingest_storage_raw(
        mount.id, raw_map or {}, resolver, mount.ignore_unknown
    )
    local source = options.source or 'file'
    local actor = options.actor or 'host'
    local silent = options.silent == true
    local keys = {}
    for key in pairs(matched) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    self:batch(function ()
        for _, key in ipairs(keys) do
            local value = matched[key]
            self._persisted_file[key] = value
            self:_write_layer_value('file', key, value, source, actor, silent)
        end
    end)
    self:_emit_diagnostics(ingest_diags)
    for _, diag in ipairs(ingest_diags) do
        diagnostics[#diagnostics + 1] = diag
    end
    return true, diagnostics
end

---@param spec _StorageMountOptions
---@return StorageMount mount
---@return ConfigDiagnostic[] diagnostics
function ConfigStore:mount_storage(spec)
    if self:is_sealed() then
        raise(std.RuntimeError('ConfigStore is sealed; mounting new storage is not allowed'))
    end
    if type(spec) ~= 'table' then
        raise(std.TypeError('ConfigStore:mount_storage expects a spec table'))
    end
    if type(spec.id) ~= 'string' or spec.id == '' then
        raise(std.ValueError('storage id must be a non-empty string'))
    end
    if self._storages[spec.id] ~= nil then
        raise(std.ValueError(format("duplicate config storage id '%s'", spec.id)))
    end
    if not backend_mod.is_backend(spec.backend) then
        raise(std.TypeError('storage backend must implement load() and save(payload)'))
    end
    local key_mode = spec.key_mode ~= nil and spec.key_mode or 'full'
    if not KEY_MODES[key_mode] then
        raise(std.ValueError(format("unsupported storage key_mode '%s'", tostring(key_mode))))
    end
    local prefixes = normalize_prefixes(spec.prefixes)
    for _, existing_id in ipairs(self._storage_order) do
        local existing = self._storages[existing_id]
        for _, existing_prefix in ipairs(existing.prefixes) do
            for _, new_prefix in ipairs(prefixes) do
                if existing_prefix == new_prefix then
                    raise(
                        std.ValueError(
                            format("storage prefix '%s' is already mounted by '%s'", new_prefix, existing_id)
                        )
                    )
                end
            end
        end
    end

    ---@type StorageMount
    local mount = {
        id = spec.id,
        backend = spec.backend,
        prefixes = prefixes,
        key_mode = key_mode,
        ignore_unknown = spec.ignore_unknown == true,
        writable = spec.writable ~= false,
        loaded = false
    }
    self._storages[mount.id] = mount
    self._storage_order[#self._storage_order + 1] = mount.id
    if mount.id == 'default' then
        self.backend = mount.backend
    end

    local diagnostics = {}
    if spec.auto_load ~= false then
        local _, load_diags = self:_load_storage_mount(mount, { silent = true })
        diagnostics = load_diags
    end
    return mount, diagnostics
end

---@private
---@return table<ConfigLayer, table<string, ConfigValue>>
function ConfigStore:_copy_layers()
    return {
        file = shallow_copy(self._layers.file),
        script_opts = shallow_copy(self._layers.script_opts),
        user = shallow_copy(self._layers.user),
        transient = shallow_copy(self._layers.transient)
    }
end

--- Own the outer batch. Even a sealed store can have tentative value writes.
---@return _ConfigStoreTransaction
function ConfigStore:begin_transaction()
    if self._batch_depth ~= 0 or self._dispatching then
        raise(std.RuntimeError('cannot begin a Define transaction inside a batch or listener'))
    end
    ---@type _ConfigStoreTransaction
    local transaction = {
        storage_mark = #self._storage_order,
        routes = {},
        layers = self:_copy_layers(),
        persisted_file = shallow_copy(self._persisted_file)
    }
    if not self:is_sealed() then
        transaction.registry_mark = self.registry:begin_transaction()
    end
    for _, item in ipairs(self.registry:list()) do
        local mount, key = self:resolve_storage(item)
        transaction.routes[item.key] = { mount = mount, key = key }
    end
    self._transaction = transaction
    self._batch_depth = 1
    return transaction
end

---@private
---@param transaction _ConfigStoreTransaction
function ConfigStore:_check_transaction(transaction)
    if not transaction or self._transaction ~= transaction or self._batch_depth ~= 1 then
        raise(std.RuntimeError('expected the active outer Define transaction'))
    end
end

---@param transaction _ConfigStoreTransaction
function ConfigStore:validate_transaction(transaction)
    self:_check_transaction(transaction)
    self:_validate_storage_routing(transaction)
end

---@param transaction _ConfigStoreTransaction
function ConfigStore:rollback_transaction(transaction)
    self:_check_transaction(transaction)
    if transaction.registry_mark then
        self.registry:rollback_transaction(transaction.registry_mark)
    end
    for index = #self._storage_order, transaction.storage_mark + 1, -1 do
        local storage_id = self._storage_order[index]
        self._storages[storage_id] = nil
        self._storage_order[index] = nil
        self.registry:clear_storage_pending(storage_id)
    end
    self.backend = self._storages.default and self._storages.default.backend or nil
    self._layers = transaction.layers
    self._persisted_file = transaction.persisted_file
    self._transaction = nil
    self._batch_depth = 0
    self._batch_events = {}
end

---@param key string
---@return ConfigItem
function ConfigStore:_require_item(key)
    if type(key) ~= 'string' or key == '' then
        raise(std.TypeError('config key must be a non-empty string'))
    end
    local item = self.registry:get(key)
    if item == nil then
        raise(std.ValueError(format("unknown config key '%s'", key)))
    end
    return item
end

---@param item ConfigItem
---@return ConfigValue value
---@return ConfigLayer layer
function ConfigStore:_resolve_effective(item)
    local key = item.key
    local transient_value = self._layers.transient[key]
    if transient_value ~= nil then
        return transient_value, 'transient'
    end
    local user_value = self._layers.user[key]
    if user_value ~= nil then
        return user_value, 'user'
    end
    local opts_value = self._layers.script_opts[key]
    if opts_value ~= nil then
        return opts_value, 'script_opts'
    end
    local file_value = self._layers.file[key]
    if file_value ~= nil then
        return file_value, 'file'
    end
    return item.default, 'default'
end

---@param key string
---@return ConfigValue?
function ConfigStore:_persisted_target(key)
    local user_value = self._layers.user[key]
    if user_value ~= nil then
        return user_value
    end
    return self._layers.file[key]
end

---@param key string
---@return boolean
function ConfigStore:has(key)
    return type(key) == 'string' and self.registry:has(key)
end

---@return boolean
function ConfigStore:is_sealed()
    return self.registry:is_sealed()
end

---@param key string
---@return ConfigValue
function ConfigStore:get(key)
    local item = self:_require_item(key)
    local value = self:_resolve_effective(item)
    return value
end

---@param key   string
---@param layer ConfigLayer
---@return ConfigValue?
function ConfigStore:get_layer(key, layer)
    local item = self:_require_item(key)
    if not schema_mod.LAYER_PRIORITY[layer] then
        raise(std.ValueError(format("unknown config layer '%s'", tostring(layer))))
    end
    if layer == 'default' then
        return item.default
    end
    return self._layers[layer][key]
end

---@param key string
---@return ConfigLayer
function ConfigStore:effective_layer(key)
    local item = self:_require_item(key)
    local _, layer = self:_resolve_effective(item)
    return layer
end

---@param key string
---@return boolean
function ConfigStore:is_key_dirty(key)
    self:_require_item(key)
    return self:_persisted_target(key) ~= self._persisted_file[key]
end

---@return boolean
function ConfigStore:is_dirty()
    for _, item in ipairs(self.registry:list()) do
        if self:_persisted_target(item.key) ~= self._persisted_file[item.key] then
            return true
        end
    end
    return false
end

---@return string[]
function ConfigStore:dirty_keys()
    local result = {}
    for _, item in ipairs(self.registry:list()) do
        if self:_persisted_target(item.key) ~= self._persisted_file[item.key] then
            result[#result + 1] = item.key
        end
    end
    return result
end

---@param key string
---@return ConfigInspectEntry
function ConfigStore:inspect(key)
    local item = self:_require_item(key)
    local value, active_layer = self:_resolve_effective(item)
    local mount = self:resolve_storage(item)
    return {
        key = item.key,
        type = item.type,
        owner = item.owner,
        access = item.access,
        value = value,
        effective_layer = active_layer,
        default = item.default,
        layers = {
            default = item.default,
            file = self._layers.file[key],
            script_opts = self._layers.script_opts[key],
            user = self._layers.user[key],
            transient = self._layers.transient[key]
        },
        dirty = self:_persisted_target(key) ~= self._persisted_file[key],
        storage_id = mount and mount.id or nil,
        item = item
    }
end

---@param prefix string?
---@return string[]
function ConfigStore:list(prefix)
    local items = self.registry:list(prefix)
    local keys = {}
    for index, item in ipairs(items) do
        keys[index] = item.key
    end
    return keys
end

---@param events ConfigChangeEvent[]
---@return ConfigChangeEvent[]
local function coalesce_events(events)
    local order = {}
    local by_key = {}
    for _, event in ipairs(events) do
        local existing = by_key[event.key]
        if existing == nil then
            local copy = {
                key = event.key,
                old_value = event.old_value,
                new_value = event.new_value,
                old_layer = event.old_layer,
                new_layer = event.new_layer,
                layer = event.layer,
                source = event.source,
                actor = event.actor,
                effective_changed = event.old_value ~= event.new_value
            }
            by_key[event.key] = copy
            order[#order + 1] = copy
        else
            existing.new_value = event.new_value
            existing.new_layer = event.new_layer
            existing.layer = event.layer
            existing.source = event.source
            existing.actor = event.actor
            existing.effective_changed = existing.old_value ~= existing.new_value
        end
    end
    return order
end

---@param events    ConfigChangeEvent[]
---@param on_error? fun(err: any)
function ConfigStore:_dispatch(events, on_error)
    if #events == 0 then
        return
    end
    for _, event in ipairs(events) do
        self._pending_events[#self._pending_events + 1] = event
    end
    if self._dispatching then
        return
    end
    self._dispatching = true
    local passes = 0
    local ok, err = pcall(function ()
        while #self._pending_events > 0 do
            passes = passes + 1
            if passes > MAX_DISPATCH_PASSES then
                raise(std.RuntimeError('ConfigStore listener re-entrancy limit exceeded'))
            end
            local current_batch = self._pending_events
            self._pending_events = {}
            local snapshot_subs = {}
            for index, subscription in ipairs(self._subscriptions) do
                snapshot_subs[index] = subscription
            end
            for _, phase in ipairs(schema_mod.PHASES) do
                for _, event in ipairs(current_batch) do
                    for _, subscription in ipairs(snapshot_subs) do
                        if subscription.phase == phase and subscription:matches(event) then
                            if on_error then
                                local notified, reason = pcall(subscription.notify, subscription, event)
                                if not notified then
                                    on_error(reason)
                                end
                            else
                                subscription:notify(event)
                            end
                        end
                    end
                end
            end
        end
    end)
    self._dispatching = false
    self:_compact_subscriptions()
    if not ok then
        self._pending_events = {}
        raise(err)
    end
end

--- Called after preflight and publication, with registration authority expired.
---@param transaction _ConfigStoreTransaction
---@param on_error?   fun(err: any)
function ConfigStore:commit_transaction(transaction, on_error)
    self:_check_transaction(transaction)
    if transaction.registry_mark then
        self.registry:commit_transaction(transaction.registry_mark)
    end
    local buffered = self._batch_events
    self._batch_depth = 0
    self._batch_events = {}
    -- Listeners see committed data, but must not persist a partial Define session.
    local ok, err = pcall(self._dispatch, self, coalesce_events(buffered), on_error)
    self._transaction = nil
    if not ok then
        raise(err)
    end
end

---@param event ConfigChangeEvent
function ConfigStore:_record_event(event)
    if self._batch_depth > 0 then
        self._batch_events[#self._batch_events + 1] = event
    else
        self:_dispatch({ event })
    end
end

---@param layer      ConfigLayer
---@param key        string
---@param next_value ConfigValue?
---@param source     string
---@param actor      string
---@param silent     boolean?
function ConfigStore:_write_layer_value(layer, key, next_value, source, actor, silent)
    local item = self:_require_item(key)
    local old_value, old_layer = self:_resolve_effective(item)
    local previous_layer_value = self._layers[layer][key]
    if previous_layer_value == next_value then
        return
    end
    self._layers[layer][key] = next_value
    if silent then
        return
    end
    local new_value, new_layer = self:_resolve_effective(item)
    self:_record_event({
        key = key,
        old_value = old_value,
        new_value = new_value,
        old_layer = old_layer,
        new_layer = new_layer,
        layer = layer,
        source = source,
        actor = actor,
        effective_changed = old_value ~= new_value
    })
end

---@param key     string
---@param value   any
---@param options _ConfigWriteOptions?
---@return boolean ok
---@return string? err
function ConfigStore:set(key, value, options)
    if type(key) ~= 'string' or key == '' then
        raise(std.TypeError('ConfigStore:set expects a non-empty string key'))
    end
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:set expects an optional options table'))
    end
    options = options or {}
    local layer = options.layer or 'user'
    local actor = options.actor or 'core'
    local source = options.source or 'command'

    local item = self.registry:get(key)
    if item == nil then
        return false, format("unknown config key '%s'", key)
    end
    if layer == 'default' then
        return false, "cannot mutate 'default' layer at runtime"
    end
    local allowed, deny_reason = can_write(item, actor, layer)
    if not allowed then
        return false, deny_reason
    end
    local valid, normalized = item:validate(value, false)
    if not valid then
        return false, tostring(normalized)
    end
    self:_write_layer_value(layer, key, normalized, source, actor, false)
    return true, nil
end

---@param key     string
---@param value   any
---@param options _ConfigWriteOptions?
---@return boolean ok
---@return string? err
function ConfigStore:set_transient(key, value, options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:set_transient expects an optional options table'))
    end
    local merged = {
        layer = 'transient',
        actor = options and options.actor or 'core',
        source = options and options.source or 'command'
    }
    return self:set(key, value, merged)
end

---@param key     string
---@param options _ConfigWriteOptions?
---@return boolean ok
---@return string? err
function ConfigStore:clear_transient(key, options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:clear_transient expects an optional options table'))
    end
    return self:reset(key, {
        actor = options and options.actor or 'core',
        source = options and options.source or 'reset',
        transient_only = true
    })
end

---@param key     string
---@param options _ConfigResetOptions?
---@return boolean ok
---@return string? err
function ConfigStore:reset(key, options)
    if type(key) ~= 'string' or key == '' then
        raise(std.TypeError('ConfigStore:reset expects a non-empty string key'))
    end
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:reset expects an optional options table'))
    end
    options = options or {}
    local actor = options.actor or 'reset'
    local source = options.source or 'reset'
    local transient_only = options.transient_only == true
    local keep_file = options.keep_file == true

    local item = self.registry:get(key)
    if item == nil then
        return false, format("unknown config key '%s'", key)
    end
    local check_layer = transient_only and 'transient' or 'user'
    local allowed, deny_reason = can_write(item, actor, check_layer)
    if not allowed then
        return false, deny_reason
    end

    local old_value, old_layer = self:_resolve_effective(item)
    local mutated = false
    local mutated_layer = transient_only and 'transient' or 'user'

    if self._layers.transient[key] ~= nil then
        self._layers.transient[key] = nil
        mutated = true
        mutated_layer = 'transient'
    end
    if not transient_only then
        if self._layers.user[key] ~= nil then
            self._layers.user[key] = nil
            mutated = true
            mutated_layer = 'user'
        end
        if not keep_file and self._layers.file[key] ~= nil then
            self._layers.file[key] = nil
            mutated = true
            mutated_layer = 'file'
        end
    end

    if mutated then
        local new_value, new_layer = self:_resolve_effective(item)
        self:_record_event({
            key = key,
            old_value = old_value,
            new_value = new_value,
            old_layer = old_layer,
            new_layer = new_layer,
            layer = mutated_layer,
            source = source,
            actor = actor,
            effective_changed = old_value ~= new_value
        })
    end
    return true, nil
end

---@param prefix  string
---@param options _ConfigResetOptions?
---@return integer count
---@return string[] keys
function ConfigStore:reset_namespace(prefix, options)
    if type(prefix) ~= 'string' then
        raise(std.TypeError('ConfigStore:reset_namespace expects a string prefix'))
    end
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:reset_namespace expects an optional options table'))
    end
    options = options or {}
    local actor = options.actor or 'reset'
    local transient_only = options.transient_only == true
    local check_layer = transient_only and 'transient' or 'user'
    local items = self.registry:list(prefix)
    local reset_keys = {}
    self:batch(function ()
        for _, item in ipairs(items) do
            local allowed = can_write(item, actor, check_layer)
            if allowed then
                local had_override = self._layers.transient[item.key] ~= nil
                    or (not transient_only
                        and (self._layers.user[item.key] ~= nil
                            or (not options.keep_file and self._layers.file[item.key] ~= nil)))
                if had_override then
                    self:reset(item.key, options)
                    reset_keys[#reset_keys + 1] = item.key
                end
            end
        end
    end)
    return #reset_keys, reset_keys
end

---@param options _ConfigResetOptions?
---@return integer count
---@return string[] keys
function ConfigStore:reset_all(options)
    return self:reset_namespace('', options)
end

---@param layer   ConfigLayer
---@param raw_map table<string, any>
---@param options _ConfigApplyOptions?
---@return integer applied_count
---@return ConfigDiagnostic[] diagnostics
function ConfigStore:apply_raw(layer, raw_map, options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:apply_raw expects an optional options table'))
    end
    options = options or {}
    local matched, diagnostics
    if layer == 'file' and (options.storage ~= nil or self._storages.default ~= nil) then
        local storage_id = options.storage or 'default'
        local mount = self._storages[storage_id]
        if mount ~= nil then
            local resolver = self:_build_storage_resolver(mount)
            matched, diagnostics = self.registry:ingest_storage_raw(mount.id, raw_map, resolver, mount.ignore_unknown)
        else
            matched, diagnostics = self.registry:ingest_storage_raw(storage_id, raw_map, nil, false)
        end
    else
        matched, diagnostics = self.registry:ingest_raw(layer, raw_map)
    end
    local source = options.source or tostring(layer)
    local actor = options.actor or 'host'
    local silent = options.silent == true
    local applied = 0
    local keys = {}
    for key in pairs(matched) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    self:batch(function ()
        for _, key in ipairs(keys) do
            local value = matched[key]
            if layer == 'file' then
                self._persisted_file[key] = value
            end
            self:_write_layer_value(layer, key, value, source, actor, silent)
            applied = applied + 1
        end
    end)
    self:_emit_diagnostics(diagnostics)
    return applied, diagnostics
end

---@param options _ConfigApplyOptions?
---@return boolean ok
---@return ConfigDiagnostic[] diagnostics
function ConfigStore:load_backend(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:load_backend expects an optional options table'))
    end
    options = options or {}
    if #self._storage_order == 0 then
        return false, {
                {
                    level = 'error',
                    code = 'no_backend',
                    message = 'ConfigStore has no persistence backend configured'
                }
            }
    end
    if options.storage ~= nil then
        local mount = self._storages[options.storage]
        if mount == nil then
            return false, {
                    {
                        level = 'error',
                        code = 'unknown_storage',
                        storage_id = tostring(options.storage),
                        message = format("unknown config storage '%s'", tostring(options.storage))
                    }
                }
        end
        return self:_load_storage_mount(mount, options)
    end
    local all_ok = true
    local diagnostics = {}
    for _, storage_id in ipairs(self._storage_order) do
        local mount = self._storages[storage_id]
        local should_load = options.reload == true or not mount.loaded or storage_id == 'default'
        if should_load then
            local mount_ok, mount_diags = self:_load_storage_mount(mount, options)
            if not mount_ok then
                all_ok = false
            end
            for _, diag in ipairs(mount_diags) do
                diagnostics[#diagnostics + 1] = diag
            end
        end
    end
    return all_ok, diagnostics
end

---@param options _ConfigApplyOptions?
---@return ConfigDiagnostic[] diagnostics
function ConfigStore:seal(options)
    if self._transaction then
        raise(std.RuntimeError('cannot seal during Define initialization'))
    end
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:seal expects an optional options table'))
    end
    options = options or {}
    self:_validate_storage_routing()
    ---@type _StorageSealSpec[]
    local storage_specs = {}
    for index, storage_id in ipairs(self._storage_order) do
        local mount = self._storages[storage_id]
        storage_specs[index] = {
            id = mount.id,
            resolve = self:_build_storage_resolver(mount),
            ignore_unknown = mount.ignore_unknown
        }
    end
    local resolved, diagnostics = self.registry:seal({ storage_specs = storage_specs })
    local actor = options.actor or 'host'
    local silent = options.silent == true
    self:batch(function ()
        local file_keys = {}
        for key in pairs(resolved.file) do
            file_keys[#file_keys + 1] = key
        end
        table.sort(file_keys)
        for _, key in ipairs(file_keys) do
            local value = resolved.file[key]
            self._persisted_file[key] = value
            self:_write_layer_value('file', key, value, 'file', actor, silent)
        end

        local opts_keys = {}
        for key in pairs(resolved.script_opts) do
            opts_keys[#opts_keys + 1] = key
        end
        table.sort(opts_keys)
        for _, key in ipairs(opts_keys) do
            local value = resolved.script_opts[key]
            self:_write_layer_value('script_opts', key, value, 'script_opts', actor, silent)
        end
    end)
    self:_emit_diagnostics(diagnostics)
    return diagnostics
end

---@param options _ConfigSaveOptions?
---@return boolean ok
---@return string? err
---@return table<string, string>? errors
function ConfigStore:save(options)
    if self._transaction then
        return false, 'cannot save during Define initialization', nil
    end
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:save expects an optional options table'))
    end
    options = options or {}
    if #self._storage_order == 0 then
        return false, 'no persistence backend configured', nil
    end
    local target_storage = options.storage
    local target_prefix = options.prefix
    if target_storage ~= nil then
        if type(target_storage) ~= 'string' or self._storages[target_storage] == nil then
            return false, format("unknown config storage '%s'", tostring(target_storage)), nil
        end
        local explicit_mount = self._storages[target_storage]
        if not explicit_mount.writable then
            local ro_err = format("config storage '%s' is read-only", explicit_mount.id)
            return false, ro_err, { [explicit_mount.id] = ro_err }
        end
    end
    if target_prefix ~= nil and type(target_prefix) ~= 'string' then
        raise(std.TypeError('ConfigStore:save prefix must be a string'))
    end
    self:_validate_storage_routing()

    ---@type table<string, ConfigItem[]>
    local items_by_storage = {}
    ---@type table<string, table<string, string>>
    local persisted_key_by_storage = {}
    for _, item in ipairs(self.registry:list()) do
        local matches_filter = target_prefix == nil or matches_prefix(item.key, target_prefix)
        if matches_filter then
            local mount, persisted_key = self:resolve_storage(item)
            if mount ~= nil and persisted_key ~= nil and (target_storage == nil or mount.id == target_storage) then
                local bucket = items_by_storage[mount.id]
                if bucket == nil then
                    bucket = {}
                    items_by_storage[mount.id] = bucket
                    persisted_key_by_storage[mount.id] = {}
                end
                bucket[#bucket + 1] = item
                persisted_key_by_storage[mount.id][item.key] = persisted_key
            end
        end
    end

    local saved_events = {}
    ---@type table<string, string>
    local errors = {}
    local first_err = nil
    local has_error = false

    for _, storage_id in ipairs(self._storage_order) do
        local bucket = items_by_storage[storage_id]
        if bucket ~= nil and #bucket > 0 then
            local mount = self._storages[storage_id]
            local key_map = persisted_key_by_storage[storage_id]
            local values = {}
            local formatted = {}
            local dirty_values = {}
            local dirty_formatted = {}
            local removed = {}
            local items = {}
            local has_changes = false

            for _, item in ipairs(bucket) do
                local canonical = item.key
                local persisted_key = key_map[canonical]
                local target = self:_persisted_target(canonical)
                local persisted = self._persisted_file[canonical]
                if target ~= nil then
                    values[persisted_key] = target
                    formatted[persisted_key] = item:format_value(target)
                    items[persisted_key] = item
                    if target ~= persisted then
                        dirty_values[persisted_key] = target
                        dirty_formatted[persisted_key] = formatted[persisted_key]
                        has_changes = true
                    end
                elseif persisted ~= nil then
                    removed[persisted_key] = true
                    items[persisted_key] = item
                    has_changes = true
                end
            end

            if has_changes then
                if not mount.writable then
                    local ro_err = format("config storage '%s' is read-only", mount.id)
                    errors[mount.id] = ro_err
                    first_err = first_err or ro_err
                    has_error = true
                else
                    local ok, err = mount.backend:save({
                        storage_id = mount.id,
                        values = values,
                        formatted = formatted,
                        dirty_values = dirty_values,
                        dirty_formatted = dirty_formatted,
                        removed = removed,
                        items = items
                    })
                    if not ok then
                        local msg = err ~= nil and tostring(err) or 'backend save failed'
                        errors[mount.id] = msg
                        first_err = first_err or msg
                        has_error = true
                    else
                        for _, item in ipairs(bucket) do
                            local canonical = item.key
                            local target = self:_persisted_target(canonical)
                            local was_dirty = target ~= self._persisted_file[canonical]
                            local old_value, old_layer = self:_resolve_effective(item)
                            self._persisted_file[canonical] = target
                            self._layers.file[canonical] = target
                            if self._layers.script_opts[canonical] == nil then
                                self._layers.user[canonical] = nil
                            end
                            if was_dirty then
                                local new_value, new_layer = self:_resolve_effective(item)
                                saved_events[#saved_events + 1] = {
                                    key = canonical,
                                    old_value = old_value,
                                    new_value = new_value,
                                    old_layer = old_layer,
                                    new_layer = new_layer,
                                    layer = 'file',
                                    source = 'save',
                                    actor = 'host',
                                    effective_changed = old_value ~= new_value
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    if #saved_events > 0 then
        self:_dispatch(saved_events)
    end
    if has_error then
        return false, first_err, errors
    end
    return true, nil, nil
end

---@param options _ConfigDiscardOptions?
---@return integer restored_count
function ConfigStore:discard_unsaved(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore:discard_unsaved expects an optional options table'))
    end
    options = options or {}
    local actor = options.actor or 'user_ui'
    local source = options.source or 'reset'
    local clear_transient = options.clear_transient == true
    local restored = 0

    self:batch(function ()
        for _, item in ipairs(self.registry:list()) do
            local key = item.key
            local persisted = self._persisted_file[key]
            local dirty = self:_persisted_target(key) ~= persisted
            local had_transient = clear_transient and self._layers.transient[key] ~= nil
            if dirty or had_transient then
                local old_value, old_layer = self:_resolve_effective(item)
                self._layers.user[key] = nil
                self._layers.file[key] = persisted
                if clear_transient then
                    self._layers.transient[key] = nil
                end
                local new_value, new_layer = self:_resolve_effective(item)
                self:_record_event({
                    key = key,
                    old_value = old_value,
                    new_value = new_value,
                    old_layer = old_layer,
                    new_layer = new_layer,
                    layer = 'user',
                    source = source,
                    actor = actor,
                    effective_changed = old_value ~= new_value
                })
                restored = restored + 1
            end
        end
    end)

    return restored
end

---@param callback fun(store: ConfigStore)
function ConfigStore:batch(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('ConfigStore:batch expects a callback function'))
    end
    local snapshot_layers = self:_copy_layers()
    local snapshot_persisted = shallow_copy(self._persisted_file)
    local event_mark = #self._batch_events

    self._batch_depth = self._batch_depth + 1
    local ok, err = pcall(callback, self)
    self._batch_depth = self._batch_depth - 1

    if not ok then
        self._layers = snapshot_layers
        self._persisted_file = snapshot_persisted
        for index = #self._batch_events, event_mark + 1, -1 do
            self._batch_events[index] = nil
        end
        raise(err)
    end

    if self._batch_depth == 0 then
        local buffered = self._batch_events
        self._batch_events = {}
        local coalesced = coalesce_events(buffered)
        self:_dispatch(coalesced)
    end
end

---@param kind     'key' | 'prefix' | 'any'
---@param target   string?
---@param callback ConfigChangeListener
---@param options  _ConfigListenerOptions?
---@return ConfigSubscription
function ConfigStore:_add_subscription(kind, target, callback, options)
    if type(callback) ~= 'function' then
        raise(std.TypeError('ConfigStore listener callback must be a function'))
    end
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('ConfigStore listener options must be a table'))
    end
    options = options or {}
    local phase = options.phase or 'ui'
    if not schema_mod.PHASE_SET[phase] then
        raise(std.ValueError(format("unsupported config listener phase '%s'", tostring(phase))))
    end
    local sources = to_string_set(options.sources, 'sources')
    local ignore_sources = to_string_set(options.ignore_sources, 'ignore_sources')
    local layers = to_string_set(options.layers, 'layers')
    if layers ~= nil then
        for layer_name in pairs(layers) do
            if not schema_mod.LAYER_PRIORITY[layer_name] then
                raise(std.ValueError(format("unsupported config layer filter '%s'", layer_name)))
            end
        end
    end
    local subscription = ConfigSubscription({
        kind = kind,
        target = target,
        phase = phase,
        sources = sources,
        ignore_sources = ignore_sources,
        layers = layers,
        only_effective = options.only_effective ~= false,
        callback = callback,
        store = self
    })
    self._subscriptions[#self._subscriptions + 1] = subscription
    return subscription
end

---@param key      string
---@param callback ConfigChangeListener
---@param options  _ConfigListenerOptions?
---@return ConfigSubscription
function ConfigStore:on_key(key, callback, options)
    if type(key) ~= 'string' or key == '' then
        raise(std.TypeError('ConfigStore:on_key expects a non-empty string key'))
    end
    return self:_add_subscription('key', key, callback, options)
end

---@param prefix   string
---@param callback ConfigChangeListener
---@param options  _ConfigListenerOptions?
---@return ConfigSubscription
function ConfigStore:on_prefix(prefix, callback, options)
    if type(prefix) ~= 'string' or prefix == '' then
        raise(std.TypeError('ConfigStore:on_prefix expects a non-empty string prefix'))
    end
    return self:_add_subscription('prefix', prefix, callback, options)
end

---@param callback ConfigChangeListener
---@param options  _ConfigListenerOptions?
---@return ConfigSubscription
function ConfigStore:on_any(callback, options)
    return self:_add_subscription('any', nil, callback, options)
end

---@param subscription ConfigSubscription
function ConfigStore:_remove_subscription(subscription)
    if self._dispatching then
        return
    end
    for index, current in ipairs(self._subscriptions) do
        if current == subscription then
            table.remove(self._subscriptions, index)
            return
        end
    end
end

function ConfigStore:_compact_subscriptions()
    local active = {}
    for _, subscription in ipairs(self._subscriptions) do
        if subscription and subscription:is_active() then
            active[#active + 1] = subscription
        end
    end
    self._subscriptions = active
end

---@return integer
function ConfigStore:subscription_count()
    local count = 0
    for _, subscription in ipairs(self._subscriptions) do
        if subscription and subscription:is_active() then
            count = count + 1
        end
    end
    return count
end

M.ConfigSubscription = ConfigSubscription
M.ConfigStore = ConfigStore

return M
