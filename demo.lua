-- elxosc demo widget used by the entry point and real-host smoke tests.

---@namespace elxosc
---@using elxosc

local mp = require 'mp'

local std = require 'elxlibs.std'

local anchor_mod = require 'src.foundation.anchor'
local color = require 'src.foundation.color'
local geometry = require 'src.foundation.geometry'
local text_paint_mod = require 'src.painting.text_paint'
local text_style = require 'src.text.text_style'
local basic_widgets = require 'material'
local layout_widgets = require 'widgets'
local icon_mod = require 'src.widgets.icon'
local state_mod = require 'src.widgets.state'
local widget_mod = require 'src.widgets.framework'
local player_context = require 'player.src.context'
local extension_controls_mod = require 'player.src.extension_controls'
local config_mod = require 'config'
local config_scope_mod = require 'config.src.scope'
local config_settings_mod = require 'config.src.settings'
local tween_mod = require 'src.animation.tween'
local navigation_mod = require 'src.widgets.navigation'

local tostring = tostring
local string = string
local math = math
local Color = color.Color
local Anchor = anchor_mod.Anchor
local Offset = geometry.Offset
local Size = geometry.Size
local EdgeInsets = geometry.EdgeInsets
local TextPaint = text_paint_mod.TextPaint
local TextStyle = text_style.TextStyle
local Align = text_style.Align
local State = state_mod.State
local StatefulWidget = widget_mod.StatefulWidget
local PlayerProvider = player_context.PlayerProvider
local ConfigStore = config_mod.ConfigStore
local MemoryBackend = config_mod.MemoryBackend
local ConfigScope = config_scope_mod.ConfigScope
local ConfigWatch = config_scope_mod.ConfigWatch
local Tween = tween_mod.Tween
local Column = layout_widgets.Column
local Row = layout_widgets.Row
local Container = layout_widgets.Container
local OffsetBox = layout_widgets.OffsetBox
local FittedBox = layout_widgets.FittedBox
local TransformBox = layout_widgets.TransformBox
local LayoutScaleBox = layout_widgets.LayoutScaleBox
local SizedBox = layout_widgets.SizedBox
local Stack = layout_widgets.Stack
local Positioned = layout_widgets.Positioned
local ElevatedButton = basic_widgets.ElevatedButton
local FilledButton = basic_widgets.FilledButton
local OutlinedButton = basic_widgets.OutlinedButton
local TextButton = basic_widgets.TextButton
local IconButton = basic_widgets.IconButton
local Theme = basic_widgets.Theme
local ThemeData = basic_widgets.ThemeData
local Divider = basic_widgets.Divider
local VerticalDivider = basic_widgets.VerticalDivider
local Card = basic_widgets.Card
local Badge = basic_widgets.Badge
local Checkbox = basic_widgets.Checkbox
local Switch = basic_widgets.Switch
local ListTile = basic_widgets.ListTile
local CheckboxListTile = basic_widgets.CheckboxListTile
local SwitchListTile = basic_widgets.SwitchListTile
local Slider = basic_widgets.Slider
local TextField = basic_widgets.TextField
local Dropdown = basic_widgets.Dropdown
local SegmentedButton = basic_widgets.SegmentedButton
local Scrollbar = basic_widgets.Scrollbar
local AlertDialog = basic_widgets.AlertDialog
local show_dialog = basic_widgets.show_dialog
local OverflowBar = layout_widgets.OverflowBar
local Popover = layout_widgets.Popover
local Collapsible = layout_widgets.Collapsible
local ScrollController = layout_widgets.ScrollController
local SingleChildScrollView = layout_widgets.SingleChildScrollView
local ListView = layout_widgets.ListView
local Icon = icon_mod.Icon
local Text = basic_widgets.Text
local GestureDetector = basic_widgets.GestureDetector
local Page = navigation_mod.Page
local PopupPage = navigation_mod.PopupPage
local Navigator = navigation_mod.Navigator

---@class mod.demo
local M = {}

---@param children Widget[]
---@return Widget
local function navigation_card(children)
    -- Only the card consumes interior clicks; the surrounding area belongs to
    -- PopupRoute's barrier. Passive labels must not dismiss the popup.
    return GestureDetector(Container({
        key = 'demo-navigation-card',
        width = 440,
        padding = EdgeInsets.all(20),
        color = Color.rgba(0x182536FF),
        radius = 8,
        child = Column({
            main_axis_size = 'min',
            spacing = 14,
            children = children
        })
    }), {
        on_down = function ()
        end,
        on_up = function ()
        end
    })
end

---@class StandardControlsShowcase: StatefulWidget
---@field on_back fun()
---@overload fun(options: { on_back: fun(), key?: any }): self
local StandardControlsShowcase = std.class.new('StandardControlsShowcase', StatefulWidget)

---@param options { on_back: fun(), key?: any }
function StandardControlsShowcase:__init(options)
    self.key = options.key
    self.on_back = options.on_back
end

---@class StandardControlsShowcaseState: State
---@field widget         StandardControlsShowcase
---@field warm_theme     boolean
---@field checked        boolean
---@field tristate_value boolean?
---@field switch_on      boolean
---@field tile_checked   boolean
---@field tile_switch    boolean
---@field tile_commits   integer
---@field badge_count    integer
---@field narrow_bar     boolean
---@field dialog_result  string
---@field slider_value   number
---@field input_text     string
---@field dropdown_value string
---@field segment_value  string
---@field details_open   boolean
---@overload fun(): self
local StandardControlsShowcaseState = std.class.new('StandardControlsShowcaseState', State)

function StandardControlsShowcaseState:__init()
    std.super(StandardControlsShowcaseState, self, State).__init(self)
    self.warm_theme = false
    self.checked = true
    self.tristate_value = nil
    self.switch_on = true
    self.tile_checked = false
    self.tile_switch = true
    self.tile_commits = 0
    self.badge_count = 3
    self.narrow_bar = false
    self.dialog_result = 'none'
    self.slider_value = 65
    self.input_text = 'elxosc'
    self.dropdown_value = 'balanced'
    self.segment_value = 'hover'
    self.details_open = false
end

---@return StandardControlsShowcaseState
function StandardControlsShowcase:create_state()
    return StandardControlsShowcaseState()
end

