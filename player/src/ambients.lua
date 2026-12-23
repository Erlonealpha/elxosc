-- Explicit player, theme and action ambients above the generic framework.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local text_style_mod = require 'src.text.text_style'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local ambient_mod = require 'src.widgets.ambient'
local theme_mod = require 'src.material.theme'
local app_mod = require 'src.widgets.app'
local player_theme_mod = require 'player.src.theme'
local player_config_schema = require 'player.src.config_schema'
local localization_mod = require 'player.src.localizations'
local config_scope_mod = require 'config.src.scope'
local actions_mod = require 'player.src.actions'
local layout_widgets = require 'widgets'

local WidgetsApp = app_mod.WidgetsApp

local TextStyle = text_style_mod.TextStyle
local StatelessWidget = widget_mod.StatelessWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local ThemeData = theme_mod.ThemeData
local Theme = theme_mod.Theme
local DisplaySnapshot = ambient_mod.DisplaySnapshot
local PlayerThemeData = player_theme_mod.PlayerThemeData
local PlayerTheme = player_theme_mod.PlayerTheme
local ConfigScope = config_scope_mod.ConfigScope
local HostActions = actions_mod.HostActions
local HostActionsScope = actions_mod.HostActionsScope
local SizedBox = layout_widgets.SizedBox

local raise = std.raise

---@class mod.player.src.ambients
local M = {}

---@param child Widget?
---@return Widget
local function child_or_empty(child)
    return child or SizedBox.shrink()
end

---@class player._PlayerThemeConfigBridgeOptions
---@field base_theme PlayerThemeData
---@field child      Widget?
---@field key        any?

---@class player.PlayerThemeConfigBridge: StatefulWidget
---@field base_theme PlayerThemeData
---@field child      Widget?
---@overload fun(options: _PlayerThemeConfigBridgeOptions): self
local PlayerThemeConfigBridge = std.class.new('PlayerThemeConfigBridge', StatefulWidget)

---@param options _PlayerThemeConfigBridgeOptions
function PlayerThemeConfigBridge:__init(options)
    self.key = options.key
    self.base_theme = options.base_theme
    self.child = options.child
end

---@class player.PlayerThemeConfigBridgeState: State
---@field widget                PlayerThemeConfigBridge
---@field private _store        config.ConfigStore?
---@field private _subscription config.ConfigSubscription?
---@field private _theme        PlayerThemeData?
---@field private _dirty        boolean
---@overload fun(): self
local PlayerThemeConfigBridgeState = std.class.new('PlayerThemeConfigBridgeState', State)

function PlayerThemeConfigBridgeState:__init()
    std.super(PlayerThemeConfigBridgeState, self, State).__init(self)
    self._store = nil
    self._subscription = nil
    self._theme = nil
    self._dirty = true
end

function PlayerThemeConfigBridgeState:_unsubscribe()
    local subscription = self._subscription
    if subscription ~= nil then
        subscription:dispose()
        self._subscription = nil
    end
    self._store = nil
end

---@param store config.ConfigStore?
function PlayerThemeConfigBridgeState:_sync_store(store)
    if store == self._store then
        return
    end
    self:_unsubscribe()
    self._store = store
    self._dirty = true
    if store ~= nil then
        self._subscription = store:on_prefix('player', function (event)
            if player_config_schema.is_player_theme_key(event.key) then
                self._dirty = true
                if self:is_mounted() then
                    self:set_state()
                end
            end
        end, { phase = 'internal' }
        )
    end
end

---@param old_widget PlayerThemeConfigBridge
function PlayerThemeConfigBridgeState:did_update_widget(old_widget)
    local widget = self.widget --[[@as PlayerThemeConfigBridge]]
    if old_widget.base_theme ~= widget.base_theme then
        self._dirty = true
    end
end

function PlayerThemeConfigBridgeState:dispose()
    self:_unsubscribe()
end

---@param context BuildContext
---@return Widget?
function PlayerThemeConfigBridgeState:build(context)
    local widget = self.widget --[[@as PlayerThemeConfigBridge]]
    local store = ConfigScope.maybe_of(context)
    self:_sync_store(store)
    if self._dirty or self._theme == nil then
        if store ~= nil then
            self._theme = player_config_schema.derive_player_theme(store, widget.base_theme)
        else
            self._theme = widget.base_theme
        end
        self._dirty = false
    end
    return PlayerTheme({
        data = self._theme,
        child = widget.child
    })
end

---@return PlayerThemeConfigBridgeState
function PlayerThemeConfigBridge:create_state()
    return PlayerThemeConfigBridgeState()
end

-- == PlayerApp =============================================================

---@class player._PlayerAppOptions
---@field languages?         PlayerLanguages
---@field child              Widget?
---@field theme              material.ThemeData?
---@field player_theme       PlayerThemeData?
---@field display            DisplaySnapshot?
---@field default_text_style TextStyle?
---@field actions            HostActions?
---@field key                any?

---@class player.PlayerApp: StatelessWidget
---@field languages          PlayerLanguages?
---@field child              Widget?
---@field theme              material.ThemeData
---@field player_theme       PlayerThemeData
---@field display            DisplaySnapshot
---@field default_text_style TextStyle
---@field actions            HostActions
---@overload fun(options?: _PlayerAppOptions): self
local PlayerApp = std.class.new('PlayerApp', StatelessWidget)

---@param options _PlayerAppOptions?
function PlayerApp:__init(options)
    options = options or {}
    self.languages = options.languages
    self.key = options.key
    self.child = options.child
    self.theme = options.theme or ThemeData()
    self.player_theme = options.player_theme or PlayerThemeData()
    self.display = options.display or DisplaySnapshot({ width = 0, height = 0 })
    self.default_text_style = options.default_text_style or self.theme.text_style
    self.actions = options.actions or HostActions()
    if not std.isinstance(self.theme, ThemeData) then
        raise(std.TypeError('PlayerApp.theme must be ThemeData'))
    end
    if not std.isinstance(self.player_theme, PlayerThemeData) then
        raise(std.TypeError('PlayerApp.player_theme must be PlayerThemeData'))
    end
    if not std.isinstance(self.display, DisplaySnapshot) then
        raise(std.TypeError('PlayerApp.display must be DisplaySnapshot'))
    end
    if not std.isinstance(self.default_text_style, TextStyle) then
        raise(std.TypeError('PlayerApp.default_text_style must be TextStyle'))
    end
    if not std.isinstance(self.actions, HostActions) then
        raise(std.TypeError('PlayerApp.actions must be HostActions'))
    end
end

---@return Widget?
function PlayerApp:build(context)
    local child = Theme({
        data = self.theme,
        child = PlayerThemeConfigBridge({
            base_theme = self.player_theme,
            child = HostActionsScope({
                actions = self.actions,
                child = WidgetsApp({
                    display = self.display,
                    default_text_style = self.default_text_style,
                    child = child_or_empty(self.child)
                })
            })
        })
    })
    return localization_mod.wrap(self.languages, ConfigScope.maybe_of(context), child)
end

M.PlayerApp = PlayerApp
return M
