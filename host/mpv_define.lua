-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- The mpv side of the define protocol (dev/design/HOST.md).
--
-- The Define layer owns the protocol; this module owns the three things it
-- deliberately does not:
--   * the transport — `script-message-to elxosc define|define_status`;
--   * the `mp` module (data + loader) that scripts `import`;
--   * the shared registration deadline and scope readiness notifications.

---@namespace elxosc
---@using elxosc
---@using elxosc.host

local mp = require 'mp'

local std = require 'elxlibs.std'
local define_mod = require 'define.src.session'
local modules_mod = require 'define.src.modules'
local slot_mod = require 'define.src.slot'
local config_store_mod = require 'config.src.store'
local mpv_config_mod = require 'host.mpv_config'
local conf_mod = require 'host.mpv_config_conf'
local player_context = require 'player.src.context'
local localization_mod = require 'src.widgets.localizations'
local Locale = require('src.foundation.locale').Locale
local player_exports = require 'player'
local exports_mod = require 'host.package_catalog'

local type = type
local error = error
local pairs = pairs
local ipairs = ipairs
local string = string
local tostring = tostring
local pcall = pcall
local raise = std.raise
local DefineSession = define_mod.DefineSession
local ModuleRegistry = modules_mod.ModuleRegistry
local CompositionAssembler = slot_mod.CompositionAssembler
local ConfigStore = config_store_mod.ConfigStore
local ConfBackend = conf_mod.ConfBackend
local PlayerStore = player_context.PlayerStore

---@class mod.host.mpv_define
local M = {}

---@class host.MpFacadeSubscription
---@field is_active fun(): boolean
---@field dispose   fun(): boolean

---@alias host.MpPackage host.MpFacadeExports & host.MpScopeExports

---@class host.PlayerRuntimeExports
---@field get_snapshot fun(): player.PlayerSnapshot
---@field on_update    fun(callback: fun(snapshot: player.PlayerSnapshot, previous: player.PlayerSnapshot)): player.PlayerSubscription

---@alias host.PlayerPackage mod.player.src.components & host.PlayerRuntimeExports

---@class host._ConfigUseStorageOptions
---@field id?             string
---@field preset?         'script_opts'
---@field path?           string
---@field backend?        config.ConfigBackendSpec
---@field prefixes?       string[]
---@field key_mode?       config.ConfigKeyMode
---@field section_mode?   host.ConfSectionMode
---@field ignore_unknown? boolean
---@field writable?       boolean
---@field auto_load?      boolean

---@class host.ConfigScopeExports
---@field register        fun(spec: config.ConfigItemSpec): config.ConfigItem
---@field register_many   fun(specs: config.ConfigItemSpec[]): config.ConfigItem[]
---@field use_storage     fun(options: host._ConfigUseStorageOptions): config.StorageMount, config.ConfigDiagnostic[]
---@field has             fun(key: string): boolean
---@field get             fun(key: string): config.ConfigValue
---@field get_layer       fun(key: string, layer: config.ConfigLayer): config.ConfigValue?
---@field effective_layer fun(key: string): config.ConfigLayer
---@field inspect         fun(key: string): config.ConfigInspectEntry
---@field list            fun(prefix?: string): string[]
---@field is_sealed       fun(): boolean
---@field set             fun(key: string, value: any): boolean, string?
---@field set_transient   fun(key: string, value: any): boolean, string?
---@field clear_transient fun(key: string): boolean, string?
---@field reset           fun(key: string, options?: config._ConfigResetOptions): boolean, string?
---@field reset_namespace fun(prefix: string, options?: config._ConfigResetOptions): integer, string[]
---@field batch           fun(callback: fun(store: config.ConfigStore))
---@field is_dirty        fun(): boolean
---@field dirty_keys      fun(): string[]
---@field save            fun(options?: config._ConfigSaveOptions): boolean, string?, table<string, string>?
---@field discard_unsaved fun(options?: config._ConfigDiscardOptions): integer
---@field on_key          fun(key: string, callback: config.ConfigChangeListener, options?: config._ConfigListenerOptions): config.ConfigSubscription
---@field on_prefix       fun(prefix: string, callback: config.ConfigChangeListener, options?: config._ConfigListenerOptions): config.ConfigSubscription
---@field on_any          fun(callback: config.ConfigChangeListener, options?: config._ConfigListenerOptions): config.ConfigSubscription