---@param context BuildContext
---@return Widget
function StandardControlsShowcaseState:build(context)
    local showcase_theme = self.warm_theme
        and ThemeData({
            surface_color = Color.rgba255(44, 34, 28, 242),
            accent_color = Color.rgba255(245, 168, 72),
            card_theme = { border_color = Color.rgba255(245, 168, 72, 90), border_radius = 10 },
            divider_theme = { color = Color.rgba255(245, 168, 72, 70) },
            dialog_theme = { background_color = Color.rgba255(46, 36, 30, 250), border_radius = 12 }
        })
        or ThemeData({
            surface_color = Color.rgba255(28, 36, 48, 242),
            accent_color = Color.rgba255(104, 160, 255)
        })
    local tristate_label = self.tristate_value == nil and 'mixed' or tostring(self.tristate_value)
    local bar_width = self.narrow_bar and 180 or 440

    return Theme({
        data = showcase_theme,
        child = Container({
            alignment = Offset(0.5, 0.5),
            padding = EdgeInsets.all(16),
            color = Color.rgba(0x0D141EE8),
            child = SizedBox({
                width = 520,
                child = Card({
                    padding = EdgeInsets.all(16),
                    child = Column({
                        main_axis_size = 'min',
                        cross_alignment = 'stretch',
                        spacing = 8,
                        children = {
                            Row({
                                main_alignment = 'space_between',
                                cross_alignment = 'center',
                                children = {
                                    Row({
                                        main_axis_size = 'min',
                                        spacing = 10,
                                        cross_alignment = 'center',
                                        children = {
                                            Text(
                                                'Standard Controls',
                                                { style = TextStyle({ font_size = 20, bold = true }) }
                                            ),
                                            Badge({ count = self.badge_count })
                                        }
                                    }),
                                    OutlinedButton({
                                        key = 'demo-controls-back',
                                        label = 'Back',
                                        on_click = function ()
                                            self.widget.on_back()
                                        end
                                    })
                                }
                            }),
                            Divider({ height = 8 }),
                            Row({
                                main_axis_size = 'min',
                                spacing = 10,
                                cross_alignment = 'center',
                                children = {
                                    FilledButton({
                                        label = 'Badge +1',
                                        on_click = function ()
                                            self:set_state(function ()
                                                self.badge_count = self.badge_count + 1
                                            end)
                                        end
                                    }),
                                    FilledButton.tonal({
                                        label = 'Reset Badge',
                                        on_click = function ()
                                            self:set_state(function ()
                                                self.badge_count = 0
                                            end)
                                        end
                                    }),
                                    SizedBox({
                                        width = 12,
                                        height = 24,
                                        child = VerticalDivider({ width = 12, thickness = 1 })
                                    }),
                                    Badge({
                                        is_label_visible = self.badge_count > 0,
                                        child = Icon('notifications', { size = 22 })
                                    }),
                                    Badge({ count = 120 })
                                }
                            }),
                            Divider({ height = 8 }),
                            Row({
                                main_axis_size = 'min',
                                spacing = 12,
                                cross_alignment = 'center',
                                children = {
                                    Checkbox({
                                        value = self.checked,
                                        on_changed = function (value)
                                            self:set_state(function ()
                                                self.checked = value == true
                                            end)
                                        end
                                    }),
                                    Text('Bool', { style = TextStyle({ font_size = 13 }) }),
                                    Checkbox({
                                        value = self.tristate_value,
                                        tristate = true,
                                        on_changed = function (value)
                                            self:set_state(function ()
                                                self.tristate_value = value
                                            end)
                                        end
                                    }),
                                    Text('Tri: ' .. tristate_label, { style = TextStyle({ font_size = 13 }) }),
                                    Checkbox({ value = true, on_changed = nil }),
                                    SizedBox({
                                        width = 10,
                                        height = 22,
                                        child = VerticalDivider({ width = 10, thickness = 1 })
                                    }),
                                    Switch({
                                        value = self.switch_on,
                                        on_changed = function (value)
                                            self:set_state(function ()
                                                self.switch_on = value
                                            end)
                                        end
                                    }),
                                    Switch({ value = false, on_changed = nil })
                                }
                            }),
                            Divider({ height = 8 }),
                            ListTile({
                                dense = true,
                                leading = Icon('tune', { size = 18 }),
                                title = 'ListTile with long title that clips cleanly with ellipsis in narrow space',
                                subtitle = string.format(
                                    'Tile commits: %d | Dialog: %s', self.tile_commits, self.dialog_result
                                ),
                                trailing = Badge({ label = self.warm_theme and 'WARM' or 'COOL' })
                            }),
                            SwitchListTile({
                                dense = true,
                                title = 'Warm Amber Theme (live ThemeData swap)',
                                value = self.warm_theme,
                                on_changed = function (value)
                                    self:set_state(function ()
                                        self.warm_theme = value
                                        self.tile_commits = self.tile_commits + 1
                                    end)
                                end
                            }),
                            CheckboxListTile({
                                dense = true,
                                title = 'CheckboxListTile (single commit on row or box)',
                                value = self.tile_checked,
                                on_changed = function (value)
                                    self:set_state(function ()
                                        self.tile_checked = value == true
                                        self.tile_commits = self.tile_commits + 1
                                    end)
                                end
                            }),
                            Divider({ height = 8 }),
                            SizedBox({
                                width = bar_width,
                                child = OverflowBar({
                                    spacing = 8,
                                    overflow_spacing = 6,
                                    alignment = 'end',
                                    overflow_alignment = 'end',
                                    children = {
                                        OutlinedButton({
                                            label = self.narrow_bar and 'Bar: Narrow (Vertical)'
                                                or 'Bar: Wide (Horizontal)',
                                            on_click = function ()
                                                self:set_state(function ()
                                                    self.narrow_bar = not self.narrow_bar
                                                end)
                                            end
                                        }),
                                        FilledButton({
                                            label = 'Open AlertDialog',
                                            on_click = function ()
                                                show_dialog(context, {
                                                    key = 'demo-standard-dialog',
                                                    name = 'standard-dialog',
                                                    on_result = function (result)
                                                        if self:is_mounted() then
                                                            self:set_state(function ()
                                                                self.dialog_result = result == nil and 'dismissed'
                                                                    or tostring(result)
                                                            end)
                                                        end
                                                    end,
                                                    builder = function (dialog_context)
                                                        local nav = Navigator.of(dialog_context)
                                                        return AlertDialog({
                                                            title = 'Standard AlertDialog',
                                                            content = 'Uses Dialog + OverflowBar + PopupPage. Press ESC, click barrier, or pick an action.',
                                                            actions = {
                                                                TextButton({
                                                                    label = 'Cancel',
                                                                    on_click = function ()
                                                                        nav:pop('cancelled')
                                                                    end
                                                                }),
                                                                FilledButton({
                                                                    label = 'Confirm',
                                                                    on_click = function ()
                                                                        nav:pop('confirmed')
                                                                    end
                                                                })
                                                            }
                                                        })
                                                    end
                                                })
                                            end
                                        })
                                    }
                                })
                            }),
                            Divider({ height = 8 }),
                            Row({
                                main_axis_size = 'min',
                                spacing = 10,
                                cross_alignment = 'center',
                                children = {
                                    TextField({
                                        key = 'demo-controls-textfield',
                                        value = self.input_text,
                                        width = 160,
                                        height = 28,
                                        placeholder = 'Type here...',
                                        on_changed = function (text)
                                            self:set_state(function ()
                                                self.input_text = text
                                            end)
                                        end
                                    }),
                                    Dropdown({
                                        key = 'demo-controls-dropdown',
                                        value = self.dropdown_value,
                                        width = 150,
                                        items = {
                                            { value = 'fast', label = 'Fast', description = 'Lowest latency' },
                                            { value = 'balanced', label = 'Balanced', description = 'Default quality' },
                                            { value = 'high', label = 'High', description = 'Best quality' }
                                        },
                                        on_changed = function (selected)
                                            self:set_state(function ()
                                                self.dropdown_value = selected
                                            end)
                                        end
                                    }),
                                    Popover({
                                        key = 'demo-controls-popover',
                                        trigger = 'hover_and_click',
                                        open_delay = 0.08,
                                        close_delay = 0.12,
                                        preferred_direction = 'top',
                                        child = OutlinedButton({ label = 'Popover' }),
                                        content_builder = function ()
                                            return Container({
                                                padding = EdgeInsets.symmetric(10, 6),
                                                color = Color.rgba(0x162234F2),
                                                border_color = Color.rgba(0x6BA6FF88),
                                                border_width = 1,
                                                radius = 6,
                                                child = Text(
                                                    'Input: ' .. self.input_text .. ' | Mode: ' .. self.dropdown_value,
                                                    { style = TextStyle({ font_size = 12 }) }
                                                )
                                            })
                                        end
                                    })
                                }
                            }),
                            Row({
                                main_axis_size = 'min',
                                spacing = 10,
                                cross_alignment = 'center',
                                children = {
                                    SegmentedButton({
                                        key = 'demo-controls-segmented',
                                        value = self.segment_value,
                                        segments = {
                                            { value = 'hover', label = 'Hover' },
                                            { value = 'click', label = 'Click' },
                                            { value = 'both', label = 'Both' }
                                        },
                                        on_changed = function (selected)
                                            self:set_state(function ()
                                                self.segment_value = selected
                                            end)
                                        end
                                    }),
                                    SizedBox({
                                        width = 180,
                                        child = Slider({
                                            key = 'demo-controls-slider',
                                            value = self.slider_value,
                                            min = 0,
                                            max = 100,
                                            show_hover_indicator = true,
                                            show_hover_value = true,
                                            value_formatter = function (val)
                                                return string.format('%d%%', math.floor(val + 0.5))
                                            end,
                                            on_changed = function (val)
                                                self:set_state(function ()
                                                    self.slider_value = val
                                                end)
                                            end
                                        })
                                    })
                                }
                            }),
                            OutlinedButton({
                                key = 'demo-controls-collapsible-toggle',
                                label = self.details_open and 'Hide Collapsible Details' or 'Show Collapsible Details',
                                on_click = function ()
                                    self:set_state(function ()
                                        self.details_open = not self.details_open
                                    end)
                                end
                            }),
                            Collapsible({
                                key = 'demo-controls-collapsible',
                                expanded = self.details_open,
                                child = Container({
                                    padding = EdgeInsets.all(10),
                                    color = Color.rgba(0x18263ACC),
                                    radius = 6,
                                    child = Text(
                                        'Generic Collapsible container with clipped height reveal & zero-idle ticker.',
                                        { style = TextStyle({ font_size = 12, color = Color.rgba(0xB8CBE0FF) }) }
                                    )
                                })
                            })
                        }
                    })
                })
            })
        })
    })
