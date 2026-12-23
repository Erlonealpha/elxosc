-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Default player shell widgets.  The generic WidgetsApp ambient wrapper stays
-- in widget/app.lua; this module owns Main, AutoHide and WindowLayer composition.

---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local color_mod = require 'src.foundation.color'
local geometry = require 'src.foundation.geometry'
local widget_mod = require 'src.widgets.framework'
local ambient_mod = require 'src.widgets.ambient'
local theme_mod = require 'src.material.theme'
local actions_mod = require 'player.src.actions'
local overlay_mod = require 'src.widgets.overlay'
local visibility_mod = require 'player.src.auto_hide'
local layout_widgets = require 'widgets'
local player_context = require 'player.src.context'
local timeline_mod = require 'player.src.timeline'
local player_theme_mod = require 'player.src.theme'
local player_config_schema = require 'player.src.config_schema'
local settings_panel_mod = require 'player.src.settings_panel'
local config_scope_mod = require 'config.src.scope'
local player_layout_mod = require 'player.src.layout'
local visuals_mod = require 'player.src.visuals'
local metadata_mod = require 'player.src.metadata'
local state_mod = require 'src.widgets.state'

local State = state_mod.State
local ipairs = ipairs
local type = type

local EdgeInsets = geometry.EdgeInsets
local Offset = geometry.Offset
local Size = geometry.Size
local ColorTransparent = color_mod.Color.rgba255(0, 0, 0, 0)
local StatelessWidget = widget_mod.StatelessWidget
local StatefulWidget = widget_mod.StatefulWidget
local ThemeData = theme_mod.ThemeData
local Theme = theme_mod.Theme
local HostActions = actions_mod.HostActions
local PlayerProvider = player_context.PlayerProvider
local PlayerSelector = player_context.PlayerSelector
local PlayerChannelBuilder = player_context.PlayerChannelBuilder
local Timeline = timeline_mod.Timeline
local PlayerThemeData = player_theme_mod.PlayerThemeData
local PlayerTheme = player_theme_mod.PlayerTheme
local PlayerSettingsScope = settings_panel_mod.PlayerSettingsScope
local ConfigScope = config_scope_mod.ConfigScope
local ConfigWatch = config_scope_mod.ConfigWatch
local PlayerLayout = player_layout_mod.PlayerLayout
local idle_view = visuals_mod.idle_view
local player_title = metadata_mod.title
local OverlayEntry = overlay_mod.OverlayEntry
local Theatre = overlay_mod.Theatre
local AutoHide = visibility_mod.AutoHide
local AutoHideController = visibility_mod.AutoHideController
local ConstrainedBox = layout_widgets.ConstrainedBox
local Positioned = layout_widgets.Positioned
local SizedBox = layout_widgets.SizedBox
local Stack = layout_widgets.Stack
local LayoutScaleBox = layout_widgets.LayoutScaleBox

local raise = std.raise
local AUTO_HIDE_CONFIG_KEYS = {
    'player.auto_hide.enabled', 'player.auto_hide.timeout', 'player.auto_hide.fade_duration',
    'player.auto_hide.bottom_hover', 'player.auto_hide.hover_zone', 'player.auto_hide.top_hover',
    'player.auto_hide.top_hover_zone', 'player.layout.scale'
}

---@class mod.player.src.app
local M = {}

---@alias player.WindowTopBarMode
--- | 'auto'
--- | 'yes'
--- | 'no'

---@param child Widget?
---@return Widget
local function child_or_empty(child)
    return child or SizedBox.shrink()
end

-- == Main ===================================================================

---@class player._MainOptions
---@field title           string?
---@field title_bar       Widget?
---@field window_controls Widget?
---@field window_top_bar  WindowTopBarMode?
---@field layout_option   PlayerLayoutOption?
---@field bottom          Widget?
---@field left_controls   Widget?
---@field right_controls  Widget?
---@field extension_popup Widget?
---@field scale           number?
---@field key             any?

