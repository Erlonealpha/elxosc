-- Complete scrollable player settings panel, controller, scope, and modal
-- overlay host (zero mpv dependency).

---@namespace elxosc
---@using elxosc
---@using elxosc.config
---@using elxosc.material
---@using elxosc.player

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local text_style_mod = require 'src.text.text_style'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local ambient_mod = require 'src.widgets.ambient'
local navigation_mod = require 'src.widgets.navigation'
local icon_mod = require 'src.widgets.icon'
local widgets_mod = require 'widgets'
local material_mod = require 'material'
local config_scope_mod = require 'config.src.scope'
local config_settings_mod = require 'config.src.settings'
local player_config_schema = require 'player.src.config_schema'

local ipairs = ipairs
local math = math
local next = next
local pairs = pairs
local string = string
local table = table
local tostring = tostring
local type = type
local format = string.format
local raise = std.raise

local EdgeInsets = geometry.EdgeInsets
local Offset = geometry.Offset
local Size = geometry.Size
local Color = color_mod.Color
local TextStyle = text_style_mod.TextStyle
local InheritedWidget = widget_mod.InheritedWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local DisplayScope = ambient_mod.DisplayScope
local Page = navigation_mod.Page
local Navigator = navigation_mod.Navigator
local NavigatorScopeClass = navigation_mod.NavigatorScope --[[@as std.class]]
local Icon = icon_mod.Icon
local Container = widgets_mod.Container
local SizedBox = widgets_mod.SizedBox
local Row = widgets_mod.Row
local Column = widgets_mod.Column
local Expanded = widgets_mod.Expanded
local LayoutScaleBox = widgets_mod.LayoutScaleBox
local OverflowBar = widgets_mod.OverflowBar
local ScrollController = widgets_mod.ScrollController
local SingleChildScrollView = widgets_mod.SingleChildScrollView
local GestureDetector = widgets_mod.GestureDetector
local Text = material_mod.Text
local Card = material_mod.Card
local Badge = material_mod.Badge
local Divider = material_mod.Divider
local VerticalDivider = material_mod.VerticalDivider
local Scrollbar = material_mod.Scrollbar
local FilledButton = material_mod.FilledButton
local OutlinedButton = material_mod.OutlinedButton
local TextButton = material_mod.TextButton
local IconButton = material_mod.IconButton
local AlertDialog = material_mod.AlertDialog
local show_dialog = material_mod.show_dialog
local ConfigScope = config_scope_mod.ConfigScope

---@class mod.player.src.settings_panel
local M = {}

local PANEL_BG = Color.rgba(0x111A26F7)
local SIDEBAR_BG = Color.rgba(0x0D1520FF)
local CARD_BG = Color.rgba(0x162233F0)
local CARD_BORDER = Color.rgba(0x3B537266)
local PANEL_BORDER = Color.rgba(0x6BA6FF55)
local ACCENT_COLOR = Color.rgba(0x4FC3F7FF)
local ACCENT_TINT = Color.rgba(0x1D96F538)
local TEXT_PRIMARY = Color.rgba(0xEEF4FCFF)
local TEXT_MUTED = Color.rgba(0x98ACC4FF)
local WARN_COLOR = Color.rgba(0xFFB74DFF)
local ERROR_COLOR = Color.rgba(0xFF8A80FF)
local SUCCESS_COLOR = Color.rgba(0x81C784FF)
local BACKDROP_COLOR = Color.rgba(0x00000088)

---@type table<string, true>
local BUILTIN_CATEGORY_SET = {}
for _, category in ipairs(player_config_schema.CATEGORIES) do
    BUILTIN_CATEGORY_SET[category.id] = true
end

-- == PlayerSettingsController ===============================================

---@alias player.SettingsControllerListener fun(opened: boolean, category: string?)

---@class player.PlayerSettingsController: std.object
---@field opened             boolean
---@field active_category    string?
---@field private _listeners table<player.SettingsControllerListener, true>
---@overload fun(): self
local PlayerSettingsController = std.class.new('PlayerSettingsController')

function PlayerSettingsController:__init()
    self.opened = false
    self.active_category = nil
    self._listeners = {}
end

---@return boolean
function PlayerSettingsController:is_open()
    return self.opened
end

---@param callback player.SettingsControllerListener
---@return fun(): boolean
function PlayerSettingsController:add_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('PlayerSettingsController listener must be a function'))
    end
    self._listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._listeners[callback] = nil
        return true
    end
end