end

---@param store config.ConfigStore
local function register_demo_config_items(store)
    if store:has('ext.elxosc-demo.accent_color') then
        return
    end
    store.registry:register_many({
        {
            key = 'ext.elxosc-demo.accent_color',
            type = 'color',
            default = '#2196F3',
            owner = 'ext:elxosc-demo',
            access = 'public',
            meta = {
                label = 'Accent Color',
                description = 'Manual control override inside unified settings row shell',
                group = 'Demo Extension',
                order = 1,
                control = 'accent_swatches',
                presets = { '#2196F3', '#4CAF50', '#FF9800', '#E91E63' }
            }
        },
        {
            key = 'ext.elxosc-demo.preview_scale',
            type = 'number',
            default = 1.0,
            min = 0.5,
            max = 2.0,
            step = 0.25,
            owner = 'ext:elxosc-demo',
            access = 'owner',
            meta = {
                label = 'Preview Scale',
                description = 'Supports transient live preview without marking dirty',
                group = 'Demo Extension',
                order = 2,
                unit = 'x'
            }
        },
        {
            key = 'ext.elxosc-demo.layout_mode',
            type = 'enum',
            choices = { 'compact', 'comfortable', 'spacious' },
            default = 'comfortable',
            owner = 'ext:elxosc-demo',
            access = 'public',
            meta = {
                label = 'Layout Mode',
                description = 'Enum control opening standard AlertDialog picker',
                group = 'Demo Extension',
                order = 3,
                restart_required = true
            }
        },
        {
            key = 'ext.elxosc-demo.show_badge',
            type = 'boolean',
            default = true,
            owner = 'ext:elxosc-demo',
            access = 'public',
            meta = {
                label = 'Show Live Badge',
                description = 'Toggles targeted ConfigWatch live badge above',
                group = 'Demo Extension',
                order = 4
            }
        },
        {
            key = 'ext.elxosc-demo.readonly_build',
            type = 'string',
            default = 'foundation-v1',
            owner = 'ext:elxosc-demo',
            access = 'readonly',
            meta = {
                label = 'Build Tag',
                description = 'Readonly item: immutable at runtime',
                group = 'Demo Extension',
                order = 5
            }
        }
    })
end

---@class _ConfigShowcaseOptions
---@field on_back fun()?
---@field key     any?

---@class ConfigShowcase: StatefulWidget
---@field on_back fun()?
---@overload fun(options?: _ConfigShowcaseOptions): self
local ConfigShowcase = std.class.new('ConfigShowcase', StatefulWidget)

---@param options _ConfigShowcaseOptions?
function ConfigShowcase:__init(options)
    options = options or {}
    self.key = options.key
    self.on_back = options.on_back
end

---@class ConfigShowcaseState: State
---@field preview_mode     boolean
---@field ignore_item_meta boolean
---@field feedback         string
---@field fallback_store   config.ConfigStore?
---@overload fun(): self
local ConfigShowcaseState = std.class.new('ConfigShowcaseState', State)

function ConfigShowcaseState:__init()
    State.__init(self)
    self.preview_mode = false
    self.ignore_item_meta = false
    self.feedback = 'Ready (explicit Save writes persisted edits)'
    self.fallback_store = nil
end

---@param context BuildContext
---@return config.ConfigStore
function ConfigShowcaseState:_resolve_store(context)
    local scoped = ConfigScope.maybe_of(context)
    if scoped ~= nil and scoped:has('ext.elxosc-demo.accent_color') then
        return scoped
    end
    if self.fallback_store == nil then
        local store = ConfigStore({ backend = MemoryBackend() })
        register_demo_config_items(store)
        store:seal({ silent = true })
        self.fallback_store = store
    end
    return self.fallback_store
end