---@alias host.ConfigPackage mod.config & host.ConfigScopeExports

---@return mod.host.builtins
function M.builtins()
    return require 'host.builtins'
end

-- == the `mp` module =======================================================

---@class host._Receiver
---@field scope   string
---@field attempt table

-- mpv indexes script messages by address across all instances in this script.
---@type table<string, host._Receiver>
local address_owners = {}

---@class host._PayloadContext
---@field closed?   boolean
---@field packs?    player.LanguagePacks
---@field scope?    string
---@field attempt?  table
---@field pending?  LocalizationsDelegate
---@field committed table<string, LocalizationsDelegate>
---@field receivers table<string, host._Receiver>

---@param tx      host._PayloadContext
---@param scope   string
---@param attempt table?
local function require_attempt(tx, scope, attempt)
    if not attempt or tx.attempt ~= attempt or tx.scope ~= scope then
        raise(std.RuntimeError('registration outside the active attempt for scope ' .. scope))
    end
end

---@param tx      host._PayloadContext
---@param attempt table?
local function check_subscription(tx, attempt)
    if tx.closed or (attempt and attempt.revoked) then
        raise(std.RuntimeError('subscription owner is no longer active'))
    end
end

---@param scope string
---@return string
local function receiver_address(scope)
    return 'elxosc-ext-' .. modules_mod.encode_segment(scope)
end

--- Describe the `mp` module: plain data for the request/response helpers, plus a
--- loader for the one that needs the importing scope.
---
--- This is why `mods` and `loaders` are separate tables: the framework never
--- learns what `mp` is, and `on_message` is scope-specific because the loader
--- receives the scope id.
---@param register_disposer fun(dispose: fun())?
---@param tx                host._PayloadContext
---@return define.DefinePackage<MpFacadeExports>
local function mp_package(register_disposer, tx)
    ---@class host.MpFacadeExports
    local exports = {
        get_prop = function (name)
            return mp.get_property_native(name)
        end,
        set_prop = function (name, value)
            mp.set_property_native(name, value)
        end,
        get_time = function ()
            return mp.get_time()
        end,
        commandv = function (...)
            return mp.commandv(...)
        end,
        logger = mp.msg,
        --- `cb(name, value)`, the same shape `mp.observe_property` uses.
        on_prop = function (name, cb)
            if type(name) ~= 'string' or name == '' then
                error('mp.on_prop expects a non-empty property name', 2)
            end
            if type(cb) ~= 'function' then
                error('mp.on_prop expects a callback', 2)
            end
            local active = true
            local function forward(...)
                if active then
                    cb(...)
                end
            end
            mp.observe_property(name, 'native', forward)
            local subscription = {
                is_active = function ()
                    return active
                end,
                dispose = function ()
                    if not active then
                        return false
                    end
                    active = false
                    if mp.unobserve_property then
                        mp.unobserve_property(forward)
                    end
                    return true
                end
            }
            if register_disposer then
                register_disposer(subscription.dispose)
            end
            return subscription
        end,
        on_event = function (name, cb)
            if type(name) ~= 'string' or name == '' then
                error('mp.on_event expects a non-empty event name', 2)
            end
            if type(cb) ~= 'function' then
                error('mp.on_event expects a callback', 2)
            end
            if not mp.register_event then
                error('mp.on_event is unavailable on this host', 2)
            end
            local active = true
            local function forward(...)
                if active then
                    cb(...)
                end
            end
            mp.register_event(name, forward)
            local subscription = {
                is_active = function ()
                    return active
                end,
                dispose = function ()
                    if not active then
                        return false
                    end
                    active = false
                    if mp.unregister_event then
                        mp.unregister_event(forward)
                    end
                    return true
                end
            }
            if register_disposer then
                register_disposer(subscription.dispose)
            end
            return subscription
        end,
        message_to = function (...)
            mp.commandv('script-message-to', ...)
        end
    }

    ---@class host.MpScopeExports
    ---@field on_message fun(cb: fun(...: string...)): host.MpFacadeSubscription
    ---@field emit       fun(...: string...)

    ---@param env      table<string, any>
    ---@param scope_id string
    local function loader(env, scope_id)
        local attempt = tx.attempt
        env.on_prop = function (name, callback)
            check_subscription(tx, attempt)
            return exports.on_prop(name, callback)
        end
        env.on_event = function (name, callback)
            check_subscription(tx, attempt)
            return exports.on_event(name, callback)
        end
        local address = receiver_address(scope_id)
        local receivers = tx.receivers
        env.on_message = function (cb)
            require_attempt(tx, scope_id, attempt)
            if type(cb) ~= 'function' or address_owners[address] then
                error('mp.on_message: invalid callback or unavailable address ' .. address, 2)
            end
            local owner = { scope = scope_id, attempt = attempt }
            mp.register_script_message(address, function (...)
                if receivers[address] == owner then
                    cb(...)
                end
            end)
            address_owners[address] = owner
            receivers[address] = owner
            local subscription = {
                is_active = function ()
                    return receivers[address] == owner
                end,
                dispose = function ()
                    if receivers[address] ~= owner then
                        return false
                    end
                    address_owners[address] = nil
                    receivers[address] = nil
                    if mp.unregister_script_message then
                        mp.unregister_script_message(address)
                    end
                    return true
                end
            }
            if register_disposer then
                register_disposer(subscription.dispose)
            end
            return subscription
        end
        env.emit = function (...)
            mp.commandv('script-message', 'elxosc-event-' .. modules_mod.encode_segment(scope_id), ...)
        end
    end

    return { name = 'mp', exports = exports, loader = loader }