function PlayerSettingsController:_notify()
    local snapshot = {}
    for listener in pairs(self._listeners) do
        snapshot[#snapshot + 1] = listener
    end
    for _, listener in ipairs(snapshot) do
        listener(self.opened, self.active_category)
    end
end

---@param category string?
---@return boolean changed
function PlayerSettingsController:open(category)
    local next_cat = type(category) == 'string' and category ~= '' and category or self.active_category
    if self.opened and next_cat == self.active_category then
        return false
    end
    self.opened = true
    self.active_category = next_cat
    self:_notify()
    return true
end

---@return boolean changed
function PlayerSettingsController:close()
    if not self.opened then
        return false
    end
    self.opened = false
    self:_notify()
    return true
end

---@param category string?
---@return boolean opened
function PlayerSettingsController:toggle(category)
    if self.opened then
        self:close()
        return false
    end
    self:open(category)
    return true
end

-- == PlayerSettingsScope ====================================================

---@class player._PlayerSettingsScopeOptions
---@field controller PlayerSettingsController
---@field child      Widget?
---@field key        any?

---@class player.PlayerSettingsScope: InheritedWidget
---@field controller PlayerSettingsController
---@field child      Widget?
---@overload fun(options: _PlayerSettingsScopeOptions): self
local PlayerSettingsScope = std.class.new('PlayerSettingsScope', InheritedWidget)
local PlayerSettingsScopeClass = PlayerSettingsScope --[[@as std.class]]

---@param options _PlayerSettingsScopeOptions
function PlayerSettingsScope:__init(options)
    if type(options) ~= 'table' or not std.isinstance(options.controller, PlayerSettingsController) then
        raise(std.TypeError('PlayerSettingsScope expects a PlayerSettingsController'))
    end
    self.key = options.key
    self.controller = options.controller
    self.child = options.child
end

---@param old_widget PlayerSettingsScope
---@return boolean
function PlayerSettingsScope:update_should_notify(old_widget)
    return self.controller ~= old_widget.controller
end

---@param context BuildContext
---@return PlayerSettingsController?
function PlayerSettingsScope.maybe_of(context)
    local scope = context:depend_on_inherited_widget_of_exact_type(PlayerSettingsScopeClass) --[[@as PlayerSettingsScope?]]
    return scope and scope.controller or nil
end

-- == Category & Grouping Helpers ============================================

---@param item       ConfigItem
---@param descriptor SettingsItemDescriptor
---@return string
local function category_for_item(item, descriptor)
    local meta_category = descriptor.extra and descriptor.extra.category
    if type(meta_category) == 'string' and BUILTIN_CATEGORY_SET[meta_category] then
        return meta_category
    end
    if item.key:sub(1, 4) == 'ext.' then
        return 'extensions'
    end
    if item.key:sub(1, 14) == 'player.layout.' then
        return 'layout'
    end
    if item.key:sub(1, 18) == 'player.appearance.' then
        return 'appearance'
    end
    if item.key:sub(1, 16) == 'player.timeline.' then
        return 'timeline'
    end
    if item.key:sub(1, 16) == 'player.controls.' then
        return 'controls'
    end
    if item.key:sub(1, 17) == 'player.auto_hide.' then
        return 'auto_hide'
    end
    if item.key:sub(1, 5) == 'core.' then
        return 'advanced'
    end
    return 'extensions'
end

---@param ctx SettingsControlContext
---@return Widget
local function build_color_swatches_control(ctx)
    local item = ctx.item
    local current = tostring(ctx.inspect.value)
    local presets = ctx.descriptor.presets or { '#1D96F5', '#2196F3', '#4CAF50', '#FF9800', '#E91E63', '#FFFFFF' }
    local children = {}
    for index, hex in ipairs(presets) do
        local selected = current == hex
        local hex_str = tostring(hex)
        local swatch = Container({
            key = format('settings-swatch-%s-%d', item.key, index),
            width = 22,
            height = 22,
            radius = 5,
            color = Color.hex(hex_str),
            border_color = selected and Color.rgba(0xFFFFFFFF) or Color.rgba(0xFFFFFF44),
            border_width = selected and 2 or 1
        })
        if ctx.writable then
            children[#children + 1] = GestureDetector(swatch, {
                on_click = function ()
                    ctx.write(hex)
                end
            })
        else
            children[#children + 1] = swatch
        end
    end
    children[#children + 1] = Container({
        padding = EdgeInsets.symmetric(6, 2),
        color = Color.rgba(0x263448CC),
        radius = 4,
        child = Text(current, {
            style = TextStyle({ font_size = 11, color = Color.rgba(0xC8D4E4FF) })
        })
    })
    return Row({
        main_axis_size = 'min',
        cross_alignment = 'center',
        spacing = 6,
        children = children
    })
end

---@param text  string
---@param color Color
---@return Widget
local function pill_tag(text, color)
    return Container({
        padding = EdgeInsets.symmetric(7, 2),
        color = color,
        radius = 8,
        child = Text(text, {
            style = TextStyle({ font_size = 11, bold = true, color = Color.rgba(0xFFFFFFFF) })
        })
    })