---@param context BuildContext
---@return Widget
function ConfigShowcaseState:build(context)
    local widget = self.widget --[[@as ConfigShowcase]]
    local store = self:_resolve_store(context)

    local accent_swatches = function (ctx)
        local current = tostring(ctx.inspect.value)
        local presets = ctx.descriptor.presets or { '#2196F3', '#4CAF50', '#FF9800', '#E91E63' }
        local buttons = {}
        for _, hex in ipairs(presets) do
            local is_selected = hex == current
            buttons[#buttons + 1] = GestureDetector(Container({
                key = 'demo-cfg-swatch-' .. hex,
                width = 24,
                height = 24,
                radius = 12,
                color = Color.hex(hex),
                border_color = is_selected and Color.rgba(0xFFFFFFFF) or Color.rgba(0xFFFFFF44),
                border_width = is_selected and 2 or 1
            }), {
                on_click = function ()
                    if ctx.writable then
                        ctx.write(hex)
                    end
                end
            })
        end
        return Row({
            main_axis_size = 'min',
            cross_alignment = 'center',
            spacing = 6,
            children = buttons
        })
    end

    local live_banner = ConfigWatch({
        key = 'demo-cfg-live-banner',
        store = store,
        prefix = 'ext.elxosc-demo',
        builder = function (active_store)
            local accent = tostring(active_store:get('ext.elxosc-demo.accent_color'))
            local scale = active_store:get('ext.elxosc-demo.preview_scale')
            local mode = tostring(active_store:get('ext.elxosc-demo.layout_mode'))
            local show_badge = active_store:get('ext.elxosc-demo.show_badge') == true
            local banner_items = {
                Container({
                    width = 14,
                    height = 14,
                    radius = 7,
                    color = Color.hex(accent)
                }),
                Text(string.format('Live ConfigWatch  accent=%s  scale=%s  mode=%s', accent, tostring(scale), mode), {
                    style = TextStyle({ font_size = 12, bold = true, color = Color.rgba(0xE8F1FCFF) })
                })
            }
            if show_badge then
                banner_items[#banner_items + 1] = Badge({ label = 'LIVE' })
            end
            return Container({
                key = 'demo-cfg-live-banner-box',
                height = 36,
                alignment = Offset(0, 0.5),
                padding = EdgeInsets.symmetric(10, 6),
                color = Color.rgba(0x13263CE8),
                radius = 6,
                border_color = Color.hex(accent),
                border_width = 1,
                child = Row({
                    main_axis_size = 'min',
                    cross_alignment = 'center',
                    spacing = 8,
                    children = banner_items
                })
            })
        end
    })

    local sections = config_settings_mod.build_settings_sections(store, {
        prefix = 'ext.elxosc-demo',
        ignore_item_meta = self.ignore_item_meta,
        use_transient = self.preview_mode,
        control_overrides = {
            accent_swatches = accent_swatches
        },
        on_error = function (key_name, err)
            self:set_state(function ()
                self.feedback = string.format('Rejected %s: %s', key_name, err)
            end)
        end
    })

    local action_bar = config_settings_mod.build_action_bar({
        key = 'demo-cfg-action-bar',
        store = store,
        prefix = 'ext.elxosc-demo',
        on_feedback = function (message)
            self:set_state(function ()
                self.feedback = message
            end)
        end
    })

    return Container({
        alignment = Offset(0.5, 0.5),
        padding = EdgeInsets.all(16),
        color = Color.rgba(0x0E1622E8),
        child = GestureDetector(Card({
            key = 'demo-config-card',
            padding = EdgeInsets.all(14),
            child = SizedBox({
                width = 620,
                child = Column({
                    main_axis_size = 'min',
                    cross_alignment = 'stretch',
                    spacing = 8,
                    children = {
                        Row({
                            cross_alignment = 'center',
                            spacing = 10,
                            children = {
                                OutlinedButton({
                                    key = 'demo-config-back',
                                    label = 'Back',
                                    on_click = widget.on_back
                                }),
                                Text('Config System Prototype', {
                                    style = TextStyle({ font_size = 18, bold = true })
                                })
                            }
                        }),
                        live_banner,
                        Row({
                            main_axis_size = 'min',
                            cross_alignment = 'center',
                            spacing = 8,
                            children = {
                                OutlinedButton({
                                    key = 'demo-cfg-toggle-preview',
                                    label = self.preview_mode and 'Write Mode: Transient' or 'Write Mode: User',
                                    on_click = function ()
                                        self:set_state(function ()
                                            self.preview_mode = not self.preview_mode
                                            self.feedback = self.preview_mode
                                                and 'Transient mode: changes stay session-only'
                                                or 'User mode: changes mark dirty until Save'
                                        end)
                                    end
                                }),
                                OutlinedButton({
                                    key = 'demo-cfg-toggle-meta',
                                    label = self.ignore_item_meta and 'Meta: Detached' or 'Meta: Embedded',
                                    on_click = function ()
                                        self:set_state(function ()
                                            self.ignore_item_meta = not self.ignore_item_meta
                                            self.feedback = self.ignore_item_meta
                                                and 'Embedded item.meta ignored (schema fallback)'
                                                or 'Embedded item.meta active'
                                        end)
                                    end
                                })
                            }
                        }),
                        Divider({ height = 6, thickness = 1 }),
                        sections,
                        Divider({ height = 6, thickness = 1 }),
                        action_bar,
                        Text(self.feedback, {
                            style = TextStyle({ font_size = 12, color = Color.rgba(0x9CB0C8FF) })
                        })
                    }
                })
            })
        }), {
            on_down = function ()
            end
        })
    })
end

---@return ConfigShowcaseState
function ConfigShowcase:create_state()
    return ConfigShowcaseState()
end

---@class _ScrollableShowcaseOptions
---@field on_back fun()?
---@field key     any?

---@class ScrollableShowcase: StatefulWidget
---@field on_back fun()?
---@overload fun(options?: _ScrollableShowcaseOptions): self
local ScrollableShowcase = std.class.new('ScrollableShowcase', StatefulWidget)

---@param options _ScrollableShowcaseOptions?
function ScrollableShowcase:__init(options)
    options = options or {}
    self.key = options.key
    self.on_back = options.on_back
end

---@class ScrollableShowcaseState: State
---@field single_ctrl    ScrollController
---@field nested_ctrl    ScrollController
---@field list_ctrl      ScrollController
---@field slider_value   number
---@field selected_index integer
---@field list_count     integer
---@field nested_handoff boolean
---@overload fun(): self
local ScrollableShowcaseState = std.class.new('ScrollableShowcaseState', State)

function ScrollableShowcaseState:__init()
    State.__init(self)
    self.single_ctrl = ScrollController()
    self.nested_ctrl = ScrollController()
    self.list_ctrl = ScrollController()
    self.slider_value = 0.45
    self.selected_index = 1
    self.list_count = 1000
    self.nested_handoff = false
end

function ScrollableShowcaseState:dispose()
    self.single_ctrl:dispose()
    self.nested_ctrl:dispose()
    self.list_ctrl:dispose()
end

---@return Widget
function ScrollableShowcaseState:build()
    local widget = self.widget --[[@as ScrollableShowcase]]
    local nested_rows = {}
    for index = 1, 8 do
        nested_rows[index] = Container({
            padding = EdgeInsets.symmetric(8, 4),
            color = index % 2 == 0 and Color.rgba(0x21354ACC) or Color.rgba(0x1B2B3DCC),
            radius = 4,
            child = Text(string.format(
                'Nested item #%d (%s)', index,
                self.nested_handoff and 'passes edge wheel to outer' or 'isolated at edge'
            ), {
                style = TextStyle({ font_size = 11, color = Color.rgba(0xC9DCF2FF) })
            })
        })
    end

    local single_items = {
        Container({
            padding = EdgeInsets.symmetric(8, 6),
            color = Color.rgba(0x1D3044CC),
            radius = 6,
            child = Column({
                main_axis_size = 'min',
                cross_alignment = 'stretch',
                spacing = 4,
                children = {
                    Text(
                        string.format('Drag Slider (%.0f%%) — window-dragging suppressed', self.slider_value * 100),
                        {
                            style = TextStyle({ font_size = 11, bold = true, color = Color.rgba(0xDCEAF8FF) })
                        }
                    ),
                    Slider({
                        key = 'demo-scroll-slider',
                        value = self.slider_value,
                        min = 0,
                        max = 1,
                        on_changed = function (next_value)
                            self:set_state(function ()
                                self.slider_value = next_value
                            end)
                        end
                    })
                }
            })
        }),
        Text(self.nested_handoff and 'Nested Scrollable (boundary handoff: ON):'
            or 'Nested Scrollable (boundary handoff: OFF, default):', {
            style = TextStyle({ font_size = 11, bold = true, color = Color.rgba(0x9BC4F0FF) })
        }),
        Container({
            height = 96,
            color = Color.rgba(0x121F2EE8),
            radius = 6,
            border_color = Color.rgba(0x5A84B466),
            border_width = 1,
            child = Scrollbar({
                controller = self.nested_ctrl,
                child = SingleChildScrollView({
                    controller = self.nested_ctrl,
                    propagate_boundary_wheel = self.nested_handoff,
                    padding = EdgeInsets.all(6),
                    child = Column({
                        main_axis_size = 'min',
                        cross_alignment = 'stretch',
                        spacing = 4,
                        children = nested_rows
                    })
                })
            })
        })
    }
    for index = 1, 10 do
        single_items[#single_items + 1] = ListTile({
            leading = Icon('tune', { size = 16, color = Color.rgba(0x88B8F0FF) }),
            title = string.format('SingleChildScrollView Row #%d', index),
            subtitle = 'Clipped cleanly to finite viewport bounds'
        })
    end

    local list_widget = Scrollbar({
        controller = self.list_ctrl,
        child = ListView.builder({
            key = 'demo-scroll-listview',
            controller = self.list_ctrl,
            item_count = self.list_count,
            item_extent = 34,
            cache_extent = 120,
            padding = EdgeInsets.only({ right = 10 }),
            item_builder = function (_ctx, index)
                local selected = index == self.selected_index
                return GestureDetector(
                    Container({
                        key = 'demo-lv-row-' .. tostring(index),
                        height = 30,
                        padding = EdgeInsets.symmetric(8, 4),
                        color = selected and Color.rgba(0x2B5C96EE)
                            or (index % 2 == 0 and Color.rgba(0x1A2838CC) or Color.rgba(0x162230CC)),
                        radius = 4,
                        child = Row({
                            cross_alignment = 'center',
                            spacing = 8,
                            children = {
                                Text(string.format('#%04d', index), {
                                    style = TextStyle({
                                        font_size = 11,
                                        bold = true,
                                        color = selected and Color.rgba(0xFFFFFFFF) or Color.rgba(0x7FB6E8FF)
                                    })
                                }),
                                Text(string.format('Playlist Track %d — Virtualized Row', index), {
                                    style = TextStyle({
                                        font_size = 12,
                                        color = selected and Color.rgba(0xFFFFFFFF) or Color.rgba(0xD8E4F2FF)
                                    })
                                })
                            }
                        })
                    }),
                    {
                        on_tap = function ()
                            self:set_state(function ()
                                self.selected_index = index
                            end)
                        end
                    }
                )
            end
        })
    })

    return Container({
        alignment = Offset(0.5, 0.5),
        padding = EdgeInsets.all(20),
        color = Color.rgba(0x0A1018D8),
        child = Column({
            main_axis_size = 'min',
            cross_alignment = 'center',
            children = {
                Card({
                    key = 'demo-scroll-card',
                    padding = EdgeInsets.all(14),
                    color = Color.rgba(0x14202EF2),
                    border_color = Color.rgba(0x6BA6FF55),
                    border_width = 1,
                    border_radius = 10,
                    child = SizedBox({
                        width = 740,
                        child = Column({
                            main_axis_size = 'min',
                            cross_alignment = 'stretch',
                            spacing = 10,
                            children = {
                                Row({
                                    cross_alignment = 'center',
                                    spacing = 10,
                                    children = {
                                        Text('Scrollable, Scrollbar & Virtualized ListView', {
                                            style = TextStyle({ font_size = 18, bold = true })
                                        }),
                                        Badge({ label = string.format('%d items', self.list_count) })
                                    }
                                }),
                                Text(
                                    string.format(
                                        'Selected: #%d | Total: %d | Wheel edge consumed (no mpv volume leak)',
                                        self.selected_index, self.list_count
                                    ), { style = TextStyle({ font_size = 12, color = Color.rgba(0xA7E5C4FF) }) }
                                ),
                                Row({
                                    main_axis_size = 'min',
                                    spacing = 8,
                                    children = {
                                        OutlinedButton({
                                            key = 'demo-scroll-jump-top',
                                            label = 'Top (#1)',
                                            on_click = function ()
                                                self.list_ctrl:jump_to_index(1)
                                            end
                                        }),
                                        OutlinedButton({
                                            key = 'demo-scroll-jump-500',
                                            label = 'Jump #500',
                                            on_click = function ()
                                                self.list_ctrl:jump_to_index(500)
                                            end
                                        }),
                                        OutlinedButton({
                                            key = 'demo-scroll-jump-end',
                                            label = 'End',
                                            on_click = function ()
                                                self.list_ctrl:jump_to_index(self.list_count, 1)
                                            end
                                        }),
                                        OutlinedButton({
                                            key = 'demo-scroll-toggle-count',
                                            label = self.list_count == 1000 and 'Switch to 20' or 'Switch to 1000',
                                            on_click = function ()
                                                self:set_state(function ()
                                                    self.list_count = self.list_count == 1000 and 20 or 1000
                                                    if self.selected_index > self.list_count then
                                                        self.selected_index = 1
                                                    end
                                                end)
                                            end
                                        }),
                                        OutlinedButton({
                                            key = 'demo-scroll-toggle-handoff',
                                            label = self.nested_handoff and 'Nested Handoff: On'
                                                or 'Nested Handoff: Off',
                                            on_click = function ()
                                                self:set_state(function ()
                                                    self.nested_handoff = not self.nested_handoff
                                                end)
                                            end
                                        }),
                                        FilledButton({
                                            key = 'demo-scroll-back',
                                            label = 'Back',
                                            on_click = function ()
                                                if widget.on_back then
                                                    widget.on_back()
                                                end
                                            end
                                        })
                                    }
                                }),
                                Divider({ height = 4, thickness = 1 }),
                                Row({
                                    cross_alignment = 'start',
                                    spacing = 12,
                                    children = {
                                        SizedBox({
                                            width = 330,
                                            height = 260,
                                            child = Container({
                                                color = Color.rgba(0x101A26EE),
                                                radius = 6,
                                                border_color = Color.rgba(0xFFFFFF22),
                                                border_width = 1,
                                                child = Scrollbar({
                                                    controller = self.single_ctrl,
                                                    child = SingleChildScrollView({
                                                        key = 'demo-scroll-single',
                                                        controller = self.single_ctrl,
                                                        padding = EdgeInsets.only({
                                                            left = 8,
                                                            top = 8,
                                                            right = 14,
                                                            bottom = 8
                                                        }),
                                                        child = Column({
                                                            main_axis_size = 'min',
                                                            cross_alignment = 'stretch',
                                                            spacing = 6,
                                                            children = single_items
                                                        })
                                                    })
                                                })
                                            })
                                        }),
                                        SizedBox({
                                            width = 398,
                                            height = 260,
                                            child = Container({
                                                color = Color.rgba(0x101A26EE),
                                                radius = 6,
                                                border_color = Color.rgba(0xFFFFFF22),
                                                border_width = 1,
                                                padding = EdgeInsets.all(6),
                                                child = list_widget
                                            })
                                        })
                                    }
                                })
                            }
                        })
                    })
                })
            }
        })
    })
