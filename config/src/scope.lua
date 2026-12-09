-- User-layer reactive configuration scope and targeted key/prefix watchers.
-- Depends on config/src/store and lib widgets; zero mpv and zero Material dependencies.

---@namespace elxosc
---@using elxosc
---@using elxosc.config

local std = require 'elxlibs.std'
local builder_mod = require 'src.widgets.builder'
local provider_mod = require 'src.widgets.provider'
local state_mod = require 'src.widgets.state'
local widget_mod = require 'src.widgets.framework'
local store_mod = require 'config.src.store'

local ipairs = ipairs
local type = type
local raise = std.raise
local Provider = provider_mod.Provider
local State = state_mod.State
local StatelessWidget = widget_mod.StatelessWidget
local StatefulWidget = widget_mod.StatefulWidget
local ConfigStore = store_mod.ConfigStore

---@class mod.config.src.scope
local M = {}

---@class config._ConfigProviderOptions
---@field store  ConfigStore
---@field child? Widget
---@field key?   any

---@class config.ConfigProvider: Provider
---@field store  ConfigStore
---@field child? Widget
---@field key?   any
---@overload fun(options: _ConfigProviderOptions): self
local ConfigProvider = std.class.new('ConfigProvider', Provider)

---@param options _ConfigProviderOptions
function ConfigProvider:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('ConfigProvider expects an options table'))
    end
    if not std.isinstance(options.store, ConfigStore) then
        raise(std.TypeError('ConfigProvider.store must be a ConfigStore'))
    end
    self.key = options.key
    self.store = options.store
    self.child = options.child
end

---@param old_widget ConfigProvider
---@return boolean
function ConfigProvider:update_should_notify(old_widget)
    return self.store ~= old_widget.store
end

---@param context BuildContext
---@return ConfigProvider
function ConfigProvider.of(context)
    return Provider.of(
        context,
        ConfigProvider --[[@as std.class]]
    ) --[[@as ConfigProvider]]
end

---@param context BuildContext
---@return ConfigProvider?
function ConfigProvider.maybe_of(context)
    return Provider.maybe_of(
        context,
        ConfigProvider --[[@as std.class]]
    ) --[[@as ConfigProvider?]]
end

---@param context BuildContext
---@return ConfigProvider
function ConfigProvider.read(context)
    return Provider.read(
        context,
        ConfigProvider --[[@as std.class]]
    ) --[[@as ConfigProvider]]
end

---@param context BuildContext
---@return ConfigProvider?
function ConfigProvider.maybe_read(context)
    return Provider.maybe_read(
        context,
        ConfigProvider --[[@as std.class]]
    ) --[[@as ConfigProvider?]]
end

---@alias config.ConfigWatchBuilder fun(store: ConfigStore, value: ConfigValue?, context: BuildContext): Widget?

---@class config._ConfigWatchOptions
---@field config_key?     string
---@field keys?           string[]
---@field prefix?         string
---@field any?            boolean
---@field store?          ConfigStore
---@field only_effective? boolean
---@field sources?        string[]
---@field ignore_sources? string[]
---@field layers?         ConfigLayer[]
---@field builder         ConfigWatchBuilder
---@field key?            any

---@param left  string[]?
---@param right string[]?
---@return boolean
local function string_list_equal(left, right)
    if left == right then
        return true
    end
    if left == nil or right == nil or #left ~= #right then
        return false
    end
    for index = 1, #left do
        if left[index] ~= right[index] then
            return false
        end
    end
    return true
end

---@class config.ConfigWatch: StatefulWidget
---@field config_key     string?
---@field keys           string[]?
---@field prefix         string?
---@field watch_any      boolean
---@field store          ConfigStore?
---@field only_effective boolean
---@field sources        string[]?
---@field ignore_sources string[]?
---@field layers         ConfigLayer[]?
---@field builder        ConfigWatchBuilder
---@overload fun(options: _ConfigWatchOptions): self
local ConfigWatch = std.class.new('ConfigWatch', StatefulWidget)

---@param options _ConfigWatchOptions
function ConfigWatch:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('ConfigWatch expects an options table'))
    end
    builder_mod.validate_callback(options.builder, 'ConfigWatch.builder')
    if options.store ~= nil and not std.isinstance(options.store, ConfigStore) then
        raise(std.TypeError('ConfigWatch.store must be a ConfigStore'))
    end
    local targets = 0
    if options.config_key ~= nil then
        if type(options.config_key) ~= 'string' or options.config_key == '' then
            raise(std.ValueError('ConfigWatch.config_key must be a non-empty string'))
        end
        targets = targets + 1
    end
    if options.keys ~= nil then
        if type(options.keys) ~= 'table' or #options.keys == 0 then
            raise(std.ValueError('ConfigWatch.keys must be a non-empty array of strings'))
        end
        targets = targets + 1
    end
    if options.prefix ~= nil then
        if type(options.prefix) ~= 'string' or options.prefix == '' then
            raise(std.ValueError('ConfigWatch.prefix must be a non-empty string'))
        end
        targets = targets + 1
    end
    if options.any == true then
        targets = targets + 1
    end
    if targets ~= 1 then
        raise(std.ValueError('ConfigWatch requires exactly one of config_key, keys, prefix, or any = true'))
    end

    self.key = options.key
    self.config_key = options.config_key
    if options.keys ~= nil then
        local copy = {}
        for index, key_name in ipairs(options.keys) do
            copy[index] = key_name
        end
        self.keys = copy
    else
        self.keys = nil
    end
    self.prefix = options.prefix
    self.watch_any = options.any == true
    self.store = options.store
    self.only_effective = options.only_effective ~= false
    self.sources = options.sources
    self.ignore_sources = options.ignore_sources
    self.layers = options.layers
    self.builder = options.builder