---@class player.Main: StatelessWidget
---@field title           string
---@field title_bar       Widget?
---@field window_controls Widget?
---@field window_top_bar  WindowTopBarMode?
---@field layout_option   PlayerLayoutOption?
---@field bottom          Widget?
---@field left_controls   Widget?
---@field right_controls  Widget?
---@field extension_popup Widget?
---@field scale           number?
---@overload fun(options?: _MainOptions): self
local Main = std.class.new('Main', StatelessWidget)

---@param options _MainOptions?
function Main:__init(options)
    options = options or {}
    self.key = options.key
    self.title = options.title or 'elxosc'
    self.title_bar = options.title_bar
    self.window_controls = options.window_controls
    self.window_top_bar = options.window_top_bar
    if self.window_top_bar ~= nil and self.window_top_bar ~= 'auto'
        and self.window_top_bar ~= 'yes' and self.window_top_bar ~= 'no' then
        raise(std.ValueError('Main.window_top_bar must be auto, yes or no'))
    end
    self.layout_option = options.layout_option
    if self.layout_option ~= nil and self.layout_option ~= 'original' and self.layout_option ~= 'reduced' then
        raise(std.ValueError('Main.layout_option must be original or reduced'))
    end
    self.bottom = options.bottom
    self.left_controls = options.left_controls
    self.right_controls = options.right_controls
    self.extension_popup = options.extension_popup
    self.scale = options.scale
end