end

---@param store             player.PlayerStore
---@param register_disposer fun(dispose: fun())?
---@return define.DefinePackage<PlayerPackage>
local function player_package(store, register_disposer, tx)
    ---@type PlayerPackage
    local exports = {}
    for name, value in pairs(player_exports) do
        exports[name] = value
    end
    exports.get_snapshot = function ()
        return store:get()
    end
    exports.on_update = function (callback)
        local subscription = store:subscribe(callback)
        if register_disposer then
            register_disposer(function ()
                subscription:dispose()
            end)
        end
        return subscription
    end
    local function loader(env)
        local attempt = tx.attempt
        env.on_update = function (callback)
            check_subscription(tx, attempt)
            return exports.on_update(callback)
        end
    end
    return { name = 'player', exports = exports, loader = loader }
end

---@param config_store      config.ConfigStore
---@param static_exports    mod.config
---@param register_disposer fun(dispose: fun())?
---@param tx                host._PayloadContext
---@return define.DefinePackage<mod.config>
local function config_package(config_store, static_exports, register_disposer, tx)
    ---@param opts config._ConfigListenerOptions?
    ---@return config._ConfigListenerOptions
    local function extension_listener_opts(opts)
        local merged = { phase = 'extension' }
        if type(opts) == 'table' then
            for key, value in pairs(opts) do
                merged[key] = value
            end
            if merged.phase == nil then
                merged.phase = 'extension'
            end
        end
        return merged
    end

    ---@param subscription config.ConfigSubscription
    ---@return config.ConfigSubscription
    local function track_subscription(subscription)
        if register_disposer then
            register_disposer(function ()
                subscription:dispose()
            end)
        end
        return subscription
    end

    local function loader(env, scope_id)
        local attempt = tx.attempt
        local actor = 'ext:' .. scope_id
        local source = 'extension:' .. scope_id
        env.register = function (spec)
            require_attempt(tx, scope_id, attempt)
            return config_store.registry:register(spec, { owner = actor })
        end
        env.register_many = function (specs)
            require_attempt(tx, scope_id, attempt)
            return config_store.registry:register_many(specs, { owner = actor })
        end
        env.use_storage = function (opts)
            require_attempt(tx, scope_id, attempt)
            if type(opts) ~= 'table' then
                raise(std.TypeError('config.use_storage expects an options table'))
            end
            if opts.id == 'default' then
                raise(std.ValueError('the default storage is reserved for the host'))
            end
            local source_count = (opts.preset ~= nil and 1 or 0) + (opts.path ~= nil and 1 or 0)
                + (opts.backend ~= nil and 1 or 0)
            if source_count ~= 1 then
                raise(std.ValueError('config.use_storage requires exactly one of preset, path, or backend'))
            end
            local backend
            if opts.preset ~= nil then
                if opts.preset ~= 'script_opts' then
                    raise(
                        std.ValueError(string.format("unsupported config storage preset '%s'", tostring(opts.preset)))
                    )
                end
                local resolved = mpv_config_mod.resolve_path('~~/script-opts/' .. scope_id .. '.conf')
                backend = ConfBackend({
                    path = resolved,
                    section_mode = opts.section_mode
                })
            elseif opts.path ~= nil then
                local resolved = mpv_config_mod.resolve_path(opts.path)
                backend = ConfBackend({
                    path = resolved,
                    section_mode = opts.section_mode
                })
            else
                backend = opts.backend
            end
            return config_store:mount_storage({
                id = opts.id or actor,
                backend = backend,
                prefixes = opts.prefixes or { 'ext.' .. scope_id },
                key_mode = opts.key_mode or 'relative',
                ignore_unknown = opts.ignore_unknown == true,
                writable = opts.writable ~= false,
                auto_load = opts.auto_load
            })
        end
        env.has = function (key)
            return config_store:has(key)
        end
        env.get = function (key)
            return config_store:get(key)
        end
        env.get_layer = function (key, layer)
            return config_store:get_layer(key, layer)
        end
        env.effective_layer = function (key)
            return config_store:effective_layer(key)
        end
        env.inspect = function (key)
            return config_store:inspect(key)
        end
        env.list = function (prefix)
            return config_store:list(prefix)
        end
        env.is_sealed = function ()
            return config_store:is_sealed()
        end
        env.set = function (key, value)
            return config_store:set(key, value, { actor = actor, source = source, layer = 'user' })
        end
        env.set_transient = function (key, value)
            return config_store:set_transient(key, value, { actor = actor, source = source })
        end
        env.clear_transient = function (key)
            return config_store:clear_transient(key, { actor = actor, source = 'reset' })
        end
        env.reset = function (key, opts)
            local merged = { actor = actor, source = 'reset' }
            if type(opts) == 'table' then
                merged.transient_only = opts.transient_only
                merged.keep_file = opts.keep_file
            end
            return config_store:reset(key, merged)
        end
        env.reset_namespace = function (prefix, opts)
            local merged = { actor = actor, source = 'reset' }
            if type(opts) == 'table' then
                merged.transient_only = opts.transient_only
                merged.keep_file = opts.keep_file
            end
            return config_store:reset_namespace(prefix, merged)
        end
        env.batch = function (callback)
            if type(callback) ~= 'function' then
                raise(std.TypeError('config.batch expects a callback function'))
            end
            return config_store:batch(function ()
                callback()
            end)
        end
        env.is_dirty = function ()
            return config_store:is_dirty()
        end
        env.dirty_keys = function ()
            return config_store:dirty_keys()
        end
        env.save = function (opts)
            return config_store:save(opts)
        end
        env.discard_unsaved = function (opts)
            local merged = { actor = actor, source = 'reset' }
            if type(opts) == 'table' then
                merged.clear_transient = opts.clear_transient
            end
            return config_store:discard_unsaved(merged)
        end
        env.on_key = function (key, callback, opts)
            check_subscription(tx, attempt)
            return track_subscription(config_store:on_key(key, callback, extension_listener_opts(opts)))
        end
        env.on_prefix = function (prefix, callback, opts)
            check_subscription(tx, attempt)
            return track_subscription(config_store:on_prefix(prefix, callback, extension_listener_opts(opts)))
        end
        env.on_any = function (callback, opts)
            check_subscription(tx, attempt)
            return track_subscription(config_store:on_any(callback, extension_listener_opts(opts)))
        end
    end

    return { name = 'config', exports = static_exports, loader = loader }