end

---@class player._CategoryItemsBucket
---@field category    player.ConfigCategoryInfo
---@field items       ConfigItem[]
---@field dirty_count integer

---@param store   ConfigStore
---@param options _SettingsBuildOptions?
---@return player._CategoryItemsBucket[]
local function collect_categories(store, options)
    ---@type table<string, ConfigItem[]>
    local by_category = {}
    ---@type table<string, integer>
    local dirty_by_category = {}
    for _, item in ipairs(store.registry:list()) do
        local descriptor = config_settings_mod.resolve_descriptor(item, options)
        if config_settings_mod.is_visible(descriptor, store) then
            local cat_id = category_for_item(item, descriptor)
            local list = by_category[cat_id]
            if list == nil then
                list = {}
                by_category[cat_id] = list
            end
            list[#list + 1] = item
            if store:is_key_dirty(item.key) then
                dirty_by_category[cat_id] = (dirty_by_category[cat_id] or 0) + 1
            end
        end
    end

    ---@type player._CategoryItemsBucket[]
    local buckets = {}
    for _, cat_info in ipairs(player_config_schema.CATEGORIES) do
        local items = by_category[cat_info.id]
        if items ~= nil and #items > 0 then
            buckets[#buckets + 1] = {
                category = cat_info,
                items = items,
                dirty_count = dirty_by_category[cat_info.id] or 0
            }
        end
    end
    local ext_items = by_category.extensions
    if ext_items ~= nil and #ext_items > 0 then
        buckets[#buckets + 1] = {
            category = {
                id = 'extensions',
                label = 'Extensions',
                description = 'Configuration registered by Define extensions.',
                icon = 'extension',
                order = 100
            },
            items = ext_items,
            dirty_count = dirty_by_category.extensions or 0
        }
    end
    return buckets
end

---@param store   ConfigStore
---@param items   ConfigItem[]
---@param options _SettingsBuildOptions
---@return SettingsGroup[]
local function group_category_items(store, items, options)
    ---@type table<string, SettingsGroupItem[]>
    local buckets = {}
    local group_names = {}
    for _, item in ipairs(items) do
        local descriptor = config_settings_mod.resolve_descriptor(item, options)
        if buckets[descriptor.group] == nil then
            buckets[descriptor.group] = {}
            group_names[#group_names + 1] = descriptor.group
        end
        local bucket = buckets[descriptor.group]
        bucket[#bucket + 1] = { item = item, descriptor = descriptor }
    end
    for _, name in ipairs(group_names) do
        table.sort(buckets[name], function (left, right)
            if left.descriptor.order ~= right.descriptor.order then
                return left.descriptor.order < right.descriptor.order
            end
            local left_reg = store.registry:registration_index(left.item.key) or 0
            local right_reg = store.registry:registration_index(right.item.key) or 0
            if left_reg ~= right_reg then
                return left_reg < right_reg
            end
            return left.item.key < right.item.key
        end)
    end
    table.sort(group_names, function (left, right)
        local left_first = buckets[left][1]
        local right_first = buckets[right][1]
        local left_order = left_first and left_first.descriptor.order or 1000
        local right_order = right_first and right_first.descriptor.order or 1000
        if left_order ~= right_order then
            return left_order < right_order
        end
        return left < right
    end)
    ---@type SettingsGroup[]
    local result = {}
    for index, name in ipairs(group_names) do
        result[index] = { name = name, items = buckets[name] }
    end
    return result
end

-- == PlayerSettingsPanel ====================================================

---@class player._PlayerSettingsPanelOptions
---@field store?             ConfigStore
---@field initial_category?  string
---@field scale?             number
---@field on_close?          fun()
---@field key_overrides?     table<string, SettingsControlBuilder>
---@field control_overrides? table<string, SettingsControlBuilder>
---@field descriptors?       table<string, table<string, any>>
---@field ignore_item_meta?  boolean
---@field key?               any

---@class player.PlayerSettingsPanel: StatefulWidget
---@field store             ConfigStore?
---@field initial_category  string?
---@field scale             number
---@field on_close          fun()?
---@field key_overrides     table<string, SettingsControlBuilder>?
---@field control_overrides table<string, SettingsControlBuilder>?
---@field descriptors       table<string, table<string, any>>?
---@field ignore_item_meta  boolean
---@overload fun(options?: _PlayerSettingsPanelOptions): self
local PlayerSettingsPanel = std.class.new('PlayerSettingsPanel', StatefulWidget)

---@param options _PlayerSettingsPanelOptions?
function PlayerSettingsPanel:__init(options)
    options = options or {}
    self.key = options.key
    self.store = options.store
    self.initial_category = options.initial_category
    self.scale = type(options.scale) == 'number' and options.scale > 0 and options.scale or 1.0
    self.on_close = options.on_close
    self.key_overrides = options.key_overrides
    self.control_overrides = options.control_overrides
    self.descriptors = options.descriptors
    self.ignore_item_meta = options.ignore_item_meta == true
end

---@class player.PlayerSettingsPanelState: State
---@field widget              PlayerSettingsPanel
---@field active_category     string
---@field scroll_controller   ScrollController
---@field sidebar_scroll      ScrollController
---@field feedback_text       string?
---@field feedback_kind       'info' | 'success' | 'error'
---@field restart_keys        table<string, true>
---@field private _store      ConfigStore?
---@field private _config_sub ConfigSubscription?
---@overload fun(): self
local PlayerSettingsPanelState = std.class.new('PlayerSettingsPanelState', State)

function PlayerSettingsPanelState:__init()
    std.super(PlayerSettingsPanelState, self, State).__init(self)
    self.active_category = 'layout'
    self.scroll_controller = ScrollController()
    self.sidebar_scroll = ScrollController()
    self.feedback_text = nil
    self.feedback_kind = 'info'
    self.restart_keys = {}
    self._store = nil
    self._config_sub = nil
end

function PlayerSettingsPanelState:init_state()
    local widget = self.widget --[[@as PlayerSettingsPanel]]
    if type(widget.initial_category) == 'string' and widget.initial_category ~= '' then
        self.active_category = widget.initial_category
    end
end

---@param old_widget PlayerSettingsPanel
function PlayerSettingsPanelState:did_update_widget(old_widget)
    local widget = self.widget --[[@as PlayerSettingsPanel]]
    if widget.initial_category ~= nil and widget.initial_category ~= old_widget.initial_category then
        self.active_category = widget.initial_category
        self.scroll_controller:jump_to(0)
    end
end

---@return boolean
function PlayerSettingsPanelState:keep_auto_hide_visible()
    return true
end

---@param event KeyEvent?
---@return boolean
function PlayerSettingsPanelState:can_handle_key(event)
    if event == nil then
        return true
    end
    local key = type(event) == 'string' and event or event.key
    return key == 'ESC' or key == 'ESCAPE' or key == 'escape'
end

---@param event KeyEvent | string
---@return boolean
function PlayerSettingsPanelState:handle_key(event)
    local key = type(event) == 'string' and event or event and event.key
    local event_type = type(event) == 'table' and event.type or 'press'
    if (key == 'ESC' or key == 'ESCAPE' or key == 'escape') and (event_type == 'down' or event_type == 'press') then
        local context = self.context
        if context ~= nil then
            local nav_scope = context:get_inherited_widget_of_exact_type(NavigatorScopeClass) --[[@as NavigatorScope?]]
            if nav_scope ~= nil and nav_scope.state:can_pop() then
                return nav_scope.state:maybe_pop()
            end
            self:request_close(context)
            return true
        end
    end
    return false
end

function PlayerSettingsPanelState:_unsubscribe()
    local sub = self._config_sub
    if sub ~= nil then
        sub:dispose()
        self._config_sub = nil
    end
    self._store = nil
end

---@param store ConfigStore?
function PlayerSettingsPanelState:_sync_store(store)
    if store == self._store then
        return
    end
    self:_unsubscribe()
    self._store = store
    if store ~= nil then
        self._config_sub = store:on_any(function (event)
            local item = store.registry:get(event.key)
            if item ~= nil and event.effective_changed then
                local meta = item:get_meta()
                if meta ~= nil and meta.restart_required == true then
                    self.restart_keys[event.key] = true
                end
            end
            if self:is_mounted() then
                self:set_state()
            end
        end, { only_effective = false })
    end
end

function PlayerSettingsPanelState:dispose()
    self:_unsubscribe()
    self.scroll_controller:dispose()
    self.sidebar_scroll:dispose()
end

---@param text string
---@param kind 'info' | 'success' | 'error'
function PlayerSettingsPanelState:_set_feedback(text, kind)
    self:set_state(function ()
        self.feedback_text = text
        self.feedback_kind = kind
    end)
end

---@param category_id string
function PlayerSettingsPanelState:select_category(category_id)
    if self.active_category == category_id then
        return
    end
    self:set_state(function ()
        self.active_category = category_id
    end)
    self.scroll_controller:jump_to(0)
end

---@param context BuildContext
function PlayerSettingsPanelState:request_close(context)
    local widget = self.widget --[[@as PlayerSettingsPanel]]
    local store = self._store
    local close_cb = widget.on_close
    if store == nil or not store:is_dirty() then
        if close_cb then
            close_cb()
        end
        return
    end
    local has_nav = context ~= nil and context:get_inherited_widget_of_exact_type(NavigatorScopeClass) ~= nil
    if not has_nav then
        if close_cb then
            close_cb()
        end
        return
    end
    local dirty_count = #store:dirty_keys()
    show_dialog(context, {
        key = 'player-settings-unsaved-dialog',
        name = 'player-settings-unsaved',
        builder = function (dialog_context)
            local nav = Navigator.of(dialog_context)
            return AlertDialog({
                title = 'Unsaved Changes',
                content = format('You have %d unsaved change(s). Save them before closing?', dirty_count),
                actions = {
                    TextButton({
                        key = 'player-settings-confirm-cancel',
                        label = 'Cancel',
                        on_click = function ()
                            nav:pop('cancel')
                        end
                    }),
                    OutlinedButton({
                        key = 'player-settings-confirm-discard',
                        label = 'Discard & Close',
                        on_click = function ()
                            nav:pop('discard')
                        end
                    }),
                    FilledButton({
                        key = 'player-settings-confirm-save',
                        label = 'Save & Close',
                        on_click = function ()
                            nav:pop('save')
                        end
                    })
                }
            })
        end,
        on_result = function (choice)
            if choice == 'discard' then
                store:discard_unsaved({ actor = 'user_ui', source = 'reset', clear_transient = true })
                if close_cb then
                    close_cb()
                end
            elseif choice == 'save' then
                local ok, err = store:save()
                if ok then
                    if close_cb then
                        close_cb()
                    end
                elseif self:is_mounted() then
                    self:_set_feedback('Save failed: ' .. tostring(err), 'error')
                end
            end
        end
    })
end

---@param context BuildContext
---@param store   ConfigStore
function PlayerSettingsPanelState:_confirm_reset_all(context, store)
    local has_nav = context ~= nil and context:get_inherited_widget_of_exact_type(NavigatorScopeClass) ~= nil
    if not has_nav then
        local count = store:reset_all({ actor = 'user_ui', source = 'reset' })
        self:_set_feedback(format('Reset %d setting(s) to defaults', count), 'info')
        return
    end
    show_dialog(context, {
        key = 'player-settings-reset-all-dialog',
        name = 'player-settings-reset-all',
        builder = function (dialog_context)
            local nav = Navigator.of(dialog_context)
            return AlertDialog({
                title = 'Reset All Settings',
                content = 'Restore all writable settings to their defaults? Click Save & Apply afterwards to persist.',
                actions = {
                    TextButton({
                        key = 'player-settings-reset-cancel',
                        label = 'Cancel',
                        on_click = function ()
                            nav:pop(false)
                        end
                    }),
                    FilledButton({
                        key = 'player-settings-reset-confirm',
                        label = 'Reset All',
                        on_click = function ()
                            nav:pop(true)
                        end
                    })
                }
            })
        end,
        on_result = function (confirmed)
            if confirmed == true and self:is_mounted() then
                local count = store:reset_all({ actor = 'user_ui', source = 'reset' })
                self:_set_feedback(format('Reset %d setting(s) to defaults', count), 'info')
            end
        end
    })
end

---@param store  ConfigStore
---@param bucket player._CategoryItemsBucket
function PlayerSettingsPanelState:_reset_category(store, bucket)
    local count = 0
    store:batch(function ()
        for _, item in ipairs(bucket.items) do
            local ok = store:reset(item.key, { actor = 'user_ui', source = 'reset' })
            if ok then
                count = count + 1
            end
        end
    end)
    self:_set_feedback(format('Reset %s (%d item(s)) to defaults', bucket.category.label, count), 'info')
end

---@param context BuildContext
---@return Widget?
function PlayerSettingsPanelState:build(context)
    local widget = self.widget --[[@as PlayerSettingsPanel]]
    local store = widget.store or ConfigScope.maybe_of(context)
    self:_sync_store(store)
    if store == nil then
        return SizedBox.shrink()
    end

    local merged_controls = {
        color_swatches = build_color_swatches_control,
        accent_swatches = build_color_swatches_control
    }
    if type(widget.control_overrides) == 'table' then
        for name, builder in pairs(widget.control_overrides) do
            merged_controls[name] = builder
        end
    end
    ---@type _SettingsBuildOptions
    local build_options = {
        actor = 'user_ui',
        source = 'user_ui',
        ignore_item_meta = widget.ignore_item_meta,
        descriptors = widget.descriptors,
        key_overrides = widget.key_overrides,
        control_overrides = merged_controls,
        on_error = function (_, err)
            if self:is_mounted() then
                self:_set_feedback(err, 'error')
            end
        end
    }

    local buckets = collect_categories(store, build_options)
    ---@type player._CategoryItemsBucket?
    local active_bucket = nil
    for _, bucket in ipairs(buckets) do
        if bucket.category.id == self.active_category then
            active_bucket = bucket
            break
        end
    end
    if active_bucket == nil then
        active_bucket = buckets[1]
        if active_bucket ~= nil then
            self.active_category = active_bucket.category.id
        end
    end

    local display_scope = DisplayScope.maybe_of(context)
    local avail_w = display_scope and display_scope.snapshot.width > 0 and display_scope.snapshot.width or 960
    local avail_h = display_scope and display_scope.snapshot.height > 0 and display_scope.snapshot.height or 640
    local logical_w = avail_w / widget.scale
    local logical_h = avail_h / widget.scale
    local panel_w = math.min(logical_w, math.max(320, math.min(860, logical_w - 40)))
    local panel_h = math.min(logical_h, math.max(260, math.min(580, logical_h - 40)))
    local sidebar_w = panel_w < 640 and 136 or 184

    local dirty_keys = store:dirty_keys()
    local dirty_count = #dirty_keys
    local has_restart = next(self.restart_keys) ~= nil

    local header_left = {
        Icon('settings', { size = 20, color = ACCENT_COLOR }),
        Text('elxosc Settings', {
            style = TextStyle({ font_size = 16, bold = true, color = TEXT_PRIMARY })
        })
    }
    if dirty_count > 0 then
        header_left[#header_left + 1] = pill_tag(format('%d unsaved', dirty_count), Color.rgba(0x1D96F5CC))
    end
    if has_restart then
        header_left[#header_left + 1] = pill_tag('Restart required', Color.rgba(0xD97706CC))
    end

    local header = Container({
        padding = EdgeInsets.symmetric(16, 10),
        child = Row({
            cross_alignment = 'center',
            spacing = 10,
            children = {
                Expanded(Row({
                        main_axis_size = 'min',
                        cross_alignment = 'center',
                        spacing = 10,
                        children = header_left
                    })),
                IconButton({
                    key = 'player-settings-close',
                    icon = Icon('close', { size = 18, color = TEXT_PRIMARY }),
                    on_click = function ()
                        self:request_close(context)
                    end
                })
            }
        })
    })

    local sidebar_items = {}
    for _, bucket in ipairs(buckets) do
        local cat = bucket.category
        local selected = active_bucket ~= nil and cat.id == active_bucket.category.id
        local row_children = {
            Icon(cat.icon, { size = 17, color = selected and ACCENT_COLOR or TEXT_MUTED }),
            Expanded(Text(cat.label, {
                    max_lines = 1,
                    overflow = 'ellipsis',
                    style = TextStyle({
                        font_size = 13,
                        bold = selected,
                        color = selected and TEXT_PRIMARY or TEXT_MUTED
                    })
                }))
        }
        if bucket.dirty_count > 0 then
            row_children[#row_children + 1] = Badge({ count = bucket.dirty_count })
        end
        sidebar_items[#sidebar_items + 1] = GestureDetector(Container({
            key = 'player-settings-cat-' .. cat.id,
            padding = EdgeInsets.symmetric(12, 9),
            color = selected and ACCENT_TINT or Color.rgba(0x00000000),
            radius = 6,
            border_color = selected and Color.rgba(0x4FC3F788) or nil,
            border_width = selected and 1 or 0,
            child = Row({
                cross_alignment = 'center',
                spacing = 8,
                children = row_children
            })
        }), {
            on_click = function ()
                self:select_category(cat.id)
            end
        })
    end

    local sidebar = Container({
        width = sidebar_w,
        color = SIDEBAR_BG,
        child = SingleChildScrollView({
            controller = self.sidebar_scroll,
            padding = EdgeInsets.all(10),
            child = Column({
                main_axis_size = 'min',
                cross_alignment = 'stretch',
                spacing = 4,
                children = sidebar_items
            })
        })
    })

    local section_cards = {}
    if active_bucket ~= nil then
        local groups = group_category_items(store, active_bucket.items, build_options)
        for _, group in ipairs(groups) do
            local rows = {}
            for _, entry in ipairs(group.items) do
                rows[#rows + 1] = config_settings_mod.build_setting_row(entry.item, store, build_options)
            end
            section_cards[#section_cards + 1] = Card({
                key = 'player-settings-group-' .. group.name,
                color = CARD_BG,
                border_color = CARD_BORDER,
                border_width = 1,
                border_radius = 8,
                padding = EdgeInsets.all(14),
                child = Column({
                    main_axis_size = 'min',
                    cross_alignment = 'stretch',
                    spacing = 10,
                    children = {
                        Text(group.name, {
                            style = TextStyle({ font_size = 13, bold = true, color = ACCENT_COLOR })
                        }),
                        Divider({ height = 2, thickness = 1 }),
                        Column({
                            main_axis_size = 'min',
                            cross_alignment = 'stretch',
                            spacing = 8,
                            children = rows
                        })
                    }
                })
            })
        end
    end

    local category_header = active_bucket ~= nil
        and Container({
            padding = EdgeInsets.symmetric(16, 10),
            child = Row({
                cross_alignment = 'center',
                spacing = 10,
                children = {
                    Expanded(Column({
                            main_axis_size = 'min',
                            cross_alignment = 'start',
                            spacing = 2,
                            children = {
                                Text(active_bucket.category.label, {
                                    style = TextStyle({ font_size = 15, bold = true, color = TEXT_PRIMARY })
                                }),
                                Text(active_bucket.category.description, {
                                    max_lines = 1,
                                    overflow = 'ellipsis',
                                    style = TextStyle({ font_size = 11, color = TEXT_MUTED })
                                })
                            }
                        })),
                    OutlinedButton({
                        key = 'player-settings-reset-category',
                        label = 'Reset Category',
                        on_click = function ()
                            self:_reset_category(store, active_bucket)
                        end
                    })
                }
            })
        }) or SizedBox.shrink()

    local content_pane = Expanded(Column({
            cross_alignment = 'stretch',
            children = {
                category_header,
                Divider({ height = 1, thickness = 1 }),
                Expanded(Scrollbar({
                        controller = self.scroll_controller,
                        thumb_visibility = true,
                        child = SingleChildScrollView({
                            key = 'player-settings-scroll',
                            controller = self.scroll_controller,
                            padding = EdgeInsets.all(14),
                            child = Column({
                                main_axis_size = 'min',
                                cross_alignment = 'stretch',
                                spacing = 12,
                                children = section_cards
                            })
                        })
                    }))
            }
        }))

    local status_color = TEXT_MUTED
    if self.feedback_kind == 'error' then
        status_color = ERROR_COLOR
    elseif self.feedback_kind == 'success' then
        status_color = SUCCESS_COLOR
    elseif has_restart then
        status_color = WARN_COLOR
    end
    local status_message = self.feedback_text
        or (has_restart and 'Some modified options take effect after restarting mpv.'
            or 'Changes preview live; Save & Apply writes to disk.')

    local footer = Container({
        padding = EdgeInsets.symmetric(16, 10),
        child = Row({
            cross_alignment = 'center',
            spacing = 12,
            children = {
                Expanded(Text(status_message, {
                        max_lines = 1,
                        overflow = 'ellipsis',
                        style = TextStyle({ font_size = 12, color = status_color })
                    })),
                OverflowBar({
                    spacing = 8,
                    overflow_spacing = 8,
                    children = {
                        TextButton({
                            key = 'player-settings-reset-all',
                            label = 'Reset All',
                            on_click = function ()
                                self:_confirm_reset_all(context, store)
                            end
                        }),
                        OutlinedButton({
                            key = 'player-settings-discard',
                            label = 'Discard',
                            enabled = dirty_count > 0,
                            on_click = function ()
                                local restored = store:discard_unsaved({
                                    actor = 'user_ui',
                                    source = 'reset',
                                    clear_transient = true
                                })
                                self:_set_feedback(format('Discarded %d unsaved change(s)', restored), 'info')
                            end
                        }),
                        FilledButton({
                            key = 'player-settings-save',
                            label = 'Save & Apply',
                            enabled = dirty_count > 0,
                            on_click = function ()
                                local ok, err = store:save()
                                if ok then
                                    self:_set_feedback('Saved settings to disk', 'success')
                                else
                                    self:_set_feedback('Save failed: ' .. tostring(err), 'error')
                                end
                            end
                        })
                    }
                })
            }
        })
    })

    local panel_card = GestureDetector(Container({
        key = 'player-settings-panel',
        width = panel_w,
        height = panel_h,
        color = PANEL_BG,
        radius = 10,
        border_color = PANEL_BORDER,
        border_width = 1,
        child = Column({
            cross_alignment = 'stretch',
            children = {
                header,
                Divider({ height = 1, thickness = 1 }),
                Expanded(Row({
                        cross_alignment = 'stretch',
                        children = {
                            sidebar,
                            VerticalDivider({ width = 1, thickness = 1 }),
                            content_pane
                        }
                    })),
                Divider({ height = 1, thickness = 1 }),
                footer
            }
        })
    }), {
        on_down = function ()
        end,
        on_up = function ()
        end
    })

    return GestureDetector(Container({
        key = 'player-settings-backdrop',
        color = BACKDROP_COLOR,
        alignment = Offset(0.5, 0.5),
        padding = EdgeInsets.all(20),
        child = panel_card
    }), {
        on_click = function ()
            self:request_close(context)
        end
    })
end

---@return PlayerSettingsPanelState
function PlayerSettingsPanel:create_state()
    return PlayerSettingsPanelState()
end

-- == PlayerSettingsOverlay ==================================================

---@class player._PlayerSettingsOverlayOptions
---@field controller PlayerSettingsController
---@field store?     ConfigStore
---@field key?       any

---@class player.PlayerSettingsOverlay: StatefulWidget
---@field controller PlayerSettingsController
---@field store      ConfigStore?
---@overload fun(options: _PlayerSettingsOverlayOptions): self
local PlayerSettingsOverlay = std.class.new('PlayerSettingsOverlay', StatefulWidget)

---@param options _PlayerSettingsOverlayOptions
function PlayerSettingsOverlay:__init(options)
    if type(options) ~= 'table' or not std.isinstance(options.controller, PlayerSettingsController) then
        raise(std.TypeError('PlayerSettingsOverlay expects a PlayerSettingsController'))
    end
    self.key = options.key
    self.controller = options.controller
    self.store = options.store
end

---@class player.PlayerSettingsOverlayState: State
---@field widget              PlayerSettingsOverlay
---@field opened              boolean
---@field active_category     string?
---@field private _remove_sub (fun(): boolean)?
---@overload fun(): self
local PlayerSettingsOverlayState = std.class.new('PlayerSettingsOverlayState', State)

function PlayerSettingsOverlayState:__init()
    std.super(PlayerSettingsOverlayState, self, State).__init(self)
    self.opened = false
    self.active_category = nil
    self._remove_sub = nil
end

---@param controller PlayerSettingsController
function PlayerSettingsOverlayState:_attach(controller)
    self.opened = controller:is_open()
    self.active_category = controller.active_category
    self._remove_sub = controller:add_listener(function (opened, category)
        if self:is_mounted() then
            self:set_state(function ()
                self.opened = opened
                self.active_category = category
            end)
        end
    end)
end

function PlayerSettingsOverlayState:init_state()
    local widget = self.widget --[[@as PlayerSettingsOverlay]]
    self:_attach(widget.controller)
end

---@param old_widget PlayerSettingsOverlay
function PlayerSettingsOverlayState:did_update_widget(old_widget)
    local widget = self.widget --[[@as PlayerSettingsOverlay]]
    if old_widget.controller ~= widget.controller then
        if self._remove_sub ~= nil then
            self._remove_sub()
            self._remove_sub = nil
        end
        self:_attach(widget.controller)
    end
end

function PlayerSettingsOverlayState:dispose()
    if self._remove_sub ~= nil then
        self._remove_sub()
        self._remove_sub = nil
    end
end

---@return boolean
function PlayerSettingsOverlayState:keep_auto_hide_visible()
    return self.opened
end

---@return Widget?
function PlayerSettingsOverlayState:build(context)
    local widget = self.widget --[[@as PlayerSettingsOverlay]]
    if not self.opened then
        return SizedBox.shrink()
    end
    local display_scope = DisplayScope.maybe_of(context)
    local avail_h = display_scope and display_scope.snapshot.height > 0 and display_scope.snapshot.height or 640
    local panel_scale = avail_h >= 900 and 1.25 or (avail_h >= 680 and 1.1 or 1.0)
    local nav = Navigator({
        key = 'player-settings-navigator',
        pages = {
            Page({
                key = 'player-settings-root-page',
                name = 'player-settings',
                builder = function ()
                    return PlayerSettingsPanel({
                        key = 'player-settings-panel-root',
                        store = widget.store,
                        initial_category = self.active_category,
                        scale = panel_scale,
                        on_close = function ()
                            widget.controller:close()
                        end
                    })
                end
            })
        }
    })
    if panel_scale ~= 1.0 then
        return LayoutScaleBox(nav, {
            scale = Size(panel_scale, panel_scale),
            alignment = Offset(0.5, 0.5),
            clip = true
        })
    end
    return nav
end

---@return PlayerSettingsOverlayState
function PlayerSettingsOverlay:create_state()
    return PlayerSettingsOverlayState()
end

M.PlayerSettingsController = PlayerSettingsController
M.PlayerSettingsScope = PlayerSettingsScope
M.PlayerSettingsPanel = PlayerSettingsPanel
M.PlayerSettingsPanelState = PlayerSettingsPanelState
M.PlayerSettingsOverlay = PlayerSettingsOverlay
M.PlayerSettingsOverlayState = PlayerSettingsOverlayState

return M
