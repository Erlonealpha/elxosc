-- Explicit player assembly; generic App owns the runtime and its cleanup hook.
---@namespace elxosc
---@using elxosc
---@using elxosc.host

local std = require 'elxlibs.std'
local mp = require 'mp'
local mpv_app = require 'host.mpv_app'
local localization_mod = require 'player.src.localizations'
local config_scope_mod = require 'config.src.scope'
local player_ambients = require 'player.src.ambients'
local player_context = require 'player.src.context'
local settings_panel_mod = require 'player.src.settings_panel'
local material_theme = require 'src.material.theme'
local player_theme = require 'player.src.theme'
local mpv_actions = require 'host.mpv_actions'
local widgets_mod = require 'widgets'

local ipairs = ipairs
local type = type
local pcall = pcall
local error = error
local App = mpv_app.App
local ConfigScope = config_scope_mod.ConfigScope
local PlayerApp = player_ambients.PlayerApp
local PlayerScope = player_context.PlayerScope
local PlayerSettingsController = settings_panel_mod.PlayerSettingsController
local PlayerSettingsScope = settings_panel_mod.PlayerSettingsScope
local PlayerSettingsOverlay = settings_panel_mod.PlayerSettingsOverlay
local ThemeData = material_theme.ThemeData
local PlayerThemeData = player_theme.PlayerThemeData
local Stack = widgets_mod.Stack

---@class mod.host.mpv_player_app
local M = {}

---@class host._PlayerHostAppOptions
---@field z                   number?
---@field languages?          player.PlayerLanguages
---@field delay               number?
---@field player_store        player.PlayerStore?
---@field player_context      MpPlayerContext?
---@field config_store        config.ConfigStore?
---@field theme               material.ThemeData?
---@field player_theme        player.PlayerThemeData?
---@field actions             player.HostActions?
---@field default_text_style  TextStyle?
---@field timeline_async_seek boolean?
---@field open_settings       fun()?
---@field settings_controller player.PlayerSettingsController?

---@class host.PlayerHostApp: host.App
---@field languages?          player.PlayerLanguages
---@field player_store        player.PlayerStore?
---@field player_context      MpPlayerContext?
---@field config_store        config.ConfigStore?
---@field settings_controller player.PlayerSettingsController?
---@field theme               material.ThemeData
---@field player_theme        player.PlayerThemeData
---@field actions             player.HostActions
---@field _config_sub         config.ConfigSubscription?
---@field _settings_unsub     (fun(): boolean)?
---@field _settings_messages  string[]
---@field _activity_cache     _TreeQueryCache?
---@overload fun(root_widget: Widget, options?: _PlayerHostAppOptions): self
local PlayerHostApp = std.class.new('PlayerHostApp', App)