end

---@class host.ExtensionMessages
---@field fallback? string
---@field locales   MessageCatalog

---@class host.ExtensionCoverage: TranslationCoverage
---@field file_exists boolean

---@class host.I18nPackage
---@field register   fun(options: host.ExtensionMessages)
---@field inspect    fun(tag: string): host.ExtensionCoverage
---@field translator fun(context: BuildContext): MessageTranslator
---@field translate  fun(context: BuildContext, key: string, args?: MessageArguments, fallback?: string): string

---@param tx host._PayloadContext
---@return define.DefinePackageDescriptor
local function i18n_package(tx)
    local function loader(env, scope)
        local domain = 'extension.' .. scope
        local packs = tx.packs
        local attempt = tx.attempt
        env.register = function (options)
            require_attempt(tx, scope, attempt)
            if tx.pending or tx.committed[scope] then
                raise(std.RuntimeError('i18n.register requires a fresh active scope'))
            end
            if type(options) ~= 'table' or options.domain ~= nil then
                raise(std.ValueError('i18n.register expects scope-local messages'))
            end
            tx.pending = localization_mod.LocalizationsDelegate({
                domain = domain,
                fallback = options.fallback,
                locales = options.locales,
                overrides = packs and packs.domains[domain],
                on_invalid = function (tag, key)
                    mp.msg.warn('elxosc: invalid translation ' .. tag .. '.json ' .. domain .. '/' .. key)
                end
            })
        end
        env.inspect = function (tag)
            local delegate = tx.committed[scope] or (tx.scope == scope and tx.pending)
            if not delegate then
                raise(std.RuntimeError('register translations before inspecting coverage'))
            end
            local report = delegate:inspect(tag) --[[@as host.ExtensionCoverage]]
            report.file_exists = packs ~= nil and packs.names[Locale(tag).tag] ~= nil
            return report
        end
        local function translator(context)
            return localization_mod.Localizations.of(context):translator(domain)
        end
        env.translator = translator
        env.translate = function (context, key, args, fallback)
            return translator(context)(key, args, fallback)
        end
    end
    return { name = 'i18n', exports = {}, loader = loader }