end

---@return ScrollableShowcaseState
function ScrollableShowcase:create_state()
    return ScrollableShowcaseState()
end

-- Replaces the old hand-built RenderObject smoke tree: a stateful widget that
-- counts the `elxosc-demo` script messages, so `set_state` -> rebuild -> ASS
-- output can be eyeballed in mpv.

---@class DemoState: State
---@field widget                  Demo
---@field count                   integer
---@field selected                string
---@field motion                  number              frame-clock animation progress
---@field motion_controller       AnimationController
---@field button_scale_controller AnimationController
---@field button_scale_tween      Tween<Size>
---@field navigation_result       string
---@field navigation_returns      integer
---@field result_unsubscribe      (fun(): boolean)?
---@overload fun(): self
local DemoState = std.class.new('DemoState', State)

function DemoState:__init()
    std.super(DemoState, self, State).__init(self)
    self.count = 0
    self.selected = 'ready'
    self.motion = 0
    self.button_scale_controller = nil
    self.button_scale_tween = nil
    self.navigation_result = 'No route closed yet'
    self.navigation_returns = 0
    self.result_unsubscribe = nil
end

function DemoState:init_state()
    self.motion_controller = self:create_animation_controller({ duration = 1.2 })
    self.button_scale_controller = self:create_animation_controller({ duration = 0.24 })
    self.button_scale_tween = Tween(Size(1, 1), Size(1.12, 1.12))
    self.motion_controller:add_listener(function (controller)
        self:set_state(function ()
            self.motion = controller.value
        end)
    end)

    -- `set_root_widget` may mount a fresh element (rather than reusing this
    -- one), so registering is made idempotent instead of assuming it runs once.
    mp.unregister_script_message('elxosc-demo')
    mp.register_script_message('elxosc-demo', function (action)
        if action == 'page' then
            self:_open_page()
            return
        elseif action == 'popup' then
            self:_open_popup()
            return
        elseif action == 'controls' then
            self:_open_standard_controls()
            return
        elseif action == 'config' then
            self:_open_config_showcase()
            return
        elseif action == 'scroll' then
            self:_open_scrollable_showcase()
            return
        elseif action ~= nil and action ~= '' then
            return
        end
        self:set_state(function ()
            self.count = self.count + 1
            self.selected = 'message'
            mp.set_property('user-data/elxosc-demo-count', tostring(self.count))
            mp.set_property('user-data/elxosc-demo-event', self.selected)
        end)
    end)
    mp.set_property('user-data/elxosc-demo-count', tostring(self.count))
    mp.set_property('user-data/elxosc-demo-event', self.selected)
    mp.set_property('user-data/elxosc-demo-route', 'home')
    mp.set_property('user-data/elxosc-demo-result', self.navigation_result)
    mp.set_property('user-data/elxosc-demo-returns', '0')