end

---@class config.ConfigWatchState: State
---@field active_store  ConfigStore?
---@field subscriptions ConfigSubscription[]
---@field revision      integer
---@overload fun(): self
local ConfigWatchState = std.class.new('ConfigWatchState', State)

function ConfigWatchState:__init()
    State.__init(self)
    self.active_store = nil
    self.subscriptions = {}
    self.revision = 0
end

function ConfigWatchState:_clear_subscriptions()
    for index = #self.subscriptions, 1, -1 do
        self.subscriptions[index]:dispose()
        self.subscriptions[index] = nil
    end
end

---@param store ConfigStore?
function ConfigWatchState:_attach(store)
    self:_clear_subscriptions()
    self.active_store = store
    if store == nil then
        return
    end
    local widget = self.widget --[[@as ConfigWatch]]
    local listener_opts = {
        phase = 'ui',
        only_effective = widget.only_effective,
        sources = widget.sources,
        ignore_sources = widget.ignore_sources,
        layers = widget.layers
    }
    local function on_change()
        if self:is_mounted() then
            self:set_state(function ()
                self.revision = self.revision + 1
            end)
        end
    end
    if widget.config_key ~= nil then
        self.subscriptions[1] = store:on_key(widget.config_key, on_change, listener_opts)
    elseif widget.keys ~= nil then
        for index, key_name in ipairs(widget.keys) do
            self.subscriptions[index] = store:on_key(key_name, on_change, listener_opts)
        end
    elseif widget.prefix ~= nil then
        self.subscriptions[1] = store:on_prefix(widget.prefix, on_change, listener_opts)
    elseif widget.watch_any then
        self.subscriptions[1] = store:on_any(on_change, listener_opts)
    end
end

---@param old_widget ConfigWatch
function ConfigWatchState:did_update_widget(old_widget)
    local widget = self.widget --[[@as ConfigWatch]]
    local changed = old_widget.config_key ~= widget.config_key or not string_list_equal(old_widget.keys, widget.keys)
        or old_widget.prefix ~= widget.prefix or old_widget.watch_any ~= widget.watch_any
        or old_widget.store ~= widget.store or old_widget.only_effective ~= widget.only_effective
    if changed and self.active_store ~= nil then
        self:_attach(widget.store or self.active_store)
    end
end

---@param context BuildContext
---@return Widget?
function ConfigWatchState:build(context)
    local widget = self.widget --[[@as ConfigWatch]]
    local store = widget.store
    if store == nil then
        store = ConfigProvider.of(context).store
    end
    if store ~= self.active_store or #self.subscriptions == 0 then
        self:_attach(store)
    end
    local current_value = nil
    if widget.config_key ~= nil and store:has(widget.config_key) then
        current_value = store:get(widget.config_key)
    end
    return builder_mod.validate_result(widget.builder(store, current_value, context), 'ConfigWatch.builder')
end

function ConfigWatchState:dispose()
    self:_clear_subscriptions()
    self.active_store = nil
end

---@return ConfigWatchState
function ConfigWatch:create_state()
    return ConfigWatchState()
end

---@class config._ConfigScopeOptions
---@field store  ConfigStore
---@field child? Widget
---@field key?   any

---@class config.ConfigScope: StatelessWidget
---@field store  ConfigStore
---@field child? Widget
---@overload fun(options: _ConfigScopeOptions): self
local ConfigScope = std.class.new('ConfigScope', StatelessWidget)

---@param options _ConfigScopeOptions
function ConfigScope:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('ConfigScope expects an options table'))
    end
    if not std.isinstance(options.store, ConfigStore) then
        raise(std.TypeError('ConfigScope.store must be a ConfigStore'))
    end
    self.key = options.key
    self.store = options.store
    self.child = options.child
end

---@param context BuildContext
---@return Widget
function ConfigScope:build(context)
    return ConfigProvider({
        store = self.store,
        child = self.child
    })
end

---@param context BuildContext
---@return ConfigStore
function ConfigScope.of(context)
    return ConfigProvider.of(context).store
end

---@param context BuildContext
---@return ConfigStore?
function ConfigScope.maybe_of(context)
    local provider = ConfigProvider.maybe_of(context)
    return provider and provider.store or nil
end

---@param context BuildContext
---@return ConfigStore
function ConfigScope.read(context)
    return ConfigProvider.read(context).store
end

---@param context BuildContext
---@return ConfigStore?
function ConfigScope.maybe_read(context)
    local provider = ConfigProvider.maybe_read(context)
    return provider and provider.store or nil
end

---@param options _ConfigWatchOptions
---@return ConfigWatch
function ConfigScope.watch(options)
    return ConfigWatch(options)
end

---@param prefix  string
---@param builder ConfigWatchBuilder
---@param options table?
---@return ConfigWatch
function ConfigScope.watch_prefix(prefix, builder, options)
    local merged = { prefix = prefix, builder = builder }
    if type(options) == 'table' then
        for field_name, field_value in pairs(options) do
            merged[field_name] = field_value
        end
        merged.prefix = prefix
        merged.builder = builder
    end
    return ConfigWatch(
        merged --[[@as _ConfigWatchOptions]]
    )
end

M.ConfigProvider = ConfigProvider
M.ConfigWatch = ConfigWatch
M.ConfigWatchState = ConfigWatchState
M.ConfigScope = ConfigScope

return M