end

--- Every extension package is registered here; runtime packages add owned APIs.
---@param modules           define.ModuleRegistry
---@param store             player.PlayerStore
---@param register_disposer fun(dispose: fun())?
---@param config_store      config.ConfigStore?
---@param context           host._PayloadContext?
function M.install_modules(modules, store, register_disposer, config_store, context)
    local tx = context or { committed = {}, receivers = {} }
    local active_config = config_store or ConfigStore()
    ---@type define.DefinePackageDescriptor[]
    local packages = {}
    for _, package in ipairs(exports_mod.collect()) do
        packages[#packages + 1] = package
    end
    packages[#packages + 1] = mp_package(register_disposer, tx)
    packages[#packages + 1] = i18n_package(tx)
    packages[#packages + 1] = { name = 'std', exports = std }
    for i, package in ipairs(packages) do
        if package.name == 'player' then
            packages[i] = player_package(store, register_disposer, tx)
        elseif package.name == 'config' then
            packages[i] = config_package(
                active_config,
                package.exports, --[[@as mod.config]]
                register_disposer,
                tx
            )
        end
    end
    for _, package in ipairs(packages) do
        modules_mod.register_package(modules, package)
    end
end

-- == the session ===========================================================

---@class host.MpDefineOptions
---@field language_packs? player.LanguagePacks
---@field builtins        table<string, any>?          replaces the host-selected defaults
---@field contributions   define.ContributionRegistry? shared contribution registry
---@field modules         define.ModuleRegistry?       shared module registry (gets the `mp` module)
---@field player_store    player.PlayerStore?          host-independent player snapshot store
---@field config_store    config.ConfigStore?          shared configuration store
---@field config          host.MpConfig?               shared host configuration coordinator

--- A `DefineSession` wired to mpv: the protocol messages, the `mp` module and
--- the window policy.
---@class host.MpDefine: std.object
---@field translations                     LocalizationsDelegate[]
---@field session                          define.DefineSession
---@field on_sealed                        fun()?                                                         called once after the shared deadline
---@field player_store                     player.PlayerStore
---@field config_store                     config.ConfigStore
---@field protected _listening             boolean
---@field private _owns_query              boolean
---@field private _session_id              string
---@field private _context                 host._PayloadContext
---@field private _receivers               table<string, host._Receiver>
---@field private _status                  table<string, 'unregistered' | 'pending' | 'ready' | 'failed'>
---@field protected _disposers             fun()[]
---@field protected _shutdown              boolean
---@field protected _assembled             boolean
---@field protected _payload_disposer_mark integer?
---@field protected _payload_config_mark   config._ConfigStoreTransaction?
---@overload fun(options: MpDefineOptions?): self
local MpDefine = std.class.new('MpDefine')

---@param options MpDefineOptions?
function MpDefine:__init(options)
    options = options or {}
    self.player_store = options.player_store or PlayerStore()
    self.config_store = options.config_store or (options.config and options.config.store) or ConfigStore()
    self.on_sealed = nil
    self._listening = false
    self._owns_query = false
    self._session_id = string.format('%.9f', mp.get_time())
    self._status = {}
    self._receivers = {}
    self._disposers = {}
    self._shutdown = false
    self._assembled = false
    self._payload_disposer_mark = nil

    local function register_disposer(dispose)
        self._disposers[#self._disposers + 1] = dispose
    end

    local builtins = {}
    for name, value in pairs(options.builtins or M.builtins()) do
        builtins[name] = value
    end
    builtins['print'] = mp.msg.info

    local modules = options.modules or ModuleRegistry()
    self.translations = {}
    ---@type host._PayloadContext
    local tx = { packs = options.language_packs, committed = {}, receivers = self._receivers }
    self._context = tx
    M.install_modules(modules, self.player_store, register_disposer, self.config_store, tx)

    self.session = DefineSession({
        builtins = builtins,
        modules = modules,
        contributions = options.contributions
    })
    self.session.on_payload_begin = function (scope)
        tx.scope = scope
        tx.attempt = {}
        self._payload_disposer_mark = #self._disposers
        self._payload_config_mark = self.config_store:begin_transaction()
    end
    self.session.on_payload_validate = function (scope)
        local receiver = tx.receivers[receiver_address(scope)]
        if receiver and (receiver.scope ~= scope or receiver.attempt ~= tx.attempt) then
            raise(std.RuntimeError('receiver ownership mismatch for ' .. scope))
        end
        local mark = self._payload_config_mark --[[@as config._ConfigStoreTransaction]]
        self.config_store:validate_transaction(mark)
    end
    self.session.on_payload_commit = function (scope)
        if tx.pending then
            tx.committed[scope] = tx.pending
            self.translations[#self.translations + 1] = tx.pending
        end
        tx.scope, tx.pending, tx.attempt = nil, nil, nil
        local config_mark = self._payload_config_mark --[[@as config._ConfigStoreTransaction]]
        self._payload_disposer_mark = nil
        self._payload_config_mark = nil
        local function report(err)
            mp.msg.error(
                string.format("elxosc: define('%s') config listener failed after commit: %s", scope, tostring(err))
            )
        end
        local ok, err = pcall(self.config_store.commit_transaction, self.config_store, config_mark, report)
        if not ok then
            report(err)
        end
    end
    self.session.on_payload_rollback = function (scope)
        if tx.attempt then
            tx.attempt.revoked = true
        end
        tx.scope, tx.pending, tx.attempt = nil, nil, nil
        local mark = self._payload_disposer_mark or #self._disposers
        for index = #self._disposers, mark + 1, -1 do
            local ok, err = pcall(self._disposers[index])
            self._disposers[index] = nil
            if not ok then
                mp.msg.error(string.format("elxosc: define('%s') cleanup failed: %s", scope, tostring(err)))
            end
        end
        local config_mark = self._payload_config_mark --[[@as config._ConfigStoreTransaction?]]
        if config_mark ~= nil then
            self.config_store:rollback_transaction(config_mark)
        end
        self._payload_disposer_mark = nil
        self._payload_config_mark = nil
    end
    self.session.on_error = function (scope_id, err)
        mp.msg.error(string.format("elxosc: define('%s') failed: %s", scope_id, tostring(err)))
    end
end

---@param source string
---@return define.Manifest?
local function decode_manifest(source)
    if type(source) ~= 'string' or not source:match('^%s*{') then
        return nil
    end
    -- mp.utils drops null object fields. Keep them distinct from omitted fields.
    local json = require 'elxlibs.json'
    return json.loads(source, json.null)
end

--- Remember a sender even when its only submission is invalid. A correction
--- can promote it to pending without changing the order of valid scopes.
---@private
---@param scope string
---@return boolean
function MpDefine:_track_scope(scope)
    if self._shutdown or type(scope) ~= 'string' or scope == '' or scope:find('%c') then
        return false
    end
    if not self:is_sealed() and not self._status[scope] then
        self._status[scope] = 'unregistered'
    end
    return true
end

---@private
---@param scope string
function MpDefine:_notify(scope)
    if not self:_track_scope(scope) then
        return
    end
    local state = self._status[scope]
    local reason = ''
    if state == 'failed' then
        reason = self.session:failure_reason(scope) or 'initialization failed'
    elseif not state or state == 'unregistered' then
        state = self:is_sealed() and 'failed' or 'pending'
        reason = 'not registered'
    end
    local address = receiver_address(scope)
    if state ~= 'ready' or not self._receivers[address] then
        address = ''
    end
    mp.commandv('script-message', 'elxosc-define-status', self._session_id, scope, state, address, reason)
end

---@param scope_id string
---@param code     string
---@param json?    string
---@return boolean
function MpDefine:register(scope_id, code, json)
    if self.session.phase ~= 'idle' or not self:_track_scope(scope_id) then
        return false
    end
    local manifest
    if json ~= nil then
        local ok, result = pcall(decode_manifest, json)
        if not ok or not result then
            mp.msg.error('elxosc: invalid define manifest')
            return false
        end
        manifest = result
    end
    local accepted, reason = self.session:register(scope_id, code, manifest)
    if not accepted then
        mp.msg.error(string.format("elxosc: define('%s') rejected: %s", tostring(scope_id), reason))
        return false
    end
    self._status[scope_id] = 'pending'
    return true
end

function MpDefine:listen()
    if self._shutdown or self._listening or self:is_sealed() then
        return
    end
    self._listening = true
    self._owns_query = true
    -- Compatibility markers never change the shared deadline.
    local function marker() end
    mp.register_script_message('define_start', marker)
    mp.register_script_message('define_end', marker)
    mp.register_script_message('define', function (scope_id, ...)
        local count = select('#', ...)
        if count ~= 1 and count ~= 2 then
            self:_track_scope(scope_id)
            mp.msg.error('elxosc: define expects scope, source and optional manifest')
            return
        end
        self:register(scope_id, ...)
    end)
    mp.register_script_message('define_status', function (scope)
        self:_notify(scope)
    end)
end

function MpDefine:unlisten()
    if not self._listening then
        return
    end
    self._listening = false
    mp.unregister_script_message('define_start')
    mp.unregister_script_message('define')
    mp.unregister_script_message('define_end')
end

--- Leave the status query available for late senders until shutdown.
function MpDefine:close()
    if self._shutdown or self:is_sealed() then
        return
    end
    self:unlisten()
    self.session:finish_registration(function (scope, success)
        self._status[scope] = success and 'ready' or 'failed'
        self:_notify(scope)
    end)
    for scope, state in pairs(self._status) do
        if state == 'unregistered' then
            self:_notify(scope)
        end
    end
    if self.on_sealed then
        self.on_sealed()
    end
end

--- Release host observers and scope message registrations at shutdown.
---@return boolean
function MpDefine:shutdown()
    if self._shutdown then
        return false
    end
    self._shutdown = true
    self._context.closed = true
    self.session:discard_pending()
    self._status = {}
    local failure
    local function release(callback)
        local ok, err = pcall(callback)
        if not ok then
            failure = failure or err
        end
    end
    release(function ()
        self:unlisten()
        if self._owns_query then
            mp.unregister_script_message('define_status')
            self._owns_query = false
        end
    end)
    local disposers = self._disposers
    self._disposers = {}
    for index = #disposers, 1, -1 do
        release(disposers[index])
    end
    if failure then
        error(failure, 0)
    end
    return true
end

---@return boolean
function MpDefine:is_sealed()
    return self.session.phase == 'sealed'
end

--- Assemble the sealed Define contributions into a fresh Widget description.
---@param root Widget
---@return Widget?
---@return table[] diagnostics
function MpDefine:assemble(root)
    if not self:is_sealed() then
        raise(std.RuntimeError('cannot assemble before seal'))
    end
    if self._assembled then
        raise(std.RuntimeError('Define contributions have already been assembled'))
    end
    self._assembled = true
    local assembler = CompositionAssembler(self.session:contribution_snapshot(), {
        session = self.session,
        on_warning = function (diagnostic)
            mp.msg.warn(
                string.format(
                    "elxosc: slot '%s' [%s, %s] %s: %s", diagnostic.slot_id, diagnostic.scope_id or 'app',
                    diagnostic.name or '-', diagnostic.path or '', diagnostic.message
                )
            )
        end
    })
    local ok, assembled = pcall(assembler.assemble, assembler, root)
    if not ok then
        local message = 'application assembly failed: ' .. tostring(assembled)
        mp.msg.error('elxosc: ' .. message)
        local diagnostics = assembler.diagnostics
        diagnostics[#diagnostics + 1] = { level = 'error', slot_id = '<root>', message = message }
        return nil, diagnostics
    end
    return assembled, assembler.diagnostics
end

M.MpDefine = MpDefine

return M