end

function DemoState:dispose()
    mp.unregister_script_message('elxosc-demo')
    if self.result_unsubscribe then
        self.result_unsubscribe()
        self.result_unsubscribe = nil
    end
end

---@param name string
function DemoState:_set_event(name)
    self:set_state(function ()
        self.selected = name
        mp.set_property('user-data/elxosc-demo-event', name)
    end)
end

---@param name string
function DemoState:_animate(name)
    self:set_state(function ()
        self.selected = name
    end)
    self.motion_controller:repeat_animation({ reverse = true, count = 1 })
    mp.set_property('user-data/elxosc-demo-event', name)
end

---@return NavigatorState?
function DemoState:_ready_navigator()
    local navigator = self.widget.navigator
    if not navigator or not self:is_mounted() or self.result_unsubscribe then
        return nil
    end
    local route = navigator:current_route()
    if route and route.page.key == 'demo-home' then
        return navigator
    end
    return nil
end

---@param route Route
---@param label string
function DemoState:_watch_result(route, label)
    mp.set_property('user-data/elxosc-demo-route', route.page.name)
    self.result_unsubscribe = route.result:add_listener(function (value)
        self.result_unsubscribe = nil
        self:set_state(function ()
            self.navigation_result = label .. ': ' .. (value == nil and 'dismissed' or tostring(value))
            self.navigation_returns = self.navigation_returns + 1
            mp.set_property('user-data/elxosc-demo-route', 'home')
            mp.set_property('user-data/elxosc-demo-result', self.navigation_result)
            mp.set_property('user-data/elxosc-demo-returns', tostring(self.navigation_returns))
        end)
    end)
end

function DemoState:_open_page()
    local navigator = self:_ready_navigator()
    if not navigator then
        return
    end
    local route = navigator:push(Page({
            key = 'demo-details',
            name = 'details',
            builder = function (context)
                local current = Navigator.of(context)
                return Container({
                    alignment = Offset(0.5, 0.5),
                    padding = EdgeInsets.all(16),
                    color = Color.rgba(0x101824FF),
                    child = navigation_card({
                        Text('Page + Route', { style = TextStyle({ font_size = 22, bold = true }) }),
                        Text('The home Page stays mounted while this opaque Page is visible.', {
                            style = TextStyle({ font_size = 15 })
                        }),
                        Text('Back returns "done". ESC returns no value.', {
                            style = TextStyle({ font_size = 15 })
                        }),
                        ElevatedButton({
                            key = 'demo-page-back',
                            label = 'Back with result',
                            on_click = function ()
                                current:pop('done')
                            end
                        })
                    })
                })
            end
        }))
    self:_watch_result(route, 'Page')
end

function DemoState:_open_popup()
    local navigator = self:_ready_navigator()
    if not navigator then
        return
    end
    local route = navigator:push_popup(PopupPage({
            key = 'demo-popup',
            name = 'popup',
            barrier_color = Color.rgba(0x000000A0),
            barrier_dismissible = true,
            builder = function (context)
                local current = Navigator.of(context)
                return Container({
                    alignment = Offset(0.5, 0.5),
                    padding = EdgeInsets.all(16),
                    child = navigation_card({
                        Text('PopupRoute', { style = TextStyle({ font_size = 22, bold = true }) }),
                        Text('The home Page remains visible beneath the modal barrier.', {
                            style = TextStyle({ font_size = 15 })
                        }),
                        Text('Click outside or press ESC to dismiss without a result.', {
                            style = TextStyle({ font_size = 15 })
                        }),
                        Row({
                            main_axis_size = 'min',
                            spacing = 12,
                            children = {
                                OutlinedButton({
                                    key = 'demo-popup-cancel',
                                    label = 'Cancel',
                                    on_click = function ()
                                        current:pop('cancelled')
                                    end
                                }),
                                ElevatedButton({
                                    key = 'demo-popup-confirm',
                                    label = 'Confirm',
                                    on_click = function ()
                                        current:pop('confirmed')
                                    end
                                })
                            }
                        })
                    })
                })
            end
        }))
    self:_watch_result(route, 'Popup')
end

function DemoState:_open_standard_controls()
    local navigator = self:_ready_navigator()
    if not navigator then
        return
    end
    local route = navigator:push(Page({
            key = 'demo-standard-controls',
            name = 'standard-controls',
            builder = function (context)
                local current = Navigator.of(context)
                return StandardControlsShowcase({
                    on_back = function ()
                        current:pop('controls-done')
                    end
                })
            end
        }))
    self:_watch_result(route, 'Controls')
end

function DemoState:_open_config_showcase()
    local navigator = self:_ready_navigator()
    if not navigator then
        return
    end
    local route = navigator:push(Page({
            key = 'demo-config-showcase',
            name = 'config-showcase',
            builder = function (context)
                local current = Navigator.of(context)
                return ConfigShowcase({
                    on_back = function ()
                        current:pop('config-done')
                    end
                })
            end
        }))
    self:_watch_result(route, 'Config')
end

function DemoState:_open_scrollable_showcase()
    local navigator = self:_ready_navigator()
    if not navigator then
        return
    end
    local route = navigator:push(Page({
            key = 'demo-scrollable-showcase',
            name = 'scrollable-showcase',
            builder = function (context)
                local current = Navigator.of(context)
                return ScrollableShowcase({
                    on_back = function ()
                        current:pop('scroll-done')
                    end
                })
            end
        }))
    self:_watch_result(route, 'Scroll')
end