---@return Widget[]
function Main:child_widgets()
    local children = {}
    if self.title_bar then
        children[#children + 1] = self.title_bar
    end
    if self.window_controls then
        children[#children + 1] = self.window_controls
    end
    if self.bottom then
        children[#children + 1] = self.bottom
    end
    if self.left_controls then
        children[#children + 1] = self.left_controls
    end
    if self.right_controls then
        children[#children + 1] = self.right_controls
    end
    if self.extension_popup then
        children[#children + 1] = self.extension_popup
    end
    return children
end

---@param snapshot PlayerSnapshot?
---@return boolean
local function is_idle_active(snapshot)
    return snapshot ~= nil and snapshot:get('idle_active') == true
end

---@param snapshot PlayerSnapshot?
---@return boolean
local function top_hover_enabled(snapshot)
    if snapshot == nil then
        return true
    end
    local fullscreen = snapshot:get('fullscreen')
    local border = snapshot:get('border')
    local title_bar = snapshot:get('title_bar')
    if fullscreen == true or border == false or title_bar == false then
        return true
    end
    if fullscreen ~= nil and border ~= nil and title_bar ~= nil then
        return false
    end
    return true
end

---@param snapshot PlayerSnapshot?
---@param mode     WindowTopBarMode
---@return boolean
local function top_bar_visible(snapshot, mode)
    if mode == 'yes' then
        return true
    end
    if mode == 'no' then
        return false
    end
    return top_hover_enabled(snapshot)
end

local shell_fields = {
    'fullscreen', 'border', 'title_bar', 'idle_active', 'media_title', 'title', 'filename', 'is_url', 'url', 'path',
    'metadata', 'is_live', 'description', 'media_description', 'file_size', 'duration', 'eof_reached', 'pause',
    'media_generation', 'media_loaded', 'chapter_list', 'chapter', 'chapter_title', 'buffering', 'sponsor_segments',
    'capabilities', 'track_list', 'volume', 'volume_max', 'mute', 'playlist_count', 'playlist_pos', 'loop_file', 'ontop'
}

---@param snapshot PlayerSnapshot
---@return PlayerSnapshotFields
local function main_fields(snapshot)
    local fields = {}
    for _, name in ipairs(shell_fields) do
        fields[name] = snapshot:get(name)
    end
    return fields
end

---@param context BuildContext
---@return Widget?
function Main:build(context)
    local store = ConfigScope.maybe_of(context)
    if store ~= nil and store:has('player.layout.scale') then
        return ConfigWatch({
            config_key = 'player.layout.scale',
            builder = function (active_store)
                return PlayerSelector({
                    selector = main_fields,
                    builder = function (_, snapshot, selected_context)
                        return self:_build_shell(selected_context, snapshot, active_store)
                    end
                })
            end
        })
    end
    return PlayerSelector({
        selector = main_fields,
        builder = function (_, snapshot, selected_context)
            return self:_build_shell(selected_context, snapshot, nil)
        end
    })
end

---@param context  BuildContext
---@param snapshot PlayerSnapshot?
---@param store    config.ConfigStore?
---@return Widget
function Main:_build_shell(context, snapshot, store)
    local theme_scope = Theme.maybe_of(context)
    local theme = theme_scope and theme_scope.data or ThemeData()
    local player_theme_scope = PlayerTheme.maybe_of(context)
    local player_theme = player_theme_scope and player_theme_scope.data or PlayerThemeData()
    local actions = HostActions.maybe_of(context) or HostActions()
    local mode = self.window_top_bar or player_theme.window_top_bar
    local fallback_scale = self.scale or theme.scale
    local scale = store ~= nil and player_config_schema.read_scale(store, fallback_scale) or fallback_scale
    return LayoutScaleBox(PlayerLayout({
        theme = player_theme,
        actions = actions,
        snapshot = snapshot,
        title = player_title(snapshot, self.title),
        title_bar = self.title_bar,
        window_controls = self.window_controls,
        bottom = self.bottom,
        left_controls = self.left_controls,
        right_controls = self.right_controls,
        extension_popup = self.extension_popup,
        layout_option = self.layout_option or player_theme.layout_option,
        top_bar_visible = top_bar_visible(snapshot, mode),
        scale = scale
    }), {
        scale = Size(scale, scale),
        alignment = Offset(0.5, 1),
        clip = true
    })
end

-- == PersistentProgressLayer ================================================

---@class player._PersistentProgressLayerOptions
---@field controller AutoHideController
---@field key?       any

---@class player.PersistentProgressLayer: StatefulWidget
---@field controller AutoHideController
---@overload fun(options: _PersistentProgressLayerOptions): self
local PersistentProgressLayer = std.class.new('PersistentProgressLayer', StatefulWidget)

---@param options _PersistentProgressLayerOptions
function PersistentProgressLayer:__init(options)
    self.key = options.key
    self.controller = options.controller
end

---@class player.PersistentProgressLayerState: State
---@field widget            player.PersistentProgressLayer
---@field auto_hide_visible boolean
---@field private _unsub    (fun(): boolean)?
---@overload fun(): self
local PersistentProgressLayerState = std.class.new('PersistentProgressLayerState', State)

function PersistentProgressLayerState:__init()
    std.super(PersistentProgressLayerState, self, State).__init(self)
    self.auto_hide_visible = true
    self._unsub = nil
end

---@param controller AutoHideController
function PersistentProgressLayerState:_bind(controller)
    if self._unsub ~= nil then
        self._unsub()
        self._unsub = nil
    end
    self.auto_hide_visible = controller.visible == true
    self._unsub = controller:add_listener(function (event, visible)
        if event ~= 'visibility' then
            return
        end
        local next_visible = visible == true
        if self.auto_hide_visible == next_visible then
            return
        end
        self.auto_hide_visible = next_visible
        local owner = self.context and self.context.owner
        if self:is_mounted() and not (owner and owner._state_lock_depth > 0) then
            self:set_state()
        end
    end)
end

function PersistentProgressLayerState:init_state()
    local widget = self.widget --[[@as player.PersistentProgressLayer]]
    self:_bind(widget.controller)
end

---@param old_widget player.PersistentProgressLayer
function PersistentProgressLayerState:did_update_widget(old_widget)
    local widget = self.widget --[[@as player.PersistentProgressLayer]]
    if old_widget.controller ~= widget.controller then
        self:_bind(widget.controller)
    end
end

function PersistentProgressLayerState:dispose()
    if self._unsub ~= nil then
        self._unsub()
        self._unsub = nil
    end
end

---@param context BuildContext
---@return Widget
function PersistentProgressLayerState:build(context)
    if self.auto_hide_visible then
        return SizedBox.shrink()
    end
    local theme_scope = PlayerTheme.maybe_of(context)
    local theme = theme_scope and theme_scope.data or PlayerThemeData()
    if not theme.persistent_progress then
        return SizedBox.shrink()
    end
    return PlayerSelector({
        selector = function (snapshot)
            return snapshot:get('idle_active') == true
        end,
        builder = function (idle)
            if idle then
                return SizedBox.shrink()
            end
            local bar_height = theme.persistent_progress_height
            return PlayerChannelBuilder({
                channel = theme.persistent_buffer and 'timeline' or 'progress',
                builder = function (selected)
                    local progress = type(selected) == 'table' and selected.progress or 0
                    local active_ranges = theme.persistent_buffer and type(selected) == 'table' and selected.ranges
                        or {}
                    return Timeline({
                        key = 'player-persistent-progress',
                        progress = progress,
                        buffered = 0,
                        height = bar_height,
                        flush_bottom = true,
                        handle_size = 0,
                        track_color = ColorTransparent,
                        buffered_color = theme.seekbar_buffer_color,
                        progress_color = theme.seekbar_progress_color,
                        handle_color = theme.seekbar_progress_color,
                        range_color = theme.seek_range_color,
                        ranges = active_ranges,
                        range_expand = 0,
                        enabled = false
                    })
                end
            })
        end
    })
end

---@return player.PersistentProgressLayerState
function PersistentProgressLayer:create_state()
    return PersistentProgressLayerState()
end

-- == WindowLayer ============================================================

---@class player._WindowLayerOptions
---@field child Widget?
---@field key   any?

---@class player.WindowLayer: StatelessWidget
---@field child Widget?
---@overload fun(options?: _WindowLayerOptions): self
local WindowLayer = std.class.new('WindowLayer', StatelessWidget)

---@param options _WindowLayerOptions?
function WindowLayer:__init(options)
    options = options or {}
    self.key = options.key
    self.child = options.child
end

---@return Widget[]
function WindowLayer:child_widgets()
    return self.child and { self.child } or {}
end

---@return Widget?
function WindowLayer:build()
    return child_or_empty(self.child)
end

-- == DefaultApp =============================================================

---@class player._DefaultAppOptions
---@field main                        Widget?
---@field extension                   Widget?
---@field window_layer                Widget?
---@field title                       string?
---@field scale                       number?
---@field auto_hide_timeout           number?
---@field auto_hide_enabled           boolean?
---@field auto_hide_fade_duration     number?
---@field auto_hide_bottom_hover      boolean?
---@field auto_hide_hover_zone        number?
---@field auto_hide_top_hover         boolean?
---@field auto_hide_top_hover_enabled boolean?
---@field auto_hide_top_hover_zone    number?
---@field auto_hide_controller        AutoHideController?
---@field key                         any?

---@class player.DefaultApp: StatefulWidget
---@field main                        Widget?
---@field extension                   Widget?
---@field window_layer                Widget?
---@field title                       string
---@field scale                       number?
---@field auto_hide_timeout           number
---@field auto_hide_enabled           boolean
---@field auto_hide_fade_duration     number
---@field auto_hide_bottom_hover      boolean
---@field auto_hide_hover_zone        number
---@field auto_hide_top_hover         boolean
---@field auto_hide_top_hover_enabled boolean?
---@field auto_hide_top_hover_zone    number
---@field auto_hide_controller        AutoHideController
---@overload fun(options?: _DefaultAppOptions): self
local DefaultApp = std.class.new('DefaultApp', StatefulWidget)

---@param options _DefaultAppOptions?
function DefaultApp:__init(options)
    options = options or {}
    self.key = options.key
    self.main = options.main
    self.extension = options.extension
    self.window_layer = options.window_layer
    self.title = options.title or 'elxosc'
    self.scale = options.scale
    -- ModernX hide_timeout defaults to 1500ms; keeping the player visible for
    -- three seconds makes hover scale appear to collapse at an unrelated time.
    self.auto_hide_timeout = options.auto_hide_timeout == nil and 1.5 or options.auto_hide_timeout
    self.auto_hide_enabled = options.auto_hide_enabled ~= false
    self.auto_hide_fade_duration = options.auto_hide_fade_duration == nil and 0.15 or options.auto_hide_fade_duration
    self.auto_hide_bottom_hover = options.auto_hide_bottom_hover == true
    self.auto_hide_hover_zone = options.auto_hide_hover_zone == nil and 175 or options.auto_hide_hover_zone
    self.auto_hide_top_hover = options.auto_hide_top_hover == true
    self.auto_hide_top_hover_enabled = options.auto_hide_top_hover_enabled
    if self.auto_hide_top_hover_enabled ~= nil and type(self.auto_hide_top_hover_enabled) ~= 'boolean' then
        raise(std.TypeError('DefaultApp.auto_hide_top_hover_enabled must be a boolean'))
    end
    self.auto_hide_top_hover_zone = options.auto_hide_top_hover_zone == nil and 40 or options.auto_hide_top_hover_zone
    self.auto_hide_controller = options.auto_hide_controller or AutoHideController()
    if not std.isinstance(self.auto_hide_controller, AutoHideController) then
        raise(std.TypeError('DefaultApp.auto_hide_controller must be an AutoHideController'))
    end
end

---@return Widget[]
function DefaultApp:child_widgets()
    local children = {}
    if self.main then
        children[#children + 1] = self.main
    end
    if self.extension then
        children[#children + 1] = self.extension
    end
    if self.window_layer then
        children[#children + 1] = self.window_layer
    end
    return children
end

---@class player.DefaultAppState: State
---@field main_controller         AutoHideController
---@field main_entry              OverlayEntry
---@field extension_entry         OverlayEntry
---@field window_entry            OverlayEntry
---@field default_main            Main
---@field private _settings_ctrl  PlayerSettingsController?
---@field private _settings_unsub (fun(): boolean)?
---@field private _settings_open  boolean
---@field private _debug_store    config.ConfigStore?
---@field private _debug_owner    RenderOwner?
---@field private _debug_unsub    config.ConfigSubscription?
---@overload fun(): self
local DefaultAppState = std.class.new('DefaultAppState', State)

function DefaultAppState:__init()
    std.super(DefaultAppState, self, State).__init(self)
    self.main_controller = nil
    self.main_entry = nil
    self.extension_entry = nil
    self.window_entry = nil
    self.default_main = nil
    self._settings_ctrl = nil
    self._settings_unsub = nil
    self._settings_open = false
    self._debug_store = nil
    self._debug_owner = nil
    self._debug_unsub = nil
end

---@param controller PlayerSettingsController?
function DefaultAppState:_sync_settings_controller(controller)
    if controller == self._settings_ctrl then
        return
    end
    if self._settings_unsub ~= nil then
        self._settings_unsub()
        self._settings_unsub = nil
    end
    self._settings_ctrl = controller
    self._settings_open = controller ~= nil and controller:is_open() or false
    if controller ~= nil then
        self._settings_unsub = controller:add_listener(function (opened)
            if self._settings_open ~= opened then
                self._settings_open = opened
                if self.main_entry ~= nil then
                    self.main_entry:mark_needs_build()
                end
            end
        end)
    end
end

---@param store        config.ConfigStore?
---@param render_owner RenderOwner?
function DefaultAppState:_sync_debug_paint_bounds(store, render_owner)
    if store == self._debug_store and render_owner == self._debug_owner then
        return
    end
    if self._debug_unsub ~= nil then
        self._debug_unsub:dispose()
        self._debug_unsub = nil
    end
    self._debug_store = store
    self._debug_owner = render_owner
    if render_owner == nil then
        return
    end
    if store ~= nil and store:has('core.debug.paint_bounds') then
        render_owner:set_debug_paint_bounds(store:get('core.debug.paint_bounds') == true)
        self._debug_unsub = store:on_key('core.debug.paint_bounds', function ()
            local owner = self._debug_owner
            local current_store = self._debug_store
            if owner ~= nil and current_store ~= nil and current_store:has('core.debug.paint_bounds') then
                owner:set_debug_paint_bounds(current_store:get('core.debug.paint_bounds') == true)
            end
        end)
    else
        render_owner:set_debug_paint_bounds(false)
    end
end

function DefaultAppState:init_state()
    local app = self.widget --[[@as DefaultApp]]
    self.default_main = Main({ title = app.title, scale = app.scale })
    self.main_controller = app.auto_hide_controller
    self.extension_entry = OverlayEntry({
        key = 'default-app-extension',
        builder = function ()
            local current_app = self.widget --[[@as DefaultApp]]
            return current_app.extension
        end
    })
    self.main_entry = OverlayEntry({
        key = 'default-app-main',
        builder = function (context)
            local current_app = self.widget --[[@as DefaultApp]]
            local main = current_app.main or self.default_main
            local theme_scope = Theme.maybe_of(context)
            local theme = theme_scope and theme_scope.data or ThemeData()
            local main_scale = std.isinstance(main, Main) and (main.scale or theme.scale) or 1
            local config_store = ConfigScope.maybe_of(context)
            ---@type player.AutoHideConfigValues
            local fallback_auto_hide = {
                enabled = current_app.auto_hide_enabled,
                timeout = current_app.auto_hide_timeout,
                fade_duration = current_app.auto_hide_fade_duration,
                bottom_hover = current_app.auto_hide_bottom_hover,
                hover_zone = current_app.auto_hide_hover_zone,
                top_hover = current_app.auto_hide_top_hover,
                top_hover_zone = current_app.auto_hide_top_hover_zone
            }
            ---@param top_enabled  boolean
            ---@param active_store config.ConfigStore?
            ---@return AutoHide
            local function build_auto_hide(top_enabled, active_store)
                local values = active_store ~= nil
                    and player_config_schema.read_auto_hide(active_store, fallback_auto_hide)
                    or fallback_auto_hide
                local active_scale = active_store ~= nil and player_config_schema.read_scale(active_store, main_scale)
                    or main_scale
                return AutoHide({
                    controller = self.main_controller,
                    timeout = values.timeout,
                    enabled = values.enabled and not self._settings_open,
                    fade_duration = values.fade_duration,
                    bottom_hover = values.bottom_hover,
                    hover_zone = values.hover_zone * active_scale,
                    top_hover = values.top_hover,
                    top_hover_enabled = top_enabled,
                    top_hover_zone = values.top_hover_zone * active_scale,
                    child = main
                })
            end
            ---@param active_store config.ConfigStore?
            ---@return Widget
            local function build_idle(active_store)
                return PlayerSelector({
                    selector = is_idle_active,
                    builder = function (idle, _, selected_context)
                        if idle ~= true then
                            return SizedBox.shrink()
                        end
                        local active_theme_scope = Theme.maybe_of(selected_context)
                        local active_theme = active_theme_scope and active_theme_scope.data or ThemeData()
                        local active_player_theme_scope = PlayerTheme.maybe_of(selected_context)
                        local active_player_theme = active_player_theme_scope and active_player_theme_scope.data
                            or PlayerThemeData()
                        local fallback_idle_scale = std.isinstance(main, Main) and (main.scale or active_theme.scale)
                            or active_theme.scale
                        local idle_scale = active_store ~= nil
                            and player_config_schema.read_scale(active_store, fallback_idle_scale)
                            or fallback_idle_scale
                        return LayoutScaleBox(idle_view(active_player_theme, nil, selected_context), {
                            scale = Size(idle_scale, idle_scale),
                            alignment = Offset(0.5, 0.5),
                            clip = true
                        })
                    end
                })
            end
            local idle_layer = config_store ~= nil and config_store:has('player.layout.scale') and ConfigWatch({
                    config_key = 'player.layout.scale',
                    builder = function (active_store)
                        return build_idle(active_store)
                    end
                }) or build_idle(nil)
            local explicit_top = current_app.auto_hide_top_hover_enabled
            ---@param active_store   config.ConfigStore?
            ---@param active_context BuildContext
            ---@return Widget
            local function build_auto_hide_layer(active_store, active_context)
                if explicit_top ~= nil then
                    return build_auto_hide(explicit_top, active_store)
                end
                local player_theme_scope = PlayerTheme.maybe_of(active_context)
                local player_theme = player_theme_scope and player_theme_scope.data or PlayerThemeData()
                local mode = std.isinstance(main, Main) and main.window_top_bar or player_theme.window_top_bar
                mode = mode or 'auto'
                if mode == 'yes' or mode == 'no' then
                    return build_auto_hide(mode == 'yes', active_store)
                end
                return PlayerSelector({
                    selector = top_hover_enabled,
                    builder = function (visible)
                        return build_auto_hide(visible ~= false, active_store)
                    end
                })
            end
            local auto_hide_layer
            if config_store ~= nil and config_store:has('player.auto_hide.enabled') then
                auto_hide_layer = ConfigWatch({
                    keys = AUTO_HIDE_CONFIG_KEYS,
                    builder = function (active_store, _, watch_context)
                        return build_auto_hide_layer(active_store, watch_context)
                    end
                })
            else
                auto_hide_layer = build_auto_hide_layer(nil, context)
            end
            local persistent_layer = Positioned({
                left = 0,
                right = 0,
                bottom = 0,
                child = ConstrainedBox({
                    constraints = require('src.layout.constraints').Constraints(),
                    child = PersistentProgressLayer({
                        key = 'player-persistent-progress-layer',
                        controller = self.main_controller
                    })
                })
            })
            return Stack({
                children = {
                    idle_layer,
                    auto_hide_layer,
                    persistent_layer
                }
            })
        end
    })
    self.window_entry = OverlayEntry({
        key = 'default-app-window-layer',
        builder = function ()
            local current_app = self.widget --[[@as DefaultApp]]
            return current_app.window_layer or WindowLayer()
        end
    })
end

---@param old_widget DefaultApp
function DefaultAppState:did_update_widget(old_widget)
    local app = self.widget --[[@as DefaultApp]]
    if old_widget.title ~= app.title or old_widget.scale ~= app.scale then
        self.default_main = Main({ title = app.title, scale = app.scale })
    end
    self.main_controller = app.auto_hide_controller
    if self.main_entry then
        self.main_entry:mark_needs_build()
    end
    if self.extension_entry then
        self.extension_entry:mark_needs_build()
    end
    if self.window_entry then
        self.window_entry:mark_needs_build()
    end
end

function DefaultAppState:dispose()
    if self._settings_unsub ~= nil then
        self._settings_unsub()
        self._settings_unsub = nil
    end
    self._settings_ctrl = nil
    if self._debug_unsub ~= nil then
        self._debug_unsub:dispose()
        self._debug_unsub = nil
    end
    self._debug_store = nil
    self._debug_owner = nil
end

---@param context BuildContext
---@return Widget?
function DefaultAppState:build(context)
    self:_sync_settings_controller(PlayerSettingsScope.maybe_of(context))
    self:_sync_debug_paint_bounds(ConfigScope.maybe_of(context), context.owner and context.owner.render_owner)
    return Theatre({
        initial_entries = {
            self.extension_entry,
            self.main_entry,
            self.window_entry
        }
    })
end

---@param visible boolean
---@return boolean
function DefaultAppState:set_main_visible(visible)
    return self.main_controller:set_visible(visible)
end

---@return boolean
function DefaultAppState:show_main()
    return self.main_controller:show()
end

---@return boolean
function DefaultAppState:hide_main()
    return self.main_controller:hide()
end

---@param x        number?
---@param y        number?
---@param viewport Rect?
function DefaultAppState:notify_activity(x, y, viewport)
    self.main_controller:activity(x, y, viewport)
end

function DefaultAppState:notify_leave()
    self.main_controller:leave()
end

---@return DefaultAppState
function DefaultApp:create_state()
    return DefaultAppState()
end

M.Main = Main
M.WindowLayer = WindowLayer
M.DefaultApp = DefaultApp
M.DefaultAppState = DefaultAppState

return M