-- Input activity is a player policy, kept outside the generic frame owner.
---@param app PlayerHostApp
---@return table[]
local function activity_targets(app)
    local root = app.binding and app.binding.root_element
    local cache = app._activity_cache
    if cache == nil then
        cache = {}
        app._activity_cache = cache
        if app.binding then
            app.binding.build_owner:_register_tree_cache(cache)
        end
    end
    if cache.value == nil or root ~= cache.value.root then
        local elements = {}
        local function visit(element)
            if element.state then
                elements[#elements + 1] = element.state
            end
            for _, child in ipairs(element:element_children()) do
                visit(child)
            end
        end
        if root then
            visit(root)
        end
        cache.value = { root = root, elements = elements }
    end
    return cache.value.elements
end

---@param app      PlayerHostApp
---@param x        number?
---@param y        number?
---@param viewport Rect?
local function notify_activity(app, x, y, viewport)
    for _, state in ipairs(activity_targets(app)) do
        if state and type(state.notify_activity) == 'function' then
            state:notify_activity(x, y, viewport)
        end
    end
end

---@param app PlayerHostApp
local function notify_leave(app)
    for _, state in ipairs(activity_targets(app)) do
        if state and type(state.notify_leave) == 'function' then
            state:notify_leave()
        end
    end
end

---@param root_widget Widget
---@param options     _PlayerHostAppOptions?
function PlayerHostApp:__init(root_widget, options)
    options = options or {}
    local default_text_style = options.default_text_style
    self.player_store = options.player_store
    self.languages = options.languages
    self.player_context = options.player_context
    self.config_store = options.config_store
    self.settings_controller = options.settings_controller
        or (self.config_store ~= nil and PlayerSettingsController() or nil)
    self.theme = options.theme or ThemeData()
    self.player_theme = options.player_theme or PlayerThemeData()
    self._config_sub = nil
    self._settings_unsub = nil
    self._settings_messages = {}
    local context = self.player_context

    local disposed = false
    local function dispose()
        if disposed then
            return
        end
        disposed = true
        self._activity_cache = nil
        local config_sub = self._config_sub --[[@as config.ConfigSubscription?]]
        if config_sub ~= nil then
            config_sub:dispose()
            self._config_sub = nil
        end
        local settings_unsub = self._settings_unsub --[[@as (fun(): boolean)?]]
        if settings_unsub ~= nil then
            settings_unsub()
            self._settings_unsub = nil
        end
        for _, msg_name in ipairs(self._settings_messages) do
            if mp.unregister_script_message then
                pcall(mp.unregister_script_message, msg_name)
            end
        end
        self._settings_messages = {}
        if context then
            context:dispose()
        end
    end

    local settings_ctrl = self.settings_controller
    local open_settings_cb = options.open_settings
    if open_settings_cb == nil and settings_ctrl ~= nil then
        open_settings_cb = function ()
            settings_ctrl:toggle()
        end
    end

    local function build_actions(async_seek_enabled)
        return mpv_actions.default({
            player_context = context,
            timeline_async_seek = async_seek_enabled,
            translate = function (key)
                return localization_mod.message(self.languages, self.config_store, key)
            end,
            open_settings = open_settings_cb
        })
    end

    local ok, err = pcall(function ()
        local initial_async_seek = options.timeline_async_seek
        if initial_async_seek == nil and self.config_store ~= nil
            and self.config_store:has('player.timeline.async_seek') then
            initial_async_seek = self.config_store:get('player.timeline.async_seek') == true
        end
        self.actions = options.actions or build_actions(initial_async_seek)
        if options.actions == nil and self.config_store ~= nil and self.config_store:has('player.timeline.async_seek') then
            self._config_sub = self.config_store:on_key('player.timeline.async_seek', function (event)
                self.actions = build_actions(event.new_value == true)
                if self.binding and not self._shutdown then
                    self.binding:set_root_widget(self:_wrap_root(self.root_widget))
                    self:request_frame()
                end
            end, { phase = 'internal' }
            )
        end
        if settings_ctrl ~= nil then
            if mp.set_property then
                pcall(mp.set_property, 'user-data/elxosc-settings-open', settings_ctrl:is_open() and 'true' or 'false')
            end
            self._settings_unsub = settings_ctrl:add_listener(function (opened)
                if mp.set_property then
                    pcall(mp.set_property, 'user-data/elxosc-settings-open', opened and 'true' or 'false')
                end
                self:request_frame()
            end)
            if mp.register_script_message then
                local function register_msg(name, fn)
                    mp.register_script_message(name, fn)
                    self._settings_messages[#self._settings_messages + 1] = name
                end
                register_msg('elxosc-settings', function (arg)
                    if arg == 'open' then
                        settings_ctrl:open()
                    elseif arg == 'close' then
                        settings_ctrl:close()
                    elseif arg == 'toggle' or arg == nil or arg == '' then
                        settings_ctrl:toggle()
                    else
                        settings_ctrl:open(arg)
                    end
                end)
                register_msg('elxosc-settings-open', function (category)
                    settings_ctrl:open(category)
                end)
                register_msg('elxosc-settings-close', function ()
                    settings_ctrl:close()
                end)
                register_msg('elxosc-settings-toggle', function (category)
                    settings_ctrl:toggle(category)
                end)
            end
        end
        if context then
            context:observe_default_properties({ batch = true })
            context:observe_media_lifecycle()
            context:observe_thumbfast()
            context:observe_yt_dlp()
            context:observe_sponsorblock()
        end
        App.__init(self, root_widget, {
            z = options.z,
            delay = options.delay,
            on_dispose = dispose,
            on_activity = notify_activity,
            on_leave = notify_leave,
            root_wrapper = function (root, display)
                local content = self.player_store and PlayerScope({ store = self.player_store, child = root }) or root
                if settings_ctrl ~= nil then
                    content = PlayerSettingsScope({
                        controller = settings_ctrl,
                        child = Stack({
                            children = {
                                content,
                                PlayerSettingsOverlay({
                                    key = 'player-settings-overlay',
                                    controller = settings_ctrl
                                })
                            }
                        })
                    })
                end
                local app_tree = PlayerApp({
                    languages = self.languages,
                    theme = self.theme,
                    player_theme = self.player_theme,
                    display = display,
                    default_text_style = default_text_style,
                    actions = self.actions,
                    child = content
                })
                if self.config_store then
                    return ConfigScope({ store = self.config_store, child = app_tree })
                end
                return app_tree
            end
        })
    end)
    if not ok then
        pcall(dispose)
        error(err, 0)
    end
end

---@param build   fun(): Widget
---@param options _PlayerHostAppOptions?
---@return PlayerHostApp
function M.start(build, options)
    local ok, root = pcall(build)
    if not ok then
        if options and options.player_context then
            pcall(options.player_context.dispose, options.player_context)
        end
        error(root, 0)
    end
    local app = PlayerHostApp(root, options)
    local started, err = pcall(app.request_frame, app)
    if not started then
        pcall(app.shutdown, app)
        error(err, 0)
    end
    return app
end

M.PlayerHostApp = PlayerHostApp

return M