---@return Widget
function DemoState:_navigation_panel()
    if not self.widget.navigator then
        return SizedBox.shrink()
    end
    return Container({
        padding = EdgeInsets.all(10),
        color = Color.rgba(0x183048E8),
        radius = 6,
        child = Column({
            main_axis_size = 'min',
            spacing = 6,
            children = {
                Text('Navigation', { style = TextStyle({ font_size = 18, bold = true }) }),
                Text('Change the counter above, open a route, then return: State is retained.', {
                    style = TextStyle({ font_size = 13 })
                }),
                Row({
                    main_axis_size = 'min',
                    spacing = 10,
                    children = {
                        ElevatedButton({
                            key = 'demo-open-page',
                            label = 'Open Page',
                            on_click = function ()
                                self:_open_page()
                            end
                        }),
                        OutlinedButton({
                            key = 'demo-open-popup',
                            label = 'Open Popup',
                            on_click = function ()
                                self:_open_popup()
                            end
                        }),
                        FilledButton({
                            key = 'demo-open-controls',
                            label = 'Standard Controls',
                            on_click = function ()
                                self:_open_standard_controls()
                            end
                        }),
                        FilledButton({
                            key = 'demo-open-config',
                            label = 'Config System',
                            on_click = function ()
                                self:_open_config_showcase()
                            end
                        }),
                        FilledButton({
                            key = 'demo-open-scroll',
                            label = 'Scrollable & ListView',
                            on_click = function ()
                                self:_open_scrollable_showcase()
                            end
                        })
                    }
                }),
                Text(string.format('Result: %s | Returns: %d', self.navigation_result, self.navigation_returns), {
                    style = TextStyle({ font_size = 14, color = Color.rgba(0xA7E5C4FF) })
                })
            }
        })
    })
end

---@param context BuildContext
function DemoState:build(context)
    local player = PlayerProvider.maybe_of(context)
    local snapshot = player and player.snapshot
    local display_count = snapshot and snapshot:get('demo_count') or self.count
    local display_event = snapshot and snapshot:get('demo_event') or self.selected

    ---@param label      string
    ---@param anchor     AnchorName
    ---@param background Color
    local function anchor_cell(label, anchor, background)
        return Container({
            width = 64,
            height = 28,
            color = background,
            child = Text(label, {
                style = TextStyle({ font_size = 12, bold = true }),
                text_paint = TextPaint({ anchor = anchor })
            })
        })
    end

    local content = Container {
        padding = EdgeInsets.all(20),
        color = Color.rgba(0x202020C0),
        radius = 6,
        child = Container {
            padding = EdgeInsets.all(5),
            child = Text(string.format('elxosc  %d', display_count), {
                style = TextStyle({ font_size = 20, color = Color.rgba255(0xF0, 0xF0, 0xF0) })
            })
        }
    }
    local anchor_demo = Container({
        padding = EdgeInsets.all(8),
        color = Color.rgba(0x18202AC0),
        child = Row({
            spacing = 4,
            cross_alignment = 'start',
            children = {
                Text('Anchor', {
                    style = TextStyle({ font_size = 12, color = Color.rgba255(180, 190, 205) })
                }),
                anchor_cell('TL', Anchor.TOP_LEFT, Color.rgba(0x3C5068C0)),
                anchor_cell('C', Anchor.CENTER, Color.rgba(0x50683CC0)),
                anchor_cell('BR', Anchor.BOTTOM_RIGHT, Color.rgba(0x683C50C0))
            }
        })
    })
    local icon_demo = Container({
        padding = EdgeInsets.all(8),
        color = Color.rgba(0x202020C0),
        child = Row({
            spacing = 10,
            cross_alignment = 'center',
            children = {
                Text('Icon box', {
                    style = TextStyle({ font_size = 12, color = Color.rgba255(180, 190, 205) })
                }),
                Icon('play_arrow', { size = 24 }),
                Icon('search', { size = 24, optical_offset = Offset(1, -1) }),
                Icon('favorite', { size = 24 })
            }
        })
    })
    local motion_demo = Container({
        padding = EdgeInsets.all(8),
        color = Color.rgba(0x18202AC0),
        child = Row({
            spacing = 4,
            cross_alignment = 'center',
            children = {
                Text('Frame-clock OffsetBox', {
                    style = TextStyle({ font_size = 12, color = Color.rgba255(180, 190, 205) })
                }),
                Container {
                    width = 64,
                    alignment = Offset(0, 0.5),
                    child = OffsetBox {
                        offset = Offset(self.motion * 32, 0),
                        child = Icon('arrow_forward', { size = 22 })
                    }
                },
                Text(string.format('%d%%', math.floor(self.motion * 100 + 0.5)), {
                    style = TextStyle({ font_size = 12, bold = true })
                })
            }
        })
    })
    local scale_demo = Container({
        padding = EdgeInsets.all(8),
        color = Color.rgba(0x202020C0),
        child = Row({
            spacing = 6,
            cross_alignment = 'center',
            children = {
                Text('Scale boxes', {
                    style = TextStyle({ font_size = 12, color = Color.rgba255(180, 190, 205) })
                }),
                TransformBox(Text('TransformBox', {
                    style = TextStyle({
                        font_size = 12,
                        wrap = false,
                        bold = true,
                        align = Align.CENTER
                    })
                }), {
                    scale = Size(1 + self.motion * 0.25, 1 + self.motion * 0.25),
                    clip = true
                }),
                LayoutScaleBox(Text('LayoutScaleBox', {
                    style = TextStyle({ font_size = 11, wrap = false, align = Align.CENTER })
                }), {
                    scale = Size(0.85, 1.15),
                    clip = true
                }),
                SizedBox({
                    width = 86,
                    height = 32,
                    child = FittedBox(Text('scale', {
                            style = TextStyle({ font_size = 28, wrap = false, bold = true })
                        }), { fit = 'contain', clip = true })
                }),
                SizedBox({
                    width = 86,
                    height = 32,
                    child = FittedBox(Text('cover crop', {
                            style = TextStyle({ font_size = 20, wrap = false })
                        }), { fit = 'cover', clip = true })
                }),
                SizedBox({
                    width = 108,
                    height = 34,
                    child = FittedBox(TransformBox(OutlinedButton {
                            label = 'Scale tap',
                            on_click = function ()
                                self:_set_event('scaled tap')
                                self.button_scale_controller:repeat_animation({ reverse = true, count = 1 })
                            end
                        }, {
                            scale = Size(1, 1),
                            alignment = Offset(0.5, 0.5),
                            scale_controller = self.button_scale_controller,
                            scale_tween = self.button_scale_tween
                        }), { fit = 'fill', clip = false })
                })
            }
        })
    })
    local body = Container {
        alignment = Offset(0.5, 0.5),
        color = Color.rgba(0x63636372),
        child = Column({
            main_alignment = 'center',
            spacing = 6,
            children = {
                content,
                anchor_demo,
                icon_demo,
                motion_demo,
                scale_demo,
                Container {
                    padding = EdgeInsets.all(5),
                    color = Color.rgba(0x2020206C),
                    child = Text('event: ' .. tostring(display_event), {
                        style = TextStyle({ font_size = 14, color = Color.rgba255(180, 190, 205) })
                    })
                },
                Container {
                    padding = EdgeInsets.all(5),
                    color = Color.rgba(0x183A2AC0),
                    child = Text(
                        string.format(
                            'PlayerContext  count=%s  event=%s', tostring(display_count), tostring(display_event)
                        ),
                        {
                            style = TextStyle({ font_size = 13, color = Color.rgba255(190, 220, 200) })
                        }
                    )
                },
                Row({
                    spacing = 6,
                    main_alignment = 'center',
                    children = {
                        IconButton {
                            icon = Icon('add', {
                                size = 24
                            }),
                            on_click = function ()
                                self:set_state(function ()
                                    self.count = self.count + 1
                                    self.selected = 'increment'
                                    mp.set_property('user-data/elxosc-demo-count', tostring(self.count))
                                    mp.set_property('user-data/elxosc-demo-event', self.selected)
                                end)
                            end
                        },
                        OutlinedButton {
                            label = 'Reset',
                            on_click = function ()
                                self:set_state(function ()
                                    self.count = 0
                                    self.selected = 'reset'
                                    mp.set_property('user-data/elxosc-demo-count', '0')
                                    mp.set_property('user-data/elxosc-demo-event', self.selected)
                                end)
                            end
                        },
                        TextButton { label = 'Ping', on_click = function () self:_set_event('ping') end },
                        TextButton {
                            label = 'Animate',
                            on_click = function ()
                                self:_animate('animation')
                            end
                        },
                        IconButton { icon = Text('!'), on_click = function () self:_set_event('icon') end }
                    }
                }),
                self:_navigation_panel()
            }
        })
    }
    if not self.widget.on_close then
        return body
    end
    return Stack({
        children = {
            body,
            Positioned({
                right = 16,
                top = 50,
                width = 112,
                height = 32,
                child = OutlinedButton({
                    key = 'demo-close',
                    label = 'Close Demo',
                    on_click = self.widget.on_close
                })
            })
        }
    })
end

---@class _DemoOptions
---@field navigator NavigatorState?
---@field on_close  fun()?
---@field key       any?

---@class Demo: StatefulWidget
---@field navigator NavigatorState?
---@field on_close  fun()?
---@overload fun(options?: _DemoOptions): self
local Demo = std.class.new('Demo', StatefulWidget)

---@param options _DemoOptions
function Demo:__init(options)
    options = options or {}
    self.key = options.key
    self.navigator = options.navigator
    self.on_close = options.on_close
end

function Demo:create_state()
    return DemoState()
end

--- Use the extension's Navigator, so ESC targets this stack.
--- The builder supplies a mounted lookup context; events reuse the handle.
---@param on_close fun()?
---@return Page[]
function M.initial_pages(on_close)
    return {
        Page({
            key = 'demo-home',
            name = 'home',
            builder = function (context)
                return Demo({ navigator = Navigator.of(context), on_close = on_close })
            end
        })
    }
end

---@class _DemoLauncherOptions
---@field key        any?
---@field controller _DemoControlLink?

---@class _DemoControlLink: std.object
---@field open fun()?
---@overload fun(): self
local DemoControlLink = std.class.new('_DemoControlLink')

function DemoControlLink:__init()
    self.open = nil
end

---@class DemoLauncher: StatefulWidget
---@field controller _DemoControlLink
---@overload fun(options?: _DemoLauncherOptions): self
local DemoLauncher = std.class.new('DemoLauncher', StatefulWidget)

---@param options _DemoLauncherOptions?
function DemoLauncher:__init(options)
    self.key = options and options.key or 'demo-launcher'
    self.controller = options and options.controller or DemoControlLink()
end

---@class DemoLauncherState: State
---@field opened boolean
---@field pages  Page[]
---@overload fun(): self
local DemoLauncherState = std.class.new('DemoLauncherState', State)

function DemoLauncherState:init_state()
    self.opened = false
    local widget = self.widget --[[@as DemoLauncher]]
    widget.controller.open = function ()
        self:open()
    end
    self.pages = M.initial_pages(function ()
        self:set_state(function ()
            self.opened = false
        end)
        mp.set_property('user-data/elxosc-demo-open', 'false')
    end)
    mp.register_script_message('elxosc-demo-open', function ()
        self:open()
    end)
    mp.set_property('user-data/elxosc-demo-open', 'false')
end

function DemoLauncherState:open()
    if self.opened then
        return
    end
    self:set_state(function ()
        self.opened = true
    end)
    mp.set_property('user-data/elxosc-demo-open', 'true')
end

function DemoLauncherState:dispose()
    mp.unregister_script_message('elxosc-demo-open')
    local widget = self.widget --[[@as DemoLauncher]]
    widget.controller.open = nil
end

function DemoLauncherState:build()
    local navigator = Navigator({ key = 'demo-navigator', pages = self.opened and self.pages or {} })
    if not self.opened then
        return navigator
    end
    return GestureDetector(LayoutScaleBox(navigator, { scale = Size(1.35, 1.35) }), {
        on_down = function ()
        end,
        on_up = function ()
        end
    })
end

function DemoLauncher:create_state()
    return DemoLauncherState()
end

---@class _DemoButtonOptions
---@field controller _DemoControlLink

---@class DemoButton: StatelessWidget
---@field controller _DemoControlLink
---@overload fun(options: _DemoButtonOptions): self
local DemoButton = std.class.new('DemoButton', widget_mod.StatelessWidget)

---@param options _DemoButtonOptions
function DemoButton:__init(options)
    self.controller = options and options.controller or DemoControlLink()
end

function DemoButton:build(context)
    return extension_controls_mod.PlayerExtensionPopupRow({
        label = '打开 Demo 界面',
        trailing = extension_controls_mod.PlayerControlButton({
            key = 'demo-launch-button',
            icon = 'science',
            on_click = function ()
                if self.controller.open then
                    self.controller.open()
                end
            end
        })
    })
end

---@return DemoLauncher
---@return DemoButton
function M.create_content()
    local controller = DemoControlLink()
    return DemoLauncher({ controller = controller }), DemoButton({ controller = controller })
end

-- Construction goes through the normal initialization-only Define payload.
M.define_source = [[
import('development-demo')
local cfg = import_as('config')
cfg.register_many({
    {
        key = 'ext.elxosc-demo.accent_color',
        type = 'color',
        default = '#2196F3',
        access = 'public',
        meta = {
            label = 'Accent Color',
            description = 'Manual control override inside unified settings row shell',
            group = 'Demo Extension',
            order = 1,
            control = 'accent_swatches',
            presets = { '#2196F3', '#4CAF50', '#FF9800', '#E91E63' }
        }
    },
    {
        key = 'ext.elxosc-demo.preview_scale',
        type = 'number',
        default = 1.0,
        min = 0.5,
        max = 2.0,
        step = 0.25,
        access = 'owner',
        meta = {
            label = 'Preview Scale',
            description = 'Supports transient live preview without marking dirty',
            group = 'Demo Extension',
            order = 2,
            unit = 'x'
        }
    },
    {
        key = 'ext.elxosc-demo.layout_mode',
        type = 'enum',
        choices = { 'compact', 'comfortable', 'spacious' },
        default = 'comfortable',
        access = 'public',
        meta = {
            label = 'Layout Mode',
            description = 'Enum control opening standard AlertDialog picker',
            group = 'Demo Extension',
            order = 3,
            restart_required = true
        }
    },
    {
        key = 'ext.elxosc-demo.show_badge',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            label = 'Show Live Badge',
            description = 'Toggles targeted ConfigWatch live badge above',
            group = 'Demo Extension',
            order = 4
        }
    },
    {
        key = 'ext.elxosc-demo.readonly_build',
        type = 'string',
        default = 'foundation-v1',
        access = 'readonly',
        meta = {
            label = 'Build Tag',
            description = 'Readonly item: immutable at runtime',
            group = 'Demo Extension',
            order = 5
        }
    }
})
local content, button = create_demo()
bind('app.window_layer', content, { name = 'window' })
bind('player.controls.extension_popup', button, { name = 'launcher' })
]]
M.DemoLauncher = DemoLauncher
M.StandardControlsShowcase = StandardControlsShowcase
M.ConfigShowcase = ConfigShowcase
M.ScrollableShowcase = ScrollableShowcase

M.DemoState = DemoState
M.Demo = Demo

return M
